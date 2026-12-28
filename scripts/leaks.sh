#!/bin/bash
# leaks.sh - open and close each heavy screen many times on the device and
# print the classes that grew. A leaked screen shows up by name, once per round.
#
#   scripts/leaks.sh                    every screen, 30 rounds
#   ROUNDS=10 scripts/leaks.sh chat     only the named ones
#   scripts/leaks.sh --peak [name...]   the most memory each screen takes while
#                                       open, the app started afresh for each.
#                                       iOS killed us at 108 MB on the iPod touch 4
#
# Needs a dev build on the phone and ssh as "itgphone". Sends nothing: public
# channels and fixtures; the story is a made-up one, a real one would be marked seen.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROUNDS="${ROUNDS:-30}"
PEAK=""
[ "${1:-}" = --peak ] && { PEAK=1; shift; }
OUT="$ROOT/build/logs/leaks-$(date +%Y%m%d-%H%M%S).log"
mkdir -p "$(dirname "$OUT")"

# The close has to really close: reset takes away menus and modals, not a pushed
# screen (tab/1 does) nor the camera and the call, which have their own buttons.
# name | routes that open it, each with the seconds after it | routes that close it
SCREENS='
chat|chat/telegram:3|tab/1:1.5
group|chat/tdlibchat:3|tab/1:1.5
chat-scroll|chat/telegram:3 bench/scroll/15:18|tab/1:1.5
group-scroll|chat/tdlibchat:3 bench/scroll/15:18|tab/1:1.5
list-scroll|tab/1:1 bench/scroll/10:13|tab/1:1.5
chat-profile|chat/telegram:2.5 profile:2|tab/1:1.5
profile-media|profile/telegram:3|tab/1:1.5
stickers|saved:2 stickers:2|tab/1:1.5
attach-menu|saved:2 sendsheet:1|reset:0.7 tab/1:1.5
hold-menu|holdrow/2:1.2|reset:1
forward|screen/forward:2.5|tab/1:1.5
forward-chat|chat/telegram:3 select/1:0.7 forward_selected:2.5|touch/22/42:1.2 tab/1:1.5
viewer-album|viewer/album:1.5|reset:1
viewer-video|viewer/video:2.5|reset:1
viewer-chat|chat/telegram:2.5 viewer/chat:2|reset:1 tab/1:1.5
search|search:1.5|reset:0.5 tab/1:1.5
live-location|showcase:2 row/33:1.5|tab/1:1.5
story|screen/storymusic/again:2.5|tab/1:1.5
story-camera|storycam:2.5|touch/30/30:1.5
story-post|storypost:2.5|touch/30/30:1.5
video-note|videonote:8 videonote/stop:12|tab/1:1.5
call-screen|callscreen/Test:2|touch/273/360:2.5
sticker-packs|screen/stickerpacks:2|tab/1:1.5
sticker-gallery|vc/TGStickerGalleryViewController:2.5|tab/1:1.5
wallpaper|settings/wallpaper:2|tab/1:1.5
themes|settings/13:2|tab/1:1.5
storage|screen/storage:2|tab/1:1.5
browser|browser/https%3A%2F%2Fen.wikipedia.org%2Fwiki%2FAlps:9 pagemedia/photos:2|reset:2
'
go() { for step in $1; do echo "uiopen 'itglegacy://${step%:*}' 2>/dev/null; sleep ${step##*:};"; done; }

echo "$SCREENS" | while IFS='|' read -r name open close; do
	[ -n "$name" ] || continue
	[ $# -eq 0 ] || [[ " $* " == *" $name "* ]] || continue
	if [ -n "$PEAK" ]; then
		ssh itgphone "killall LegacyTG 2>/dev/null; sleep 2; uiopen itglegacy://tab/1; sleep 14
			uiopen itglegacy://bench/peak/start; sleep 1
			$(go "$open") sleep 4; uiopen itglegacy://bench/peak/$name; sleep 2
			grep '\[peak\] $name ' /var/mobile/Library/Caches/log.txt || echo '[peak] $name NO ANSWER, the app may have died'" \
			< /dev/null | sed -E 's/^.*\[peak\]/[peak]/' | tee -a "$OUT"
		continue
	fi
	round="$(go "$open") $(go "$close")"
	settle="uiopen itglegacy://bench/memwarn; sleep 2;"
	# Three rounds first: caches and one-time objects are not leaks.
	ssh itgphone "killall -0 LegacyTG 2>/dev/null || echo 'not running, starting'; uiopen itglegacy://tab/1; sleep 2
		for i in 1 2 3; do $round done; $settle uiopen itglegacy://bench/heap/mark; sleep 3
		i=0; while [ \$i -lt $ROUNDS ]; do $round i=\$((i+1)); done
		$settle uiopen itglegacy://bench/heap/$name; sleep 3
		grep '\[heap\] $name ' /var/mobile/Library/Caches/log.txt || echo '[heap] $name NO ANSWER, the app may have died'" \
		< /dev/null | sed -E 's/^.*\[heap\]/[heap]/' | tee -a "$OUT"
done
echo "$OUT"
