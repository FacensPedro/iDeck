#!/bin/bash
# Madeira's "Wine Linux" engine for iDeck, built for iOS from pinned public
# sources: FEXCore, LKD (Linux system calls on Darwin), fexdarwin, the Neptune
# render server, ObeliskCore.framework and DXMTNative.framework.
# The recipe and patches are @twentyrru's (User-8753102/madeira-linux, obelisk/),
# on work by Zagrios; voile-lkd and the glue are GPL-3.0, FEX is MIT.
# Nothing built here goes into the iDeck app yet.
#
# Usage: build_wine_linux_engine.sh WORK_DIR [--fetch-only]
# IDECK_LLVM_IOS: LLVM 15 built for iOS by prepare_madeira_toolchains.sh.
set -euo pipefail

RECIPE_URL=https://github.com/User-8753102/madeira-linux
RECIPE_REV=ade4a2ab3a6f6caa4a3a563815a3f1bc5d7213c7   # tag 0.2.183-eac
VOILE_URL=https://github.com/Zagrios/voile-lkd
VOILE_REV=6748f96c995b0f4b54266ddbd9ff7040fa0651df

NEPTUNE_URL=https://github.com/Zagrios/neptune
NEPTUNE_REV=265be8af17861c31f0f121f660d429a47fd3adce   # Neptune of Voile v26.3.0-26
MADEIRA_URL=https://github.com/willfaust/Madeira
MADEIRA_REV=230497ba900a6f5ca8d2588a76607235aa898e12   # v0.3.31, integration/ObeliskCore
DXMT_URL=https://github.com/Zagrios/dxmt
DXMT_REV=a69fd3e089b53b664111543e73e9b3ad3d99c045
EPOXY_URL=https://download.gnome.org/sources/libepoxy/1.5/libepoxy-1.5.10.tar.xz
EPOXY_SHA256=072cda4b59dd098bba8c2363a6247299db1fa89411dc221c8b81b8ee8192e623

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
checkout "$work/neptune" "$NEPTUNE_URL" "$NEPTUNE_REV"
git -C "$work/neptune" apply "$recipe/obelisk/patches/neptune-embedded.patch"
checkout "$work/madeira" "$MADEIRA_URL" "$MADEIRA_REV"
checkout "$work/dxmt" "$DXMT_URL" "$DXMT_REV"
git -C "$work/dxmt" submodule update -q --init --depth 1
git -C "$work/dxmt" apply "$recipe/obelisk/patches/dxmt-ios-native.patch"
git -C "$work/dxmt" apply "$recipe"/obelisk/patches/2026-12-04/dxmt/*.patch
[[ "${2:-}" == --fetch-only ]] && exit 0

ios=(-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_SYSTEM_PROCESSOR=arm64
     -DCMAKE_OSX_SYSROOT=iphoneos -DCMAKE_OSX_ARCHITECTURES=arm64
     -DCMAKE_OSX_DEPLOYMENT_TARGET=26.0 -DCMAKE_BUILD_TYPE=Release)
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

# Render server: libepoxy, then Neptune's vtest server as static archives.
curl -fsSL -o "$work/libepoxy.tar.xz" "$EPOXY_URL"
echo "$EPOXY_SHA256  $work/libepoxy.tar.xz" | shasum -a 256 -c
tar -xJf "$work/libepoxy.tar.xz" -C "$work"
render="$work/render"
mkdir -p "$render"
target="'-target', 'arm64-apple-ios26.0'"
{
  echo "[binaries]"
  for tool in c:clang cpp:clang++ objc:clang ar:ar strip:strip; do
    echo "${tool%:*} = ['xcrun', '--sdk', 'iphoneos', '${tool#*:}']"
  done
  echo "pkg-config = 'pkg-config'"
  printf "[host_machine]\nsystem = 'darwin'\ncpu_family = 'aarch64'\ncpu = 'arm64'\nendian = 'little'\n"
  printf "[properties]\nneeds_exe_wrapper = true\n[built-in options]\n"
  for lang in c cpp objc; do
    echo "${lang}_args = [$target]"
    echo "${lang}_link_args = [$target]"
  done
} > "$render/ios.cross"
meson setup "$render/epoxy-ios" "$work/libepoxy-1.5.10" --cross-file "$render/ios.cross" \
  --buildtype=release --prefix="$render/prefix-ios" \
  -Dtests=false -Dglx=no -Degl=no -Dx11=false -Ddefault_library=static
meson install -C "$render/epoxy-ios"
PKG_CONFIG_LIBDIR="$render/prefix-ios/lib/pkgconfig" meson setup "$render/neptune-ios" \
  "$work/neptune/virglrenderer" --cross-file "$render/ios.cross" --buildtype=release \
  -Dneptune=true -Dvenus=false -Dvtest=true -Drender-server-mode=thread \
  -Drender-server-worker=thread -Dtests=false -Dcheck-gl-errors=false -Ddefault_library=static
meson compile -C "$render/neptune-ios"

app="$hello/App"
cmake -G Ninja -S "$work/madeira/integration/ObeliskCore" -B "$build/core-ios" "${ios[@]}" \
  -DOBELISK_IOS_DIR="$recipe/obelisk/obelisk-ios/ios" -DOBELISK_BUILD_DIR="$build" \
  -DOBELISK_VOILE_DIR="$voile" -DOBELISK_DISPLAY_DIR="$app" -DOBELISK_INPUT_DIR="$app" \
  -DOBELISK_RENDER_DIR="$render"
cmake --build "$build/core-ios"

core="$build/core-ios/ObeliskCore.framework/ObeliskCore"
xcrun nm -gjU "$core" | sort > "$work/exported.txt"
grep -v '^#' "$work/madeira/integration/ObeliskCore/exports.txt" | grep . | sort | diff - "$work/exported.txt"
ls -l "$core"

# Direct3D on Metal for the render server: DXMT as one native library.
llvm="${IDECK_LLVM_IOS:?set IDECK_LLVM_IOS to the LLVM iOS build}"
[[ -f "$llvm/include/llvm/IR/Module.h" ]] || { echo "ERROR: LLVM headers missing in $llvm" >&2; exit 1; }
sed "s|^cpp_args = \[\(.*\)\]|cpp_args = [\1, '-I$llvm/include']|" "$render/ios.cross" > "$render/dxmt.cross"
meson setup "$build/dxmt-ios" "$work/dxmt" --cross-file "$render/dxmt.cross" \
  --buildtype=release -Dnative_llvm_path="$llvm"
meson compile -C "$build/dxmt-ios" dxmt-native

framework="$build/DXMTNative.framework"
mkdir -p "$framework"
cp "$build/dxmt-ios/src/dxmt-native/libdxmt-native.dylib" "$framework/DXMTNative"
install_name_tool -id @rpath/DXMTNative.framework/DXMTNative "$framework/DXMTNative"
plist="$framework/Info.plist"
plutil -create xml1 "$plist"
for entry in CFBundleExecutable:DXMTNative CFBundleIdentifier:com.ideck.dxmt-native \
  CFBundlePackageType:FMWK CFBundleShortVersionString:0.1 CFBundleVersion:1 MinimumOSVersion:26.0; do
  plutil -insert "${entry%%:*}" -string "${entry#*:}" "$plist"
done
ls -l "$framework/DXMTNative"
