#import "TGChatCellLogic.h"

TGCustomEmojiShow TGCustomEmojiChoose(BOOL animatedAllowed, NSUInteger playing,
		NSUInteger cap, BOOL hasAnimation, BOOL fileLocal, BOOL playedOnce) {
	if (!animatedAllowed || playing >= cap || !hasAnimation || playedOnce)
		return TGCustomEmojiShowStill;
	return fileLocal ? TGCustomEmojiShowAnimation : TGCustomEmojiShowStillAndFetch;
}

double TGChatRedrawDelay(double now, double lastScroll) {
	double still = now - lastScroll;
	return still >= TGChatRedrawSettleSeconds ? 0 : TGChatRedrawSettleSeconds - still;
}

double TGChatStillWait(double now, double firstLook) {
	double since = now - firstLook;
	if (since < 0 || since > 2 * TGChatStillRecheckSeconds)
		return TGChatStillRecheckSeconds;
	return MAX(0, TGChatStillRecheckSeconds - since);
}

NSUInteger TGCustomEmojiAnimationCap(NSInteger tier) {
	static const NSUInteger caps[] = {3, 5, 10, 20};
	if (tier < 0)
		return caps[0];
	return caps[MIN((NSUInteger)tier, sizeof(caps) / sizeof(caps[0]) - 1)];
}

CGFloat TGReactionChipsShift(BOOL mine, CGFloat usedW, CGFloat frameW) {
	if (!mine || usedW <= 0 || usedW >= frameW)
		return 0;
	return frameW - usedW;
}

TGTickKind TGTickKindFor(BOOL failed, BOOL sending, int64_t messageId,
		int64_t lastReadOutbox, BOOL savedMessages) {
	if (failed)
		return TGTickKindFailed;
	if (sending)
		return TGTickKindSending;
	if (savedMessages || (messageId > 0 && messageId <= lastReadOutbox))
		return TGTickKindRead;
	return TGTickKindSent;
}
