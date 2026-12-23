//
// TGChatViewController+Effects.m - official plays a message's effect over its
// bubble when it is shown (ChatMessageBubbleItemNode playMessageEffect). The
// animation is a second, larger Lottie over the list, so it is gated like a
// premium sticker's: the Full tier only; other tiers keep the message as is.
//
#import "TGChatViewControllerInternal.h"
#import "TGCapabilities.h"
#import "TGLottieView.h"
#import "TGMessageStore.h"
#import "TGStickerStore.h"
#import "TGTextRender.h"
#import "TGStyle.h"

@implementation TGChatViewController (Effects)

- (void)playMessageEffectIn:(TGBubbleCell *)cell message:(NSDictionary *)m {
	int64_t effectId = [m[@"effectId"] longLongValue];
	NSNumber *msgId = m[@"id"];
	if (effectId <= 0 || ![msgId isKindOfClass:NSNumber.class] || ![TGCapabilities canPlayStickerEffects] ||
			[self.playedStickerEffects containsObject:msgId])
		return;
	if (!self.playedStickerEffects)
		self.playedStickerEffects = [NSMutableSet set];
	[self.playedStickerEffects addObject:msgId];
	BOOL incoming = ![m[@"outgoing"] boolValue];
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] messageEffectWithId:effectId completion:^(NSDictionary *effect){
		NSInteger fileId = [effect[@"animationFileId"] integerValue];
		if (fileId <= 0)
			return;
		[[TGMessageStore shared] downloadFile:fileId priority:TGDownloadPriorityOnScreen completion:^(NSString *path){
			dispatch_async(dispatch_get_main_queue(), ^{
				[weakSelf showEffect:path forMessage:msgId incoming:incoming small:NO];
			});
		}];
	}];
}

/// A reaction nobody has seen yet plays once: over the whole bubble when it
/// was sent large, round its chip otherwise (ChatHistoryListNode
/// attemptDisplayMessageReactionAnimations).
- (void)playUnreadReactionOf:(NSDictionary *)m {
	NSDictionary *reaction = m[@"unreadReaction"];
	NSNumber *msgId = m[@"id"];
	if (![reaction isKindOfClass:NSDictionary.class] || ![TGCapabilities canPlayStickerEffects])
		return;
	BOOL big = [reaction[@"big"] boolValue];
	__weak typeof(self) weakSelf = self;
	[[TGStickerStore shared] effectOfReaction:reaction[@"emoji"] big:big completion:^(NSInteger fileId){
		if (fileId <= 0)
			return;
		[[TGMessageStore shared] downloadFile:fileId priority:TGDownloadPriorityOnScreen completion:^(NSString *path){
			dispatch_async(dispatch_get_main_queue(), ^{
				[weakSelf showEffect:path forMessage:msgId incoming:![m[@"outgoing"] boolValue] small:!big];
			});
		}];
	}];
}

/// The row of message `messageId`, brought to the line of its text that
/// `quote` stands on. The row itself is already in the loaded window.
- (void)scrollToQuote:(NSString *)quote at:(NSUInteger)position inMessage:(int64_t)messageId {
	for (NSInteger row = 0; row < (NSInteger)self.messages.count; row++) {
		if ([self.messages[row][@"id"] longLongValue] != messageId)
			continue;
		NSIndexPath *path = [NSIndexPath indexPathForRow:row inSection:0];
		CGFloat room = self.table.bounds.size.height - self.table.contentInset.top - self.table.contentInset.bottom;
		CGRect rect = [self.table rectForRowAtIndexPath:path];
		if (rect.size.height <= room)
			return;   // the whole message is on screen
		[self.table scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
		[self.table layoutIfNeeded];
		TGBubbleCell *cell = (TGBubbleCell *)[self.table cellForRowAtIndexPath:path];
		if (![cell isKindOfClass:TGBubbleCell.class])
			return;
		NSAttributedString *body = cell.body.attributedText;
		NSUInteger place = TGQuotePlace(body.string, quote, position);
		CGFloat middle = place == NSNotFound ? -TGMetricScaleFull
				: TGTextRenderLineMiddle(body, cell.body.bounds.size, place);
		if (middle < 0)
			return;
		CGFloat y = [cell.body convertPoint:CGPointMake(0, middle) toView:self.table].y;
		CGFloat top = -self.table.contentInset.top;
		CGFloat last = MAX(top, self.table.contentSize.height + self.table.contentInset.bottom - self.table.bounds.size.height);
		CGFloat offset = y - self.table.contentInset.top - TGCenteredOrigin(room, 0);
		self.table.contentOffset = CGPointMake(0, MAX(top, MIN(last, offset)));
		return;
	}
}

- (void)jumpToReplyOf:(NSDictionary *)m {
	int64_t replyId = [m[@"replyId"] isKindOfClass:NSNumber.class] ? [m[@"replyId"] longLongValue] : 0;
	NSString *quote = [m[@"replyQuoted"] boolValue] ? m[@"replyText"] : nil;
	NSUInteger place = (NSUInteger)[m[@"replyQuotePosition"] integerValue];
	__weak typeof(self) weakSelf = self;
	[self jumpToReplyById:replyId shown:quote.length ? ^{
		[weakSelf scrollToQuote:quote at:place inMessage:replyId];
	} : nil];
}

- (void)showEffect:(NSString *)path forMessage:(NSNumber *)msgId incoming:(BOOL)incoming small:(BOOL)small {
	if (!path.length)
		return;
	TGBubbleCell *cell = nil;
	for (NSIndexPath *ip in self.table.indexPathsForVisibleRows){
		if (ip.row < (NSInteger)self.messages.count && [self.messages[ip.row][@"id"] isEqual:msgId]){
			cell = (TGBubbleCell *)[self.table cellForRowAtIndexPath:ip];
			break;
		}
	}
	if (![cell isKindOfClass:TGBubbleCell.class])
		return;   // scrolled away while the file came; official does not replay either
	CGRect bubble = cell.bubble.frame;
	CGFloat grow = bubble.size.width * TGMetricStickerEffectGrow;
	if (small) {
		// The first chip, at the bubble's lower leading corner.
		CGFloat chip = TGMetricReactionChipHeight;
		bubble = CGRectMake(CGRectGetMinX(bubble), CGRectGetMaxY(bubble) - chip, chip, chip);
		grow = chip;
	}
	TGLottieView *view = [[TGLottieView alloc] initWithFrame:CGRectInset(bubble, -grow, -grow)];
	view.tag = TGBubbleStickerEffectTag;
	view.userInteractionEnabled = NO;
	if (incoming)
		view.transform = CGAffineTransformMakeScale(-TGMetricScaleFull, TGMetricScaleFull);
	if (![view loadStickerFile:path])
		return;
	cell.clipsToBounds = NO;
	cell.contentView.clipsToBounds = NO;
	[cell.contentView addSubview:view];
	__weak TGLottieView *weakView = view;
	view.onPlayedOnce = ^{ [weakView removeFromSuperview]; };
	[view playOnce];
}

@end
