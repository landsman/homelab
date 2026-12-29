#!/bin/sh
# smart-health.sh: wear and writes from an A400's attributes, the newest
# finished self-test, and which disks it reads, on output captured from real
# disks. Silent mistakes worth catching: the normalized life value some firmware
# gets wrong, a running test taken for a result, an NVMe or unopenable disk read.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
rc=0
# report <0|1> <behaviour>
report() { if [ "$1" = 0 ]; then echo "ok   $2"; else echo "FAIL $2"; rc=1; fi; }
# smartctl -c of the A400 in gus, which runs self-tests, and of the one in walter, which does not
can='Offline data collection
capabilities: 			 (0x11) SMART execute Offline immediate.
					Self-test supported.
					No Conveyance Self-test supported.
					No Selective Self-test supported.'
cannot='Offline data collection
capabilities: 			 (0x00) 	Offline data collection not supported.'
attrs='ID# ATTRIBUTE_NAME          FLAG     VALUE WORST THRESH TYPE      UPDATED  WHEN_FAILED RAW_VALUE
  9 Power_On_Hours          0x0032   100   100   000    Old_age   Always       -       12974
194 Temperature_Celsius     0x0022   029   050   000    Old_age   Always       -       29 (Min/Max 17/50)
231 SSD_Life_Left           0x0000   008   008   000    Old_age   Offline      -       90
233 Flash_Writes_GiB        0x0032   100   100   000    Old_age   Always       -       16885
241 Lifetime_Writes_GiB     0x0032   100   100   000    Old_age   Always       -       13143'
parse() { sh "$here/smart-health.sh" parse /dev/sda; }
# has <metric> <value> <behaviour>, lacks <text> <behaviour>, count <text> <n> <behaviour>
has() { r=0; echo "$out" | grep -qx "smart_health_$1{disk=\"/dev/sda\"} $2" || r=1; report $r "$3"; }
lacks() { r=0; echo "$out" | grep -q "$1" && r=1; report $r "$2"; }
count() { r=0; [ "$(echo "$out" | grep -c "$1")" = "$2" ] || r=1; report $r "$3"; }

out=$(printf '%b\n%s\nNo self-tests have been logged.  [To run self-tests, use: smartctl -t]\n' "$can" "$attrs" | parse)
has life_left_percent 90 "life left is the raw value, not the normalized 008"
has host_written_bytes 14112188792832 "host writes are in bytes"
has flash_written_bytes 18130130698240 "flash writes are in bytes"
has selftest_hours 0 "a disk never tested reads as tested at hour 0"
lacks selftest_failed "a disk never tested is not a failed test"

log='Num  Test_Description    Status                  Remaining  LifeTime(hours)  LBA_of_first_error
# 1  Extended offline    Self-test routine in progress 90%     12980         -
# 2  Extended offline    Aborted by host               80%     12970         -
# 3  Extended offline    Completed: read failure       60%     12900         123456
# 4  Extended offline    Completed without error       00%     12800         -'
out=$(printf '%b\n%s\n%s\n' "$can" "$attrs" "$log" | parse)
has selftest_failed 1 "a read failure is a failed test"
has selftest_hours 12900 "the newest finished test counts, not a running or aborted one"
count selftest_hours 1 "one test is reported"
out=$(printf '%b\n%s\n# 1  Background short  Completed                   -   44463   - [-   -    -]\n' "$can" "$attrs" | parse)
has selftest_hours 0 "a log line whose hours are not a number is skipped, never printed"
out=$(printf '%b\n%s\n%s\n' "$can" "$attrs" "$(echo "$log" | sed '2,4d')" | parse)
has selftest_failed 0 "a clean test passes"

out=$(printf '%b\n%s\nNo self-tests have been logged.  [To run self-tests, use: smartctl -t]\n' "$cannot" "$attrs" | parse)
lacks selftest "a disk that runs no self-test reports none, so it is never overdue"
has life_left_percent 90 "and its wear is still read"
out=$(printf '%s\n%s\n' "$(printf '%b' "$can" | grep -v '^[[:space:]]*Self-test supported')" "$attrs" | parse)
lacks selftest "No Conveyance Self-test supported alone is not support"

cat > "$tmp/smartctl" <<'STUB'
#!/bin/sh
echo '/dev/sda -d sat # /dev/sda [SAT], ATA device'
echo '/dev/nvme0 -d nvme # /dev/nvme0, NVMe device'
echo '# /dev/sdb -d sat # /dev/sdb [SAT], open failed: No such device'
echo '/dev/sdc -d scsi # /dev/sdc, SCSI device'
echo '/dev/sdd -d sat,12 # /dev/sdd [USB bridge], ATA device'
STUB
chmod +x "$tmp/smartctl"
out=$(PATH="$tmp:$PATH" sh "$here/smart-health.sh" disks)
r=0; [ "$out" = "$(printf '/dev/sda sat\n/dev/sdd sat,12')" ] || r=1; report $r "only ATA disks it could open are read, not NVMe or SCSI"
printf '#!/bin/sh\nexit 1\n' > "$tmp/smartctl"
r=0; PATH="$tmp:$PATH" sh "$here/smart-health.sh" disks > /dev/null 2>&1 && r=1
report $r "a scan that fails fails, rather than listing no disks"
exit $rc
