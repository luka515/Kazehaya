#!/usr/bin/env bash
set -euo pipefail

# Builds Kazehaya in Release configuration, constructs Kazehaya.app,
# applies macOS Ad-hoc code signing (--sign -), and outputs .zip (via ditto), .dmg, and SHA256SUMS.txt.

APP_NAME="Kazehaya"
VERSION="0.1.0"
SKIP_DMG="false"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version)
      VERSION="$2"
      shift 2
      ;;
    --skip-dmg)
      SKIP_DMG="true"
      shift 1
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="${ROOT_DIR}/dist"
APP_DIR="${DIST_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RES_DIR="${CONTENTS_DIR}/Resources"

ARCH="$(uname -m)"
echo "==> Building ${APP_NAME} v${VERSION} (${ARCH})..."
cd "${ROOT_DIR}"
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/${APP_NAME}"
if [[ ! -f "${BIN_PATH}" ]]; then
  echo "ERROR: Compiled executable not found at ${BIN_PATH}" >&2
  exit 1
fi

rm -rf "${DIST_DIR}"
mkdir -p "${MACOS_DIR}" "${RES_DIR}"

cp "${BIN_PATH}" "${MACOS_DIR}/${APP_NAME}"
chmod 0755 "${MACOS_DIR}/${APP_NAME}"

# Stamp version into Info.plist
sed "s/<string>0.1.0<\/string>/<string>${VERSION}<\/string>/g" "${ROOT_DIR}/Resources/Info.plist" > "${CONTENTS_DIR}/Info.plist"

# Copy LICENSE and NOTICE into bundle Resources
cp "${ROOT_DIR}/LICENSE" "${RES_DIR}/LICENSE"
cp "${ROOT_DIR}/NOTICE" "${RES_DIR}/NOTICE"

# Copy optional AppIcon.icns if user added one
if [[ -f "${ROOT_DIR}/Resources/AppIcon.icns" ]]; then
  cp "${ROOT_DIR}/Resources/AppIcon.icns" "${RES_DIR}/AppIcon.icns"
  /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "${CONTENTS_DIR}/Info.plist" 2>/dev/null || true
fi

# Bundle upstream cores if pre-downloaded into Resources/cores/
if [[ -d "${ROOT_DIR}/Resources/cores" ]]; then
  echo "==> Embedding pre-downloaded cores into ${APP_NAME}.app/Contents/Resources/cores..."
  mkdir -p "${RES_DIR}/cores"
  cp -R "${ROOT_DIR}/Resources/cores/"* "${RES_DIR}/cores/"
  for bin in "${RES_DIR}/cores/"*; do
    if [[ -f "${bin}" && -x "${bin}" ]]; then
      echo "    Ad-hoc signing embedded core: $(basename "${bin}")"
      codesign --force --sign - "${bin}"
    fi
  done
fi

echo "==> Applying Ad-hoc signature to ${APP_NAME}.app..."
xattr -cr "${APP_DIR}" 2>/dev/null || true
codesign --force --deep --sign - "${APP_DIR}"
codesign --verify --deep --strict --verbose=2 "${APP_DIR}"

ZIP_NAME="${APP_NAME}-${VERSION}-macos-${ARCH}.zip"
echo "==> Creating archive ${ZIP_NAME} via ditto..."
ditto -c -k --sequesterRsrc --keepParent "${APP_DIR}" "${DIST_DIR}/${ZIP_NAME}"

if [[ "${SKIP_DMG}" != "true" ]]; then
  DMG_NAME="${APP_NAME}-${VERSION}-macos-${ARCH}.dmg"
  DMG_STAGE="${DIST_DIR}/dmg_stage"
  mkdir -p "${DMG_STAGE}"
  cp -R "${APP_DIR}" "${DMG_STAGE}/"
  ln -s /Applications "${DMG_STAGE}/Applications"
  echo "==> Creating disk image ${DMG_NAME}..."
  hdiutil create -volname "${APP_NAME}" -srcfolder "${DMG_STAGE}" -ov -format UDZO "${DIST_DIR}/${DMG_NAME}"
  rm -rf "${DMG_STAGE}"
fi

(
  cd "${DIST_DIR}"
  shasum -a 256 ${APP_NAME}-* > SHA256SUMS.txt
  echo "==> Artifacts generated in ${DIST_DIR}:"
  cat SHA256SUMS.txt
)
