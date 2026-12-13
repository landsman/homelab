#!/usr/bin/env bash
# Health of the Pi's disks, on demand: the two NVMe drives of the RAID0 and the SD card.
# Needs root for `nvme smart-log` (nvme-cli, installed by telemetry/host/node-exporter.sh).
#
#   sudo nas/disk-health.sh [check]   every disk; exit 1 when any needs attention
#   nas/disk-health.sh nvme <log>     judge a saved `nvme smart-log` output (what check runs per drive)
#   nas/disk-health.sh sd <ext4dir>   judge /sys/fs/ext4/<partition> of the SD card
#
# An SD card has no SMART, so it is judged by what the kernel counts: ext4 errors,
# and the kernel's I/O errors for it. Its writes are only reported, nothing says how many it has left.
# RAID0 has no redundancy: one failing drive loses the array, so a NVMe warning is urgent.
# SYS and DEV are where /sys and /dev are read from, so a test can point them at a folder.
set -euo pipefail

SYS=${SYS:-/sys}
DEV=${DEV:-/dev}
WEAR_WARN=80 # % of rated endurance used
TEMP_WARN=70 # °C

# value of one `key : value` line of smart-log, digits only (6,536 -> 6536)
field() { sed -n "s/^$1[[:space:]]*:[[:space:]]*//p" "$2" | head -n1 | sed 's/[^0-9].*//; s/,//g'; }

nvme_judge() {
  local log=$1 bad=0 w t spare thr used media
  w=$(field critical_warning "$log")
  t=$(field temperature "$log")
  spare=$(field available_spare "$log")
  thr=$(field available_spare_threshold "$log")
  used=$(field percentage_used "$log")
  media=$(field media_errors "$log")
  [ -n "$w" ] && [ -n "$t" ] && [ -n "$spare" ] && [ -n "$thr" ] && [ -n "$used" ] && [ -n "$media" ] ||
    { echo "  FAIL smart-log has no readable counters"; return 1; }
  [ "$w" = 0 ] || { echo "  FAIL critical warning bitmap is $w, anything but 0 is a problem"; bad=1; }
  [ "$media" = 0 ] || { echo "  FAIL $media media errors"; bad=1; }
  [ "$spare" -ge "$thr" ] || { echo "  FAIL spare ${spare}% is under its ${thr}% threshold"; bad=1; }
  [ "$used" -lt "$WEAR_WARN" ] || { echo "  FAIL ${used}% of rated endurance used"; bad=1; }
  [ "$t" -lt "$TEMP_WARN" ] || { echo "  FAIL ${t}°C"; bad=1; }
  [ "$bad" = 0 ] && echo "  ok   warning 0, ${media} media errors, spare ${spare}%, ${used}% worn, ${t}°C"
  return "$bad"
}

sd_judge() {
  local dir=$1 errors kb
  errors=$(cat "$dir/errors_count" 2>/dev/null) || { echo "  FAIL no ext4 error counter in $dir"; return 1; }
  kb=$(cat "$dir/lifetime_write_kbytes" 2>/dev/null || echo 0)
  echo "  written so far: $((kb / 1048576)) GiB"
  [ "$errors" = 0 ] || { echo "  FAIL $errors ext4 errors"; return 1; }
  echo "  ok   no ext4 errors"
}

# the kernel's own I/O errors for a device name, from the ring buffer
kernel_errors() { dmesg 2>/dev/null | grep -ciE "$1.*(I/O error|timeout|reset|error)" || true; }

check() {
  local rc=0 d name log n part
  for d in "$SYS"/block/nvme*n1; do
    [ -e "$d" ] || continue
    name=${d##*/}
    echo "$name  $(tr -s ' ' <"$d/device/model" 2>/dev/null)"
    log=$(mktemp)
    if nvme smart-log "$DEV/$name" >"$log" 2>&1; then nvme_judge "$log" || rc=1
    else echo "  FAIL nvme smart-log failed (root? nvme-cli?): $(head -n1 "$log")"; rc=1; fi
    rm -f "$log"
    n=$(kernel_errors "$name")
    [ "$n" = 0 ] || { echo "  FAIL $n kernel lines about $name"; rc=1; }
  done
  for d in "$SYS"/block/mmcblk[0-9]; do
    [ -e "$d" ] || continue
    name=${d##*/}
    echo "$name  SD card $(cat "$d/device/name" 2>/dev/null) made $(cat "$d/device/date" 2>/dev/null)"
    for part in "$SYS"/fs/ext4/"$name"p*; do
      [ -e "$part" ] || continue
      echo " ${part##*/}"
      sd_judge "$part" || rc=1
    done
    n=$(kernel_errors "$name")
    [ "$n" = 0 ] || { echo "  FAIL $n kernel lines about $name"; rc=1; }
  done
  [ "$rc" = 0 ] && echo "all disks ok" || echo "a disk needs attention"
  return "$rc"
}

case "${1:-check}" in
  check) check ;;
  nvme) nvme_judge "$2" ;;
  sd) sd_judge "$2" ;;
  *) echo "usage: $0 [check | nvme <smart-log file> | sd <ext4 dir>]" >&2; exit 2 ;;
esac
