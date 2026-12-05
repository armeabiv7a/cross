#!/usr/bin/bash
set -euo pipefail

# TODO: Add GDB download support
# TODO: Add GNU mirrors in case main URL is unavailable 

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
ROOT="${ROOT:-$(cd -- "$SCRIPT_DIR/.." && pwd)}"
WORKSPACE="${WORKSPACE:-$ROOT/workspace}"
VERS_FILE="$WORKSPACE/.versions"
CACHE_DIR="$WORKSPACE/cache"
TMP_DIR="$(mktemp -d)"

SRC_URL="${SRC_URL:-https://ftp.gnu.org/gnu}"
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
  rm -f "$VERS_FILE"
  printf "[fetch][ERR] %s\n" "$*" >&2
  exit 1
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

checkReqs() {
  local missing=()
  for cmd in curl tar gpg grep sed sort; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
  done
  if [ ${#missing[@]} -gt 0 ]; then
    err "Dependencies not found: ${missing[*]}"
  fi
}

checkVer() {
  local ver="$1"
  local pkg="$2"
  [[ -n "$ver" ]] || err "Unable to validate $pkg version: '$ver'"
  [[ "$ver" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || err "Incorrect $pkg version format: '$ver'"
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

getHtml() {
  local url="$1"

  local html
  if ! html="$(curl -fsSL --connect-timeout 15 --max-time 60 --retry 3 --retry-delay 2 "$url")";
    then err "Unable to connect to $url";
  fi
  [[ -n "$html" ]] || err "Null response from $url"

  printf "%s\n" "$html"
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

download() {
  local url="$1"
  local dest="$2"
  local part="$TMP_DIR/$(basename "$dest").part"

  log "Downloading $(basename "$dest")..."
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

saveData() {
  mkdir -p "$(dirname "$VERS_FILE")"
  cat >"$VERS_FILE" <<EOF
# $(date)
BINUTILS_VER="$BINUTILS_VER"
GCC_VER="$GCC_VER"
BINUTILS_TAR="$CACHE_DIR/binutils/binutils-$BINUTILS_VER.tar.xz"
GCC_TAR="$CACHE_DIR/gcc/gcc-$GCC_VER.tar.xz"
EOF
}

main() {
  checkReqs
  
  fetchBinutilsVer
  fetchGccVer

  if [[ -z "$BINUTILS_VER" || -z "$GCC_VER" ]]; then
    err "Incorrect archive versions: binutils-$BINUTILS_VER, gcc-$GCC_VER"
  fi
    
  for pkg in binutils gcc; do
    mkdir -p "$CACHE_DIR/$pkg"

    local dest url
    if [[ "$pkg" = "binutils" ]]; then
      dest="$CACHE_DIR/$pkg/binutils-$BINUTILS_VER.tar.xz"
      url="$SRC_URL/$pkg/binutils-$BINUTILS_VER.tar.xz"
    elif [[ "$pkg" = "gcc" ]]; then
      dest="$CACHE_DIR/$pkg/gcc-$GCC_VER.tar.xz"
      url="$SRC_URL/$pkg/gcc-$GCC_VER/gcc-$GCC_VER.tar.xz"
    fi

    if ! checkCache "$dest"; then
      download "$url" "$dest"
      download "$url.sig" "$dest.sig"

      if verifyGPG "$dest" "$dest.sig"; then
        log "$(basename "$dest") successfully downloaded"
      else
        err "Error while downloading $(basename "$dest")"
      fi
    else
      log "$(basename "$dest") has already been cached"
    fi
  done
  
  saveData
  log "File download complete, ready to proceed to the next stage"
}

main "$@"
