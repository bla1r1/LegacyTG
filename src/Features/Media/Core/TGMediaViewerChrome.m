#import "TGMediaViewer.h"
#import "TGMediaPlayerView.h"
#import "TGMediaStore.h"
#import "TGDevice.h"
#import "TGSoftVideoPlayer.h"
#import "TGStickerStore.h"
#import "TGSnackbar.h"
#import "TGTheme.h"
#import "TGIcons.h"
#import "UIImage+WebP.h"
#import <CoreMedia/CoreMedia.h>
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import "TGStyle.h"
#import "TGAlertSheet.h"
#import "TGLocalization.h"
#import "TGDevShowcase.h"
#import "TGFileInfoViewController.h"
#import "TGForwardPicker.h"
#import "TGMessageLayout.h"
#import "TGMediaViewerInternal.h"
#import "TGUIFormat.h"
#import "TGMessageStore.h"
#import "TGBarItem.h"
#import "TGPresent.h"


// The chrome sits over the picture rather than beside it, which is what makes
// the picture the whole screen. Both strips fade out on a tap and come back on
// the next one, as theirs do.
static const NSInteger kZoomTag = 0x7001;
static const NSInteger kSpinnerOffset = 2;   // kZoomTag + 2 is a page's spinner
static const NSTimeInterval kSeekStep = 15.0;
/// Official's controls leave a playing video after this long.
static const NSTimeInterval kChromeStays = 3.5;

/// A view whose whole job is to keep the player layer filling it. A CALayer
/// does not autoresize, and this app rotates - the old movie view had its
/// frame set once too, and came out the wrong shape after a turn.


/// Pages come from chats, profiles and galleries; only a chat message says
/// whether it may leave, and only an explicit NO locks it.

// vim:ft=objc

@implementation TGMediaViewer (TGMediaViewerChrome)

#pragma mark - chrome

/// The viewer lives in a backdrop nobody lays out, so chrome and pages are
/// rebuilt from the window's present bounds whenever they change. The pages
/// keep their pictures - a rotated album does not download again.
- (void)relayoutViewer {
	if (!self.backdrop)
		return;
	CGRect bounds = self.window.bounds;
	self.backdrop.frame = bounds;
	self.pager.frame = bounds;
	self.pager.contentSize = CGSizeMake(bounds.size.width * self.items.count,
										bounds.size.height);
	self.pager.contentOffset = CGPointMake(bounds.size.width * self.index, 0);

	for (NSNumber *key in self.pages) {
		NSInteger i = key.integerValue;
		UIScrollView *zoom = self.pages[key];
		zoom.frame = CGRectMake(bounds.size.width * i, 0,
				bounds.size.width, bounds.size.height);
		zoom.zoomScale = TGMetricZoomMin;
		UIImageView *picture = [zoom viewWithTag:kZoomTag + 1];
		picture.frame = zoom.bounds;
		[zoom viewWithTag:kZoomTag + kSpinnerOffset].center =
				CGPointMake(TGHalf(zoom.bounds.size.width), TGHalf(zoom.bounds.size.height));
	}

	[self.topBar removeFromSuperview];
	[self.bottomBar removeFromSuperview];
	[self.counterLabel removeFromSuperview];
	[self.transport removeFromSuperview];
	self.thumbStrip = nil;
	self.thumbButtons = nil;
	[self buildChrome];
	[self buildThumbStrip];
	[self refreshChrome];
	[self showPlaying:[self moviePlaying]];
	[self setChromeAlpha:self.chromeHidden ? TGAlphaTransparent : TGAlphaOpaque];
}

- (void)buildChrome {
	CGRect bounds = self.backdrop.bounds;
	UIColor *plate = [[[TGTheme shared] mediaViewerBackdropColour] colorWithAlphaComponent:TGAlphaViewerPlate];

	UIApplication *app = [UIApplication sharedApplication];
	CGFloat statusRoom = app.statusBarHidden ? 0 : MIN(app.statusBarFrame.size.width,
			app.statusBarFrame.size.height);
	UIEdgeInsets safe = [TGPresent safeInsetsOfView:self.window];
	CGFloat top = MAX(statusRoom, safe.top);
	[self.statusPlate removeFromSuperview];
	self.statusPlate = nil;
	CGFloat width = bounds.size.width;
	if (top > 0){
		self.statusPlate = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, top)];
		self.statusPlate.backgroundColor = plate;
		[self.backdrop addSubview:self.statusPlate];
	}
	self.topBar = [[UIView alloc] initWithFrame:CGRectMake(0, top, width, TGMetricViewerTopBar)];
	[self.backdrop addSubview:self.topBar];
	if (!TGViewerIsGlossy())
		self.topBar.backgroundColor = plate;

	self.navigationBar = [[UINavigationBar alloc] initWithFrame:CGRectMake(safe.left, 0,
			width - safe.left - safe.right, TGMetricViewerTopBar)];
	self.navigationBar.barStyle = UIBarStyleBlackTranslucent;
	self.navigationBar.delegate = self;
	if (!TGViewerIsGlossy()){
		// The system's blur would be worked out again for every frame of a video.
		[self.navigationBar setBackgroundImage:[UIImage new] forBarMetrics:UIBarMetricsDefault];
		self.navigationBar.shadowImage = [UIImage new];
		self.navigationBar.tintColor = [[TGTheme shared] onMediaColour];
	}
	UINavigationItem *previous = [[UINavigationItem alloc] initWithTitle:TGLocalized(@"Back")];
	UINavigationItem *current = [[UINavigationItem alloc] initWithTitle:@""];
	current.titleView = [self titleViewOfWidth:width - TGDoubled(TGMetricViewerSideButton)];
	self.moreItem = [self itemWithGlyph:@"more" label:@"More" action:@selector(moreTapped)];
	current.rightBarButtonItem = self.moreItem;
	[self.navigationBar setItems:@[previous, current] animated:NO];
	[self.topBar addSubview:self.navigationBar];

	self.counterLabel = [self labelWithFont:TGFontCaption() alpha:TGAlphaOpaque];
	self.counterLabel.backgroundColor = plate;
	self.counterLabel.layer.cornerRadius = TGCornerCapsule(TGMetricLineRow);
	self.counterLabel.clipsToBounds = YES;
	[self.backdrop addSubview:self.counterLabel];

	self.bottomBar = [[UIView alloc] initWithFrame:CGRectMake(0,
			bounds.size.height - TGMetricViewerButtons, width, TGMetricViewerButtons)];
	[self.backdrop addSubview:self.bottomBar];
	self.bottomPlate = [[UIView alloc] initWithFrame:CGRectZero];
	self.bottomPlate.backgroundColor = plate;
	[self.bottomBar addSubview:self.bottomPlate];

	self.captionScroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
	self.captionScroll.indicatorStyle = UIScrollViewIndicatorStyleWhite;
	[self.bottomBar addSubview:self.captionScroll];
	self.captionLabel = [self labelWithFont:TGFontBody() alpha:TGAlphaOpaque];
	self.captionLabel.textAlignment = NSTextAlignmentLeft;
	self.captionLabel.numberOfLines = 0;
	[self.captionScroll addSubview:self.captionLabel];

	self.positionLabel = [self labelWithFont:TGFontCaption() alpha:TGAlphaOpaque];
	[self.bottomBar addSubview:self.positionLabel];
	self.timeLabel = [self labelWithFont:TGFontCaption() alpha:TGAlphaOpaque];
	[self.bottomBar addSubview:self.timeLabel];
	self.scrubber = [[UISlider alloc] initWithFrame:CGRectZero];
	[self styleScrubber];
	self.scrubber.accessibilityLabel = TGLocalized(@"Playback position");
	[self.scrubber addTarget:self action:@selector(scrubberMoved)
			forControlEvents:UIControlEventValueChanged];
	[self.bottomBar addSubview:self.scrubber];

	self.toolbar = [[UIToolbar alloc] initWithFrame:CGRectZero];
	self.toolbar.barStyle = UIBarStyleBlackTranslucent;
	if (!TGViewerIsGlossy()){
		[self.toolbar setBackgroundImage:[UIImage new] forToolbarPosition:UIToolbarPositionAny
							  barMetrics:UIBarMetricsDefault];
		[self.toolbar setShadowImage:[UIImage new] forToolbarPosition:UIToolbarPositionAny];
		self.toolbar.tintColor = [[TGTheme shared] onMediaColour];
	}
	[self.bottomBar addSubview:self.toolbar];

	[self buildTransport];
}

/// Name over date, centred by the bar. On iOS 6 the letters are cut into it.
- (UIView *)titleViewOfWidth:(CGFloat)width {
	UIView *title = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, TGMetricViewerTopBar)];
	CGFloat top = TGCenteredOrigin(TGMetricViewerTopBar, TGMetricLineRow + TGMetricLineCaption);
	self.nameLabel = [self labelWithFont:TGFontRowStrong() alpha:TGAlphaOpaque];
	self.nameLabel.frame = CGRectMake(0, top, width, TGMetricLineRow);
	self.nameLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[title addSubview:self.nameLabel];
	self.dateLabel = [self labelWithFont:TGFontCaption() alpha:TGAlphaSecondary];
	self.dateLabel.frame = CGRectMake(0, top + TGMetricLineRow, width, TGMetricLineCaption);
	self.dateLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[title addSubview:self.dateLabel];
	return title;
}

/// Our Back is the system's button, and it closes instead of popping.
- (BOOL)navigationBar:(UINavigationBar *)bar shouldPopItem:(UINavigationItem *)item {
	dispatch_async(dispatch_get_main_queue(), ^{ [self dismiss]; });
	return NO;
}

/// iOS 6: the recessed blue line and the metal knob. From 7: a thin white line.
- (void)styleScrubber {
	UIImage *knob, *filled, *rest;
	if (TGViewerIsGlossy()){
		knob = [TGTheme metalKnobOfDiameter:TGMetricViewerMetalKnob];
		filled = [TGTheme recessedTrackFilled:YES];
		rest = [TGTheme recessedTrackFilled:NO];
	} else {
		knob = [TGTheme mediaDiscOfDiameter:TGMetricViewerKnob alpha:TGAlphaOpaque];
		filled = [TGTheme mediaDiscOfDiameter:TGMetricViewerTrack alpha:TGAlphaOpaque];
		rest = [TGTheme mediaDiscOfDiameter:TGMetricViewerTrack alpha:TGAlphaDisabled];
	}
	[self.scrubber setThumbImage:knob forState:UIControlStateNormal];
	[self.scrubber setThumbImage:knob forState:UIControlStateHighlighted];
	[self.scrubber setMinimumTrackImage:filled forState:UIControlStateNormal];
	[self.scrubber setMaximumTrackImage:rest forState:UIControlStateNormal];
}

- (UIBarButtonItem *)itemWithGlyph:(NSString *)glyph label:(NSString *)label action:(SEL)action {
	return [TGBarItem itemWithImage:[TGIcons glyphNamed:glyph colour:[[TGTheme shared] onMediaColour]
												   side:TGMetricViewerIcon]
							  label:label target:self action:action];
}

/// Forward, the packs of the stickers on the picture, Delete - each in its own
/// place, so one that is missing does not move the others.
- (void)refreshToolbar {
	NSDictionary *item = [self currentItem];
	BOOL forwards = !TGViewerItemLocked(item) && self.chatId && [item[@"id"] longLongValue];
	UIBarButtonItem *(^gap)(void) = ^{
		return [TGBarItem itemWithView:[[UIView alloc] initWithFrame:
				CGRectMake(0, 0, TGMetricViewerIcon, TGMetricViewerIcon)]];
	};
	self.toolbar.items = @[
		forwards ? [self itemWithGlyph:@"forward" label:@"Forward" action:@selector(forwardCurrent)] : gap(),
		[TGBarItem flexibleSpace],
		[item[@"hasStickers"] boolValue]
				? [self itemWithGlyph:@"sticker" label:@"Stickers" action:@selector(stickersTapped)] : gap(),
		[TGBarItem flexibleSpace],
		[self canDeleteCurrent]
				? [self itemWithGlyph:@"delete" label:@"Delete" action:@selector(deleteCurrentFromDevice)] : gap(),
	];
}

- (UIButton *)buttonWithGlyph:(NSString *)glyph label:(NSString *)label action:(SEL)action {
	UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
	[button setImage:[TGIcons glyphNamed:glyph colour:[[TGTheme shared] onMediaColour]
									side:TGMetricViewerIcon] forState:UIControlStateNormal];
	button.accessibilityLabel = TGLocalized(label);
	[button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
	return button;
}

- (UILabel *)labelWithFont:(UIFont *)font alpha:(CGFloat)alpha {
	UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
	label.font = font;
	label.textAlignment = NSTextAlignmentCenter;
	label.textColor = [[[TGTheme shared] onMediaColour] colorWithAlphaComponent:alpha];
	label.backgroundColor = [UIColor clearColor];
	label.lineBreakMode = NSLineBreakByTruncatingTail;
	if (TGViewerIsGlossy()){
		label.shadowColor = [[TGTheme shared] navBarTextShadowColour];
		label.shadowOffset = TGMetricShadowOffsetNav;
	}
	return label;
}

- (void)buildTransport {
	CGFloat width = TGMetricViewerPlay + TGDoubled(TGMetricViewerSeek + TGMetricViewerSeekGap);
	self.transport = [[UIView alloc] initWithFrame:CGRectMake(
			TGCenteredOrigin(self.backdrop.bounds.size.width, width),
			TGCenteredOrigin(self.backdrop.bounds.size.height, TGMetricViewerPlay),
			width, TGMetricViewerPlay)];
	[self.backdrop addSubview:self.transport];

	self.playButton = [self buttonWithGlyph:@"play" label:@"Play" action:@selector(toggleMovie)];
	self.backButton = [self buttonWithGlyph:@"back15" label:@"Back 15 Seconds" action:@selector(seekBack)];
	self.aheadButton = [self buttonWithGlyph:@"forward15" label:@"Forward 15 Seconds" action:@selector(seekAhead)];
	NSArray *buttons = @[self.backButton, self.playButton, self.aheadButton];
	CGFloat x = 0;
	for (UIButton *button in buttons){
		CGFloat side = button == self.playButton ? TGMetricViewerPlay : TGMetricViewerSeek;
		button.frame = CGRectMake(x, TGCenteredOrigin(TGMetricViewerPlay, side), side, side);
		button.backgroundColor = [[TGTheme shared] mediaOverlayColour];
		button.layer.cornerRadius = TGCornerCapsule(side);
		if (TGViewerIsGlossy()){      // the ringed disc of iOS 6's Photos and Videos
			button.layer.borderWidth = TGMetricBorderThick;
			button.layer.borderColor = [[TGTheme shared] onMediaColour].CGColor;
		}
		[self.transport addSubview:button];
		if (button != self.playButton){
			[button setImage:[TGIcons glyphNamed:button == self.backButton ? @"back15" : @"forward15"
										  colour:[[TGTheme shared] onMediaColour] side:TGMetricViewerSeek]
					forState:UIControlStateNormal];
			UILabel *step = [self labelWithFont:TGFontMicroStrong() alpha:TGAlphaOpaque];
			step.text = @"15";
			step.frame = CGRectOffset(button.bounds, 0, TGMetricHairline);
			[button addSubview:step];
		}
		x += side + TGMetricViewerSeekGap;
	}
	[self showPlaying:NO];
}

- (void)seekBack { [self seekBy:-kSeekStep]; }
- (void)seekAhead { [self seekBy:kSeekStep]; }

- (void)stickersTapped {
	[self showStickerPacksOfFile:[self currentFileId].integerValue];
}

/// Every place that starts or stops the movie ends here: the button's picture,
/// and the controls that leave a playing video by themselves.
- (void)showPlaying:(BOOL)playing {
	self.shownPlaying = playing;
	[self.playButton setImage:[TGIcons glyphNamed:playing ? @"pause" : @"play"
										   colour:[[TGTheme shared] onMediaColour]
											 side:TGMetricViewerSeek]
					 forState:UIControlStateNormal];
	self.playButton.accessibilityLabel = TGLocalized(playing ? @"Pause" : @"Play");
	[self refreshTransport];
	// The cancel may drop the last retain on a closed viewer; the rest of
	// this method still messages self (see TGPerformLater.h).
	__attribute__((objc_precise_lifetime)) id keep = self;
	(void)keep;
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideChromeWhilePlaying)
											   object:nil];
	if (playing)
		[self performSelector:@selector(hideChromeWhilePlaying) withObject:nil afterDelay:kChromeStays];
	else if (self.chromeHidden && self.moviePage != NSNotFound && !self.movieLoops)
		[self showChromeHidden:NO];
}

- (void)hideChromeWhilePlaying {
	if (self.scrubber.tracking)
		[self performSelector:_cmd withObject:nil afterDelay:kChromeStays];
	else if ([self moviePlaying] && !self.movieLoops && !self.dragging)
		[self showChromeHidden:YES];
}

/// A picture has no transport, a GIF only plays, and a video that is still
/// coming shows its spinner in the button's place.
- (void)refreshTransport {
	NSString *kind = [self currentItem][@"kind"];
	BOOL video = [kind isEqualToString:@"messageVideo"];
	BOOL gif = [kind isEqualToString:@"messageAnimation"];
	BOOL started = self.moviePage == self.index;
	self.transport.hidden = (!video && !(gif && !started)) ||
			[self.loading countForObject:@(self.index)] > 0;
	self.backButton.hidden = self.aheadButton.hidden = !started || !video;
}

- (void)buildThumbStrip {
	if (!self.isAlbum || self.items.count <= 1)
		return;
	self.thumbStrip = [[UIScrollView alloc] initWithFrame:CGRectZero];
	self.thumbStrip.showsHorizontalScrollIndicator = NO;
	self.thumbButtons = [NSMutableArray arrayWithCapacity:self.items.count];
	for (NSUInteger i = 0; i < self.items.count; i++) {
		UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
		btn.tag = (NSInteger)i;
		btn.clipsToBounds = YES;
		btn.imageView.contentMode = UIViewContentModeScaleAspectFill;
		// A button draws its image at its own size in the middle unless both
		// alignments fill.
		btn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentFill;
		btn.contentVerticalAlignment = UIControlContentVerticalAlignmentFill;
		btn.adjustsImageWhenHighlighted = NO;
		[btn addTarget:self action:@selector(thumbTapped:) forControlEvents:UIControlEventTouchUpInside];
		[self.thumbStrip addSubview:btn];
		[self.thumbButtons addObject:btn];
		[self fetchThumbnailForIndex:i into:btn];
	}
	[self.bottomBar addSubview:self.thumbStrip];
}

- (void)fetchThumbnailForIndex:(NSUInteger)idx into:(UIButton *)btn {
	NSDictionary *item = self.items[idx];
	NSNumber *fileId = item[@"photoId"] ?: (item[@"thumbId"] ?: item[@"docId"]);
	if (![fileId isKindOfClass:NSNumber.class])
		return;

#if TG_DEV
	if (fileId.longLongValue < 0) {
		UIImage *fixture = [TGDevShowcase imageForPhotoId:fileId.longLongValue];
		if (fixture) {
			[btn setImage:fixture forState:UIControlStateNormal];
			return;
		}
	}
#endif

	__weak typeof(self) weakSelf = self;
	__weak UIButton *weakBtn = btn;
	[[TGMediaStore shared] downloadFile:fileId.integerValue priority:TGDownloadPriorityOnScreen completion:^(NSString *path){
		if (!path.length) return;
		dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
			UIImage *img = [UIImage imageWithContentsOfFile:path];
			if (!img && [path.pathExtension.lowercaseString isEqualToString:@"webp"])
				img = [UIImage convertFromWebP:path compressedData:nil error:nil];
			if (!img) return;
			dispatch_async(dispatch_get_main_queue(), ^{
				if (weakBtn.tag == (NSInteger)idx) {
					[weakBtn setImage:img forState:UIControlStateNormal];
				}
			});
		});
	}];
}

/// Official's strip: narrow slices with the open one widened and in the middle.
- (void)updateThumbStripSelection:(BOOL)animated {
	if (!self.thumbButtons.count)
		return;
	CGFloat width = self.backdrop.bounds.size.width;
	void (^place)(void) = ^{
		CGFloat x = TGHalf(width - TGMetricViewerThumbOpenW), open = 0;
		for (UIButton *btn in self.thumbButtons) {
			BOOL selected = btn.tag == self.index;
			CGFloat w = selected ? TGMetricViewerThumbOpenW : TGMetricViewerThumbW;
			btn.frame = CGRectMake(x, 0, w, TGMetricViewerThumbH);
			if (selected)
				open = x - TGHalf(width - TGMetricViewerThumbOpenW);
			x += w + TGMetricViewerThumbGap;
		}
		self.thumbStrip.contentSize = CGSizeMake(x - TGMetricViewerThumbGap +
				TGHalf(width - TGMetricViewerThumbOpenW), TGMetricViewerThumbH);
		self.thumbStrip.contentOffset = CGPointMake(open, 0);
	};
	if (animated)
		[UIView animateWithDuration:TGAnimationDurationFast animations:place];
	else
		place();
}

- (void)thumbTapped:(UIButton *)btn {
	[self gotoPage:btn.tag animated:YES];
}

/// One page-change path for the thumb strip, the tap zones and a programmatic
/// move. Leaving a video's page stops it first, which is what keeps a movie
/// from playing behind a picture two pages away.
- (void)gotoPage:(NSInteger)idx animated:(BOOL)animated {
	if (idx < 0 || idx >= (NSInteger)self.items.count || idx == self.index)
		return;
	if (self.moviePage != NSNotFound && idx != self.moviePage)
		[self stopMovie];

	self.index = idx;
	[self.pager setContentOffset:CGPointMake(self.pager.bounds.size.width * idx, 0)
						animated:animated];
	[self loadPagesAround:idx];
	if (animated)
		[self fadeChromeText];
	[self refreshChrome];
}

/// The counter and the date change while the pages are still sliding, so the
/// new text dissolves in rather than snapping. A CATransition is done by the
/// render server and costs the main thread nothing after the call.
- (void)fadeChromeText {
	for (UILabel *label in @[self.nameLabel ?: [NSNull null],
							 self.counterLabel ?: [NSNull null],
							 self.dateLabel ?: [NSNull null],
							 self.captionLabel ?: [NSNull null]]){
		if (![label isKindOfClass:UILabel.class])
			continue;
		CATransition *fade = [CATransition animation];
		fade.type = kCATransitionFade;
		fade.duration = TGAnimationDurationFast;
		[label.layer addAnimation:fade forKey:@"tg.text"];
	}
}

/// Telegram's viewer splits the picture into three: the left third goes back,
/// the right third goes on, and the middle shows or hides the chrome. A tap
/// on a control never reaches here - the delegate below refuses it.
- (void)tapAt:(UITapGestureRecognizer *)tap {
	BOOL tapNext = [[NSUserDefaults standardUserDefaults] objectForKey:@"TGMediaTapNext"]
			? [[NSUserDefaults standardUserDefaults] boolForKey:@"TGMediaTapNext"] : YES;
	if (!tapNext || self.items.count < 2){
		[self toggleChrome];
		return;
	}
	CGPoint where = [tap locationInView:self.backdrop];
	CGFloat width = self.backdrop.bounds.size.width;
	if (where.x < width / 3.0f){
		if (self.index > 0)
			[self gotoPage:self.index - 1 animated:YES];
		return;
	}
	if (where.x > width - width / 3.0f){
		if (self.index < (NSInteger)self.items.count - 1)
			[self gotoPage:self.index + 1 animated:YES];
		return;
	}
	[self toggleChrome];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture
		shouldReceiveTouch:(UITouch *)touch {
	// A tap, a hold or a drag that starts on a button belongs to the button.
	// So does one on a bar: iOS 6's Back is not a control.
	UIView *view = touch.view;
	if ([view isDescendantOfView:self.topBar] || [view isDescendantOfView:self.bottomBar])
		return NO;
	while (view && view != self.backdrop){
		if ([view isKindOfClass:UIControl.class])
			return NO;
		view = view.superview;
	}
	return YES;
}

- (void)toggleChrome {
	[self showChromeHidden:!self.chromeHidden];
	// Called back over a playing video, the controls leave by themselves again.
	if (!self.chromeHidden && [self moviePlaying])
		[self showPlaying:YES];
}

- (void)setChromeAlpha:(CGFloat)alpha {
	self.topBar.alpha = alpha;
	self.bottomBar.alpha = alpha;
	self.counterLabel.alpha = alpha;
	self.transport.alpha = alpha;
	self.statusPlate.alpha = alpha;
}

- (void)showChromeHidden:(BOOL)hidden {
	self.chromeHidden = hidden;
	[UIView animateWithDuration:TGAnimationDurationNormal animations:^{
		[self setChromeAlpha:hidden ? TGAlphaTransparent : TGAlphaOpaque];
	}];
}

- (void)refreshChrome {
	NSDictionary *item = self.items[self.index];

	// A channel's post has no person behind it: the chat's own name then.
	NSString *name = [[TGMediaStore shared] nameForUserId:[item[@"senderId"] longLongValue]];
	if (!name.length)
		name = item[@"name"];      // the site, for a page of the in-app browser
	if (!name.length && self.chatId)
		name = [[TGMessageStore shared] titleForChat:self.chatId];
	double date = [item[@"date"] doubleValue];
	self.nameLabel.text = name;
	self.dateLabel.text = date > 0 ? TGAppDate(date, NSDateFormatterMediumStyle,
			NSDateFormatterShortStyle) : nil;

	self.counterLabel.hidden = self.items.count < 2;
	self.counterLabel.text = TGLocalizedFormat(@"%1$@ of %2$@",
			@(self.index + 1), @(self.items.count));
	CGFloat tag = [self.counterLabel sizeThatFits:CGSizeZero].width + TGDoubled(TGMetricPad);
	self.counterLabel.frame = CGRectMake(TGCenteredOrigin(self.backdrop.bounds.size.width, tag),
			CGRectGetMaxY(self.topBar.frame) + TGMetricPad, tag, TGMetricLineRow);

	NSString *text = [item[@"text"] isKindOfClass:NSString.class] ? item[@"text"] : @"";
	NSArray *entities = [item[@"entities"] isKindOfClass:NSArray.class] ? item[@"entities"] : nil;
	if (entities.count && text.length)
		self.captionLabel.attributedText = TGAttributedMessageText(text, entities,
				self.captionLabel.font, self.captionLabel.textColor);
	else
		self.captionLabel.text = text;

	[self askDelete];
	[self refreshToolbar];
	[self layoutBottomBar];
	[self refreshTransport];
}

/// The trash is there only for a message this account may delete; TDLib is
/// asked once per message.
- (void)askDelete {
	NSNumber *messageId = [self currentItem][@"id"];
	if (!self.deletable)
		self.deletable = [NSMutableDictionary dictionary];
	if (![messageId isKindOfClass:NSNumber.class] || messageId.longLongValue <= 0 ||
			!self.chatId || self.deletable[messageId])
		return;
	self.deletable[messageId] = @NO;
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] messagePropertiesForChat:self.chatId messageId:messageId.longLongValue
										   completion:^(NSDictionary *properties){
		TGMediaViewer *me = weakSelf;
		me.deletable[messageId] = @([properties[@"can_be_deleted_for_all_users"] boolValue] ||
				[properties[@"can_be_deleted_only_for_self"] boolValue]);
		if ([[me currentItem][@"id"] isEqual:messageId])
			[me refreshToolbar];
	}];
}

- (BOOL)canDeleteCurrent {
	if ([self currentItem][@"profilePhotoId"])
		return YES;
	NSNumber *messageId = [self currentItem][@"id"];
	return [messageId isKindOfClass:NSNumber.class] && [self.deletable[messageId] boolValue];
}

/// One plate from the bottom edge up: buttons, the album's strip, a video's
/// scrubber, the caption. What the page has not got takes no room.
- (void)layoutBottomBar {
	CGRect bounds = self.backdrop.bounds;
	CGFloat width = bounds.size.width, y = 0;

	UIEdgeInsets sides = [TGPresent safeInsetsOfView:self.window];
	CGFloat edge = MAX(sides.left, sides.right);
	CGFloat textWidth = width - TGDoubled(TGMetricPadLarge + edge);
	CGFloat textHeight = [self.captionLabel.text length]
			? ceil([self.captionLabel sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)].height) : 0;
	self.captionScroll.hidden = textHeight <= 0;
	if (textHeight > 0){
		CGFloat shown = MIN(textHeight, TGMetricViewerCaptionMax);
		self.captionLabel.frame = CGRectMake(TGMetricPadLarge + edge, 0, textWidth, textHeight);
		self.captionScroll.frame = CGRectMake(0, TGMetricPad, width, shown);
		self.captionScroll.contentSize = CGSizeMake(width, textHeight);
		self.captionScroll.contentOffset = CGPointZero;
		self.captionScroll.scrollEnabled = textHeight > shown;
		y = TGMetricPad + shown + TGMetricPadSmall;
	}

	BOOL video = [[self currentItem][@"kind"] isEqualToString:@"messageVideo"];
	self.scrubber.hidden = self.positionLabel.hidden = self.timeLabel.hidden = !video;
	if (video){
		self.positionLabel.frame = CGRectMake(TGMetricPadSmall + edge, y, TGMetricViewerClock, TGMetricViewerScrubber);
		self.timeLabel.frame = CGRectMake(width - TGMetricPadSmall - edge - TGMetricViewerClock, y,
				TGMetricViewerClock, TGMetricViewerScrubber);
		CGFloat left = CGRectGetMaxX(self.positionLabel.frame) + TGMetricPadSmall;
		self.scrubber.frame = CGRectMake(left, y, width - TGDoubled(left), TGMetricViewerScrubber);
		if (self.moviePage != self.index){
			self.positionLabel.text = TGUIFormatCallDuration(0);
			self.timeLabel.text = [@"-" stringByAppendingString:
					TGUIFormatCallDuration([[self currentItem][@"duration"] doubleValue])];
		}
		y += TGMetricViewerScrubber;
	}

	if (self.thumbStrip){
		y += TGMetricPadSmall;
		self.thumbStrip.frame = CGRectMake(0, y, width, TGMetricViewerThumbH);
		y += TGMetricViewerThumbH + TGMetricPadSmall;
		[self updateThumbStripSelection:NO];
	}

	// The gloss is the toolbar's own; a flat one has the plate behind it, down
	// to the edge under the home bar.
	UIEdgeInsets safe = [TGPresent safeInsetsOfView:self.window];
	CGFloat height = y + TGMetricViewerButtons + safe.bottom;
	self.toolbar.frame = CGRectMake(safe.left, y, width - safe.left - safe.right, TGMetricViewerButtons);
	self.bottomPlate.frame = CGRectMake(0, 0, width, TGViewerIsGlossy() ? y : height);
	self.bottomBar.frame = CGRectMake(0, bounds.size.height - height, width, height);
}

@end
