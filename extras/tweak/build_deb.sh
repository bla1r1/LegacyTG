#!/bin/bash
# build_deb.sh DYLIB - the tweak's Cydia package, into build/out.
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$DIR/../.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
LIBS="$WORK/data/Library/MobileSubstrate/DynamicLibraries"
mkdir -p "$LIBS" "$WORK/control" "$ROOT/build/out"
install -m 755 "$1" "$LIBS/LegacyTGCalls.dylib"
install -m 644 "$DIR/LegacyTGCalls.plist" "$LIBS/"
install -m 644 "$DIR/control" "$WORK/control/"
install -m 755 "$DIR/postinst" "$DIR/postrm" "$WORK/control/"
VERSION="$(sed -n 's/^Version: //p' "$DIR/control")"
"$ROOT/scripts/pack_deb.sh" "$WORK/control" "$WORK/data" "$ROOT/build/out/org.legacy.itg.tweak_${VERSION}_iphoneos-arm.deb"
