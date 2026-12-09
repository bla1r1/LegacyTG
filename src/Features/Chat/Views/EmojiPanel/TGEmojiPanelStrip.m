#import "TGEmojiPanel.h"
#import "TGLocalization.h"
#import "TGEmojiData.h"
#import "TGCapabilities.h"
#import "TGTheme.h"
#import "TGIcons.h"
#import "TGPopupMenu.h"
#import "TGStickerStore.h"
#import "TGMessageStore.h"
#import "UIImage+WebP.h"
#import <QuartzCore/QuartzCore.h>
#import "TGStyle.h"
#import "TGMessageLayout.h"
#import "TGAlertSheet.h"
#import "TGLottieView.h"
#import "TGCustomEmojiStore.h"
#import <objc/runtime.h>
#import "TGEmojiPanelInternal.h"


/// The first character a title can show for a set with no cover: a whole
/// composed character, never half a surrogate pair, and never one no font has.
static const CGFloat kStripHeight = TGMetricEmojiStripHeight;   // categories / sets along the top




@implementation TGEmojiPanel (TGEmojiPanelStrip)

#pragma mark - strip

/// The emoji tab's sections are the standard groups, as official's
/// staticEmojiMapping; Telegram's emotion categories belong to its search bar.
- (NSArray *)emojiCategories {
	return TGEmojiCategories();
}

/// The strip entries for the current tab: each is @{"title" or "emoji" or
/// "thumbId"}. Emoji: Recent, the search, then the categories. Stickers:
/// Recent, Favourites, then each installed set. GIFs: Saved and Search.
- (NSArray *)stripEntries {
	switch (self.tab){
		case TGEmojiPanelTabEmoji: {
			NSMutableArray *out = [NSMutableArray arrayWithObjects:
					@{@"glyph" : @"recent"}, @{@"glyph" : @"search"}, nil];
			for (NSDictionary *category in [self emojiCategories])
				[out addObject:@{@"emoji" : category[@"icon"] ?: @""}];
			// Each emoji pack by its first emoji's picture, after the categories.
			for (NSDictionary *pack in [self customEmojiPacks]){
				NSDictionary *first = [pack[@"emojis"] firstObject];
				[out addObject:@{@"customEmojiId" : first[@"customEmojiId"] ?: @0,
								 @"emoji" : first[@"emoji"] ?: @""}];
			}
			return out;
		}
		case TGEmojiPanelTabStickers: {
			// The magnifier first, as their panel has it: the sets that
			// follow are an index into one feed, and a search replaces it.
			NSMutableArray *out = [NSMutableArray arrayWithObjects:
					@{@"glyph" : @"search"}, @{@"glyph" : @"star"},
					@{@"glyph" : @"recent"}, nil];
			for (NSDictionary *set in self.stickerSets){
				NSDictionary *cover = set[@"cover"];
				NSMutableDictionary *entry = [NSMutableDictionary dictionary];
				entry[@"emoji"] = [cover[@"emoji"] length] ? cover[@"emoji"]
						: TGFirstDrawableCharacter(set[@"title"]);
				if ([cover[@"thumbId"] integerValue] > 0)
					entry[@"thumbId"] = cover[@"thumbId"];
				[out addObject:entry];
			}
			return out;
		}
		case TGEmojiPanelTabGIFs:
			return @[@{@"title" : TGLocalized(@"Saved")}, @{@"title" : TGLocalized(@"Search")}];
	}
	return @[];
}

- (void)reloadStrip {
	for (UIView *view in [self.strip.subviews copy])
		[view removeFromSuperview];

	TGTheme *theme = [TGTheme shared];
	NSArray *entries = [self stripEntries];
	CGFloat x = 4;
	for (NSUInteger i = 0; i < entries.count; i++){
		NSDictionary *entry = entries[i];
		UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
		CGFloat width = entry[@"title"] ? 80 : 38;
		button.frame = CGRectMake(x, TGMetricBubbleRowInset, width,
				kStripHeight - TGDoubled(TGMetricBubbleRowInset));
		button.tag = (NSInteger)i;
		button.layer.cornerRadius = TGMetricCornerMedium;
		button.backgroundColor = (NSInteger)i == self.stripIndex
				? [theme actionTileBackgroundColour] : [UIColor clearColor];
		if (entry[@"title"]){
			button.titleLabel.font = TGFontSubhead();
			[button setTitle:entry[@"title"] forState:UIControlStateNormal];
			[button setTitleColor:(NSInteger)i == self.stripIndex ? [theme accentColour]
																 : [theme secondaryTextColour]
						 forState:UIControlStateNormal];
		} else if ([entry[@"customEmojiId"] longLongValue] > 0){
			UIImage *picture = [[TGCustomEmojiStore shared] imageForId:[entry[@"customEmojiId"] longLongValue]
					side:TGDoubled(TGFontEmojiSmall().pointSize)];
			button.imageView.contentMode = UIViewContentModeScaleAspectFit;
			button.imageEdgeInsets = UIEdgeInsetsMake(TGMetricPadSmall, TGMetricPadSmall, TGMetricPadSmall, TGMetricPadSmall);
			if (picture)
				[button setImage:picture forState:UIControlStateNormal];
		} else if (entry[@"glyph"]){
			// Recent and Favourites are drawn, not set as emoji: iOS 7 has no
			// colour glyph for some of these on every device.
			[button setImage:[TGIcons glyphNamed:entry[@"glyph"]
										  colour:((NSInteger)i == self.stripIndex
												  ? [theme accentColour] : [theme secondaryTextColour])
											side:TGMetricMenuGlyph]
					forState:UIControlStateNormal];
		} else if (!entry[@"thumbId"] || self.tab == TGEmojiPanelTabEmoji){
			// A set with a cover waits for it blank, for the same reason the
			// sticker cells do; the emoji tab's category icons are all drawable.
			// A picture, as the grid's cells: iOS 7's own face has none for
			// the newer category emoji and drew a boxed alien.
			UIImage *picture = [TGIcons emojiGlyph:entry[@"emoji"]
					side:TGDoubled(TGFontEmojiSmall().pointSize)];
			if (picture){
				button.imageView.contentMode = UIViewContentModeCenter;
				[button setImage:picture forState:UIControlStateNormal];
			} else {
				button.titleLabel.font = TGFontEmojiSmall();
				[button setTitle:entry[@"emoji"] forState:UIControlStateNormal];
			}
		}
		[button addTarget:self action:@selector(stripTapped:) forControlEvents:UIControlEventTouchUpInside];
		// A set can be picked up and put elsewhere: held, it follows the
		// finger, and a drop right of its neighbours is the new installed
		// order. Favourites, recents, the magnifier stay put - they are
		// panels of the strip, not part of the installed order.
		if (self.tab == TGEmojiPanelTabStickers && (NSInteger)i >= 3){
			UILongPressGestureRecognizer *drag = [[UILongPressGestureRecognizer alloc]
					initWithTarget:self action:@selector(stickerSetDragged:)];
			drag.minimumPressDuration = 0.45;
			[button addGestureRecognizer:drag];
		}
		[self.strip addSubview:button];

		NSNumber *thumbId = entry[@"thumbId"];
		if (thumbId)
			[self loadImageForFile:thumbId.integerValue into:button generation:NSNotFound];
		x += width + 2;
	}
	self.strip.contentSize = CGSizeMake(x + TGMetricPadSmall, kStripHeight);
}

#if TG_DEV
- (void)tapStripEntry:(NSInteger)index {
	NSInteger count = (NSInteger)[self stripEntries].count;
	if (index < 0)
		index += count;
	for (UIView *view in self.strip.subviews)
		if ([view isKindOfClass:UIButton.class] && view.tag == index)
			[self stripTapped:(UIButton *)view];
}
#endif

/// Pack icons whose picture arrived after the strip was drawn.
- (void)fillStripPictures {
	NSArray *entries = [self stripEntries];
	for (UIView *view in self.strip.subviews){
		if (![view isKindOfClass:UIButton.class] || view.tag >= (NSInteger)entries.count)
			continue;
		UIButton *button = (UIButton *)view;
		long long emojiId = [entries[(NSUInteger)button.tag][@"customEmojiId"] longLongValue];
		if (emojiId <= 0 || [button imageForState:UIControlStateNormal])
			continue;
		UIImage *picture = [[TGCustomEmojiStore shared] imageForId:emojiId
				side:TGDoubled(TGFontEmojiSmall().pointSize)];
		if (picture)
			[button setImage:picture forState:UIControlStateNormal];
	}
}

- (void)stripTapped:(UIButton *)button {
	if (self.tab == TGEmojiPanelTabGIFs && button.tag == 1){
		[self askForGifSearch];
		return;
	}
	if (self.tab == TGEmojiPanelTabStickers && button.tag == 0){
		[self askForStickerSearch];
		return;
	}
	if (self.tab == TGEmojiPanelTabEmoji && button.tag == 1){
		[self askForEmojiSearch];
		return;
	}
	if (self.tab == TGEmojiPanelTabEmoji && button.tag != 1)
		self.emojiQuery = nil;   // a category leaves the search behind
	if (self.tab == TGEmojiPanelTabStickers && button.tag != 0)
		self.stickerQuery = nil; // tapping a set leaves sticker search behind
	if (self.tab == TGEmojiPanelTabGIFs)
		self.gifQuery = nil;   // "Saved"

	// Stickers, emoji and custom emoji are feeds: the strip moves within them rather than swapping
	// what the grid holds. A set still loading has no section yet.
	if ((self.tab == TGEmojiPanelTabEmoji || self.tab == TGEmojiPanelTabStickers) && self.sections.count){
		for (NSDictionary *section in self.sections){
			if ([section[@"strip"] integerValue] != button.tag)
				continue;
			CGFloat limit = MAX(0, self.grid.contentSize.height - self.grid.bounds.size.height);
			self.syncingStrip = YES;
			[self.grid setContentOffset:
					CGPointMake(0, MIN([section[@"headerY"] floatValue], limit)) animated:YES];
			self.syncingStrip = NO;
			self.stripIndex = button.tag;
			[self updateStripHighlight];
			return;
		}
		return;
	}

	self.stripIndex = button.tag;
	[self updateStripHighlight];
	[self loadItemsForStripIndex:button.tag];
}

/// A held set pill follows the finger along the strip; where it drops is
/// its slot in the installed order. The strip's own scrolling is pinned
/// shut while the pill is up, one finger cannot steer a pill and pan a
/// scrollview at once - the same school of geometry the folder strip's
/// drag learned the hard way.
- (void)stickerSetDragged:(UILongPressGestureRecognizer *)gesture {
	UIButton *pill = (UIButton *)gesture.view;
	UIScrollView *strip = (UIScrollView *)pill.superview;
	if (![strip isKindOfClass:UIScrollView.class] ||
			self.tab != TGEmojiPanelTabStickers || pill.tag < 3)
		return;

	if (gesture.state == UIGestureRecognizerStateBegan){
		CGPoint here = [gesture locationInView:pill];
		self.stickerDragOffset = here.x - TGHalf(pill.bounds.size.width);
		self.stickerDragFrame = pill.frame;
		self.strip.scrollEnabled = NO;
		pill.transform = CGAffineTransformMakeScale(TGTransformScalePillActive, TGTransformScalePillActive);
		pill.alpha = TGAlphaPillInactive;
	}
	else if (gesture.state == UIGestureRecognizerStateChanged){
		CGPoint here = [gesture locationInView:strip];
		// Content coordinates, the strip's own currency: the frame lives
		// in them and the finger's press point rides along.
		CGFloat x = here.x - strip.contentOffset.x - self.stickerDragOffset;
		CGFloat first = TGMetricPadSmall, last = strip.contentSize.width
				- self.stickerDragFrame.size.width - TGMetricPadSmall;
		if (x < first) x = first;
		if (x > last)  x = last;
		pill.frame = CGRectMake(x, self.stickerDragFrame.origin.y,
				self.stickerDragFrame.size.width,
				self.stickerDragFrame.size.height);
	}
	else if (gesture.state == UIGestureRecognizerStateEnded ||
			 gesture.state == UIGestureRecognizerStateCancelled){
		strip.scrollEnabled = YES;
		pill.transform = CGAffineTransformIdentity;
		pill.alpha = TGAlphaOpaque;

		NSInteger from = pill.tag - 3;
		NSArray *sets = self.stickerSets;
		if (gesture.state == UIGestureRecognizerStateCancelled ||
				from < 0 || from >= (NSInteger)sets.count)
			return;   // reloadStrip puts the pill back where the data says

		// The slot is what the pill's centre cleared on the way over:
		// every other set pill it passed counts one slot ahead.
		CGPoint here = [gesture locationInView:strip];
		CGFloat centre = here.x - strip.contentOffset.x;
		NSInteger slot = 0;
		for (UIView *view in strip.subviews){
			if (![view isKindOfClass:UIButton.class])
				continue;
			NSInteger tag = view.tag;
			if (tag < 3 || tag - 3 == from)
				continue;
			if (view.center.x < centre)
				slot++;
		}
		if (slot == from)
			return;   // a hand back down on its own slot

		// Whatever pill is lit stays lit, even after the tags have moved
		// underneath it: the selection belongs to the set, not the index.
		NSDictionary *selected = nil;
		NSInteger selectedSet = self.stripIndex - 3;
		if (selectedSet >= 0 && selectedSet < (NSInteger)sets.count)
			selected = sets[selectedSet];

		NSMutableArray *order = [NSMutableArray array];
		[sets enumerateObjectsUsingBlock:^(NSDictionary *set, NSUInteger idx,
										   BOOL *stop __unused){
			if ((NSInteger)idx != from)
				[order addObject:set];
		}];
		[order insertObject:sets[from] atIndex:MIN(slot, (NSInteger)order.count)];

		// Local first: the strip re-renders off stickerSets, so a change
		// that only went to TDLib would snap the pills back mid-flight.
		self.stickerSets = order;
		if (selected){
			NSInteger found = (NSInteger)[order indexOfObject:selected];
			if (found != NSNotFound)
				self.stripIndex = found + 3;
		}
		[self reloadStrip];

		NSMutableArray *ids = [NSMutableArray array];
		for (NSDictionary *set in order)
			if (set[@"id"])
				[ids addObject:set[@"id"]];
		[[TGStickerStore shared] reorderInstalledStickerSets:ids];
	}
}


@end
