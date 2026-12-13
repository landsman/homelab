// What disk-health.ts would get wrong silently: a drive with a warning or media errors read as
// fine, a smart-log that did not print (no root) read as "no problem", a worn or hot drive
// passing, an SD card with ext4 errors passing, and one bad disk hidden behind a good one.
//
// No disk and no root: `nvme` and `dmesg` are stubs on PATH, /sys is a folder in a temp dir.
import { afterAll, beforeEach, expect, test } from 'bun:test'
import { chmodSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

const script = join(import.meta.dir, 'disk-health.ts')
const dir = mkdtempSync(join(tmpdir(), 'disk-health-'))
afterAll(() => rmSync(dir, { recursive: true }))
const sys = join(dir, 'sys')
const ext4 = join(sys, 'fs/ext4/mmcblk0p2')

// A smart-log as nvme-cli prints it, with its mixed spellings (`Data Units Written`, `media_errors`)
// and a second sensor that is hotter than the composite one, which is not the drive's temperature.
const smartLog = (counter: Record<string, string>) =>
  [
    `critical_warning                    : ${counter.warning ?? 0}`,
    `temperature                         : ${counter.temp ?? 38} °C (311 K)`,
    `available_spare                     : ${counter.spare ?? 100}%`,
    `available_spare_threshold           : 5%`,
    `percentage_used                     : ${counter.used ?? 3}%`,
    `Data Units Written\t\t\t: 12,345,678 (6.32 TB)`,
    `Temperature Sensor 2           : 77°C (350 Kelvin)`,
    `media_errors                        : ${counter.media ?? 0}`,
    `power_on_hours                      : 12,536`,
  ].join('\n')

mkdirSync(join(dir, 'bin'))
writeFileSync(
  join(dir, 'bin', 'nvme'),
  `#!/bin/sh
[ -z "$NVME_FAIL" ] || { echo "Permission denied"; exit 1; }
case "$2" in
*nvme1n1) printf '%s\\n' "\${SECOND:-$FIRST}" ;;
*) printf '%s\\n' "$FIRST" ;;
esac
`
)
writeFileSync(join(dir, 'bin', 'dmesg'), `#!/bin/sh\n[ -z "$DMESG" ] || echo "$DMESG"\n`)
chmodSync(join(dir, 'bin', 'nvme'), 0o755)
chmodSync(join(dir, 'bin', 'dmesg'), 0o755)

beforeEach(() => {
  rmSync(sys, { recursive: true, force: true })
  for (const n of ['nvme0n1', 'nvme1n1']) {
    mkdirSync(join(sys, 'block', n, 'device'), { recursive: true })
    writeFileSync(join(sys, 'block', n, 'device/model'), 'KINGSTON SNV3S2000G\n')
    writeFileSync(join(sys, 'block', n, 'size'), '3907029168\n') // 2.0 TB
  }
  mkdirSync(join(sys, 'block/mmcblk0/device'), { recursive: true })
  writeFileSync(join(sys, 'block/mmcblk0/size'), '123633664\n') // 63.3 GB card
  writeFileSync(join(sys, 'block/mmcblk0/device/name'), 'USD00\n')
  writeFileSync(join(sys, 'block/mmcblk0/device/date'), '03/2025\n')
  mkdirSync(ext4, { recursive: true })
  writeFileSync(join(ext4, 'errors_count'), '0\n')
  writeFileSync(join(ext4, 'lifetime_write_kbytes'), '3225420201\n')
})

async function run(env: Record<string, string> = {}, ...args: string[]) {
  const proc = Bun.spawn(['bun', script, ...args], {
    env: {
      ...process.env,
      PATH: `${join(dir, 'bin')}:${process.env.PATH}`,
      SYS: sys,
      DEV: '/dev',
      FIRST: smartLog({}),
      NVME_FAIL: '',
      DMESG: '',
      NOW: '2026-12-13T00:00:00Z',
      ...env,
    },
    stdout: 'pipe',
    stderr: 'pipe',
  })
  const [out, code] = await Promise.all([new Response(proc.stdout).text(), proc.exited])
  return { out, code }
}

test('healthy drives and card pass, and the card writes are reported', async () => {
  const { out, code } = await run()
  expect(code).toBe(0)
  expect(out).toContain('all disks ok')
  expect(out).toContain('3.3 TB')
  expect(out).toContain('KINGSTON SNV3S2000G')
  expect(out.split('\n')[0]).toMatch(
    /^DISK\s+KIND\s+MODEL\s+SIZE\s+STATUS\s+TEMP\s+WORN\s+SPARE\s+MEDIA ERR\s+WRITTEN\s+FILLS\s+POWER ON\s+AGE$/
  )
  expect(out).toMatch(
    /nvme0n1\s+NVMe\s+KINGSTON SNV3S2000G\s+2\.0 TB\s+ok\s+38°C\s+3%\s+100%\s+0\s+6\.3 TB\s+3\.2x\s+12,536 h\s+1\.4 y/
  )
})

test('the card is aged from its manufacturing date, the drives from their powered hours', async () => {
  const { out } = await run()
  expect(out).toMatch(/mmcblk0p2\s+SD.*\s1\.8 y\s*$/m)
  expect(out).toContain('AGE: NVMe = time powered')
})

test('a critical warning fails', async () => {
  const { out, code } = await run({ FIRST: smartLog({ warning: '4' }) })
  expect(code).toBe(1)
  expect(out).toContain('critical warning bitmap is 4')
})

test('media errors on the second drive fail, the first being fine', async () => {
  const { out, code } = await run({ SECOND: smartLog({ media: '2' }) })
  expect(code).toBe(1)
  expect(out).toContain('nvme1n1: 2 media errors')
  expect(out).toMatch(/nvme0n1\s+NVMe.*\sok\s/)
})

test('wear fails at 80 %, not at 79 %', async () => {
  expect((await run({ FIRST: smartLog({ used: '79' }) })).code).toBe(0)
  expect((await run({ FIRST: smartLog({ used: '80' }) })).code).toBe(1)
})

test('a hot drive fails', async () => {
  expect((await run({ FIRST: smartLog({ temp: '75' }) })).code).toBe(1)
})

test('spare under its threshold fails', async () => {
  expect((await run({ FIRST: smartLog({ spare: '4' }) })).code).toBe(1)
})

test('a smart-log that did not print is a failure, not a pass', async () => {
  const { out, code } = await run({ NVME_FAIL: '1' })
  expect(code).toBe(1)
  expect(out).toContain('nvme0n1: nvme smart-log failed')
})

test('a smart-log with no counters is a failure', async () => {
  expect((await run({ FIRST: 'something else' })).code).toBe(1)
})

test('kernel I/O errors for a drive fail', async () => {
  const { code } = await run({ DMESG: 'nvme0n1: I/O error, dev nvme0n1' })
  expect(code).toBe(1)
})

test('ext4 errors on the card fail', async () => {
  writeFileSync(join(ext4, 'errors_count'), '7\n')
  const { out, code } = await run()
  expect(code).toBe(1)
  expect(out).toContain('mmcblk0p2: 7 ext4 errors')
})

test('a missing ext4 counter is a failure', async () => {
  rmSync(join(ext4, 'errors_count'))
  expect((await run()).code).toBe(1)
})

test('an argument is refused', async () => {
  expect((await run({}, 'nope')).code).toBe(2)
})
