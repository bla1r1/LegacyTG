#import "TGPerf.h"
#import "TGChatViewController.h"
#import "TGMessageStore.h"
#import "TGTheme.h"
#import "TGIcons.h"
#import "TGForwardPicker.h"
#import "TGVoiceRecorder.h"
#import "TGProfileViewController.h"
#import "TGThemeFile.h"
#import "TGCapabilities.h"
#import "TGDevice.h"
#import <AddressBookUI/AddressBookUI.h>
#import <CoreLocation/CoreLocation.h>
#import <AssetsLibrary/AssetsLibrary.h>
#import <MobileCoreServices/MobileCoreServices.h>
#import <QuartzCore/QuartzCore.h>
#import <MediaPlayer/MediaPlayer.h>
#import <MapKit/MapKit.h>
#import <AVFoundation/AVFoundation.h>
#import "TGVoiceDecoder.h"
#import "TGEmojiData.h"
#import "TGCustomEmojiStore.h"
#import "UIImage+WebP.h"
#import "TGLottieView.h"
#import "TGDevShowcase.h"
#import "TGCallViewController.h"
#import "TGPopupMenu.h"
#import "TGSnackbar.h"
#import "TGMediaViewer.h"
#import "TGPollPresentation.h"
#import "TGChecklistPresentation.h"
#import "TGGiftViewController.h"
#import "TGStoryViewerViewController.h"
#import "TGCommunityViewController.h"
#import "TGMusicPlayer.h"
#import "TGDevShowcase.h"
#import "TGMessageLayout.h"
#import "TGBubbleCell.h"
#import "TGChatViewControllerInternal.h"
#import "TGMessageStreamStore.h"
#import "TGStyle.h"
#import "TGLocalization.h"
#import "TGAlertSheet.h"
#import "TGDMTopicsViewController.h"
#import "TGCallStore.h"
#import "TGChatParityModel.h"

#if TG_DEV
#endif



/// The pin in the strip under the bar, and where its two lines begin after it.
static const CGFloat kPinnedGlyph = 14.0f;
static const CGFloat kPinnedThumbSide = TGMetricPinnedThumb;
static const CGFloat kPinnedTextX = TGMetricPadLarge + kPinnedGlyph + TGMetricPadSmall;
/// The message line when the strip already exists and only its text changes.
static const NSInteger kPinnedBodyTag = 0x9010;
static const NSInteger kPinnedThumbTag = 0x9011;
static const NSInteger kPinnedTitleTag = 0x9012;
static const NSInteger kPinnedStripeTag = 0x9013;
static const NSInteger kPinnedMarkTag = 0x9014;
static const NSInteger kPinnedCloseTag = 0x9016;
static const NSInteger kPinnedListTag = 0x9017;
static const NSInteger kCallTitleTag = 0x9030;
static const NSInteger kCallSubtitleTag = 0x9031;

#pragma mark - controller


@implementation TGChatViewController (TGChatViewPinned)

#pragma mark - pinned message

/// A strip under the navigation bar, the way clients surface what is pinned.
- (void)loadPinnedMessage {
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] pinnedMessagesForChat:self.chatId thread:self.threadId completion:^(NSArray *messages){
		TGChatViewController *me = weakSelf;
		if (!me) return;
		if (messages.count > 0) {
			me.pinnedMessages = messages;
			if (me.pinnedIndex < 0 || me.pinnedIndex >= (NSInteger)messages.count)
				me.pinnedIndex = 0;
			[me updatePinnedBannerToCurrentIndex];
			return;
		}
		// The call below answers for the whole chat only.
		if (me.threadId) {
			me.pinnedMessages = nil;
			[me updatePinnedBannerToCurrentIndex];
			return;
		}
		[[TGMessageStore shared] pinnedMessageForChat:me.chatId completion:^(NSDictionary *m){
			TGChatViewController *me2 = weakSelf;
			if (!me2) return;
			if (![m isKindOfClass:NSDictionary.class] || ![m[@"id"] longLongValue]) {
				me2.pinnedMessages = nil;
				me2.pinnedMessageId = 0;
				[me2 hidePinnedBanner];
				return;
			}
			me2.pinnedMessages = @[m];
			me2.pinnedIndex = 0;
			[me2 updatePinnedBannerToCurrentIndex];
		}];
	}];
}

- (void)updatePinnedBannerToCurrentIndex {
	if (!self.pinnedMessages.count) {
		self.pinnedMessageId = 0;
		[self hidePinnedBanner];
		return;
	}
	if (self.pinnedIndex < 0 || self.pinnedIndex >= (NSInteger)self.pinnedMessages.count)
		self.pinnedIndex = 0;
	NSDictionary *m = self.pinnedMessages[(NSUInteger)self.pinnedIndex];
	self.pinnedMessageId = [m[@"id"] longLongValue];
	NSString *text = [m[@"text"] isKindOfClass:NSString.class] ? m[@"text"] : nil;
	if (!text.length && self.pinnedMessageId)
		text = TGDescribeMessageContent(m);
	if (!text.length) {
		[self hidePinnedBanner];
		return;
	}
	NSArray *entities = [m[@"entities"] isKindOfClass:NSArray.class] ? m[@"entities"] : nil;
	NSNumber *thumb = [m[@"photoId"] isKindOfClass:NSNumber.class] ? m[@"photoId"]
			: ([m[@"thumbFileId"] isKindOfClass:NSNumber.class] ? m[@"thumbFileId"] : nil);
	self.pinnedThumbnailFileId = thumb.longLongValue;
	[self showPinnedBanner:text entities:entities];
}

- (NSString *)pinnedBannerTitleText {
	NSUInteger total = self.pinnedMessages.count;
	if (total > 1) {
		NSInteger displayNum = (NSInteger)total - self.pinnedIndex;
		return [NSString stringWithFormat:@"%@ #%ld", TGLocalized(@"Pinned Message"), (long)displayNum];
	}
	return TGLocalized(@"Pinned Message");
}

- (void)rebuildPinnedStripeInView:(UIView *)container {
	for (UIView *sub in [container.subviews copy])
		[sub removeFromSuperview];
	TGTheme *theme = [TGTheme shared];
	CGFloat totalH = container.bounds.size.height;
	NSUInteger total = MAX((NSUInteger)1, self.pinnedMessages.count);
	NSUInteger segments = MIN(total, (NSUInteger)5);
	NSUInteger active = (total <= 5) ? (NSUInteger)self.pinnedIndex
			: (NSUInteger)floorf((CGFloat)self.pinnedIndex * (CGFloat)segments / (CGFloat)total);
	if (active >= segments) active = segments - 1;
	CGFloat gap = segments > 1 ? TGMetricPadTiny : 0.0f;
	CGFloat segH = MAX(TGMetricPadTiny, floorf((totalH - gap * (CGFloat)(segments - 1)) / (CGFloat)segments));
	for (NSUInteger i = 0; i < segments; i++) {
		UIView *seg = [[UIView alloc] initWithFrame:CGRectMake(0, (CGFloat)i * (segH + gap),
				container.bounds.size.width, segH)];
		seg.backgroundColor = (i == active) ? [theme accentColour] : [theme separatorColour];
		[container addSubview:seg];
	}
}

/// Takes the strip away and gives the list back the room it had. Reached
/// when the pinned message is unpinned from the message menu.
- (void)hidePinnedBanner {
	UIView *banner = self.pinnedBannerView;
	if (!banner)
		return;

	// A show bumps the tag, so even a hide that finishes late can tell that
	// a newer pin has taken the strip back over.
	NSInteger generation = banner.tag;
	[UIView animateWithDuration:TGAnimationDurationNormal animations:^{
		banner.alpha = TGAlphaTransparent;
		banner.transform = CGAffineTransformMakeTranslation(0, -kPinnedBanner);
	} completion:^(BOOL finished){
		// A show that overtook this hide keeps the banner and restores it;
		// only the hide that still owns it may take it down and give the
		// table its room back.
		if (self.pinnedBannerView != banner || banner.tag != generation)
			return;
		[banner removeFromSuperview];
		self.pinnedBannerView = nil;
		self.pinnedBannerHair = nil;

		UIEdgeInsets insets = self.table.contentInset;
		insets.top = MAX(0, insets.top - kPinnedBanner);
		self.table.contentInset = insets;
		self.table.scrollIndicatorInsets = insets;
	}];
}

- (void)pinnedCloseTapped {
	int64_t pinnedId = self.pinnedMessageId;
	if (pinnedId)
		[[TGMessageStore shared] unpinMessage:pinnedId inChat:self.chatId];
	self.pinnedMessageId = 0;
	[self hidePinnedBanner];
}

/// Every colour of the strip but the words' own: when it is built and when
/// the theme changes under an open chat.
- (void)paintPinnedBanner {
	TGTheme *theme = [TGTheme shared];
	UIView *banner = self.pinnedBannerView;
	banner.backgroundColor = [theme inputBarColour];
	self.pinnedBannerHair.backgroundColor = [theme separatorColour];
	[self rebuildPinnedStripeInView:[banner viewWithTag:kPinnedStripeTag]];
	((UIImageView *)[banner viewWithTag:kPinnedMarkTag]).image =
			[TGIcons glyphNamed:@"pin" colour:[theme accentColour] side:kPinnedGlyph];
	((UILabel *)[banner viewWithTag:kPinnedTitleTag]).textColor = [theme accentColour];
	((UILabel *)[banner viewWithTag:kPinnedBodyTag]).textColor = [theme primaryTextColour];
	[(UIButton *)[banner viewWithTag:kPinnedCloseTag] setImage:[TGIcons glyphNamed:@"close"
			colour:[theme secondaryTextColour] side:TGMetricMenuGlyph] forState:UIControlStateNormal];
	[(UIButton *)[banner viewWithTag:kPinnedListTag] setImage:[TGIcons glyphNamed:@"pin"
			colour:[theme secondaryTextColour] side:TGMetricMenuGlyph] forState:UIControlStateNormal];
}

- (void)showPinnedBanner:(NSString *)text {	[self showPinnedBanner:text entities:nil];
}

- (void)showPinnedBanner:(NSString *)text entities:(NSArray *)entities {
	// A second pin updates the strip in place: recreating it would blink the
	// whole banner and churn the table inset.
	if (self.pinnedBannerView) {
		self.pinnedBannerView.tag++;
		UILabel *titleLabel = (UILabel *)[self.pinnedBannerView viewWithTag:kPinnedTitleTag];
		if ([titleLabel isKindOfClass:UILabel.class])
			titleLabel.text = [self pinnedBannerTitleText];
		UIView *stripeBox = [self.pinnedBannerView viewWithTag:kPinnedStripeTag];
		if (stripeBox)
			[self rebuildPinnedStripeInView:stripeBox];
		UILabel *body = (UILabel *)[self.pinnedBannerView viewWithTag:kPinnedBodyTag];
		if ([body isKindOfClass:UILabel.class]) {
			BOOL textChanged = ![body.text isEqualToString:text];
			if (textChanged) {
				CATransition *fade = [CATransition animation];
				fade.type = kCATransitionFade;
				fade.duration = TGAnimationDurationFast;
				[body.layer addAnimation:fade forKey:@"pinnedTextFade"];
			}
			if (entities.count && text.length) {
				body.attributedText = TGAttributedMessageText(text, entities, body.font, body.textColor);
			} else {
				body.text = text;
			}
		}
		// This pin may have arrived while the strip was sliding away. A fresh
		// animation on the same two properties cancels that hide and puts the
		// strip back, even when the hide had not started yet.
		UIImageView *thumb = (UIImageView *)[self.pinnedBannerView viewWithTag:kPinnedThumbTag];
		if (thumb && self.pinnedThumbnailFileId){
			int64_t fileId = self.pinnedThumbnailFileId;
			__weak typeof(self) weakSelf = self;
			[[TGMessageStore shared] downloadFile:fileId completion:^(NSString *path){
				if (!path.length || !weakSelf.pinnedBannerView)
					return;
				UIImage *photo = [UIImage imageWithContentsOfFile:path];
				if (!photo)
					return;
				dispatch_async(dispatch_get_main_queue(), ^{
					UIImageView *view = (UIImageView *)[weakSelf.pinnedBannerView
							viewWithTag:kPinnedThumbTag];
					view.image = photo;
				});
			}];
		}
		[UIView animateWithDuration:TGAnimationDurationNormal animations:^{
			self.pinnedBannerView.alpha = TGAlphaOpaque;
			self.pinnedBannerView.transform = CGAffineTransformIdentity;
		}];
		return;
	}

	CGRect b = self.view.bounds;
	UIView *banner = [[UIView alloc] initWithFrame:CGRectMake(0,
			self.callBarView ? kPinnedBanner : TGMetricZero, b.size.width, kPinnedBanner)];
	banner.autoresizingMask = UIViewAutoresizingFlexibleWidth;

	UIView *stripe = [[UIView alloc] initWithFrame:CGRectMake(TGMetricPad,
			TGMetricPadSmall, kQuoteBarWidth, kPinnedBanner - TGMetricPadMedium)];
	stripe.tag = kPinnedStripeTag;
	stripe.backgroundColor = [UIColor clearColor];
	[banner addSubview:stripe];

	// The pin says what the strip is before the words are read. When the
	// message has a picture, the picture takes the mark's place, as official
	// shows a 36 pt thumbnail before the text.
	BOOL hasThumb = self.pinnedThumbnailFileId != 0;
	CGFloat textX = hasThumb ? TGMetricPadLarge + kPinnedThumbSide + TGMetricPad
							 : kPinnedTextX;
	if (hasThumb){
		UIImageView *thumb = [[UIImageView alloc] initWithFrame:CGRectMake(
				TGMetricPadLarge, TGCenteredOrigin(kPinnedBanner, kPinnedThumbSide),
				kPinnedThumbSide, kPinnedThumbSide)];
		thumb.tag = kPinnedThumbTag;
		thumb.contentMode = UIViewContentModeScaleAspectFill;
		thumb.clipsToBounds = YES;
		thumb.layer.cornerRadius = TGMetricCornerSmall;
		[banner addSubview:thumb];
		int64_t fileId = self.pinnedThumbnailFileId;
		__weak typeof(self) weakSelf = self;
		[[TGMessageStore shared] downloadFile:fileId completion:^(NSString *path){
			if (!path.length || !weakSelf.pinnedBannerView)
				return;
			UIImage *photo = [UIImage imageWithContentsOfFile:path];
			if (!photo)
				return;
			dispatch_async(dispatch_get_main_queue(), ^{
				UIImageView *view = (UIImageView *)[weakSelf.pinnedBannerView
						viewWithTag:kPinnedThumbTag];
				view.image = photo;
			});
		}];
	} else {
		UIImageView *pin = [[UIImageView alloc] initWithFrame:CGRectMake(
				TGMetricPadLarge, TGCenteredOrigin(kPinnedBanner, kPinnedGlyph),
				kPinnedGlyph, kPinnedGlyph)];
		pin.tag = kPinnedMarkTag;
		pin.contentMode = UIViewContentModeCenter;
		[banner addSubview:pin];
	}

	UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(textX, TGMetricPadSmall,
			b.size.width - textX - TGMetricPad, TGMetricLineBody)];
	label.tag = kPinnedTitleTag;
	label.text = [self pinnedBannerTitleText];
	label.font = TGFontBodyStrong();
	label.backgroundColor = [UIColor clearColor];
	[banner addSubview:label];

	UILabel *body = [[UILabel alloc] initWithFrame:CGRectMake(textX,
			TGMetricPadSmall + TGMetricLineBody,
			b.size.width - textX - TGMetricPad, TGMetricLineBody)];
	body.tag = kPinnedBodyTag;
	body.font = TGFontBody();
	body.backgroundColor = [UIColor clearColor];
	body.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[banner addSubview:body];

	// The X unpins, as the official strip's close control does.
	CGFloat closeSide = TGMetricButtonMediumH;
	CGFloat controlsWidth = TGDoubled(closeSide);
	UIButton *close = [UIButton buttonWithType:UIButtonTypeCustom];
	close.frame = CGRectMake(b.size.width - closeSide, TGCenteredOrigin(kPinnedBanner,
			closeSide), closeSide, closeSide);
	close.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
	close.tag = kPinnedCloseTag;
	[close addTarget:self action:@selector(pinnedCloseTapped)
			forControlEvents:UIControlEventTouchUpInside];
	[banner addSubview:close];

	UIButton *listBtn = [UIButton buttonWithType:UIButtonTypeCustom];
	listBtn.frame = CGRectMake(b.size.width - controlsWidth, TGCenteredOrigin(kPinnedBanner,
			closeSide), closeSide, closeSide);
	listBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
	listBtn.tag = kPinnedListTag;
	[listBtn addTarget:self action:@selector(openPinnedMessagesList)
			forControlEvents:UIControlEventTouchUpInside];
	[banner addSubview:listBtn];

	label.frame = CGRectMake(textX, TGMetricPadSmall,
			b.size.width - textX - controlsWidth - TGMetricPad, TGMetricLineBody);
	body.frame = CGRectMake(textX, TGMetricPadSmall + TGMetricLineBody,
			b.size.width - textX - controlsWidth - TGMetricPad, TGMetricLineBody);

	UIView *hair = [[UIView alloc] initWithFrame:CGRectMake(0,
			kPinnedBanner - TGMetricBorderWidth, b.size.width, TGMetricBorderWidth)];
	hair.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[banner addSubview:hair];

	// It starts under the bar and slides down into place; only transform and
	// alpha move, because the frame is the table's business.
	banner.alpha = TGAlphaTransparent;
	banner.transform = CGAffineTransformMakeTranslation(0, -kPinnedBanner);
	[self.view addSubview:banner];
	// Tapping the strip goes to what is pinned, which is the whole reason a
	// client shows it. It had no tap handler at all.
	banner.userInteractionEnabled = YES;
	[banner addGestureRecognizer:[[UITapGestureRecognizer alloc]
			initWithTarget:self action:@selector(pinnedBannerTapped)]];
	[banner addGestureRecognizer:[[UILongPressGestureRecognizer alloc]
			initWithTarget:self action:@selector(pinnedBannerHeld:)]];

	self.pinnedBannerView = banner;
	self.pinnedBannerHair = hair;
	[self paintPinnedBanner];
	if (entities.count && text.length)
		body.attributedText = TGAttributedMessageText(text, entities, body.font, body.textColor);
	else
		body.text = text;

	// Push the message list down so the banner does not cover the first row.
	UIEdgeInsets insets = self.table.contentInset;
	insets.top += kPinnedBanner;
	self.table.contentInset = insets;
	self.table.scrollIndicatorInsets = insets;

	[UIView animateWithDuration:TGAnimationDurationNormal animations:^{
		banner.alpha = TGAlphaOpaque;
		banner.transform = CGAffineTransformIdentity;
	}];
}


#pragma mark - video chat strip

/// Official's GroupCallNavigationAccessoryPanel: while the group has a call,
/// a strip under the bar says so and joins it, so the chat is the way in.
- (void)refreshCallBar {
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] chatRecordForChat:self.chatId completion:^(NSDictionary *chat){
		int32_t callId = [chat[@"video_chat"][@"group_call_id"] intValue];
		BOOL channel = [chat[@"type"][@"is_channel"] boolValue];
		if (callId <= 0){
			dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf showCallBar:nil callId:0]; });
			return;
		}
		[[TGCallStore shared] groupCall:callId completion:^(NSDictionary *call, NSString *error){
			NSDictionary *texts = call ? TGChatCallPanelTexts(call, channel) : nil;
			dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf showCallBar:texts callId:callId]; });
		}];
	}];
}

- (void)showCallBar:(NSDictionary *)texts callId:(int32_t)callId {
	self.callBarCallId = callId;
	if (!texts){
		if (!self.callBarView)
			return;
		[self.callBarView removeFromSuperview];
		self.callBarView = nil;
		[self layoutChrome];
		return;
	}
	if (!self.callBarView)
		[self buildCallBar];
	((UILabel *)[self.callBarView viewWithTag:kCallTitleTag]).text = texts[@"title"];
	((UILabel *)[self.callBarView viewWithTag:kCallSubtitleTag]).text = texts[@"subtitle"];
	[self layoutChrome];
}

- (void)rebuildCallBar {
	UIView *old = self.callBarView;
	if (!old)
		return;
	NSUInteger place = [self.view.subviews indexOfObject:old];
	[old removeFromSuperview];
	[self buildCallBar];
	for (NSNumber *tag in @[@(kCallTitleTag), @(kCallSubtitleTag)])
		((UILabel *)[self.callBarView viewWithTag:tag.integerValue]).text =
				((UILabel *)[old viewWithTag:tag.integerValue]).text;
	[self.view insertSubview:self.callBarView atIndex:place];
}

- (void)buildCallBar {
	TGTheme *theme = [TGTheme shared];
	CGFloat width = self.view.bounds.size.width;
	UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, kPinnedBanner)];
	bar.backgroundColor = [theme inputBarColour];
	bar.autoresizingMask = UIViewAutoresizingFlexibleWidth;

	// Join is a filled pill on the right, as official draws it.
	NSString *joinTitle = TGLocalized(@"Join");
	UIFont *joinFont = TGFontBodyStrong();
	CGFloat joinW = ceilf([joinTitle sizeWithFont:joinFont].width) + TGDoubled(TGMetricPadLarge);
	UIButton *join = [UIButton buttonWithType:UIButtonTypeCustom];
	join.frame = CGRectMake(width - TGMetricPad - joinW, TGCenteredOrigin(kPinnedBanner,
			TGMetricButtonSmallH), joinW, TGMetricButtonSmallH);
	join.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
	join.backgroundColor = [theme accentColour];
	join.layer.cornerRadius = TGCornerCapsule(TGMetricButtonSmallH);
	join.titleLabel.font = joinFont;
	[join setTitle:joinTitle forState:UIControlStateNormal];
	[join setTitleColor:[theme onAccentColour] forState:UIControlStateNormal];
	[join addTarget:self action:@selector(callBarTapped) forControlEvents:UIControlEventTouchUpInside];
	[bar addSubview:join];

	CGFloat textW = CGRectGetMinX(join.frame) - TGDoubled(TGMetricPad);
	UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(TGMetricPad, TGMetricPadSmall,
			textW, TGMetricLineBody)];
	title.tag = kCallTitleTag;
	title.font = TGFontBodyStrong();
	title.textColor = [theme primaryTextColour];
	title.backgroundColor = [UIColor clearColor];
	title.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[bar addSubview:title];

	UILabel *subtitle = [[UILabel alloc] initWithFrame:CGRectMake(TGMetricPad,
			TGMetricPadSmall + TGMetricLineBody, textW, TGMetricLineBody)];
	subtitle.tag = kCallSubtitleTag;
	subtitle.font = TGFontMeta();
	subtitle.textColor = [theme secondaryTextColour];
	subtitle.backgroundColor = [UIColor clearColor];
	subtitle.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[bar addSubview:subtitle];

	UIView *hair = [[UIView alloc] initWithFrame:CGRectMake(0, kPinnedBanner - TGMetricBorderWidth,
			width, TGMetricBorderWidth)];
	hair.backgroundColor = [theme separatorColour];
	hair.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[bar addSubview:hair];

	// The whole strip joins too: official's tap area is everything but the
	// avatars, and we draw no avatars.
	[bar addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self
			action:@selector(callBarTapped)]];
	[self.view addSubview:bar];
	self.callBarView = bar;
}

- (void)callBarTapped {
	if (self.callBarCallId > 0)
		[self openVideoChat:self.callBarCallId];
}

- (void)groupCallChangedForBar:(NSNotification *)note {
	if (self.callBarView && [note.userInfo[TGGroupCallIdKey] intValue] == self.callBarCallId)
		[self refreshCallBar];
}

@end
