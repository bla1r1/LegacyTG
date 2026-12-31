#import "TGAppActivity.h"
#import "TGCustomEmojiStore.h"
#import "TGLocalization.h"
#import "TGNameWithStatus.h"
#import "TGChatListViewControllerInternal.h"
#import "TGPerf.h"
#import "TGStatusText.h"
#import "TGStyle.h"
#import "TGAlertSheet.h"
#import "TGPeerStore.h"
#import "TGGroupStore.h"
#import "TGDateFormat.h"
#import "TGOptions.h"
#import "TGStoryViewerViewController.h"
#import "TGStoryComposerViewController.h"
#import "TGProfileViewController.h"
#import "TGPasscode.h"
#import "TGPasscodeViewController.h"
#import "TGChatListRowGeometry.h"
#import "TGUIFormat.h"
#import "TGRowCell.h"
#import "TGRows.h"


/// Archive, notice, Saved Messages: the most -headerRows gives.
static const NSInteger kMaxHeaderRows = 3;

@implementation TGChatListViewController (TGChatListTable)

#pragma mark - table data
/// Pictures are loaded by TGPeerStore as rows ask for them; there is no
/// separate window pass to keep in step with the table any more.
- (void)fetchMissingAvatars {
}

/// Today shows the time, this week the weekday, older the date - as clients do.
static NSString *TGChatDate(NSTimeInterval unix) {
	return TGUIFormatChatDate(unix, TGOptionNow());
}

/// Saved Messages has a row of its own above the list, so leaving it among the
/// chats as well would show it twice.
- (NSArray *)visibleChats {
	if (self.searchResults)
		return self.searchResults;

	NSMutableArray *chats = [NSMutableArray array];

	BOOL hideSaved = [[self headerRows] containsObject:@"saved"];
	int64_t saved = hideSaved ? [[TGChatListStore shared] savedMessagesChatId] : 0;
	for (NSDictionary *c in self.chats){
		int64_t chatId = [c[@"id"] longLongValue];
		if (chatId == saved || chatId == self.chatPendingDeletion)
			continue;
		[chats addObject:c];
	}
	return chats;
}

/// Fills the strip whether it is the header's expanded row or a table cell.
- (void)configureStoriesCell:(TGStoryStripRowCell *)strip {
	NSMutableArray *display = [NSMutableArray array];
	NSDictionary *own = nil;
	for (NSDictionary *row in self.storyRows){
		if ([row[@"isOwn"] boolValue]){
			own = row;
			continue;
		}
		NSMutableDictionary *copy = [row mutableCopy];
		int64_t peerId = [row[@"chatId"] longLongValue];
		UIImage *picture = peerId
				? [[TGPeerStore shared] cachedAvatarForPeer:peerId
													   side:TGMetricStoryAvatar]
				: nil;
		if (picture)
			copy[@"avatarImage"] = picture;
		[display addObject:copy];
	}
	int64_t myId = [[TGChatListStore shared].me[@"id"] longLongValue];
	NSMutableDictionary *mine = [own mutableCopy] ?: [NSMutableDictionary dictionary];
	mine[@"title"] = TGLocalized(@"My Story");
	mine[@"isOwn"] = @YES;
	mine[@"userId"] = @(myId);
	if (!mine[@"chatId"])
		mine[@"chatId"] = @([[TGChatListStore shared] savedMessagesChatId] ?: myId);
	UIImage *ownPicture = myId
			? [[TGPeerStore shared] cachedAvatarForPeer:myId
												   side:TGMetricStoryAvatar]
			: nil;
	if (ownPicture)
		mine[@"avatarImage"] = ownPicture;

	NSMutableDictionary *stripRow = TGStoryStripRow(display, mine);
	__weak typeof(self) weakSelf = self;
	stripRow[TGRowStoryAdd] = ^{ [weakSelf openStoryComposer]; };
	stripRow[TGRowStoryMore] = ^{ [weakSelf openStoriesMenu]; };
	stripRow[TGRowStoryMyTap] = ^{
		TGChatListViewController *me = weakSelf;
		if (!me) return;
		if ([own[@"stories"] count])
			[me showStoryRow:own];
		else
			[me openStoryComposer];
	};
	stripRow[TGRowStoryMyHold] = ^{ [weakSelf openStoriesMenu]; };
	stripRow[TGRowStoryTap] = ^(NSDictionary *row){ [weakSelf showStoryRow:row]; };
	stripRow[TGRowStoryHold] = ^(NSDictionary *row){ [weakSelf runStoryRowMenu:row]; };
	[strip configureWithRow:stripRow];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
	// Asked for every chat of the account on every reload.
	if (indexPath.row >= kMaxHeaderRows)
		return kRowHeight;
	NSArray *header = self.searchResults ? nil : [self headerRows];
	if (indexPath.row < (NSInteger)header.count && [header[indexPath.row] isEqualToString:@"notice"])
		return [TGRowCell heightForRow:[self noticeRow] inTableView:tableView];
	return kRowHeight;
}

/// The notice as a shared row: title, the official sentence under it, and a
/// close glyph when official lets it be dismissed.
- (NSDictionary *)noticeRow {
	NSDictionary *notice = TGChatListNotice([TGChatListStore shared].suggestedActions);
	if (!notice)
		return TGSubtitleRow(@"", @"", nil);
	NSDictionary *action = notice[@"action"];
	NSMutableDictionary *row = [([notice[@"closable"] boolValue]
			? TGButtonRow(notice[@"title"], notice[@"text"], nil, ^{
				[[TGChatListStore shared] hideSuggestedAction:action];
			}, nil)
			: TGSubtitleRow(notice[@"title"], notice[@"text"], nil)) mutableCopy];
	if ([notice[@"closable"] boolValue])
		row[TGRowAccessoryImage] = [TGIcons glyphNamed:@"close"
				colour:[[TGTheme shared] secondaryTextColour] side:TGMetricMenuGlyph];
	// Official wraps the sentence in grey; it is not a link.
	row[TGRowDetailLines] = @3;
	row[TGRowDetailColour] = [[TGTheme shared] secondaryTextColour];
	// The shared cell sizes one line of detail; this one wraps, so the row
	// is measured here: a bold title line over the subhead-sized sentence,
	// as the subtitle cell draws them.
	CGFloat width = self.tableView.bounds.size.width - TGDoubled(TGMetricPadLarge)
			- ([notice[@"closable"] boolValue] ? TGMetricMenuGlyph + TGMetricPadLarge : TGMetricZero);
	CGFloat detail = [notice[@"text"] sizeWithFont:TGFontSubhead()
			constrainedToSize:CGSizeMake(width, CGFLOAT_MAX)
			lineBreakMode:NSLineBreakByWordWrapping].height;
	row[TGRowHeight] = @(ceilf(TGFontBodyStrong().lineHeight + detail) + TGDoubled(TGMetricPadMedium));
	return row;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	if (self.searchResults)
		return self.searchResults.count;
	return [self visibleChats].count + [self headerRows].count;
}

- (void)reloadVisibleRows {
	// Off screen (a chat pushed over the list) every status update rebuilt the
	// rows nobody sees: ~2% of the main thread in a chat scroll on the iPod
	// touch 4. The list catches up once in viewWillAppear.
	if (!self.isViewLoaded || !self.view.window || TGAppInBackground()) {
		self.visibleRowsStale = YES;
		return;
	}
	[self drawChangedRows];
}

/// The header as the table was last told of it, while it holds the notice: the
/// one row that is no chat and has a height of its own.
- (NSString *)noticeMark {
	NSArray *header = [self headerRows];
	if (![header containsObject:@"notice"])
		return @"";
	NSDictionary *notice = TGChatListNotice([TGChatListStore shared].suggestedActions);
	return [NSString stringWithFormat:@"%@ %@ %@", [header componentsJoinedByString:@" "],
			notice[@"title"], notice[@"text"]];
}

/// The list as it is now, in the rows on screen. Under another screen they
/// wait for viewWillAppear, and the table is only told how many there are.
- (void)refreshRows {
	if (self.view.window) {
		[self drawChangedRows];
		return;
	}
	self.visibleRowsStale = YES;
	if ([self.tableView numberOfRowsInSection:0] !=
			[self tableView:self.tableView numberOfRowsInSection:0])
		[self.tableView reloadData];
}

/// Draws again only the rows on screen that changed. reloadData built all of
/// them for every chat that spoke: 100 to 450 ms of the iPod touch 4 each time.
- (void)drawChangedRows {
	UITableView *table = self.tableView;
	NSInteger had = [table numberOfRowsInSection:0];
	NSInteger count = [self tableView:table numberOfRowsInSection:0];
	NSString *mark = [self noticeMark];
	BOOL whole = self.searchResults || self.editingChats || table.editing ||
			![mark isEqualToString:self.noticeDrawn ?: @""] ||
			(had != count && (!self.view.window || table.dragging || table.decelerating));
	self.noticeDrawn = mark;
	self.visibleRowsStale = NO;
	BOOL redrawsEmoji = self.emojiPicturesCame;
	self.emojiPicturesCame = NO;
	if (whole) {
		[table reloadData];
		return;
	}
	// Rows are told apart by their place alone, so a longer list is new rows at
	// the end of the table and a shorter one is fewer.
	if (had != count) {
		NSMutableArray *tail = [NSMutableArray array];
		for (NSInteger i = MIN(had, count); i < MAX(had, count); i++)
			[tail addObject:[NSIndexPath indexPathForRow:i inSection:0]];
		BOOL animated = [UIView areAnimationsEnabled];
		[UIView setAnimationsEnabled:NO];
		[table beginUpdates];
		if (count > had)
			[table insertRowsAtIndexPaths:tail withRowAnimation:UITableViewRowAnimationNone];
		else
			[table deleteRowsAtIndexPaths:tail withRowAnimation:UITableViewRowAnimationNone];
		[table endUpdates];
		[UIView setAnimationsEnabled:animated];
	}
	NSArray *header = [self headerRows], *chats = [self visibleChats];
	for (NSIndexPath *path in [table indexPathsForVisibleRows]) {
		TGChatRowCell *cell = (TGChatRowCell *)[table cellForRowAtIndexPath:path];
		if (![cell isKindOfClass:TGChatRowCell.class])
			continue;
		NSMutableDictionary *row = [self chatRowAtIndex:path.row header:header chats:chats];
		// The row does not say that a picture it was waiting for is here.
		BOOL redraws = redrawsEmoji && (row[TGRowChatCustomEmoji] || row[TGRowChatStatusEmojiId]);
		if (!row || (!redraws && [cell showsRow:row]))
			continue;
		if (cell == self.swipeActionsCell)
			[self closeSwipeActionsAnimated:NO];
		row[TGRowChatLayout] = [TGChatRowCell accessoriesValueForRow:row width:table.bounds.size.width];
		[cell updateWithRow:row];
	}
	// As reloadData does: a selection belongs to the chat, not to its place.
	NSInteger active = [self activeChatRowIfPad];
	for (NSIndexPath *path in [table indexPathsForSelectedRows])
		if (path.row != active)
			[table deselectRowAtIndexPath:path animated:NO];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	double cellStart = TGPerfNow();
	NSMutableDictionary *row = [self chatRowAtIndex:indexPath.row header:[self headerRows]
			chats:[self visibleChats]];
	if (!row)
		return [TGRowCell cellForTableView:tableView row:[self noticeRow] rowIndex:0 totalRows:1];
	row[TGRowChatLayout] = [TGChatRowCell accessoriesValueForRow:row width:tableView.bounds.size.width];
	UITableViewCell *cell = [TGChatRowCell cellForTableView:tableView row:row];
	TGPerfReport("list cell", [row[TGRowTitle] UTF8String] ?: "", cellStart, 33.0);
	return cell;
}

/// What the row at `index` shows; nil for the notice, which is no chat.
- (NSMutableDictionary *)chatRowAtIndex:(NSInteger)index header:(NSArray *)header chats:(NSArray *)chats {
	if (index >= (NSInteger)header.count)
		return [self rowForChat:chats[index - header.count]];
	if ([header[index] isEqualToString:@"notice"])
		return nil;
	if ([header[index] isEqualToString:@"archive"]){
		NSArray *archived = [TGChatListStore shared].archivedChats;
		NSMutableDictionary *row = TGArchiveChatRow(TGLocalized(@"Archived Chats"),
				TGChatListArchiveText(archived));
		row[TGRowChatUnread] = @(TGChatListArchiveUnread(archived));
		row[TGRowChatMuted] = @YES;
		NSInteger ring = TGChatListArchiveStoryRing(archived);
		if (ring > 0)
			row[TGRowChatStoryRing] = @(ring);
		return row;
	}
	// Saved Messages reads like any chat (last message, date) once the
	// chat is loaded; the stock line only covers the first launch.
	NSDictionary *saved = TGChatListSavedChat(self.chats,
			[TGChatListStore shared].savedMessagesChatId);
	return saved ? [self rowForChat:saved] : TGSavedMessagesChatRow(TGLocalized(@"Saved Messages"),
			TGLocalized(@"Your own notes and forwards"));
}

- (NSMutableDictionary *)rowForChat:(NSDictionary *)c {
	NSMutableDictionary *row = TGChatRow(c, TGChatDate([c[@"date"] doubleValue]));

	int64_t cid = [c[@"id"] longLongValue];
	BOOL saved = [c[@"isSaved"] boolValue];
	// TDLib names the chat "Saved Messages" in English; the pack has it.
	if (saved)
		row[TGRowTitle] = TGLocalized(@"Saved Messages");
	if ([c[@"isForum"] boolValue] && cid){
		NSNumber *fkey = @(cid);
		NSString *topicsLine = self.forumTopicSummaries[fkey];
		if ([topicsLine isKindOfClass:NSString.class] && topicsLine.length){
			row[TGRowChatPreview] = topicsLine;
		} else if (!self.forumTopicSummaries[fkey]){
			if (!self.forumTopicSummaries)
				self.forumTopicSummaries = [NSMutableDictionary dictionary];
			self.forumTopicSummaries[fkey] = @"";
			__weak typeof(self) weakSelf = self;
			[[TGGroupStore shared] forumTopicsForChat:cid completion:^(NSArray *topics){
				dispatch_async(dispatch_get_main_queue(), ^{
					TGChatListViewController *me = weakSelf;
					if (!me || !topics.count)
						return;
					NSMutableArray *names = [NSMutableArray array];
					for (NSUInteger i = 0; i < MIN(topics.count, (NSUInteger)3); i++){
						NSString *name = topics[i][@"name"];
						if ([name isKindOfClass:NSString.class] && name.length)
							[names addObject:name];
					}
					if (names.count){
						me.forumTopicSummaries[fkey] = [names componentsJoinedByString:@" · "];
						[me reloadTableDebounced];
					}
				});
			}];
		}
	}
	UIImage *cached = saved ? nil : [[TGPeerStore shared] cachedAvatarForPeer:cid side:kAvatar];
	UIImage *photo = saved ? [TGIcons savedMessagesAvatarOfSide:kAvatar] : cached;
	if (!photo){
		NSString *title = c[@"title"] ?: @"";
		NSString *initials = [TGIcons initialsForTitle:title];
		photo = [TGIcons avatarWithInitials:initials
									   size:kAvatar
								   colourId:cid];
	}
	row[TGRowChatAvatarImage] = photo;
	// A cached avatar answers loadAvatarForPeer at once, and the reload it
	// asked for drew this cell again: reloadData about 12 times a second for
	// as long as the list was on screen.
	if (TGChatListNeedsAvatarLoad(saved, cid, cached != nil)){
		__weak typeof(self) weakSelf = self;
		[[TGPeerStore shared] loadAvatarForPeer:cid side:kAvatar
									completion:^(UIImage *image){
			if (image)
				[weakSelf reloadTableDebounced];
		}];
	}
	if (row[TGRowChatPreviewFileId] && !row[TGRowChatPreviewImage])
		[[TGChatListStore shared] loadPreviewImageForFileId:row[TGRowChatPreviewFileId]];

	// The cell asks the peer itself where a row does not say; said here, a
	// badge that comes with the peer's record makes the row a different one.
	TGPeer *peer = cid ? [[TGPeerStore shared] peerForId:cid] : nil;
	if (peer.verified)
		row[TGRowVerified] = @YES;
	if (peer.isPremium)
		row[TGRowPremium] = @YES;
	return row;
}

- (void)tableView:(UITableView *)tableView didDeselectRowAtIndexPath:(NSIndexPath *)indexPath {
	if (!self.editingChats)
		return;
	[self refreshEditToolbar];
	[self refreshListTitleView];
}

/// Edit also reorders the pinned chats: only a pinned row gets the move
/// handle, and the result is written as Telegram's whole pinned list.
- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)indexPath {
	if (!self.editingChats)
		return NO;
	NSInteger index = indexPath.row - (NSInteger)[self headerRows].count;
	NSArray *chats = [self visibleChats];
	return index >= 0 && index < (NSInteger)chats.count &&
			[chats[(NSUInteger)index][@"isPinned"] boolValue];
}

- (void)tableView:(UITableView *)tableView
		moveRowAtIndexPath:(NSIndexPath *)sourceIndexPath
			  toIndexPath:(NSIndexPath *)destinationIndexPath {
	NSInteger header = [self headerRows].count;
	NSArray *chats = [self visibleChats];
	NSInteger from = sourceIndexPath.row - header;
	NSInteger to = destinationIndexPath.row - header;
	if (from < 0 || from >= (NSInteger)chats.count || to < 0)
		return;
	NSMutableArray *pinned = [NSMutableArray array];
	for (NSDictionary *chat in chats)
		if ([chat[@"isPinned"] boolValue])
			[pinned addObject:chat];
	if (to >= (NSInteger)chats.count)
		to = (NSInteger)chats.count - 1;
	NSInteger pinnedTo = 0;
	for (NSInteger i = 0; i <= to && i < (NSInteger)chats.count; i++)
		if ([chats[(NSUInteger)i][@"isPinned"] boolValue])
			pinnedTo++;
	NSInteger pinnedFrom = [pinned indexOfObjectIdenticalTo:chats[(NSUInteger)from]];
	if (pinnedFrom == NSNotFound)
		return;
	if (pinnedTo > pinnedFrom)
		pinnedTo--;
	if (pinnedTo < 0)
		pinnedTo = 0;
	if (pinnedTo >= (NSInteger)pinned.count)
		pinnedTo = (NSInteger)pinned.count - 1;
	if (pinnedFrom == pinnedTo)
		return;
	NSDictionary *moved = pinned[(NSUInteger)pinnedFrom];
	[pinned removeObjectAtIndex:(NSUInteger)pinnedFrom];
	[pinned insertObject:moved atIndex:(NSUInteger)pinnedTo];
	NSMutableArray *ids = [NSMutableArray array];
	for (NSDictionary *chat in pinned)
		[ids addObject:chat[@"id"]];
	[[TGChatListStore shared] setPinnedChatIds:ids];
	__weak typeof(self) weakSelf = self;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)),
			dispatch_get_main_queue(), ^{ [weakSelf reload]; });
}


@end
