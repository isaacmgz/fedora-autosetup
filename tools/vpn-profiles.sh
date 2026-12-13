#!/usr/bin/env bash
# =============================================================================
# tools/vpn-profiles.sh — Back up and restore NetworkManager VPN profiles
# =============================================================================
#
# Keeps your VPN connections (e.g. the university VPN) across a reinstall or a
# Fedora release upgrade.
#
# USAGE:
#   tools/vpn-profiles.sh list
#   tools/vpn-profiles.sh backup  [DEST_DIR] [--encrypt]
#   tools/vpn-profiles.sh restore ARCHIVE
#
#   DEST_DIR defaults to ~/vpn-backup. It must be OUTSIDE this repository.
#   --encrypt  wraps the archive with `age -p` (passphrase). Recommended if the
#              archive will leave the machine (USB, Dropbox, Drive...).
#
# WHAT IS SAVED:
#   - /etc/NetworkManager/system-connections/*.nmconnection whose type is
#     vpn or wireguard (openconnect, openvpn, l2tp, wireguard, ...)
#   - Certificate/key files those profiles point to (ca=, cert=, key=, ...)
#   - /etc/wireguard/*.conf, if present
#   - The list of NetworkManager / plasma-nm VPN plugin packages installed
#
# SECURITY:
#   - Profiles can contain secrets (WireGuard private keys, saved passwords,
#     private keys of certificates). The archive is created with mode 600 and
#     NOTHING from it is printed — only connection names and file names.
#   - Passwords stored in KWallet are NOT in the profiles; you re-enter them
#     on the first connection after restoring.
#   - Never commit the archive. This script refuses to write inside the repo.
# =============================================================================
set -euo pipefail
IFS=$'\n\t'

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "${TOOLS_DIR}/.." && pwd)"
LIB_DIR="${LIB_DIR:-${REPO_DIR}/lib}"

DRY_RUN="${DRY_RUN:-false}"
AUTO_YES="${AUTO_YES:-false}"

# shellcheck source=../lib/helpers.sh
source "${LIB_DIR}/helpers.sh"
# shellcheck source=../lib/pkg.sh
source "${LIB_DIR}/pkg.sh"

NM_DIR="/etc/NetworkManager/system-connections"
WG_DIR="/etc/wireguard"
REAL_USER="${SUDO_USER:-${USER}}"
REAL_HOME="$(real_home)"

usage() {
  sed -n '5,17p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

# ── Helpers ───────────────────────────────────────────────────────────────────

# Print the NetworkManager files that hold VPN / WireGuard profiles
_vpn_profile_files() {
  sudo find "${NM_DIR}" -maxdepth 1 -type f -name '*.nmconnection' -print0 2>/dev/null \
    | sudo xargs -0 -r grep -lE '^type=(vpn|wireguard)$' 2>/dev/null || true
}

# Read one key from a profile (first match), via sudo, without printing secrets
_profile_value() {
  local file="$1" key="$2"
  sudo grep -m1 -E "^${key}=" "${file}" 2>/dev/null | cut -d= -f2- || true
}

# Absolute file paths a profile references (certificates, keys, configs)
_profile_file_refs() {
  local file="$1"
  sudo grep -E '^[A-Za-z0-9_.-]+=/' "${file}" 2>/dev/null | cut -d= -f2- || true
}

# Map a NetworkManager VPN service-type to the plugin packages that provide it
_plugins_for_service() {
  case "$1" in
    *openconnect) printf '%s\n' NetworkManager-openconnect plasma-nm-openconnect ;;
    *openvpn)     printf '%s\n' NetworkManager-openvpn plasma-nm-openvpn ;;
    *l2tp)        printf '%s\n' NetworkManager-l2tp plasma-nm-l2tp ;;
    *libreswan)   printf '%s\n' NetworkManager-libreswan plasma-nm-libreswan ;;
    *strongswan)  printf '%s\n' NetworkManager-strongswan plasma-nm-strongswan ;;
    *sstp)        printf '%s\n' NetworkManager-sstp plasma-nm-sstp ;;
    *pptp)        printf '%s\n' NetworkManager-pptp plasma-nm-pptp ;;
    # Retired in Fedora 45: still tried (works on older releases), and the
    # OpenConnect plugin is added as the migration target.
    *vpnc)        printf '%s\n' NetworkManager-vpnc plasma-nm-vpnc NetworkManager-openconnect plasma-nm-openconnect ;;
    *fortisslvpn) printf '%s\n' NetworkManager-fortisslvpn plasma-nm-fortisslvpn NetworkManager-openconnect plasma-nm-openconnect ;;
    *) ;;
  esac
}

# Fedora 45 retired the vpnc and fortisslvpn NetworkManager plugins
_warn_retired_plugin() {
  local name="$1" service="$2"
  case "${service}" in
    *vpnc)
      log_warn "'${name}' uses the vpnc plugin, which Fedora 45 removed."
      log_warn "  Cisco gateways usually work with openconnect (protocol AnyConnect);"
      log_warn "  IPsec/IKE gateways can move to libreswan. Re-create the profile there."
      ;;
    *fortisslvpn)
      log_warn "'${name}' uses the fortisslvpn plugin, which Fedora 45 removed."
      log_warn "  Fortinet gateways work with openconnect: create an OpenConnect VPN"
      log_warn "  profile with VPN protocol 'Fortinet SSL VPN' and the same gateway."
      ;;
  esac
}

_refuse_inside_repo() {
  local target
  target="$(realpath -m "$1")"
  if [[ "${target}" == "${REPO_DIR}" || "${target}" == "${REPO_DIR}/"* ]]; then
    die "Refusing to use ${target}: it is inside the repository. Pick a path outside ${REPO_DIR}."
  fi
}

# ── list ──────────────────────────────────────────────────────────────────────
cmd_list() {
  log_section "VPN profiles on this machine"
  local found=false
  local f name type service
  for f in $(_vpn_profile_files); do
    found=true
    name="$(_profile_value "${f}" id)"
    type="$(_profile_value "${f}" type)"
    service="$(_profile_value "${f}" service-type)"
    log_info "${name}  [${type}${service:+ · ${service##*.}}]  ← $(basename "${f}")"
    _warn_retired_plugin "${name}" "${service}"
  done
  "${found}" || log_warn "No VPN or WireGuard profiles found in ${NM_DIR}"

  if sudo test -d "${WG_DIR}"; then
    local wg
    wg="$(sudo find "${WG_DIR}" -maxdepth 1 -name '*.conf' -printf '%f\n' 2>/dev/null || true)"
    [[ -n "${wg}" ]] && log_info "WireGuard configs in ${WG_DIR}: ${wg//$'\n'/, }"
  fi

  log_info "VPN plugin packages installed:"
  rpm -qa --qf '%{NAME}\n' | grep -E '^(NetworkManager-(openconnect|openvpn|vpnc|fortisslvpn|l2tp|libreswan|strongswan|sstp|pptp|ssh)|plasma-nm-)' | sort | sed 's/^/    /' || echo "    (none)"
}

# ── backup ────────────────────────────────────────────────────────────────────
cmd_backup() {
  local dest="${REAL_HOME}/vpn-backup"
  local encrypt=false
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --encrypt) encrypt=true ;;
      -*) die "Unknown option for backup: $1" ;;
      *) dest="$1" ;;
    esac
    shift
  done

  _refuse_inside_repo "${dest}"
  if "${encrypt}" && ! has_cmd age; then
    die "--encrypt needs 'age' (sudo ${DNF_CMD} install age)"
  fi

  sudo -v || die "sudo is needed to read ${NM_DIR}"

  local profiles
  profiles="$(_vpn_profile_files)"
  if [[ -z "${profiles}" ]] && ! sudo test -d "${WG_DIR}"; then
    die "No VPN profiles found — nothing to back up."
  fi

  local ts host stage archive
  ts="$(date +%Y%m%d-%H%M%S)"
  host="$(hostname -s 2>/dev/null || echo host)"
  umask 077
  stage="$(mktemp -d)"
  # shellcheck disable=SC2064
  trap "rm -rf '${stage}'" EXIT
  mkdir -p "${stage}/system-connections" "${stage}/files"

  local uid gid
  uid="$(id -u "${REAL_USER}")"
  gid="$(id -g "${REAL_USER}")"

  log_section "Backing up VPN profiles"
  {
    echo "created=${ts}"
    echo "host=${host}"
    echo "user=${REAL_USER}"
    echo "fedora=$(. /etc/os-release && echo "${VERSION_ID:-?}")"
  } > "${stage}/manifest.txt"

  local f name service ref
  for f in ${profiles}; do
    name="$(_profile_value "${f}" id)"
    service="$(_profile_value "${f}" service-type)"
    sudo install -m 600 -o "${uid}" -g "${gid}" "${f}" "${stage}/system-connections/"
    echo "profile=${name}|$(basename "${f}")|${service}" >> "${stage}/manifest.txt"
    log_success "Profile: ${name}"
    _warn_retired_plugin "${name}" "${service}"

    for ref in $(_profile_file_refs "${f}"); do
      if sudo test -f "${ref}"; then
        # Parent dirs are created as the user so the staging dir can be cleaned up
        mkdir -p "${stage}/files$(dirname "${ref}")"
        sudo install -m 600 -o "${uid}" -g "${gid}" "${ref}" "${stage}/files${ref}"
        echo "file=${ref}" >> "${stage}/manifest.txt"
        log_success "  + referenced file: ${ref}"
      else
        log_warn "  Referenced file not found (skipped): ${ref}"
      fi
    done
  done

  if sudo test -d "${WG_DIR}"; then
    local wgconf
    for wgconf in $(sudo find "${WG_DIR}" -maxdepth 1 -type f -name '*.conf' 2>/dev/null); do
      mkdir -p "${stage}/files${WG_DIR}"
      sudo install -m 600 -o "${uid}" -g "${gid}" "${wgconf}" "${stage}/files${wgconf}"
      echo "file=${wgconf}" >> "${stage}/manifest.txt"
      log_success "WireGuard config: ${wgconf}"
    done
  fi

  rpm -qa --qf '%{NAME}\n' \
    | grep -E '^(NetworkManager-(openconnect|openvpn|vpnc|fortisslvpn|l2tp|libreswan|strongswan|sstp|pptp|ssh)|plasma-nm-)' \
    | sort > "${stage}/plugins.txt" || true

  mkdir -p "${dest}"
  chmod 700 "${dest}"
  archive="${dest}/vpn-backup-${host}-${ts}.tar.gz"

  if "${DRY_RUN}"; then
    log_dry "Would write ${archive}$("${encrypt}" && echo .age)"
    return 0
  fi

  if "${encrypt}"; then
    archive="${archive}.age"
    log_info "age will ask for a passphrase — keep it somewhere safe."
    tar -C "${stage}" -czf - . | age -p -o "${archive}"
  else
    tar -C "${stage}" -czf "${archive}" .
  fi
  chmod 600 "${archive}"

  log_success "Backup written: ${archive}"
  log_warn "This file can contain VPN keys or saved passwords. Keep it private;"
  log_warn "copy it off this disk before reinstalling (USB, encrypted cloud...)."
  "${encrypt}" || log_info "Tip: use --encrypt before uploading it anywhere."
}

# ── restore ───────────────────────────────────────────────────────────────────
cmd_restore() {
  local archive="${1:-}"
  [[ -n "${archive}" ]] || die "Usage: $(basename "$0") restore ARCHIVE"
  [[ -f "${archive}" ]] || die "Archive not found: ${archive}"

  sudo -v || die "sudo is needed to write ${NM_DIR}"

  local stage
  umask 077
  stage="$(mktemp -d)"
  # shellcheck disable=SC2064
  trap "rm -rf '${stage}'" EXIT

  log_section "Restoring VPN profiles"
  if [[ "${archive}" == *.age ]]; then
    has_cmd age || die "This archive is encrypted; install age first (sudo ${DNF_CMD} install age)"
    age -d "${archive}" | tar -C "${stage}" -xzf -
  else
    tar -C "${stage}" -xzf "${archive}"
  fi
  [[ -f "${stage}/manifest.txt" ]] || die "Not a vpn-profiles.sh backup (manifest.txt missing)"

  # 1. Plugins needed by the profiles in the backup
  local plugins=() line service name file p
  # Read the manifest on fd 3 so confirm() keeps reading answers from the terminal
  while IFS= read -r line <&3; do
    [[ "${line}" == profile=* ]] || continue
    line="${line#profile=}"
    name="${line%%|*}"
    service="${line##*|}"
    _warn_retired_plugin "${name}" "${service}"
    for p in $(_plugins_for_service "${service}"); do plugins+=("${p}"); done
  done 3< "${stage}/manifest.txt"
  if [[ ${#plugins[@]} -gt 0 ]]; then
    log_step "Installing VPN plugins required by the backup"
    # shellcheck disable=SC2207
    plugins=($(printf '%s\n' "${plugins[@]}" | sort -u))
    dnf_install_optional "${plugins[@]}"
  fi

  # 2. Referenced files (certificates, keys, WireGuard configs)
  local uid gid
  uid="$(id -u "${REAL_USER}")"
  gid="$(id -g "${REAL_USER}")"
  while IFS= read -r line <&3; do
    [[ "${line}" == file=* ]] || continue
    file="${line#file=}"
    if sudo test -e "${file}" && ! sudo cmp -s "${stage}/files${file}" "${file}"; then
      confirm "${file} exists and differs. Overwrite it?" || { log_skip "${file}"; continue; }
    fi
    if [[ "${file}" == "${REAL_HOME}/"* ]]; then
      # Inside your home: recreate folders as you, so they don't end up owned by root
      mkdir -p "$(dirname "${file}")"
      run_cmd --as-root install -m 600 -o "${uid}" -g "${gid}" "${stage}/files${file}" "${file}"
    else
      run_cmd --as-root install -D -m 600 -o root -g root "${stage}/files${file}"  "${file}"
    fi
    log_success "Restored file: ${file}"
  done 3< "${stage}/manifest.txt"

  # 3. Connection profiles
  local backup_user
  backup_user="$(grep -m1 '^user=' "${stage}/manifest.txt" | cut -d= -f2-)"
  if [[ -n "${backup_user}" && "${backup_user}" != "${REAL_USER}" ]]; then
    log_warn "Backup was made by user '${backup_user}', you are '${REAL_USER}'."
    log_warn "Profiles limited to that user (permissions=user:...) may need editing in plasma-nm."
  fi

  for file in "${stage}"/system-connections/*.nmconnection; do
    [[ -f "${file}" ]] || continue
    local target
    target="${NM_DIR}/$(basename "${file}")"
    if sudo cmp -s "${file}" "${target}"; then
      log_skip "Profile $(basename "${file}" .nmconnection) (already identical)"
      continue
    elif sudo test -e "${target}"; then
      confirm "Profile $(basename "${file}") already exists. Overwrite it?" || { log_skip "$(basename "${file}")"; continue; }
    fi
    run_cmd --as-root install -m 600 -o root -g root "${file}" "${target}"
    log_success "Restored profile: $(basename "${file}" .nmconnection)"
  done

  if has_cmd restorecon; then
    run_cmd --as-root restorecon -R "${NM_DIR}"
    sudo test -d "${WG_DIR}" && run_cmd --as-root restorecon -R "${WG_DIR}"
  fi
  run_cmd --as-root nmcli connection reload

  log_success "VPN profiles restored. Check them in System Settings → Wi-Fi & Networking."
  log_info "Passwords that lived in KWallet are not in the backup — you'll be asked on first connect."
}

# ── Main ──────────────────────────────────────────────────────────────────────
main() {
  local cmd="${1:-}"
  [[ $# -gt 0 ]] && shift
  case "${cmd}" in
    list)    cmd_list ;;
    backup)  cmd_backup "$@" ;;
    restore) cmd_restore "$@" ;;
    -h|--help|help|"") usage ;;
    *) die "Unknown command: ${cmd} (use list | backup | restore)" ;;
  esac
}

# Only run when executed, not when sourced by the vpn module
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
