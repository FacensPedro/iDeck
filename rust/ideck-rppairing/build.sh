#!/bin/bash
# Build libideck_rppairing.a (on-device remote pairing for Built-in StikJIT,
# iDeck/Presentation/Settings/JITPairing.swift) for iOS arm64 into lib/, where
# the app target links it. The C interface is
# iDeck/NativeRuntime/Bridges/IDeckRPPairing.h.
#
# Dependencies come from crates.io at the versions in Cargo.lock (idevice is
# MIT, jkcoxson/idevice). Their licence notices are written to
# lib/LICENSES-rppairing-crates.txt, which the IPA carries. Needs rustup
# (https://rustup.rs) and python3. scripts/build_ipa.sh runs this; run it once
# yourself before building in Xcode.
set -euo pipefail

BUILD_DIR="$(cd "$(dirname "$0")" && pwd)"
TARGET=aarch64-apple-ios
export IPHONEOS_DEPLOYMENT_TARGET=26.0
export PATH="$HOME/.cargo/bin:$PATH"

command -v cargo >/dev/null && command -v rustup >/dev/null || {
  echo "ERROR: rustup is required to build iDeck's pairing library (https://rustup.rs)." >&2
  exit 2
}

cd "$BUILD_DIR"
rustup target add "$TARGET"
cargo build --release --locked --target "$TARGET"
mkdir -p lib
cp "target/$TARGET/release/libideck_rppairing.a" lib/libideck_rppairing.a
python3 notices.py lib/LICENSES-rppairing-crates.txt
echo "-> $BUILD_DIR/lib/libideck_rppairing.a"
