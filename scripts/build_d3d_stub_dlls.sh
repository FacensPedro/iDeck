#!/usr/bin/env bash
# Direct3D companion DLLs Wine has no implementation of, as stand-ins that answer
# "not available" (build/d3d-stubs): d3d11on12, d3dcsx_42 and d3dcsx_43; d3d9on12
# hands out d3d9.dll's ordinary Direct3D 9 object; gameinput, dstorage and
# directml (GameInput, DirectStorage, DirectML) refuse their factories. A
# program that imports one of them could not start; with the stand-in it starts and
# takes its ordinary Direct3D path. Built for one architecture per call.
#
#   build_d3d_stub_dlls.sh <output folder> <i386|x86_64> [clang]
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$ROOT/build/d3d-stubs"
OUT="${1:?Usage: build_d3d_stub_dlls.sh <output folder> <i386|x86_64> [clang]}"
ARCH="${2:?architecture: i386 or x86_64}"
case "$ARCH" in
  i386)   TRIPLE=i686-w64-mingw32;   ENTRY=_DllEntry@12; MACHINE=0x14C;  EXTRA=(-Wl,--kill-at) ;;
  x86_64) TRIPLE=x86_64-w64-mingw32; ENTRY=DllEntry;     MACHINE=0x8664; EXTRA=() ;;
  *) echo "ERROR: unknown architecture $ARCH" >&2; exit 2 ;;
esac
CC="${3:-$TRIPLE-clang}"
mkdir -p "$OUT"
FLAGS=(-shared -nostdlib -O2 "-Wl,--entry=$ENTRY" -Wl,--subsystem,windows ${EXTRA[@]+"${EXTRA[@]}"})
if [[ "$CC" != "$TRIPLE"-* ]]; then FLAGS+=("--target=${TRIPLE%-mingw32}-windows-gnu" -fuse-ld=lld); fi
build() { "$CC" "${FLAGS[@]}" -o "$OUT/$1.dll" "$ROOT/build/compat-dlls/entry.c" "$SRC/$2.c" "${@:3}"; }
# d3d9on12 imports d3d9.dll normally: its import library, made from a .def.
DLLTOOL="$(command -v "$TRIPLE-dlltool" || command -v llvm-dlltool || true)"
[[ -n "$DLLTOOL" ]] || { echo "ERROR: no dlltool for the d3d9 import library" >&2; exit 2; }
IMPLIB_DIR="$(mktemp -d)"
trap 'rm -rf "$IMPLIB_DIR"' EXIT
if [[ "$ARCH" == i386 ]]; then
  printf 'LIBRARY d3d9.dll\nEXPORTS\nDirect3DCreate9@4\nDirect3DCreate9Ex@8\n' > "$IMPLIB_DIR/d3d9.def"
  "$DLLTOOL" -m i386 -k -d "$IMPLIB_DIR/d3d9.def" -l "$IMPLIB_DIR/libd3d9.a"
else
  printf 'LIBRARY d3d9.dll\nEXPORTS\nDirect3DCreate9\nDirect3DCreate9Ex\n' > "$IMPLIB_DIR/d3d9.def"
  "$DLLTOOL" -m i386:x86-64 -d "$IMPLIB_DIR/d3d9.def" -l "$IMPLIB_DIR/libd3d9.a"
fi
build d3d11on12 d3d11on12
build d3d9on12 d3d9on12 "$IMPLIB_DIR/libd3d9.a"
build d3dcsx_42 d3dcsx
build d3dcsx_43 d3dcsx
build gameinput gameinput
build dstorage dstorage
build directml directml
for name in d3d11on12 d3d9on12 d3dcsx_42 d3dcsx_43 gameinput dstorage directml; do
  python3 - "$OUT/$name.dll" "$MACHINE" <<'PY'
import struct, sys
data = open(sys.argv[1], "rb").read()
pe = struct.unpack_from("<I", data, 0x3C)[0]
assert data[:2] == b"MZ" and data[pe:pe + 4] == b"PE\0\0", sys.argv[1]
assert struct.unpack_from("<H", data, pe + 4)[0] == int(sys.argv[2], 16), sys.argv[1] + " has the wrong machine type"
PY
done
echo "Direct3D stand-in DLLs ($ARCH) built into $OUT"
