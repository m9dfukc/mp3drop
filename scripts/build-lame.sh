#!/bin/bash
# Fetches LAME 3.100 (checksum-verified) and builds a static (arm64) libmp3lame.a
# into ./vendor. Nothing is installed globally.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VENDOR="$ROOT/vendor"
LAME_VER="3.100"
LAME_SHA256="ddfe36cab873794038ae2c1210557ad34857a4b6bdc515785d1da9e175b1da1e"
LAME_URL="https://downloads.sourceforge.net/project/lame/lame/${LAME_VER}/lame-${LAME_VER}.tar.gz"
MIN_MACOS="${MIN_MACOS:-13.0}"
ARCHS="${ARCHS:-arm64}"

OUT_LIB="$VENDOR/lame/lib/libmp3lame.a"
OUT_INC="$VENDOR/lame/include"

if [[ -f "$OUT_LIB" && -f "$OUT_INC/lame/lame.h" ]]; then
  echo "LAME already built: $OUT_LIB"
  exit 0
fi

mkdir -p "$VENDOR/src" "$VENDOR/lame/lib" "$OUT_INC/lame"
TARBALL="$VENDOR/src/lame-${LAME_VER}.tar.gz"

if [[ ! -f "$TARBALL" ]]; then
  echo "Downloading LAME ${LAME_VER}…"
  curl -fL --retry 3 -o "$TARBALL.part" "$LAME_URL"
  mv "$TARBALL.part" "$TARBALL"
fi

echo "$LAME_SHA256  $TARBALL" | shasum -a 256 -c -

LIBS=()
for ARCH in $ARCHS; do
  BUILD="$VENDOR/build/$ARCH"
  rm -rf "$BUILD"; mkdir -p "$BUILD"
  tar xzf "$TARBALL" -C "$BUILD" --strip-components 1
  # libmp3lame.sym lists a symbol that no longer exists; harmless for static builds but strip it anyway.
  sed -i '' '/lame_init_old/d' "$BUILD/include/libmp3lame.sym"
  case "$ARCH" in
    arm64)  HOST="aarch64-apple-darwin" ;;
    x86_64) HOST="x86_64-apple-darwin" ;;
    *) echo "unsupported arch $ARCH"; exit 1 ;;
  esac
  echo "Building LAME for $ARCH…"
  (
    cd "$BUILD"
    CC="clang -arch $ARCH" \
    CFLAGS="-O3 -w -mmacosx-version-min=$MIN_MACOS" \
    LDFLAGS="-mmacosx-version-min=$MIN_MACOS" \
    ./configure --host="$HOST" --disable-shared --enable-static \
      --disable-frontend --disable-decoder --disable-dependency-tracking \
      --disable-gtktest --disable-analyzer-hooks >/dev/null
    make -j"$(sysctl -n hw.ncpu 2>/dev/null || echo 4)" -C libmp3lame >/dev/null 2>&1
  )
  LIBS+=("$BUILD/libmp3lame/.libs/libmp3lame.a")
done

lipo -create "${LIBS[@]}" -output "$OUT_LIB"
cp "$VENDOR/build/$(echo $ARCHS | awk '{print $1}')/include/lame.h" "$OUT_INC/lame/lame.h"
cp "$VENDOR/build/$(echo $ARCHS | awk '{print $1}')/COPYING" "$VENDOR/lame/COPYING"
rm -rf "$VENDOR/build"
lipo -info "$OUT_LIB"
echo "LAME ready: $OUT_LIB"
