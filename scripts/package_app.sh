#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="${ROOT_DIR}/dist"
APP_NAME="MacCAD"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
DMG_PATH="${DIST_DIR}/${APP_NAME}.dmg"
SCRATCH_DIR="${SCRATCH_DIR:-${ROOT_DIR}/.build}"

mkdir -p "${DIST_DIR}"

echo "==> Building ${APP_NAME} (release)..."
swift build -c release --package-path "${ROOT_DIR}" --scratch-path "${SCRATCH_DIR}"

BIN_PATH="${SCRATCH_DIR}/release/${APP_NAME}"
if [[ ! -f "${BIN_PATH}" ]]; then
  BIN_PATH="$(find "${SCRATCH_DIR}" -path "*/release/${APP_NAME}" -type f | head -n 1)"
fi
if [[ ! -f "${BIN_PATH}" ]]; then
  echo "ERROR: Built executable not found under ${SCRATCH_DIR}" >&2
  exit 1
fi

echo "==> Assembling ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
chmod +x "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp "${ROOT_DIR}/Resources/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"

for icns in "${ROOT_DIR}"/Resources/*.icns; do
  if [[ -f "${icns}" ]]; then
    cp "${icns}" "${APP_BUNDLE}/Contents/Resources/"
  fi
done
if [[ ! -f "${APP_BUNDLE}/Contents/Resources/AppIcon.icns" && -f "${ROOT_DIR}/Resources/AppIcon.png" ]]; then
  ICONSET_DIR="$(mktemp -d)/MacCAD.iconset"
  mkdir -p "${ICONSET_DIR}"
  for sz in 16 32 128 256 512; do
    sips -z "${sz}" "${sz}" "${ROOT_DIR}/Resources/AppIcon.png" --out "${ICONSET_DIR}/icon_${sz}x${sz}.png" >/dev/null
    sz2=$((sz * 2))
    sips -z "${sz2}" "${sz2}" "${ROOT_DIR}/Resources/AppIcon.png" --out "${ICONSET_DIR}/icon_${sz}x${sz}@2x.png" >/dev/null
  done
  iconutil -c icns "${ICONSET_DIR}" -o "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
fi

# Optionally embed maiyulao-cad binary if supplied via BUNDLE_MAIYULAO_BIN
if [[ -n "${BUNDLE_MAIYULAO_BIN:-}" && -x "${BUNDLE_MAIYULAO_BIN}" ]]; then
  echo "==> Bundling maiyulao-cad from ${BUNDLE_MAIYULAO_BIN}..."
  cp "${BUNDLE_MAIYULAO_BIN}" "${APP_BUNDLE}/Contents/Resources/maiyulao-cad"
  chmod +x "${APP_BUNDLE}/Contents/Resources/maiyulao-cad"
fi

echo "==> Ad-hoc code signing ${APP_BUNDLE}..."
codesign --force --deep --sign - "${APP_BUNDLE}"

echo "==> Creating DMG at ${DMG_PATH}..."
rm -f "${DMG_PATH}"
STAGE_DIR="$(mktemp -d)"
cp -R "${APP_BUNDLE}" "${STAGE_DIR}/"
ln -s /Applications "${STAGE_DIR}/Applications"
hdiutil create -volname "${APP_NAME}" -srcfolder "${STAGE_DIR}" -ov -format UDZO "${DMG_PATH}" >/dev/null
rm -rf "${STAGE_DIR}"

echo "==> Done:"
ls -lh "${DMG_PATH}"
