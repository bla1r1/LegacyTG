//
// TGTweakProtocol.h - what the app and the SpringBoard tweak (extras/tweak)
// say to each other.
//
// Darwin notifications with their 64-bit state, because they are the one
// channel open to a sandboxed app and to SpringBoard on every iOS from 6 to 12.
// What does not fit in 64 bits (the caller's name and picture) is a plist in
// the app's own Caches: no other app can write there, so none can fake a call.
//
#ifndef TG_TWEAK_PROTOCOL_H
#define TG_TWEAK_PROTOCOL_H

#include <stdint.h>

/// App -> tweak. State: the app's pid, and whether the user wants the tweak.
#define TG_TWEAK_NOTE_APP     "org.legacy.itg.tweak.app"
/// Tweak -> app. State: the pid it serves and TGTweakStatus bits.
#define TG_TWEAK_NOTE_STATUS  "org.legacy.itg.tweak.status"
/// App -> tweak: the call file changed or went away.
#define TG_TWEAK_NOTE_CALL    "org.legacy.itg.tweak.call"
/// Tweak -> app: a button. State: the call file's key, which only the two know.
#define TG_TWEAK_NOTE_ANSWER  "org.legacy.itg.tweak.answer"
#define TG_TWEAK_NOTE_HANGUP  "org.legacy.itg.tweak.hangup"

/// Under Library/Caches of the app's home.
#define TG_TWEAK_CALL_FILE "org.legacy.itg.call.plist"

enum {
	TGTweakOn      = 1 << 0,   ///< app: the switch in Settings
	TGTweakLoaded  = 1 << 0,   ///< tweak: it runs in SpringBoard
	TGTweakHolding = 1 << 1,   ///< tweak: this pid will not be suspended
	TGTweakShowing = 1 << 2,   ///< tweak: the call is on screen
};

static inline uint64_t TGTweakPack(int32_t pid, uint32_t bits) {
	return ((uint64_t)(uint32_t)pid << 32) | bits;
}
static inline int32_t TGTweakPid(uint64_t state) { return (int32_t)(state >> 32); }
static inline uint32_t TGTweakBits(uint64_t state) { return (uint32_t)state; }

/// Seconds before the tweak starts the app again. An app that lived a minute
/// comes back in 5 s; one that keeps dying (a crash, or 256 MB that has no
/// room for it) waits twice as long each time, up to 15 minutes.
static inline double TGTweakRelaunchDelay(double lived, double previous) {
	if (lived >= 60.0 || previous < 5.0)
		return 5.0;
	return previous * 2.0 > 900.0 ? 900.0 : previous * 2.0;
}

#endif
