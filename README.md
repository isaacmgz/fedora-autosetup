# Fedora Workstation 45 — Developer Setup

A production-quality, modular bootstrap for a **Fedora 45 / KDE Plasma 6 / Wayland** developer workstation targeting Systems Engineering, DevOps, Cloud, Containers, and Kubernetes workflows.

---

## Table of Contents

1. [Analysis: Package Validation](#1-analysis-package-validation)
2. [Architecture](#2-architecture)
3. [Prerequisites](#3-prerequisites)
4. [Usage](#4-usage)
5. [Modules](#5-modules)
6. [Application Decisions](#6-application-decisions)
7. [Shell Configuration](#7-shell-configuration)
8. [Containers & Kubernetes](#8-containers--kubernetes)
9. [Virtualization](#9-virtualization)
10. [Neovim](#10-neovim)
11. [Security Considerations](#11-security-considerations)
12. [Post-Install Verification](#12-post-install-verification)
13. [Fedora-Specific Caveats](#13-fedora-specific-caveats)
14. [Upgrading from Fedora 44](#14-upgrading-from-fedora-44)
15. [VPN Profiles: Backup & Restore](#15-vpn-profiles-backup--restore)
16. [Unexpected Suspends or Freezes](#16-unexpected-suspends-or-freezes)
17. [Páramo Look and a Lighter Desktop](#17-páramo-look-and-a-lighter-desktop)
18. [Fresh Install Checklist](#18-fresh-install-checklist)

---

## 1. Analysis: Package Validation

### ✅ Valid Fedora RPM Packages

All of the following were validated against the Fedora 44 repositories; they are expected in Fedora 45 too (re-check with `dnf repoquery` if one fails):

| Requested | Fedora Name | Notes |
|-----------|---------------|-------|
| `git` | `git` | ✅ |
| `gcc` | `gcc` | ✅ |
| `gcc-c++` | `gcc-c++` | ✅ |
| `make` | `make` | ✅ |
| `cmake` | `cmake` | ✅ |
| `ninja-build` | `ninja-build` | ✅ |
| `python3` | `python3` | ✅ |
| `python3-pip` | `python3-pip` | ✅ |
| `neovim` | `neovim` | ✅ Fedora 44 ships 0.10.x |
| `vim-enhanced` | `vim-enhanced` | ✅ |
| `ripgrep` | `ripgrep` | ✅ |
| `fd-find` | `fd-find` | ✅ Binary is `fd` (not `fdfind` like Debian) |
| `fzf` | `fzf` | ✅ |
| `htop` | `htop` | ✅ |
| `jq` | `jq` | ✅ |
| `unzip` | `unzip` | ✅ |
| `curl` | `curl` | ✅ |
| `gettext` | `gettext` | ✅ |
| `glibc-gconv-extra` | `glibc-gconv-extra` | ✅ |
| `tree` | `tree` | ✅ (also use `eza --tree`) |
| `git-delta` | `git-delta` | ✅ In Fedora repos since F37 |
| `bat` | `bat` | ✅ |
| `eza` | `eza` | ✅ In Fedora repos since F38, replaces deprecated `exa` |
| `tldr` | `tldr` | ✅ Tealdeer-based client |

### ⚠️ Packages Requiring Special Handling

| Package | Status | Solution |
|---------|--------|----------|
| `thefuck` | `python3-thefuck` dropped after F38 | Install via **pipx** (correct canonical method) |

### 🔍 Renamed / Deprecated Packages

| Old Name | Status | Action |
|----------|--------|--------|
| `exa` | Deprecated, abandoned 2023 | Replaced by `eza` (maintained fork) — already handled |
| `docker-ce` | Not recommended on Fedora | Use **Podman** (rootless, native Fedora) |
| `docker-compose` | Not recommended | Use **podman-compose** or `podman compose` |
| `nautilus-dropbox` | GNOME-only, conflicts KDE | Use **Dropbox RPM** + systemd user service |
| `lotion` | Unofficial wrapper, local unsigned RPM | Replaced by the **official Notion Flatpak** |
| `slirp4netns` | Removed by Podman 6 (Fedora 45) | Replaced by **passt** (pasta), Podman's default rootless network |
| `NetworkManager-vpnc`, `NetworkManager-fortisslvpn` | Retired in Fedora 45 | Move the profile to **OpenConnect** (Fortinet / AnyConnect protocols) or libreswan |

### 📦 COPR Requirements

| Package | COPR | Notes |
|---------|------|-------|
| Neovim nightly | `@neovim/neovim` | Only if Fedora ships < 0.10; F44 ships 0.10.x |

### 🌐 External Repositories Required

| Tool | Repo | Why |
|------|------|-----|
| Brave | `brave-browser-rpm-release.s3.brave.com` | Official Brave repo (stable channel) |
| kubectl | `pkgs.k8s.io` | Official Kubernetes repo (replaces deprecated packages.cloud.google.com) |
| Helm | `baltocdn.com/helm` | Official Helm RPM repo |
| GitHub CLI | `cli.github.com` | Official GitHub repo |
| Dropbox | `linux.dropbox.com` | Official Dropbox Linux repo |

### 📱 Flatpak-Only Applications

| App | Flatpak ID | Rationale |
|-----|-----------|-----------|
| Spotify | `com.spotify.Client` | Most reliable, maintained, Wayland-compatible |
| Notion | `com.notion.app.desktop.notion` | **Official** Notion Flatpak, installed per user from `app.linux-packages.notion.com` |
| OBS Studio | `com.obsproject.Studio` | **Official** OBS build, installed per user; includes the Intel QuickSync encoders |

### 🔧 Binary Installs (No RPM Available)

| Tool | Version | Source |
|------|---------|--------|
| `kind` | 0.27.0 | GitHub releases |
| `minikube` | latest | Google Storage |
| `sops` | 3.9.1 | GitHub releases |
| `kustomize` | latest | GitHub script |
| `stern` | 1.31.0 | GitHub releases |
| JetBrains Toolbox | latest | JetBrains CDN |

---

## 2. Architecture

```
fedora-workstation-setup/
├── install.sh                    # Main orchestrator
├── lib/
│   ├── helpers.sh                # Logging, prompting, run_cmd, run_as_user
│   ├── checks.sh                 # Pre-flight validation functions
│   └── pkg.sh                    # DNF5/Flatpak/cargo/pip helpers (idempotent)
├── scripts/
│   ├── system/
│   │   ├── 01-system-update.sh   # dnf upgrade, RPM Fusion, fwupd, reboot prompt
│   │   ├── 02-repos.sh           # Brave, kubectl, Helm, GitHub CLI, Flathub repos
│   │   ├── 03-devtools.sh        # Build tools, CLI tools, Neovim deps
│   │   ├── 04-stability.sh       # zram + systemd-oomd (memory pressure), optional zram tuning
│   │   ├── 05-performance.sh     # Less background RAM: zram size, Baloo, Discover, Dropbox
│   │   └── 06-tuning.sh          # Power on battery, GPU video decoding, boot services, disk, firmware
│   ├── containers/
│   │   └── 01-containers.sh      # Podman, kubectl, Helm, kind, minikube, k9s, stern
│   ├── virt/
│   │   └── 01-kvm.sh             # KVM/QEMU/libvirt, nested virt, polkit rules
│   ├── apps/
│   │   └── 01-applications.sh    # Brave, Dropbox, Spotify, JetBrains, Notion, OBS
│   ├── desktop/
│   │   └── 01-paramo.sh          # Páramo look: colors, icons, cursor, fonts, Konsole, Starship
│   ├── network/
│   │   └── 01-vpn.sh             # NM VPN plugins + restore saved VPN profiles
│   └── shell/
│       ├── 01-zsh.sh             # Zsh, Zinit, Starship, Nerd Font, .zshrc
│       └── 02-neovim.sh          # Neovim config with lazy.nvim, LSP, Telescope
├── tools/                        # Run directly, outside install.sh
│   ├── vpn-profiles.sh           # Back up / restore NetworkManager VPN profiles
│   ├── obs-setup.sh              # High-quality OBS recording profile (run by `apps`)
│   └── diagnose-suspend.sh       # Read-only report after an unexpected suspend/freeze
├── configs/
│   ├── kde/Paramo.colors         # Páramo color scheme for Plasma
│   ├── konsole/                  # Páramo Konsole color scheme + profile
│   ├── kitty/                    # Kitty config + Páramo colors
│   ├── wallpapers/paramo.svg     # Default Páramo wallpaper
│   ├── zsh/                      # Additional zsh config snippets
│   ├── neovim/                   # Neovim config templates
│   └── kde/                      # KDE-specific settings
├── logs/                         # Run logs (gitignored)
└── README.md
```

### Design Principles

- **Non-root execution**: `install.sh` must be run as your normal user. `sudo` is invoked only where truly needed, from within scripts.
- **Idempotency**: Every operation checks before acting. Re-running is safe.
- **Strict mode**: All scripts use `set -euo pipefail` and `IFS=$'\n\t'`.
- **Correct home handling**: `real_home()` and `run_as_user()` prevent writing to `/root` when operating in sudo contexts.
- **Modular**: Run any single module with `--only <name>`.
- **Logged**: All output tee'd to `./logs/setup-TIMESTAMP.log`.

---

## 3. Prerequisites

- Fedora 45 Workstation installed (upgrading from 44? see [section 14](#14-upgrading-from-fedora-44))
- KDE Plasma 6 (optional but recommended)
- Active internet connection
- User in `wheel` group (for sudo)
- At least 10 GB free disk space

---

## 4. Usage

```bash
# Clone or copy this repo to your home directory
cd ~/fedora-workstation-setup

# Make executable
chmod +x install.sh scripts/**/*.sh

# Full interactive setup (recommended)
./install.sh

# Preview all actions without executing
./install.sh --dry-run

# Non-interactive (CI/automation)
./install.sh --yes --skip-reboot

# Run only one module
./install.sh --only containers
./install.sh --only shell
./install.sh --only neovim

# After first run (post-reboot), skip the update/reboot steps
./install.sh --skip-reboot
```

### Flags

| Flag | Effect |
|------|--------|
| `--dry-run` | Print all actions without executing. Safe to run anytime. |
| `--yes` / `-y` | Auto-confirm all prompts. |
| `--skip-reboot` | Skip the reboot prompt after system update. |
| `--only <module>` | Run only the specified module (`system`, `repos`, `devtools`, `stability`, `performance`, `tuning`, `containers`, `virt`, `apps`, `shell`, `neovim`, `theme`, `work`, `vpn`). |
| `--vpn-backup FILE` | Restore VPN profiles from a `tools/vpn-profiles.sh` backup (used by the `vpn` module). |

---

## 5. Modules

### `system` — System Update
1. Offers faster DNF downloads (`max_parallel_downloads=10`), then `dnf upgrade --best --allowerasing`
2. Enables RPM Fusion Free + Nonfree
3. Runs `fwupdmgr` firmware check
4. Prompts for reboot (strongly recommended)

### `repos` — Repository Configuration
Configures: Brave (stable), kubectl (pkgs.k8s.io), Helm, GitHub CLI, Flathub.

### `devtools` — Developer Tools
All core build tools, modern CLI replacements, GitHub CLI, SOPS, pre-commit.

### `stability` — Memory pressure
Makes sure zram swap and systemd-oomd (Fedora defaults) are installed and running, and offers zram-friendly kernel memory settings (`/etc/sysctl.d/99-zram-tuning.conf`, reversible). Does not touch suspend settings — see [section 16](#16-unexpected-suspends-or-freezes).

### `performance` — Less background RAM
Each step asks first and is reversible (undo commands are at the top of the script): zram sized to the full RAM with zstd, Baloo indexing file names only, Discover's background update checker off, Dropbox starting only when opened. It also lists recent systemd-oomd kills, so an app that "crashed" for lack of memory is easy to spot. See [section 17](#17-páramo-look-and-a-lighter-desktop).

### `tuning` — Speed and battery beyond RAM
Power profile that follows the charger (tuned-ppd), GPU video decoding on Intel (full ffmpeg + intel-media-driver from RPM Fusion), one question per boot service you may not need (wait-online, ModemManager, CUPS, Bluetooth), Btrfs compression check, weekly TRIM, automatic firmware list refresh, and a read-only report of boot time and the heaviest apps. See [section 18](#18-fresh-install-checklist).

### `containers` — Containers & Kubernetes
Podman stack, rootless config, kubectl, Helm, kind, minikube, k9s, kubectx, stern, kustomize.

### `virt` — Virtualization
KVM/QEMU/libvirt, nested virtualization, polkit rules, user group config.

### `apps` — Applications
Brave (stable; offers to remove Nightly), Dropbox (KDE-compatible, login start optional), Spotify (Flatpak), JetBrains Toolbox (manual), Notion (official Flatpak), OBS Studio (official Flatpak with a high-quality recording profile). Removes Lotion if a previous run installed it.

### `shell` — Shell Environment
Zsh + Zinit + Starship, JetBrains Mono Nerd Font, complete `.zshrc` with aliases.

### `theme` — Páramo look
Breeze + the Páramo color scheme, Papirus-Dark with green folders, Bibata cursor, Inter + JetBrains Mono, Konsole profile, Kitty (Páramo colors, optionally the default terminal), wallpaper, Starship palette and optional RAM/CPU panel widgets. See [section 17](#17-páramo-look-and-a-lighter-desktop).

### `neovim` — Neovim
Neovim config with lazy.nvim: LSP (Mason), Telescope, Treesitter, Catppuccin, completion.

### `work` — Kaskey work environment
Corretto 11 (signing key imported first — Fedora 45 enforces RPM signatures), SDKMAN, SBT, AWS tools, WireGuard.

### `vpn` — VPN
Installs the OpenConnect and OpenVPN NetworkManager/plasma-nm plugins and, if you pass `--vpn-backup FILE` (or answer the prompt), restores the VPN profiles saved with `tools/vpn-profiles.sh`. See [section 15](#15-vpn-profiles-backup--restore).

---

## 6. Application Decisions

### Dropbox on KDE

`nautilus-dropbox` pulls in GNOME file manager extensions — wrong for KDE. The correct approach:
- Install the `dropbox` RPM (from dropbox.com repo) — provides daemon + CLI, no GNOME deps
- Configure a systemd user service to auto-start the daemon
- Dropbox uses native systray, which KDE Plasma 6 supports

### Spotify

Flathub Flatpak is the canonical, most reliable method. Reasons:
- RPM Fusion's Spotify package is often outdated
- Flatpak receives updates from Spotify directly
- Works on Wayland via XWayland (Spotify doesn't support Wayland natively)
- Proper audio via Pipewire's PulseAudio compatibility

### Notion

Notion now ships an **official Linux app** as a Flatpak. The `apps` module installs it per user with Notion's own command, made non-interactive:

```bash
flatpak --user remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak --user install -y --noninteractive --from https://app.linux-packages.notion.com/notion.flatpakref
```

- App ID: `com.notion.app.desktop.notion` · updates with `flatpak --user update` or Discover.
- Lotion (the unofficial wrapper used before) is removed after confirmation. Its local RPM was unsigned, which Fedora 45 no longer installs by default.

### OBS Studio

OBS's official build is the Flathub Flatpak, installed per user. `tools/obs-setup.sh` then writes a recording profile from `configs/obs/`, only if OBS has no configuration yet (`--force` backs up the current one and replaces it):

- **Video:** the screen's own resolution at 60 fps, HEVC through Intel QuickSync at constant quality (ICQ 18). Preset TU4: on the Iris Xe, TU1 and TU2 cannot keep up with 1080p60 and repeat most frames. Without an Intel HEVC encoder it uses x264 (CRF 16). For better quality lower the ICQ number; files grow.
- **Audio:** AAC 320 kbps in three tracks: 1 mix, 2 desktop only, 3 microphone only. The microphone has OBS's RNNoise noise suppression filter.
- **File:** hybrid MP4 (still playable if OBS or the laptop dies mid-recording) in `OBS/` inside the Videos folder.
- **Scene:** "Pantalla completa" with the whole screen. On Wayland, KDE asks which screen to share the first time.

### JetBrains Toolbox

No official RPM. Binary install from JetBrains CDN is the only supported method. Toolbox auto-manages all JetBrains IDEs and keeps them updated.

---

## 7. Shell Configuration

### Why Starship Instead of OMZ + Agnoster

| | Oh My Zsh + Agnoster | Zinit + Starship |
|--|--|--|
| Startup time | 150–400ms | < 30ms |
| Kubernetes context | Plugin required | Built-in |
| Cloud context (AWS/GCP) | Manual setup | Built-in |
| Git status detail | Basic | Rich (stash, diverged, etc.) |
| Language versions | Separate plugins | Built-in |
| Maintenance | High (many plugins) | Low (one binary) |
| Wayland support | Fine | Fine |

**Verdict**: Starship is objectively better for a DevOps workstation. If you prefer OMZ:

```bash
sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
# Then set ZSH_THEME="agnoster" in ~/.zshrc
```

### Key Aliases Added

- `ll`, `la`, `lt` — eza with icons and git status
- `cat` → bat (syntax highlighting, git integration)
- `top` → btop (better process viewer)
- `k` → kubectl; full suite: `kgp`, `kns`, `kctx`, `krun`
- `docker` → podman; `dc` → podman-compose
- `v`, `vi`, `vim` → nvim
- Git: `gs`, `gl`, `gd`, `gp`, `gpl`, `gco`, etc.

---

## 8. Containers & Kubernetes

### Docker Engine: NOT Installed

Fedora is a Red Hat ecosystem OS — Podman is the native, first-class container runtime:
- Rootless by default (better security posture)
- No daemon (no single point of failure)
- OCI-compatible (same images as Docker)
- `podman-docker` provides drop-in compatibility (`/usr/bin/docker` → `podman`)
- Socket-compatible: set `DOCKER_HOST=unix://$XDG_RUNTIME_DIR/podman/podman.sock`

### kind vs Minikube

**kind is recommended** for local Kubernetes development:
- Runs K8s nodes as containers (fast startup, ~< 1 min vs. 3–5 min for Minikube VM)
- Works with Podman: `export KIND_EXPERIMENTAL_PROVIDER=podman`
- Closer to real cluster behavior
- Better for CI simulation

Minikube is installed as an alternative for cases where you need a full VM-based cluster (PCIe passthrough testing, specific network topologies, etc.).

### cgroups v2

Fedora 45 uses **cgroups v2 exclusively** (Podman 6 removed cgroups v1 support). All tools configured here are compatible:
- Podman: full cgroups v2 support since 3.0
- kind: cgroups v2 supported
- minikube: cgroups v2 supported with `--driver=kvm2` or `--driver=podman`

---

## 9. Virtualization

### KVM on Wayland/KDE

virt-manager on Fedora 45 with KDE Plasma 6:
- GTK3 with Wayland ozone backend — works natively
- VM display via Spice (high performance) or VNC — both Wayland compatible
- No XWayland required for the manager itself

### Nested Virtualization

Enabled by default for Intel and AMD CPUs. Verify:
```bash
cat /sys/module/kvm_intel/parameters/nested  # Intel: should print 1
cat /sys/module/kvm_amd/parameters/nested    # AMD: should print 1
```

Use case: Running Kubernetes clusters (kubeadm/kind) inside VMs.

---

## 10. Neovim

### Plugin Architecture

| Layer | Plugin |
|-------|--------|
| Plugin manager | `lazy.nvim` |
| LSP | `nvim-lspconfig` + `mason.nvim` |
| LSP installer | `mason-lspconfig.nvim` |
| Completion | `nvim-cmp` + `LuaSnip` |
| Fuzzy finder | `telescope.nvim` (requires `ripgrep` + `fd`) |
| File tree | `neo-tree.nvim` |
| Syntax | `nvim-treesitter` |
| Formatting | `conform.nvim` |
| Git | `gitsigns.nvim` + `vim-fugitive` |
| Terminal | `toggleterm.nvim` |
| Colorscheme | `catppuccin` |
| Status bar | `lualine.nvim` |
| Buffer tabs | `bufferline.nvim` |
| UI | `noice.nvim` |

### Clipboard on Wayland

`wl-clipboard` is installed. Neovim auto-detects it when `$WAYLAND_DISPLAY` is set. The `clipboard = "unnamedplus"` option syncs vim registers with the system clipboard.

---

## 11. Security Considerations

- **No root shell usage**: `install.sh` must be run as a normal user. Sudo is used only for specific operations (package install, service enable, file writes to /etc).
- **GPG key verification**: All third-party repos have GPG keys imported before use. Never add repos with `gpgcheck=0`.
- **Rootless containers**: Podman runs containers as your user UID. No Docker daemon running as root.
- **SOPS**: Installed for secret management in GitOps workflows. Use with `age` keys (also installed).
- **Dropbox**: The daemon is run as a user-level systemd service, not root.
- **JetBrains Toolbox**: Installed to `~/.local` (user space), not system-wide.
- **Polkit for libvirt**: Explicit polkit rule for the `libvirt` group — avoids overly broad sudo access.
- **Sudo keepalive**: The background sudo keepalive loop is killed via `trap EXIT` — it never persists after setup.

---

## 12. Post-Install Verification Checklist

```bash
# System
grep VERSION_ID /etc/os-release    # Should show 45
uname -r                          # Kernel version
echo $WAYLAND_DISPLAY             # Should be set in Wayland session

# Shell
which zsh && zsh --version
echo $SHELL                       # Should be /usr/bin/zsh after re-login
starship --version

# Developer tools
git --version
gcc --version
rg --version                      # ripgrep
fd --version                      # fd-find
bat --version
eza --version
delta --version                   # git-delta
fzf --version
thefuck --version

# Containers
podman --version
podman run --rm hello-world       # Test rootless container
podman info | grep -A2 "store"    # Should show overlay driver
systemctl --user status podman.socket

# Kubernetes
kubectl version --client
helm version
kind version
minikube version
k9s version

# KVM
virt-host-validate                # Should all show PASS
virsh list --all                  # List VMs
ls -la /dev/kvm                   # Should be accessible

# Applications
brave-browser --version
flatpak list | grep spotify
flatpak --user list --app | grep -i notion   # com.notion.app.desktop.notion

# Memory / stability
swapon --show                     # Should list /dev/zram0
systemctl is-active systemd-oomd  # active
nvim --version                    # Should be 0.10+

# Neovim
nvim +":Lazy health" +qa          # Check lazy.nvim health
nvim +":checkhealth" +qa          # Full health check

# Groups
groups                            # Should include: libvirt, kvm

# Clipboard (Wayland)
echo "test" | wl-copy && wl-paste # Should print "test"
```

---

## 13. Fedora-Specific Caveats

1. **DNF5**: Fedora 45 uses DNF5 as the default package manager. This setup auto-detects `dnf5` vs `dnf`. Most commands are backward-compatible but `dnf5 copr` output format differs slightly.

2. **SELinux**: Fedora runs SELinux in enforcing mode. Do **not** disable it. All configured services are compatible with SELinux enforcing. If you encounter AVC denials, use `audit2allow` or file a bug — don't set `SELINUX=permissive`.

3. **Wayland clipboard**: `xclip`/`xsel` require XWayland. On a native Wayland session, use `wl-copy`/`wl-paste`. Neovim handles this automatically via `wl-clipboard`.

4. **fd binary name**: On Fedora, `fd-find` installs the binary as `fd`. On Debian/Ubuntu it's `fdfind`. Scripts use `fd` directly.

5. **Cgroups v2**: Fedora 45 uses cgroups v2 exclusively. If an old tool requires cgroups v1, do not add `systemd.unified_cgroup_hierarchy=0` to the kernel cmdline — update the tool instead.

6. **KDE Plasma 6**: Uses Wayland-native KWin. XWayland is available for X11 apps. Most apps work natively. GTK3 apps (virt-manager) use the Wayland backend automatically.

7. **Pipewire**: Fedora 45 uses Pipewire for audio (replacing PulseAudio). All installed apps support Pipewire natively or via its PulseAudio compatibility layer.

8. **Flatpak permissions**: Spotify Flatpak has limited filesystem access by design. Use `flatpak override` or Flatseal if you need to expand permissions.

9. **Group membership**: Adding yourself to `libvirt`, `kvm`, `docker` groups requires a complete logout/login to take effect. `newgrp libvirt` works for the current session only.

10. **JetBrains Toolbox + Wayland**: Toolbox itself runs via XWayland. Individual JetBrains IDEs have Wayland support (enable via `_JAVA_AWT_WM_NONREPARENTING=1` in the IDE's `.vmoptions` or use the `--enable-native-access` JVM flag that newer IDEs use automatically).

14. **thefuck on Python 3.12+**: Fedora 45 ships Python 3.15. `thefuck` imports `distutils.spawn`, which was removed from the stdlib in Python 3.12 (PEP 632), causing `ModuleNotFoundError: No module named 'distutils'` on startup. The upstream fix is an open PR not yet released. The workaround — injecting `setuptools` and `imp2importlib` into the pipx venv — is applied automatically by the devtools script. If you installed `thefuck` before this fix was applied, run manually:
    ```bash
    pipx inject thefuck "setuptools>=80,<82"   # setuptools 82 removed pkg_resources
    pipx inject thefuck imp2importlib
    ```
    Track upstream progress at: https://github.com/nvbn/thefuck/pull/1526

15. **RPM signatures are enforced (Fedora 45)**: RPM now refuses packages whose signature can't be verified. Repos with `gpgcheck=1` and an imported key keep working; a downloaded local RPM needs its vendor key imported first (the `work` module does this for Corretto). Don't turn the check off globally.

16. **Podman 6 (Fedora 45)**: slirp4netns, BoltDB and cgroups v1 are gone. Rootless networking uses pasta (`passt` package). If you upgrade in place, see [section 14](#14-upgrading-from-fedora-44) for the BoltDB → SQLite step.

---

## 14. Upgrading from Fedora 44

Two ways to get to 45: a clean install + this repo, or an in-place upgrade. Either way, **back up your VPN profiles first** (section 15).

### Before upgrading (on Fedora 44)

```bash
# 1. Save VPN profiles (outside this repo; copy the file off the disk if you'll reinstall)
tools/vpn-profiles.sh list
tools/vpn-profiles.sh backup ~/vpn-backup --encrypt

# 2. Podman: make sure the container DB is SQLite, not BoltDB (Podman 6 can't read BoltDB)
podman info --format '{{.Host.DatabaseBackend}}'   # want: sqlite
#    If it says boltdb: update to the latest Podman 5.x on F44, reboot, check again.

# 3. Fully update 44 and reboot
sudo dnf upgrade --refresh && sudo reboot
```

### In-place upgrade

```bash
sudo dnf system-upgrade download --releasever=45
sudo dnf offline reboot
```

### After upgrading (on Fedora 45)

```bash
pipx reinstall-all                      # Python 3.14 → 3.15 breaks existing pipx venvs
./install.sh --skip-reboot              # re-apply this setup (idempotent)
tools/vpn-profiles.sh list              # check the VPN profiles survived
```

If a VPN profile used **vpnc** or **fortisslvpn**, Fedora 45 removes that plugin during the upgrade. Re-create it as an OpenConnect profile (protocol *Fortinet SSL VPN* for Fortinet gateways, *Cisco AnyConnect* for Cisco).

---

## 15. VPN Profiles: Backup & Restore

`tools/vpn-profiles.sh` keeps NetworkManager VPN connections (OpenConnect, OpenVPN, L2TP, WireGuard...) across reinstalls.

```bash
tools/vpn-profiles.sh list                              # what's configured + plugins installed
tools/vpn-profiles.sh backup ~/vpn-backup --encrypt     # → ~/vpn-backup/vpn-backup-HOST-DATE.tar.gz.age
tools/vpn-profiles.sh restore ~/vpn-backup/vpn-backup-HOST-DATE.tar.gz.age

# or, as part of a fresh install:
./install.sh --only vpn --vpn-backup ~/vpn-backup/vpn-backup-HOST-DATE.tar.gz.age
```

What goes in the archive:

- VPN and WireGuard profiles from `/etc/NetworkManager/system-connections/`
- Certificate/key files those profiles point to (`ca=`, `cert=`, `key=`...)
- `/etc/wireguard/*.conf`, if present
- The list of VPN plugin packages, so restore installs the right ones

Security notes:

- The archive can hold secrets (WireGuard private keys, saved passwords, certificate keys). It is written with mode `600`, nothing from it is printed, and the script **refuses to write inside this repository**. `.gitignore` also ignores backup archives.
- `--encrypt` uses `age -p` (passphrase). Use it before the file leaves the machine.
- Passwords stored in KWallet are not in the profiles; NetworkManager asks for them on the first connection after restoring.
- Restore never overwrites an existing, different profile or file without asking.

---

## 16. Unexpected Suspends or Freezes

Running out of RAM does **not** suspend a PC: it makes the desktop freeze (thrashing) or gets apps killed. A real suspend comes from KDE's idle timer, the lid or power button, a low-battery action, or something holding/forcing sleep. A freeze that looks like a suspend can also be a GPU/driver hang.

After it happens, run the read-only report:

```bash
tools/diagnose-suspend.sh              # if the PC suspended and you woke it up
tools/diagnose-suspend.sh --previous   # if it froze or you had to force a reboot
```

It writes `~/suspend-report-DATE.txt` (sleep/lid/power events, KDE power settings, systemd-oomd and kernel OOM kills, kernel errors, how the previous boot ended) and prints a short summary. The `stability` module keeps zram and systemd-oomd on so RAM pressure ends in one app being closed instead of a frozen session.

---

## 17. Páramo Look and a Lighter Desktop

### The look

Dark and calm, taken from the high Andean páramo. Two variants, chosen with `PARAMO_VARIANT`:

**Grafito (default)**: neutral graphite surfaces, close to Breeze Dark, with a pale military green (low saturation, no olive) only where your attention is (focus, selection, active tab, cursor). Ochre is kept for warnings. Grey Papirus folders. Wallpaper: `paramo-osos.webp`, spectacled bears among frailejones under a snowy peak (2720×1530); `paramo-grafito.svg` is the flat graphite fallback.

| Name | Hex | Used for |
|------|-----|----------|
| Carbón | `#16181A` | Views, terminal background |
| Grafito | `#202326` | Windows, headers, title bars |
| Pizarra | `#2A2E32` | Buttons, alternate rows, inactive tabs |
| Borde | `#3A3F44` | Inactive borders |
| Niebla | `#E3E5E8` | Text |
| Militar | `#8A9A82` | Focus, links, active tab, cursor |
| Militar claro | `#A4B29C` | Hover, active text |
| Militar oscuro | `#485844` | Selection (white text on it: 7:1 contrast) |
| Ocre | `#D4A940` | Warnings only |

**Verde**: the original all-green look: peat, moss and frailejón greens with an ochre accent, green folders.

| Name | Hex | Used for |
|------|-----|----------|
| Turba | `#161A15` | Views, terminal background |
| Musgo | `#232A21` | Windows, panels |
| Olivo militar | `#4B5A2E` | Selection |
| Frailejón | `#A3B18A` | Focus, links, prompt |
| Niebla | `#E4E6DA` | Text |
| Ocre | `#D4A940` | Hover, highlights, git branch |

Both color schemes are installed, so you can also switch in System Settings → Colors & Themes. The Starship prompt keeps the Páramo palette in both.

It is built on Plasma's own Breeze theme plus a color scheme file, without Kvantum or store themes, so Plasma upgrades don't break it and it adds no RAM.

```bash
./install.sh --only theme                                         # apply (Grafito)
PARAMO_VARIANT=verde ./install.sh --only theme                    # the all-green variant
PARAMO_WALLPAPER=~/Pictures/paramo.jpg ./install.sh --only theme  # with your own photo
```

### Kitty

The `theme` module installs Kitty from Fedora's repos with `~/.config/kitty/paramo.conf` (the chosen variant's colors: `paramo-grafito.conf` or `paramo.conf` from `configs/kitty/`). A new `kitty.conf` is written only if you don't have one; otherwise one `include paramo.conf` line is added (with a backup). Konsole stays installed.

- **Alt+←/→/↑/↓** moves the focus to the split on that side.
- Splits: **Ctrl+Shift+←/→/↑/↓** opens one on that side, **Ctrl+Shift+M** toggles full size, **Ctrl+Shift+W** closes only the current split (no Fn key needed on laptops; F5–F7 stay free for htop, mc…). Tabs move with Ctrl+Tab / Ctrl+Shift+Tab.
- **Ctrl+C / Ctrl+V** copy and paste. Ctrl+C still interrupts when nothing is selected. In Neovim, visual-block mode is Ctrl+Q.
- Ctrl+Alt+T opens Kitty once it is the default terminal (from the next login).
- `kitten ssh lab-server`: SSH that brings your terminal setup along.
- `kitten icat image.png`: images in the terminal. `kitten diff a b`: side-by-side diffs.

Back to stock: System Settings → Colors & Themes → Breeze Dark, or `plasma-apply-colorscheme BreezeDark`.

### Where the RAM goes

On a 16 GB laptop the usual weight is the browser, Electron apps (Notion, Spotify) and background services. When memory runs out, systemd-oomd closes the app using the most, which looks like a crash. Check with:

```bash
journalctl -u systemd-oomd --since "7 days ago" | grep -i killed
```

The `performance` module trims the background; these are manual:

- **Brave**: Settings → System → Performance → Memory Saver on.
- **Notion / Spotify**: as web apps in the browser they share its engine instead of each running their own.

### Anything in Rust?

- **Browser**: Servo (Rust engine) is not ready for daily use yet. Firefox is the browser with the most Rust inside.
- **Desktop**: COSMIC is written in Rust and Fedora 45 has a COSMIC spin. To try it without reinstalling, add it as a second session and pick it at login: `sudo dnf install @cosmic-desktop-environment`. Remove it the same way (`sudo dnf remove @cosmic-desktop-environment`).
- **Terminal tools** already installed by `devtools`/`shell` are Rust: ripgrep, fd, bat, eza, delta, Starship.

---

## 18. Fresh Install Checklist

### Before wiping the disk

1. **VPN profiles** (LIS-UdeA, MikroTik): `tools/vpn-profiles.sh backup ~/vpn-backup --encrypt`, then copy the `.age` file **off the laptop** (USB or cloud). It carries the certificates the profiles use.
2. **Brave**: turn on Brave Sync and save the sync code somewhere safe.
3. **Anything in `~`** not in the cloud: SSH keys (`~/.ssh`), `~/.aws`, `~/.kube`, dotfiles you changed by hand, projects without a remote.
4. **Dual boot**: install Windows first, then Fedora, so Fedora's GRUB stays in charge and finds Windows.

### On the new Fedora 45 (KDE)

```bash
git clone https://github.com/isaacmgz/fedora-autosetup.git ~/fedora-autosetup
cd ~/fedora-autosetup
./install.sh            # reboot when the system module asks
./install.sh --skip-reboot --vpn-backup ~/vpn-backup-FILE.tar.gz.age
```

Run it from a Plasma session (not a TTY), so the `theme` module can apply the look.

### Module order and why

| Order | Module | Why here |
|-------|--------|----------|
| 1 | `system` | Faster DNF, full upgrade, RPM Fusion, firmware check, reboot |
| 2 | `repos` | Brave, kubectl, GitHub CLI, Flathub before anything installs from them |
| 3 | `devtools` | CLI tools later modules use |
| 4 | `stability` | zram + systemd-oomd on before heavy apps arrive |
| 5 | `performance` | Background RAM trims (zram size, Baloo, Discover) |
| 6 | `tuning` | Needs RPM Fusion from `system` for video decoding |
| 7–8 | `containers`, `virt` | Independent |
| 9 | `apps` | Brave, Dropbox (asks about login start), Spotify, **Notion (official Flatpak, unchanged)**, OBS Studio (recording profile included) |
| 10–11 | `shell`, `neovim` | Zsh, Starship, Nerd Font |
| 12 | `theme` | After `shell`: needs the Nerd Font and recolors Starship |
| 13 | `work` | Work toolchain |
| 14 | `vpn` | Last: restores your VPN backup |

Every module asks before it changes anything, so you can say no and run it later with `./install.sh --only <module>`.

After the system module, run the rest one module at a time (`./install.sh --only repos`, `--only devtools`, …) and check each one before the next. Reboot (or log out and back in) at the end: zram grows to the RAM size, the `kvm`/`libvirt` groups apply, and Ctrl+Alt+T opens Kitty.

### Fixed after the 2026-12-20 fresh install (Fedora 45, Plasma 6.8)

| Symptom | Cause | Fix in the repo |
|---|---|---|
| `devtools` stops at `gh`: *signature verification failed* | GitHub CLI's old key `23F3D4EA75716059` expired on 2026-09-05; new packages are signed with `5612B36462313325` | `repos` uses GitHub's official keyring and repairs an old `gh-cli.repo` |
| `kubectl` installs v1.32 (out of support) | Channel pinned in `repos` | Channel `v1.38`; an old `kubernetes.repo` is moved to it, then `sudo dnf upgrade kubectl` |
| Bibata cursor "not found" | Plasma lists cursors from `~/.icons` and `/usr/share/icons`, not `~/.local/share/icons` | `theme` links Bibata into `~/.icons` |
| Ctrl+Alt+T still opens Konsole | The shortcut belongs to Konsole's `.desktop`, not to the default-terminal setting | `theme` moves the shortcut to Kitty (from next login) |
| Touchpad does nothing | The laptop's touchpad key (Fn+F7 on the Aspire Vero) turned it off; Plasma shows an on-screen notice when it toggles | Press it again. Plasma's default keeps the touchpad on with a mouse plugged in, so no module changes it |

### What's worth it, and what isn't

Measured on this laptop (i7-1355U, 15 GiB, Fedora 44, 2026-12-20): memory pressure 0, zram unused, no oomd or kernel OOM kills in 30 days. RAM is not the bottleneck; the wins are small background trims (ABRT ~0.5 GB, Discover notifier ~0.4 GB) and boot (NetworkManager-wait-online 6.6 s).

Already on in Fedora, nothing to do: MGLRU, THP `madvise`, tuned-ppd with `balanced-battery` on battery, Btrfs `compress=zstd:1` + `discard=async`, systemd-oomd.

Not recommended here:

- **zswap instead of zram**: needs a real swap partition or a NOCOW swapfile on Btrfs (which blocks snapshots of that subvolume). Only worth it if you want hibernation.
- **earlyoom**: a second OOM killer next to systemd-oomd; they fight.
- **ananicy-cpp, preload**: Plasma and systemd already prioritise apps with cgroups; preload is pointless on NVMe.
- **TLP, auto-cpufreq, `powertop --auto-tune`**: conflict with tuned-ppd; powertop's USB autosuspend breaks mice and docks.
- **`mitigations=off`**: small speed gain, real security loss.
- **Extreme `swappiness`/"debloat" scripts**: the zram values in `stability` (swappiness 180) are the standard ones for zram; random scripts remove things Plasma needs.
- **sched_ext schedulers (scx_lavd…)**: packaged in Fedora and fun to try live (`sudo scx_lavd`, Ctrl+C returns to the default scheduler), but no clear gain for desktop work; not automated here.
