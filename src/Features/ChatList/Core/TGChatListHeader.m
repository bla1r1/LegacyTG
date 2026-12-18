#import "TGCustomEmojiStore.h"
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
#import "TGBarItem.h"
#import "TGControls.h"
#import "TGPresent.h"
#import "TGSettingsStore.h"
#import "TGSettingsViewController.h"


// Height of the folder pill strip above the chat list (official-style tabs).
static const CGFloat kFolderTabRow = TGMetricFolderTabRow;
/// The strip's tag, so a rebuild can read where the old one was scrolled.
static const NSInteger kFolderStripTag = 0x9F01;
/// A folder pill's side padding, its widest form and the gap to the next pill.
static const CGFloat kFolderPillPad = 26.0f;
static const CGFloat kFolderPillMax = 150.0f;
static const CGFloat kFolderPillGap = 6.0f;



/// The lock in the title view: passcode users could lock the app from the
/// list before the bar item was removed.
UIImage *TGChatListLockIcon(CGFloat side, UIColor *colour) {
	return [TGIcons glyphNamed:@"lock" colour:colour side:side];
}




@implementation TGChatListViewController (TGChatListHeader)

#pragma mark - header and editing
- (NSDictionary *)collapsedStoryRow {
	for (NSDictionary *row in self.storyRows){
		if ([row[@"isOwn"] boolValue])
			continue;
		if ([row[@"stories"] count])
			return row;
	}
	return nil;
}

- (void)openCollapsedStory {
	if (![self collapsedStoryRow])
		return;
	self.storiesExpanded = YES;
	self.storiesFadePending = YES;
	[self rebuildTableHeader];
	[self.tableView reloadData];
}

/// Telegram's chat list bar: a pill-shaped Edit on the left, and on the right
/// the dashed add-story circle beside the blue compose button. Both are
/// custom views because the stock bar items cannot carry those shapes.
- (void)buildHeaderButtons {
	if (self.showsArchive){
		if (self.editingChats){
			UIBarButtonItem *done = [TGBarItem itemWithRole:TGBarRoleDone
					target:self action:@selector(toggleChatListEditing)];
			self.navigationItem.rightBarButtonItems = @[done];
			self.navigationItem.rightBarButtonItem = done;
		} else {
			UIBarButtonItem *more = [TGBarItem itemWithRole:TGBarRoleMore
					target:self action:@selector(archiveMoreTapped)];
			self.navigationItem.rightBarButtonItems = @[more];
			self.navigationItem.rightBarButtonItem = more;
		}
		return;
	}
	if (self.folderId != 0)
		return;

	UIBarButtonItem *edit = [TGBarItem
			itemWithRole:(self.editingChats ? TGBarRoleDone : TGBarRoleEdit)
				  target:self action:@selector(toggleChatListEditing)];
	self.navigationItem.leftBarButtonItems = @[edit];
	self.navigationItem.leftBarButtonItem = edit;

	if (self.editingChats) {
		self.navigationItem.rightBarButtonItems = nil;
		self.navigationItem.rightBarButtonItem = nil;
	} else {
		UIBarButtonItem *compose = [TGBarItem itemWithRole:TGBarRoleCompose
				target:self action:@selector(composeTapped)];
		UIBarButtonItem *story = [TGBarItem itemWithRole:TGBarRoleAddStory
				target:self action:@selector(openStoryComposer)];
		// The first right item sits at the edge; compose is the outermost.
		self.navigationItem.rightBarButtonItems = @[compose, story];
	}
}

- (void)lockAppTapped {
	[TGPasscode setLocked:YES];
	[TGPasscodeViewController presentUnlockIfLocked];
}

- (void)archiveMoreTapped {
	NSArray *archived = [TGChatListStore shared].archivedChats;
	BOOL hasUnread = TGChatListArchiveUnread(archived) > 0;
	NSArray *items = TGChatListArchiveMoreMenuItems(hasUnread);
	__weak typeof(self) weakSelf = self;
	[TGPresent showMenu:items fromView:nil onController:self
			   onChoice:^(NSInteger choice, NSString *title){
		TGChatListViewController *me = weakSelf;
		if (!me) return;
		if ([title isEqualToString:@"Select Chats"]){
			if (!me.editingChats)
				[me toggleChatListEditing];
		} else if ([title isEqualToString:@"Mark All as Read"]){
			for (NSDictionary *chat in [TGChatListStore shared].archivedChats){
				int64_t chatId = [chat[@"id"] longLongValue];
				NSNumber *lastId = chat[@"lastId"];
				if ([lastId longLongValue])
					[[TGChatListStore shared] markRead:@[lastId] inChat:chatId];
				else
					[[TGChatListStore shared] setChat:chatId markedUnread:NO];
			}
			[me reload];
		} else if ([title isEqualToString:@"Archive Settings"]){
			TGSettingsViewController *settings = [[TGSettingsViewController alloc] init];
			settings.page = TGSettingsPageData;
			settings.hidesBottomBarWhenPushed = YES;
			[me.navigationController pushViewController:settings animated:YES];
		}
	}];
}

/// Telegram's Edit is multi-select, not a settings mode: check the chats,
/// then delete, archive or mute them together. The table's own editing mode
/// draws the checks; the toolbar carries the three verbs.
- (void)toggleChatListEditing {
	self.editingChats = !self.editingChats;
	self.tableView.allowsMultipleSelectionDuringEditing = YES;
	[self.tableView setEditing:self.editingChats animated:YES];
	[self buildHeaderButtons];
	// Done restores the list name (or the folder's); the count only belongs
	// while the edits are open, so the title is refreshed on both edges.
	[self refreshListTitleView];

	if (!self.editingChats){
		[self hideEditBarAnimated];
		return;
	}
	if (!self.editBar){
		CGFloat h = TGMetricRow;
		UIView *host = self.tabBarController.view ?: self.view;
		CGFloat bottom = host.bounds.size.height;
		if (self.tabBarController && !self.tabBarController.tabBar.hidden)
			bottom = CGRectGetMinY(self.tabBarController.tabBar.frame);
		self.editBar = [[UIToolbar alloc] initWithFrame:CGRectMake(0,
				bottom - h, host.bounds.size.width, h)];
		TGTheme *theme = [TGTheme shared];
		self.editBar.barStyle = [theme isDark] ? UIBarStyleBlack : UIBarStyleDefault;
		self.editBar.tintColor = [theme barColour];
		self.editBar.autoresizingMask = UIViewAutoresizingFlexibleWidth |
				UIViewAutoresizingFlexibleTopMargin;
		[host addSubview:self.editBar];
		// Start below the tab bar, then slide up: the bar arriving in place
		// on one frame is the part that looked unfinished.
		self.editBar.transform = CGAffineTransformMakeTranslation(0, h);
	}
	// A bar that was already on screen is at identity, so this only moves
	// one that is arriving or reversing a hide that was still running.
	TGMotionQuick(^{
		self.editBar.transform = CGAffineTransformIdentity;
	}, nil);
	[self refreshEditToolbar];
}

/// Slide the toolbar under the tab bar. Edit can be turned back on while the
/// slide is running, in which case the bar must stay where the new press put
/// it rather than disappear with the old slide.
- (void)hideEditBarAnimated {
	UIToolbar *bar = self.editBar;
	if (!bar)
		return;
	CGFloat h = bar.bounds.size.height;
	__weak typeof(self) weakSelf = self;
	TGMotionQuick(^{
		bar.transform = CGAffineTransformMakeTranslation(0, h);
	}, ^(BOOL finished){
		TGChatListViewController *me = weakSelf;
		if (!me || me.editingChats || me.editBar != bar)
			return;
		[bar removeFromSuperview];
		me.editBar = nil;
	});
}

/// The toolbar follows the selection: a selection reads Read, no selection
/// reads Read All. It never flips to Unread.
- (void)refreshEditToolbar {
	NSArray *selected = [self selectedChatIndexes];
	// Official's bar carries the three list-wide verbs; selecting a row is a
	// tap, not a mode, so All/None, Mute and Pin do not belong here. Read is
	// Read All or Read, never Unread: the toolbar has no mark-as-unread verb.
	NSString *readTitle = selected.count ? @"Read" : @"Read All";
	NSString *archiveTitle = self.showsArchive ? @"Unarchive" : @"Archive";
	UIBarButtonItem *read = [TGBarItem itemWithTitle:readTitle primary:NO
			target:self action:@selector(readSelectedChats)];
	UIBarButtonItem *archive = [TGBarItem itemWithTitle:archiveTitle primary:NO
			target:self action:@selector(archiveSelectedChats)];
	archive.enabled = selected.count > 0;
	UIBarButtonItem *delete = [TGBarItem itemWithTitle:@"Delete" primary:NO
			target:self action:@selector(deleteSelectedChats)];
	delete.enabled = selected.count > 0;
	if (self.editBar) {
		TGTheme *theme = [TGTheme shared];
		self.editBar.barStyle = [theme isDark] ? UIBarStyleBlack : UIBarStyleDefault;
		self.editBar.tintColor = [theme barColour];
		[self.editBar setItems:@[
			read, [TGBarItem flexibleSpace],
			archive, [TGBarItem flexibleSpace],
			delete
		] animated:NO];
	}
}

- (void)readSelectedChats {
	NSArray *selected = [self selectedChatIndexes];
	if (!selected.count)
		selected = [self visibleChats];
	if (!selected.count)
		return;
	for (NSDictionary *chat in selected){
		int64_t chatId = [chat[@"id"] longLongValue];
		NSNumber *lastId = chat[@"lastId"];
		if ([lastId longLongValue])
			[[TGChatListStore shared] markRead:@[lastId] inChat:chatId];
		else
			[[TGChatListStore shared] setChat:chatId markedUnread:NO];
	}
	[self finishChatEditingAction];
}

- (NSArray *)selectedChatIndexes {
	NSMutableArray *ids = [NSMutableArray array];
	NSInteger header = [self headerRows].count;
	for (NSIndexPath *path in self.tableView.indexPathsForSelectedRows){
		if (path.row < header)
			continue;
		NSInteger index = path.row - header;
		NSArray *chats = [self visibleChats];
		if (index >= 0 && index < (NSInteger)chats.count)
			[ids addObject:chats[(NSUInteger)index]];
	}
	return ids;
}

- (void)finishChatEditingAction {
	self.editingChats = NO;
	[self.tableView setEditing:NO animated:YES];
	[self buildHeaderButtons];
	[self hideEditBarAnimated];
	[self reload];
}

- (void)deleteSelectedChats {
	NSArray *selected = [self selectedChatIndexes];
	if (!selected.count)
		return;
	__weak typeof(self) weakSelf = self;
	NSString *countText = [NSString stringWithFormat:@"%ld", (long)selected.count];
	NSString *confirm = TGLocalizedPluralValue(@"Delete %d Chat",
			@"Delete %@ Chats", countText, selected.count);
	[TGAlertSheet showConfirm:confirm
						title:@"Delete" action:@"Delete" destructive:YES
					   inView:self.view onConfirm:^{
		for (NSDictionary *chat in selected)
			[[TGChatListStore shared] deleteChat:[chat[@"id"] longLongValue]];
		[weakSelf finishChatEditingAction];
	}];
}

- (void)archiveSelectedChats {
	for (NSDictionary *chat in [self selectedChatIndexes])
		[[TGChatListStore shared] setChat:[chat[@"id"] longLongValue] archived:!self.showsArchive];
	[self finishChatEditingAction];
}
/// them: "All chats" where the account put it (first without Premium) among
/// the folders, the active one filled with
/// the accent colour. Tapping one switches the list in place - no sheet,
/// no navigation.
- (void)buildFolderTabsInto:(UIView *)header atY:(CGFloat)y width:(CGFloat)width folders:(NSArray *)folders {
	UIView *prevHost = self.folderHeaderView ?: self.tableView.tableHeaderView;
	UIScrollView *previous = (UIScrollView *)[prevHost viewWithTag:kFolderStripTag];
	CGFloat previousOffset = [previous isKindOfClass:UIScrollView.class]
			? previous.contentOffset.x : TGMetricZero;
	CGRect activeFrame = CGRectZero;
	UIScrollView *strip = [[UIScrollView alloc] initWithFrame:CGRectMake(0, y, width, kFolderTabRow)];
	strip.tag = kFolderStripTag;
	strip.showsHorizontalScrollIndicator = NO;
	strip.alwaysBounceHorizontal = YES;
	strip.backgroundColor = [UIColor clearColor];
	[header addSubview:strip];

	NSArray *allChats = self.mergedChats ?: [TGChatListStore shared].chats;
	UIFont *font = TGFontCaptionStrong();
	CGFloat x = TGMetricPadSmall;
	NSInteger mainAt = MAX(0, MIN([TGChatListStore shared].mainListPosition, (NSInteger)folders.count));
	for (NSInteger slot = 0; slot <= (NSInteger)folders.count; slot++){
		// 0 is All Chats, i the folder i - 1; the tags below rely on it.
		NSInteger i = slot == mainAt ? 0 : (slot < mainAt ? slot + 1 : slot);
		NSString *title = nil;
		NSInteger fid = 0;
		if (i > 0 && [folders[i - 1] isKindOfClass:NSDictionary.class]){
			title = folders[i - 1][@"title"];
			fid = [folders[i - 1][@"id"] integerValue];
		}
		NSString *label = (i == 0) ? @"All" : nil;
		if (!label)
			label = [title isKindOfClass:NSString.class] && title.length
					? title : @"Folders";
		BOOL active = (i == 0 && self.folderId == 0) ||
				(i > 0 && fid == self.folderId);
		// The strip is rebuilt during a switch. Paint the pill that was
		// active with its old colour first, then fade it and the new active
		// pill to their new colours, so the highlight slides rather than
		// jumping from one pill to another in a single frame.
		BOOL shownActive = active;
		if (self.folderHighlightPending){
			shownActive = (i == 0 && self.folderHighlightPreviousId == 0) ||
					(i > 0 && fid == self.folderHighlightPreviousId);
		}
		// Size the pill from the word it will show: setTitle: translates the
		// built-in names, so measuring the English "All" cut the Russian pill.
		// A folder's own title is the account's text, not ours, and stays raw.
		BOOL builtIn = (i == 0) || !title.length;
		NSString *baseShown = builtIn ? TGLocalized(label) : label;
		NSInteger unreadCount = TGChatListFolderUnreadCount(fid, allChats);
		NSString *shown = TGChatListFolderPillTitle(baseShown, unreadCount);
		CGFloat w = MIN([shown sizeWithFont:font].width + kFolderPillPad, kFolderPillMax);
		CGFloat pillHeight = kFolderTabRow - TGDoubled(TGMetricFolderPillInset);
		UIButton *pill = TGPillButton(shown, font,
				CGRectMake(x, TGMetricFolderPillInset, w, pillHeight), shownActive,
				self, @selector(folderTabTapped:));
		pill.tag = 100 + i;
		if (active)
			activeFrame = pill.frame;
		if (i > 0){
			// Hold without dragging opens Edit/Delete; dragging reorders.
			UILongPressGestureRecognizer *drag =
					[[UILongPressGestureRecognizer alloc]
					initWithTarget:self action:@selector(folderDragged:)];
			drag.minimumPressDuration = 0.45;
			[pill addGestureRecognizer:drag];
		}
		[strip addSubview:pill];
		x += w + kFolderPillGap;
	}

	strip.contentSize = CGSizeMake(x, kFolderTabRow);
	strip.contentOffset = CGPointMake(TGFolderStripOffset(previousOffset,
			CGRectGetMinX(activeFrame), CGRectGetMaxX(activeFrame), width, x), TGMetricZero);
}

/// Official has no archive pill: the archive is the row at the top of All
/// chats, and the strip holds the lists the account set up.
- (void)folderTabTapped:(UIButton *)pill {
	NSInteger choice = pill.tag - 100;
	NSArray *folders = [TGChatListStore shared].folders;
	NSInteger target = 0;
	if (choice > 0 && choice - 1 < (NSInteger)folders.count &&
			[folders[choice - 1] isKindOfClass:NSDictionary.class])
		target = [folders[choice - 1][@"id"] integerValue];
	if (target == self.folderId)
		return;
	// The strip is rebuilt during the choice, so remember which pill was lit
	// to let the old and new highlights trade places through one fade. The
	// list waits for its own answer: fading an empty table before a folder's
	// chats arrive would flash.
	self.folderHighlightPending = YES;
	self.folderHighlightPreviousId = self.folderId;
	self.folderListFadePending = YES;
	[self runFolderChoice:choice];
}

/// A held pill follows the finger; where it drops is its new slot among the
/// folders. The strip's own scrolling is pinned shut while a pill is up -
/// otherwise the pan gesture and the drag fight over one finger.
- (void)folderDragged:(UILongPressGestureRecognizer *)gesture {
	UIButton *pill = (UIButton *)gesture.view;
	UIScrollView *strip = (UIScrollView *)pill.superview;
	if (![strip isKindOfClass:UIScrollView.class] || pill.tag <= 100)
		return;

	if (gesture.state == UIGestureRecognizerStateBegan){
		CGPoint here = [gesture locationInView:pill];
		self.folderDragOffset = here.x - TGHalf(pill.bounds.size.width);
		self.folderDragFrame = pill.frame;
		self.folderDragStart = [gesture locationInView:strip];
		self.folderDragMoved = NO;
		strip.scrollEnabled = NO;
		pill.transform = CGAffineTransformMakeScale(TGTransformScalePillActive, TGTransformScalePillActive);
		pill.alpha = TGAlphaPillInactive;
	}
	else if (gesture.state == UIGestureRecognizerStateChanged){
		CGPoint here = [gesture locationInView:strip];
		if (fabs(here.x - self.folderDragStart.x) > TGMetricPadSmall)
			self.folderDragMoved = YES;
		// Content coordinates: a pill's frame lives where the strip scrolls
		// over, and the finger's x is in the visible half of it.
		CGFloat x_in_content = here.x - strip.contentOffset.x
				- self.folderDragOffset;
		CGFloat first = TGMetricPad, last = strip.contentSize.width
				- self.folderDragFrame.size.width - TGMetricPad;
		if (x_in_content < first) x_in_content = first;
		if (x_in_content > last)  x_in_content = last;
		pill.frame = CGRectMake(x_in_content, self.folderDragFrame.origin.y,
				self.folderDragFrame.size.width,
				self.folderDragFrame.size.height);
	}
	else if (gesture.state == UIGestureRecognizerStateEnded ||
			 gesture.state == UIGestureRecognizerStateCancelled){
		strip.scrollEnabled = YES;
		pill.transform = CGAffineTransformIdentity;
		pill.alpha = TGAlphaOpaque;

		BOOL cancelled = gesture.state == UIGestureRecognizerStateCancelled;
		if (cancelled){
			[self.tableView reloadData];   // back where the data says
			return;
		}

		// The slot is where the pill's centre sits among the other pills:
		// every centre it cleared on the way over counts as a slot ahead.
		NSArray *folders = [TGChatListStore shared].folders;
		NSInteger from = pill.tag - 101;
		if (from < 0 || from >= (NSInteger)folders.count)
			return;
		CGPoint centreInStrip = [gesture locationInView:strip];
		CGFloat centre = centreInStrip.x - strip.contentOffset.x;
		NSInteger slot = 0;
		for (NSInteger i = 0; i < (NSInteger)folders.count; i++){
			if (i == from)
				continue;
			UIView *other = [strip viewWithTag:101 + i];
			if (!other)
				continue;
			if (other.center.x < centre)
				slot++;
		}
		if (slot == from){
			if (!self.folderDragMoved){
				NSDictionary *folder = folders[(NSUInteger)from];
				NSInteger folderId = [folder[@"id"] integerValue];
				NSString *folderTitle = folder[@"title"] ?: TGLocalized(@"Folders");
				[self showFolderMenuForId:folderId title:folderTitle fromView:pill];
			}
			[self.tableView reloadData];
			return;
		}

		NSMutableArray *order = [NSMutableArray array];
		// The dragged one leaves the line, then comes back wherever the
		// drop said - the slot already counts what stayed left of the
		// pill's centre on both readings of "left".
		[folders enumerateObjectsUsingBlock:^(NSDictionary *folder, NSUInteger idx,
											  BOOL *stop __unused){
			if ((NSInteger)idx != from)
				[order addObject:@([folder[@"id"] integerValue])];
		}];
		[order insertObject:folders[from][@"id"]
					atIndex:MIN(slot, (NSInteger)order.count)];
		[[TGChatListStore shared] reorderFoldersToLocalIds:order
				mainListAt:[TGChatListStore shared].mainListPosition];
		[self.tableView reloadData];
	}
}

- (void)showFolderMenuForId:(NSInteger)folderId title:(NSString *)title fromView:(UIView *)source {
	NSArray *items = @[
		@{@"title" : @"Edit Folder", @"icon" : @"edit"},
		@{@"title" : @"Delete Folder", @"icon" : @"delete", @"destructive" : @YES},
	];
	__weak typeof(self) weakSelf = self;
	[TGPresent showMenu:items fromView:source onController:self
			   onChoice:^(NSInteger choice, NSString *picked){
		TGChatListViewController *me = weakSelf;
		if (!me) return;
		if ([picked isEqualToString:@"Edit Folder"]){
			TGSettingsViewController *settings = [[TGSettingsViewController alloc] init];
			settings.page = TGSettingsPageFolders;
			settings.hidesBottomBarWhenPushed = YES;
			[me.navigationController pushViewController:settings animated:YES];
		} else {
			[TGAlertSheet showConfirm:TGLocalizedFormat(@"Delete \"%@\"?", title)
								title:TGLocalized(@"Delete Folder")
							   action:TGLocalized(@"Delete")
						  destructive:YES
							   inView:me.view
							onConfirm:^{
				[[TGSettingsStore shared] deleteFolder:folderId leavingChats:@[]];
				if (me.folderId == folderId){
					me.folderId = 0;
					[me refreshListTitleView];
				}
				[me reload];
			}];
		}
	}];
}

/// Sticky section header: keeps the folder pill strip pinned at the top edge
/// while the chat list scrolls beneath it and the search/stories header parks
/// above the fold.
- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
	if (section != 0 || self.showsArchive || self.searchResults)
		return TGMetricZero;
	return [TGChatListStore shared].folders.count > 0 ? kFolderTabRow : TGMetricZero;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
	if (section != 0 || self.showsArchive || self.searchResults)
		return nil;
	NSArray *folders = [TGChatListStore shared].folders;
	if (!folders.count)
		return nil;
	if (!self.folderHeaderView)
		[self rebuildFolderHeaderView];
	return self.folderHeaderView;
}

- (void)rebuildFolderHeaderView {
	NSArray *folders = [TGChatListStore shared].folders;
	if (self.showsArchive || !folders.count){
		self.folderHeaderView = nil;
		return;
	}
	CGFloat width = self.tableView.bounds.size.width ?: TGMetricScreenWidth;
	UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(TGMetricZero, TGMetricZero,
			width, kFolderTabRow)];
	bar.backgroundColor = [[TGTheme shared] listBackgroundColour];
	[self buildFolderTabsInto:bar atY:TGMetricZero width:width folders:folders];
	UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(TGMetricZero,
			kFolderTabRow - TGMetricHairline, width, TGMetricHairline)];
	sep.backgroundColor = [[TGTheme shared] separatorColour];
	[bar addSubview:sep];
	self.folderHeaderView = bar;
}

- (void)rebuildTableHeader {
	BOOL fadeStories = self.storiesFadePending;
	self.storiesFadePending = NO;
	// Stories and search live in tableHeaderView so they park above the fold;
	// folder pills live in the sticky section 0 header so they stay pinned.
	CGFloat width = self.tableView.bounds.size.width ?: TGMetricScreenWidth;
	UIColor *bg = [[TGTheme shared] listBackgroundColour];
	BOOL hasStories = self.storiesExpanded && [self collapsedStoryRow] != nil;
	CGFloat storyH = hasStories ? TGMetricStoryStripRow : TGMetricZero;
	CGFloat searchH = TGMetricRow;
	CGFloat height = storyH + searchH;

	UIView *header = [[UIView alloc] initWithFrame:CGRectMake(TGMetricZero, TGMetricZero, width, height)];
	header.backgroundColor = bg;

	if (hasStories){
		if (!self.headerStoriesCell)
			self.headerStoriesCell = [TGStoryStripRowCell
					cellForRow:TGStoryStripRow(@[], nil)];
		self.headerStoriesCell.frame = CGRectMake(TGMetricZero, TGMetricZero, width, storyH);
		self.headerStoriesCell.backgroundColor = bg;
		self.headerStoriesCell.contentView.backgroundColor = bg;
		[self configureStoriesCell:self.headerStoriesCell];
		[header addSubview:self.headerStoriesCell];
	}
	self.searchBar.frame = CGRectMake(TGMetricZero, storyH, width, searchH);
	[header addSubview:self.searchBar];

	[self rebuildFolderHeaderView];

	if (fadeStories && !hasStories){
		CATransition *fade = [CATransition animation];
		fade.type = kCATransitionFade;
		fade.duration = TGAnimationDurationFast;
		[self.tableView.layer addAnimation:fade forKey:@"tg.stories"];
	}

	self.tableView.tableHeaderView = header;
	if (fadeStories && hasStories){
		UIView *content = self.headerStoriesCell.contentView;
		content.alpha = TGAlphaTransparent;
		TGMotionQuick(^{
			content.alpha = TGAlphaOpaque;
		}, nil);
	}
	if (self.folderHighlightPending && self.folderHeaderView){
		NSArray *folders = [TGChatListStore shared].folders;
		NSInteger oldTag = 0, newTag = 0;
		for (NSInteger i = 0; i <= (NSInteger)folders.count; i++){
			NSInteger folderId = 0;
			if (i > 0 && [folders[i - 1] isKindOfClass:NSDictionary.class])
				folderId = [folders[i - 1][@"id"] integerValue];
			if (folderId == self.folderHighlightPreviousId)
				oldTag = 100 + i;
			if (folderId == self.folderId)
				newTag = 100 + i;
		}
		void (^fadePill)(NSInteger, BOOL) = ^(NSInteger tag, BOOL active){
			UIButton *pill = (UIButton *)[self.folderHeaderView viewWithTag:tag];
			if (![pill isKindOfClass:UIButton.class])
				return;
			CATransition *fade = [CATransition animation];
			fade.type = kCATransitionFade;
			fade.duration = TGAnimationDurationFast;
			[pill.layer addAnimation:fade forKey:@"tg.folderHighlight"];
			TGPillPaint(pill, active);
		};
		if (oldTag && oldTag != newTag)
			fadePill(oldTag, NO);
		if (newTag && newTag != oldTag)
			fadePill(newTag, YES);
		self.folderHighlightPending = NO;
	}
	self.headerHeight = height;
	BOOL keepArchive = [[NSUserDefaults standardUserDefaults] boolForKey:@"TGArchiveKeepInChatList"];
	NSArray *parkHeaders = keepArchive ? @[] : [self headerRows];
	self.parkOffset = TGChatListParkOffset(height, parkHeaders, kRowHeight);
	[self refreshListTitleView];
}

/// "All chats" is the union of the main list and every folder's chats.
/// The folder asks run in parallel; whatever each returns that the
/// list has not seen yet joins the merge. The result refreshes the table
/// only while the user is still looking at All chats.

@end
