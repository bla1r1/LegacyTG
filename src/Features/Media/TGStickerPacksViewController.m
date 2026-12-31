//
// TGStickerPacksViewController.m - see the header.
//
#import "TGMessageLayout.h"
#import "TGLocalization.h"
#import "TGStickerPacksViewController.h"
#import "TGAlertSheet.h"
#import "TGStickerStore.h"
#import "TGMediaStore.h"
#import "TGIcons.h"
#import "TGSettingsPageModels.h"
#import "TGStickerEditorViewController.h"
#import "TGStickerGalleryViewController.h"
#import "TGPresent.h"
#import "TGStyle.h"
#import "TGTheme.h"
#import "TGRows.h"
#import "TGPerformLater.h"

/// How long the lists shown are taken as current when the screen comes back.
static const double kTGStickerPacksRefreshSeconds = 30.0;

@implementation TGStickerPacksViewController {
	NSArray *_ownedSets;
	NSArray *_trendingSets;
	NSArray *_archivedSets;
	NSArray *_recentStickers;
	NSArray *_favoriteStickers;
	NSMutableDictionary *_packThumbs;
	NSMutableSet *_thumbsRequested;
	double _loadedAt;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindGallery;
	self.title = TGLocalized(@"Stickers and Emoji");
	// Edit reorders and archives the installed packs, as the official list.
	self.navigationItem.rightBarButtonItem = self.editButtonItem;
	_ownedSets = @[];
	_trendingSets = @[];
	_archivedSets = @[];
	_recentStickers = @[];
	_favoriteStickers = @[];
	_packThumbs = [NSMutableDictionary dictionary];
	_thumbsRequested = [NSMutableSet set];
	[self rebuildSections];
}

- (UIImage *)thumbForStickerSet:(NSDictionary *)set {
	NSInteger fid = TGStickerPackThumbFileId(set);
	if (fid <= 0)
		return nil;
	NSNumber *key = @(fid);
	UIImage *cached = _packThumbs[key];
	if (cached)
		return cached;
	if ([_thumbsRequested containsObject:key])
		return nil;
	[_thumbsRequested addObject:key];
	__weak typeof(self) weakSelf = self;
	[[TGMediaStore shared] downloadFile:fid priority:TGDownloadPriorityOnScreen
							 completion:^(NSString *path){
		if (!weakSelf)
			return;
		[TGIcons decodeImageAtPath:path
				fittingSize:CGSizeMake(TGMetricRowIconSide, TGMetricRowIconSide)
					   fill:NO then:^(UIImage *img){
			TGStickerPacksViewController *me = weakSelf;
			if (!me) return;
			me->_packThumbs[key] = img;
			TGPerformSoon(me, @selector(rebuildSections), kTGPictureBatch);
		}];
	}];
	return nil;
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	// Back from a pack the lists are as they were: asking again queued five
	// server round trips behind the last five (8 s on the iPod touch 4). A
	// change made here (archive, install) reloads its own list.
	double now = CACurrentMediaTime();
	if (_loadedAt > 0 && now - _loadedAt < kTGStickerPacksRefreshSeconds)
		return;
	_loadedAt = now;
	[self reloadOwnedPacks];
	[self reloadTrending];
	[self reloadArchived];
	[self reloadStickerShelves];
}

#pragma mark - loading

- (void)reloadOwnedPacks {
	__weak typeof(self) weakSelf = self;
	[[TGStickerStore shared] shelf:TGStickerShelfOwned completion:^(NSArray *sets){
		TGStickerPacksViewController *me = weakSelf;
		if (!me)
			return;
		_ownedSets = sets ?: @[];
		TGPerformSoon(me, @selector(rebuildSections), kTGPictureBatch);
	}];
}

/// Showing the shelf is what marks it seen. Telegram drops the ids this
/// request names from the next recommendation, so the write belongs at the
/// moment the rows are drawn rather than at app launch.
- (void)reloadTrending {
	__weak typeof(self) weakSelf = self;
	[[TGStickerStore shared] shelf:TGStickerShelfTrending completion:^(NSArray *sets){
		TGStickerPacksViewController *me = weakSelf;
		if (!me)
			return;
		_trendingSets = sets ?: @[];
		NSMutableArray *ids = [NSMutableArray array];
		for (NSDictionary *set in _trendingSets)
			if (set[@"id"])
				[ids addObject:set[@"id"]];
		[[TGStickerStore shared] viewTrendingStickerSets:ids];
		TGPerformSoon(me, @selector(rebuildSections), kTGPictureBatch);
	}];
}

#pragma mark - rows

- (void)reloadArchived {
	__weak typeof(self) weakSelf = self;
	[[TGStickerStore shared] shelf:TGStickerShelfArchived completion:^(NSArray *sets){
		TGStickerPacksViewController *me = weakSelf;
		if (!me)
			return;
		_archivedSets = sets ?: @[];
		TGPerformSoon(me, @selector(rebuildSections), kTGPictureBatch);
	}];
}

- (void)reloadStickerShelves {
	__weak typeof(self) weakSelf = self;
	[[TGStickerStore shared] shelf:TGStickerShelfRecent completion:^(NSArray *stickers){
		TGStickerPacksViewController *me = weakSelf;
		if (!me)
			return;
		_recentStickers = stickers ?: @[];
		TGPerformSoon(me, @selector(rebuildSections), kTGPictureBatch);
	}];
	[[TGStickerStore shared] shelf:TGStickerShelfFavorite completion:^(NSArray *stickers){
		TGStickerPacksViewController *me = weakSelf;
		if (!me)
			return;
		_favoriteStickers = stickers ?: @[];
		TGPerformSoon(me, @selector(rebuildSections), kTGPictureBatch);
	}];
}

- (void)rebuildSections {
	__weak typeof(self) weakSelf = self;
	NSArray *titles = TGStickerPacksRowTitles(_ownedSets, _trendingSets,
			_archivedSets, _recentStickers, _favoriteStickers);

	NSMutableArray *topRows = [NSMutableArray arrayWithArray:@[
		TGOpenRow(titles[0][0], nil, ^{ [weakSelf openNewPack]; }),
		TGSubtitleRow(titles[0][1], nil, ^{ [weakSelf askForShortName]; }),
		TGRedRow(titles[0][2], ^{ [weakSelf confirmClearRecent]; }),
	]];

	NSMutableArray *ownedRows = [NSMutableArray array];
	if (!_ownedSets.count){
		[ownedRows addObject:TGRow(TGKindPlain, titles[1][0])];
	} else {
		for (NSUInteger index = 0; index < _ownedSets.count; index++){
			NSDictionary *set = _ownedSets[index];
			NSString *title = TGStripUndrawableScalars(titles[1][index]);
			NSMutableDictionary *row = [TGButtonRow(title,
					TGStickerPackOwnedDetail(set), TGLocalized(@"Archive"),
					^{ [weakSelf archivePack:set]; },
					^{ [weakSelf openPack:set]; }) mutableCopy];
			UIImage *art = [self thumbForStickerSet:set];
			if (art) row[TGRowTrailingImage] = art;
			[ownedRows addObject:row];
		}
	}

	NSMutableArray *trendingRows = [NSMutableArray array];
	if (!_trendingSets.count){
		[trendingRows addObject:TGRow(TGKindPlain, titles[2][0])];
	} else {
		for (NSUInteger index = 0; index < _trendingSets.count; index++){
			NSDictionary *set = _trendingSets[index];
			NSString *title = TGStripUndrawableScalars(titles[2][index]);
			NSMutableDictionary *row = [TGSubtitleRow(title,
					TGStickerPackTrendingDetail(set),
					^{ [weakSelf offerPack:set]; }) mutableCopy];
			UIImage *art = [self thumbForStickerSet:set];
			if (art) row[TGRowTrailingImage] = art;
			// Official puts a dot by a pack this account has not seen yet.
			if (![set[@"viewed"] boolValue])
				row[TGRowTitle] = [@"• " stringByAppendingString:title];
			[trendingRows addObject:row];
		}
	}

	NSMutableArray *emojiRows = [NSMutableArray array];
	for (NSUInteger index = 0; index < 4; index++){
		NSString *title = titles[3][index];
		[emojiRows addObject:TGSubtitleOpenRow(title, nil, ^{
			[weakSelf openEmojiShelf:index title:title];
		})];
	}

	NSMutableArray *shelfRows = [NSMutableArray array];
	for (NSUInteger index = 0; index < 2; index++){
		NSArray *list = index == 0 ? _recentStickers : _favoriteStickers;
		NSString *title = titles[5][index];
		NSString *detail = TGStickerPacksShelfDetail(list);
		if (list.count){
			[shelfRows addObject:TGSubtitleOpenRow(title, detail, ^{
				[weakSelf showGallery:list title:title
						empty:TGLocalized(@"No Results")];
			})];
		} else {
			[shelfRows addObject:TGSubtitleRow(title, detail, nil)];
		}
	}

	NSMutableArray *archivedRows = [NSMutableArray array];
	if (!_archivedSets.count){
		[archivedRows addObject:TGRow(TGKindPlain, titles[6][0])];
	} else {
		for (NSUInteger index = 0; index < _archivedSets.count; index++){
			NSDictionary *set = _archivedSets[index];
			NSString *title = TGStripUndrawableScalars(titles[6][index]);
			NSMutableDictionary *row = [TGButtonRow(title,
					TGStickerPackArchivedDetail(set), TGLocalized(@"Restore"),
					^{ [weakSelf restorePack:set]; },
					^{ [weakSelf openPack:set]; }) mutableCopy];
			UIImage *art = [self thumbForStickerSet:set];
			if (art) row[TGRowTrailingImage] = art;
			[archivedRows addObject:row];
		}
	}

	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	NSString *suggestMode = [defaults stringForKey:@"TGSuggestStickersByEmoji"] ?: @"All Sets";
	BOOL loopStickers = [defaults objectForKey:@"TGLoopAnimatedStickers"]
			? [defaults boolForKey:@"TGLoopAnimatedStickers"] : YES;
	NSArray *settingsRows = @[
		TGTapRow(TGLocalized(@"Suggest by Emoji"), TGLocalized(suggestMode), ^{
			NSArray *opts = @[@"All Sets", @"Installed Sets", @"None"];
			[TGAlertSheet showChoices:opts title:TGLocalized(@"Suggest by Emoji")
					destructiveIndex:-1 inView:weakSelf.view onChoice:^(NSInteger pick){
				if (pick < 0 || pick >= (NSInteger)opts.count) return;
				[defaults setObject:opts[(NSUInteger)pick] forKey:@"TGSuggestStickersByEmoji"];
				[defaults synchronize];
				[weakSelf rebuildSections];
			}];
		}),
		TGSwitchRow(TGLocalized(@"Loop Animated Stickers"), loopStickers, ^(BOOL on){
			[defaults setBool:on forKey:@"TGLoopAnimatedStickers"];
			[defaults synchronize];
		}),
	];

	self.sections = @[
		TGSection(TGLocalized(@"SETTINGS"), nil, settingsRows),
		TGSection(nil, nil, topRows),
		TGSection(TGLocalized(@"My Stickers"), nil, ownedRows),
		TGSection(TGLocalized(@"Trending"), nil, trendingRows),
		TGSection(TGLocalized(@"Custom Emoji"), nil, emojiRows),
		TGSection(TGLocalized(@"Stickers"), nil, @[
			TGSubtitleOpenRow(titles[4][0], nil,
					^{ [weakSelf loadGreetingStickers]; }),
		]),
		TGSection(TGLocalized(@"Favorites"), nil, shelfRows),
		TGSection(TGLocalized(@"Archived"), nil, archivedRows),
	];
	[self reloadRows];
}

#pragma mark - choosing

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
	return indexPath.section == 1 && _ownedSets.count > 0;
}

- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)indexPath {
	return indexPath.section == 1 && _ownedSets.count > 0;
}

- (void)tableView:(UITableView *)tableView
		moveRowAtIndexPath:(NSIndexPath *)sourceIndexPath
			  toIndexPath:(NSIndexPath *)destinationIndexPath {
	if (sourceIndexPath.section != 1 || destinationIndexPath.section != 1)
		return;
	NSMutableArray *sets = [_ownedSets mutableCopy];
	NSDictionary *set = sets[(NSUInteger)sourceIndexPath.row];
	[sets removeObjectAtIndex:(NSUInteger)sourceIndexPath.row];
	[sets insertObject:set atIndex:MIN((NSUInteger)destinationIndexPath.row,
			sets.count)];
	_ownedSets = sets;
	NSMutableArray *ids = [NSMutableArray array];
	for (NSDictionary *item in _ownedSets)
		if (item[@"id"])
			[ids addObject:item[@"id"]];
	[[TGStickerStore shared] reorderInstalledStickerSets:ids];
	[self rebuildSections];
}

- (void)tableView:(UITableView *)tableView
		commitEditingStyle:(UITableViewCellEditingStyle)editingStyle
		 forRowAtIndexPath:(NSIndexPath *)indexPath {
	if (editingStyle != UITableViewCellEditingStyleDelete ||
			indexPath.section != 1 ||
			indexPath.row >= (NSInteger)_ownedSets.count)
		return;
	NSDictionary *set = _ownedSets[(NSUInteger)indexPath.row];
	[[TGStickerStore shared] setStickerSet:set[@"id"] installed:NO archived:YES];
	[self reloadOwnedPacks];
	[self reloadArchived];
}

- (void)openPack:(NSDictionary *)set {
	TGStickerEditorViewController *editor =
			[[TGStickerEditorViewController alloc] init];
	editor.setId = [set[@"id"] longLongValue];
	editor.setName = set[@"shortName"];
	editor.setTitle = set[@"title"];
	editor.stickerType = set[@"stickerType"];
	editor.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:editor animated:YES];
}

- (void)openEmojiShelf:(NSInteger)kind title:(NSString *)title {
	if (kind == 0)
		[self loadDefaultEmojiShelf:title kind:0];
	else if (kind == 1)
		[self loadDefaultEmojiShelf:title kind:1];
	else if (kind == 2)
		[self loadDefaultEmojiShelf:title kind:2];
	else
		[self askForCustomEmojiIds];
}

#pragma mark - actions

- (void)openNewPack {
	TGStickerEditorViewController *editor =
			[[TGStickerEditorViewController alloc] init];
	editor.creating = YES;
	editor.stickerType = @"regular";
	editor.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:editor animated:YES];
}

/// Words search every public pack (searchStickerSets), as official's
/// search field does; a t.me/addstickers link or a short name still finds
/// its one pack. One hit opens its preview, several are listed first.
- (void)askForShortName {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showInput:@"Search Stickers"
					message:nil
				placeholder:@"animals" text:@"" action:@"Search"
					 inView:self.view onSubmit:^(NSString *text){
		NSString *query = TGStickerPackQuery(text);
		[[TGStickerStore shared] searchStickerSetsNamed:query completion:^(NSArray *found){
			[[TGStickerStore shared] searchStickerSetNamed:query ignoreCache:NO
					completion:^(NSDictionary *named){
				[weakSelf showSearchResults:TGStickerPackSearchResults(named, found)];
			}];
		}];
	}];
}

- (void)showSearchResults:(NSArray *)sets {
	if (!sets.count){
		[TGAlertSheet showMessage:@"No Results"
							title:@"Search Stickers" inView:self.view];
		return;
	}
	if (sets.count == 1){
		[self offerPack:sets[0]];
		return;
	}
	NSMutableArray *titles = [NSMutableArray arrayWithCapacity:sets.count];
	for (NSDictionary *set in sets)
		[titles addObject:TGStripUndrawableScalars(set[@"title"] ?: @"")];
	__weak typeof(self) weakSelf = self;
	[TGPresent showList:titles title:TGLocalized(@"Stickers") destructiveIndex:-1
				   from:self onPick:^(NSInteger index){
		if (index >= 0 && index < (NSInteger)sets.count)
			[weakSelf offerPack:sets[(NSUInteger)index]];
	}];
}

- (void)confirmClearRecent {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:@"Clear Recent Stickers"
						title:@"Clear Recent Stickers" action:@"Clear" destructive:YES
					   inView:self.view onConfirm:^{
		TGStickerPacksViewController *me = weakSelf;
		[[TGStickerStore shared] clearRecentStickersAttached:NO];
		[TGAlertSheet showMessage:@"No Results"
							  title:@"Clear Recent Stickers" inView:me.view];
	}];
}

- (void)archivePack:(NSDictionary *)set {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:TGLocalized(@"Archive")
						title:set[@"title"] ?: TGLocalized(@"Archive")
					   action:TGLocalized(@"Archive")
				  destructive:NO
					   inView:self.view
					onConfirm:^{
		TGStickerPacksViewController *me = weakSelf;
		if (!me)
			return;
		[[TGStickerStore shared] setStickerSet:set[@"id"] installed:NO archived:YES];
		[me reloadOwnedPacks];
		[me reloadArchived];
	}];
}

- (void)restorePack:(NSDictionary *)set {
	[[TGStickerStore shared] setStickerSet:set[@"id"] installed:YES archived:NO];
	[self reloadOwnedPacks];
	[self reloadArchived];
	[TGAlertSheet showMessage:TGLocalized(@"Stickers Added")
						  title:set[@"title"] ?: TGLocalized(@"Archived Stickers")
						 inView:self.view];
}

/// Official's pack preview: the stickers themselves, with Add on the bar
/// while the pack is not installed. It was a count and an Install button.
- (void)offerPack:(NSDictionary *)set {
	__weak typeof(self) weakSelf = self;
	NSNumber *setId = set[@"id"];
	[[TGStickerStore shared] stickersInSet:setId completion:^(NSArray *stickers){
		TGStickerPacksViewController *me = weakSelf;
		if (!me)
			return;
		TGStickerGalleryViewController *preview = [[TGStickerGalleryViewController alloc] init];
		preview.stickers = stickers;
		preview.title = TGStripUndrawableScalars(set[@"title"] ?: @"");
		preview.emptyText = TGLocalized(@"No Results");
		if (![set[@"installed"] boolValue]){
			preview.actionTitle = @"Add";
			preview.onAction = ^{
				[[TGStickerStore shared] setStickerSet:setId installed:YES archived:NO];
				[weakSelf reloadOwnedPacks];
			};
		}
		preview.hidesBottomBarWhenPushed = YES;
		[me.navigationController pushViewController:preview animated:YES];
	}];
}

- (void)loadDefaultEmojiShelf:(NSString *)title kind:(NSInteger)kind {
	__weak typeof(self) weakSelf = self;
	void (^show)(NSArray *) = ^(NSArray *stickers){
		TGStickerPacksViewController *me = weakSelf;
		if (!me)
			return;
		[me showGallery:stickers title:title
				empty:@"No Results"];
	};
	if (kind == 0)
		[[TGStickerStore shared] defaultProfilePhotoCustomEmojiStickersWithCompletion:show];
	else if (kind == 1)
		[[TGStickerStore shared] defaultChatPhotoCustomEmojiStickersWithCompletion:show];
	else
		[[TGStickerStore shared] defaultBackgroundCustomEmojiStickersWithCompletion:show];
}

- (void)askForCustomEmojiIds {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showInput:@"Custom Emoji"
					message:nil
				placeholder:@"5368324170671202286" text:@"" action:@"Look Up"
					 inView:self.view onSubmit:^(NSString *text){
		TGStickerPacksViewController *me = weakSelf;
		NSMutableArray *ids = [NSMutableArray array];
		for (NSString *piece in [text componentsSeparatedByString:@","]){
			NSString *trimmed = [piece stringByTrimmingCharactersInSet:
					[NSCharacterSet whitespaceAndNewlineCharacterSet]];
			long long value = [trimmed longLongValue];
			if (value > 0)
				[ids addObject:@(value)];
		}
		if (!ids.count){
			[TGAlertSheet showMessage:@"An error occurred."
								  title:@"Custom Emoji" inView:me.view];
			return;
		}
		[[TGStickerStore shared] customEmojiStickersForIds:ids completion:^(NSArray *stickers){
			TGStickerPacksViewController *panel = weakSelf;
			if (!panel)
				return;
			[panel showGallery:stickers title:@"Custom Emoji"
					empty:@"No Results"];
		}];
	}];
}

- (void)loadGreetingStickers {
	__weak typeof(self) weakSelf = self;
	[[TGStickerStore shared] greetingStickersWithCompletion:^(NSArray *stickers){
		TGStickerPacksViewController *me = weakSelf;
		if (!me)
			return;
		[me showGallery:stickers title:@"Stickers"
				empty:@"No Results"];
	}];
}

- (void)showGallery:(NSArray *)stickers title:(NSString *)title empty:(NSString *)empty {
	if (!stickers.count){
		[TGAlertSheet showMessage:empty title:title inView:self.view];
		return;
	}
	TGStickerGalleryViewController *gallery =
			[[TGStickerGalleryViewController alloc] init];
	gallery.stickers = stickers;
	gallery.title = title;
	gallery.emptyText = empty;
	gallery.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:gallery animated:YES];
}

@end
