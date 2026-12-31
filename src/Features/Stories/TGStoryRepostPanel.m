#import "TGStoryRepostPanel.h"
#import "TGPeerStore.h"
#import "TGStoryStore.h"
#import "TGStyle.h"
#import "TGTheme.h"
#import "TGIcons.h"
#import "TGMessageLayout.h"

@implementation TGStoryRepostPanel {
	NSString *_words;
}

- (instancetype)initWithFrame:(CGRect)frame {
	if ((self = [super initWithFrame:frame])) {
		self.hidden = YES;
		self.backgroundColor = [[TGTheme shared] scrimColour];
		self.layer.cornerRadius = TGMetricCornerSmall;
		self.contentEdgeInsets = UIEdgeInsetsMake(0, TGMetricPad, 0, TGMetricPad);
		self.titleEdgeInsets = UIEdgeInsetsMake(0, TGMetricPadSmall, 0, -TGMetricPadSmall);
		[self setImage:[TGIcons glyphNamed:@"forward" colour:[[TGTheme shared] onMediaColour] side:TGMetricLineCaption]
			  forState:UIControlStateNormal];
		self.titleLabel.font = TGFontMeta();
		self.titleLabel.numberOfLines = 2;
		[self setTitleColor:[[TGTheme shared] onMediaColour] forState:UIControlStateNormal];
	}
	return self;
}

- (void)setOrigin:(NSDictionary *)origin {
	_origin = [origin copy];
	_words = nil;
	int64_t chatId = [origin[@"chatId"] longLongValue];
	if (!chatId)
		return;
	__weak typeof(self) weakSelf = self;
	NSDictionary *asked = _origin;
	void (^done)(NSString *) = ^(NSString *words){
		TGStoryRepostPanel *me = weakSelf;
		if (!me || me.origin != asked)
			return;
		if (words.length)
			me->_words = [[words componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]
					componentsJoinedByString:@" "];
		if (me.onLoad)
			me.onLoad();
	};
	[[TGPeerStore shared] refreshPeerForId:chatId completion:^(TGPeer *peer){ done(nil); }];
	[[TGStoryStore shared] story:[origin[@"storyId"] intValue] fromChat:chatId completion:^(NSDictionary *story){
		done([story[@"caption"] isKindOfClass:NSString.class] ? story[@"caption"] : nil);
	}];
}

- (void)placeAbove:(CGFloat)bottom left:(CGFloat)left maxWidth:(CGFloat)maxWidth {
	int64_t chatId = [self.origin[@"chatId"] longLongValue];
	NSString *name = chatId ? [[TGPeerStore shared] peerForId:chatId].title : self.origin[@"name"];
	self.hidden = !name.length;
	if (self.hidden)
		return;
	CGFloat width = [TGBoxUndrawable(name) sizeWithFont:self.titleLabel.font].width;
	if (_words.length)
		width = MAX(width, [_words sizeWithFont:self.titleLabel.font].width);
	// Each line keeps to itself: a long name must not push the words out.
	self.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
	[self setTitle:_words.length ? [NSString stringWithFormat:@"%@\n%@", name, _words] : name
		  forState:UIControlStateNormal];
	CGFloat height = TGMetricLineCaption * (_words.length ? 2 : 1) + TGMetricPad;
	self.frame = CGRectMake(left, bottom - height, MIN(ceilf(width) + TGMetricLineCaption + TGMetricPadSmall + TGDoubled(TGMetricPad), maxWidth), height);
}

@end
