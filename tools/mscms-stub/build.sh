#!/bin/sh
# Builds the stand-in mscms.dll that iDeck writes beside Qt 6 emulators (ConsoleEmulators.swift,
# QtColorStub.base64). Needs clang and lld-link; prints the base64 to paste there.
set -e
cd "$(dirname "$0")"
clang --target=x86_64-pc-windows-msvc -O2 -fno-stack-protector -ffreestanding -c mscms.c -o mscms.obj
lld-link /Brepro /dll /noentry /nodefaultlib /machine:x64 /subsystem:windows /out:mscms.dll mscms.obj
base64 -w0 mscms.dll; echo
rm -f mscms.obj mscms.lib mscms.dll
