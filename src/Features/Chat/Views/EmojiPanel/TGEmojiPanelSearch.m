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
#import <objc/runtime.h>
#import "TGEmojiPanelInternal.h"
#import "TGLocalization.h"

static char kTGEmojiInlineSearchBarKey;
static char kTGEmojiInlineSearchModeKey;

@interface TGEmojiPanel (TGEmojiPanelInlineSearchDelegate) <UISearchBarDelegate>
@end


/// The first character a title can show for a set with no cover: a whole
/// composed character, never half a surrogate pair, and never one no font has.
/// A set row as the search feed draws it: the tile carries the whole record
/// so the install sheet has the id and the count, and a cover to show.
static NSArray *TGPackSearchTiles(NSArray *sets) {
	NSMutableArray *found = [NSMutableArray array];
	for (NSDictionary *set in (sets ?: @[])){
		if (![set isKindOfClass:NSDictionary.class] || !set[@"id"])
			continue;
		NSMutableDictionary *tile = [NSMutableDictionary dictionary];
		tile[@"pack"] = set;
		NSDictionary *cover = set[@"cover"];
		NSString *icon = cover[@"emoji"];
		if ([icon length])
			tile[@"emoji"] = icon;
		else if ([set[@"title"] length])
			tile[@"emoji"] = TGFirstDrawableCharacter(set[@"title"]);
		NSNumber *thumbId = cover[@"thumbId"];
		if ([thumbId isKindOfClass:NSNumber.class])
			tile[@"thumbId"] = thumbId;
		[found addObject:tile];
	}
	return found;
}




@implementation TGEmojiPanel (TGEmojiPanelSearch)

#pragma mark - search
- (void)loadEmojiSearch {
	self.generation++;
	NSUInteger generation = self.generation;
	NSString *query = self.emojiQuery;
	if (!query.length){
		self.items = @[];
		self.sections = nil;
		self.emptyLabel.text = TGLocalized(@"Search Emoji");
		[self reloadGrid];
		return;
	}

	self.items = @[];
	self.sections = nil;
	self.emptyLabel.text = TGLocalized(@"Searching...");
	[self reloadGrid];

	__weak typeof(self) weakSelf = self;
	__block NSArray *suggested = @[];
	__block NSArray *found = @[];
	__block NSUInteger left = 2;

	void (^show)(void) = ^{
		TGEmojiPanel *me = weakSelf;
		if (!me || me.generation != generation || --left > 0)
			return;

		NSMutableArray *flat = [NSMutableArray array];
		NSMutableArray *sections = [NSMutableArray array];
		NSArray *parts = @[suggested, found];
		NSArray *titles = @[TGLocalized(@"Trending"), TGLocalized(@"Results")];
		for (NSUInteger i = 0; i < parts.count; i++){
			NSArray *part = parts[i];
			if (!part.count)
				continue;
			[sections addObject:[@{@"title"    : titles[i],
								   @"strip"    : @(-9),
								   @"location" : @(flat.count),
								   @"length"   : @(part.count)} mutableCopy]];
			[flat addObjectsFromArray:part];
		}
		me.items = flat;
		me.sections = sections;
		me.emptyLabel.text = flat.count
				? nil : [NSString stringWithFormat:@"No emoji for %@", query];
		[me setNeedsFeedRelayout];
	};

	[[TGEmojiStore shared] keywordEmojis:query completion:^(NSArray *emojis){
		suggested = emojis ?: @[];
		show();
	}];
	[[TGEmojiStore shared] searchEmojis:query completion:^(NSArray *emojis){
		found = emojis ?: @[];
		show();
	}];
}

/// Shows an inline UISearchBar docked at the top of the panel so users can
/// search emoji or stickers without a modal alert.
- (void)showInlinePanelSearchWithMode:(NSString *)mode
						  placeholder:(NSString *)placeholder
								 text:(NSString *)initialText {
	UISearchBar *bar = objc_getAssociatedObject(self, &kTGEmojiInlineSearchBarKey);
	if (!bar) {
		bar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, self.bounds.size.width, TGMetricRow)];
		bar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		bar.delegate = self;
		[[TGTheme shared] styleNavigationSearchBar:bar];
		[self addSubview:bar];
		objc_setAssociatedObject(self, &kTGEmojiInlineSearchBarKey, bar, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	}
	objc_setAssociatedObject(self, &kTGEmojiInlineSearchModeKey, mode, OBJC_ASSOCIATION_COPY_NONATOMIC);
	bar.frame = CGRectMake(0, 0, self.bounds.size.width, TGMetricRow);
	bar.placeholder = placeholder ?: TGLocalized(@"Search");
	bar.text = initialText ?: @"";
	bar.hidden = NO;
	[bar setShowsCancelButton:YES animated:NO];
	[self bringSubviewToFront:bar];
	[bar becomeFirstResponder];
}

- (BOOL)isInlineSearching {
	UISearchBar *bar = objc_getAssociatedObject(self, &kTGEmojiInlineSearchBarKey);
	return bar != nil && !bar.hidden;
}

- (void)hideInlinePanelSearch {
	UISearchBar *bar = objc_getAssociatedObject(self, &kTGEmojiInlineSearchBarKey);
	if (!bar) return;
	[bar resignFirstResponder];
	bar.hidden = YES;
}

- (void)applyInlinePanelSearchQuery:(NSString *)query {
	NSString *mode = objc_getAssociatedObject(self, &kTGEmojiInlineSearchModeKey);
	NSString *what = [query stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if ([mode isEqualToString:@"emoji"]) {
		self.emojiQuery = what.length ? what : nil;
		self.stripIndex = self.emojiQuery ? 1 : 0;
		[self updateStripHighlight];
		[self loadItemsForStripIndex:self.stripIndex];
	} else if ([mode isEqualToString:@"sticker"]) {
		self.stickerQuery = what.length ? what : nil;
		self.stripIndex = 0;
		[self updateStripHighlight];
		[self loadItemsForStripIndex:0];
	}
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
	[self applyInlinePanelSearchQuery:searchText ?: @""];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
	[self applyInlinePanelSearchQuery:searchBar.text ?: @""];
	[searchBar resignFirstResponder];
}

- (void)searchBarCancelButtonClicked:(UISearchBar *)searchBar {
	[self applyInlinePanelSearchQuery:@""];
	[self hideInlinePanelSearch];
}

- (void)askForEmojiSearch {
	[self showInlinePanelSearchWithMode:@"emoji"
							placeholder:TGLocalized(@"Search Emoji")
								   text:self.emojiQuery];
}

/// Favourites, then Recently Used, then every installed set, in one scroll.
/// The sets are asked for one after another rather than all at once: a dozen
/// answers landing together rebuilt the feed a dozen times and froze the app.
/// Stickers for an emoji: the installed sets first, because those are the
/// ones already on the phone, then everything public under them.
- (void)loadStickerSearch {
	self.generation++;
	NSUInteger generation = self.generation;
	NSString *query = self.stickerQuery;

	self.items = @[];
	self.sections = nil;
	self.emptyLabel.text = @"Searching...";
	[self reloadGrid];

	__weak typeof(self) weakSelf = self;
	__block NSArray *mine = @[];
	__block NSArray *everywhere = @[];
	__block NSArray *packs = @[];
	__block NSArray *minePacks = @[];
	__block NSArray *trending = @[];
	__block NSUInteger left = 5;

	void (^show)(void) = ^{
		TGEmojiPanel *me = weakSelf;
		if (!me || me.generation != generation || --left > 0)
			return;

		NSMutableArray *flat = [NSMutableArray array];
		NSMutableArray *sections = [NSMutableArray array];
		// A pack tile carries a pack, not a sticker: it is its own section,
		// and strip -9 is no strip's slot, so the highlight stays on the pill
		// already lit. A query that finds no pack at all falls back to what
		// is popular, which is the only way the shelf advertises anything.
		NSArray *packRows = packs.count ? packs : trending;
		NSString *packTitle = packs.count ? @"Stickers" : @"Trending";
		NSArray *parts = @[mine, everywhere, minePacks, packRows];
		NSArray *titles = @[@"Yours", @"Stickers", @"Your packs", packTitle];
		for (NSUInteger i = 0; i < parts.count; i++){
			NSArray *part = parts[i];
			if (!part.count)
				continue;
			[sections addObject:[@{@"title"    : titles[i],
								   @"strip"    : (i >= 2 ? @(-9) : @(0)),
								   @"location" : @(flat.count),
								   @"length"   : @(part.count)} mutableCopy]];
			[flat addObjectsFromArray:part];
		}
		me.items = flat;
		me.sections = sections;
		me.emptyLabel.text = [NSString stringWithFormat:@"No stickers for %@", query];
		[me setNeedsFeedRelayout];
	};

	[[TGStickerStore shared] stickersForEmoji:query completion:^(NSArray *stickers){
		mine = stickers ?: @[];
		show();
	}];
	[[TGStickerStore shared] searchStickersForEmoji:query completion:^(NSArray *stickers){
		// What is already in "Yours" is not worth a second tile.
		NSMutableSet *known = [NSMutableSet set];
		for (NSDictionary *sticker in mine)
			if (sticker[@"fileId"])
				[known addObject:sticker[@"fileId"]];
		NSMutableArray *rest = [NSMutableArray array];
		for (NSDictionary *sticker in (stickers ?: @[]))
			if (![known containsObject:sticker[@"fileId"]])
				[rest addObject:sticker];
		everywhere = rest;
		show();
	}];

	// The word side of the query finds packs: a search meant to install
	// something ends here, given the same query TDLib's set search also
	// takes. Each entry carries the whole record the install sheet needs -
	// id, count, covers, and whether it is already installed.
	[[TGStickerStore shared] searchStickerSetsNamed:query completion:^(NSArray *sets){
		packs = TGPackSearchTiles(sets);
		show();
	}];

	// The half of the search that answers "I already have this": the same
	// query over the installed shelf, shown before the public results.
	[[TGStickerStore shared] installedStickerSetsNamed:query completion:^(NSArray *sets){
		minePacks = TGPackSearchTiles(sets);
		show();
	}];

	[[TGStickerStore shared] trendingStickerSetsWithCompletion:^(NSArray *sets){
		trending = TGPackSearchTiles(sets);
		// The shelf is on screen now, so it is seen: Telegram drops what has
		// been viewed from the next recommendation. This is the write half of
		// the trending read, and it belongs where the read is drawn.
		NSMutableArray *ids = [NSMutableArray array];
		for (NSDictionary *set in (sets ?: @[]))
			if (set[@"id"])
				[ids addObject:set[@"id"]];
		[[TGStickerStore shared] viewTrendingStickerSets:ids];
		show();
	}];
}

/// An emoji rather than a word: that is what TDLib searches stickers by, and
/// saying so in the sheet saves a round of confusion.
- (void)askForStickerSearch {
	[self showInlinePanelSearchWithMode:@"sticker"
							placeholder:TGLocalized(@"Search Stickers")
								   text:self.stickerQuery];
}

- (void)loadStickerFeed {
	self.generation++;
	NSUInteger generation = self.generation;

	// Strip slot 0 is the magnifier, so the feed's own sections start at 1.
	NSMutableArray *titles = [NSMutableArray arrayWithObjects:@"Favorites", @"Recently Used", nil];
	for (NSDictionary *set in self.stickerSets)
		[titles addObject:[set[@"title"] length] ? set[@"title"] : @"Stickers"];

	NSMutableArray *slots = [NSMutableArray array];
	for (NSUInteger i = 0; i < titles.count; i++)
		[slots addObject:@[]];

	self.items = @[];
	self.sections = nil;
	self.emptyLabel.text = @"None";
	[self reloadGrid];

	__weak typeof(self) weakSelf = self;
	void (^fill)(NSUInteger, NSArray *) = ^(NSUInteger slot, NSArray *stickers){
		TGEmojiPanel *me = weakSelf;
		if (!me || me.generation != generation || slot >= slots.count)
			return;
		// A plain array, made once: a TGStickerPack builds a dictionary on
		// every read, and the feed below is rebuilt from every slot each
		// time one lands - hundreds of them per pack, 0.6 s of one frame.
		slots[slot] = stickers ? [NSArray arrayWithArray:stickers] : @[];

		NSMutableArray *flat = [NSMutableArray array];
		NSMutableArray *sections = [NSMutableArray array];
		for (NSUInteger i = 0; i < slots.count; i++){
			NSArray *part = slots[i];
			if (!part.count)
				continue;   // an empty set keeps no header
			[sections addObject:[@{@"title"    : titles[i],
								   @"strip"    : @(i + 1),
								   @"location" : @(flat.count),
								   @"length"   : @(part.count)} mutableCopy]];
			[flat addObjectsFromArray:part];
		}
		me.items = flat;
		me.sections = sections;
		[me setNeedsFeedRelayout];
	};

	// Bounded concurrent fetching (up to 4 at a time): cached sets land
	// immediately and coalesce into a single layout pass, while network
	// fetches do not block other sets from loading and scrolling.
	NSUInteger total = titles.count;
	const NSUInteger maxConcurrent = 4;
	__block NSUInteger current = 0;
	__block NSUInteger active = 0;
	__block void (^startNextBlock)(void);

	void (^startNext)(void) = ^{
		TGEmojiPanel *me = weakSelf;
		if (!me || me.generation != generation) {
			startNextBlock = nil;
			return;
		}
		while (active < maxConcurrent && current < total) {
			NSUInteger slot = current++;
			active++;
			__block BOOL walked = NO;
			void (^got)(NSArray *) = ^(NSArray *stickers){
				fill(slot, stickers);
				if (!walked) {
					walked = YES;
					active--;
					if (startNextBlock)
						startNextBlock();
				}
			};
			if (slot == 0)
				[[TGStickerStore shared] shelf:TGStickerShelfFavorite completion:got];
			else if (slot == 1)
				[[TGStickerStore shared] shelf:TGStickerShelfRecent completion:got];
			else
				[[TGStickerStore shared] stickersInSetKept:me.stickerSets[slot - 2][@"id"] completion:got];
		}
		if (active == 0 && current >= total) {
			startNextBlock = nil;
		}
	};
	startNextBlock = startNext;
	startNext();
}


@end
