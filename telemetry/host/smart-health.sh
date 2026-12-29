#!/bin/sh
set -eu

#
# PURPOSE: what Debian's smartmon collector leaves out for SATA SSDs: wear
# (SSD_Life_Left), bytes written, and the last self-test's result. Written for
# node-exporter's textfile collector; host/node-exporter.sh installs it with a
# timer every 15 minutes and a weekly long self-test.
#
# Subcommands:
#   collect    (default) write the metrics file, as root
#   selftest   start a long self-test on every SATA disk, as root
#   disks      list the SATA disks it reads, as "<device> <type>"
#   parse <disk>  read `smartctl -c -A -l selftest` output on stdin, print metrics
#
# ponytail: the attribute names are the Kingston/Phison ones the cluster's A400s
# use; another vendor's disk adds its own name to parse().
# NVMe is left out: its wear and errors come from the packaged nvme collector.
#

OUT="${SMART_HEALTH_OUT:-/var/lib/prometheus/node-exporter/smart-health.prom}"

parse() {
  awk -v d="$1" '
    function m(name, v) { printf "smart_health_%s{disk=\"%s\"} %s\n", name, d, v }
    $2 == "SSD_Life_Left" { m("life_left_percent", $10) }
    $2 == "Lifetime_Writes_GiB" { m("host_written_bytes", sprintf("%.0f", $10 * 1073741824)) }
    $2 == "Flash_Writes_GiB" { m("flash_written_bytes", sprintf("%.0f", $10 * 1073741824)) }
    # some A400s of the same model and firmware run no self-test at all: capabilities 0x00,
    # and -t fails with "scsi error aborted command";
    # for those nothing is printed, or the overdue alert would fire for good.
    # Not "No Conveyance Self-test supported.", which contains the same words
    /^[ \t]*Self-test supported\./ { can = 1 }
    # the newest finished test; one still running or cut short says nothing yet
    /^# *[0-9]+ / && !done {
      # hours that are not a number (a SCSI log has "-") would make node-exporter refuse the whole file
      if ($0 ~ /in progress|Aborted|Interrupted/ || $(NF - 1) !~ /^[0-9]+$/) next
      done = 1
      failed = ($0 ~ /Completed without error/) ? 0 : 1
      hours = $(NF - 1)
    }
    # never tested reads as tested at hour 0, so the overdue alert sees it
    END {
      if (!can) exit
      if (done) m("selftest_failed", failed)
      m("selftest_hours", done ? hours : 0)
    }'
}

# ATA disks as "<device> <type>"; --scan-open, as the packaged collector: plain --scan types a SATA disk "scsi", which hides its attributes
disks() {
  # its own step, so a scan that fails fails here and not silently inside a pipe
  scan=$(smartctl --scan-open)
  echo "$scan" | while read -r dev _ type _; do
    # a disk it could not open comes as a line starting with "#"; only ATA disks,
    # direct or behind a USB bridge, have the attributes and self-test log parse() reads
    case "$dev $type" in /dev/*" "sat* | /dev/*" "ata | /dev/*" "usb* | /dev/*" "snt*) echo "$dev $type" ;; esac
  done
}

# the list first: piped straight into the loop, a failed scan would write an
# empty file whose fresh mtime hides it from DiskDataStale
collect() {
  list=$(disks)
  tmp="$OUT.$$"
  echo "$list" | while read -r dev type; do
    [ -n "$dev" ] || continue
    # smartctl's exit code is a bitmask of disk findings, not a failure to read
    smartctl -c -A -l selftest -d "$type" "$dev" | parse "$dev"
  done > "$tmp"
  mv "$tmp" "$OUT"
}

selftest() {
  list=$(disks)
  echo "$list" | while read -r dev type; do
    [ -n "$dev" ] || continue
    smartctl -t long -d "$type" "$dev" > /dev/null || echo "$dev: no self-test started, one may be running already"
  done
}

case "${1:-collect}" in
  parse) parse "${2:?usage: $0 parse <disk>}" ;;
  disks) disks ;;
  collect | selftest)
    [ "$(id -u)" -eq 0 ] || { echo "run as root"; exit 1; }
    "${1:-collect}" ;;
  *) echo "usage: $0 [collect|selftest|disks|parse <disk>]"; exit 1 ;;
esac
