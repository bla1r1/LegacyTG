#import "TGChatListViewControllerInternal.h"
#import "TGNewsfeedViewController.h"
#import "TGLocalization.h"
#import "TGCapabilities.h"
#import "TGAlertSheet.h"
#import "TGStyle.h"
#import "TGChatParityModel.h"
#import "TGChatListRowGeometry.h"
#import "TGPresent.h"
#import "TGPeerStore.h"
#import "TGContactsStore.h"
#import "TGSettingsStore.h"
#import "TGMessageStore.h"
#import "TGIcons.h"

/// A flick that never reached half the buttons' width still opens the row.
/// Below this the pan reads as a slow drag and the half-way rule decides.
static const CGFloat kSwipeFlickVelocity = 500.0f;

@implementation TGChatListViewController (Actions)

/// Folders are a filter over the same chats, offered as a choice.
/// The names the list titles answer with: "Archived" when this screen is
/// showing the archive, the folder's own title when a folder is selected.
- (NSString *)titleForCurrentList {
	if (self.showsArchive)
		return TGLocalized(@"Archived Chats");
	return TGLocalized(@"Chats");
}

- (void)runFolderChoice:(NSInteger)choice {
	// Saved Messages has its own row now, so the menu is All chats followed
	// by the folders themselves.
	NSArray *folders = [TGChatListStore shared].folders;
	if (choice == 0){
		self.folderId = 0;
		self.title = self.showsArchive ? TGLocalized(@"Archived Chats") : TGLocalized(@"Chats");
	} else if (choice - 1 < (NSInteger)folders.count){
		NSDictionary *f = folders[choice - 1];
		self.folderId = [f isKindOfClass:NSDictionary.class] ? [f[@"id"] integerValue] : 0;
		NSString *t = [f isKindOfClass:NSDictionary.class] ? f[@"title"] : nil;
		self.title = [t isKindOfClass:NSString.class] && t.length ? t : TGLocalized(@"Chats");
	}
	NSLog(@"TGClient: B3 folder choice=%ld -> id=%lld title=%@", (long)choice,
			(long long)self.folderId, self.title);
	// Redraw the title view and the pill strip so the newly chosen tab is
	// the filled one and the name above the rows is the folder's.
	[self refreshListTitleView];
	[self rebuildTableHeader];
	[self reload];
}

- (void)rowHeld:(UILongPressGestureRecognizer *)hold {
	if (hold.state != UIGestureRecognizerStateBegan)
		return;

	NSIndexPath *path = [self.tableView indexPathForRowAtPoint:[hold locationInView:self.tableView]];
	if (path)
		[self showActionsForRow:path.row];
}

/// Split out from the gesture so itglegacy://holdrow/N can reach it: a long
/// press cannot be delivered through a URL, and this menu needs checking.
- (void)showActionsForRow:(NSInteger)row {
	NSArray *header = [self headerRows];
	if (row >= 0 && row < (NSInteger)header.count && [header[(NSUInteger)row] isEqualToString:@"archive"]) {
		BOOL keep = [[NSUserDefaults standardUserDefaults] boolForKey:@"TGArchiveKeepInChatList"];
		NSString *toggleTitle = keep ? TGLocalized(@"Hide from Chat List") : TGLocalized(@"Keep in Chat List");
		NSMutableArray *menuItems = [NSMutableArray arrayWithObject:toggleTitle];
		NSArray *archived = [TGChatListStore shared].archivedChats;
		if (TGChatListArchiveUnread(archived) > 0)
			[menuItems addObject:TGLocalized(@"Mark All as Read")];
		UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:0]];
		__weak typeof(self) weakSelf = self;
		[TGPresent showMenu:menuItems fromView:cell onController:self
				   onChoice:^(NSInteger choice, NSString *title){
			TGChatListViewController *me = weakSelf;
			if (!me) return;
			if ([title isEqualToString:toggleTitle]) {
				BOOL nextKeep = !keep;
				[[NSUserDefaults standardUserDefaults] setBool:nextKeep forKey:@"TGArchiveKeepInChatList"];
				[me rebuildTableHeader];
				me.userRevealed = nextKeep;
				if (!nextKeep && me.tableView.contentOffset.y < me.parkOffset)
					[me.tableView setContentOffset:CGPointMake(0, me.parkOffset) animated:YES];
				[TGSnackbar showInView:me.navigationController.view ?: me.view
								  text:(nextKeep ? TGLocalized(@"Archive kept in chat list.")
												 : TGLocalized(@"Archive hidden from chat list."))
							   seconds:2 onCommit:nil];
			} else if ([title isEqualToString:TGLocalized(@"Mark All as Read")]) {
				for (NSDictionary *chat in [TGChatListStore shared].archivedChats){
					int64_t cid = [chat[@"id"] longLongValue];
					NSNumber *lastId = chat[@"lastId"];
					if ([lastId longLongValue])
						[[TGChatListStore shared] markRead:@[lastId] inChat:cid];
					else
						[[TGChatListStore shared] setChat:cid markedUnread:NO];
				}
				[me reload];
			}
		}];
		return;
	}
	NSInteger index = row - (NSInteger)header.count;
	if (index < 0)
		return;

	NSArray *rows = [self visibleChats];
	if (index >= (NSInteger)rows.count)
		return;
	self.actionChat = rows[index];

	int64_t userId = [self.actionChat[@"userId"] longLongValue];
	BOOL isContact = userId > 0 ? [[TGPeerStore shared] peerForId:userId].isContact : NO;
	BOOL hasFolders = [TGChatListStore shared].folders.count > 0;
	NSArray *items = TGChatListHoldMenuItems(self.actionChat, self.showsArchive,
			isContact, hasFolders, self.folderId, [self pinnedChatIds]);
	if ([self.actionChat[@"markedAsSpam"] boolValue]){
		NSMutableArray *m = [items mutableCopy];
		[m insertObject:@{@"title" : TGLocalized(@"Not Spam"), @"action" : @"Not Spam", @"icon" : @"check"} atIndex:0];
		items = m;
	}
	if ([self.actionChat[@"isChannel"] boolValue]){
		NSMutableArray *m = [items mutableCopy];
		[m addObject:@{@"title" : TGLocalized(@"Hide from Chat Lists"), @"action" : @"Hide from Chat Lists", @"icon" : @"archive"}];
		[m addObject:@{@"title" : TGLocalized(@"Channels Feed"), @"action" : @"Channels Feed", @"icon" : @"chats"}];
		items = m;
	}

	// Official Telegram iOS chat-list long-press: full-screen dim, floating
	// chat preview card (avatar, title, live recent messages) and context menu
	// card underneath.
	NSDictionary *chat = self.actionChat;
	int64_t chatId = [chat[@"id"] longLongValue];
	BOOL isSaved = [chat[@"isSaved"] boolValue] ||
			(chatId != 0 && chatId == [TGChatListStore shared].savedMessagesChatId);
	NSString *peekTitle = isSaved ? TGLocalized(@"Saved Messages")
			: ([chat[@"title"] isKindOfClass:NSString.class] ? chat[@"title"] : @"");
	NSString *peekSubtitle = nil;
	if (!isSaved) {
		TGPeer *peer = chatId ? [[TGPeerStore shared] peerForId:chatId] : nil;
		if (peer.isChannel || [chat[@"isChannel"] boolValue]) {
			peekSubtitle = peer.memberCount > 0
					? TGLocalizedPlural(@"%d subscriber", @"%d subscribers", peer.memberCount)
					: TGLocalized(@"channel");
		} else if (peer.isGroup || [chat[@"isGroup"] boolValue]) {
			peekSubtitle = peer.memberCount > 0
					? TGLocalizedPlural(@"%d member", @"%d members", peer.memberCount)
					: TGLocalized(@"group");
		} else if ([chat[@"isBot"] boolValue]) {
			peekSubtitle = TGLocalized(@"bot");
		} else if (peer.online || [chat[@"online"] boolValue]) {
			peekSubtitle = TGLocalized(@"online");
		} else if (peer.lastSeenText.length) {
			peekSubtitle = peer.lastSeenText;
		}
	}
	UIImage *avatar = isSaved
			? [TGIcons savedMessagesAvatarOfSide:TGMetricStoryHeaderAvatar]
			: ([[TGPeerStore shared] cachedAvatarForPeer:chatId side:TGMetricChatAvatar]
			   ?: [[TGPeerStore shared] cachedAvatarForPeer:chatId side:TGMetricStoryHeaderAvatar]);
	if (!avatar)
		avatar = [TGIcons avatarWithInitials:[TGIcons initialsForTitle:peekTitle]
										size:TGMetricStoryHeaderAvatar colourId:chatId];

	NSString *preview = [chat[@"previewText"] isKindOfClass:NSString.class]
			? chat[@"previewText"]
			: ([chat[@"text"] isKindOfClass:NSString.class] ? chat[@"text"] : @"");
	NSArray *initial = preview.length ? @[@{
		@"text" : preview,
		@"outgoing" : chat[@"outgoing"] ?: @NO,
		@"date" : chat[@"date"] ?: @0,
		@"service" : chat[@"lastIsService"] ?: @NO,
	}] : @[];

	__weak typeof(self) weakSelf = self;
	[TGPresent showChatPeekMenu:items
						  title:peekTitle
					   subtitle:peekSubtitle
						 avatar:avatar
				initialMessages:initial
					   loadMore:^(void (^deliver)(NSArray *messages)){
		if (!chatId || !deliver) return;
		[[TGMessageStore shared] historyForChat:chatId fromMessageId:0 limit:6
									 completion:^(NSArray *messages){
			if (messages.count)
				deliver(messages);
		}];
	}
					 onOpenChat:^{
		[weakSelf openChatInfo:chat];
	}
				   onController:self
					   onChoice:^(NSInteger choice, NSString *title){
		[weakSelf runChatAction:title];
	}];
}

/// The pinned chats of the main list, top first, as their ids.
- (NSArray *)pinnedChatIds {
	NSMutableArray *ids = [NSMutableArray array];
	for (NSDictionary *chat in [TGChatListStore shared].chats)
		if ([chat[@"isPinned"] boolValue] && chat[@"id"])
			[ids addObject:chat[@"id"]];
	return ids;
}

/// Keyed by what the row said rather than by its position: the menu and the
/// swipe offer different subsets in a different order, and an index that
/// means Archive in one of them meant Delete in the other.
- (void)runChatAction:(NSString *)action {
	int64_t chatId = [self.actionChat[@"id"] longLongValue];
	if (!chatId){
		self.actionChat = nil;
		return;
	}

	// Case-blind: "Unpin", "Unmute" and "Unarchive" end in a lower-case
	// "pin", "mute", "archive", missed every branch below and fell through to
	// the last one - deleting the chat.
	NSString *verb = action.lowercaseString;
	if ([action isEqualToString:@"Add to Contacts"]){
		int64_t uid = [self.actionChat[@"userId"] longLongValue];
		NSString *title = self.actionChat[@"title"] ?: @"";
		if (uid > 0){
			__weak typeof(self) weakSelf = self;
			[[TGContactsStore shared] addContactWithUserId:uid firstName:title
					lastName:@"" phone:@"" completion:^(BOOL ok){
				if (ok)
					[TGSnackbar showInView:weakSelf.navigationController.view ?: weakSelf.view
							text:TGLocalized(@"Contact added.") seconds:2 onCommit:nil];
			}];
		}
	} else if ([action isEqualToString:@"Not Spam"]){
		__weak typeof(self) weakSelf = self;
		[[TGChatListStore shared] markChatAsNotSpam:chatId completion:^(BOOL ok){
			if (ok)
				[TGSnackbar showInView:weakSelf.navigationController.view ?: weakSelf.view
						text:TGLocalized(@"Chat unmarked as spam.") seconds:2 onCommit:nil];
		}];
	} else if ([action isEqualToString:@"Hide from Chat Lists"]){
		__weak typeof(self) weakSelf = self;
		[[TGChatListStore shared] setChat:chatId hiddenFromChatLists:YES
							   completion:^(BOOL ok, NSString *err){
			[TGSnackbar showInView:weakSelf.navigationController.view ?: weakSelf.view
							  text:(ok ? TGLocalized(@"Channel hidden from chat lists.") : (err ?: @"An error occurred."))
						   seconds:2 onCommit:nil];
		}];
	} else if ([action isEqualToString:@"Channels Feed"]){
		TGNewsfeedViewController *feed = [[TGNewsfeedViewController alloc] init];
		feed.hidesBottomBarWhenPushed = YES;
		[self.navigationController pushViewController:feed animated:YES];
	} else if ([action isEqualToString:@"Select"]){
		NSDictionary *chosen = self.actionChat;
		if (!self.editingChats)
			[self toggleChatListEditing];
		NSUInteger idx = [[self visibleChats] indexOfObject:chosen];
		if (idx != NSNotFound){
			NSIndexPath *path = [NSIndexPath indexPathForRow:(NSInteger)([self headerRows].count + idx)
					inSection:0];
			[self.tableView selectRowAtIndexPath:path animated:YES
					scrollPosition:UITableViewScrollPositionNone];
			[self refreshEditToolbar];
			[self refreshListTitleView];
		}
	} else if ([action isEqualToString:@"Add to Folder"]){
		NSArray *folders = [TGChatListStore shared].folders;
		if (folders.count){
			NSMutableArray *titles = [NSMutableArray array];
			for (NSDictionary *f in folders)
				[titles addObject:(f[@"title"] ?: @"Folder")];
			__weak typeof(self) weakSelf = self;
			[TGPresent showList:titles title:TGLocalized(@"Add to Folder")
					destructiveIndex:-1 from:self onPick:^(NSInteger picked){
				if (picked < 0 || picked >= (NSInteger)folders.count) return;
				NSInteger fid = [folders[(NSUInteger)picked][@"id"] integerValue];
				[[TGSettingsStore shared] folderDetails:fid completion:^(NSDictionary *detail){
					NSMutableArray *ids = [NSMutableArray arrayWithArray:
							detail[@"included_chat_ids"] ?: @[]];
					if (![ids containsObject:@(chatId)])
						[ids addObject:@(chatId)];
					[[TGSettingsStore shared] editFolder:fid name:nil chats:ids
							completion:^(BOOL ok){
						if (ok) [weakSelf reload];
					}];
				}];
			}];
		}
	} else if ([action isEqualToString:@"Remove from Folder"]){
		NSInteger fid = self.folderId;
		if (fid != 0){
			__weak typeof(self) weakSelf = self;
			[[TGSettingsStore shared] folderDetails:fid completion:^(NSDictionary *detail){
				NSMutableArray *ids = [NSMutableArray arrayWithArray:
						detail[@"included_chat_ids"] ?: @[]];
				[ids removeObject:@(chatId)];
				[[TGSettingsStore shared] editFolder:fid name:nil chats:ids
						completion:^(BOOL ok){
					if (ok) [weakSelf reload];
				}];
			}];
		}
	} else if ([action hasPrefix:@"Move "]) {
		NSMutableArray *ids = [[self pinnedChatIds] mutableCopy];
		NSUInteger at = [ids indexOfObject:@(chatId)];
		NSUInteger to = [action isEqualToString:@"Move Up"] ? at - 1 : at + 1;
		if (at != NSNotFound && to < ids.count) {
			[ids exchangeObjectAtIndex:at withObjectAtIndex:to];
			[[TGChatListStore shared] setPinnedChatIds:ids];
		}
	} else if ([verb hasSuffix:@"pin"])
		[[TGChatListStore shared] setChat:chatId
							pinned:![self.actionChat[@"isPinned"] boolValue]];
	else if ([verb hasSuffix:@"mute"])
		[[TGChatListStore shared] setChat:chatId
							 muted:![self.actionChat[@"isMuted"] boolValue]];
	else if ([verb hasSuffix:@"archive"])
		[[TGChatListStore shared] setChat:chatId archived:!self.showsArchive];
	else if ([action isEqualToString:@"Mark as Unread"])
		[[TGChatListStore shared] setChat:chatId markedUnread:YES];
	else if ([action isEqualToString:@"Mark as Read"]) {
		// Clearing the marked-unread flag alone left the count and the
		// messages unread; the server wants the last message read.
		NSNumber *lastId = self.actionChat[@"lastId"];
		if ([lastId longLongValue])
			[[TGChatListStore shared] markRead:@[lastId] inChat:chatId];
		else
			[[TGChatListStore shared] setChat:chatId markedUnread:NO];
	}
	else
		[self confirmDeleteChat:chatId];
	self.actionChat = nil;
}

/// Leaving cannot be taken back once it has happened, so it does not happen at
/// once: the row goes, and the count on the plate is the window to change your
/// mind. Their design answers this with a snackbar rather than a dialog.
- (void)confirmDeleteChat:(int64_t)chatId {
	BOOL isGroup = NO;
	// A row that has not heard from the server yet keeps both choices.
	BOOL forAll = YES;
	for (NSDictionary *chat in self.chats)
		if ([chat[@"id"] longLongValue] == chatId){
			isGroup = [chat[@"isGroup"] boolValue];
			if (chat[@"canDeleteForAll"])
				forAll = [chat[@"canDeleteForAll"] boolValue];
			break;
		}

	BOOL isPrivate = !isGroup;
	NSArray *choices = TGChatDeleteChoices(isPrivate, 1, forAll);
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:choices
						title:nil
			 destructiveIndex:0
					   inView:self.navigationController.view ?: self.view
					 onChoice:^(NSInteger index){
		TGChatListViewController *me = weakSelf;
		if (!me)
			return;
		if (isPrivate){
			// Delete for All removes the chat for both sides; Delete for me
			// only takes it off this account. They are different requests.
			[me commitDeleteChat:chatId globally:(forAll && index == 0)];
		} else {
			// A group has only one choice: remove it here and leave it.
			[me commitDeleteChat:chatId globally:NO];
		}
	}];
}

/// The row goes at once, with the official five-second window to take it back.
/// Delete for All waits for the same window: ChatListController schedules
/// both scopes behind one undo overlay.
- (void)commitDeleteChat:(int64_t)chatId globally:(BOOL)globally {
	self.chatPendingDeletion = chatId;
	[self.tableView reloadData];

	__weak typeof(self) weakSelf = self;
	[TGSnackbar showInView:self.navigationController.view
					  text:TGLocalized(@"Chat deleted.")
				   seconds:5
				  onCommit:^{
		if (globally)
			[[TGChatListStore shared] deleteChatForEveryone:chatId completion:nil];
		else
			[[TGChatListStore shared] deleteChat:chatId];
		TGChatListViewController *me = weakSelf;
		me.chatPendingDeletion = 0;
		[me reload];
	}];

	// UNDO simply never commits; the row has to come back when it does.
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6.0 * NSEC_PER_SEC)),
			dispatch_get_main_queue(), ^{
		TGChatListViewController *me = weakSelf;
		if (me.chatPendingDeletion == chatId){
			me.chatPendingDeletion = 0;
			[me.tableView reloadData];
		}
	});
}

#pragma mark - swipe actions

/// Swipe a row left for Mute, Archive and Delete, the way their iOS client
/// does. The API for more than a single Delete arrived in iOS 8; this is the
/// system path, and the older one lives in the section below.
- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
	if (self.searchResults)
		return NO;
	NSInteger index = indexPath.row - (NSInteger)[self headerRows].count;
	BOOL valid = index >= 0 && index < (NSInteger)[self visibleChats].count;
	return TGChatRowIsSelectable(self.editingChats || self.tableView.editing,
			[TGCapabilities canSwipeRowActions], valid);
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style
		forRowAtIndexPath:(NSIndexPath *)indexPath {
	// Required for the swipe to appear; the buttons below do the work.
}

- (NSArray *)tableView:(UITableView *)tableView editActionsForRowAtIndexPath:(NSIndexPath *)indexPath {
	Class rowAction = NSClassFromString(@"UITableViewRowAction");
	NSInteger index = indexPath.row - (NSInteger)[self headerRows].count;
	NSArray *chats = [self visibleChats];
	if (!rowAction || index < 0 || index >= (NSInteger)chats.count)
		return @[];
	NSDictionary *chat = chats[index];
	BOOL muted = [chat[@"isMuted"] boolValue];
	BOOL isSaved = [chat[@"isSaved"] boolValue];
	BOOL isGroup = [chat[@"isGroup"] boolValue];

	__weak typeof(self) weakSelf = self;
	void (^run)(NSString *) = ^(NSString *choice){
		TGChatListViewController *me = weakSelf;
		[me.tableView setEditing:NO animated:YES];
		me.actionChat = chat;
		[me runChatAction:choice];
	};
	id delete = [rowAction rowActionWithStyle:UITableViewRowActionStyleDestructive
										title:(isGroup ? TGLocalized(@"Leave") : TGLocalized(@"Delete"))
									  handler:^(id action, NSIndexPath *path){ run(@"Delete"); }];
	if (isSaved)
		return @[delete];

	id archive = [rowAction rowActionWithStyle:UITableViewRowActionStyleNormal
										 title:(self.showsArchive ? TGLocalized(@"Unarchive") : TGLocalized(@"Archive"))
									   handler:^(id action, NSIndexPath *path){ run(@"Archive"); }];
	[archive setBackgroundColor:[[TGTheme shared] archiveActionColour]];

	id mute = [rowAction rowActionWithStyle:UITableViewRowActionStyleNormal
									  title:(muted ? TGLocalized(@"Unmute") : TGLocalized(@"Mute"))
									handler:^(id action, NSIndexPath *path){ run(@"Mute"); }];
	[mute setBackgroundColor:[[TGTheme shared] muteActionColour]];

	// Official ChatListItem trailing order (outermost -> innermost): Archive, Delete, Mute.
	return @[archive, delete, mute];
}

- (id)tableView:(UITableView *)tableView leadingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
	Class configClass = NSClassFromString(@"UISwipeActionsConfiguration");
	Class actionClass = NSClassFromString(@"UIContextualAction");
	if (!configClass || !actionClass)
		return nil;
	NSInteger index = indexPath.row - (NSInteger)[self headerRows].count;
	NSArray *chats = [self visibleChats];
	if (index < 0 || index >= (NSInteger)chats.count)
		return nil;
	NSDictionary *chat = chats[index];
	BOOL unread = [chat[@"markedUnread"] boolValue] ||
				  [chat[@"unread"] integerValue] > 0;
	BOOL pinned = [chat[@"isPinned"] boolValue];
	__weak typeof(self) weakSelf = self;
	id readAction = [actionClass contextualActionWithStyle:0
													 title:(unread ? TGLocalized(@"Read") : TGLocalized(@"Unread"))
												   handler:^(id action, UIView *sourceView, void (^completionHandler)(BOOL)){
		weakSelf.actionChat = chat;
		[weakSelf runChatAction:(unread ? @"Mark as Read" : @"Mark as Unread")];
		completionHandler(YES);
	}];
	[readAction setBackgroundColor:[[TGTheme shared] accentColour]];
	id pinAction = [actionClass contextualActionWithStyle:0
													title:(pinned ? TGLocalized(@"Unpin") : TGLocalized(@"Pin"))
												  handler:^(id action, UIView *sourceView, void (^completionHandler)(BOOL)){
		weakSelf.actionChat = chat;
		[weakSelf runChatAction:@"Pin"];
		completionHandler(YES);
	}];
	[pinAction setBackgroundColor:[[TGTheme shared] onlineColour]];
	id config = [configClass configurationWithActions:@[readAction, pinAction]];
	return config;
}

#pragma mark - swipe actions before iOS 8

/// The cell that is actually open. A reload can leave the weak pointer aimed
/// at a cell already back in the reuse pool; that cell has closed itself and
/// must not swallow the next tap on the list.
- (TGChatRowCell *)openSwipeCell {
	TGChatRowCell *cell = self.swipeActionsCell;
	if (!cell || !cell.swipeActionsOpen){
		self.swipeActionsCell = nil;
		self.swipeActionsChat = nil;
		return nil;
	}
	return cell;
}

/// The same rows - and the same exclusion of search and table editing - that
/// canEditRowAtIndexPath: answers for the system's own actions above iOS 8.
- (BOOL)swipeActionsCanStartAtPath:(NSIndexPath *)path {
	if (!path || self.searchResults || self.editingChats || self.tableView.editing)
		return NO;
	NSInteger index = path.row - (NSInteger)[self headerRows].count;
	return index >= 0 && index < (NSInteger)[self visibleChats].count;
}

- (void)installLegacySwipeActions {
	// UITableViewRowAction owns the swipe from iOS 8; do not put a second
	// recognizer in its way there.
	if ([TGCapabilities canSwipeRowActions])
		return;

	UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc]
			initWithTarget:self action:@selector(swipeActionsPan:)];
	pan.delegate = self;
	[self.tableView addGestureRecognizer:pan];
	self.swipeActionsPan = pan;
	// Vertical drags have to scroll at once; this pan decides in a few points
	// whether it is horizontal and fails itself otherwise.
	if ([self.tableView respondsToSelector:@selector(panGestureRecognizer)])
		[self.tableView.panGestureRecognizer requireGestureRecognizerToFail:pan];

	// The tap only exists to close an open row. Its delegate refuses touches
	// while no row is open, so ordinary row selection is untouched.
	UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc]
			initWithTarget:self action:@selector(swipeActionsTableTapped:)];
	tap.delegate = self;
	tap.cancelsTouchesInView = YES;
	[self.tableView addGestureRecognizer:tap];
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
	if (gesture != self.swipeActionsPan)
		return YES;

	UIPanGestureRecognizer *pan = (UIPanGestureRecognizer *)gesture;
	CGPoint delta = [pan translationInView:self.tableView];
	CGPoint velocity = [pan velocityInView:self.tableView];
	if (!TGChatListSwipeGestureShouldBegin(delta, velocity))
		return NO;

	NSIndexPath *path = [self.tableView indexPathForRowAtPoint:
			[pan locationInView:self.tableView]];
	return [self swipeActionsCanStartAtPath:path];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
	if (![gesture isKindOfClass:UITapGestureRecognizer.class])
		return YES;
	if (![self openSwipeCell])
		return NO;

	// The action buttons sit directly under the swiped row. Taking
	// their touches would close the row before the button could run.
	TGChatRowCell *cell = self.swipeActionsCell;
	if (TGChatListIsTouchInsideActionButton(touch.view, cell.contentView))
		return NO;
	return YES;
}

- (void)swipeActionsTableTapped:(UITapGestureRecognizer *)tap {
	if (tap.state != UIGestureRecognizerStateEnded)
		return;
	// The table may still deliver the touch after the recognizer closes the
	// row; selection has to stay cancelled for that one tap.
	self.swipeActionsSuppressSelection = YES;
	[self closeSwipeActionsAnimated:YES];
	__weak typeof(self) weakSelf = self;
	dispatch_async(dispatch_get_main_queue(), ^{
		weakSelf.swipeActionsSuppressSelection = NO;
	});
}

- (NSIndexPath *)tableView:(UITableView *)tableView willSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	if (self.swipeActionsCell || self.swipeActionsSuppressSelection){
		[self closeSwipeActionsAnimated:NO];
		return nil;
	}
	return indexPath;
}

- (BOOL)beginSwipeActionsAtPath:(NSIndexPath *)path {
	if (![self swipeActionsCanStartAtPath:path])
		return NO;

	NSInteger index = path.row - (NSInteger)[self headerRows].count;
	NSDictionary *chat = [self visibleChats][(NSUInteger)index];
	TGChatRowCell *cell = (TGChatRowCell *)[self.tableView cellForRowAtIndexPath:path];
	if (![cell isKindOfClass:TGChatRowCell.class])
		return NO;

	// Two rows open at once would leave two chat previews half hidden.
	[self closeSwipeActionsAnimated:NO];
	self.swipeActionsCell = cell;
	self.swipeActionsChat = chat;

	BOOL muted = [chat[@"isMuted"] boolValue];
	BOOL pinned = [chat[@"isPinned"] boolValue];
	BOOL isGroup = [chat[@"isGroup"] boolValue];
	BOOL isSaved = [chat[@"isSaved"] boolValue] ||
			([chat[@"id"] longLongValue] != 0 &&
			 [chat[@"id"] longLongValue] == [TGChatListStore shared].savedMessagesChatId);
	BOOL unread = [chat[@"markedUnread"] boolValue] ||
				  [chat[@"unread"] integerValue] > 0;

	// Official ChatListItem.swift revealOptions:
	// - In Archive: Pin/Unpin (green), Delete (red), Unarchive (grey)
	// - Saved Messages: Delete (red) only (no Mute, no Archive)
	// - Main list: Mute/Unmute (orange), Delete/Leave (red), Archive (grey)
	NSMutableArray *trailingTitles = [NSMutableArray array];
	NSMutableArray *trailingColours = [NSMutableArray array];
	if (self.showsArchive) {
		[trailingTitles addObject:(pinned ? @"Unpin" : @"Pin")];
		[trailingColours addObject:[[TGTheme shared] onlineColour]];
		[trailingTitles addObject:(isGroup ? @"Leave" : @"Delete")];
		[trailingColours addObject:[[TGTheme shared] destructiveColour]];
		[trailingTitles addObject:@"Unarchive"];
		[trailingColours addObject:[[TGTheme shared] archiveActionColour]];
	} else if (isSaved) {
		[trailingTitles addObject:@"Delete"];
		[trailingColours addObject:[[TGTheme shared] destructiveColour]];
	} else {
		[trailingTitles addObject:(muted ? @"Unmute" : @"Mute")];
		[trailingColours addObject:[[TGTheme shared] muteActionColour]];
		[trailingTitles addObject:(isGroup ? @"Leave" : @"Delete")];
		[trailingColours addObject:[[TGTheme shared] destructiveColour]];
		[trailingTitles addObject:@"Archive"];
		[trailingColours addObject:[[TGTheme shared] archiveActionColour]];
	}

	// Leading actions (right swipe, revealed on the left): Read/Unread, Pin/Unpin
	NSArray *leadingTitles = @[
		unread ? @"Read" : @"Unread",
		pinned ? @"Unpin" : @"Pin",
	];
	NSArray *leadingColours = @[
		[[TGTheme shared] accentColour],
		[[TGTheme shared] onlineColour],
	];

	[cell revealSwipeActionsWithTrailingTitles:trailingTitles
	                           trailingColours:trailingColours
	                             leadingTitles:leadingTitles
	                            leadingColours:leadingColours
	                                    target:self
	                                    action:@selector(swipeActionButtonTapped:)];
	return YES;
}

/// A row opened by itglegacy://swiperow: a pan cannot be sent over SSH on iOS 6.
- (void)openSwipeActionsAtRow:(NSInteger)row {
	NSIndexPath *path = [NSIndexPath indexPathForRow:row + (NSInteger)[self headerRows].count
										   inSection:0];
	[self.tableView layoutIfNeeded];
	TGChatRowCell *cell = (TGChatRowCell *)[self.tableView cellForRowAtIndexPath:path];
	if (!cell) {
		[self.tableView scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionNone animated:NO];
		[self.tableView layoutIfNeeded];
	}
	BOOL ok = [self beginSwipeActionsAtPath:path];
	NSLog(@"[SWIPE] openSwipeActionsAtRow: row=%ld path=%@ ok=%d cell=%@", (long)row, path, ok, self.swipeActionsCell);
	if (ok) {
		[self.swipeActionsCell openTrailingSwipeActionsAnimated:NO];
#if TG_DEV
		[[NSUserDefaults standardUserDefaults] removeObjectForKey:@"TGOpenSwipeRow"];
#endif
	}
}

- (void)swipeActionsPan:(UIPanGestureRecognizer *)pan {
	if (pan.state == UIGestureRecognizerStateBegan){
		NSIndexPath *path = [self.tableView indexPathForRowAtPoint:
				[pan locationInView:self.tableView]];
		if ([self beginSwipeActionsAtPath:path])
			[self.swipeActionsCell setSwipeActionsOffset:[pan translationInView:self.tableView].x];
		return;
	}

	TGChatRowCell *cell = self.swipeActionsCell;
	if (!cell)
		return;

	if (pan.state == UIGestureRecognizerStateChanged){
		[cell setSwipeActionsOffset:[pan translationInView:self.tableView].x];
		return;
	}

	CGFloat dx = [pan translationInView:self.tableView].x;
	CGPoint velocity = [pan velocityInView:self.tableView];

	if (dx < 0){
		BOOL open = pan.state == UIGestureRecognizerStateEnded &&
				(dx <= -TGHalf(cell.trailingActionsWidth) ||
				 velocity.x <= -kSwipeFlickVelocity);
		if (open)
			[cell openTrailingSwipeActionsAnimated:YES];
		else
			[self closeSwipeActionsAnimated:YES];
	} else if (dx > 0){
		BOOL open = pan.state == UIGestureRecognizerStateEnded &&
				(dx >= TGHalf(cell.leadingActionsWidth) ||
				 velocity.x >= kSwipeFlickVelocity);
		if (open)
			[cell openLeadingSwipeActionsAnimated:YES];
		else
			[self closeSwipeActionsAnimated:YES];
	} else {
		[self closeSwipeActionsAnimated:YES];
	}
}

/// Buttons say Unmute, Unarchive, Leave, Unpin; the action names stay Mute,
/// Archive, Delete, Pin, exactly the words runChatAction expects.
- (void)swipeActionButtonTapped:(UIButton *)button {
	NSDictionary *chat = self.swipeActionsChat;
	TGChatRowCell *cell = self.swipeActionsCell;
	NSString *title = [button titleForState:UIControlStateNormal] ?: button.titleLabel.text;
	if (!chat)
		return;

	if ([title isEqualToString:@"Unmute"])
		title = @"Mute";
	else if ([title isEqualToString:@"Unarchive"])
		title = @"Archive";
	else if ([title isEqualToString:@"Leave"])
		title = @"Delete";
	else if ([title isEqualToString:@"Unpin"])
		title = @"Pin";
	else if ([title isEqualToString:@"Read"])
		title = @"Mark as Read";
	else if ([title isEqualToString:@"Unread"])
		title = @"Mark as Unread";

	self.actionChat = chat;
	[self runChatAction:title];
	[cell closeSwipeActionsAnimated:YES];
	self.swipeActionsCell = nil;
	self.swipeActionsChat = nil;
}

- (void)closeSwipeActionsAnimated:(BOOL)animated {
	TGChatRowCell *cell = self.swipeActionsCell;
	self.swipeActionsCell = nil;
	self.swipeActionsChat = nil;
	[cell closeSwipeActionsAnimated:animated];
}

/// A scroll of any kind - the user's drag, or a programmatic move - leaves
/// no row open.
- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
	if (scrollView == self.tableView)
		[self closeSwipeActionsAnimated:YES];
}

/// reloadData builds or reuses cells for every visible row. Closing here is
/// what makes a reload close a swiped row even when its cell is reused.
- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell
		forRowAtIndexPath:(NSIndexPath *)indexPath {
	if (self.swipeActionsCell)
		[self closeSwipeActionsAnimated:NO];
	// Every reloadData drops the selection and some of them (rotation, the
	// folder merge) do not ask for it back. The row being drawn is the one
	// place they all pass: the table's selection alone does not repaint a
	// cell already being displayed, so the cell is told too.
	if (!cell.selected && indexPath.row == [self activeChatRowIfPad]){
		[tableView selectRowAtIndexPath:indexPath animated:NO
				scrollPosition:UITableViewScrollPositionNone];
		[cell setSelected:YES animated:NO];
	}
}

@end
