#!/usr/bin/env bash
# =============================================================================
# tools/obs-setup.sh — High-quality recording profile for the OBS Flatpak
# =============================================================================
# Creates the OBS profile "Calidad" and the scene collection "Pantalla" from
# configs/obs/. Run by the `apps` module; also works on its own, without sudo:
#   ./tools/obs-setup.sh            # does nothing if OBS is already configured
#   ./tools/obs-setup.sh --force    # backs up the current config, then rewrites
#
# Screen resolution at 60 fps. Intel GPUs that encode HEVC use QuickSync in
# constant-quality mode (ICQ 18); anything else falls back to x264 (CRF 16).
# Close OBS first: it rewrites its config on exit.
# =============================================================================
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${REPO_DIR}/configs/obs"
APP_ID="com.obsproject.Studio"
CONF="${OBS_CONFIG_DIR:-${HOME}/.var/app/${APP_ID}/config/obs-studio}"

if flatpak ps --columns=application 2>/dev/null | grep -qx "${APP_ID}"; then
  echo "OBS is open: close it and run this again." >&2
  exit 1
fi

if [[ -e "${CONF}/user.ini" || -e "${CONF}/global.ini" ]]; then
  if [[ "${1:-}" != "--force" ]]; then
    echo "OBS is already configured (${CONF}); use --force to replace it."
    exit 0
  fi
  backup="${CONF}.bak-$(date +%Y%m%d-%H%M%S)"
  mv "${CONF}" "${backup}"
  echo "Previous config saved in ${backup}"
fi

# ── Screen size: the current mode (marked with *) of the first screen ─────────
res="$(kscreen-doctor -o 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' \
  | grep -oE '[0-9]+x[0-9]+@[0-9.]+!?\*' | head -1 | cut -d@ -f1 || true)"
res="${res:-1920x1080}"
width="${res%x*}" height="${res#*x}"

# ── Encoder: QuickSync HEVC when the GPU has it ───────────────────────────────
encoder=obs_x264 settings=recordEncoder-x264.json
va="$(vainfo 2>/dev/null || true)"
if grep -q 'Intel iHD' <<<"${va}" && grep -qE 'HEVCMain +:.*EncSlice' <<<"${va}"; then
  encoder=obs_qsv11_hevc settings=recordEncoder-qsv.json
fi

videos="$(xdg-user-dir VIDEOS 2>/dev/null || true)"
[[ -n "${videos}" && "${videos}" != "${HOME}" ]] || videos="${HOME}/Videos"
videos="${videos}/OBS"

profile="${CONF}/basic/profiles/Calidad"
mkdir -p "${profile}" "${CONF}/basic/scenes" "${videos}"

fill() {
  sed -e "s|@WIDTH@|${width}|g" -e "s|@HEIGHT@|${height}|g" \
      -e "s|@ENCODER@|${encoder}|g" -e "s|@VIDEOS@|${videos}|g" "$1"
}
fill "${SRC}/basic.ini"   > "${profile}/basic.ini"
fill "${SRC}/scenes.json" > "${CONF}/basic/scenes/Pantalla.json"
cp "${SRC}/${settings}" "${profile}/recordEncoder.json"

printf '[General]\nFirstRun=true\n' > "${CONF}/global.ini"
cat > "${CONF}/user.ini" <<INI
[General]
FirstRun=true

[Basic]
Profile=Calidad
ProfileDir=Calidad
SceneCollection=Pantalla
SceneCollectionFile=Pantalla
INI

echo "OBS ready: ${width}x${height} at 60 fps, ${encoder}, recordings in ${videos}"
