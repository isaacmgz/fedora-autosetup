#!/usr/bin/env bash
# =============================================================================
# scripts/desktop/02-input.sh — Mouse and touchpad behavior (KDE Plasma 6)
# =============================================================================
#
# WHAT IT DOES (asks first):
#   1. Touchpad turns off while an external mouse is plugged in, and back on
#      when the mouse is unplugged (libinput "disable on external mouse").
#
# HOW: through KWin's D-Bus input devices (org.kde.KWin /org/kde/KWin/InputDevice),
# the same switch as System Settings → Touchpad. KWin applies it at once and
# saves it in ~/.config/kcminputrc under [Libinput][vendor][product][name],
# so it survives reboots. Needs a running Plasma session; no sudo.
#
# UNDO: System Settings → Touchpad → untick "Disable touchpad when mouse is
#   plugged in", or run this with the value false:
#   gdbus call --session --dest org.kde.KWin --object-path /org/kde/KWin/InputDevice/eventN \
#     --method org.freedesktop.DBus.Properties.Set org.kde.KWin.InputDevice \
#     disableEventsOnExternalMouse '<false>'
# =============================================================================
set -euo pipefail
IFS=$'\n\t'

source "${LIB_DIR}/helpers.sh"
source "${LIB_DIR}/pkg.sh"

log_section "Input: mouse and touchpad"

KWIN_DEV="/org/kde/KWin/InputDevice"
IFACE="org.kde.KWin.InputDevice"

# Read one boolean/string property of a KWin input device ("true", "false", or a name)
dev_prop() {
  gdbus call --session --dest org.kde.KWin --object-path "${KWIN_DEV}/$1" \
    --method org.freedesktop.DBus.Properties.Get "${IFACE}" "$2" 2>/dev/null \
    | sed -E "s/^\(<'?//; s/'?>,\)$//"
}

if ! has_cmd gdbus || ! gdbus introspect --session --dest org.kde.KWin --object-path "${KWIN_DEV}" &>/dev/null; then
  log_warn "KWin's input devices are not reachable (not in a Plasma session?)."
  log_warn "Run later from a Plasma login: ./install.sh --only input"
  exit 0
fi

# =============================================================================
# 1. Touchpad off while a mouse is plugged in
# =============================================================================
log_step "Touchpad while an external mouse is plugged in"
mapfile -t devices < <(gdbus introspect --session --dest org.kde.KWin --object-path "${KWIN_DEV}" \
  | grep -oE 'node event[0-9]+' | awk '{print $2}')

touchpads=()
for d in "${devices[@]}"; do
  if [[ "$(dev_prop "$d" touchpad)" == "true" && "$(dev_prop "$d" supportsDisableEventsOnExternalMouse)" == "true" ]]; then
    touchpads+=("$d")
  fi
done

if [[ ${#touchpads[@]} -eq 0 ]]; then
  log_skip "No touchpad that supports this option"
else
  pending=()
  for d in "${touchpads[@]}"; do
    if [[ "$(dev_prop "$d" disableEventsOnExternalMouse)" == "true" ]]; then
      log_skip "$(dev_prop "$d" name) (already off while a mouse is plugged in)"
    else
      pending+=("$d")
    fi
  done

  if [[ ${#pending[@]} -eq 0 ]]; then
    :
  elif "${DRY_RUN}"; then
    log_dry "Would set disableEventsOnExternalMouse=true on: ${pending[*]}"
  elif confirm "Turn the touchpad off while an external mouse is plugged in?" --default-yes; then
    for d in "${pending[@]}"; do
      gdbus call --session --dest org.kde.KWin --object-path "${KWIN_DEV}/${d}" \
        --method org.freedesktop.DBus.Properties.Set "${IFACE}" disableEventsOnExternalMouse '<true>' >/dev/null \
        && log_success "$(dev_prop "$d" name): off while a mouse is plugged in" \
        || log_warn "Could not change $(dev_prop "$d" name)"
    done
  else
    log_skip "Touchpad behavior (declined)"
  fi
fi

log_success "Input module complete"
