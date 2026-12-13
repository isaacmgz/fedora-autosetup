#!/usr/bin/env bash
# =============================================================================
# scripts/system/04-stability.sh — Memory pressure & stability defaults
# =============================================================================
#
# WHY THIS MODULE EXISTS:
#   A desktop with Brave Nightly, Electron apps (Notion, Spotify...) and dev
#   tools open can run out of RAM. When that happens Linux either thrashes
#   (the session freezes and looks "dead") or something gets killed. Fedora's
#   answer is zram (compressed swap in RAM) + systemd-oomd (kills the worst
#   offender before the whole desktop locks up). Both are Fedora defaults, but
#   a minimal or customised install can lose them, so we make sure they're on.
#
#   This module does NOT change suspend/sleep settings. Unexpected suspends are
#   diagnosed first with tools/diagnose-suspend.sh, then fixed at the cause.
#
# EVERYTHING HERE IS REVERSIBLE:
#   - zram tuning: sudo rm /etc/sysctl.d/99-zram-tuning.conf && sudo sysctl --system
#   - systemd-oomd: sudo systemctl disable --now systemd-oomd
# =============================================================================
set -euo pipefail
IFS=$'\n\t'

source "${LIB_DIR}/helpers.sh"
source "${LIB_DIR}/pkg.sh"

log_section "Stability: zram, systemd-oomd"

# =============================================================================
# 1. zram swap (Fedora default since F33)
# =============================================================================
log_step "Ensuring zram swap is configured"
dnf_install zram-generator zram-generator-defaults

if ! "${DRY_RUN}"; then
  if swapon --show=NAME --noheadings 2>/dev/null | grep -q zram; then
    log_success "zram swap active: $(swapon --show=NAME,SIZE --noheadings | grep zram | tr -s ' ')"
  else
    log_warn "zram swap is not active yet. Starting it now (it also starts on every boot)."
    sudo systemctl daemon-reload
    sudo systemctl start systemd-zram-setup@zram0.service || \
      log_warn "Could not start zram0 — it will be created on the next boot."
  fi
fi

# =============================================================================
# 2. systemd-oomd (Fedora default since F34)
# =============================================================================
# Kills the cgroup (app) using the most memory/swap under sustained pressure,
# instead of letting the whole session freeze. Its kills are logged:
#   journalctl -u systemd-oomd
# -----------------------------------------------------------------------------
log_step "Ensuring systemd-oomd is installed and running"
dnf_install systemd-oomd-defaults
systemd_enable_start systemd-oomd.service

# =============================================================================
# 3. Optional: kernel VM settings tuned for zram
# =============================================================================
# With swap in compressed RAM (zram) instead of a disk, swapping is cheap, so
# the kernel can swap earlier and keep more room for active apps. These are the
# values the Arch Wiki and Pop!_OS use for zram (kernel ≥ 5.8 accepts
# swappiness up to 200). Only applied when zram is the swap device.
# -----------------------------------------------------------------------------
ZRAM_SYSCTL="/etc/sysctl.d/99-zram-tuning.conf"

if [[ -f "${ZRAM_SYSCTL}" ]]; then
  log_skip "zram sysctl tuning (${ZRAM_SYSCTL} already exists)"
elif "${DRY_RUN}"; then
  log_dry "Would offer zram sysctl tuning in ${ZRAM_SYSCTL}"
elif ! swapon --show=NAME --noheadings 2>/dev/null | grep -q zram; then
  log_skip "zram sysctl tuning (zram swap not active)"
elif confirm "Apply zram-friendly kernel memory settings (swappiness 180, page-cluster 0)?"; then
  sudo tee "${ZRAM_SYSCTL}" > /dev/null <<'EOF'
# Written by fedora-autosetup (scripts/system/04-stability.sh)
# Kernel memory settings for zram swap. Remove this file and run
# `sudo sysctl --system` to go back to the defaults.
vm.swappiness = 180
vm.watermark_boost_factor = 0
vm.watermark_scale_factor = 125
vm.page-cluster = 0
EOF
  sudo sysctl --system > /dev/null
  log_success "zram tuning applied (${ZRAM_SYSCTL})"
else
  log_skip "zram sysctl tuning (declined)"
fi

# =============================================================================
# 4. Summary
# =============================================================================
if ! "${DRY_RUN}"; then
  log_info "Memory: $(free -h | awk '/^Mem:/ {print $2 " total, " $7 " available"}')"
  log_info "Swap:   $(free -h | awk '/^Swap:/ {print $2 " total, " $3 " used"}')"
fi
log_info "If the PC suspends or freezes unexpectedly, run after it happens:"
echo "    ${SCRIPT_DIR}/tools/diagnose-suspend.sh"

log_success "Stability module complete"
