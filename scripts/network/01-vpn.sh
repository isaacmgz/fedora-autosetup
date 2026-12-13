#!/usr/bin/env bash
# =============================================================================
# scripts/network/01-vpn.sh — VPN plugins + optional restore of saved profiles
# =============================================================================
#
# 1. Installs the NetworkManager + plasma-nm VPN plugins most university and
#    company VPNs use (OpenConnect, OpenVPN). WireGuard tools are installed by
#    the work module.
# 2. Optionally restores VPN profiles saved with tools/vpn-profiles.sh.
#
# Restoring needs a backup made BEFORE the reinstall/upgrade:
#   tools/vpn-profiles.sh backup ~/vpn-backup --encrypt
# Then, on the fresh system:
#   ./install.sh --only vpn --vpn-backup ~/vpn-backup/vpn-backup-*.tar.gz.age
#
# FEDORA 45 NOTE: NetworkManager-vpnc and NetworkManager-fortisslvpn were
# retired. Fortinet gateways work through OpenConnect ("Fortinet SSL VPN"
# protocol); Cisco gateways through OpenConnect (AnyConnect) or libreswan.
# =============================================================================
set -euo pipefail
IFS=$'\n\t'

source "${LIB_DIR}/helpers.sh"
source "${LIB_DIR}/pkg.sh"

log_section "VPN (NetworkManager plugins & saved profiles)"

# =============================================================================
# 1. VPN plugins
# =============================================================================
log_step "Installing NetworkManager VPN plugins"
dnf_install_optional \
  NetworkManager-openconnect \
  plasma-nm-openconnect \
  NetworkManager-openvpn \
  plasma-nm-openvpn

# =============================================================================
# 2. Restore saved profiles (optional)
# =============================================================================
VPN_TOOL="${SCRIPT_DIR}/tools/vpn-profiles.sh"
VPN_BACKUP="${VPN_BACKUP:-}"

if [[ -z "${VPN_BACKUP}" ]] && ! "${AUTO_YES}"; then
  if confirm "Restore VPN profiles from a backup made with tools/vpn-profiles.sh?"; then
    echo -en "${CLR_YELLOW}Path to the backup archive: ${CLR_RESET}"
    read -r VPN_BACKUP
    VPN_BACKUP="${VPN_BACKUP/#\~/${HOME}}"
  fi
fi

if [[ -n "${VPN_BACKUP}" ]]; then
  if "${DRY_RUN}"; then
    log_dry "${VPN_TOOL} restore ${VPN_BACKUP}"
  else
    bash "${VPN_TOOL}" restore "${VPN_BACKUP}"
  fi
else
  log_skip "VPN profile restore (no backup given — use --vpn-backup FILE)"
  log_info "Before your next reinstall/upgrade, save them with:"
  echo "    ${VPN_TOOL} backup ~/vpn-backup --encrypt"
fi

log_success "VPN module complete"
