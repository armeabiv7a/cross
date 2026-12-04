#!/usr/bin/bash
set -euo pipefail

# TODO: Add GDB download support
# TODO: Add GNU mirrors in case main URL is unavailable 

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
ROOT="${ROOT:-$(cd -- "$SCRIPT_DIR/.." && pwd)}"
WORKSPACE="${WORKSPACE:-$ROOT/workspace}"
CACHE_DIR="$WORKSPACE/cache"
BINUTILS_CACHE="$CACHE_DIR/binutils"
GCC_CACHE="$CACHE_DIR/gcc"
TMP_DIR="$(mktemp -d)"

SRC_URL="${SRC_URL:-https://ftp.gnu.org/gnu/}"
BINUTILS_VER="${BINUTILS_VER:-latest}"
GCC_VER="${GCC_VER:-latest}"
VERIFY_SIG="${VERIFY_SIG:-1}"

cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

log() {
  printf "[fetch] %s\n" "$*"
}

err() {
  printf "[fetch][ERR] %s\n" "$*" >&2
  exit 1
}

checkReqs() {
  local missing=()
  for cmd in curl tar gpg grep sed sort; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
  done
  if [ ${#missing[@]} -gt 0 ]; then
    err "Dependencies not found: ${missing[*]}"
  fi
}

verifyGPG() {
  local archive="$1"
  local sigFile="$2"

  [[ -s "$archive" ]] || return 1
  if ! tar -tJf "$archive" >/dev/null 2>&1; then
    log "Archive corrupted: $(basename "$archive")"
    return 1
  fi

  if [[ "$VERIFY_SIG" == "1" ]]; then
    [[ -s "$sigFile" ]] || {
      log "No .sig file: $(basename "$sigFile")"
      return 1
    }
    if ! gpg --batch --verify "$sigFile" "$archive" >/dev/null 2>&1; then
      log "GPG signature check failed for $(basename "$archive")"
      return 1
    fi
  fi

  return 0
}

download() {
  local url="$1"
  local dest="$2"
  local part="$TMP_DIR/$(basename "$dest").part"

  log "Downloading $(basename "$dest") ..."
  if ! curl -fSL --connect-timeout 15 --max-time 300 --retry 3 --retry-delay 2 -o "$part" "$url"; then
    rm -rf "$part"
    err "Error downloading $(basename "$dest")"
  fi

  [[ -s "$part" ]] || {
    rm -f "$part"
    err "File $(basename "$dest") doesn't exist"
  }

  mv -f "$part" "$dest"
  return 0
}

getHtml() {
  local url="$1"

  local html
  if ! html="$(curl -fsSL --connect-timeout 15 --max-time 60 --retry 3 --retry-delay 2 "$url")";
    then err "Unable to connect to $url";
  fi
  [[ -n "$html" ]] || err "Null response from $url"

  printf "%s\n" "$html"
}

checkVer() {
  local ver="$1"
  local pkg="$2"
  [[ -n "$ver" ]] || err "Unable to validate $pkg version: '$ver'"
  [[ "$ver" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || err "Incorrect $pkg version format: '$ver'"
}

fetchBinutilsVer() {
  if [[ -n "$BINUTILS_VER" && "$BINUTILS_VER" != "latest" ]]; then
    checkVer "$BINUTILS_VER" "binutils"
    return 0
  fi

  local html ver
  html="$(getHtml "$SRC_URL/binutils/")"
  ver="$(
    printf '%s\n' "$html" \
      | grep -oE 'binutils-[0-9]+\.[0-9]+(\.[0-9]+)?\.tar\.xz' \
      | sed -E 's/^binutils-//; s/\.tar\.xz$//' \
      | sort -Vu \
      | tail -n 1
  )"

  checkVer "$ver" "binutils"
  BINUTILS_VER="$ver"
}

fetchGccVer() {
  if [[ -n "$GCC_VER" && "$GCC_VER" != "latest" ]]; then
    checkVer "$GCC_VER" "gcc"
    return 0
  fi

  local html ver
  html="$(getHtml "$SRC_URL/gcc/")"
  ver="$(
    printf '%s\n' "$html" \
      | grep -oE 'href="gcc-[0-9]+\.[0-9]+\.[0-9]+/"' \
      | sed -E 's/^href="gcc-//; s/\/"$//' \
      | sort -Vu \
      | tail -n 1
  )"

  checkVer "$ver" "gcc"
  GCC_VER="$ver"
}

checkCache() {
  local dest="$1"
  local sig="$dest.sig"

  [[ -d "$CACHE_DIR" ]] || return 1
  [[ -s "$dest" ]] || return 1

  if [[ "$VERIFY_SIG" == "1" ]]; then
    [[ -s "$sig" ]] || return 1
  fi

  verifyGPG "$dest" "$sig"
}

main() {
  checkReqs

  mkdir -p "$BINUTILS_CACHE"
  mkdir -p "$GCC_CACHE"
  
  fetchBinutilsVer
  fetchGccVer

  if [[ -n "$BINUTILS_VER" && -n "$GCC_VER" ]]; then
    local binutilsDest="$BINUTILS_CACHE/binutils-$BINUTILS_VER.tar.xz"
    local gccDest="$GCC_CACHE/gcc-$GCC_VER.tar.xz"

    if ! checkCache "$binutilsDest"; then
      local binutilsUrl="$SRC_URL/binutils/binutils-$BINUTILS_VER.tar.xz"
      download "$binutilsUrl" "$binutilsDest"
      download "$binutilsUrl.sig" "$binutilsDest.sig"
      if verifyGPG "$binutilsDest" "$binutilsDest.sig"; then
        log "$(basename "$binutilsDest") successfully downloaded"
      else
        err "Error while downloading $(basename "$binutilsDest")"
      fi
    else
      log "$(basename "$binutilsDest") has already been cached"
    fi

    if ! checkCache "$gccDest"; then
      local gccUrl="$SRC_URL/gcc/gcc-$GCC_VER/gcc-$GCC_VER.tar.xz"
      download "$gccUrl" "$gccDest"
      download "$gccUrl.sig" "$gccDest.sig"
      if verifyGPG "$gccDest" "$gccDest.sig"; then
        log "$(basename "$gccDest") successfully downloaded";
      else
        err "Error while downloading $(basename "$gccDest")"
      fi
    else
      log "$(basename "$gccDest") has already been cached"
    fi
  fi
  
  log "File download complete, ready to proceed to the next stage"
}

main "$@"
