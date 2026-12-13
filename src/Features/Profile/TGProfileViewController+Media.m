#import "TGProfileViewControllerInternal.h"
#import "TGMediaViewer.h"
#import "TGGiftViewController.h"
#import "TGAlertSheet.h"
#import "TGStoryViewerViewController.h"
#import "TGStoryAlbumsViewController.h"
#import "TGStarsStore.h"
#import "TGStoryStore.h"
#import "TGProfileTabs.h"
#import "TGProfileAudioViewController.h"
#import "TGProfileStore.h"
#import "TGMessageStore.h"
#import "TGSendStore.h"
#import "TGProfileSupport.h"
#import "TGIcons.h"
#import "TGCapabilities.h"
#import "TGLocalization.h"
#import "TGProfileLogic.h"
#import "TGGroupMemberActions.h"
#import "TGStoryAreas.h"
#import "TGRows.h"
#import "TGGridRowCell.h"
#import "TGPictureRowCell.h"
#import "TGMusicPlayer.h"
#import "TGUIFormat.h"
#import "TGPresent.h"
#import "TGForwardPicker.h"
#import "TGMediaCalendarViewController.h"
#import "TGTheme.h"
#import "TGGiftCollectionPages.h"
#import "TGTLottie.h"
#import "TGLottieSupport.h"
#import "TGWebMDecoder.h"

FOUNDATION_EXPORT NSData *TGLottieGunzip(NSData *data);

static NSString *TGProfileFileSizeText(NSNumber *bytes) {
	return [bytes longLongValue] > 0 ? TGBytes([bytes longLongValue]) : nil;
}

static NSString *TGProfileShortDate(NSNumber *date) {
	double stamp = [date isKindOfClass:NSNumber.class] ? date.doubleValue : 0;
	return TGAppDate(stamp, NSDateFormatterMediumStyle, NSDateFormatterNoStyle);
}

static NSString *TGProfileJoin(NSString *left, NSString *right) {
	if (left.length && right.length)
		return [NSString stringWithFormat:@"%@ · %@", left, right];
	return left.length ? left : right;
}

@implementation TGProfileViewController (Media)

/// The Music tab marks the playing track; the player says when that changes.
- (void)musicPlayerChanged {
	if ([[self selectedMediaKind] isEqualToString:@"music"])
		[self rebuildSections];
}

- (void)loadMedia {
	if (self.topicId){
		// A topic has its shared media and nothing of the group's own.
		[self waitForTabs:[TGProfileFilteredTabKinds() arrayByAddingObject:@"details"]];
		[self fetchAllMediaCounts];
		return;
	}
	[self waitForTabs:[TGProfileFilteredTabKinds() arrayByAddingObjectsFromArray:
			self.userId ? @[@"stories", @"gifts", @"details", @"similar"]
					: @[@"stories", @"gifts", @"details", @"members", @"similar"]]];
	[self fetchMediaForKind:@"stories"];
	[self fetchMediaForKind:@"gifts"];
	[self fetchAllMediaCounts];
}

- (void)fetchAllMediaCounts {
	__weak typeof(self) weakSelf = self;
	for (NSString *kind in TGProfileFilteredTabKinds()){
		// A contact nobody has written to has no chat and nothing shared in it.
		if (!self.chatId){
			self.mediaCounts[kind] = @0;
			[self tabAnswered:kind];
			continue;
		}
		[[TGProfileStore shared] messageCountInChat:self.chatId topic:self.topicId
									   filter:TGProfileTabFilter(kind)
								   completion:^(NSInteger count){
			TGProfileViewController *me = weakSelf;
			if (!me)
				return;
			if (count >= 0)
				me.mediaCounts[kind] = @(count);
			[me tabAnswered:kind];
		}];
	}
}

/// Where a tab of shared messages keeps its list.
+ (NSString *)listKeyForKind:(NSString *)kind {
	return [kind isEqualToString:@"media"] ? @"photos" : kind;
}

- (void)fetchMediaForKind:(NSString *)kind {
	if (!kind.length)
		return;
	if ([self.loadedMediaKinds containsObject:kind] ||
			[self.loadingMediaKinds containsObject:kind])
		return;
	if ([kind isEqualToString:@"groups"] && !self.userId)
		return;
	[self.loadingMediaKinds addObject:kind];

	NSString *filterForCount = TGProfileTabFilter(kind);
	__weak typeof(self) weakSelf = self;
	void (^done)(NSArray *) = ^(NSArray *rows){
		TGProfileViewController *me = weakSelf;
		if (!me)
			return;
		[me.loadingMediaKinds removeObject:kind];
		[me.loadedMediaKinds addObject:kind];
		NSArray *safe = rows ?: @[];
		if (filterForCount)
			[me setValue:safe forKey:[me.class listKeyForKind:kind]];
		else if ([kind isEqualToString:@"previews"])
			me.botPreviews = safe;
		else if ([kind isEqualToString:@"groups"])
			me.groupsInCommon = safe;
		else if ([kind isEqualToString:@"stories"])
			me.stories = safe;
		else if ([kind isEqualToString:@"archive"])
			me.archivedStories = safe;
		else if ([kind isEqualToString:@"gifts"])
			me.gifts = safe;
		if (filterForCount)
			[[TGProfileStore shared] messageCountInChat:me.chatId topic:me.topicId filter:filterForCount
									   completion:^(NSInteger count){
				if (count >= 0)
					me.mediaCounts[kind] = @(count);
				[me reloadTableDebounced];
			}];
		else if (![kind isEqualToString:@"gifts"])
			me.mediaCounts[kind] = @(safe.count);
		[me tabAnswered:kind];
		[me reloadTableDebounced];
	};

	if ([kind isEqualToString:@"similar"]){
		done(self.similarChatIds ?: @[]);
		return;
	}

	// loadDetails asks for the people; the tab only shows them.
	if ([kind isEqualToString:@"members"]){
		[self.loadingMediaKinds removeObject:kind];
		return;
	}

	if ([kind isEqualToString:@"previews"]){
		[[TGProfileStore shared] mediaPreviewsOfBot:self.userId completion:done];
	} else if ([kind isEqualToString:@"stories"]){
		[[TGProfileStore shared] storiesForChat:self.chatId completion:done];
	} else if ([kind isEqualToString:@"archive"]){
		[[TGProfileStore shared] archivedStoriesForChat:self.chatId completion:done];
	} else if ([kind isEqualToString:@"gifts"]){
		NSDictionary *owner = [self giftOwnerSenderId];
		if (owner){
			__weak typeof(self) weakProfile = self;
			[[TGProfileStore shared] giftsForOwner:owner offset:@"" completion:^(NSArray *gifts, NSString *nextOffset, NSInteger totalCount){
				TGProfileViewController *me = weakProfile;
				if (!me) return;
				me.giftsNextOffset = nextOffset;
				if (totalCount > 0)
					me.mediaCounts[@"gifts"] = @(totalCount);
				done(gifts);
				[me buildHeader];
			}];
			[self loadGiftCollections];
		} else {
			done(@[]);
		}
	} else if ([kind isEqualToString:@"groups"]){
		[[TGProfileStore shared] groupsInCommonWithUser:self.userId completion:done];
	} else {
		if (!filterForCount){
			[self.loadingMediaKinds removeObject:kind];
			return;
		}
		[[TGProfileStore shared] mediaInChat:self.chatId topic:self.topicId filter:filterForCount
							   fromMessageId:0 offset:0 limit:60 completion:done];
	}
}

- (NSInteger)mediaSectionIndex {
	for (NSUInteger index = 0; index < self.sections.count; index++){
		NSArray *rows = self.sections[index][@"rows"];
		for (NSDictionary *row in rows)
			if ([row[TGRowKind] isEqualToString:TGKindTabStrip])
				return (NSInteger)index;
	}
	return -1;
}

- (void)loadVisibleMediaTabIfNeeded {
	NSInteger index = [self mediaSectionIndex];
	if (index < 0)
		return;
	CGRect section = [self.tableView rectForSection:index];
	if (!CGRectIntersectsRect(section, self.tableView.bounds))
		return;
	NSString *kind = [self selectedMediaKind];
	if (kind)
		[self fetchMediaForKind:kind];
}

- (NSArray *)currentMediaTabs {
	if (self.tabsPending)
		return @[];
	BOOL own = self.isOwnProfile;
	BOOL ownPublic = own && ![self showsSavedMessages];
	NSMutableSet *extra = [NSMutableSet set];
	if (!self.userId && !self.topicId && !self.isChannel && self.members.count && TGProfileMembersAreTab(self.memberCount))
		[extra addObject:@"members"];
	if ([self.mediaCounts[@"polls"] integerValue] > 0)
		[extra addObject:@"polls"];
	if (self.isBot && self.botHasMediaPreviews)
		[extra addObject:@"previews"];
	return TGProfileMediaTabs(TGProfileTabsWithContent(TGProfileTabKinds(!own && self.stories.count,
			self.gifts.count > 0, self.commonGroupCount > 0,
			[self.mediaCounts[@"gifs"] integerValue] > 0, ownPublic, self.mainMediaKind, extra),
			self.mediaCounts),
			!self.similarChatIds.count ? nil
					: (self.isBot ? @"Similar Bots" : (self.isChannel ? @"Similar Channels" : nil)));
}

- (void)mediaTabSelected:(NSString *)kind {
	if (!kind.length)
		return;
	self.storedMediaKind = kind;
	[self.thumbnailsRequested removeAllObjects];
	// A tab's pictures belong to that tab; keeping every pane's thumbnails is
	// what the 16 MB ceiling exists to stop.
	[self.mediaImages removeAllObjects];
	[self fetchMediaForKind:kind];
	self.mediaSearchActive = NO;
	self.mediaSearchQuery = nil;
	self.mediaSearchBar.text = @"";
	self.mediaSearchBar.showsCancelButton = NO;
	[self.mediaSearchBar resignFirstResponder];
	[self updateNavigationItem];
	[self rebuildSections];
}

/// Holding a tab asks Telegram to make it the profile's main tab.
- (void)setMainTabKind:(NSString *)kind {
	if (!kind.length)
		return;
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:nil
						title:nil
					   action:TGLocalized(@"Set as Main Tab")
				  destructive:NO
					   inView:self.view
					onConfirm:^{
		[[TGProfileStore shared] setSupergroupMainProfileTab:kind inChat:weakSelf.chatId
				completion:^(BOOL ok, NSString *error){
			TGProfileViewController *me = weakSelf;
			if (!ok){
				[TGAlertSheet showMessage:(error ?: TGLocalized(@"An error occurred."))
									title:TGLocalized(@"Set as Main Tab") inView:me.view];
				return;
			}
			me.mainMediaKind = kind;
			[me rebuildSections];
		}];
	}];
}

/// The strip inside the Gifts pane: everything, then the owner's collections
/// (PeerInfoGiftsPaneNode). The same for albums inside Stories.
- (NSDictionary *)innerStripForKind:(NSString *)kind {
	BOOL giftKind = [kind isEqualToString:@"gifts"];
	NSArray *tabs = nil;
	if (giftKind)
		tabs = TGGiftCollectionTabs(self.giftCollections, self.gifts.count && [self managesGifts]);
	else if ([kind isEqualToString:@"stories"])
		tabs = TGStoryAlbumTabs(self.storyAlbums);
	if (!tabs.count)
		return nil;
	NSInteger current = giftKind ? self.giftCollectionId : self.storyAlbumId;
	__weak typeof(self) weakSelf = self;
	NSMutableDictionary *strip = TGTabStripRow(tabs,
			[NSString stringWithFormat:@"%ld", (long)current], ^(NSString *picked){
		if ([picked isEqualToString:@"add"])
			[weakSelf createGiftCollectionWithGift:nil];
		else
			[weakSelf showGroup:picked.integerValue ofKind:kind];
	});
	if (giftKind)
		strip[TGRowTabStripHold] = ^(NSString *held){ [weakSelf giftCollectionHeld:held.integerValue]; };
	if (!giftKind && (self.isOwnProfile || self.canManage))
		strip[TGRowTabStripHold] = ^(NSString *held){
			TGStoryAlbumsViewController *albums = [[TGStoryAlbumsViewController alloc]
					initWithChatId:weakSelf.chatId storyToAdd:0];
			albums.hidesBottomBarWhenPushed = YES;
			[weakSelf.navigationController pushViewController:albums animated:YES];
		};
	return strip;
}

- (void)showGroup:(NSInteger)groupId ofKind:(NSString *)kind {
	__weak typeof(self) weakSelf = self;
	if ([kind isEqualToString:@"gifts"]){
		self.giftCollectionId = groupId;
		self.collectionGifts = nil;
		self.collectionNextOffset = nil;
		if (groupId)
			[[TGProfileStore shared] giftsForOwner:[self giftOwnerSenderId] inCollection:groupId
					offset:@"" completion:^(NSArray *gifts, NSString *nextOffset, NSInteger total){
				TGProfileViewController *me = weakSelf;
				if (!me || me.giftCollectionId != groupId)
					return;
				me.collectionGifts = gifts;
				me.collectionNextOffset = nextOffset;
				[me reloadTableDebounced];
			}];
	} else {
		self.storyAlbumId = groupId;
		self.albumStories = nil;
		if (groupId)
			[[TGStoryStore shared] storiesInAlbum:(int32_t)groupId inChat:self.chatId offset:0
					limit:60 completion:^(NSArray *stories, NSString *error){
				TGProfileViewController *me = weakSelf;
				if (!me || me.storyAlbumId != groupId)
					return;
				me.albumStories = stories;
				[me reloadTableDebounced];
			}];
	}
	[self rebuildSections];
}

- (BOOL)selectedTabIsGrid {
	return TGProfileTabIsGrid([self selectedMediaKind]);
}

- (NSDictionary *)giftOwnerSenderId {
	if (self.userId)
		return @{@"@type" : @"messageSenderUser", @"user_id" : @(self.userId)};
	if (self.chatId)
		return @{@"@type" : @"messageSenderChat", @"chat_id" : @(self.chatId)};
	return nil;
}

- (NSString *)selectedMediaKind {
	return TGProfileSelectedTabKind(self.storedMediaKind, [self currentMediaTabs]);
}

- (BOOL)showsSavedMessages {
	return self.chatId && self.chatId == [[TGProfileStore shared] savedMessagesChatId] &&
			self.onSearchTapped != nil;
}

- (NSArray *)selectedMediaRows {
	NSString *kind = [self selectedMediaKind];
	NSArray *rows = @[];
	if ([kind isEqualToString:@"media"])   rows = TGProfileMediaSplitFilter(self.photos ?: @[], self.mediaFilterIndex);
	else if (TGProfileTabFilter(kind)) rows = [self valueForKey:[self.class listKeyForKind:kind]] ?: @[];
	else if ([kind isEqualToString:@"members"]) rows = self.members ?: @[];
	else if ([kind isEqualToString:@"previews"]) rows = self.botPreviews ?: @[];
	else if ([kind isEqualToString:@"groups"])  rows = self.groupsInCommon ?: @[];
	else if ([kind isEqualToString:@"archive"]) rows = self.archivedStories ?: @[];
	else if ([kind isEqualToString:@"stories"]) rows = (self.storyAlbumId ? self.albumStories : self.stories) ?: @[];
	else if ([kind isEqualToString:@"gifts"])   rows = (self.giftCollectionId ? self.collectionGifts : self.gifts) ?: @[];
	else if ([kind isEqualToString:@"similar"]) rows = self.similarChatIds ?: @[];
	return TGProfileMediaRowsMatchingQuery(rows, self.mediaSearchQuery, kind);
}

- (UISearchBar *)ensureMediaSearchBar {
	if (self.mediaSearchBar)
		return self.mediaSearchBar;
	UISearchBar *bar = [[UISearchBar alloc] initWithFrame:
			CGRectMake(0, 0, self.view.bounds.size.width,
					TGMetricSearchBarHeight)];
	bar.delegate = self;
	bar.placeholder = TGLocalized(@"Search");
	bar.autocorrectionType = UITextAutocorrectionTypeNo;
	bar.autocapitalizationType = UITextAutocapitalizationTypeNone;
	[[TGTheme shared] styleSearchBar:bar];
	self.mediaSearchBar = bar;
	return bar;
}

- (void)mediaSearchTapped {
	self.mediaSearchActive = YES;
	self.mediaSearchQuery = nil;
	UISearchBar *bar = [self ensureMediaSearchBar];
	bar.text = @"";
	bar.showsCancelButton = YES;
	[self updateNavigationItem];
	[self rebuildSections];
	[self.tableView layoutIfNeeded];
	NSInteger index = [self mediaSectionIndex];
	if (index >= 0){
		CGRect header = [self.tableView rectForSection:index];
		[self.tableView setContentOffset:CGPointMake(0, header.origin.y)
								animated:NO];
	}
	[bar performSelector:@selector(becomeFirstResponder) withObject:nil
			 afterDelay:0];
}

- (void)endMediaSearch {
	self.mediaSearchActive = NO;
	self.mediaSearchQuery = nil;
	self.mediaSearchBar.text = @"";
	self.mediaSearchBar.showsCancelButton = NO;
	[self.mediaSearchBar resignFirstResponder];
	[self updateNavigationItem];
	[self rebuildSections];
}

#pragma mark - search bar

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
	self.mediaSearchQuery = [searchText stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	[self rebuildSections];
	if (self.mediaSearchActive && !searchBar.isFirstResponder)
		[searchBar performSelector:@selector(becomeFirstResponder)
					   withObject:nil afterDelay:0];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
	[searchBar resignFirstResponder];
}

- (void)searchBarCancelButtonClicked:(UISearchBar *)searchBar {
	[self endMediaSearch];
}

#pragma mark - media content

- (void)downloadMediaImage:(NSNumber *)fileId {
	if (![fileId isKindOfClass:NSNumber.class] || fileId.integerValue <= 0)
		return;
	if (self.mediaImages[fileId])
		return;
	if ([self.thumbnailsRequested containsObject:fileId])
		return;
	[self.thumbnailsRequested addObject:fileId];
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] downloadFile:fileId.integerValue
						   priority:TGDownloadPriorityOnScreen
						 completion:^(NSString *path){
		if (!path.length)
			return;
		UIImage *image = [TGIcons decodedImageAtPath:path
				fittingSize:CGSizeMake(TGMetricProfilePhotoSide,
						TGMetricProfilePhotoSide)
						 fill:YES
						scale:[UIScreen mainScreen].scale];
		if (!image) {
			NSData *raw = [NSData dataWithContentsOfFile:path];
			if (raw.length >= 2) {
				const uint8_t *bytes = (const uint8_t *)raw.bytes;
				if (bytes[0] == 0x1f && bytes[1] == 0x8b) {
					NSData *json = TGLottieGunzip(raw);
					TGTLottie *anim = json ? TGTLottieCreate(json, path.lastPathComponent) : NULL;
					if (anim) {
						CGFloat scale = [UIScreen mainScreen].scale;
						CGFloat px = TGMetricProfilePhotoSide * scale;
						CGImageRef cg = TGTLottieRender(anim, 0, CGSizeMake(px, px));
						if (cg) {
							image = [UIImage imageWithCGImage:cg scale:scale orientation:UIImageOrientationUp];
							CGImageRelease(cg);
						}
						TGTLottieFree(anim);
					}
				} else if ([path.pathExtension.lowercaseString isEqualToString:@"webm"]) {
					image = [TGWebMDecoder firstFrameFromFile:path];
				}
			}
		}
		if (!image)
			return;
		dispatch_async(dispatch_get_main_queue(), ^{
			TGProfileViewController *me = weakSelf;
			if (!me)
				return;
			me.mediaImages[fileId] = image;
			[me reloadTableDebounced];
			[me.giftPicker rebuildSections];
			for (NSDictionary *g in me.gifts) {
				NSNumber *tid = [g[@"isCollectible"] boolValue]
						? (g[@"modelThumbFileId"] ?: g[@"modelStickerFileId"])
						: (g[@"thumbFileId"] ?: g[@"stickerFileId"]);
				if ([tid isEqual:fileId]) {
					[me buildHeader];
					break;
				}
			}
		});
	}];
}

- (UIImage *)imageForItem:(NSDictionary *)item storyKind:(BOOL)storyKind {
	NSNumber *fileId = storyKind
			? (item[@"thumbPhotoId"] ?: item[@"photoId"])
			: (item[@"photoId"] ?: item[@"thumbPhotoId"] ?: item[@"albumCoverId"]);
	if (![fileId isKindOfClass:NSNumber.class] || fileId.integerValue <= 0)
		return nil;
	UIImage *cached = self.mediaImages[fileId];
	if (cached)
		return cached;
	[self downloadMediaImage:fileId];
	return nil;
}

- (NSDictionary *)storyTileForItem:(NSDictionary *)item index:(NSInteger)index {
	NSMutableDictionary *tile = [NSMutableDictionary dictionary];
	UIImage *image = [self imageForItem:item storyKind:YES];
	if (image)
		tile[TGGridItemImage] = image;
	if (self.isOwnProfile){
		__weak typeof(self) weakSelf = self;
		tile[TGGridItemHold] = ^{ [weakSelf handleStoryHoldAtIndex:index]; };
	}
	return tile;
}

- (NSDictionary *)photoTileForItem:(NSDictionary *)item {
	NSMutableDictionary *tile = [NSMutableDictionary dictionary];
	UIImage *image = [self imageForItem:item storyKind:NO];
	if (image)
		tile[TGGridItemImage] = image;
	if ([item[@"kind"] isEqualToString:@"messageVideo"]) {
		NSString *dur = TGProfileDurationText(item[@"duration"]);
		if (dur.length)
			tile[TGGridItemCaption] = dur;
	}
	return tile;
}

- (NSDictionary *)giftTileForItem:(NSDictionary *)tile {
	NSMutableDictionary *item = [NSMutableDictionary dictionary];
	BOOL collectible = [tile[@"isCollectible"] boolValue];
	NSString *emoji = tile[@"emoji"];
	if ([emoji isKindOfClass:NSString.class] && emoji.length)
		item[TGGridItemEmoji] = emoji;
	NSNumber *thumbId = collectible
			? (tile[@"modelThumbFileId"] ?: tile[@"modelStickerFileId"])
			: (tile[@"thumbFileId"] ?: tile[@"stickerFileId"]);
	UIImage *image = [thumbId isKindOfClass:NSNumber.class]
			? self.mediaImages[thumbId] : nil;
	if (image)
		item[TGGridItemImage] = image;
	else if ([thumbId isKindOfClass:NSNumber.class])
		[self downloadMediaImage:thumbId];
	if (collectible)
		item[TGGridItemCaption] = [NSString stringWithFormat:@"#%ld",
				(long)[tile[@"number"] integerValue]];
	else {
		NSInteger stars = [tile[@"starCount"] integerValue];
		item[TGGridItemCaption] = TGLocalizedPluralValue(
				@"%@ Star", @"%@ Stars",
				[NSString stringWithFormat:@"%ld", (long)stars], stars);
	}
	if ([self managesGifts]){
		__weak typeof(self) weakSelf = self;
		item[TGGridItemHold] = ^{ [weakSelf giftHeld:tile]; };
	}
	return item;
}

/// The rows under the selected tab. Grids chunk their list into three tiles a
/// line; the list panes use the shared picture row, and groups are people.
- (NSArray *)mediaContentRows {
	NSString *kind = [self selectedMediaKind];
	NSArray *items = [self selectedMediaRows];
	if (!kind)
		return @[];

	if ([self selectedTabIsGrid]){
		__weak typeof(self) weakSelf = self;
		BOOL giftKind = [kind isEqualToString:@"gifts"];
		BOOL storyKind = TGProfileTabIsStories(kind);
		NSMutableArray *allRows = [NSMutableArray array];
		NSDictionary *innerStrip = [self innerStripForKind:kind];
		if (innerStrip)
			[allRows addObject:innerStrip];
		if ([kind isEqualToString:@"media"] && items.count) {
			NSArray *filterLabels = @[@"All", @"Photos", @"Videos"];
			NSString *filterTitle = [NSString stringWithFormat:@"%@: %@", TGLocalized(@"Filter"),
					TGLocalized(filterLabels[(NSUInteger)(self.mediaFilterIndex % 3)])];
			[allRows addObject:TGTapRow(filterTitle, self.mediaSelecting ? TGLocalized(@"Done") : TGLocalized(@"Select"), ^{
				TGProfileViewController *me = weakSelf;
				if (!me) return;
				[TGAlertSheet showChoices:@[@"All Media", @"Photos Only", @"Videos Only",
											me.mediaSelecting ? @"Cancel Selection" : @"Select Items",
											@"Show Calendar"]
									title:nil destructiveIndex:-1 inView:me.view
								 onChoice:^(NSInteger choice){
					if (choice >= 0 && choice <= 2) {
						me.mediaFilterIndex = choice;
					} else if (choice == 3) {
						[me toggleMediaSelection];
						return;
					} else if (choice == 4) {
						[me openMediaCalendarForKind:kind];
						return;
					}
					[me rebuildSections];
				}];
			})];
		}
		NSArray *monthGroups = (!giftKind && !storyKind && ![kind isEqualToString:@"previews"] && !self.mediaSearchActive)
				? TGProfileGroupItemsByMonth(items) : @[@{@"title" : @"", @"items" : items}];
		for (NSDictionary *group in monthGroups) {
			NSString *monthTitle = group[@"title"];
			NSArray *groupItems = group[@"items"];
			if (monthTitle.length)
				[allRows addObject:TGSubtitleRow(monthTitle, nil, nil)];
			NSArray *chunked = TGProfileGridRowModels(groupItems, 3,
					^NSDictionary *(NSInteger index){
				TGProfileViewController *me = weakSelf;
				NSDictionary *item = groupItems[(NSUInteger)index];
				if (giftKind)
					return [me giftTileForItem:item];
				if (storyKind)
					return [me storyTileForItem:item index:index];
				NSMutableDictionary *tile = [[me photoTileForItem:item] mutableCopy];
				if (me.mediaSelecting) {
					NSNumber *mid = item[@"id"];
					tile[TGGridItemChecked] = @(mid && [me.selectedMediaIds containsObject:mid]);
				}
				return tile;
			}, ^(NSInteger index){
				TGProfileViewController *me = weakSelf;
				if (!me) return;
				if (me.mediaSelecting) {
					[me toggleSelectedMediaId:groupItems[(NSUInteger)index][@"id"]];
					return;
				}
				NSInteger globalIdx = (NSInteger)[items indexOfObjectIdenticalTo:groupItems[(NSUInteger)index]];
				[me openMediaGridItemAtIndex:(globalIdx != NSNotFound ? globalIdx : index) kind:kind];
			});
			[allRows addObjectsFromArray:chunked];
		}
		if (giftKind && self.giftCollectionId && self.collectionGifts && !items.count){
			[allRows addObject:TGEmptyPaneRow([self managesGifts]
					? @"Add some gifts to this collection." : @"No Matching Gifts")];
			NSInteger collectionId = self.giftCollectionId;
			if ([self managesGifts])
				[allRows addObject:TGActionRow(@"Add to Collection",
						^{ [weakSelf addGiftsToCollection:collectionId]; })];
		}
		[allRows addObjectsFromArray:[self mediaSelectionActionRowsForKind:kind]];
		if (allRows.count)
			return allRows;
		// An answered empty pane says so rather than looking frozen.
		if (TGProfileTabIsStories(kind) &&
				[self.loadedMediaKinds containsObject:kind]){
			BOOL archive = [kind isEqualToString:@"archive"];
			NSMutableArray *empty = [NSMutableArray array];
			// D4: the pane's empty state, not a grey bold row.
			[empty addObject:TGEmptyPaneRow(archive ? @"No Archived Stories"
					: @"No posted stories")];
			if (!archive && self.isOwnProfile)
				[empty addObject:TGActionRow(TGLocalized(@"Add Story"),
						^{ [weakSelf addStoryTapped]; })];
			return empty;
		}
		return @[];
	}

	NSMutableArray *rows = [NSMutableArray array];
	__weak typeof(self) weakSelf = self;
	if ([kind isEqualToString:@"members"])
		return TGProfileMemberRows(items, self.canInvite ? ^{ [weakSelf addMemberTapped]; } : nil,
				^(NSNumber *index){
			TGProfileViewController *me = weakSelf;
			if (index.unsignedIntegerValue < me.members.count)
				[TGGroupMemberActions openProfileForMember:me.members[index.unsignedIntegerValue] from:me];
		});
	BOOL selectable = TGProfileTabFilter(kind) != nil && items.count;
	if (selectable)
		[rows addObject:TGActionRow(self.mediaSelecting ? TGLocalized(@"Done")
				: TGLocalized(@"Select"), ^{ [weakSelf toggleMediaSelection]; })];
	for (NSUInteger index = 0; index < items.count; index++){
		NSDictionary *m = items[index];
		NSMutableDictionary *row = nil;
		if ([kind isEqualToString:@"files"]){
			NSString *name = [m[@"docName"] length] ? m[@"docName"]
					: TGLocalized(@"File");
			NSString *detail = TGProfileJoin(TGProfileFileSizeText(m[@"docSize"]),
					TGProfileShortDate(m[@"date"]));
			row = TGPictureRow(name, detail, ^{ [weakSelf openMediaRow:(NSInteger)index]; });
			row[TGRowRawTitle] = @YES;
			row[TGRowRawDetail] = @YES;
			row[TGRowPictureImage] = [TGIcons document];
		} else if ([kind isEqualToString:@"voice"]){
			BOOL videoNote = [m[@"kind"] isEqualToString:@"messageVideoNote"];
			NSString *detail = TGProfileJoin(TGProfileDurationText(m[@"duration"]),
					TGProfileShortDate(m[@"date"]));
			row = TGPictureRow(videoNote ? TGLocalized(@"Video message")
					: TGLocalized(@"Voice message"), detail,
					^{ [weakSelf openMediaRow:(NSInteger)index]; });
			row[TGRowRawTitle] = @YES;
			row[TGRowRawDetail] = @YES;
			if (videoNote){
				row[TGRowPictureGlyph] = @"video";
				row[TGRowPictureGlyphColour] = [[TGTheme shared] accentColour];
			} else {
				row[TGRowPictureImage] = [TGIcons microphone];
			}
			if (self.playingVoiceId == [m[@"id"] longLongValue])
				row[TGRowTitleColour] = [[TGTheme shared] accentColour];
		} else if ([kind isEqualToString:@"music"]){
			NSString *title = [m[@"audioTitle"] length] ? m[@"audioTitle"]
					: ([m[@"docName"] length] ? m[@"docName"]
							: TGLocalized(@"Audio"));
			NSString *artist = [m[@"audioPerformer"] length]
					? m[@"audioPerformer"] : TGLocalized(@"Unknown artist");
			row = TGPictureRow(title, artist, ^{ [weakSelf openMediaRow:(NSInteger)index]; });
			row[TGRowRawTitle] = @YES;
			row[TGRowRawDetail] = @YES;
			row[TGRowHeight] = @(TGMetricTrackRow);
			NSNumber *coverId = [m[@"albumCoverId"] isKindOfClass:NSNumber.class]
					? m[@"albumCoverId"] : nil;
			UIImage *cover = coverId ? self.mediaImages[coverId] : nil;
			if (cover)
				row[TGRowPictureImage] = cover;
			else if (coverId)
				[self downloadMediaImage:coverId];
			else {
				row[TGRowPictureGlyph] = @"music";
				row[TGRowPictureGlyphColour] = [[TGTheme shared] secondaryTextColour];
			}
			NSString *duration = TGProfileDurationText(m[@"duration"]);
			if (duration.length)
				row[TGRowAccessory] = duration;
			TGMusicPlayer *player = [TGMusicPlayer shared];
			if (player.currentMessageId == [m[@"id"] longLongValue]){
				row[TGRowTitleColour] = [[TGTheme shared] accentColour];
				row[TGRowPictureImage] = TGProfileAudioArtwork(cover, player.playing);
			}
		} else if ([kind isEqualToString:@"links"]){
			NSString *domain = [self linkDomainForMessage:m];
			NSString *date = TGProfileShortDate(m[@"date"]);
			BOOL bare = !domain.length || [m[@"text"] hasPrefix:domain] ||
					[m[@"text"] hasPrefix:@"http"];
			NSString *title = bare ? (domain.length ? domain
					: TGLocalized(@"Link")) : m[@"text"];
			NSString *detail = bare || !date.length
					? (bare ? date : domain)
					: TGProfileJoin(domain, date);
			row = TGPictureRow(title, detail, ^{ [weakSelf openMediaRow:(NSInteger)index]; });
			row[TGRowRawTitle] = @YES;
			row[TGRowRawDetail] = @YES;
			row[TGRowPictureGlyph] = @"link";
			row[TGRowPictureGlyphColour] = [[TGTheme shared] secondaryTextColour];
		} else if ([kind isEqualToString:@"polls"]){
			row = TGPictureRow([m[@"pollQuestion"] length] ? m[@"pollQuestion"] : TGLocalized(@"Poll"),
					TGProfileShortDate(m[@"date"]), ^{ [weakSelf openMediaRow:(NSInteger)index]; });
			row[TGRowRawTitle] = @YES;
			row[TGRowRawDetail] = @YES;
			row[TGRowPictureGlyph] = @"poll";
			row[TGRowPictureGlyphColour] = [[TGTheme shared] secondaryTextColour];
		} else if ([kind isEqualToString:@"groups"]){
			int64_t chatId = [m[@"chatId"] longLongValue];
			row = TGPeerRow(@(chatId), m[@"title"] ?: TGLocalized(@"Group"), nil,
					^{ [weakSelf openMediaRow:(NSInteger)index]; });
			row[TGRowAccessory] = TGRowAccessoryDisclosure;
		} else if ([kind isEqualToString:@"similar"]){
			if (self.isBot){
				row = TGPeerRow(m[@"id"], TGProfileUserName(m), TGProfileFixedStatus(m),
						^{ [weakSelf openMediaRow:(NSInteger)index]; });
				row[TGRowAvatarUser] = @YES;
				row[TGRowAccessory] = TGRowAccessoryDisclosure;
				[rows addObject:row];
				continue;
			}
			int64_t chatId = [m[@"id"] longLongValue];
			NSInteger members = [m[@"members"] integerValue];
			NSString *detail = members > 0
					? TGLocalizedPlural(@"%d subscriber", @"%d subscribers",
							members)
					: TGLocalized(@"Channel");
			row = TGPeerRow(@(chatId), m[@"title"] ?: TGLocalized(@"Channel"),
					detail, ^{ [weakSelf openMediaRow:(NSInteger)index]; });
			row[TGRowAccessory] = TGRowAccessoryDisclosure;
		}
		if (row && selectable && self.mediaSelecting){
			// While selecting, a tap picks the row instead of opening it.
			NSNumber *mid = m[@"id"];
			if ([self.selectedMediaIds containsObject:mid]){
				row[TGRowAccessory] = @"✓";
				row[TGRowAccessoryColour] = [[TGTheme shared] accentColour];
			}
			row[TGRowTap] = [^{ [weakSelf toggleSelectedMediaId:mid]; } copy];
		}
		if (row)
			[rows addObject:row];
	}
	if (selectable)
		[rows addObjectsFromArray:[self mediaSelectionActionRowsForKind:kind]];
	if (!rows.count && TGProfileTabIsStories(kind) &&
			[self.loadedMediaKinds containsObject:kind]){
		[rows addObject:TGEmptyPaneRow([kind isEqualToString:@"archive"]
				? @"No Archived Stories" : @"No posted stories")];
	}
	return rows;
}

- (void)openMediaGridItemAtIndex:(NSInteger)index kind:(NSString *)kind {
	NSArray *rows = [self selectedMediaRows];
	if (index < 0 || index >= (NSInteger)rows.count)
		return;
	if (TGProfileTabIsStories(kind)){
		[self openStoryAtIndex:index];
		return;
	}
	if ([kind isEqualToString:@"gifts"]){
		[self openGift:rows[(NSUInteger)index]];
		return;
	}
	[TGMediaViewer presentItems:rows startAt:index inChat:self.chatId];
}

- (NSString *)linkDomainForMessage:(NSDictionary *)message {
	return TGProfileFirstURL(message[@"text"], message[@"entities"]).host.lowercaseString;
}

- (void)handleStoryHoldAtIndex:(NSInteger)index {
	NSArray *rows = [self selectedMediaRows];
	if (index < 0 || index >= (NSInteger)rows.count)
		return;
	NSDictionary *story = rows[(NSUInteger)index];
	BOOL posted = [story[@"isPostedToChatPage"] boolValue];
	NSMutableArray *choices = [NSMutableArray array];
	if ([story[@"canToggleIsPostedToChatPage"] boolValue])
		[choices addObject:(posted ? TGLocalized(@"Remove from Profile")
				: TGLocalized(@"Add to Profile"))];
	if ([story[@"canBeDeleted"] boolValue])
		[choices addObject:TGLocalized(@"Delete Story")];
	if (!choices.count)
		return;
	NSInteger deleteIndex = [choices indexOfObject:TGLocalized(@"Delete Story")];
	NSInteger destructiveIndex = (deleteIndex != NSNotFound) ? (NSInteger)deleteIndex
			: (posted ? 0 : -1);
	__weak typeof(self) weakSelf = self;
	[TGPresent showMenuTitles:choices destructiveIndex:destructiveIndex
			fromView:nil onController:self onChoice:^(NSInteger choice){
		if (choice < 0 || choice >= (NSInteger)choices.count)
			return;
		NSString *picked = choices[(NSUInteger)choice];
		if ([picked isEqualToString:TGLocalized(@"Delete Story")]){
			[[TGProfileStore shared] deleteStory:[story[@"storyId"] intValue]
								  fromChat:weakSelf.chatId
								completion:^(BOOL ok, NSString *error){
				TGProfileViewController *me = weakSelf;
				if (!me) return;
				if (!ok){
					[TGAlertSheet showMessage:(error ?: TGLocalized(@"An error occurred."))
										title:TGLocalized(@"Delete Story") inView:me.view];
					return;
				}
				[me reloadOwnStories];
			}];
		} else {
			[[TGProfileStore shared] toggleStory:(int32_t)[story[@"storyId"] intValue]
								  fromChat:weakSelf.chatId
						  postedToChatPage:!posted
								completion:^(BOOL ok, NSString *error){
				TGProfileViewController *me = weakSelf;
				if (!me) return;
				if (!ok){
					[TGAlertSheet showMessage:(error ?: TGLocalized(@"An error occurred."))
										title:TGLocalized(@"Stories") inView:me.view];
					return;
				}
				[me reloadOwnStories];
			}];
		}
	}];
}

- (void)reloadOwnStories {
	if (!self.isOwnProfile)
		return;
	for (NSString *kind in @[@"stories", @"archive"]){
		[self.loadedMediaKinds removeObject:kind];
		[self fetchMediaForKind:kind];
	}
}

- (void)openStoryAtIndex:(NSInteger)index {
	NSArray *rows = [self selectedMediaRows];
	if (index < 0 || index >= (NSInteger)rows.count)
		return;
	TGStoryViewerViewController *viewer = [[TGStoryViewerViewController alloc]
			initWithChatId:self.chatId
					 title:self.name ?: TGLocalized(@"Stories")
				   stories:rows
				startIndex:index
				 canManage:self.chatId == [[TGProfileStore shared] savedMessagesChatId]];
	UINavigationController *nav = [TGPresent presentModal:viewer kind:TGModalBare from:self];
	nav.navigationBar.barStyle = UIBarStyleBlack;
	nav.navigationBar.translucent = YES;
}

- (void)loadMoreMediaForCurrentTab {
	if (self.isLoadingMoreMedia) return;
	NSString *kind = [self selectedMediaKind];
	if ([kind isEqualToString:@"gifts"]) {
		NSInteger collectionId = self.giftCollectionId;
		NSString *offset = collectionId ? self.collectionNextOffset : self.giftsNextOffset;
		if (!offset.length)
			return;
		NSDictionary *owner = [self giftOwnerSenderId];
		if (!owner)
			return;
		self.isLoadingMoreMedia = YES;
		__weak typeof(self) weakProfile = self;
		[[TGProfileStore shared] giftsForOwner:owner inCollection:collectionId offset:offset completion:^(NSArray *more, NSString *nextOffset, NSInteger totalCount){
			dispatch_async(dispatch_get_main_queue(), ^{
				TGProfileViewController *me = weakProfile;
				if (!me) return;
				me.isLoadingMoreMedia = NO;
				if (collectionId) {
					if (me.giftCollectionId != collectionId)
						return;
					me.collectionNextOffset = nextOffset;
					me.collectionGifts = [me.collectionGifts ?: @[] arrayByAddingObjectsFromArray:more ?: @[]];
					[me reloadTableDebounced];
					return;
				}
				me.giftsNextOffset = nextOffset;
				if (totalCount > 0)
					me.mediaCounts[@"gifts"] = @(totalCount);
				if (more.count) {
					NSMutableArray *combined = [NSMutableArray arrayWithArray:me.gifts ?: @[]];
					[combined addObjectsFromArray:more];
					me.gifts = combined;
					[me reloadTableDebounced];
				}
			});
		}];
		return;
	}

	if ([kind isEqualToString:@"members"]) {
		[self loadMoreMembers];
		return;
	}
	if ([kind isEqualToString:@"stories"]) {
		[self loadMoreStories];
		return;
	}

	NSString *filter = TGProfileTabFilter(kind);
	NSString *listKey = [self.class listKeyForKind:kind];
	NSArray *currentList = filter ? [self valueForKey:listKey] : nil;
	if (!currentList.count) return;
	int64_t lastId = [currentList.lastObject[@"id"] longLongValue];
	if (!lastId) return;
	self.isLoadingMoreMedia = YES;
	__weak typeof(self) weakProfile = self;
	[[TGProfileStore shared] mediaInChat:self.chatId topic:self.topicId filter:filter fromMessageId:lastId
								  offset:0 limit:60 completion:^(NSArray *more){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGProfileViewController *me = weakProfile;
			if (!me) return;
			me.isLoadingMoreMedia = NO;
			if (!more.count) return;
			[me setValue:TGMediaPageAppending([me valueForKey:listKey], more) forKey:listKey];
			[me reloadTableDebounced];
		});
	}];
}

#pragma mark - selection and calendar

- (void)toggleMediaSelection {
	self.mediaSelecting = !self.mediaSelecting;
	if (!self.selectedMediaIds)
		self.selectedMediaIds = [NSMutableSet set];
	if (!self.mediaSelecting)
		[self.selectedMediaIds removeAllObjects];
	[self rebuildSections];
}

- (void)toggleSelectedMediaId:(NSNumber *)messageId {
	if (!messageId)
		return;
	if (!self.selectedMediaIds)
		self.selectedMediaIds = [NSMutableSet set];
	if ([self.selectedMediaIds containsObject:messageId])
		[self.selectedMediaIds removeObject:messageId];
	else
		[self.selectedMediaIds addObject:messageId];
	[self rebuildSections];
}

/// Official's selection bar in shared media: Forward and Delete for what is
/// picked, on every message tab, not only the grid.
- (NSArray *)mediaSelectionActionRowsForKind:(NSString *)kind {
	if (!self.mediaSelecting || !self.selectedMediaIds.count)
		return @[];
	__weak typeof(self) weakSelf = self;
	NSArray *ids = [[self.selectedMediaIds allObjects] sortedArrayUsingSelector:@selector(compare:)];
	NSString *count = [NSString stringWithFormat:@" (%lu)", (unsigned long)ids.count];
	return @[
		TGActionRow([TGLocalized(@"Forward") stringByAppendingString:count], ^{
			TGProfileViewController *me = weakSelf;
			if (!me) return;
			TGForwardPicker *picker = [[TGForwardPicker alloc] init];
			picker.sourceChatId = me.chatId;
			int64_t fromChat = me.chatId;
			picker.onPicked = ^(int64_t toChat){
				[[TGMessageStore shared] forwardMessages:ids fromChat:fromChat toChat:toChat];
			};
			[TGPresent presentModal:picker kind:TGModalForm from:me];
			[me toggleMediaSelection];
		}),
		TGRedRow([TGLocalized(@"Delete") stringByAppendingString:count], ^{
			TGProfileViewController *me = weakSelf;
			if (!me) return;
			[[TGSendStore shared] deleteMessages:ids inChat:me.chatId revoke:NO];
			[me toggleMediaSelection];
			[me.loadedMediaKinds removeObject:kind];
			[me fetchMediaForKind:kind];
		}),
	];
}

/// Show Calendar: the grid restarts at the picked day and pages older from
/// there, as official's calendar scrolls the pane to it.
- (void)openMediaCalendarForKind:(NSString *)kind {
	NSString *filter = TGProfileTabFilter(kind);
	if (!filter)
		return;
	TGMediaCalendarViewController *calendar =
			[[TGMediaCalendarViewController alloc] initWithChatId:self.chatId filter:filter];
	__weak typeof(self) weakSelf = self;
	calendar.onPickMessage = ^(int64_t messageId){
		[[TGProfileStore shared] mediaInChat:weakSelf.chatId filter:filter
				aroundMessageId:messageId completion:^(NSArray *messages){
			TGProfileViewController *me = weakSelf;
			if (!me || !messages.count)
				return;
			[me setValue:messages forKey:[me.class listKeyForKind:kind]];
			[me reloadTableDebounced];
		}];
	};
	calendar.hidesBottomBarWhenPushed = YES;
	[TGPresent openController:calendar from:self];
}

- (void)loadMoreMembers {
	NSUInteger held = self.members.count;
	if (!held || (NSInteger)held >= self.memberCount || self.membersEnded)
		return;
	self.isLoadingMoreMedia = YES;
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] membersOfChat:self.chatId offset:(NSInteger)held limit:50 completion:^(NSArray *more){
		TGProfileViewController *me = weakSelf;
		if (!me) return;
		me.isLoadingMoreMedia = NO;
		// A reload in between already replaced the list this page follows.
		if (me.members.count != held) return;
		me.members = TGMediaPageAppending(me.members, more);
		// The count includes people the server will not list.
		me.membersEnded = me.members.count == held;
		[me reloadTableDebounced];
	}];
}

- (void)loadMoreStories {
	NSInteger albumId = self.storyAlbumId;
	NSArray *held = albumId ? self.albumStories : self.stories;
	// A short first page is the whole list.
	if (!held.count || self.endedStoryList == held || held.count < (albumId ? 60 : 20))
		return;
	self.isLoadingMoreMedia = YES;
	__weak typeof(self) weakSelf = self;
	void (^append)(NSArray *) = ^(NSArray *more){
		TGProfileViewController *me = weakSelf;
		if (!me) return;
		me.isLoadingMoreMedia = NO;
		if (me.storyAlbumId != albumId || (albumId ? me.albumStories : me.stories) != held)
			return;
		NSArray *all = TGStoriesAppending(held, more);
		if (all.count == held.count){
			me.endedStoryList = held;
			return;
		}
		if (albumId)
			me.albumStories = all;
		else
			me.stories = all;
		[me reloadTableDebounced];
	};
	if (albumId){
		[[TGStoryStore shared] storiesInAlbum:(int32_t)albumId inChat:self.chatId offset:(NSInteger)held.count
				limit:60 completion:^(NSArray *more, NSString *error){ append(more); }];
		return;
	}
	// Pinned stories stand first whatever their age, so the last one, not the
	// oldest, is where the page ended.
	[[TGProfileStore shared] storiesForChat:self.chatId
			after:[held.lastObject[@"storyId"] longLongValue] completion:append];
}

@end
