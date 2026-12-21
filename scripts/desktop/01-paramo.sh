#!/usr/bin/env bash
# =============================================================================
# scripts/desktop/01-paramo.sh — "Páramo" look for KDE Plasma 6
# =============================================================================
#
# DESIGN:
#   Dark and calm, built on Plasma's own Breeze theme plus a custom color
#   scheme — no Kvantum, no store themes — so it survives Plasma upgrades and
#   costs no extra RAM. Two variants (PARAMO_VARIANT):
#
#   grafito (default) — neutral graphite surfaces, sage green only as accent
#     carbón #16181A · grafito #202326 · pizarra #2A2E32 · niebla #E3E5E8
#     salvia #8FAF7A · brote #A9C795 · musgo #526E46 (selection) · grey folders
#     wallpaper: paramo-osos.webp (spectacled bears in the páramo)
#   verde — the original all-green look
#     turba #161A15 · musgo #232A21 · olivo #4B5A2E · frailejón #A3B18A
#     niebla #E4E6DA · ocre #D4A940 · green folders
#
# WHAT IT DOES (each step asks first):
#   1. Packages: Papirus icons, Inter font, librsvg2-tools (wallpaper render)
#   2. Bibata Modern Classic cursor (upstream release, per user)
#   3. Papirus folder color: grey (grafito) or green (verde)
#   4. Installs the color scheme, Konsole scheme/profile and wallpaper
#   5. Applies everything to the running Plasma session
#   6. Starship prompt colors → Páramo palette
#   7. Kitty terminal with Páramo colors, optionally the default terminal
#   8. Optional: RAM/CPU monitor widgets on the panel
#
# UNDO: System Settings → Colors & Themes (pick Breeze Dark), or:
#   plasma-apply-colorscheme BreezeDark
#   plasma-apply-cursortheme breeze_cursors
#   /usr/libexec/plasma-changeicons breeze-dark
#   Remove the `palette = "paramo"` line from ~/.config/starship.toml
#
# Variant:       PARAMO_VARIANT=verde ./install.sh --only theme   (default: grafito)
# Own wallpaper: PARAMO_WALLPAPER=~/Imágenes/paramo.jpg ./install.sh --only theme
# =============================================================================
set -euo pipefail
IFS=$'\n\t'

source "${LIB_DIR}/helpers.sh"
source "${LIB_DIR}/pkg.sh"

REAL_USER="${SUDO_USER:-${USER}}"
REAL_HOME="$(real_home)"
THEME_SRC="${CONFIGS_DIR:-${SCRIPT_DIR}/configs}"

BIBATA_VERSION="2.0.7"
BIBATA_NAME="Bibata-Modern-Classic"
PAPIRUS_FOLDERS_VERSION="1.14.0"

# Variant: which color files to use. Both color schemes are installed either
# way, so you can also switch later in System Settings → Colors.
PARAMO_VARIANT="${PARAMO_VARIANT:-grafito}"
case "${PARAMO_VARIANT}" in
  grafito)
    LOOK_NAME="Páramo Grafito"
    COLOR_SCHEME="ParamoGrafito"      # configs/kde/<name>.colors, konsole/<name>.colorscheme
    KITTY_THEME="paramo-grafito.conf" # configs/kitty/
    WALL_NAME="paramo-grafito"        # configs/wallpapers/<name>.svg
    WALL_IMAGE="paramo-osos.webp"     # configs/wallpapers/: used instead of the SVG
    PAPIRUS_FOLDER_COLOR="grey"
    ;;
  verde)
    LOOK_NAME="Páramo"
    COLOR_SCHEME="Paramo"
    KITTY_THEME="paramo.conf"
    WALL_NAME="paramo"
    WALL_IMAGE=""
    PAPIRUS_FOLDER_COLOR="green"
    ;;
  *) die "PARAMO_VARIANT must be 'grafito' or 'verde' (got '${PARAMO_VARIANT}')" ;;
esac

ICON_DIR="${REAL_HOME}/.local/share/icons"
COLOR_DIR="${REAL_HOME}/.local/share/color-schemes"
KONSOLE_DIR="${REAL_HOME}/.local/share/konsole"
WALL_DIR="${REAL_HOME}/.local/share/wallpapers/Paramo"

log_section "Desktop theme: ${LOOK_NAME} (PARAMO_VARIANT=${PARAMO_VARIANT})"

# Plasma CLI tools only work inside a running Plasma session.
in_plasma_session() {
  [[ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]] && pgrep -u "${REAL_USER}" -x plasmashell &>/dev/null
}

kwc() {
  if has_cmd kwriteconfig6; then kwriteconfig6 "$@"; else log_warn "kwriteconfig6 not found"; fi
}

# =============================================================================
# 1. Packages from Fedora repos
# =============================================================================
log_step "Installing icons and fonts (Fedora repos)"
dnf_install papirus-icon-theme
dnf_install_optional papirus-icon-theme-dark rsms-inter-fonts librsvg2-tools

# =============================================================================
# 2. Bibata cursor — not packaged in Fedora; official release tarball, per user
# =============================================================================
log_step "Installing ${BIBATA_NAME} cursor"
if [[ -d "${ICON_DIR}/${BIBATA_NAME}" ]]; then
  log_skip "${BIBATA_NAME} (already in ${ICON_DIR})"
elif "${DRY_RUN}"; then
  log_dry "Would download Bibata v${BIBATA_VERSION} to ${ICON_DIR}"
else
  mkdir -p "${ICON_DIR}"
  tmp="$(mktemp -d)"
  if curl -fsSL -o "${tmp}/bibata.tar.xz" \
      "https://github.com/ful1e5/Bibata_Cursor/releases/download/v${BIBATA_VERSION}/${BIBATA_NAME}.tar.xz" \
     && tar -xJf "${tmp}/bibata.tar.xz" -C "${ICON_DIR}"; then
    log_success "${BIBATA_NAME} installed"
  else
    log_warn "Could not download Bibata — the Breeze cursor stays."
  fi
  rm -rf "${tmp}"
fi

# Plasma's cursor tools (plasma-apply-cursortheme, System Settings → Cursors)
# list cursor themes from ~/.icons and /usr/share/icons, not from
# ~/.local/share/icons, so without this link Bibata is "not found" (seen on
# Plasma 6.8, Fedora 45). Undo: rm ~/.icons/Bibata-Modern-Classic
CURSOR_LINK="${REAL_HOME}/.icons/${BIBATA_NAME}"
if [[ -d "${ICON_DIR}/${BIBATA_NAME}" && ! -e "${CURSOR_LINK}" ]] && ! "${DRY_RUN}"; then
  mkdir -p "${REAL_HOME}/.icons"
  ln -s "${ICON_DIR}/${BIBATA_NAME}" "${CURSOR_LINK}"
  log_success "${BIBATA_NAME} linked into ~/.icons so Plasma can find it"
fi

# =============================================================================
# 3. Papirus folder color (changes symlinks inside /usr/share/icons/Papirus*)
# =============================================================================
log_step "Papirus folders in ${PAPIRUS_FOLDER_COLOR}"
PF_BIN="${REAL_HOME}/.local/bin/papirus-folders"
if "${DRY_RUN}"; then
  log_dry "Would install papirus-folders v${PAPIRUS_FOLDERS_VERSION} and run: papirus-folders -C ${PAPIRUS_FOLDER_COLOR} --theme Papirus-Dark"
elif confirm "Color Papirus folders ${PAPIRUS_FOLDER_COLOR}? (needs sudo, undo: papirus-folders -D)" --default-yes; then
  mkdir -p "$(dirname "${PF_BIN}")"
  if [[ ! -x "${PF_BIN}" ]]; then
    curl -fsSL -o "${PF_BIN}" \
      "https://raw.githubusercontent.com/PapirusDevelopmentTeam/papirus-folders/v${PAPIRUS_FOLDERS_VERSION}/papirus-folders" \
      && chmod +x "${PF_BIN}" || log_warn "Could not download papirus-folders"
  fi
  if [[ -x "${PF_BIN}" ]]; then
    sudo "${PF_BIN}" -C "${PAPIRUS_FOLDER_COLOR}" --theme Papirus-Dark \
      || log_warn "papirus-folders failed — folders stay blue"
  fi
else
  log_skip "Folder color (declined)"
fi

# =============================================================================
# 4. Install theme files into the user's home
# =============================================================================
log_step "Installing Páramo color schemes, Konsole profile and wallpapers"
if "${DRY_RUN}"; then
  log_dry "Would copy ${THEME_SRC}/{kde,konsole,wallpapers} into ~/.local/share"
else
  mkdir -p "${COLOR_DIR}" "${KONSOLE_DIR}" "${WALL_DIR}"
  # Both variants, so either can be picked later in System Settings
  for scheme in Paramo ParamoGrafito; do
    install -m 644 "${THEME_SRC}/kde/${scheme}.colors" "${COLOR_DIR}/${scheme}.colors"
    install -m 644 "${THEME_SRC}/konsole/${scheme}.colorscheme" "${KONSOLE_DIR}/${scheme}.colorscheme"
  done
  install -m 644 "${THEME_SRC}/konsole/Paramo.profile" "${KONSOLE_DIR}/Paramo.profile"
  sed -i "s/^ColorScheme=.*/ColorScheme=${COLOR_SCHEME}/" "${KONSOLE_DIR}/Paramo.profile"
  install -m 644 "${THEME_SRC}/wallpapers/paramo.svg" "${WALL_DIR}/paramo.svg"
  install -m 644 "${THEME_SRC}/wallpapers/paramo-grafito.svg" "${WALL_DIR}/paramo-grafito.svg"
  if [[ -n "${WALL_IMAGE}" && -f "${THEME_SRC}/wallpapers/${WALL_IMAGE}" ]]; then
    install -m 644 "${THEME_SRC}/wallpapers/${WALL_IMAGE}" "${WALL_DIR}/${WALL_IMAGE}"
  fi

  # Priority: PARAMO_WALLPAPER, then the variant's photo, then its SVG (rendered to PNG)
  WALLPAPER="${PARAMO_WALLPAPER:-}"
  if [[ -z "${WALLPAPER}" && -n "${WALL_IMAGE}" && -f "${WALL_DIR}/${WALL_IMAGE}" ]]; then
    WALLPAPER="${WALL_DIR}/${WALL_IMAGE}"
  fi
  if [[ -z "${WALLPAPER}" ]]; then
    WALLPAPER="${WALL_DIR}/${WALL_NAME}.svg"
    if has_cmd rsvg-convert; then
      rsvg-convert -w 2560 -h 1440 "${WALL_DIR}/${WALL_NAME}.svg" -o "${WALL_DIR}/${WALL_NAME}.png" \
        && WALLPAPER="${WALL_DIR}/${WALL_NAME}.png"
    fi
  fi
  log_success "Theme files installed"
fi

# =============================================================================
# 5. Apply to the running Plasma session
# =============================================================================
if "${DRY_RUN}"; then
  log_dry "Would apply color scheme, icons, cursor, fonts, Konsole profile and wallpaper"
elif ! in_plasma_session; then
  log_warn "No running Plasma session — files are installed, apply later from a Plasma login:"
  echo "    ./install.sh --only theme"
elif confirm "Apply the ${LOOK_NAME} look to this Plasma session now?" --default-yes; then
  log_step "Applying ${LOOK_NAME}"
  plasma-apply-desktoptheme breeze-dark || true
  plasma-apply-colorscheme "${COLOR_SCHEME}" || log_warn "Could not apply color scheme"

  if [[ -x /usr/libexec/plasma-changeicons ]]; then
    /usr/libexec/plasma-changeicons Papirus-Dark || true
  else
    kwc --file kdeglobals --group Icons --key Theme Papirus-Dark
  fi

  [[ -d "${ICON_DIR}/${BIBATA_NAME}" ]] && { plasma-apply-cursortheme "${BIBATA_NAME}" || true; }

  if grep -qiE "^Inter( |,|$)" < <(fc-list : family); then
    kwc --file kdeglobals --group General --key font "Inter,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
    kwc --file kdeglobals --group General --key menuFont "Inter,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
    kwc --file kdeglobals --group General --key toolBarFont "Inter,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
    kwc --file kdeglobals --group General --key smallestReadableFont "Inter,8,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
    kwc --file kdeglobals --group WM --key activeFont "Inter,10,-1,5,600,0,0,0,0,0,0,0,0,0,0,1"
  fi
  if grep -qi "JetBrainsMono Nerd" < <(fc-list : family); then
    kwc --file kdeglobals --group General --key fixed "JetBrainsMono Nerd Font Mono,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
  fi

  # Snappier animations (1.0 = default, lower = faster)
  kwc --file kdeglobals --group KDE --key AnimationDurationFactor 0.5

  # Konsole: Páramo as the default profile
  kwc --file konsolerc --group "Desktop Entry" --key DefaultProfile Paramo.profile

  plasma-apply-wallpaperimage "${WALLPAPER}" || log_warn "Could not set wallpaper (${WALLPAPER})"
  log_success "${LOOK_NAME} applied — log out and back in if any app keeps the old colors"
else
  log_skip "Applying the look (declined)"
fi

# =============================================================================
# 6. Starship prompt colors → Páramo palette
# =============================================================================
# Starship palettes can redefine named colors, so the existing config keeps its
# styles ("bold blue", "bold green"…) and they simply render in Páramo tones.
STARSHIP_CONFIG="${REAL_HOME}/.config/starship.toml"
log_step "Starship prompt colors"
if [[ ! -f "${STARSHIP_CONFIG}" ]]; then
  log_skip "Starship config not found (run the shell module first)"
elif grep -q '^\[palettes\.paramo\]' "${STARSHIP_CONFIG}"; then
  log_skip "Starship Páramo palette (already set)"
elif "${DRY_RUN}"; then
  log_dry "Would add the Páramo palette to ${STARSHIP_CONFIG}"
else
  cp "${STARSHIP_CONFIG}" "${STARSHIP_CONFIG}.bak-$(date +%Y%m%d%H%M%S)"
  # palette must be a top-level key, so it goes on the first line
  sed -i '1i palette = "paramo"' "${STARSHIP_CONFIG}"
  cat >> "${STARSHIP_CONFIG}" <<'EOF'

[palettes.paramo]
blue = "#A3B18A"
cyan = "#84B0A0"
green = "#A3B18A"
purple = "#D4A940"
yellow = "#D4A940"
red = "#D66E5E"
EOF
  log_success "Starship uses the Páramo palette (backup next to the file)"
fi

# =============================================================================
# 7. Kitty terminal in Páramo colors (Konsole stays installed)
# =============================================================================
# Kitty is in Fedora's repos, GPU-rendered and light on RAM. Extras: splits and
# tabs, `kitten ssh` (copies the terminal setup to servers), `kitten icat`
# (images in the terminal), `kitten diff`.
log_step "Kitty terminal"
dnf_install kitty

KITTY_DIR="${REAL_HOME}/.config/kitty"
if "${DRY_RUN}"; then
  log_dry "Would install ${THEME_SRC}/kitty/kitty.conf and ${KITTY_THEME} (as paramo.conf) into ${KITTY_DIR}"
else
  mkdir -p "${KITTY_DIR}"
  # kitty.conf includes paramo.conf; it holds the chosen variant's colors
  install -m 644 "${THEME_SRC}/kitty/${KITTY_THEME}" "${KITTY_DIR}/paramo.conf"
  if [[ ! -f "${KITTY_DIR}/kitty.conf" ]]; then
    install -m 644 "${THEME_SRC}/kitty/kitty.conf" "${KITTY_DIR}/kitty.conf"
    log_success "Kitty config written (${KITTY_DIR}/kitty.conf)"
  elif ! grep -q '^include paramo.conf' "${KITTY_DIR}/kitty.conf"; then
    cp "${KITTY_DIR}/kitty.conf" "${KITTY_DIR}/kitty.conf.bak-$(date +%Y%m%d%H%M%S)"
    printf '\n# Páramo colors (fedora-autosetup)\ninclude paramo.conf\n' >> "${KITTY_DIR}/kitty.conf"
    log_success "Páramo colors added to your existing kitty.conf (backup next to it)"
  else
    log_skip "Kitty already uses Páramo"
  fi

  if in_plasma_session && confirm "Make Kitty the default terminal in KDE (Ctrl+Alt+T, Dolphin 'Open Terminal')?" --default-yes; then
    kwc --file kdeglobals --group General --key TerminalApplication kitty
    kwc --file kdeglobals --group General --key TerminalService kitty.desktop
    # Ctrl+Alt+T is not tied to the default terminal: it is Konsole's own launch
    # shortcut (X-KDE-Shortcuts in org.kde.konsole.desktop). Move it to Kitty.
    # Takes effect at next login. Undo: System Settings → Shortcuts.
    kwc --file kglobalshortcutsrc --group services --group org.kde.konsole.desktop --key _launch none
    kwc --file kglobalshortcutsrc --group services --group kitty.desktop --key _launch "Ctrl+Alt+T"
    log_success "Kitty is the default terminal; Ctrl+Alt+T opens it from next login (undo: System Settings → Default Applications / Shortcuts)"
  fi
fi

# =============================================================================
# 8. Optional: RAM and CPU monitors on the panel
# =============================================================================
PANEL_JS='
panels().forEach(function (p) {
  var have = p.widgets().map(function (w) { return w.type; });
  ["org.kde.plasma.systemmonitor.cpu", "org.kde.plasma.systemmonitor.memory"].forEach(function (id) {
    if (have.indexOf(id) < 0) { p.addWidget(id); }
  });
});'
if "${DRY_RUN}"; then
  log_dry "Would offer RAM/CPU monitor widgets on the panel"
elif in_plasma_session && confirm "Add RAM and CPU monitor widgets to your panel?"; then
  gdbus call --session --dest org.kde.plasmashell --object-path /PlasmaShell \
    --method org.kde.PlasmaShell.evaluateScript "${PANEL_JS}" >/dev/null \
    && log_success "Widgets added (drag them where you like: right-click panel → Edit Mode)" \
    || log_warn "Could not add widgets — add them from the panel's Add Widgets menu"
fi

log_info "Weather widget: panel → Add Widgets → Weather Report, then set your city."
log_success "Páramo theme module complete"
