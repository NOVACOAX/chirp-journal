#!/bin/sh
# Builds ios/Frameworks/ChirpAI.xcframework (device + simulator, arm64)
# from native/. Run after changing native/ and before an iOS build.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT="$ROOT/build/ios-ai"
SDKCMAKE="$HOME/Library/Android/sdk/cmake/3.22.1/bin"
CMAKE=$(command -v cmake || echo "$SDKCMAKE/cmake")
NINJA=$(command -v ninja || echo "$SDKCMAKE/ninja")
build() { # $1 = iphoneos | iphonesimulator
  "$CMAKE" -S "$ROOT/native" -B "$OUT/$1" -G Ninja -DCMAKE_MAKE_PROGRAM="$NINJA" \
    -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="$1" \
    -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 \
    -DCMAKE_BUILD_TYPE=Release \
    -DCHIRP_IOS_SIMULATOR=$([ "$1" = iphonesimulator ] && echo ON || echo OFF)
  "$CMAKE" --build "$OUT/$1" --target chirp_ai
}
build iphoneos
build iphonesimulator
rm -rf "$ROOT/ios/Frameworks/ChirpAI.xcframework"
mkdir -p "$ROOT/ios/Frameworks"
xcodebuild -create-xcframework \
  -framework "$OUT/iphoneos/ChirpAI.framework" \
  -framework "$OUT/iphonesimulator/ChirpAI.framework" \
  -output "$ROOT/ios/Frameworks/ChirpAI.xcframework"
