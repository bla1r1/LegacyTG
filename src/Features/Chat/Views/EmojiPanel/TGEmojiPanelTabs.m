#import "TGEmojiPanel.h"
#import "TGEmojiData.h"
#import "TGCapabilities.h"
#import "TGEmojiStore.h"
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
#import "TGLocalization.h"
#import <objc/runtime.h>
#import "TGEmojiPanelInternal.h"





@implementation TGEmojiPanel (TGEmojiPanelTabs)

#pragma mark - tabs

- (void)tabTapped:(UIButton *)button {
	[self selectTab:(TGEmojiPanelTab)button.tag];
}

- (void)selectTab:(TGEmojiPanelTab)tab {
	TGEmojiPanelSetLastSelectedTab(tab);
	self.tab = tab;
	self.stripIndex = 0;
	self.gifQuery = nil;
	self.stickerQuery = nil;
	self.emojiQuery = nil;
	self.backspace.hidden = tab != TGEmojiPanelTabEmoji;
	self.items = @[];
	self.sections = nil;
	[self reloadGrid];
	TGTheme *theme = [TGTheme shared];
	for (UIButton *button in self.tabButtons){
		BOOL on = button.tag == tab;
		[button setTitleColor:on ? [theme accentColour] : [theme secondaryTextColour]
					 forState:UIControlStateNormal];
	}

	if (tab == TGEmojiPanelTabEmoji) {
		[self loadCustomEmojiSetsIfNeeded];
		[self reloadStrip];
		if (self.emojiQuery.length)
			[self loadEmojiSearch];
		else
			[self loadEmojiFeed];
	} else if (tab == TGEmojiPanelTabStickers){
		__weak typeof(self) weakSelf = self;
		// What the panel showed last comes at once and the server's answer
		// after it, only if it differs: on the iPod touch 4 the tab read
		// "None" for 2-3 s on every open while TDLib answered.
		[[TGStickerStore shared] shelf:TGStickerShelfInstalled completion:^(NSArray *sets){
			TGEmojiPanel *me = weakSelf;
			if (!me || me.tab != TGEmojiPanelTabStickers)
				return;
			me.stickerSets = sets;
			[me reloadStrip];
			[me loadStickerFeed];
		}];
	} else {
		[self reloadStrip];
		[self loadItemsForStripIndex:0];
	}
}

/// The account's emoji packs, once per panel; they join the emoji feed after
/// the categories, as their panel has them.
- (void)loadCustomEmojiSetsIfNeeded {
	if (self.customEmojiLoaded)
		return;
	__weak typeof(self) weakSelf = self;
	[[TGStickerStore shared] installedCustomEmojiSetsWithCompletion:^(NSArray *sets){
		TGEmojiPanel *me = weakSelf;
		if (!me)
			return;
		me.customEmojiLoaded = YES;
		me.customEmojiSets = sets ?: @[];
		if (me.tab != TGEmojiPanelTabEmoji || me.emojiQuery.length)
			return;
		[me reloadStrip];
		[me loadEmojiFeed];
	}];
}

/// Each pack with something in it: @{title, emojis}.
- (NSArray *)customEmojiPacks {
	NSMutableArray *out = [NSMutableArray array];
	for (NSDictionary *set in self.customEmojiSets)
		if ([set isKindOfClass:NSDictionary.class] && [set[@"emojis"] isKindOfClass:NSArray.class]
				&& [set[@"emojis"] count])
			[out addObject:set];
	return out;
}

- (void)loadEmojiFeed {
	self.generation++;
	NSMutableArray *flat = [NSMutableArray array];
	NSMutableArray *sections = [NSMutableArray array];

	NSArray *recent = TGRecentEmoji();
	if (recent.count) {
		[sections addObject:[@{
			@"title"    : TGLocalized(@"Recent"),
			@"strip"    : @(0),
			@"location" : @(flat.count),
			@"length"   : @(recent.count)
		} mutableCopy]];
		[flat addObjectsFromArray:recent];
	}

	NSArray *categories = [self emojiCategories];
	for (NSUInteger i = 0; i < categories.count; i++) {
		NSDictionary *cat = categories[i];
		if (![cat isKindOfClass:NSDictionary.class])
			continue;
		NSArray *emojis = cat[@"emojis"] ?: cat[@"emoji"];
		if (![emojis isKindOfClass:NSArray.class] || !emojis.count)
			continue;
		NSString *title = [cat[@"name"] isKindOfClass:NSString.class] ? cat[@"name"]
				: ([cat[@"title"] isKindOfClass:NSString.class] ? cat[@"title"] : @"");
		[sections addObject:[@{
			@"title"    : title,
			@"strip"    : @(i + 2),
			@"location" : @(flat.count),
			@"length"   : @(emojis.count)
		} mutableCopy]];
		[flat addObjectsFromArray:emojis];
	}

	// The strip numbers packs after the categories it already holds.
	NSArray *packs = [self customEmojiPacks];
	for (NSUInteger i = 0; i < packs.count; i++){
		NSArray *emojis = packs[i][@"emojis"];
		[sections addObject:[@{
			@"title"    : [packs[i][@"title"] isKindOfClass:NSString.class] ? packs[i][@"title"] : @"",
			@"strip"    : @(categories.count + 2 + i),
			@"location" : @(flat.count),
			@"length"   : @(emojis.count),
			@"custom"   : @YES
		} mutableCopy]];
		[flat addObjectsFromArray:emojis];
	}

	self.items = flat;
	self.sections = sections;
	self.emptyLabel.text = flat.count ? nil : @"No Emojis";
	self.emptyLabel.hidden = flat.count > 0;
	[self reloadGrid];
}

@end
