#import "TGJoinSheet.h"
#import "TGAlertSheet.h"
#import "TGAvatarView.h"
#import "TGButton.h"
#import "TGGroupStore.h"
#import "TGIcons.h"
#import "TGLabel.h"
#import "TGLocalization.h"
#import "TGMediaStore.h"
#import "TGPeerStore.h"
#import "TGStyle.h"

/// Lines of the about text the card shows: with the avatar, the members and
/// the button it still fits a 480 pt screen.
static const NSInteger kAboutLines = 4;

@interface TGJoinSheet ()
@property (nonatomic, copy) NSString *link;
@property (nonatomic, copy) NSDictionary *card;
@property (nonatomic, weak) UIView *host;
@property (nonatomic, weak) TGButton *button;
@property (nonatomic, copy) void (^opened)(int64_t chatId, NSString *title);
@property (nonatomic, copy) void (^guarded)(int64_t botId, NSString *url);
@end

@implementation TGJoinSheet

+ (void)openLink:(NSString *)link inView:(UIView *)host
		  opened:(void (^)(int64_t, NSString *))opened {
	[self openLink:link inView:host opened:opened guarded:nil paid:nil];
}

+ (void)openLink:(NSString *)link inView:(UIView *)host
		  opened:(void (^)(int64_t, NSString *))opened
		 guarded:(void (^)(int64_t, NSString *))guarded
			paid:(void (^)(NSDictionary *))paid {
	__weak UIView *weakHost = host;
	[[TGGroupStore shared] checkInviteLink:link completion:^(NSDictionary *card, NSString *error){
		UIView *view = weakHost;
		if (!view)
			return;
		if (!card){
			[TGAlertSheet showMessage:TGLocalized(error) title:nil inView:view];
			return;
		}
		int64_t chatId = [card[@"chatId"] longLongValue];
		if (chatId != 0){
			if (opened) opened(chatId, card[@"title"]);
			return;
		}
		if (paid && [card[@"formId"] longLongValue] != 0){
			paid(card);
			return;
		}
		[self showCard:card link:link inView:view opened:opened guarded:guarded];
	}];
}

+ (void)showCard:(NSDictionary *)card link:(NSString *)link inView:(UIView *)host
		  opened:(void (^)(int64_t, NSString *))opened {
	[self showCard:card link:link inView:host opened:opened guarded:nil];
}

+ (void)showCard:(NSDictionary *)card link:(NSString *)link inView:(UIView *)host
		  opened:(void (^)(int64_t, NSString *))opened guarded:(void (^)(int64_t, NSString *))guarded {
	TGJoinSheet *sheet = [self sheetForView:host];
	sheet.link = link;
	sheet.card = card;
	sheet.host = host;
	sheet.opened = opened;
	sheet.guarded = guarded;
	[sheet fill];
	[sheet present];
}

- (void)fill {
	CGFloat width = self.bounds.size.width, inner = width - TGDoubled(TGMetricPadLarge);
	NSMutableArray *parts = [NSMutableArray array];
	CGFloat y = TGMetricPadLarge;
	NSString *title = self.card[@"title"];

	TGAvatarView *avatar = [[TGAvatarView alloc] initWithSide:TGMetricProfileHeaderAvatar];
	avatar.frame = CGRectMake(TGHalf(width - TGMetricProfileHeaderAvatar), y,
			TGMetricProfileHeaderAvatar, TGMetricProfileHeaderAvatar);
	[avatar setName:title colourId:[self.card[@"colourId"] longLongValue]];
	NSInteger photoId = [self.card[@"photoId"] integerValue];
	if (photoId > 0){
		__weak TGAvatarView *weakAvatar = avatar;
		[[TGMediaStore shared] downloadFile:photoId completion:^(NSString *path){
			[weakAvatar setImagePath:path];
		}];
	}
	[parts addObject:avatar];
	y = CGRectGetMaxY(avatar.frame) + TGMetricPad;

	UILabel *(^line)(TGLabelRole, NSString *, NSInteger) = ^(TGLabelRole role, NSString *text, NSInteger lines){
		UILabel *label = TGLabelWith(role, CGRectZero, text);
		label.numberOfLines = lines;
		label.textAlignment = NSTextAlignmentCenter;
		CGSize fit = [label sizeThatFits:CGSizeMake(inner, CGFLOAT_MAX)];
		label.frame = CGRectMake(TGMetricPadLarge, 0, inner, ceilf(fit.height));
		[parts addObject:label];
		return label;
	};
	void (^place)(UIView *, CGFloat) = ^(UIView *view, CGFloat top){
		CGRect frame = view.frame;
		frame.origin.y = top;
		view.frame = frame;
	};

	UILabel *name = line(TGLabelHeader, title, 2);
	place(name, y);
	if ([self.card[@"verified"] boolValue]){
		UIImageView *mark = [[UIImageView alloc] initWithImage:[TGIcons verifiedBadge]];
		CGFloat textW = MIN([name sizeThatFits:CGSizeMake(inner, CGFLOAT_MAX)].width,
				inner - TGDoubled(mark.bounds.size.width + TGMetricPadSmall));
		mark.center = CGPointMake(TGHalf(width + textW) + TGMetricPadSmall + TGHalf(mark.bounds.size.width),
				CGRectGetMidY(name.frame));
		[parts addObject:mark];
	}
	y = CGRectGetMaxY(name.frame) + TGMetricPadSmall;

	NSDictionary *texts = TGInviteCardTexts(self.card);
	for (NSString *key in @[@"mark", @"count"]){
		if (![texts[key] length])
			continue;
		UILabel *label = line(TGLabelSubhead, texts[key], 1);
		place(label, y);
		y = CGRectGetMaxY(label.frame) + TGMetricPad;
	}

	NSArray *ids = self.card[@"memberIds"];
	if (ids.count){
		CGFloat side = TGMetricListAvatar, step = side + TGMetricPad;
		NSInteger fit = (NSInteger)((inner + TGMetricPad) / step);
		NSInteger more = [self.card[@"members"] integerValue] - (NSInteger)ids.count;
		// The last place says how many are not shown, when some are not.
		NSInteger shown = MIN((NSInteger)ids.count, fit);
		if (more > 0 || (NSInteger)ids.count > fit)
			shown = MIN(shown, fit - 1);
		more = [self.card[@"members"] integerValue] - shown;
		NSInteger places = shown + (more > 0 ? 1 : 0);
		CGFloat x = TGHalf(width - (places * step - TGMetricPad));
		for (NSInteger i = 0; i < shown; i++, x += step){
			int64_t userId = [ids[(NSUInteger)i] longLongValue];
			TGAvatarView *face = [[TGAvatarView alloc] initWithSide:side];
			face.frame = CGRectMake(x, y, side, side);
			[face setName:[[TGPeerStore shared] peerForId:userId].title colourId:userId];
			__weak TGAvatarView *weakFace = face;
			[[TGPeerStore shared] loadAvatarForPeer:userId side:side completion:^(id image){
				if (image) weakFace.image = image;
			}];
			[parts addObject:face];
		}
		if (more > 0){
			UILabel *rest = TGLabelWith(TGLabelSubhead, CGRectMake(x, y, side, side),
					[NSString stringWithFormat:@"+%ld", (long)more]);
			rest.textAlignment = NSTextAlignmentCenter;
			rest.adjustsFontSizeToFitWidth = YES;
			[parts addObject:rest];
		}
		y += side + TGMetricPad;
	}

	if ([self.card[@"about"] length]){
		UILabel *about = line(TGLabelBody, self.card[@"about"], kAboutLines);
		place(about, y);
		y = CGRectGetMaxY(about.frame) + TGMetricPad;
	}
	if ([texts[@"note"] length]){
		UILabel *note = line(TGLabelCaption, texts[@"note"], 0);
		place(note, y);
		y = CGRectGetMaxY(note.frame) + TGMetricPad;
	}

	TGButton *button = [TGButton buttonWithTitle:texts[@"button"]
										 variant:TGButtonVariantPrimary size:TGButtonSizeLarge];
	button.frame = CGRectMake(TGMetricPadLarge, y + TGMetricPad, inner, TGMetricButtonLargeH);
	[button addTarget:self action:@selector(join) forControlEvents:UIControlEventTouchUpInside];
	self.button = button;
	[parts addObject:button];

	UIView *cardView = [self addCardOfHeight:CGRectGetMaxY(button.frame) + TGMetricPadLarge edgeToEdge:YES];
	for (UIView *part in parts)
		[cardView addSubview:part];
}

- (void)join {
	if (self.button.busy)
		return;
	self.button.busy = YES;
	UIView *host = self.host;
	NSDictionary *card = self.card;
	void (^opened)(int64_t, NSString *) = self.opened;
	__weak typeof(self) weakSelf = self;
	void (^guarded)(int64_t, NSString *) = self.guarded;
	[[TGGroupStore shared] joinChatByInviteLink:self.link
			guard:guarded ? ^(int64_t botId, NSString *url){
				[weakSelf dismiss];
				guarded(botId, url);
			} : nil
			completion:^(int64_t chatId, BOOL requestSent, NSString *error){
		[weakSelf dismiss];
		if (chatId != 0){
			if (opened) opened(chatId, card[@"title"]);
		} else if (requestSent){
			[TGAlertSheet showMessage:[card[@"isChannel"] boolValue]
					? TGLocalized(@"You will be added to the channel once it admins approve your request.")
					: TGLocalized(@"You will be added to the group once it admins approve your request.")
								title:TGLocalized(@"Request to join Sent") inView:host];
		} else {
			[TGAlertSheet showMessage:TGLocalized(error) title:nil inView:host];
		}
	}];
}

@end
