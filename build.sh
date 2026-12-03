#!/bin/bash
# build.sh - Unified build entry point for LegacyTG (macOS & Linux).
# Replaces direct `make` calls with build.py + Ninja.
#
# Usage:
#   ./build.sh [ipa|ipa-armv7|ipa-arm64|deb|clean] [--dev] [--compdb] [-j N]
#   ./build.sh setup       Bootstrap SDKs (and Linux Mach-O toolchain on Linux)
#   ./build.sh deps        Build third-party static libs / TDLib
#   ./build.sh test        Run host test suite (macOS or Linux GNUstep)
#   ./build.sh check       Type-check changed files for armv7/arm64
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

CMD="${1:-ipa}"
if [ $# -gt 0 ]; then
	case "$CMD" in
		-*) CMD="ipa" ;;
		*)  shift ;;
	esac
fi

case "$CMD" in
	setup)
		if [ "$(uname -s)" = "Linux" ]; then
			exec bash "$ROOT/scripts/linux_toolchain.sh" "$@"
		else
			exec bash "$ROOT/scripts/setup_sdk.sh" "$@"
		fi
		;;
	deps)
		exec bash "$ROOT/scripts/build_all.sh" --deps "$@"
		;;
	test)
		if [ "$(uname -s)" = "Linux" ]; then
			exec python3 -B "$ROOT/scripts/linux_test.py" "$@"
		else
			exec python3 -B "$ROOT/scripts/build.py" test "$@"
		fi
		;;
	check)
		exec bash "$ROOT/scripts/linux_check.sh" "$@"
		;;
	ipa|ipa-armv7|ipa-arm64|deb|test-build|bench|sim|corekit|clean)
		exec python3 -B "$ROOT/scripts/build.py" "$CMD" "$@"
		;;
	-h|--help|help)
		sed -n '2,11p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	*)
		echo "Unknown command: $CMD" >&2
		echo "Run ./build.sh help" >&2
		exit 2
		;;
esac
