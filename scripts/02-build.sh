#!/usr/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
ROOT="${ROOT:-$(cd -- "$SCRIPT_DIR/.." && pwd)}"
WORKSPACE="${WORKSPACE:-$ROOT/workspace}"
BUILD_DIR="${BUILD_DIR:-$WORKSPACE/src}"
OUT_DIR="${OUT_DIR:-$WORKSPACE/out}"
TARGET="${TARGET:-x86_64-elf}"
JOBS="${JOBS:-$(($(nproc) + 1))}"

VERS_FILE="$WORKSPACE/.versions"
CACHE_DIR="$WORKSPACE/cache"

BINUTILS_ARGS="${BINUTILS_ARGS:---with-sysroot --disable-nls --disable-werror --enable-default-execstack=no}"
GCC_ARGS="${GCC_ARGS:---disable-nls --enable-languages=c,c++ --without-headers --enable-initfini-array --disable-hosted-libstdcxx}"
BINUTILS_VER="${BINUTILS_VER:-}"
GCC_VER="${GCC_VER:-}"
BINUTILS_TAR="${BINUTILS_TAR:-}"
GCC_TAR="${GCC_TAR:-}"

log() {
  printf "[build] %s\n" "$*"
}

err() {
  printf "[build][ERR] %s\n" "$*" >&2
  exit 1
}

buildTarget() {
  local dir="$1"
  local args="$2"

  [[ -z "$dir" ]] && err "Incorrect source dir: $dir"
  local cmd="../$dir/configure --target=$TARGET --prefix="$OUT_DIR" $args"

  log "Building $dir for $TARGET..."
  (
    if [[ "$dir" == *"binutils"* ]]; then
      cd "$BUILD_DIR/build-binutils" && "$cmd"

      make -j"$JOBS"
      make -j"$JOBS" install
    elif [[ "$dir" == *"gcc"* ]]; then
      cd "$BUILD_DIR/build-gcc" && "$cmd"

      make -j"$JOBS" all-gcc
      make -j"$JOBS" all-target-libgcc
      make -j"$JOBS" all-target-libstdc++-v3

      make -j"$JOBS" install-gcc
      make -j"$JOBS" install-target-libgcc
      make -j"$JOBS" install-target-libstdc++-v3
    fi
  )
}

main() {
  if [[ -f "$VERS_FILE" ]]; then source "$VERS_FILE"; fi
  if [[ ! -f "$BINUTILS_TAR" || ! -f "$GCC_TAR" ]]; then err "Required .tar.xz archive not found"; fi

  rm -rf "$BUILD_DIR" "$OUT_DIR"
  mkdir -p "$BUILD_DIR/build-binutils" "$BUILD_DIR/build-gcc" "$OUT_DIR"

  log "Extracting archives into $BUILD_DIR..."
  tar -xf "$BINUTILS_TAR" -C "$BUILD_DIR"
  tar -xf "$GCC_TAR" -C "$BUILD_DIR"

  export PATH="$OUT_DIR/bin:$PATH"

  buildTarget "$(basename "$BINUTILS_TAR" .tar.xz)" "$BINUTILS_ARGS"
  buildTarget "$(basename "$GCC_TAR" .tar.xz)" "$GCC_ARGS"

  log "Build finished successfully"
}

main "$@"
