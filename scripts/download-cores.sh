#!/usr/bin/env bash
set -euo pipefail

# Downloads official darwin releases of yamabiko & tsubasa, verifies SHA-256 checksums,
# and places binaries + upstream LICENSE/NOTICE into Resources/cores/ for bundling.

ARCH_RAW="$(uname -m)"
TARGET_ARCH="arm64"
if [[ "${ARCH_RAW}" == "x86_64" ]]; then
  TARGET_ARCH="amd64"
fi

TSUBASA_TAG="${TSUBASA_TAG:-v301.01}"
YAMABIKO_TAG="${YAMABIKO_TAG:-v300.07}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --arch)
      TARGET_ARCH="$2"
      shift 2
      ;;
    --tsubasa-tag)
      TSUBASA_TAG="$2"
      shift 2
      ;;
    --yamabiko-tag)
      YAMABIKO_TAG="$2"
      shift 2
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST_DIR="${ROOT_DIR}/Resources/cores"
LIC_DIR="${DEST_DIR}/UpstreamLicenses"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

mkdir -p "${DEST_DIR}" "${LIC_DIR}"

TSUBASA_VER="${TSUBASA_TAG#v}"
YAMABIKO_VER="${YAMABIKO_TAG#v}"

echo "==> Fetching yamabiko ${YAMABIKO_TAG} (darwin-${TARGET_ARCH})..."
YAMA_TAR="yamabiko-${YAMABIKO_VER}-darwin-${TARGET_ARCH}.tar.gz"
YAMA_SUM="SHA256SUMS-${YAMABIKO_VER}"
curl -fsSL "https://github.com/AFK-in-RL/yamabiko/releases/download/${YAMABIKO_TAG}/${YAMA_TAR}" -o "${TMP_DIR}/${YAMA_TAR}"
curl -fsSL "https://github.com/AFK-in-RL/yamabiko/releases/download/${YAMABIKO_TAG}/${YAMA_SUM}" -o "${TMP_DIR}/${YAMA_SUM}"

(
  cd "${TMP_DIR}"
  EXPECTED="$(grep " ${YAMA_TAR}\$" "${YAMA_SUM}" | awk '{print $1}')"
  ACTUAL="$(shasum -a 256 "${YAMA_TAR}" | awk '{print $1}')"
  if [[ -z "${EXPECTED}" || "${EXPECTED}" != "${ACTUAL}" ]]; then
    echo "ERROR: SHA-256 verification failed for ${YAMA_TAR}" >&2
    exit 1
  fi
  echo "    SHA-256 verified: ${ACTUAL}"
)

mkdir -p "${TMP_DIR}/yamabiko_ext"
tar -xzf "${TMP_DIR}/${YAMA_TAR}" -C "${TMP_DIR}/yamabiko_ext"
YAMA_BIN="$(find "${TMP_DIR}/yamabiko_ext" -type f -name "yamabiko" | head -n 1)"
cp "${YAMA_BIN}" "${DEST_DIR}/yamabiko"
chmod 0755 "${DEST_DIR}/yamabiko"

# Preserve upstream license and third-party notices verbatim
for f in LICENSE NOTICE THIRD-PARTY-LICENSES.txt; do
  FOUND="$(find "${TMP_DIR}/yamabiko_ext" -type f -name "${f}" | head -n 1 || true)"
  if [[ -n "${FOUND}" ]]; then
    cp "${FOUND}" "${LIC_DIR}/yamabiko-${f}"
  fi
done

echo "==> Fetching tsubasa ${TSUBASA_TAG} (darwin-${TARGET_ARCH})..."
TSU_TAR="tsubasa-${TSUBASA_VER}-darwin-${TARGET_ARCH}.tar.gz"
TSU_SUM="SHA256SUMS-${TSUBASA_VER}"
if curl -fsSL "https://github.com/AFK-in-RL/tsubasa/releases/download/${TSUBASA_TAG}/${TSU_TAR}" -o "${TMP_DIR}/${TSU_TAR}" 2>/dev/null; then
  curl -fsSL "https://github.com/AFK-in-RL/tsubasa/releases/download/${TSUBASA_TAG}/${TSU_SUM}" -o "${TMP_DIR}/${TSU_SUM}"
  (
    cd "${TMP_DIR}"
    EXPECTED="$(grep " ${TSU_TAR}\$" "${TSU_SUM}" | awk '{print $1}')"
    ACTUAL="$(shasum -a 256 "${TSU_TAR}" | awk '{print $1}')"
    if [[ -z "${EXPECTED}" || "${EXPECTED}" != "${ACTUAL}" ]]; then
      echo "ERROR: SHA-256 verification failed for ${TSU_TAR}" >&2
      exit 1
    fi
    echo "    SHA-256 verified: ${ACTUAL}"
  )
  mkdir -p "${TMP_DIR}/tsubasa_ext"
  tar -xzf "${TMP_DIR}/${TSU_TAR}" -C "${TMP_DIR}/tsubasa_ext"
  for bin in tsubasa-client tsubasa-tun; do
    FOUND_BIN="$(find "${TMP_DIR}/tsubasa_ext" -type f -name "${bin}" | head -n 1 || true)"
    if [[ -n "${FOUND_BIN}" ]]; then
      cp "${FOUND_BIN}" "${DEST_DIR}/${bin}"
      chmod 0755 "${DEST_DIR}/${bin}"
    fi
  done
  for f in LICENSE NOTICE; do
    FOUND="$(find "${TMP_DIR}/tsubasa_ext" -type f -name "${f}" | head -n 1 || true)"
    if [[ -n "${FOUND}" ]]; then
      cp "${FOUND}" "${LIC_DIR}/tsubasa-${f}"
    fi
  done
else
  echo "    Note: tsubasa darwin-${TARGET_ARCH} archive not found for ${TSUBASA_TAG}; yamabiko already embeds the full tsubasa client/TUN engine."
fi

xattr -cr "${DEST_DIR}" 2>/dev/null || true
echo "==> Cores ready in ${DEST_DIR}:"
ls -lh "${DEST_DIR}"
