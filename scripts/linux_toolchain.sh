#!/bin/bash
# linux_toolchain.sh - build a self-contained iOS Mach-O cross-toolchain on Linux
# into build/deps/toolchain/ (clang + cctools-port ld64/lipo/strip/ar + ldid + SDKs).
#
# Once built, python3 build.py ipa works on Linux without Xcode or full Theos.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PREFIX="$ROOT/build/deps/toolchain"
SRC="$ROOT/build/deps/src/toolchain-src"
JOBS="$(nproc 2>/dev/null || echo 4)"

mkdir -p "$PREFIX/bin" "$SRC"

if command -v apt-get >/dev/null 2>&1; then
	SUDO=""; [ "$(id -u)" = 0 ] || SUDO=sudo
	$SUDO apt-get update -qq
	$SUDO apt-get install -y -q \
		clang lld ninja-build cmake git python3 zip unzip \
		autoconf automake libtool pkg-config make \
		libssl-dev libxml2-dev libplist-dev zlib1g-dev uuid-dev
fi

bash "$ROOT/scripts/setup_sdk.sh"

# 1. cctools-port (ld64, lipo, strip, ar, ranlib, install_name_tool)
# One arm-apple-darwin11 target build handles both armv7 and arm64 Mach-O.
if [ ! -x "$PREFIX/bin/ld64" ]; then
	echo "== cctools-port (ld64, lipo, strip, ar)"
	if [ ! -d "$SRC/cctools-port" ]; then
		git clone --depth 1 https://github.com/tpoechtrager/cctools-port.git "$SRC/cctools-port"
	fi
	cd "$SRC/cctools-port/cctools"
	if [ ! -f configure ]; then
		./autogen.sh
	fi
	CC=clang CXX=clang++ ./configure \
		--prefix="$PREFIX" \
		--target=arm-apple-darwin11 \
		--disable-clang-as
	make -j"$JOBS"
	make install

	# Expose both unprefixed names (for clang -B) and explicit ld64.
	for tool in ld lipo strip ar ranlib install_name_tool; do
		if [ -x "$PREFIX/bin/arm-apple-darwin11-$tool" ]; then
			ln -sf "arm-apple-darwin11-$tool" "$PREFIX/bin/$tool"
		fi
	done
	ln -sf "arm-apple-darwin11-ld" "$PREFIX/bin/ld64"
fi

# 2. ldid (Mach-O ad-hoc & entitlements signer)
if [ ! -x "$PREFIX/bin/ldid" ]; then
	echo "== ldid"
	if [ ! -d "$SRC/ldid" ]; then
		git clone --depth 1 https://github.com/ProcursusTeam/ldid.git "$SRC/ldid"
	fi
	cd "$SRC/ldid"
	make -j"$JOBS" CXX=clang++
	make install PREFIX="$PREFIX"
fi

echo ""
echo "Toolchain ready in $PREFIX"
echo "Build with: python3 build.py ipa"
