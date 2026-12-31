#!/bin/sh
# Builds a universal binary for macOS 12 and later in build/ at the root of the repository.
set -e
cd "$(dirname "$0")"
out=../../build
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$out"
for arch in arm64 x86_64; do
    swiftc -O -swift-version 5 -target "$arch-apple-macos12.0" main.swift -o "$tmp/$arch"
done
lipo -create "$tmp/arm64" "$tmp/x86_64" -output "$out/ci-precision"
codesign --force --sign - "$out/ci-precision"
