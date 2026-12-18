// What disk-health.ts would get wrong silently, and every one of these is a false "all disks ok":
// a drive with a warning, media errors, wear or heat read as fine (a hex warning bitmap read as 0
// included); a smart-log or dmesg that could not be read; a drive that is gone, so the RAID0 is
// half there; a failing array or filesystem on it; a kernel error under the controller's name, not
// the drive's; and the opposite, a normal mount line (`errors=remount-ro`) failing the SD card.
//
// No disk and no root: `nvme`, `sudo` and `dmesg` are stubs, /sys is a folder in a temp dir.
import { afterAll, beforeEach, expect, test } from 'bun:test'
import { chmodSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

const script = join(import.meta.dir, 'disk-health.ts')
const dir = mkdtempSync(join(tmpdir(), 'disk-health-'))
afterAll(() => rmSync(dir, { recursive: true }))
const sys = join(dir, 'sys')
const ext4 = join(sys, 'fs/ext4/mmcblk0p2')
const mdExt4 = join(sys, 'fs/ext4/md0')

// A smart-log as nvme-cli prints it, with its mixed spellings (`Data Units Written`, `media_errors`)
// and a second sensor that is hotter than the composite one, which is not the drive's temperature.
const smartLog = (counter: Record<string, string>) =>
  [
    `critical_warning                    : ${counter.warning ?? 0}`,
    `temperature                         : ${counter.temp ?? 38}°C (311 Kelvin)`,
    `available_spare                     : ${counter.spare ?? 100}%`,
    `available_spare_threshold           : ${counter.threshold ?? 5}%`,
    `percentage_used                     : ${counter.used ?? 3}%`,
    `Data Units Written\t\t\t: 12,345,678 (6.32 TB)`,
    `Temperature Sensor 2           : 77°C (350 Kelvin)`,
    `media_errors                        : ${counter.media ?? 0}`,
    `power_on_hours                      : 12,536`,
  ].join('\n')

mkdirSync(join(dir, 'bin'))
const stub = (name: string, body: string) => {
  writeFileSync(join(dir, 'bin', name), `#!/bin/sh\n${body}\n`)
  chmodSync(join(dir, 'bin', name), 0o755)
}
// nvme: FIRST is the log of nvme0n1, SECOND (else FIRST) of nvme1n1; a failure speaks on stderr, as nvme-cli does
stub(
  'nvme',
  `[ -z "$NVME_FAIL" ] || { echo "Permission denied" >&2; exit 1; }
[ -z "$NVME_EMPTY" ] || exit 0
case "$2" in *nvme1n1) printf '%s\\n' "\${SECOND:-$FIRST}" ;; *) printf '%s\\n' "$FIRST" ;; esac`
)
// sudo: runs what follows -n, or refuses as sudo does without a rule or a password
stub(
  'sudo',
  `[ -z "$SUDO_REFUSE" ] || { echo "sudo: a password is required" >&2; exit 1; }
shift; exec "$@"`
)
stub(
  'dmesg',
  `[ -z "$DMESG_FAIL" ] || { echo "dmesg: read kernel buffer failed: Operation not permitted" >&2; exit 1; }
[ -z "$DMESG" ] || printf '%s\\n' "$DMESG"`
)

beforeEach(() => {
  rmSync(sys, { recursive: true, force: true })
  for (const n of ['nvme0n1', 'nvme1n1']) {
    mkdirSync(join(sys, 'block', n, 'device'), { recursive: true })
    writeFileSync(join(sys, 'block', n, 'device/model'), 'KINGSTON SNV3S2000G\n')
    writeFileSync(join(sys, 'block', n, 'size'), '3907029168\n') // 2.0 TB
  }
  mkdirSync(join(sys, 'block/md0/md'), { recursive: true })
  writeFileSync(join(sys, 'block/md0/md/level'), 'raid0\n')
  writeFileSync(join(sys, 'block/md0/md/array_state'), 'clean\n')
  writeFileSync(join(sys, 'block/md0/size'), '7813525504\n')
  mkdirSync(mdExt4, { recursive: true })
  writeFileSync(join(mdExt4, 'errors_count'), '0\n')
  writeFileSync(join(mdExt4, 'lifetime_write_kbytes'), '9141547993\n')
  mkdirSync(join(sys, 'block/mmcblk0/device'), { recursive: true })
  writeFileSync(join(sys, 'block/mmcblk0/size'), '123633664\n') // 63.3 GB card
  writeFileSync(join(sys, 'block/mmcblk0/device/name'), 'USD00\n')
  writeFileSync(join(sys, 'block/mmcblk0/device/date'), '03/2025\n')
  mkdirSync(ext4, { recursive: true })
  writeFileSync(join(ext4, 'errors_count'), '0\n')
  writeFileSync(join(ext4, 'lifetime_write_kbytes'), '3225420201\n')
})

// Runs the script as a process, with the stubs first on PATH; `env` overrides the defaults.
async function run(env: Record<string, string> = {}, ...args: string[]) {
  const proc = Bun.spawn([process.execPath, script, ...args], {
    cwd: env.DISK_HEALTH_SYS === '' ? join(dir, 'cwd') : undefined,
    env: {
      ...process.env,
      PATH: `${join(dir, 'bin')}:${process.env.PATH}`,
      DISK_HEALTH_SYS: sys,
      DISK_HEALTH_DEV: '/dev',
      DISK_HEALTH_NVME: join(dir, 'bin', 'nvme'),
      DISK_HEALTH_NOW: '2026-12-13T00:00:00Z',
      FIRST: smartLog({}),
      NVME_FAIL: '',
      NVME_EMPTY: '',
      SUDO_REFUSE: '',
      DMESG: '',
      DMESG_FAIL: '',
      ...env,
    },
    stdout: 'pipe',
    stderr: 'pipe',
  })
  const [out, code] = await Promise.all([new Response(proc.stdout).text(), proc.exited])
  return { out, code }
}

const fails = async (env: Record<string, string>, message: string) => {
  const { out, code } = await run(env)
  expect(out).toContain(message)
  expect(code).toBe(1)
}

test('healthy drives, array and card pass, with every column filled', async () => {
  const { out, code } = await run()
  expect(code).toBe(0)
  expect(out).toContain('all disks ok')
  expect(out.split('\n')[0]).toMatch(
    /^DISK\s+KIND\s+MODEL\s+SIZE\s+STATUS\s+TEMP\s+WORN\s+SPARE\s+MEDIA ERR\s+WRITTEN\s+FILLS\s+POWER ON\s+AGE$/
  )
  expect(out).toMatch(
    /nvme0n1\s+NVMe\s+KINGSTON SNV3S2000G\s+2\.0 TB\s+ok\s+38°C\s+3%\s+100%\s+0\s+6\.3 TB\s+3\.2x\s+12,536 h\s+1\.4 y/
  )
  expect(out).toMatch(/md0\s+RAID\s+raid0\s+4\.0 TB\s+ok\s+-\s+-\s+-\s+0\s+9\.4 TB\s+2\.3x/)
  expect(out).toMatch(
    /mmcblk0p2\s+SD\s+USD00 \(03\/2025\)\s+63\.3 GB\s+ok\s+-\s+-\s+-\s+0\s+3\.3 TB\s+52\.2x\s+-\s+1\.8 y/
  )
  expect(out).toContain('AGE: NVMe = time powered')
})

test('a critical warning fails, in decimal or in hex', async () => {
  await fails({ FIRST: smartLog({ warning: '4' }) }, 'nvme0n1: critical warning bitmap is 4')
  await fails({ FIRST: smartLog({ warning: '0x4' }) }, 'nvme0n1: critical warning bitmap is 4')
  await fails({ FIRST: smartLog({ warning: '0x10' }) }, 'bitmap is 16')
})

test('a counter with junk after the number is no value, so the drive is unreadable', async () => {
  await fails({ FIRST: smartLog({ media: '3abc' }) }, 'nvme0n1: smart-log has no readable counters')
})

test('media errors on the second drive fail it, not the first', async () => {
  const { out, code } = await run({ SECOND: smartLog({ media: '2' }) })
  expect(code).toBe(1)
  expect(out).toContain('nvme1n1: 2 media errors')
  expect(out).toMatch(/nvme0n1\s+NVMe.*\sok\s/)
})

test('wear fails at 80 %, not at 79 %', async () => {
  expect((await run({ FIRST: smartLog({ used: '79' }) })).code).toBe(0)
  await fails({ FIRST: smartLog({ used: '80' }) }, 'nvme0n1: 80% of rated endurance used')
})

test('temperature fails at 70, not at 69, and a negative one is read', async () => {
  expect((await run({ FIRST: smartLog({ temp: '69' }) })).code).toBe(0)
  await fails({ FIRST: smartLog({ temp: '70' }) }, 'nvme0n1: 70°C is too hot')
  expect((await run({ FIRST: smartLog({ temp: '-5' }) })).code).toBe(0)
})

test('spare under its threshold fails, equal to it passes', async () => {
  expect((await run({ FIRST: smartLog({ spare: '5' }) })).code).toBe(0)
  await fails({ FIRST: smartLog({ spare: '4' }) }, 'nvme0n1: spare 4% is under its 5% threshold')
})

test('a smart-log that could not be read is a failure with the reason, not a pass', async () => {
  await fails({ NVME_FAIL: '1' }, 'nvme0n1: nvme smart-log failed: Permission denied')
  expect((await run({ NVME_FAIL: '1' })).out).toMatch(
    /nvme0n1\s+NVMe\s+KINGSTON SNV3S2000G\s+2\.0 TB\s+FAIL/
  )
  await fails({ NVME_EMPTY: '1' }, 'nvme0n1: smart-log has no readable counters')
  await fails({ FIRST: 'something else' }, 'nvme0n1: smart-log has no readable counters')
})

test('a non-root run goes through sudo -n, and a refusal is a failure with its reason', async () => {
  if (process.getuid?.() === 0) return // as root there is no sudo to refuse
  await fails({ SUDO_REFUSE: '1' }, 'nvme0n1: nvme smart-log failed: sudo: a password is required')
})

test('a missing drive fails the check, however healthy the other is', async () => {
  rmSync(join(sys, 'block/nvme1n1'), { recursive: true })
  await fails({}, 'system: expected 2 NVMe drives, found 1')
})

test('no disk found at all is a failure, not "all disks ok"', async () => {
  const { out, code } = await run({ DISK_HEALTH_SYS: join(dir, 'nowhere') })
  expect(code).toBe(1)
  expect(out).toContain('system: expected 2 NVMe drives, found 0')
  // Empty is "not set", so /sys and never the cwd. What the host's /sys holds is its own business:
  // a CI runner can have two NVMe drives, so only the fake cwd's drive is asserted absent.
  mkdirSync(join(dir, 'cwd/block/nvme9n9/device'), { recursive: true })
  expect((await run({ DISK_HEALTH_SYS: '' })).out).not.toContain('nvme9n9')
})

test('a kernel I/O error fails the drive, the controller and the card, by either name', async () => {
  await fails(
    { DMESG: 'blk_update_request: I/O error, dev nvme0n1, sector 8' },
    'nvme0n1: 1 kernel lines'
  )
  await fails({ DMESG: 'nvme nvme1: I/O 5 QID 3 timeout, aborting' }, 'nvme1n1: 1 kernel lines')
  await fails({ DMESG: 'nvme nvme0: controller is down; will reset' }, 'nvme0n1: 1 kernel lines')
  await fails(
    { DMESG: 'mmc0: Timeout waiting for hardware interrupt' },
    'mmcblk0p2: 1 kernel lines'
  )
  await fails(
    { DMESG: 'mmcblk0: error -110 sending read/write command' },
    'mmcblk0p2: 1 kernel lines'
  )
  await fails({ DMESG: 'EXT4-fs error (device md0): ext4_find_entry' }, 'md0: 1 kernel lines')
})

test('a kernel error on one drive does not fail the other', async () => {
  const { out } = await run({ DMESG: 'blk_update_request: I/O error, dev nvme1n1, sector 8' })
  expect(out).toContain('nvme1n1: 1 kernel lines')
  expect(out).not.toContain('nvme0n1: 1 kernel lines')
})

test('a normal mount line is not an error, and nvme0n10 is not nvme0n1', async () => {
  const dmesg = [
    'EXT4-fs (mmcblk0p2): re-mounted. Opts: errors=remount-ro. Quota mode: none.',
    'blk_update_request: I/O error, dev nvme0n10, sector 8',
  ].join('\n')
  expect((await run({ DMESG: dmesg })).code).toBe(0)
})

test('a dmesg that could not be read is a failure, not silence', async () => {
  await fails({ DMESG_FAIL: '1' }, 'dmesg unreadable: dmesg: read kernel buffer failed')
})

test('a failing array fails it', async () => {
  writeFileSync(join(sys, 'block/md0/md/array_state'), 'inactive\n')
  const { out, code } = await run()
  expect(code).toBe(1)
  expect(out).toContain('md0: array state is inactive, not clean')
})

test('ext4 errors fail the card and the array', async () => {
  writeFileSync(join(ext4, 'errors_count'), '7\n')
  writeFileSync(join(mdExt4, 'errors_count'), '2\n')
  const { out, code } = await run()
  expect(code).toBe(1)
  expect(out).toContain('mmcblk0p2: 7 ext4 errors')
  expect(out).toContain('md0: 2 ext4 errors')
})

test('a missing or empty ext4 counter is a failure, not zero errors', async () => {
  rmSync(join(ext4, 'errors_count'))
  await fails({}, 'mmcblk0p2: no ext4 error counter')
  writeFileSync(join(ext4, 'errors_count'), '\n')
  await fails({}, 'mmcblk0p2: no ext4 error counter')
})

test('a card with no ext4 partition is a failure', async () => {
  rmSync(ext4, { recursive: true })
  await fails({}, 'mmcblk0: no ext4 partition found')
})

test('a card date that is not a past month gives no age', async () => {
  for (const date of ['00/2025', '13/2025', '01/2030', 'junk']) {
    writeFileSync(join(sys, 'block/mmcblk0/device/date'), `${date}\n`)
    expect((await run()).out).toMatch(/mmcblk0p2\s+SD.*\s-\s+-\s*$/m)
  }
})

test('an argument is refused', async () => {
  expect((await run({}, 'nope')).code).toBe(2)
})
