#!/bin/bash
# hangs.sh - drive the app through its screens and list every freeze of the
# main thread: how long, on what route, in whose code.
#
#   scripts/hangs.sh [section...]         the iPod touch 4 (ssh itgphone, armv7);
#                                         sections of scripts/walk/hangs.txt, all
#                                         by default, a minute each
#   scripts/hangs.sh --swap               put the new dev binary in first
#   scripts/hangs.sh --host H --arch arm64   another phone; H is an ssh host
#
# The app runs the routes itself from launch: a uiopen per step goes through
# SpringBoard and takes the one core of an A4 for up to 100 ms. Needs a dev
# build on the phone. Sends nothing.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOST=itgphone ARCH=armv7 WALK="$ROOT/scripts/walk/hangs.txt" SWAP="" SECTIONS=""
while [ $# -gt 0 ]; do
	case "$1" in
		--host) HOST="$2"; shift 2 ;;
		--arch) ARCH="$2"; shift 2 ;;
		--swap) SWAP=1; shift ;;
		-*) echo "unknown option: $1"; exit 2 ;;
		*) SECTIONS="$SECTIONS $1"; shift ;;
	esac
done
BIN="$ROOT/build/obj/$ARCH/app-dev/LegacyTG.app/LegacyTG"
OUT="$ROOT/build/logs/hangs/$(date +%Y%m%d-%H%M%S)-$ARCH"
CACHES=/var/mobile/Library/Caches
mkdir -p "$OUT"
SSH="ssh -o ConnectTimeout=8 -o BatchMode=yes $HOST"

if [ -n "$SWAP" ]; then
	$SSH "cat > /tmp/LegacyTG.xcent" < "$ROOT/resources/LegacyTG-jailbreak.xcent" &&
	$SSH "killall LegacyTG 2>/dev/null; cat > /Applications/LegacyTG.app/LegacyTG.new && \
		ldid -S/tmp/LegacyTG.xcent /Applications/LegacyTG.app/LegacyTG.new && \
		chmod 755 /Applications/LegacyTG.app/LegacyTG.new && \
		mv -f /Applications/LegacyTG.app/LegacyTG.new /Applications/LegacyTG.app/LegacyTG" < "$BIN" \
		|| { echo "binary swap failed"; exit 2; }
	echo "swapped the binary"
fi

[ -n "$SECTIONS" ] || SECTIONS=$(sed -n 's/^\[\(.*\)\]$/\1/p' "$WALK")
for section in $SECTIONS; do
	steps="$OUT/$section.walk"
	awk -v want="[$section]" '/^\[/ { on = $0 == want; next } on && !/^#/ && NF > 1 {
			print $1, "itglegacy://" $2; last = $1 }
		END { if (last) print last + 3, "itglegacy://bench/hangs/stop" }' "$WALK" > "$steps"
	[ -s "$steps" ] || { echo "no section $section in $WALK"; exit 2; }
	$SSH "killall LegacyTG 2>/dev/null; rm -f $CACHES/bench-hangs.txt; cat > $CACHES/devwalk.txt
		touch $CACHES/prof-hangs; chown mobile $CACHES/prof-hangs $CACHES/devwalk.txt
		sbunlock >/dev/null 2>&1; sleep 1; uiopen itglegacy://" < "$steps"
	# The dump is whole once its address table is there, which it ends with.
	sleep "$(awk 'END { print int($1) }' "$steps")"
	for _ in $(seq 20); do
		sleep 2
		$SSH "cat $CACHES/bench-hangs.txt 2>/dev/null" > "$OUT/$section.txt"
		grep -q '^A' "$OUT/$section.txt" && break
	done
	$SSH "cat $CACHES/log.txt" > "$OUT/$section.log"
	grep -q '^A' "$OUT/$section.txt" || { echo "=== $section: no dump, the app may have died"; continue; }
	python3 "$ROOT/scripts/bench_report.py" "$OUT/$section.txt" "$BIN" "$ARCH" > "$OUT/$section.report"
	echo "=== $section"
	sed -n '/^[0-9]* freezes/,/^[0-9]* samples/p' "$OUT/$section.report" | sed '$d'
done
echo "$OUT"
