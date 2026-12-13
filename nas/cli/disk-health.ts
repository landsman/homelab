#!/usr/bin/env bun
// Health of the Pi's disks, on demand: the two NVMe drives of the RAID0, the array itself and the
// SD card. Reading an NVMe drive's SMART log needs root: as root it runs `nvme`, as anyone else
// `sudo -n nvme`, which nas/sudoers.d/disk-health allows for those two commands and nothing else.
//
// usage:
//   bun nas/cli/disk-health.ts
//       a table with one row per disk, what is wrong below it; exit 0 when all is well, 1 when a
//       disk needs attention, 2 on an argument
//   make nas-disk-health
//       copy it to the Pi and run it there, from this checkout
//
// A disk that cannot be read, or is missing, is a failure, never a pass. An SD card has no SMART,
// so it is judged by what the kernel counts: ext4 errors and its own I/O errors for it. dmesg is
// the whole boot, so an error that has since recovered keeps failing until the next reboot.
// RAID0 has no redundancy: one failing drive loses the array, so an NVMe warning is urgent.
//
// Settings, all optional, named so a shell's own DEV or NOW cannot leak in:
//   DISK_HEALTH_SYS, DISK_HEALTH_DEV  where /sys and /dev are read from (a test points them at a folder)
//   DISK_HEALTH_NVME                  the nvme binary, the path sudoers names (default /usr/sbin/nvme)
//   DISK_HEALTH_NVME_COUNT            NVMe drives expected, 2 for the RAID0 (default 2)
//   DISK_HEALTH_NOW                   an ISO date for "now", so a test's ages do not move
import { join } from 'node:path'
import { existsSync, readFileSync, readdirSync } from 'node:fs'

const sys = process.env.DISK_HEALTH_SYS || '/sys'
const dev = process.env.DISK_HEALTH_DEV || '/dev'
const nvmeBin = process.env.DISK_HEALTH_NVME || '/usr/sbin/nvme'
const expectedNvme = Number(process.env.DISK_HEALTH_NVME_COUNT || 2)
const parsedNow = Date.parse(process.env.DISK_HEALTH_NOW ?? '')
const now = Number.isNaN(parsedNow) ? Date.now() : parsedNow
const asRoot = process.getuid?.() === 0
let kernelLog: Promise<Run> | undefined // dmesg, read once for every disk

if (process.argv.length > 2) {
  console.error('usage: bun nas/cli/disk-health.ts')
  process.exit(2)
}
const nvme = await nvmeRows()
const rows = [...nvme, ...(await raidRows()), ...(await sdRows())]
const problems = rows.flatMap(row => row.problems.map(p => `${row.disk}: ${p}`))
if (nvme.length !== expectedNvme) {
  problems.push(`system: expected ${expectedNvme} NVMe drives, found ${nvme.length}`)
}
console.log(table(rows))
console.log(
  'AGE: NVMe = time powered (no manufacturing date exists); SD = since its manufacturing date'
)
for (const problem of problems) console.log(`  ${problem}`)
console.log(problems.length ? '\na disk needs attention' : '\nall disks ok')
process.exit(problems.length ? 1 : 0)

// Functions, not consts, below: the code above runs first, before a const down here would exist.

// One disk, as a table row. A cell is "-" where the disk cannot tell (an SD card has no SMART).
type Row = {
  disk: string
  kind: 'NVMe' | 'RAID' | 'SD'
  model: string
  size: string
  temp: string
  worn: string
  spare: string
  errors: string
  written: string
  // what was written, in whole drive sizes: 2.4x means the drive was filled 2.4 times over
  fills: string
  // hours the drive has been powered, from its own counter
  hours: string
  age: string
  problems: string[]
}

async function nvmeRows(): Promise<Row[]> {
  const rows: Row[] = []
  for (const name of disks(/^nvme\d+n\d+$/)) {
    const model = read(join(sys, 'block', name, 'device/model'))?.replace(/\s+/g, ' ') ?? '?'
    const size = sizeOf(name)
    const cmd = asRoot ? [nvmeBin] : ['sudo', '-n', nvmeBin]
    const log = await run([...cmd, 'smart-log', join(dev, name)])
    const row =
      log.code === 0
        ? judgeNvme(name, model, size, log.out)
        : unreadable(name, 'NVMe', model, `nvme smart-log failed: ${firstLine(log.err || log.out)}`)
    row.size = bytes(size) // known even when the SMART log was not
    row.problems.push(...(await kernelErrors([name, controllerOf(name)])))
    rows.push(row)
  }
  return rows
}

// The array the NVMe drives form: its state, and its ext4 errors, which no drive reports.
async function raidRows(): Promise<Row[]> {
  const rows: Row[] = []
  for (const name of disks(/^md\d+$/)) {
    const level = read(join(sys, 'block', name, 'md/level')) ?? '?'
    const row = fsRow(name, 'RAID', level, sizeOf(name), join(sys, 'fs/ext4', name))
    const state = read(join(sys, 'block', name, 'md/array_state'))
    if (state === undefined || !['clean', 'active', 'active-idle'].includes(state)) {
      row.problems.push(`array state is ${state ?? 'unreadable'}, not clean`)
    }
    row.problems.push(...(await kernelErrors([name])))
    rows.push(row)
  }
  return rows
}

async function sdRows(): Promise<Row[]> {
  const rows: Row[] = []
  for (const name of disks(/^mmcblk\d+$/)) {
    const card = join(sys, 'block', name, 'device')
    const made = read(join(card, 'date')) ?? ''
    const model = `${read(join(card, 'name')) ?? '?'} (${made || '?'})`
    const size = sizeOf(name)
    const parts = readdirSafe(join(sys, 'fs/ext4')).filter(p => p.startsWith(`${name}p`))
    const found = parts.map(part => {
      const row = fsRow(part, 'SD', model, size, join(sys, 'fs/ext4', part))
      row.age = manufactured(made)
      return row
    })
    if (found.length === 0) found.push(unreadable(name, 'SD', model, 'no ext4 partition found'))
    // the card's own kernel errors belong to the card, so to its first row
    found[0]!.problems.push(...(await kernelErrors([name, `mmc${name.replace(/\D+/, '')}`])))
    rows.push(...found)
  }
  return rows
}

function judgeNvme(disk: string, model: string, size: number, log: string): Row {
  const warning = field(log, 'critical_warning')
  const temp = field(log, 'temperature')
  const spare = field(log, 'available_spare')
  const threshold = field(log, 'available_spare_threshold')
  const used = field(log, 'percentage_used')
  const media = field(log, 'media_errors')
  const units = field(log, 'data_units_written')
  const hours = field(log, 'power_on_hours')
  if (
    warning === undefined ||
    temp === undefined ||
    spare === undefined ||
    threshold === undefined ||
    used === undefined ||
    media === undefined
  ) {
    return unreadable(disk, 'NVMe', model, 'smart-log has no readable counters')
  }
  const problems = [
    warning !== 0 && `critical warning bitmap is ${warning}, anything but 0 is a problem`,
    media !== 0 && `${media} media errors`,
    spare < threshold && `spare ${spare}% is under its ${threshold}% threshold`,
    used >= 80 && `${used}% of rated endurance used`,
    temp >= 70 && `${temp}°C is too hot`,
  ].filter((p): p is string => p !== false)
  return {
    ...unreadable(disk, 'NVMe', model),
    size: bytes(size),
    temp: `${temp}°C`,
    worn: `${used}%`,
    spare: `${spare}%`,
    errors: String(media),
    // a data unit is 1000 blocks of 512 bytes
    written: units === undefined ? '-' : bytes(units * 512_000),
    fills: units === undefined ? '-' : fills(units * 512_000, size),
    hours: hours === undefined ? '-' : `${hours.toLocaleString('en-US')} h`,
    age: hours === undefined ? '-' : years(hours * 3_600_000),
    problems,
  }
}

// A disk with a filesystem on it: the SD card's partition or the RAID, judged by ext4's own counters.
function fsRow(disk: string, kind: Row['kind'], model: string, size: number, ext4Dir: string): Row {
  const row = unreadable(disk, kind, model)
  const errors = read(join(ext4Dir, 'errors_count'))
  const kb = read(join(ext4Dir, 'lifetime_write_kbytes'))
  row.size = bytes(size)
  if (kb) {
    row.written = bytes(Number(kb) * 1024)
    row.fills = fills(Number(kb) * 1024, size)
  }
  if (!errors) {
    row.problems.push(`no ext4 error counter in ${ext4Dir}`)
  } else {
    row.errors = errors
    if (Number(errors) !== 0) row.problems.push(`${Number(errors)} ext4 errors`)
  }
  return row
}

// A disk that could not be read: every cell "-", and the reason as its problem.
function unreadable(disk: string, kind: Row['kind'], model: string, problem?: string): Row {
  return {
    disk,
    kind,
    model,
    size: '-',
    temp: '-',
    worn: '-',
    spare: '-',
    errors: '-',
    written: '-',
    fills: '-',
    hours: '-',
    age: '-',
    problems: problem ? [problem] : [],
  }
}

type Run = { code: number; out: string; err: string }

// A program's exit code and output; one that cannot start is code 127, not an exception.
async function run(cmd: string[]): Promise<Run> {
  try {
    const proc = Bun.spawn(cmd, { stdout: 'pipe', stderr: 'pipe' })
    const [out, err, code] = await Promise.all([
      new Response(proc.stdout).text(),
      new Response(proc.stderr).text(),
      proc.exited,
    ])
    return { code, out, err }
  } catch (e) {
    return { code: 127, out: '', err: (e as Error).message }
  }
}

// The kernel's I/O errors for any of a disk's names (the drive, its controller), from the boot's
// ring buffer. Read once; one that cannot be read is a failure, since silence would pass.
async function kernelErrors(names: string[]): Promise<string[]> {
  kernelLog ??= run(['dmesg'])
  const log = await kernelLog
  if (log.code !== 0) return [`dmesg unreadable: ${firstLine(log.err)}`]
  // The name and the word may come in either order: "I/O error, dev nvme0n1" and "nvme0: timeout".
  // `errors=remount-ro` on a mount line is an option, not an error, so "error" is a whole word.
  const disk = new RegExp(`\\b(${names.join('|')})(p\\d+)?\\b`, 'i')
  const trouble = /I\/O error|timeout|reset|\berror\b/i
  const lines = log.out.split('\n').filter(l => disk.test(l) && trouble.test(l)).length
  return lines === 0 ? [] : [`${lines} kernel lines about ${names[0]}`]
}

// nvme0n1 is a namespace of controller nvme0, which is what the kernel names in its own errors.
function controllerOf(name: string): string {
  return name.replace(/n\d+$/, '')
}

function table(rows: Row[]): string {
  const head = [
    'DISK',
    'KIND',
    'MODEL',
    'SIZE',
    'STATUS',
    'TEMP',
    'WORN',
    'SPARE',
    'MEDIA ERR',
    'WRITTEN',
    'FILLS',
    'POWER ON',
    'AGE',
  ]
  const cells = rows.map(r => [
    r.disk,
    r.kind,
    r.model,
    r.size,
    r.problems.length ? 'FAIL' : 'ok',
    r.temp,
    r.worn,
    r.spare,
    r.errors,
    r.written,
    r.fills,
    r.hours,
    r.age,
  ])
  const widths = head.map((h, i) => Math.max(h.length, ...cells.map(c => c[i]!.length)))
  const line = (c: string[]) =>
    c
      .map((v, i) => v.padEnd(widths[i]!))
      .join('  ')
      .trimEnd()
  return [line(head), line(widths.map(w => '-'.repeat(w))), ...cells.map(line)].join('\n')
}

// The value of one `key : value` line of smart-log. A key is written with underscores and matched
// in any case, for `data_units_written` is printed as `Data Units Written` while `media_errors`
// keeps its underscore. A value is decimal with thousands separators (9,218,017), a negative
// temperature, or hex (0x4), and the whole token must be a number: junk after it is no value.
function field(log: string, key: string): number | undefined {
  const spelled = key.replaceAll('_', '[_ ]')
  const match = log.match(new RegExp(`^${spelled}\\s*:\\s*(0x[0-9a-f]+|-?[\\d,]+)(?![\\w.])`, 'im'))
  return match ? Number(match[1]!.replaceAll(',', '')) : undefined
}

// The disk's size in bytes, from its 512-byte sector count in /sys.
function sizeOf(name: string): number {
  return Number(read(join(sys, 'block', name, 'size')) ?? 0) * 512
}

// Decimal units, as drives are sold: 2.0 TB, not 1.8 TiB.
function bytes(n: number): string {
  return n >= 1e12 ? `${(n / 1e12).toFixed(1)} TB` : `${(n / 1e9).toFixed(1)} GB`
}

function fills(written: number, size: number): string {
  return size > 0 ? `${(written / size).toFixed(1)}x` : '-'
}

// Years since the card's MM/YYYY manufacturing date, "-" when it has none or it is not a past month.
function manufactured(date: string): string {
  const [, month, year] = date.match(/^(\d{2})\/(\d{4})$/) ?? []
  if (!month || Number(month) < 1 || Number(month) > 12) return '-'
  const ms = now - Date.UTC(Number(year), Number(month) - 1, 1)
  return ms < 0 ? '-' : years(ms)
}

function years(ms: number): string {
  return `${(ms / (365.25 * 24 * 3_600_000)).toFixed(1)} y`
}

function firstLine(text: string): string {
  return text.trim().split('\n')[0] || 'no output'
}

function disks(pattern: RegExp): string[] {
  return readdirSafe(join(sys, 'block'))
    .filter(n => pattern.test(n))
    .sort()
}

function readdirSafe(dir: string): string[] {
  return existsSync(dir) ? readdirSync(dir) : []
}

function read(file: string): string | undefined {
  return existsSync(file) ? readFileSync(file, 'utf8').trim() : undefined
}
