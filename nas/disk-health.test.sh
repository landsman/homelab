#!/usr/bin/env bash
# Tests what disk-health.sh would get wrong silently: a drive with a warning or media errors read as fine,
# a smart-log that did not print (no root) read as "no problem", a worn or hot drive passing,
# an SD card with ext4 errors passing, and one bad disk hidden behind a good one. nvme and dmesg are stubs on PATH;
# /sys is a folder in a temp dir. Nothing reaches a real disk.
set -euo pipefail

script="$(cd "$(dirname "$0")" && pwd)/disk-health.sh"
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
rc=0

check() {
  if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; rc=1; fi
}

# a smart-log as nvme-cli prints it, with the counters overridable
# shellcheck disable=SC2329 # the nvme stub sources this file and calls it
log() {
  cat <<LOG
critical_warning                    : ${WARN:-0}
temperature                         : ${TEMP:-38} °C (311 K)
available_spare                     : ${SPARE:-100}%
available_spare_threshold           : 5%
percentage_used                     : ${USED:-3}%
data_units_written                  : 12,345,678 (6.32 TB)
media_errors                        : ${MEDIA:-0}
LOG
}

mkdir -p "$t/bin" "$t/sys/block/nvme0n1/device" "$t/sys/block/nvme1n1/device" "$t/sys/block/mmcblk0/device" "$t/sys/fs/ext4/mmcblk0p2"
echo "KINGSTON SNV3S2000G" >"$t/sys/block/nvme0n1/device/model"
echo "KINGSTON SNV3S2000G" >"$t/sys/block/nvme1n1/device/model"
echo USD00 >"$t/sys/block/mmcblk0/device/name"
echo 03/2025 >"$t/sys/block/mmcblk0/device/date"
echo 0 >"$t/sys/fs/ext4/mmcblk0p2/errors_count"
echo 3225420201 >"$t/sys/fs/ext4/mmcblk0p2/lifetime_write_kbytes"

# nvme: the second drive's log comes from BAD_* variables, the first from the plain ones; NVME_FAIL prints an error instead
cat >"$t/bin/nvme" <<'STUB'
#!/usr/bin/env bash
[ -z "${NVME_FAIL:-}" ] || { echo "Permission denied"; exit 1; }
case "$2" in
  *nvme1n1) [ -z "${BAD_WARN:-}" ] || WARN=$BAD_WARN; [ -z "${BAD_MEDIA:-}" ] || MEDIA=$BAD_MEDIA ;;
esac
. "$LOGFN"
log
STUB
cat >"$t/bin/dmesg" <<'STUB'
#!/usr/bin/env bash
[ -z "${DMESG:-}" ] || echo "$DMESG"
STUB
chmod +x "$t/bin/nvme" "$t/bin/dmesg"
# the nvme stub sources the same log() the test uses
{ echo '#!/usr/bin/env bash'; sed -n '/^log() {/,/^}/p' "$0"; } >"$t/logfn"

# shellcheck disable=SC2329 # called from the eval strings of check
run() { PATH="$t/bin:$PATH" SYS="$t/sys" DEV=/dev LOGFN="$t/logfn" "$script" "$@"; }

check "healthy drives and card pass" "run check >'$t/out'"
check "it prints the verdict" "grep -q 'all disks ok' '$t/out'"
check "it reports the card's writes" "grep -q 'written so far: 3076 GiB' '$t/out'"

check "a critical warning fails" "! WARN=4 run check >'$t/out' && grep -q 'critical warning bitmap is 4' '$t/out'"
check "media errors on the second drive fail, the first being fine" "! BAD_MEDIA=2 run check >'$t/out' && grep -q '2 media errors' '$t/out'"
check "a worn drive fails" "! USED=85 run check >/dev/null"
check "79 % worn still passes" "USED=79 run check >/dev/null"
check "a hot drive fails" "! TEMP=75 run check >/dev/null"
check "spare under its threshold fails" "! SPARE=4 run check >/dev/null"
check "a smart-log that did not print is a failure, not a pass" "! NVME_FAIL=1 run check >'$t/out' && grep -q 'smart-log failed' '$t/out'"
check "kernel I/O errors for a drive fail" "! DMESG='nvme0n1: I/O error, dev nvme0n1' run check >/dev/null"

echo 7 >"$t/sys/fs/ext4/mmcblk0p2/errors_count"
check "ext4 errors on the card fail" "! run check >'$t/out' && grep -q '7 ext4 errors' '$t/out'"
echo 0 >"$t/sys/fs/ext4/mmcblk0p2/errors_count"
rm "$t/sys/fs/ext4/mmcblk0p2/errors_count"
check "a missing ext4 counter is a failure" "! run check >/dev/null"

check "an unknown subcommand is refused" "! run nope 2>/dev/null"
exit "$rc"
