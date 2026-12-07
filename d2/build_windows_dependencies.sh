#!/bin/bash
set -e -x

# Builds Kivy's native dependencies for Windows (x64 or arm64) into
# kivy-dependencies/dist, the tree setup.py reads when KIVY_DEPS_ROOT is set.
#
# Run from Git Bash inside an MSVC developer environment for the target
# architecture (vcvarsall.bat x64|arm64, or ilammy/msvc-dev-cmd in CI), with
# cmake, ninja, meson, curl and git on PATH.
#
# Codecs and image libraries are SDL's vendored copies, linked statically into
# SDL3_mixer.dll and SDL3_image.dll (*_DEPS_SHARED=OFF): with the default
# (ON), SDL loads them by name at run time, which wheel repair tools cannot see.

WINDOWS__SDL3__VERSION="3.4.20"
WINDOWS__SDL3__URL="https://github.com/libsdl-org/SDL/releases/download/release-$WINDOWS__SDL3__VERSION/SDL3-$WINDOWS__SDL3__VERSION.tar.gz"
WINDOWS__SDL3__FOLDER="SDL3-${WINDOWS__SDL3__VERSION}"

WINDOWS__SDL3_IMAGE__VERSION="3.4.0"
WINDOWS__SDL3_IMAGE__URL="https://github.com/libsdl-org/SDL_image/releases/download/release-$WINDOWS__SDL3_IMAGE__VERSION/SDL3_image-$WINDOWS__SDL3_IMAGE__VERSION.tar.gz"
WINDOWS__SDL3_IMAGE__FOLDER="SDL3_image-${WINDOWS__SDL3_IMAGE__VERSION}"

WINDOWS__SDL3_MIXER__VERSION="3.2.4"
WINDOWS__SDL3_MIXER__URL="https://github.com/libsdl-org/SDL_mixer/releases/download/release-$WINDOWS__SDL3_MIXER__VERSION/SDL3_mixer-$WINDOWS__SDL3_MIXER__VERSION.tar.gz"
WINDOWS__SDL3_MIXER__FOLDER="SDL3_mixer-${WINDOWS__SDL3_MIXER__VERSION}"

WINDOWS__SDL3_TTF__VERSION="3.2.2"
WINDOWS__SDL3_TTF__URL="https://github.com/libsdl-org/SDL_ttf/releases/download/release-$WINDOWS__SDL3_TTF__VERSION/SDL3_ttf-$WINDOWS__SDL3_TTF__VERSION.tar.gz"
WINDOWS__SDL3_TTF__FOLDER="SDL3_ttf-${WINDOWS__SDL3_TTF__VERSION}"

WINDOWS__ZLIB__VERSION="1.3.1"
WINDOWS__ZLIB__URL="https://github.com/madler/zlib/releases/download/v$WINDOWS__ZLIB__VERSION/zlib-$WINDOWS__ZLIB__VERSION.tar.gz"
WINDOWS__ZLIB__FOLDER="zlib-${WINDOWS__ZLIB__VERSION}"

WINDOWS__LIBPNG__VERSION="1.6.47"
WINDOWS__LIBPNG__URL="https://downloads.sourceforge.net/project/libpng/libpng16/$WINDOWS__LIBPNG__VERSION/libpng-$WINDOWS__LIBPNG__VERSION.tar.gz"
WINDOWS__LIBPNG__FOLDER="libpng-${WINDOWS__LIBPNG__VERSION}"

for tool in cl cmake ninja curl git tar; do
  if ! command -v "$tool" > /dev/null; then
    echo "$tool not found; run from an MSVC developer environment" >&2
    exit 1
  fi
done

rm -rf kivy-dependencies
mkdir -p kivy-dependencies/download kivy-dependencies/build kivy-dependencies/dist
ROOT="$(pwd -W)/kivy-dependencies"
DIST="$ROOT/dist"
# zlib and libpng are only used by FreeType (color emoji bitmaps), linked
# statically into SDL3_ttf.dll, so they stay out of dist.
STATIC="$ROOT/static"

echo "Downloading dependencies..."
pushd kivy-dependencies/download
curl -fL "$WINDOWS__SDL3__URL" -o "${WINDOWS__SDL3__FOLDER}.tar.gz"
curl -fL "$WINDOWS__SDL3_IMAGE__URL" -o "${WINDOWS__SDL3_IMAGE__FOLDER}.tar.gz"
curl -fL "$WINDOWS__SDL3_MIXER__URL" -o "${WINDOWS__SDL3_MIXER__FOLDER}.tar.gz"
curl -fL "$WINDOWS__SDL3_TTF__URL" -o "${WINDOWS__SDL3_TTF__FOLDER}.tar.gz"
curl -fL "$WINDOWS__ZLIB__URL" -o "${WINDOWS__ZLIB__FOLDER}.tar.gz"
curl -fL "$WINDOWS__LIBPNG__URL" -o "${WINDOWS__LIBPNG__FOLDER}.tar.gz"
popd

echo "Extracting dependencies..."
pushd kivy-dependencies/build
for archive in ../download/*.tar.gz; do
  tar -xzf "$archive"
done

common_args=(
  -GNinja
  -DCMAKE_BUILD_TYPE=Release
  -DCMAKE_INSTALL_PREFIX="$DIST"
  -DCMAKE_PREFIX_PATH="$DIST"
)

echo "-- Build SDL3"
pushd "$WINDOWS__SDL3__FOLDER"
  cmake -S . -B build "${common_args[@]}" -DSDL_TESTS=OFF -DSDL_EXAMPLES=OFF
  cmake --build build --parallel
  cmake --install build
popd

echo "-- Build SDL3_mixer"
pushd "$WINDOWS__SDL3_MIXER__FOLDER"
  ./external/download.sh
  # game-music-emu is LGPL: off rather than linked statically.
  cmake -S . -B build "${common_args[@]}" \
    -DSDLMIXER_VENDORED=ON \
    -DSDLMIXER_DEPS_SHARED=OFF \
    -DSDLMIXER_MP3_MPG123=OFF \
    -DSDLMIXER_FLAC_LIBFLAC=OFF \
    -DSDLMIXER_FLAC_DRFLAC=ON \
    -DSDLMIXER_GME=OFF \
    -DSDLMIXER_TESTS=OFF \
    -DSDLMIXER_EXAMPLES=OFF
  cmake --build build --parallel
  cmake --install build
popd

echo "-- Build SDL3_image"
pushd "$WINDOWS__SDL3_IMAGE__FOLDER"
  ./external/download.sh
  cmake -S . -B build "${common_args[@]}" \
    -DSDLIMAGE_VENDORED=ON \
    -DSDLIMAGE_DEPS_SHARED=OFF \
    -DSDLIMAGE_AVIF=OFF \
    -DSDLIMAGE_SAMPLES=OFF \
    -DSDLIMAGE_TESTS=OFF
  cmake --build build --parallel
  cmake --install build
popd

echo "-- Build zlib (static)"
pushd "$WINDOWS__ZLIB__FOLDER"
  cmake -S . -B build -GNinja -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$STATIC" \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5
  cmake --build build --parallel --target zlibstatic
  mkdir -p "$STATIC/lib" "$STATIC/include"
  cp build/zlibstatic.lib "$STATIC/lib/"
  cp zlib.h build/zconf.h "$STATIC/include/"
popd

echo "-- Build libpng (static)"
pushd "$WINDOWS__LIBPNG__FOLDER"
  cmake -S . -B build -GNinja -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX="$STATIC" \
    -DZLIB_LIBRARY="$STATIC/lib/zlibstatic.lib" \
    -DZLIB_INCLUDE_DIR="$STATIC/include" \
    -DPNG_SHARED=OFF \
    -DPNG_STATIC=ON \
    -DPNG_TESTS=OFF \
    -DPNG_TOOLS=OFF \
    -DPNG_HARDWARE_OPTIMIZATIONS=OFF
  cmake --build build --parallel
  cmake --install build
popd

echo "-- Build SDL3_ttf"
pushd "$WINDOWS__SDL3_TTF__FOLDER"
  ./external/download.sh
  cmake -S . -B build "${common_args[@]}" \
    -DSDLTTF_VENDORED=ON \
    -DSDLTTF_HARFBUZZ=ON \
    -DSDLTTF_SAMPLES=OFF \
    -DFT_DISABLE_PNG=OFF \
    -DFT_REQUIRE_PNG=ON \
    -DPNG_LIBRARY="$STATIC/lib/libpng16_static.lib" \
    -DPNG_PNG_INCLUDE_DIR="$STATIC/include" \
    -DZLIB_LIBRARY="$STATIC/lib/zlibstatic.lib" \
    -DZLIB_INCLUDE_DIR="$STATIC/include"
  cmake --build build --parallel
  cmake --install build
popd

popd

echo "-- Build ThorVG (static)"
bash "$(dirname "$0")/build_thorvg.sh"
