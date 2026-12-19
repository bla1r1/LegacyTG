#!/bin/sh
# Stages the optional tg-bgd Debian package and builds it with dpkg-deb when available.
set -eu

DIR="$(cd "$(dirname "$0")" && pwd)"
BIN="${1:-$DIR/tg-bgd}"
STAGE="$DIR/build-deb"
OUT="$DIR/org.legacy.itg.bgd.deb"

if [ ! -x "$BIN" ]; then
	echo "error: binary not found or not executable: $BIN" >&2
	echo "usage: $0 [path/to/tg-bgd]" >&2
	exit 1
fi

rm -rf "$STAGE"
mkdir -p "$STAGE/DEBIAN" "$STAGE/usr/libexec" "$STAGE/Library/LaunchDaemons"

cp "$BIN" "$STAGE/usr/libexec/tg-bgd"
chmod 755 "$STAGE/usr/libexec/tg-bgd"
cp "$DIR/org.legacy.itg.bgd.plist" "$STAGE/Library/LaunchDaemons/org.legacy.itg.bgd.plist"
chmod 644 "$STAGE/Library/LaunchDaemons/org.legacy.itg.bgd.plist"
cp "$DIR/control" "$STAGE/DEBIAN/control"
cp "$DIR/postinst" "$STAGE/DEBIAN/postinst"
cp "$DIR/prerm" "$STAGE/DEBIAN/prerm"
chmod 755 "$STAGE/DEBIAN/postinst" "$STAGE/DEBIAN/prerm"

if [ -f "$DIR/sb-hook/TGBgdSpringBoardHook.dylib" ]; then
	mkdir -p "$STAGE/Library/MobileSubstrate/DynamicLibraries"
	cp "$DIR/sb-hook/TGBgdSpringBoardHook.dylib" "$STAGE/Library/MobileSubstrate/DynamicLibraries/"
	cp "$DIR/sb-hook/TGBgdSpringBoardHook.plist" "$STAGE/Library/MobileSubstrate/DynamicLibraries/"
	chmod 755 "$STAGE/Library/MobileSubstrate/DynamicLibraries/TGBgdSpringBoardHook.dylib"
	chmod 644 "$STAGE/Library/MobileSubstrate/DynamicLibraries/TGBgdSpringBoardHook.plist"
fi

if command -v dpkg-deb >/dev/null 2>&1; then
	dpkg-deb -b "$STAGE" "$OUT"
	echo "built $OUT"
else
	echo "dpkg-deb not found; package staged at $STAGE"
fi
