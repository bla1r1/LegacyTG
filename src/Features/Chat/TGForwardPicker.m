#import "TGObservers.h"
#import "TGForwardPicker.h"
#import "TGLocalization.h"
#import "TGMessageStore.h"
#import "TGChatListStore.h"
#import "TGContactsStore.h"
#import "TGGroupStore.h"
#import "TGSearchStore.h"
#import "TGIcons.h"
#import "TGTheme.h"
#import "TGStyle.h"
#import "TGChatParityModel.h"
#import "TGShareSheetView.h"
#import "TGEmojiPanel.h"
#import "TGBarItem.h"
#import "TGLabel.h"
#import "TGControls.h"
#import "TGPresent.h"
#import "TGSnackbar.h"

static const CGFloat kPickerAvatarSide = 54.0f;

@interface TGForwardPicker () <TGEmojiPanelDelegate>
@property (nonatomic, strong) TGShareSheetView *sheetView;
@property (nonatomic, strong) TGEmojiPanel *emojiPanel;

@property (nonatomic, strong) NSArray *chats;
@property (nonatomic, strong) NSArray *recentChats;
@property (nonatomic, strong) NSArray *remoteChats;
@property (nonatomic, strong) NSArray *contacts;
@property (nonatomic, assign) BOOL contactsLoaded;
@property (nonatomic, strong) NSMutableDictionary *avatars;   // fileId -> UIImage
@property (nonatomic, strong) NSMutableSet *avatarsRequested;
@property (nonatomic, strong) NSMutableSet *selectedChatIds;
@property (nonatomic, strong) NSMutableArray *selectedOrder;  // NSNumber chatIds in pick order
@property (nonatomic, strong) NSMutableDictionary *selectedTopicByChat;
@property (nonatomic, strong) NSMutableDictionary *selectedTopicTitleByChat;
@property (nonatomic, copy) NSString *query;
@property (nonatomic, assign) NSInteger selectedFolderId;
@property (nonatomic, assign) TGShareSheetSegment segment;
@property (nonatomic, assign) BOOL multiSelectMode;
@property (nonatomic, assign) BOOL startAtEnabled;

// Inline forum topics drill-down state
@property (nonatomic, strong) NSDictionary *activeForumChat;
@property (nonatomic, strong) NSArray *activeForumTopics;
@property (nonatomic, assign) BOOL loadingTopics;
@property (nonatomic, assign) NSUInteger searchGeneration;
@end

@implementation TGForwardPicker

- (instancetype)init {
	return [super initWithStyle:UITableViewStylePlain];
}

- (void)applyTheme {
	[super applyTheme];
	self.view.backgroundColor = [[TGTheme shared] listBackgroundColour];
	self.tableView.backgroundColor = [[TGTheme shared] listBackgroundColour];
	[self.sheetView applyTheme];
	[self.emojiPanel applyTheme];
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindPicker;
	self.chats = [TGMessageStore shared].chats ?: @[];
	self.recentChats = @[];
	self.remoteChats = @[];
	self.contacts = @[];
	self.avatars = [NSMutableDictionary dictionary];
	self.avatarsRequested = [NSMutableSet set];
	self.selectedChatIds = [NSMutableSet set];
	self.selectedOrder = [NSMutableArray array];
	self.selectedTopicByChat = [NSMutableDictionary dictionary];
	self.selectedTopicTitleByChat = [NSMutableDictionary dictionary];
	self.query = @"";
	self.selectedFolderId = 0;
	self.segment = TGShareSheetSegmentChats;

	if ([self respondsToSelector:@selector(setEdgesForExtendedLayout:)])
		self.edgesForExtendedLayout = UIRectEdgeNone;

	self.tableView.scrollEnabled = NO;
	self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
	self.tableView.backgroundColor = [[TGTheme shared] listBackgroundColour];
	[[TGTheme shared] styleNavigationBar:self.navigationController.navigationBar];

	self.sheetView = [[TGShareSheetView alloc] initWithFrame:self.view.bounds];
	[self.view addSubview:self.sheetView];

	__weak typeof(self) weakSelf = self;
	self.sheetView.onQueryChanged = ^(NSString *q){
		[weakSelf handleQueryChanged:q];
	};
	self.sheetView.onSelectFolder = ^(NSInteger folderId){
		TGForwardPicker *me = weakSelf;
		if (!me) return;
		me.selectedFolderId = folderId;
		[me refreshFolders];
		[me refreshList];
	};
	self.sheetView.onSegmentChanged = ^(TGShareSheetSegment seg){
		TGForwardPicker *me = weakSelf;
		if (!me) return;
		me.segment = seg;
		if (seg == TGShareSheetSegmentContacts && !me.contactsLoaded)
			[me loadContacts];
		[me refreshList];
	};
	self.sheetView.onTapPeer = ^(NSDictionary *peer){
		[weakSelf handlePeerTapped:peer];
	};
	self.sheetView.onTapTopic = ^(NSDictionary *topic){
		[weakSelf handleTopicPicked:topic];
	};
	self.sheetView.onToggleStartAt = ^{
		TGForwardPicker *me = weakSelf;
		if (!me) return;
		me.startAtEnabled = !me.startAtEnabled;
		[me updateStartAtState];
	};
	self.sheetView.onToggleEmoji = ^{
		[weakSelf toggleEmojiPanel];
	};
	self.sheetView.onPrimaryAction = ^{
		[weakSelf primaryActionTapped];
	};
	self.sheetView.onSendHold = ^(UIView *sourceView){
		[weakSelf showSendOptionsFromView:sourceView];
	};

	[self refreshFolders];
	[self updateStartAtState];
	[self updateNavigationItems];

	[TGObservers observe:TGThemeChangedNotification owner:self usingBlock:^(NSNotification *note){
		TGForwardPicker *me = weakSelf;
		if (!me) return;
		[TGIcons flush];
		[me applyTheme];
		[me updateNavigationItems];
	}];
	[TGObservers observe:TGChatListStoreChangedNotification owner:self usingBlock:^(NSNotification *note){
		TGForwardPicker *me = weakSelf;
		if (!me) return;
		me.chats = [TGMessageStore shared].chats ?: @[];
		[me refreshFolders];
		[me fetchMissingAvatarsIn:me.chats];
		[me refreshList];
	}];
	[TGObservers observe:UIKeyboardWillShowNotification owner:self usingBlock:^(NSNotification *note){
		TGForwardPicker *me = weakSelf;
		if (!me) return;
		CGRect kb = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
		CGRect local = [me.view convertRect:kb fromView:nil];
		CGFloat kh = MAX(0.0f, CGRectGetMaxY(me.view.bounds) - CGRectGetMinY(local));
		[me hideEmojiPanelKeepKeyboard:YES];
		[me.sheetView setBottomKeyboardHeight:kh];
	}];
	[TGObservers observe:UIKeyboardWillHideNotification owner:self usingBlock:^(NSNotification *note){
		TGForwardPicker *me = weakSelf;
		if (!me || (me.emojiPanel && !me.emojiPanel.hidden)) return;
		[me.sheetView setBottomKeyboardHeight:0.0f];
	}];

	[self fetchMissingAvatarsIn:self.chats];
	[self refreshAll];

	[[TGMessageStore shared] topChatsWithCompletion:^(NSArray *chats){
		TGForwardPicker *me = weakSelf;
		if (!me) return;
		me.chats = [TGMessageStore shared].chats ?: @[];
		me.recentChats = chats ?: @[];
		[me fetchMissingAvatarsIn:me.chats];
		[me fetchMissingAvatarsIn:me.recentChats];
		[me refreshList];
	}];

	if (!self.shareLink.length && self.sourceChatId != 0 && self.sourceMessageId != 0) {
		[[TGMessageStore shared] linkToMessage:self.sourceMessageId
										inChat:self.sourceChatId
									completion:^(NSString *link){
			TGForwardPicker *me = weakSelf;
			if (!me || !link.length) return;
			me.shareLink = link;
			[me updateBottomAction];
		}];
	}
}

- (void)viewDidLayoutSubviews {
	[super viewDidLayoutSubviews];
	self.sheetView.frame = self.view.bounds;
	if (self.emojiPanel && !self.emojiPanel.hidden) {
		CGFloat eh = [TGEmojiPanel preferredHeight];
		self.emojiPanel.frame = CGRectMake(0, self.view.bounds.size.height - eh,
				self.view.bounds.size.width, eh);
	}
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - navigation bar

- (void)updateNavigationItems {
	if (self.activeForumChat) {
		self.title = self.activeForumChat[@"title"] ?: TGLocalized(@"Forward");
		self.navigationItem.leftBarButtonItem = [TGBarItem plainItemWithTitle:TGLocalized(@"Back")
																	   target:self
																	   action:@selector(closeForumTopics)];
		self.navigationItem.rightBarButtonItem = nil;
		return;
	}

	if (self.multiSelectMode && self.selectedChatIds.count > 0) {
		self.title = [NSString stringWithFormat:@"%lu %@",
				(unsigned long)self.selectedChatIds.count, TGLocalized(@"Selected")];
	} else {
		self.title = TGLocalized(@"Forward");
	}

	UIButton *close = TGGlyphButton([TGIcons glyphNamed:@"close"
			colour:[[TGTheme shared] barButtonColour] side:TGMetricMenuGlyph],
			CGRectMake(0, 0, TGMetricRow, TGMetricRow), self, @selector(cancel));
	self.navigationItem.leftBarButtonItem = [TGBarItem itemWithView:close];

	if (self.multiSelectMode) {
		self.navigationItem.rightBarButtonItem = [TGBarItem plainItemWithTitle:TGLocalized(@"Options")
																		target:self
																		action:@selector(showForwardOptions)];
	} else {
		self.navigationItem.rightBarButtonItem = [TGBarItem plainItemWithTitle:TGLocalized(@"Select")
																		target:self
																		action:@selector(toggleMultiSelect)];
	}
}

- (void)toggleMultiSelect {
	self.multiSelectMode = !self.multiSelectMode;
	[self.sheetView setMultiSelect:self.multiSelectMode];
	[self updateNavigationItems];
	[self updateBottomAction];
}

#pragma mark - folders & contacts

- (void)refreshFolders {
	NSArray *folders = [TGMessageStore shared].folders ?: @[];
	NSMutableDictionary *unreads = [NSMutableDictionary dictionary];
	for (NSDictionary *f in folders) {
		NSNumber *fid = f[@"id"];
		if (![fid isKindOfClass:NSNumber.class])
			continue;
		NSInteger count = 0;
		for (NSDictionary *c in self.chats) {
			NSArray *fids = c[@"folderIds"];
			if ([fids isKindOfClass:NSArray.class] && [fids containsObject:fid]) {
				if ([c[@"unread"] integerValue] > 0 || [c[@"markedUnread"] boolValue])
					count++;
			}
		}
		if (count > 0)
			unreads[fid] = @(count);
	}
	[self.sheetView setFolders:folders unreadByFolder:unreads selectedFolderId:self.selectedFolderId];
}

- (void)loadContacts {
	self.contactsLoaded = YES;
	__weak typeof(self) weakSelf = self;
	[[TGContactsStore shared] contactsWithCompletion:^(NSArray *users){
		TGForwardPicker *me = weakSelf;
		if (!me) return;
		NSMutableArray *normalized = [NSMutableArray arrayWithCapacity:users.count];
		for (NSDictionary *u in users ?: @[]) {
			if (![u isKindOfClass:NSDictionary.class] || !u[@"id"])
				continue;
			NSString *name = [u[@"name"] isKindOfClass:NSString.class] ? u[@"name"] : @"";
			if (!name.length) {
				NSString *fn = [u[@"first_name"] isKindOfClass:NSString.class] ? u[@"first_name"]
						: ([u[@"firstName"] isKindOfClass:NSString.class] ? u[@"firstName"] : @"");
				NSString *ln = [u[@"last_name"] isKindOfClass:NSString.class] ? u[@"last_name"]
						: ([u[@"lastName"] isKindOfClass:NSString.class] ? u[@"lastName"] : @"");
				name = [[NSString stringWithFormat:@"%@ %@", fn, ln]
						stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
			}
			NSMutableDictionary *entry = [NSMutableDictionary dictionary];
			entry[@"id"] = u[@"id"];
			entry[@"title"] = name.length ? name : (u[@"username"] ?: @"");
			if (u[@"username"]) entry[@"username"] = u[@"username"];
			if ([u[@"statusText"] isKindOfClass:NSString.class] && [u[@"statusText"] length])
				entry[@"status"] = u[@"statusText"];
			else if ([u[@"status"] isKindOfClass:NSString.class] && [u[@"status"] length])
				entry[@"status"] = u[@"status"];
			else if ([u[@"username"] isKindOfClass:NSString.class] && [u[@"username"] length] && name.length)
				entry[@"status"] = [@"@" stringByAppendingString:u[@"username"]];
			if (u[@"photoFileId"]) entry[@"photoFileId"] = u[@"photoFileId"];
			if (u[@"isOnline"]) entry[@"isOnline"] = u[@"isOnline"];
			[normalized addObject:entry];
		}
		me.contacts = normalized;
		[me fetchMissingAvatarsIn:me.contacts];
		if (me.segment == TGShareSheetSegmentContacts)
			[me refreshList];
	}];
}

#pragma mark - data & list

- (NSArray *)matchingItems {
	if (self.segment == TGShareSheetSegmentContacts) {
		NSString *q = [self.query lowercaseString];
		if (!q.length)
			return self.contacts;
		NSMutableArray *out = [NSMutableArray array];
		for (NSDictionary *c in self.contacts) {
			NSString *title = [c[@"title"] isKindOfClass:NSString.class] ? [c[@"title"] lowercaseString] : @"";
			NSString *uname = [c[@"username"] isKindOfClass:NSString.class] ? [c[@"username"] lowercaseString] : @"";
			if ([title rangeOfString:q].location != NSNotFound ||
					[uname rangeOfString:q].location != NSNotFound)
				[out addObject:c];
		}
		return out;
	}
	int64_t saved = [[TGMessageStore shared] savedMessagesChatId];
	return TGForwardPickerOrderedChats(self.chats, self.recentChats, self.remoteChats,
			saved, self.sourceChatId, self.selectedFolderId, self.query);
}

- (void)refreshAll {
	[self updateNavigationItems];
	[self updateBottomAction];
	[self refreshList];
}

- (void)refreshList {
	if (self.activeForumChat) {
		[self.sheetView setTopics:self.activeForumTopics loading:self.loadingTopics];
		return;
	}
	[self.sheetView setPeers:[self matchingItems]
					 avatars:self.avatars
				 selectedIds:self.selectedChatIds
				topicByChat:self.selectedTopicTitleByChat];
}

- (void)updateStartAtState {
	if (self.videoTimestamp > 0) {
		NSString *title = TGLocalizedFormat(@"Start at %@",
				TGForwardPickerTimestampText(self.videoTimestamp));
		[self.sheetView setStartAtTitle:title checked:self.startAtEnabled];
	} else {
		[self.sheetView setStartAtTitle:nil checked:NO];
	}
}

- (void)updateBottomAction {
	NSString *copyTitle = self.shareLink.length ? TGLocalized(@"Copy Link") : nil;
	[self.sheetView setSelectedCount:self.selectedChatIds.count copyActionTitle:copyTitle];
}

#pragma mark - search

- (void)handleQueryChanged:(NSString *)searchText {
	self.query = [searchText stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (!self.query.length) {
		self.remoteChats = @[];
		[self refreshList];
		return;
	}
	[self refreshList];
	if (self.segment != TGShareSheetSegmentChats)
		return;
	NSUInteger gen = ++self.searchGeneration;
	NSString *q = self.query;
	__weak typeof(self) weakSelf = self;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)),
			dispatch_get_main_queue(), ^{
		TGForwardPicker *me = weakSelf;
		if (!me || me.searchGeneration != gen || ![me.query isEqualToString:q])
			return;
		[[TGSearchStore shared] searchChatsForQuery:q completion:^(NSArray *found){
			TGForwardPicker *live = weakSelf;
			if (!live || live.searchGeneration != gen)
				return;
			live.remoteChats = found ?: @[];
			[live fetchMissingAvatarsIn:live.remoteChats];
			[live refreshList];
		}];
	});
}

#pragma mark - selection & inline forum topics

- (void)handlePeerTapped:(NSDictionary *)chat {
	NSNumber *chatId = chat[@"id"];
	if (![chatId isKindOfClass:NSNumber.class])
		return;

	if (!self.multiSelectMode) {
		if ([chat[@"isForum"] boolValue]) {
			[self openForumTopicsForChat:chat];
			return;
		}
		// Single-tap forward (like official Forward before pressing Select).
		[self.selectedChatIds removeAllObjects];
		[self.selectedOrder removeAllObjects];
		[self.selectedChatIds addObject:chatId];
		[self.selectedOrder addObject:chatId];
		[self commitSendSilently:NO];
		return;
	}

	if ([self.selectedChatIds containsObject:chatId]) {
		[self.selectedChatIds removeObject:chatId];
		[self.selectedOrder removeObject:chatId];
		[self.selectedTopicByChat removeObjectForKey:chatId];
		[self.selectedTopicTitleByChat removeObjectForKey:chatId];
		[self refreshAll];
		return;
	}
	if ([chat[@"isForum"] boolValue]) {
		[self openForumTopicsForChat:chat];
		return;
	}
	[self.selectedChatIds addObject:chatId];
	[self.selectedOrder addObject:chatId];
	[self refreshAll];
}

- (void)openForumTopicsForChat:(NSDictionary *)chat {
	[self.view endEditing:YES];
	[self hideEmojiPanelKeepKeyboard:NO];
	self.activeForumChat = chat;
	self.activeForumTopics = @[];
	self.loadingTopics = YES;
	[self updateNavigationItems];
	[self refreshList];

	int64_t cid = [chat[@"id"] longLongValue];
	__weak typeof(self) weakSelf = self;
	[[TGGroupStore shared] forumTopicsForChat:cid completion:^(NSArray *topics){
		TGForwardPicker *me = weakSelf;
		if (!me || [me.activeForumChat[@"id"] longLongValue] != cid)
			return;
		me.loadingTopics = NO;
		if (!topics.count) {
			me.activeForumChat = nil;
			[me.selectedChatIds addObject:@(cid)];
			[me.selectedOrder addObject:@(cid)];
			if (!me.multiSelectMode) {
				[me commitSendSilently:NO];
				return;
			}
			[me refreshAll];
			return;
		}
		me.activeForumTopics = topics;
		[me refreshList];
	}];
}

- (void)handleTopicPicked:(NSDictionary *)topic {
	NSDictionary *forum = self.activeForumChat;
	NSNumber *chatId = forum[@"id"];
	int64_t topicId = [topic[@"id"] longLongValue];
	if ([chatId isKindOfClass:NSNumber.class]) {
		if (topicId > 0) {
			self.selectedTopicByChat[chatId] = @(topicId);
			self.selectedTopicTitleByChat[chatId] = topic[@"name"] ?: TGLocalized(@"Topic");
		}
		if (![self.selectedChatIds containsObject:chatId]) {
			[self.selectedChatIds addObject:chatId];
			[self.selectedOrder addObject:chatId];
		}
	}
	if (!self.multiSelectMode) {
		self.activeForumChat = nil;
		[self commitSendSilently:NO];
		return;
	}
	[self closeForumTopics];
}

- (void)closeForumTopics {
	self.activeForumChat = nil;
	self.activeForumTopics = nil;
	self.loadingTopics = NO;
	[self refreshAll];
}

#pragma mark - emoji panel for comment

- (void)toggleEmojiPanel {
	if (self.emojiPanel && !self.emojiPanel.hidden) {
		[self hideEmojiPanelKeepKeyboard:YES];
		[self.sheetView.commentField becomeFirstResponder];
		return;
	}
	[self.sheetView.commentField resignFirstResponder];
	[self.sheetView.searchBar resignFirstResponder];
	CGFloat eh = [TGEmojiPanel preferredHeight];
	if (!self.emojiPanel) {
		self.emojiPanel = [[TGEmojiPanel alloc] initWithFrame:CGRectMake(0,
				self.view.bounds.size.height - eh, self.view.bounds.size.width, eh)];
		self.emojiPanel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
		self.emojiPanel.delegate = self;
		[self.view addSubview:self.emojiPanel];
	}
	[self.emojiPanel selectTab:TGEmojiPanelTabEmoji];
	self.emojiPanel.hidden = NO;
	self.emojiPanel.frame = CGRectMake(0, self.view.bounds.size.height - eh,
			self.view.bounds.size.width, eh);
	[self.view bringSubviewToFront:self.emojiPanel];
	[self.sheetView setEmojiPanelOpen:YES];
	[self.sheetView setBottomKeyboardHeight:eh];
}

- (void)hideEmojiPanelKeepKeyboard:(BOOL)keep {
	if (!self.emojiPanel || self.emojiPanel.hidden)
		return;
	self.emojiPanel.hidden = YES;
	[self.sheetView setEmojiPanelOpen:NO];
	if (!keep)
		[self.sheetView setBottomKeyboardHeight:0.0f];
}

- (void)emojiPanel:(TGEmojiPanel *)panel didPickEmoji:(NSString *)emoji {
	NSString *cur = self.sheetView.commentField.text ?: @"";
	self.sheetView.commentField.text = [cur stringByAppendingString:emoji ?: @""];
}

- (void)emojiPanelDidBackspace:(TGEmojiPanel *)panel {
	NSString *cur = self.sheetView.commentField.text ?: @"";
	if (!cur.length)
		return;
	NSRange last = [cur rangeOfComposedCharacterSequenceAtIndex:cur.length - 1];
	self.sheetView.commentField.text = [cur substringToIndex:last.location];
}

- (void)emojiPanel:(TGEmojiPanel *)panel didPickSticker:(NSDictionary *)sticker { (void)panel; (void)sticker; }
- (void)emojiPanel:(TGEmojiPanel *)panel didPickAnimation:(NSDictionary *)animation { (void)panel; (void)animation; }

#pragma mark - send & options

- (NSString *)effectiveShareLink {
	if (!self.shareLink.length)
		return nil;
	if (self.startAtEnabled && self.videoTimestamp > 0)
		return [self.shareLink stringByAppendingString:TGForwardPickerTimestampLinkSuffix(self.videoTimestamp)];
	return self.shareLink;
}

- (void)primaryActionTapped {
	if (!self.selectedChatIds.count) {
		NSString *link = [self effectiveShareLink];
		if (!link.length)
			return;
		[UIPasteboard generalPasteboard].string = link;
		[TGSnackbar showInView:self.navigationController.view ?: self.view
						  text:TGLocalized(@"Link copied.") seconds:2 onCommit:nil];
		[self cancel];
		return;
	}
	[self commitSendSilently:NO];
}

- (void)showForwardOptions {
	[self showSendOptionsFromView:nil];
}

- (void)showSendOptionsFromView:(UIView *)sourceView {
	NSMutableArray *items = [NSMutableArray array];
	NSMutableArray *keys = [NSMutableArray array];

	[items addObject:@{
		@"title"   : TGLocalized(@"Show Sender's Name"),
		@"checked" : @(!self.hideSenderName),
	}];
	[keys addObject:@"showName"];

	[items addObject:@{
		@"title"          : TGLocalized(@"Hide Sender's Name"),
		@"checked"        : @(self.hideSenderName),
		@"separatorAfter" : @(!self.hasMediaCaption),
	}];
	[keys addObject:@"hideName"];

	if (self.hasMediaCaption) {
		[items addObject:@{
			@"title"          : self.hideCaptions ? TGLocalized(@"Show Captions") : TGLocalized(@"Hide Captions"),
			@"checked"        : @(self.hideCaptions),
			@"separatorAfter" : @YES,
		}];
		[keys addObject:@"toggleCaption"];
	}

	if (self.selectedChatIds.count > 0) {
		[items addObject:@{
			@"title" : TGLocalized(@"Send Without Sound"),
			@"icon"  : @"mute",
		}];
		[keys addObject:@"sendSilent"];

		[items addObject:@{
			@"title" : TGLocalized(@"Send Message"),
			@"icon"  : @"forward",
		}];
		[keys addObject:@"sendNormal"];
	}

	__weak typeof(self) weakSelf = self;
	[TGPresent showMenu:items
			   fromView:sourceView
		   onController:self
			   onChoice:^(NSInteger index, NSString *title){
		TGForwardPicker *me = weakSelf;
		if (!me || index < 0 || index >= (NSInteger)keys.count)
			return;
		NSString *key = keys[(NSUInteger)index];
		if ([key isEqualToString:@"showName"]) {
			me.hideSenderName = NO;
			[me toast:TGLocalized(@"Sender names will be shown.")];
		} else if ([key isEqualToString:@"hideName"]) {
			me.hideSenderName = YES;
			[me toast:TGLocalized(@"Sender names will be hidden.")];
		} else if ([key isEqualToString:@"toggleCaption"]) {
			me.hideCaptions = !me.hideCaptions;
			[me toast:me.hideCaptions ? TGLocalized(@"Captions will be removed.")
									  : TGLocalized(@"Captions will be kept.")];
		} else if ([key isEqualToString:@"sendSilent"]) {
			[me commitSendSilently:YES];
		} else if ([key isEqualToString:@"sendNormal"]) {
			[me commitSendSilently:NO];
		}
	}];
}

- (void)commitSendSilently:(BOOL)silent {
	NSArray *ids = self.selectedOrder.count
			? [self.selectedOrder copy]
			: TGSelectedChatIdsInOrder(self.chats, self.selectedChatIds);
	if (!ids.count)
		return;
	NSString *comment = [self.sheetView.commentField.text stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (!comment.length)
		comment = nil;
	BOOL hideName = self.hideSenderName;
	BOOL hideCap = self.hideCaptions;
	for (NSNumber *chatId in ids) {
		int64_t topicId = [self.selectedTopicByChat[chatId] longLongValue];
		if (self.onSend) {
			self.onSend(chatId.longLongValue, topicId, hideName, hideCap, silent, comment);
		} else if (self.onPickedWithOptionsAndTopic) {
			self.onPickedWithOptionsAndTopic(chatId.longLongValue, topicId, hideName, hideCap);
		} else if (self.onPickedWithOptions) {
			self.onPickedWithOptions(chatId.longLongValue, hideName, hideCap);
		} else if (self.onPicked) {
			self.onPicked(chatId.longLongValue);
		}
	}
	[self cancel];
}

- (void)cancel {
	[self.view endEditing:YES];
	if (self.navigationController && self.navigationController.viewControllers.count > 1 &&
		self.navigationController.viewControllers.firstObject != self){
		[self.navigationController popViewControllerAnimated:YES];
	} else {
		[self dismissViewControllerAnimated:YES completion:nil];
	}
}

#pragma mark - avatars

- (void)fetchMissingAvatarsIn:(NSArray *)list {
	__weak typeof(self) weakSelf = self;
	CGFloat side = kPickerAvatarSide;
	for (NSDictionary *c in list){
		NSNumber *fileId = c[@"photoFileId"];
		if (![fileId isKindOfClass:NSNumber.class] || self.avatars[fileId] || [self.avatarsRequested containsObject:fileId])
			continue;
		[self.avatarsRequested addObject:fileId];

		[[TGMessageStore shared] downloadFile:[fileId integerValue] completion:^(NSString *path){
			if (!path.length) return;
			dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0), ^{
				UIImage *photo = [UIImage imageWithContentsOfFile:path];
				if (!photo) return;
				UIImage *rounded = [TGIcons roundedImage:photo
													size:CGSizeMake(side, side)
												  radius:TGHalf(side)
												 corners:UIRectCornerAllCorners];
				dispatch_async(dispatch_get_main_queue(), ^{
					TGForwardPicker *me = weakSelf;
					if (!me || !rounded) return;
					me.avatars[fileId] = rounded;
					[me refreshList];
				});
			});
		}];
	}
}

@end
