#!/bin/bash
#
# Builds the universal release binary and packages it with the files every
# archive must contain: the binary, LICENSE, README.md, and CHANGELOG.md.
# Writes spmx-<version>-macos.tar.gz and SHA256SUMS in the repository root.

set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(sed -n 's/.*version: "\(.*\)",.*/\1/p' Sources/spmx/SPMX.swift | head -1)"
[ -n "$VERSION" ] || { echo "could not read the version from Sources/spmx/SPMX.swift" >&2; exit 1; }

swift build -c release --arch arm64 --arch x86_64

BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"
BIN="$BIN_DIR/spmx"
if [ ! -x "$BIN" ]; then
    BIN="$(find .build -path '*Products/Release/spmx' -type f | head -1)"
fi
[ -n "$BIN" ] && [ -x "$BIN" ] || { echo "release binary not found" >&2; exit 1; }

BUILT="$("$BIN" --version)"
[ "$BUILT" = "$VERSION" ] || { echo "binary reports $BUILT, expected $VERSION" >&2; exit 1; }

ARCHS="$(lipo -archs "$BIN")"
case "$ARCHS" in
    *arm64*x86_64*|*x86_64*arm64*) ;;
    *) echo "expected a universal binary, got: $ARCHS" >&2; exit 1 ;;
esac

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp "$BIN" LICENSE README.md CHANGELOG.md "$STAGE/"

ARCHIVE="spmx-$VERSION-macos.tar.gz"
# COPYFILE_DISABLE keeps macOS from adding "._" metadata files to the archive.
COPYFILE_DISABLE=1 tar -czf "$ARCHIVE" -C "$STAGE" spmx LICENSE README.md CHANGELOG.md
shasum -a 256 "$ARCHIVE" | tee SHA256SUMS

echo "Packaged $ARCHIVE ($ARCHS)"
tar -tzf "$ARCHIVE"
