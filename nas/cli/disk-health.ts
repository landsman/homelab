#!/usr/bin/env bun
// Health of the Pi's disks, on demand: the two NVMe drives of the RAID0 and the SD card.
// Needs root for `nvme smart-log` (nvme-cli, installed by telemetry/host/node-exporter.sh).
//
// usage:
//   sudo bun nas/cli/disk-health.ts
//       a table with one row per disk, what is wrong below it; exit 1 when any needs attention
//
// An SD card has no SMART, so it is judged by what the kernel counts: ext4 errors and its
// own I/O errors for it. Its writes are only reported, nothing says how many it has left.
// RAID0 has no redundancy: one failing drive loses the array, so an NVMe warning is urgent.
// SYS and DEV are where /sys and /dev are read from, so a test can point them at a folder.
import { $ } from 'bun'
import { existsSync, readFileSync, readdirSync } from 'node:fs'
import { join } from 'node:path'

const sys = process.env.SYS ?? '/sys'
const dev = process.env.DEV ?? '/dev'
const now = process.env.NOW ? Date.parse(process.env.NOW) : Date.now() // NOW is for a test

if (process.argv.length > 2) {
  console.error('usage: sudo bun nas/cli/disk-health.ts')
  process.exit(2)
}
const rows = [...(await nvmeRows()), ...(await sdRows())]
console.log(table(rows))
console.log(
  'AGE: NVMe = time powered (no manufacturing date exists); SD = since its manufacturing date'
)
const bad = rows.filter(row => row.problems.length)
for (const row of bad) {
  for (const problem of row.problems) console.log(`  ${row.disk}: ${problem}`)
}
console.log(bad.length ? '\na disk needs attention' : '\nall disks ok')
process.exit(bad.length ? 1 : 0)

// Functions, not consts, below: the code above runs first, before a const down here would exist.

// One disk, as a table row. A cell is "-" where the disk cannot tell (an SD card has no SMART).
type Row = {
  disk: string
  kind: 'NVMe' | 'SD'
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
  for (const name of disks(/^nvme\d+n1$/)) {
    const model = read(join(sys, 'block', name, 'device/model'))?.replace(/\s+/g, ' ') ?? '?'
    const log = await $`nvme smart-log ${join(dev, name)}`.nothrow().quiet()
    const size = sizeOf(name)
    const row =
      log.exitCode === 0
        ? judgeNvme(name, model, size, log.text())
        : unreadable(
            name,
            'NVMe',
            model,
            `nvme smart-log failed (root? nvme-cli?): ${(log.stderr.toString() || log.text()).split('\n')[0]}`
          )
    row.problems.push(...(await kernelErrors(name)))
    rows.push(row)
  }
  return rows
}

async function sdRows(): Promise<Row[]> {
  const rows: Row[] = []
  for (const name of disks(/^mmcblk\d+$/)) {
    const card = join(sys, 'block', name, 'device')
    const made = read(join(card, 'date')) ?? ''
    const model = `${read(join(card, 'name'))} (${made})`
    const parts = readdirSafe(join(sys, 'fs/ext4')).filter(p => p.startsWith(`${name}p`))
    const size = sizeOf(name)
    const found = parts.map(part => judgeSd(part, model, size, made, join(sys, 'fs/ext4', part)))
    const kernel = await kernelErrors(name)
    if (found.length === 0) {
      found.push(unreadable(name, 'SD', model, 'no ext4 partition found'))
    }
    found[0]!.problems.push(...kernel)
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
  if ([warning, temp, spare, threshold, used, media].includes(undefined)) {
    return unreadable(disk, 'NVMe', model, 'smart-log has no readable counters')
  }
  const problems = [
    warning !== 0 && `critical warning bitmap is ${warning}, anything but 0 is a problem`,
    media !== 0 && `${media} media errors`,
    spare! < threshold! && `spare ${spare}% is under its ${threshold}% threshold`,
    used! >= 80 && `${used}% of rated endurance used`,
    temp! >= 70 && `${temp}°C is too hot`,
  ].filter((p): p is string => p !== false)
  return {
    disk,
    kind: 'NVMe',
    model,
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

function judgeSd(disk: string, model: string, size: number, made: string, ext4Dir: string): Row {
  const errors = read(join(ext4Dir, 'errors_count'))
  const kb = Number(read(join(ext4Dir, 'lifetime_write_kbytes')) ?? 0)
  const row = unreadable(disk, 'SD', model)
  row.size = bytes(size)
  row.written = bytes(kb * 1024)
  row.fills = fills(kb * 1024, size)
  row.age = manufactured(made)
  if (errors === undefined) {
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

// The kernel's own I/O errors for a device name, from the ring buffer.
async function kernelErrors(name: string): Promise<string[]> {
  const dmesg = (await $`dmesg`.nothrow().quiet()).text()
  const pattern = new RegExp(`${name}.*(I/O error|timeout|reset|error)`, 'i')
  const lines = dmesg.split('\n').filter(l => pattern.test(l)).length
  return lines === 0 ? [] : [`${lines} kernel lines about ${name}`]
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

// The value of one `key : value` line of smart-log, digits only (6,536 -> 6536). A key is
// written with underscores and matched in any case, for `data_units_written` is printed as
// `Data Units Written` while `media_errors` keeps its underscore.
function field(log: string, key: string): number | undefined {
  const spelled = key.replaceAll('_', '[_ ]')
  const match = log.match(new RegExp(`^${spelled}\\s*:\\s*([\\d,]+)`, 'im'))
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

// Years since the card's MM/YYYY manufacturing date, "-" when it has none.
function manufactured(date: string): string {
  const [, month, year] = date.match(/^(\d{2})\/(\d{4})$/) ?? []
  return month ? years(now - Date.UTC(Number(year), Number(month) - 1, 1)) : '-'
}

function years(ms: number): string {
  return `${(ms / (365.25 * 24 * 3_600_000)).toFixed(1)} y`
}

function fills(written: number, size: number): string {
  return size > 0 ? `${(written / size).toFixed(1)}x` : '-'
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
