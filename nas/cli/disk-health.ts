#!/usr/bin/env bun
// Health of the Pi's disks, on demand: the two NVMe drives of the RAID0 and the SD card.
// Needs root for `nvme smart-log` (nvme-cli, installed by telemetry/host/node-exporter.sh).
//
// usage:
//   sudo bun nas/cli/disk-health.ts
//       every disk; exit 1 when any needs attention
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

if (process.argv.length > 2) {
  console.error('usage: sudo bun nas/cli/disk-health.ts')
  process.exit(2)
}
const ok = await check()
console.log(ok ? 'all disks ok' : 'a disk needs attention')
process.exit(ok ? 0 : 1)

async function check(): Promise<boolean> {
  const results: boolean[] = []
  for (const name of disks(/^nvme\d+n1$/)) {
    console.log(`${name}  ${read(join(sys, 'block', name, 'device/model'))?.replace(/\s+/g, ' ')}`)
    const log = await $`nvme smart-log ${join(dev, name)}`.nothrow().quiet()
    const verdict =
      log.exitCode === 0
        ? judgeNvme(log.text())
        : fail(`nvme smart-log failed (root? nvme-cli?): ${log.text().split('\n')[0]}`)
    results.push(report(verdict), await kernelErrors(name))
  }
  for (const name of disks(/^mmcblk\d+$/)) {
    const card = join(sys, 'block', name, 'device')
    console.log(`${name}  SD card ${read(join(card, 'name'))} made ${read(join(card, 'date'))}`)
    for (const part of readdirSafe(join(sys, 'fs/ext4')).filter(p => p.startsWith(`${name}p`))) {
      console.log(` ${part}`)
      results.push(report(judgeSd(join(sys, 'fs/ext4', part))))
    }
    results.push(await kernelErrors(name))
  }
  return results.every(Boolean)
}

// Functions, not consts: check() runs from the top, before a const below would exist.
// What one disk says, as lines to print; `ok` is false when any line is a failure.
type Verdict = { ok: boolean; lines: string[] }
function fail(...lines: string[]): Verdict {
  return { ok: false, lines: lines.map(l => `FAIL ${l}`) }
}

function judgeNvme(log: string): Verdict {
  const warning = field(log, 'critical_warning')
  const temp = field(log, 'temperature')
  const spare = field(log, 'available_spare')
  const threshold = field(log, 'available_spare_threshold')
  const used = field(log, 'percentage_used')
  const media = field(log, 'media_errors')
  if ([warning, temp, spare, threshold, used, media].includes(undefined)) {
    return fail('smart-log has no readable counters')
  }
  const failures = [
    warning !== 0 && `critical warning bitmap is ${warning}, anything but 0 is a problem`,
    media !== 0 && `${media} media errors`,
    spare! < threshold! && `spare ${spare}% is under its ${threshold}% threshold`,
    used! >= 80 && `${used}% of rated endurance used`,
    temp! >= 70 && `${temp}°C`,
  ].filter((f): f is string => f !== false)
  return failures.length
    ? fail(...failures)
    : {
        ok: true,
        lines: [`ok   warning 0, ${media} media errors, spare ${spare}%, ${used}% worn, ${temp}°C`],
      }
}

function judgeSd(ext4Dir: string): Verdict {
  const errors = read(join(ext4Dir, 'errors_count'))
  if (errors === undefined) return fail(`no ext4 error counter in ${ext4Dir}`)
  const written = `written so far: ${Math.floor(Number(read(join(ext4Dir, 'lifetime_write_kbytes')) ?? 0) / 1048576)} GiB`
  return Number(errors) === 0
    ? { ok: true, lines: [written, 'ok   no ext4 errors'] }
    : { ok: false, lines: [written, `FAIL ${Number(errors)} ext4 errors`] }
}

function report({ ok, lines }: Verdict): boolean {
  for (const line of lines) console.log(`  ${line}`)
  return ok
}

// The kernel's own I/O errors for a device name, from the ring buffer.
async function kernelErrors(name: string): Promise<boolean> {
  const dmesg = (await $`dmesg`.nothrow().quiet()).text()
  const pattern = new RegExp(`${name}.*(I/O error|timeout|reset|error)`, 'i')
  const lines = dmesg.split('\n').filter(l => pattern.test(l)).length
  return lines === 0 || report(fail(`${lines} kernel lines about ${name}`))
}

// The value of one `key : value` line of smart-log, digits only (6,536 -> 6536).
function field(log: string, key: string): number | undefined {
  const match = log.match(new RegExp(`^${key}\\s*:\\s*([\\d,]+)`, 'm'))
  return match ? Number(match[1]!.replaceAll(',', '')) : undefined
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
