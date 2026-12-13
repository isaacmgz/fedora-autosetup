#!/usr/bin/env bash
# =============================================================================
# tools/diagnose-suspend.sh — Collect evidence after an unexpected suspend,
#                             freeze or reboot. Read-only: changes nothing.
# =============================================================================
#
# USAGE:
#   tools/diagnose-suspend.sh            # look at the current boot (suspend)
#   tools/diagnose-suspend.sh --previous # look at the previous boot
#                                        # (use this if the PC froze/rebooted)
#
# Writes a report to ~/suspend-report-<date>.txt and prints a short summary.
# Skim the report before sharing it: it contains hostnames, Wi-Fi names and
# app names from your logs, but no passwords.
#
# HOW TO READ IT (what each finding usually means):
#   - "PM: suspend entry" right after "Lid closed" / "Power key pressed"
#        → a hardware button or the lid triggered it.
#   - powerdevil / "idle" / no input before the suspend
#        → KDE's idle timer (System Settings → Power Management).
#   - "battery ... critical" / upower warning level critical
#        → low-battery action.
#   - systemd-oomd "Killed" or kernel "Out of memory"
#        → RAM pressure killed apps; the desktop may freeze but it is NOT a suspend.
#   - previous boot ends abruptly with no "PM:" or shutdown lines
#        → a hard freeze/crash (GPU driver, firmware, hardware), not a suspend.
# =============================================================================
set -uo pipefail
IFS=$'\n\t'

BOOT="0"
[[ "${1:-}" == "--previous" ]] && BOOT="-1"

REPORT="${HOME}/suspend-report-$(date +%Y%m%d-%H%M%S).txt"
umask 077

# Journal access: Fedora lets users in 'wheel' read the system journal.
# If this user can't, fall back to sudo (asked once, before the report starts).
JCTL=(journalctl --no-pager -o short-iso)
if [[ -z "$(journalctl -b 0 -n 1 -q --system 2>/dev/null)" ]]; then
  echo "Your user can't read the system journal; sudo is needed for this report."
  sudo -v || { echo "sudo failed — aborting."; exit 1; }
  JCTL=(sudo journalctl --no-pager -o short-iso)
fi

section() { printf '\n===== %s =====\n' "$*"; }
run() { printf '$ %s\n' "$*"; "$@" 2>&1 || true; }

{
  section "System"
  run cat /etc/os-release
  run uname -r
  run uptime
  run journalctl --list-boots --no-pager -q

  section "Memory and swap (now)"
  run free -h
  run swapon --show
  run zramctl
  run cat /proc/pressure/memory
  run systemctl is-active systemd-oomd
  run oomctl

  section "Sleep configuration"
  run cat /sys/power/mem_sleep
  run systemd-analyze cat-config systemd/logind.conf
  run systemd-analyze cat-config systemd/sleep.conf
  run systemd-inhibit --list --no-pager
  if [[ -f "${HOME}/.config/powerdevilrc" ]]; then
    printf '$ cat ~/.config/powerdevilrc  (KDE power settings; empty = defaults)\n'
    cat "${HOME}/.config/powerdevilrc"
  else
    echo "${HOME}/.config/powerdevilrc not found → KDE power management uses its defaults"
  fi

  section "Battery / power source"
  if command -v upower &>/dev/null; then
    for dev in $(upower -e 2>/dev/null | grep -E 'battery|line_power|DisplayDevice'); do
      upower -i "${dev}" 2>/dev/null | grep -E 'native-path|state|percentage|warning-level|online|time to empty' || true
    done
  else
    echo "upower not installed"
  fi

  section "Suspend / wake / power events (boot ${BOOT})"
  "${JCTL[@]}" -b "${BOOT}" 2>/dev/null | grep -iE \
    'PM: suspend|PM: hibernat|PM: resume|suspend entry|suspend exit|systemd-sleep|Suspending system|System returned from sleep|Lid (closed|opened)|Power key|Suspend key|Sleep key|powerdevil|idle|battery.*critical|critical.*battery|Entering sleep|ACPI.*wake|thermal|Critical temperature|shutting down' \
    | tail -n 120 || true

  section "logind and sleep units (boot ${BOOT})"
  "${JCTL[@]}" -b "${BOOT}" -u systemd-logind -u systemd-suspend.service -u systemd-hibernate.service \
    -u systemd-suspend-then-hibernate.service 2>/dev/null | tail -n 80 || true

  section "Memory pressure / OOM kills (boot ${BOOT})"
  "${JCTL[@]}" -b "${BOOT}" -u systemd-oomd 2>/dev/null | tail -n 40 || true
  "${JCTL[@]}" -b "${BOOT}" -k 2>/dev/null | grep -iE 'out of memory|oom-kill|Killed process|invoked oom-killer' | tail -n 40 || true

  section "Kernel errors (boot ${BOOT})"
  "${JCTL[@]}" -b "${BOOT}" -k -p err 2>/dev/null | tail -n 80 || true
  "${JCTL[@]}" -b "${BOOT}" -k 2>/dev/null | grep -iE 'mce|hardware error|edac|watchdog|hung_task|soft lockup|hard lockup|gpu hang|ring.*timeout|nvme.*(timeout|reset)|i915|amdgpu|nouveau|nvidia|xe ' \
    | tail -n 60 || true

  section "Last 60 lines of boot ${BOOT} (does it end in a clean shutdown or abruptly?)"
  "${JCTL[@]}" -b "${BOOT}" -n 60 2>/dev/null || true

  section "Hardware"
  run lscpu
  if command -v sensors &>/dev/null; then run sensors; else echo "lm_sensors not installed (sudo dnf install lm_sensors)"; fi
  run lspci -k -d ::0300
  run lspci -k -d ::0302
} > "${REPORT}" 2>&1

# ── Quick summary on screen ───────────────────────────────────────────────────
count() { grep -ciE "$1" "${REPORT}" || true; }
echo "Report written to: ${REPORT}"
echo
echo "Quick summary (boot ${BOOT}):"
echo "  Suspend entries          : $(count 'PM: suspend entry|Suspending system')"
echo "  Lid closed events        : $(count 'Lid closed')"
echo "  Power/sleep key presses  : $(count 'Power key|Suspend key|Sleep key')"
echo "  Battery critical messages: $(count 'battery.*critical|critical.*battery|warning-level: *critical')"
echo "  OOM kills (oomd/kernel)  : $(count 'Killed|oom-kill|Out of memory')"
echo "  Kernel lockups/GPU hangs : $(count 'soft lockup|hard lockup|hung_task|gpu hang|ring.*timeout')"
echo
echo "Open it with:  less ${REPORT}"
