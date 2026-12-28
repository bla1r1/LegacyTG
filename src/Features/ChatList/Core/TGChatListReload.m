#import "TGCustomEmojiStore.h"
#import "TGPerformLater.h"
#import "TGLocalization.h"
#import "TGNameWithStatus.h"
#import "TGChatListViewControllerInternal.h"
#import "TGPerf.h"
#import "TGStatusText.h"
#import "TGStyle.h"
#import "TGAlertSheet.h"
#import "TGDateFormat.h"
#import "TGOptions.h"
#import "TGStoryViewerViewController.h"
#import "TGStoryComposerViewController.h"
#import "TGProfileViewController.h"
#import "TGPasscode.h"
#import "TGPasscodeViewController.h"
#import "TGChatListRowGeometry.h"
#import "TGChatParityModel.h"
#import "TGiPadSplitViewController.h"
#import "TGiPadSimulator.h"
#import "TGAppActivity.h"
#import "TGPresent.h"


// Height of the folder pill strip above the chat list (official-style tabs).




@implementation TGChatListViewController (TGChatListReload)

#pragma mark - reload and stories
- (void)applyFolderListFadeIfNeeded {
	if (!self.folderListFadePending)
		return;
	self.folderListFadePending = NO;
	CATransition *fade = [CATransition animation];
	fade.type = kCATransitionFade;
	fade.duration = TGAnimationDurationFast;
	[self.tableView.layer addAnimation:fade forKey:@"tg.folderList"];
}

/// Row of the chat open in the iPad detail pane, NSNotFound off the iPad.
- (NSInteger)activeChatRowIfPad {
	BOOL isPadMode = TGIsPad();
#if TG_DEV
	if ([[TGiPadSimulator shared] isActive]) isPadMode = YES;
#endif
	if (!isPadMode || self.editingChats)
		return NSNotFound;
	return TGChatListActiveRow([TGiPadSplitViewController shared].activeChatId,
			[[TGChatListStore shared] savedMessagesChatId], [self headerRows],
			[self visibleChats]);
}

- (void)reselectActiveChatIfPad {
	NSInteger row = [self activeChatRowIfPad];
	if (row == NSNotFound || row >= [self.tableView numberOfRowsInSection:0])
		return;
	NSIndexPath *ip = [NSIndexPath indexPathForRow:row inSection:0];
	if (![[self.tableView indexPathsForSelectedRows] containsObject:ip])
		[self.tableView selectRowAtIndexPath:ip animated:NO
				scrollPosition:UITableViewScrollPositionNone];
}

- (void)reload {
	self.changedSince = 0;
	// Behind the Home screen with Background Connection on, every chat that
	// spoke re-laid out the whole list for nobody. One reload on return
	// shows the same result.
	if (TGAppInBackground()){
		self.reloadStale = YES;
		return;
	}
	if (self.showsArchive){
		self.chats = [TGChatListStore shared].archivedChats;
		[self reloadStoriesIfNeeded];
		[self.tableView reloadData];
	[self reselectActiveChatIfPad];
#if TG_DEV
	id openRow = [[NSUserDefaults standardUserDefaults] objectForKey:@"TGOpenSwipeRow"];
	if (openRow && self.chats.count > [openRow integerValue]) {
		NSInteger rowIdx = [openRow integerValue];
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
			[self openSwipeActionsAtRow:rowIdx];
		});
	}
#endif
		[self reselectActiveChatIfPad];
		[self fetchMissingAvatars];
		return;
	}

	if (self.folderId != 0){
		NSInteger folder = self.folderId;
		__weak typeof(self) weakSelf = self;
		[[TGChatListStore shared] chatsInFolder:folder completion:^(NSArray *chats){
			// A late answer for a folder the user already left must not fill
			// the folder now on screen.
			if (!TGChatFolderAnswerStillWanted(folder, weakSelf.folderId))
				return;
			weakSelf.chats = chats;
			// An answer for a folder the user already left must not spend
			// the next switch's fade.
			[weakSelf applyFolderListFadeIfNeeded];
			[weakSelf reloadStoriesIfNeeded];
			[weakSelf.tableView reloadData];
			[weakSelf reselectActiveChatIfPad];
			[weakSelf fetchMissingAvatars];
		}];
		return;
	}

	// "All chats" means all of them: tdlib's chatListMain holds only the
	// chats with no folder, the rest lives behind chatListFolder requests.
	// The merge below fills the gap in the background.
	NSArray *baseChats = self.mergedChats ?: [TGChatListStore shared].chats;
	if (!baseChats.count && self.cachedChats.count)
		baseChats = self.cachedChats;
	// Once the live list is here the snapshot has done its job; keeping it
	// would let a logout or a cleared account bring the old rows back.
	if ([TGChatListStore shared].chats.count)
		self.cachedChats = @[];
	self.chats = baseChats;
	[self reloadStoriesIfNeeded];
	[self applyFolderListFadeIfNeeded];
	[self.tableView reloadData];
	[self reselectActiveChatIfPad];
#if TG_DEV
	id openRow = [[NSUserDefaults standardUserDefaults] objectForKey:@"TGOpenSwipeRow"];
	if (openRow && self.chats.count > [openRow integerValue]) {
		NSInteger rowIdx = [openRow integerValue];
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
			[self openSwipeActionsAtRow:rowIdx];
		});
	}
#endif
	// Parking lays the table out, so under an open chat every chat update built
	// a screen of cells nobody saw: 8% of the main thread in a chat scroll on
	// the iPod touch 4. viewWillAppear does both once.
	if (self.view.window){
		[self rebuildTableHeader];
		// The search field is a pull-down: Telegram opens on the stories row,
		// not on a search bar. Park past the header once the table has a real
		// height; a deliberate pull brings it back (scrollViewWillEndDragging).
		[self parkHeaderIfNeeded];
	} else {
		self.headerStale = YES;
	}
	[self fetchMissingAvatars];
	if ([TGChatListStore shared].chats.count)
		[self saveChatSnapshot:baseChats];
	[self mergeAllFolderChats];

	BOOL hasContent = ([self visibleChats].count > 0 || self.searchResults != nil || [self headerRows].count > 0);
	if ([TGChatListStore shared].chats.count || self.cachedChats.count || self.mergedChats.count)
		self.listAnswered = YES;
	if (!hasContent && !self.listAnswered) {
		// TDLib has not answered yet; an empty state now would be a guess.
		NSString *loading = TGLocalized(@"Loading...");
		if (!self.emptyView) {
			self.emptyView = [TGEmptyView emptyViewWithFrame:self.view.bounds
			                                           image:[TGIcons emptyChatsIllustration]
			                                           title:loading
			                                        subtitle:nil
			                                     buttonTitle:nil
			                                          target:nil
			                                          action:nil];
			[self.view addSubview:self.emptyView];
		} else if (![self.emptyView.titleLabel.text isEqualToString:loading]) {
			self.emptyView.titleLabel.text = loading;
		}
		self.emptyView.hidden = NO;
	} else if (!hasContent) {
		NSString *empty = self.showsArchive
				? TGLocalized(@"Archived Chats")
				: ([TGChatListStore shared].archivedChats.count
						? TGLocalized(@"All of your chats are archived.")
						: TGLocalized(@"You have no\nconversations yet."));
		NSString *emptySub = self.showsArchive
				? TGLocalized(@"Swipe left on any chat to archive it. Archived chats are muted and hidden from your main chat list.")
				: nil;
		// The "Loading..." view has a one-line title and no button; rebuild
		// rather than retitle it, or the two-line sentence clips.
		if (self.emptyView && ![self.emptyView.titleLabel.text isEqualToString:empty]) {
			[self.emptyView removeFromSuperview];
			self.emptyView = nil;
		}
		if (!self.emptyView) {
			self.emptyView = [TGEmptyView emptyViewWithFrame:self.view.bounds
			                                           image:[TGIcons emptyChatsIllustration]
			                                           title:empty
			                                        subtitle:emptySub
			                                     buttonTitle:(self.showsArchive ? nil : TGLocalized(@"Start Messaging"))
			                                          target:self
			                                          action:@selector(composeTapped)];
			[self.view addSubview:self.emptyView];
		}
		self.emptyView.hidden = NO;
	} else if (self.emptyView) {
		self.emptyView.hidden = YES;
	}
}

/// Chat list header rows. The archive strip sits below the pinned pills as
/// the first row of the list, and the initial scroll parks it behind the
/// pills band, so All chats opens clean and the strip needs a pull down.
/// The strip only joins once the list holds enough rows to park it: a bare
/// start (archive row drawn over an empty list) parks nothing and the strip
/// would sit there for the whole load.
- (NSArray *)headerRows {
	if (self.searchResults || self.showsArchive || self.folderId != 0)
		return @[];
	NSMutableArray *rows = [NSMutableArray array];
	// The archive goes first so the park can hide it with the search field;
	// below a notice it would stay on screen at every launch.
	if ([TGChatListStore shared].archivedChats.count > 0)
		[rows addObject:@"archive"];
	if (TGChatListNotice([TGChatListStore shared].suggestedActions))
		[rows addObject:@"notice"];
	// Saved Messages has its own row above the chats and is hidden from the
	// live list by visibleChats; without this row it had no way in.
	if ([TGChatListStore shared].savedMessagesChatId)
		[rows addObject:@"saved"];
	return rows;
}

- (void)parkHeaderIfNeeded {
	BOOL mainList = !self.searchResults && !self.showsArchive && self.folderId == 0;
	[self.tableView layoutIfNeeded];
	UIEdgeInsets inset = self.tableView.contentInset;
	inset.bottom = mainList ? TGChatListParkBottomInset(self.tableView.contentSize.height,
			self.tableView.bounds.size.height, self.parkOffset) : TGMetricZero;
	if (!UIEdgeInsetsEqualToEdgeInsets(inset, self.tableView.contentInset))
		self.tableView.contentInset = inset;
	if (mainList && !self.userRevealed && self.tableView.bounds.size.height > 0 &&
			self.tableView.contentOffset.y < self.parkOffset - 1.0f)
		self.tableView.contentOffset = CGPointMake(TGMetricZero, self.parkOffset);
}

- (BOOL)hasArchiveRow {
	return NO;
}

/// The strip is re-read at most once every half minute: the chat list reloads
/// on every chat update, and each refresh here is one request per chat.
- (void)reloadStoriesIfNeeded {
	if (self.storyRowsLoading)
		return;
	// Under an open chat the list reloads on every chat update, and with no
	// story anywhere (an empty answer earns no cooldown) each one asked
	// TDLib again: loadActiveStories and a getChatActiveStories per chat,
	// queued on its one thread in front of the chat's own history.
	if (!self.view.window) {
		self.storyRowsStale = YES;
		return;
	}
	self.storyRowsStale = NO;
	if (self.storyRowsReadAt &&
		-[self.storyRowsReadAt timeIntervalSinceNow] < 30.0)
		return;
	self.storyRowsLoading = YES;
	NSString *list = self.showsArchive ? @"archive" : @"main";
	__weak typeof(self) weakSelf = self;
	[[TGChatListStore shared] activeStoryRowsForList:list completion:^(NSArray *rows){
		TGChatListViewController *me = weakSelf;
		if (!me)
			return;
		// The per-chat read is a first pass; updateChatActiveStories may
		// already have delivered a row for a chat outside its sixty. Keep
		// both, but only rows belonging to the list that was asked for: the
		// archive and a folder must not inherit each other's strip.
		NSArray *merged = TGStoryRowsForList(rows, me.storyRows, list);
		me.storyRows = merged;
		if (me.storiesExpanded && ![me collapsedStoryRow]){
			// The last story expired while the strip was open; fold it away
			// with the same fade as a scroll collapse.
			me.storiesExpanded = NO;
			me.storiesFadePending = YES;
		}
		// An empty answer often means the chat list had not loaded yet, not
		// that nobody has a story. Only a real answer earns the cooldown;
		// otherwise the strip stayed empty for thirty seconds after launch.
		me.storyRowsReadAt = merged.count ? [NSDate date] : nil;
		me.storyRowsLoading = NO;
		[me rebuildTableHeader];
		[me refreshListTitleView];
		[me fetchMissingAvatars];
	}];
}

- (void)showStoryRow:(NSDictionary *)row {
	NSArray *infos = row[@"stories"];
	NSMutableArray *ids = [NSMutableArray array];
	for (NSDictionary *info in infos)
		if ([info[@"storyId"] isKindOfClass:NSNumber.class])
			[ids addObject:info[@"storyId"]];
	if (!ids.count){
		[TGAlertSheet showMessage:@"An error occurred."
							title:@"Stories" inView:self.view];
		return;
	}
	TGStoryViewerViewController *viewer = [[TGStoryViewerViewController alloc]
			initWithChatId:[row[@"chatId"] longLongValue]
					 title:row[@"title"] ?: @"Stories"
				   stories:ids
				startIndex:0
				 canManage:[row[@"isOwn"] boolValue]];
	__weak typeof(self) weakSelf = self;
	viewer.onStoriesChanged = ^{
		TGChatListViewController *me = weakSelf;
		me.storyRowsReadAt = nil;
		[me reloadStoriesIfNeeded];
	};
	UINavigationController *nav = [TGPresent presentModal:viewer kind:TGModalBare from:self];
	nav.navigationBar.barStyle = UIBarStyleBlack;
	nav.navigationBar.translucent = YES;
}

/// Held stories bubble: move the chat's stories between the main strip and
/// the archive, which is the hide Telegram offers for another account's
/// stories. Own stories have no archive move; the row says so.
- (void)runStoryRowMenu:(NSDictionary *)row {
	BOOL archived = [row[@"list"] isEqualToString:@"archive"];
	if ([row[@"isOwn"] boolValue] && !archived){
		[TGAlertSheet showMessage:@"An error occurred." title:@"Stories" inView:self.view];
		return;
	}
	NSArray *choices = archived
			? @[@"Restore"] : @[@"Hide"];
	__weak typeof(self) weakSelf = self;
	[TGPresent showMenuTitles:choices destructiveIndex:-1
			fromView:nil onController:self onChoice:^(NSInteger choice){
		TGChatListViewController *me = weakSelf;
		if (!me)
			return;
		int64_t chatId = [row[@"chatId"] longLongValue];
		[[TGChatListStore shared] setActiveStoriesList:(archived ? @"main" : @"archive")
										forChat:chatId
									 completion:^(BOOL ok, NSString *error){
			if (!ok){
				[TGAlertSheet showMessage:error ?: @"An error occurred."
									title:@"Stories" inView:me.view];
				return;
			}
			me.storyRowsReadAt = nil;
			[me reloadStoriesIfNeeded];
		}];
	}];
}

- (void)openStoryComposer {
	int64_t savedId = [[TGChatListStore shared] savedMessagesChatId];
	if (!savedId){
		[TGAlertSheet showMessage:@"An error occurred."
							title:@"New Story" inView:self.view];
		return;
	}
	__weak typeof(self) weakSelf = self;
	[TGStoryComposerViewController openFromController:self chatId:savedId
												title:@"Your Story" onPosted:^{
		TGChatListViewController *me = weakSelf;
		me.storyRowsReadAt = nil;
		[me reloadStoriesIfNeeded];
	}];
}

- (void)openStoriesMenu {
	int64_t savedId = [[TGChatListStore shared] savedMessagesChatId];
	if (!savedId){
		[TGAlertSheet showMessage:@"An error occurred."
							title:@"Stories" inView:self.view];
		return;
	}
	// The manager is My Profile, as in the official client: Stories and Archive on
	// one screen. A story moved there shows in the strip on the way back.
	TGProfileViewController *profile = [[TGProfileViewController alloc]
			initWithChatId:savedId userId:savedId title:@"My Profile"];
	profile.storedMediaKind = @"stories";
	profile.hidesBottomBarWhenPushed = YES;
	self.storyRowsReadAt = nil;
	[self.navigationController pushViewController:profile animated:YES];
}

- (void)openArchive {
	TGChatListViewController *archive = [[TGChatListViewController alloc] init];
	archive.showsArchive = YES;
	archive.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:archive animated:YES];
}

- (void)reloadTableDebounced {
	TGPerformLater(self, @selector(reloadTableKeepingSelection), 0.05, nil);
}

/// reloadData drops the selection; on the iPad the open chat's row lost its
/// highlight with every avatar that landed.
- (void)reloadTableKeepingSelection {
	if (TGAppInBackground()){
		self.reloadStale = YES;
		return;
	}
	[self.tableView reloadData];
	[self reselectActiveChatIfPad];
}

/// Avatars are fetched once each and cached by file id.
// The decode side of the avatar flood. Two at a time, one autorelease pool
// each: the parallel burst once filled a GCD thread with no pool until the
// thread's memory blew out mid-chat-load (a real-account crash, SIGSEGV 0x0
// inside the icon decode - every avatar asked for the same thread).


@end
