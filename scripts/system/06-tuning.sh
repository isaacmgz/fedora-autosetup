#!/usr/bin/env bash
# =============================================================================
# scripts/system/06-tuning.sh — Speed and battery beyond RAM
# =============================================================================
#
# WHY THIS MODULE EXISTS:
#   RAM is only one part of how fast the laptop feels. Power profiles, services
#   started at boot, video decoding on the CPU instead of the GPU, and disk
#   upkeep all matter too. Fedora gets most of this right out of the box; this
#   module checks it on a fresh install and fills the gaps.
#
# STEPS (each asks first; undo commands in each section):
#   1. Power profile follows the charger: balanced on AC, battery-saving on
#      battery (tuned-ppd, Fedora's default power daemon)
#   2. Hardware video decoding on Intel graphics (full ffmpeg + intel-media-driver)
#   3. Boot services you may not use (one question each), incl. ABRT
#   4. Disk: Btrfs compression check, weekly TRIM
#   5. Firmware: automatic fwupd metadata refresh
#   6. Report: boot time, slowest services, heaviest apps (read-only)
#
# KDE animation speed is set in the theme module (scripts/desktop/01-paramo.sh).
# =============================================================================
set -euo pipefail
IFS=$'\n\t'

source "${LIB_DIR}/helpers.sh"
source "${LIB_DIR}/pkg.sh"

log_section "Tuning: power, video, boot, disk, firmware"

# =============================================================================
# 1. Power profile follows the charger (tuned-ppd)
# =============================================================================
# Fedora ships tuned + tuned-ppd as its power daemon. Newer tuned-ppd can switch
# profile by itself when the charger is plugged or unplugged, using
# battery_detection and a [battery] section in /etc/tuned/ppd.conf.
# Undo: sudo cp /etc/tuned/ppd.conf.bak-fedora-autosetup /etc/tuned/ppd.conf
#       sudo systemctl restart tuned-ppd
# -----------------------------------------------------------------------------
PPD_CONF="/etc/tuned/ppd.conf"
log_step "Power profile on battery vs. charger"
dnf_install_optional tuned tuned-ppd

battery_profile=""
for d in /usr/lib/tuned/profiles/balanced-battery /usr/lib/tuned/balanced-battery; do
  if [[ -d "${d}" ]]; then battery_profile="balanced-battery"; fi
done

if rpm_installed power-profiles-daemon; then
  log_warn "power-profiles-daemon is installed; it conflicts with tuned-ppd. Leaving power settings alone."
elif [[ ! -f "${PPD_CONF}" ]]; then
  log_skip "tuned-ppd config not found (${PPD_CONF})"
elif ! grep -q '^battery_detection' "${PPD_CONF}"; then
  log_skip "This tuned-ppd version has no battery_detection — choose profiles from the battery icon"
elif [[ -z "${battery_profile}" ]]; then
  log_skip "No balanced-battery tuned profile on this system"
elif grep -q '^battery_detection *= *true' "${PPD_CONF}" && grep -q '^\[battery\]' "${PPD_CONF}"; then
  log_skip "Battery switching already on"
elif "${DRY_RUN}"; then
  log_dry "Would set battery_detection=true and [battery] balanced=balanced-battery in ${PPD_CONF}"
elif confirm "Switch to a battery-saving profile automatically when unplugged?" --default-yes; then
  [[ -f "${PPD_CONF}.bak-fedora-autosetup" ]] || sudo cp "${PPD_CONF}" "${PPD_CONF}.bak-fedora-autosetup"
  sudo sed -i 's/^battery_detection *=.*/battery_detection=true/' "${PPD_CONF}"
  if ! grep -q '^\[battery\]' "${PPD_CONF}"; then
    printf '\n[battery]\n# Written by fedora-autosetup: on battery, "balanced" means balanced-battery\nbalanced=balanced-battery\n' \
      | sudo tee -a "${PPD_CONF}" > /dev/null
  fi
  sudo systemctl restart tuned-ppd || log_warn "Could not restart tuned-ppd — reboot to apply"
  log_success "Power profile now follows the charger"
else
  log_skip "Battery switching (declined)"
fi
systemctl is-active tuned-ppd &>/dev/null && log_info "Power daemon: tuned-ppd active (tuned-adm active shows the current profile)"

# =============================================================================
# 2. Hardware video decoding (Intel graphics)
# =============================================================================
# Fedora's ffmpeg-free leaves out H.264/HEVC; the browser and players then
# decode video on the CPU (hot laptop, shorter battery). RPM Fusion's full
# ffmpeg + intel-media-driver let the GPU do it (VA-API). Needs RPM Fusion,
# which the system module enables.
# Undo: sudo dnf swap ffmpeg ffmpeg-free --allowerasing
#       sudo dnf swap intel-media-driver libva-intel-media-driver --allowerasing
# -----------------------------------------------------------------------------
log_step "Hardware video decoding"
intel_gpu=false
if has_cmd lspci && grep -Eiq '(VGA|Display).*Intel' < <(lspci); then intel_gpu=true; fi

if ! rpm_installed rpmfusion-free-release; then
  log_skip "RPM Fusion not enabled (run the system module first)"
elif ! "${intel_gpu}"; then
  log_skip "No Intel GPU detected"
elif rpm_installed intel-media-driver && rpm_installed ffmpeg; then
  log_skip "Video decoding already set up"
elif "${DRY_RUN}"; then
  log_dry "Would swap ffmpeg-free → ffmpeg and install intel-media-driver libva-utils"
elif confirm "Let the Intel GPU decode video (full ffmpeg + intel-media-driver from RPM Fusion)?" --default-yes; then
  if rpm_installed ffmpeg-free; then
    sudo "${DNF_CMD}" swap -y ffmpeg-free ffmpeg --allowerasing || log_warn "ffmpeg swap failed"
  else
    dnf_install_optional ffmpeg
  fi
  # Fedora ships a reduced libva-intel-media-driver; RPM Fusion's
  # intel-media-driver is the full build and replaces it.
  if rpm_installed libva-intel-media-driver; then
    sudo "${DNF_CMD}" swap -y libva-intel-media-driver intel-media-driver --allowerasing \
      || log_warn "intel-media-driver swap failed"
  else
    dnf_install_optional intel-media-driver
  fi
  dnf_install_optional libva-utils
  log_success "VA-API ready — check with: vainfo"
  log_info "Brave: brave://gpu should list 'Video Decode: Hardware accelerated'."
else
  log_skip "Video decoding (declined)"
fi

# =============================================================================
# 3. Boot services you may not use
# =============================================================================
# Each one is only disabled if you say so. Undo: sudo systemctl enable --now <unit>
# -----------------------------------------------------------------------------
log_step "Services started at boot"

offer_disable() {
  local unit="$1" why="$2" default="${3:-}"
  if ! grep -q "^${unit}" < <(systemctl list-unit-files "${unit}" --no-legend 2>/dev/null); then
    return 0
  fi
  if ! systemctl is-enabled "${unit}" &>/dev/null; then
    log_skip "${unit} (already off)"
    return 0
  fi
  if "${DRY_RUN}"; then
    log_dry "Would offer to disable ${unit}"
    return 0
  fi
  if confirm "Turn off ${unit}? ${why}" ${default}; then
    sudo systemctl disable --now "${unit}" || log_warn "Could not disable ${unit}"
    log_success "${unit} off (undo: sudo systemctl enable --now ${unit})"
  else
    log_skip "${unit} (kept)"
  fi
}

# Waits for the network before finishing boot; a laptop doesn't need that.
offer_disable NetworkManager-wait-online.service "Boot stops waiting for Wi-Fi; nothing on a laptop needs it." --default-yes
# For SIM/4G modems; this laptop has none unless you plug a USB modem.
offer_disable ModemManager.service "Only needed for SIM/4G modems."
# Printing. cups.socket starts it on demand if something prints later.
offer_disable cups.service "Printing still works on demand through cups.socket."
# Bluetooth: keep it if you use earbuds, a mouse or a keyboard over Bluetooth.
offer_disable bluetooth.service "Keep it if you use Bluetooth earbuds, mouse or keyboard."

# ABRT (crash reporting) runs several watchers that together can hold ~0.5 GB.
# Turning them off only stops automatic crash reports; coredumps still go to
# the journal (coredumpctl list). Undo: sudo systemctl enable --now <unit>
abrt_units=()
for u in abrtd.service abrt-journal-core.service abrt-oops.service abrt-xorg.service abrt-vmcore.service; do
  if systemctl is-enabled "${u}" &>/dev/null; then abrt_units+=("${u}"); fi
done
if [[ ${#abrt_units[@]} -eq 0 ]]; then
  log_skip "ABRT crash reporting (not running)"
elif "${DRY_RUN}"; then
  log_dry "Would offer to disable: ${abrt_units[*]}"
elif confirm "Turn off ABRT crash reporting (${#abrt_units[@]} services, about 0.5 GB of RAM)?" --default-yes; then
  sudo systemctl disable --now "${abrt_units[@]}" || log_warn "Could not disable some ABRT units"
  log_success "ABRT off (crashes still listed by: coredumpctl list)"
else
  log_skip "ABRT (kept)"
fi

# =============================================================================
# 4. Disk: Btrfs compression and TRIM
# =============================================================================
log_step "Disk upkeep"
root_fs="$(findmnt -no FSTYPE / 2>/dev/null || true)"
if [[ "${root_fs}" == "btrfs" ]]; then
  if grep -q 'compress' < <(findmnt -no OPTIONS /); then
    log_success "Btrfs compression on: $(findmnt -no OPTIONS / | tr ',' '\n' | grep compress)"
  else
    log_warn "Btrfs root is not compressed. Fedora's default is compress=zstd:1 in /etc/fstab."
    log_warn "Add it by hand to the btrfs lines in /etc/fstab, then: sudo btrfs filesystem defragment -r -czstd /"
  fi
else
  log_info "Root filesystem: ${root_fs:-unknown} (compression check is for Btrfs)"
fi

if systemctl is-enabled fstrim.timer &>/dev/null; then
  log_success "Weekly TRIM (fstrim.timer) already on"
elif "${DRY_RUN}"; then
  log_dry "Would enable fstrim.timer"
elif confirm "Turn on weekly TRIM for the SSD (fstrim.timer)?" --default-yes; then
  sudo systemctl enable --now fstrim.timer
  log_success "fstrim.timer on (undo: sudo systemctl disable --now fstrim.timer)"
fi

# =============================================================================
# 5. Firmware: keep fwupd's list fresh
# =============================================================================
# Only refreshes the list of available updates; applying them stays manual
# (sudo fwupdmgr update). The system module already checks once.
log_step "Firmware updates (fwupd)"
if ! has_cmd fwupdmgr; then
  log_skip "fwupd not installed"
elif systemctl is-enabled fwupd-refresh.timer &>/dev/null; then
  log_success "fwupd-refresh.timer already on"
elif "${DRY_RUN}"; then
  log_dry "Would enable fwupd-refresh.timer"
elif confirm "Check for firmware updates automatically (list only, nothing is installed)?" --default-yes; then
  sudo systemctl enable --now fwupd-refresh.timer
  log_success "fwupd-refresh.timer on (undo: sudo systemctl disable --now fwupd-refresh.timer)"
fi

# =============================================================================
# 6. Report (read-only)
# =============================================================================
log_step "Where time and memory go"
if "${DRY_RUN}"; then
  log_dry "systemd-analyze; systemd-analyze blame | head -5; ps by memory"
else
  systemd-analyze 2>/dev/null | head -1 || true
  echo "  Slowest boot services:"
  systemd-analyze blame 2>/dev/null | head -5 | sed 's/^/    /' || true
  echo "  Apps using the most memory right now (MB):"
  ps -eo rss=,comm= --sort=-rss 2>/dev/null | head -8 \
    | awk '{printf "    %6.0f  %s\n", $1/1024, $2}' || true
  if has_cmd flatpak; then
    echo "  Flatpak apps installed:"
    flatpak list --app --columns=application 2>/dev/null | sed 's/^/    /' || true
  fi
fi

log_success "Tuning module complete"
