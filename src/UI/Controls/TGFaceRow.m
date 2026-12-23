#import "TGFaceRow.h"
#import "TGPeerStore.h"
#import "TGIcons.h"

static const NSUInteger kFaces = 3;

@implementation TGFaceRow {
	NSArray *_shown;
}

+ (CGFloat)widthForCount:(NSUInteger)count side:(CGFloat)side {
	count = MIN(count, kFaces);
	return count ? side + (count - 1) * floorf(side * 2 / 3) : 0;
}

- (void)showPeers:(NSArray *)peerIds side:(CGFloat)side {
	NSArray *ids = [peerIds isKindOfClass:NSArray.class] ? peerIds : @[];
	ids = [ids subarrayWithRange:NSMakeRange(0, MIN(ids.count, kFaces))];
	self.hidden = !ids.count;
	self.userInteractionEnabled = NO;
	CGRect frame = self.frame;
	frame.size = CGSizeMake([TGFaceRow widthForCount:ids.count side:side], side);
	self.frame = frame;
	if ([ids isEqual:_shown])
		return;
	_shown = ids;
	[self.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
	for (NSUInteger i = 0; i < ids.count; i++) {
		int64_t peerId = [ids[i] longLongValue];
		UIImageView *face = [[UIImageView alloc] initWithFrame:CGRectMake(
				[TGFaceRow widthForCount:i + 1 side:side] - side, 0, side, side)];
		[self addSubview:face];
		face.image = [[TGPeerStore shared] cachedAvatarForPeer:peerId side:side]
				?: [TGIcons avatarWithInitials:[[TGPeerStore shared] peerForId:peerId].initials ?: @""
										  size:side colourId:peerId];
		__weak UIImageView *weakFace = face;
		[[TGPeerStore shared] loadAvatarForPeer:peerId side:side completion:^(UIImage *image){
			if (image)
				weakFace.image = image;
		}];
	}
}

@end
