#!/usr/bin/env bash
# =============================================================================
# scripts/apps/01-applications.sh — Desktop application installation
# =============================================================================
#
# APPLICATION ANALYSIS:
#
# 1. BRAVE (stable) — Official RPM repo (configured in 02-repos.sh). Best method.
#    Replaces Brave Nightly: fewer bugs and memory regressions.
#
# 2. DROPBOX:
#    nautilus-dropbox conflicts with KDE — it installs GNOME file manager extensions.
#    On KDE the correct approach is the official Dropbox headless daemon + a
#    systray indicator. Options:
#    a) headless Dropbox daemon (dropbox.py from official installer) — works everywhere
#    b) dropbox RPM from Dropbox's repo — installs CLI and daemon, no GNOME deps
#    c) Flatpak — sandboxed, limited filesystem access by design (bad for Dropbox)
#    RECOMMENDATION: Use the official Dropbox RPM + systemd user service.
#    The RPM from dropbox.com is available for Fedora and is KDE-compatible.
#
# 3. SPOTIFY:
#    - RPM Fusion has historically included Spotify but it's unreliable.
#    - Flatpak from Flathub is the CANONICAL and most reliable method.
#    - The Flatpak version receives faster updates and is sandbox-contained.
#    - Works perfectly on KDE Wayland.
#    VERDICT: Flatpak from Flathub. No COPR, no sketchy repos.
#
# 4. JETBRAINS TOOLBOX:
#    - No official RPM repo. JetBrains provides a .tar.gz binary.
#    - Toolbox installs to ~/.local/share/JetBrains/Toolbox
#    - Creates systemd user service and desktop integration automatically.
#    - This is the correct method — do not use unofficial COPRs.
#
# 5. NOTION (official desktop app):
#    - Notion publishes an official, signed Flatpak for Linux at
#      https://app.linux-packages.notion.com/ (app ID com.notion.app.desktop.notion).
#    - Installed per user (`flatpak --user`) straight from Notion's .flatpakref,
#      exactly as Notion documents it. The runtime comes from Flathub, which we
#      add to the user installation first so the install never stops to ask.
#    - Replaces Lotion (unofficial wrapper, local unsigned RPM). Fedora 45
#      enforces RPM signature checks by default, so unsigned local RPMs like
#      Lotion's no longer install without overriding that protection.
#    - Updates: `flatpak --user update` or KDE Discover.
#
# 6. OBS STUDIO:
#    - Flathub's Flatpak is OBS's official Linux build: newer than Fedora's RPM
#      and bundled with the Intel QuickSync and AAC (libfdk) encoders.
#    - tools/obs-setup.sh writes a high-quality recording profile, only when
#      OBS has no configuration yet.
#
# =============================================================================
set -euo pipefail
IFS=$'\n\t'

source "${LIB_DIR}/helpers.sh"
source "${LIB_DIR}/pkg.sh"

log_section "Desktop Applications"

REAL_USER="${SUDO_USER:-${USER}}"
REAL_HOME="$(real_home)"

# =============================================================================
# 1. Brave Browser (stable)
# =============================================================================
log_step "Installing Brave Browser"
# The repo and GPG key are configured in scripts/system/02-repos.sh.
# Do NOT use the curl-pipe-sh installer — it is not idempotent and adds its
# own conflicting repo.
dnf_install brave-browser

# ── Moving from Nightly ───────────────────────────────────────────────────────
# Stable keeps its profile in ~/.config/BraveSoftware/Brave-Browser, Nightly in
# .../Brave-Browser-Nightly, so bookmarks and passwords don't move by themselves:
# turn on Brave Sync in Nightly first, then join the same sync chain in stable.
if rpm_installed brave-browser-nightly; then
  log_warn "Brave Nightly is still installed next to Brave stable."
  log_info "Bring your data over with Brave Sync before removing it."
  if confirm "Remove Brave Nightly now? (its profile folder stays on disk)"; then
    dnf_remove brave-browser-nightly
    if [[ -f /etc/yum.repos.d/brave-browser-nightly.repo ]]; then
      sudo sed -i 's/^enabled=1/enabled=0/' /etc/yum.repos.d/brave-browser-nightly.repo
    fi
  else
    log_info "Nightly kept. Remove later with: sudo ${DNF_CMD} remove brave-browser-nightly"
  fi
fi
log_info "Brave: Settings → System → Performance → turn on Memory Saver."

# =============================================================================
# 2. Dropbox (KDE-compatible approach)
# =============================================================================
# NOTE: linux.dropbox.com/fedora/<release>/ does not exist for current Fedora —
# Dropbox has not published repos past F38. DNF falls back to RPM Fusion nonfree which ships dropbox.
# We still write the repo file (required for the GPG key import flow) but
# disable it immediately after install to prevent 404 errors on every future
# dnf makecache/upgrade call.
# =============================================================================
log_step "Installing Dropbox (KDE-compatible daemon method)"

DROPBOX_REPO="/etc/yum.repos.d/dropbox.repo"

if ! rpm_installed dropbox; then
  if ! "${DRY_RUN}"; then
    # Import Dropbox GPG key
    sudo rpm --import "https://linux.dropbox.com/fedora/rpm-public-key.asc" || \
      log_warn "Dropbox GPG key import failed — verify manually"

    # Write repo file temporarily — baseurl pinned to f38 (last working Fedora
    # release in the Dropbox repo). disabled=1 so it doesn't pollute future DNF ops.
    sudo tee "${DROPBOX_REPO}" > /dev/null <<'EOF'
[Dropbox]
name=Dropbox Repository
baseurl=https://linux.dropbox.com/fedora/38/
gpgkey=https://linux.dropbox.com/fedora/rpm-public-key.asc
enabled=0
gpgcheck=1
EOF

    # Install from RPM Fusion nonfree (which ships the current dropbox package)
    # rather than the broken Dropbox repo. RPM Fusion is already enabled.
    sudo "${DNF_CMD}" install -y dropbox || {
      log_warn "Dropbox RPM install failed"
      log_warn "Alternative: Download the .tar.gz from https://www.dropbox.com/install-linux"
      log_warn "Then run: ~/.dropbox-dist/dropboxd"
    }

    # Create systemd user service for Dropbox daemon
    DROPBOX_SERVICE_DIR="${REAL_HOME}/.config/systemd/user"
    sudo -u "${REAL_USER}" mkdir -p "${DROPBOX_SERVICE_DIR}"
    sudo -u "${REAL_USER}" tee "${DROPBOX_SERVICE_DIR}/dropbox.service" > /dev/null <<'EOF'
[Unit]
Description=Dropbox Daemon
After=network-online.target

[Service]
ExecStart=/usr/bin/dropbox start -i
ExecStop=/usr/bin/dropbox stop
Restart=on-failure
RestartSec=5

[Install]
WantedBy=default.target
EOF
    sudo -u "${REAL_USER}" systemctl --user daemon-reload
    # Dropbox uses a few hundred MB all the time; start it at login only if wanted.
    if confirm "Start Dropbox automatically at login?"; then
      sudo -u "${REAL_USER}" systemctl --user enable dropbox.service || true
    else
      log_info "Dropbox starts when you open it (enable later: systemctl --user enable dropbox.service)"
    fi
    log_success "Dropbox installed and systemd user service configured"
  else
    log_dry "Would install Dropbox from RPM Fusion nonfree and configure systemd user service"
  fi
else
  log_skip "Dropbox (already installed)"
  # Ensure the repo is disabled even on re-runs — it produces 404s if enabled
  if [[ -f "${DROPBOX_REPO}" ]] && grep -q "^enabled=1" "${DROPBOX_REPO}" 2>/dev/null; then
    log_step "Disabling broken Dropbox repo (linux.dropbox.com/fedora/<release>/ returns 404)"
    sudo sed -i 's/^enabled=1/enabled=0/' "${DROPBOX_REPO}"
    log_success "Dropbox repo disabled"
  fi
fi

# ── KDE systray note ──────────────────────────────────────────────────────────
log_info "Dropbox uses native systray. On KDE Plasma 6, it should appear in the system tray automatically."
log_info "Run 'dropbox start' to initialize and link your account."

# =============================================================================
# 3. Spotify (Flatpak from Flathub — RECOMMENDED)
# =============================================================================
log_step "Installing Spotify via Flatpak (Flathub)"

# Rationale: Flathub Spotify is the most reliable method:
#   - Maintained by Spotify and the Flatpak community
#   - Works on all distros including Fedora 45
#   - Proper Wayland support (runs via XWayland, Spotify doesn't natively use Wayland)
#   - Sandboxed (good security posture)
#   - Avoids RPM Fusion's older Spotify packages

flatpak_install flathub com.spotify.Client

# ── Pipewire/audio note ────────────────────────────────────────────────────────
log_info "Spotify Flatpak uses Pipewire (via PulseAudio compatibility layer) on Fedora."
log_info "Audio should work out of the box with KDE/Pipewire."

# =============================================================================
# 4. JetBrains Toolbox — manual installation (removed from automation)
# =============================================================================
log_step "JetBrains Toolbox — manual installation required"
log_warn "JetBrains Toolbox is intentionally not automated."
log_info "Install manually after setup:"
echo "  1. Download from: https://www.jetbrains.com/toolbox-app/"
echo "  2. Extract: tar -xzf jetbrains-toolbox-*.tar.gz"
echo "  3. Run:     ./jetbrains-toolbox-*/jetbrains-toolbox"
echo "     (Toolbox installs to ~/.local/share/JetBrains/Toolbox automatically)"
echo ""
log_info "Wayland note: enable native Wayland per IDE via:"
echo "     Help → Edit Custom VM Options → add: -Dawt.toolkit.name=WLToolkit"

# =============================================================================
# 5. Notion — official desktop app (Flatpak, per user)
# =============================================================================
# Source: https://app.linux-packages.notion.com/
# Notion's own install command:
#   flatpak --user install --from https://app.linux-packages.notion.com/notion.flatpakref
# It may prompt to add the Flathub runtime remote; we add Flathub to the user
# installation first and pass -y/--noninteractive so the module never blocks.
# =============================================================================
log_section "Notion (official Flatpak)"

NOTION_FLATPAKREF="https://app.linux-packages.notion.com/notion.flatpakref"
NOTION_APP_ID="com.notion.app.desktop.notion"

ensure_flathub_user

if flatpak_user_installed "${NOTION_APP_ID}"; then
  log_skip "Notion (${NOTION_APP_ID}) already installed for ${REAL_USER}"
else
  log_step "Installing Notion from ${NOTION_FLATPAKREF}"
  if ! "${DRY_RUN}"; then
    flatpak --user install -y --noninteractive --from "${NOTION_FLATPAKREF}"
    if flatpak_user_installed "${NOTION_APP_ID}"; then
      log_success "Notion installed (${NOTION_APP_ID})"
    else
      log_warn "Notion install finished but ${NOTION_APP_ID} is not listed."
      log_warn "Check with: flatpak --user list --app | grep -i notion"
    fi
  else
    log_dry "flatpak --user install -y --noninteractive --from ${NOTION_FLATPAKREF}"
  fi
fi

log_info "Notion updates: flatpak --user update (or KDE Discover)."

# ── Remove Lotion if a previous run installed it ──────────────────────────────
# Lotion was the unofficial wrapper this setup used before. Keeping both apps
# installed only duplicates Electron processes and memory use.
if rpm_installed lotion; then
  log_warn "Lotion (unofficial Notion wrapper) is still installed."
  if confirm "Remove Lotion now that the official Notion app is installed?" --default-yes; then
    dnf_remove lotion
  else
    log_info "Lotion kept. Remove later with: sudo ${DNF_CMD} remove lotion"
  fi
fi

# =============================================================================
# 6. OBS Studio — official Flatpak (per user) + recording profile
# =============================================================================
log_section "OBS Studio (official Flatpak)"

OBS_APP_ID="com.obsproject.Studio"

if flatpak_user_installed "${OBS_APP_ID}"; then
  log_skip "OBS Studio (${OBS_APP_ID}) already installed for ${REAL_USER}"
elif "${DRY_RUN}"; then
  log_dry "flatpak --user install -y --noninteractive flathub ${OBS_APP_ID}"
else
  log_step "Installing OBS Studio from Flathub"
  flatpak --user install -y --noninteractive flathub "${OBS_APP_ID}"
fi

if "${DRY_RUN}"; then
  log_dry "tools/obs-setup.sh (recording profile, skipped if OBS is already configured)"
else
  "${LIB_DIR}/../tools/obs-setup.sh" || \
    log_warn "OBS profile not written — run tools/obs-setup.sh later"
fi
log_info "First launch: choose the screen to record when KDE asks."

# =============================================================================
# 7. Additional KDE applications
# =============================================================================
log_step "Installing KDE utility applications"

dnf_install \
  ark \
  dolphin \
  okular \
  spectacle \
  gwenview \
  kcalc \
  krdc

log_success "Desktop applications installation complete"
