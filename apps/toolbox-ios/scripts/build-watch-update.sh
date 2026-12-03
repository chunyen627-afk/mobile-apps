#!/bin/bash
# Build only the two slices used by this checkout (device and host simulator).
set -euo pipefail
cd "$(dirname "$0")/.."
case "$(uname -m)" in
    arm64) simulator=aarch64-apple-ios-sim ;;
    x86_64) simulator=x86_64-apple-ios ;;
    *) exit 1 ;;
esac
export IPHONEOS_DEPLOYMENT_TARGET=17.0
export CARGO_TARGET_DIR="$PWD/build/watch-update"
export CARGO_NET_GIT_FETCH_WITH_CLI=true
export RUSTUP_TOOLCHAIN=1.100.1
rustup toolchain install "$RUSTUP_TOOLCHAIN" --profile minimal
rustup target add aarch64-apple-ios "$simulator"
for target in aarch64-apple-ios "$simulator"; do
    cargo build --manifest-path watch-update/Cargo.toml --locked --release --target "$target"
done
output="$PWD/build/WatchUpdate.xcframework"
rm -rf "$output"
xcodebuild -create-xcframework \
    -library "$CARGO_TARGET_DIR/aarch64-apple-ios/release/libwatch_update.a" \
    -library "$CARGO_TARGET_DIR/$simulator/release/libwatch_update.a" \
    -output "$output"
