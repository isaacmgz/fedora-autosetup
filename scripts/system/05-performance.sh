#!/usr/bin/env bash
# =============================================================================
# scripts/system/05-performance.sh — Lighter desktop: less background RAM
# =============================================================================
#
# WHY THIS MODULE EXISTS:
#   On a 16 GB laptop, a Chromium browser, two Electron apps (Notion, Spotify),
#   Dropbox and KDE's background services can fill RAM. When memory runs out,
#   systemd-oomd (see 04-stability.sh) closes the app using the most — which
#   looks like that app "crashed". This module trims what runs in the background
#   and gives zram more room. Every step asks first and is reversible.
#
# STEPS:
#   1. zram sized to the full RAM, zstd compression
#      undo: sudo rm /etc/systemd/zram-generator.conf (and reboot)
#   2. Baloo (KDE file search) indexes file names only, not contents
#      undo: kwriteconfig6 --file baloofilerc --group General --key "only basic indexing" false
#   3. Discover's background update checker off at login
#      undo: rm ~/.config/autostart/org.kde.discover.notifier.desktop
#   4. Dropbox starts only when you open it
#      undo: systemctl --user enable dropbox.service
#   5. Shows recent systemd-oomd kills, so you can tell RAM kills from crashes
# =============================================================================
set -euo pipefail
IFS=$'\n\t'

source "${LIB_DIR}/helpers.sh"
source "${LIB_DIR}/pkg.sh"

log_section "Performance: background RAM"

REAL_HOME="$(real_home)"

# =============================================================================
# 1. zram = RAM size, zstd
# =============================================================================
# Fedora's default caps zram at 8 GB. Compressed with zstd, a full-size zram
# usually holds 2–3x its data, so idle tabs and apps fit before oomd steps in.
ZRAM_CONF="/etc/systemd/zram-generator.conf"
log_step "zram size"
if [[ -f "${ZRAM_CONF}" ]]; then
  log_skip "zram config (${ZRAM_CONF} already exists — left as is)"
elif "${DRY_RUN}"; then
  log_dry "Would write ${ZRAM_CONF} (zram-size = ram, zstd)"
elif confirm "Let zram grow to the size of your RAM (zstd)? Applies after reboot." --default-yes; then
  sudo tee "${ZRAM_CONF}" > /dev/null <<'EOF'
# Written by fedora-autosetup (scripts/system/05-performance.sh)
# Delete this file and reboot to return to Fedora's default (min(ram, 8G)).
[zram0]
zram-size = ram
compression-algorithm = zstd
EOF
  log_success "zram config written — active after the next reboot"
else
  log_skip "zram size (declined)"
fi

# =============================================================================
# 2. Baloo: file names only
# =============================================================================
log_step "KDE file search (Baloo)"
if ! has_cmd kwriteconfig6; then
  log_skip "Baloo (kwriteconfig6 not found)"
elif "${DRY_RUN}"; then
  log_dry "Would set Baloo to index file names only"
elif confirm "Make KDE search index file names only (not file contents)?" --default-yes; then
  kwriteconfig6 --file baloofilerc --group General --key "only basic indexing" true
  has_cmd balooctl6 && balooctl6 purge &>/dev/null || true
  log_success "Baloo now indexes names only (takes effect at next login)"
else
  log_skip "Baloo (declined)"
fi

# =============================================================================
# 3. Discover update notifier
# =============================================================================
# The notifier keeps PackageKit busy in the background. Updates still work
# with `sudo dnf upgrade` or by opening Discover.
NOTIFIER="org.kde.discover.notifier.desktop"
AUTOSTART_DIR="${REAL_HOME}/.config/autostart"
log_step "Discover background update checks"
if [[ -f "${AUTOSTART_DIR}/${NOTIFIER}" ]] && grep -q '^Hidden=true' "${AUTOSTART_DIR}/${NOTIFIER}"; then
  log_skip "Discover notifier (already off)"
elif "${DRY_RUN}"; then
  log_dry "Would disable ${NOTIFIER} at login"
elif confirm "Turn off Discover's background update checker? (you update with dnf)"; then
  mkdir -p "${AUTOSTART_DIR}"
  printf '[Desktop Entry]\nHidden=true\n' > "${AUTOSTART_DIR}/${NOTIFIER}"
  log_success "Discover notifier off from next login"
else
  log_skip "Discover notifier (declined)"
fi

# =============================================================================
# 4. Dropbox on demand
# =============================================================================
log_step "Dropbox at login"
if ! systemctl --user is-enabled dropbox.service &>/dev/null; then
  log_skip "Dropbox (not set to start at login)"
elif "${DRY_RUN}"; then
  log_dry "Would disable dropbox.service at login"
elif confirm "Stop Dropbox from starting at login? (open it from the menu when you need it)"; then
  systemctl --user disable dropbox.service
  log_success "Dropbox no longer starts at login (still running now)"
else
  log_skip "Dropbox at login (declined)"
fi

# =============================================================================
# 5. Were the "crashes" RAM kills?
# =============================================================================
log_step "Recent systemd-oomd kills (last 14 days)"
if "${DRY_RUN}"; then
  log_dry "journalctl -u systemd-oomd --since '14 days ago'"
else
  kills="$(journalctl -u systemd-oomd --since '14 days ago' --no-pager 2>/dev/null | grep -i 'killed' || true)"
  if [[ -n "${kills}" ]]; then
    log_warn "systemd-oomd closed apps for lack of memory:"
    echo "${kills}" | tail -n 10
  else
    log_success "No oomd kills in the last 14 days"
  fi
fi

# =============================================================================
# Tips that need no script
# =============================================================================
log_info "Brave: Settings → System → Performance → turn on Memory Saver."
log_info "Notion and Spotify are Electron apps; opening them as web apps in the"
log_info "browser (Install app / Create shortcut) saves one engine each."

log_success "Performance module complete"
