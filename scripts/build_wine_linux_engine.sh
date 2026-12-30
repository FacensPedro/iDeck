#!/bin/bash
# Stage 1 of Madeira's "Wine Linux" engine for iDeck: FEXCore, LKD (Linux system
# calls on Darwin) and fexdarwin, built for iOS from their pinned public sources.
# The recipe and patches are @twentyrru's (User-8753102/madeira-linux, obelisk/),
# on work by Zagrios; voile-lkd and the glue are GPL-3.0, FEX is MIT.
# Nothing built here goes into the iDeck app yet.
#
# Usage: build_wine_linux_engine.sh WORK_DIR [--fetch-only]
set -euo pipefail

RECIPE_URL=https://github.com/User-8753102/madeira-linux
RECIPE_REV=ade4a2ab3a6f6caa4a3a563815a3f1bc5d7213c7   # tag 0.2.183-eac
VOILE_URL=https://github.com/Zagrios/voile-lkd
VOILE_REV=6748f96c995b0f4b54266ddbd9ff7040fa0651df

mkdir -p "${1:?WORK_DIR}"
work="$(cd "$1" && pwd)"
recipe="$work/recipe"; voile="$work/voile"; build="$work/build"

checkout() {  # directory url revision
  git init -q "$1"
  git -C "$1" fetch -q --depth 1 "$2" "$3"
  git -C "$1" checkout -q --detach FETCH_HEAD
}
[[ -e "$recipe" || -e "$voile" ]] && { echo "ERROR: $work already holds sources; use an empty folder" >&2; exit 1; }
checkout "$recipe" "$RECIPE_URL" "$RECIPE_REV"
checkout "$voile" "$VOILE_URL" "$VOILE_REV"
git -C "$voile" submodule update -q --init --depth 1 fex
for module in fmt range-v3 unordered_dense xxhash tracy rpmalloc; do
  git -C "$voile/fex" submodule update -q --init --depth 1 "External/$module"
done
# Checks both revisions, then applies the FEX, LKD and fexdarwin iOS patches.
sh "$recipe/obelisk/patches/2026-12-05/apply-2a17283.sh" "$voile"
[[ "${2:-}" == --fetch-only ]] && exit 0

ios=(-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_SYSTEM_PROCESSOR=arm64
     -DCMAKE_OSX_SYSROOT=iphoneos -DCMAKE_OSX_ARCHITECTURES=arm64
     -DCMAKE_OSX_DEPLOYMENT_TARGET=17.4 -DCMAKE_BUILD_TYPE=Release)
hello="$recipe/obelisk/obelisk-ios/ios/ObeliskHello"

cmake -G Ninja -S "$voile/fex" -B "$build/fex-ios" "${ios[@]}" \
  -DCMAKE_CXX_FLAGS=-DLKD_MONO_PROCESS=1 -DLKD_MONO_PROCESS:BOOL=ON \
  -DTUNE_CPU=none -DENABLE_LTO=OFF -DENABLE_FEX_ALLOCATOR=OFF \
  -DENABLE_JEMALLOC_GLIBC_ALLOC=OFF -DBUILD_TESTING=OFF -DBUILD_THUNKS=OFF \
  -DBUILD_FEXCONFIG=OFF -DENABLE_CCACHE=OFF -DENABLE_GDB_SYMBOLS=OFF \
  -DENABLE_OFFLINE_TELEMETRY=OFF -DOVERRIDE_VERSION=FEX-2a17283-ios \
  -DOVERRIDE_HASH=2a1728358a7025f7e0b016c01de039bd9614952e
cmake --build "$build/fex-ios" --target FEXCore FEXCore_Base JemallocDummy fmt xxhash cephes_128bit softfloat_3e

cmake -G Ninja -S "$voile/lkd" -B "$build/lkd-ios" "${ios[@]}" \
  -DLKD_MONO_PROCESS=ON -DCMAKE_C_FLAGS="-I'$hello/compat'"
cmake --build "$build/lkd-ios" --target lkd

cmake -G Ninja -S "$hello/engine" -B "$build/fexdarwin-ios" "${ios[@]}" \
  -DVOILE_DIR="$voile" -DFEX_BUILD_DIR="$build/fex-ios"
cmake --build "$build/fexdarwin-ios"

find "$build" -name '*.a' -exec ls -l {} +
