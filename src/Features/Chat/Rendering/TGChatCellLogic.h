//
// TGChatCellLogic.h - the chat cell's decisions that need no view.
//
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

/// How long the table must have stood still before rows rebuilt for pictures
/// that arrived meanwhile: each rebuild relaid every visible row, and a burst
/// of custom emoji landing mid-scroll cost 10% of the first scroll on the A4.
static const double TGChatRedrawSettleSeconds = 0.25;
/// Seconds to wait before that rebuild, 0 when it may run now.
FOUNDATION_EXPORT double TGChatRedrawDelay(double now, double lastScroll);
/// A still table is looked at twice, this far apart.
static const double TGChatStillRecheckSeconds = 0.1;
/// Seconds until a second look at the table counts as still; 0 = it does now.
/// The whole recheck when the first look was too long ago and is to be made
/// again. A look too early waits out the rest of the first one: when it began
/// anew, two actions in turn put each other off for good (33 s on the iPod).
FOUNDATION_EXPORT double TGChatStillWait(double now, double firstLook);

/// What one custom emoji in a bubble shows this pass. The still picture is
/// the answer until an animation file is on disk and can play: dropped as
/// soon as TDLib named the animation, the emoji was a hole for the seconds
/// the download took on iOS 6, and for good when the file would not parse.
typedef NS_ENUM(NSInteger, TGCustomEmojiShow) {
	/// The still picture; nothing to fetch.
	TGCustomEmojiShowStill = 0,
	/// The still picture while the animation file downloads.
	TGCustomEmojiShowStillAndFetch,
	/// Try the animation; if it does not load, the still picture.
	TGCustomEmojiShowAnimation,
};

/// `animatedAllowed`: the device and memory budget allow animation at all.
/// `playing` of `cap` animations are already running in this bubble.
/// `hasAnimation`: TDLib named an animation file. `fileLocal`: it is on disk.
/// `playedOnce`: Loop Animated Stickers is off and it has had its one loop;
/// frame 0 of an animation is often empty, so it rests as the still picture.
FOUNDATION_EXPORT TGCustomEmojiShow TGCustomEmojiChoose(BOOL animatedAllowed,
		NSUInteger playing, NSUInteger cap, BOOL hasAnimation, BOOL fileLocal,
		BOOL playedOnce);

/// How many custom emoji animate at once in one bubble, by device tier
/// (TGDeviceTier: 0 Vintage ... 3 Full); the rest show their still picture.
/// Official animates all of them; an A4 drops frames past three, a 5s
/// plays ten without trouble.
FOUNDATION_EXPORT NSUInteger TGCustomEmojiAnimationCap(NSInteger tier);

/// How far right the drawn reaction chips move inside their frame. The frame
/// spans the widest bubble; an own message's chips sit at its right edge, under
/// the bubble, or a lone heart hung far left of a short message. `usedW` is the
/// drawn width, `frameW` the frame's.
FOUNDATION_EXPORT CGFloat TGReactionChipsShift(BOOL mine, CGFloat usedW, CGFloat frameW);

typedef NS_ENUM(NSInteger, TGTickKind) {
	TGTickKindSent = 0,
	TGTickKindRead,
	TGTickKindSending,
	TGTickKindFailed
};

/// The mark an own message wears. Read is worked out from the chat's
/// last_read_outbox_message_id, as official does: the message dictionary has no
/// read flag, and a check for one left every message on a single tick.
/// Saved Messages has nobody to read it, so it is read at once.
FOUNDATION_EXPORT TGTickKind TGTickKindFor(BOOL failed, BOOL sending, int64_t messageId,
		int64_t lastReadOutbox, BOOL savedMessages);
