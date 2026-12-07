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
				[weakSelf showMessageEffect:path forMessage:msgId incoming:incoming];
			});
		}];
	}];
}

- (void)showMessageEffect:(NSString *)path forMessage:(NSNumber *)msgId incoming:(BOOL)incoming {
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
