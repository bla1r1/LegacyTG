#import "TGObservers.h"
#import "TGForwardPicker.h"
#import "TGLocalization.h"
#import "TGMessageStore.h"
#import "TGGroupStore.h"
#import "TGIcons.h"
#import "TGTheme.h"
#import "TGUIFormat.h"
#import "TGStyle.h"
#import "TGChatParityModel.h"
#import "TGRows.h"
#import "TGBarItem.h"
#import "TGLabel.h"
#import "TGControls.h"
#import "TGPresent.h"
#import "TGAlertSheet.h"

/// The sheet's title view: "Share" over "Select Chats", as official has it.
static const CGFloat kPickerTitleWidth  = TGMetricShareTitleWidth;
static const CGFloat kPickerTitleHeight = TGMetricRow;
static const CGFloat kPickerRowHeight   = TGMetricShareRow;
static const CGFloat kPickerPanelHeight = TGMetricRow;

@interface TGForwardPicker () <UISearchBarDelegate>
@property (nonatomic, strong) NSArray *chats;
@property (nonatomic, strong) NSArray *recentChats;
@property (nonatomic, strong) NSMutableDictionary *avatars;   // fileId -> UIImage
@property (nonatomic, strong) NSMutableSet *avatarsRequested;
@property (nonatomic, strong) NSMutableSet *selectedChatIds;
@property (nonatomic, strong) NSMutableDictionary *selectedTopicByChat;
@property (nonatomic, strong) NSMutableDictionary *selectedTopicTitleByChat;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UIButton *sendButton;
@property (nonatomic, strong) UILabel *sendCountLabel;
@property (nonatomic, copy) NSString *query;
@end

@implementation TGForwardPicker

- (instancetype)init {
	return [super initWithStyle:UITableViewStylePlain];
}

- (void)applyTheme {
	[super applyTheme];
	self.tableView.backgroundColor = [[TGTheme shared] listBackgroundColour];
	self.tableView.separatorColor = [[TGTheme shared] separatorColour];
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindPicker;
	self.chats = [TGMessageStore shared].chats ?: @[];
	self.recentChats = @[];
	self.avatars = [NSMutableDictionary dictionary];
	self.avatarsRequested = [NSMutableSet set];
	self.selectedChatIds = [NSMutableSet set];
	self.selectedTopicByChat = [NSMutableDictionary dictionary];
	self.selectedTopicTitleByChat = [NSMutableDictionary dictionary];
	self.query = @"";

	if ([self respondsToSelector:@selector(setEdgesForExtendedLayout:)])
		self.edgesForExtendedLayout = UIRectEdgeNone;

	self.tableView.backgroundColor = [[TGTheme shared] listBackgroundColour];
	self.tableView.separatorColor = [[TGTheme shared] separatorColour];
	[[TGTheme shared] styleNavigationBar:self.navigationController.navigationBar];

	// The sheet's bar: X on the left, a two-line Share / Select Chats title,
	// no right item. The count lives on the Send button at the bottom.
	UIButton *close = TGGlyphButton([TGIcons glyphNamed:@"close"
			colour:[[TGTheme shared] barButtonColour] side:TGMetricMenuGlyph],
			CGRectMake(0, 0, TGMetricRow, TGMetricRow), self, @selector(cancel));
	self.navigationItem.leftBarButtonItem = [TGBarItem itemWithView:close];
	self.navigationItem.rightBarButtonItem = [TGBarItem plainItemWithTitle:TGLocalized(@"Options")
	                                                                target:self
	                                                                action:@selector(showForwardOptions)];

	[self buildTitleView];

	self.searchBar = [[UISearchBar alloc] initWithFrame:
			CGRectMake(0, 0, self.tableView.bounds.size.width, TGMetricRow)];
	self.searchBar.placeholder = TGLocalized(@"Search");
	self.searchBar.delegate = self;
	self.searchBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[[TGTheme shared] styleSearchBar:self.searchBar];
	self.tableView.tableHeaderView = self.searchBar;

	[self buildSendPanel];

	__weak typeof(self) weakSelf = self;
	[TGObservers observe:TGThemeChangedNotification owner:self usingBlock:^(NSNotification *note){
		TGForwardPicker *me = weakSelf;
		if (!me) return;
		[TGIcons flush];
		[me applyTheme];
		[[TGTheme shared] styleSearchBar:me.searchBar];
		[me rebuildSections];
	}];

	[self fetchMissingAvatars];
	[self updateSendItem];
	[self rebuildSections];

	[[TGMessageStore shared] topChatsWithCompletion:^(NSArray *chats){
		TGForwardPicker *me = weakSelf;
		if (!me)
			return;
		me.recentChats = chats ?: @[];
		[me fetchMissingAvatars];
		[me rebuildSections];
		[me updateEmptyState];
	}];
}

- (void)buildTitleView {
	UIView *box = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kPickerTitleWidth,
			kPickerTitleHeight)];
	CGFloat top = TGCenteredOrigin(kPickerTitleHeight, TGMetricLineRow + TGMetricLineMicro);
	UILabel *title = TGLabelWith(TGLabelBarTitle, CGRectMake(0, top,
			kPickerTitleWidth, TGMetricLineRow), nil);
	title.text = TGLocalized(@"Share");
	title.textAlignment = NSTextAlignmentCenter;
	[box addSubview:title];

	UILabel *subtitle = TGLabelWith(TGLabelBarSubtitle, CGRectMake(0,
			top + TGMetricLineRow, kPickerTitleWidth, TGMetricLineMicro), nil);
	subtitle.text = TGLocalized(@"Select Chats");
	subtitle.textAlignment = NSTextAlignmentCenter;
	[box addSubview:subtitle];
	self.navigationItem.titleView = box;
}

- (void)buildSendPanel {
	UIView *panel = [[UIView alloc] initWithFrame:CGRectMake(0,
			self.view.bounds.size.height - kPickerPanelHeight,
			self.view.bounds.size.width, kPickerPanelHeight)];
	panel.tag = 0x71A1;
	panel.backgroundColor = [[TGTheme shared] inputBarColour];
	panel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;

	UIView *hair = [[UIView alloc] initWithFrame:CGRectMake(0, 0,
			panel.bounds.size.width, TGMetricHairline)];
	hair.backgroundColor = [[TGTheme shared] separatorColour];
	hair.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[panel addSubview:hair];

	self.sendButton = TGAccentButton(TGLocalized(@"Send"), TGFontBodyStrong(), self, @selector(send));
	self.sendButton.frame = CGRectMake(TGMetricPadLarge, TGMetricPadSmall,
			panel.bounds.size.width - TGDoubled(TGMetricPadLarge),
			kPickerPanelHeight - TGDoubled(TGMetricPadSmall));
	self.sendButton.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[panel addSubview:self.sendButton];

	self.sendCountLabel = TGLabelWith(TGLabelCaptionStrong, CGRectMake(CGRectGetMaxX(self.sendButton.frame) - TGMetricRow,
			CGRectGetMinY(self.sendButton.frame), TGMetricPadLarge, self.sendButton.bounds.size.height), nil);
	self.sendCountLabel.textColor = [[TGTheme shared] onAccentColour];
	self.sendCountLabel.textAlignment = NSTextAlignmentCenter;
	self.sendCountLabel.hidden = YES;
	[panel addSubview:self.sendCountLabel];

	[self.view addSubview:panel];
	UIEdgeInsets insets = self.tableView.contentInset;
	insets.bottom = kPickerPanelHeight;
	self.tableView.contentInset = insets;
	self.tableView.scrollIndicatorInsets = insets;
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)cancel {
	if (self.navigationController && self.navigationController.viewControllers.count > 1 &&
		self.navigationController.viewControllers.firstObject != self){
		[self.navigationController popViewControllerAnimated:YES];
	} else {
		[self dismissViewControllerAnimated:YES completion:nil];
	}
}

#pragma mark - what the table shows

- (NSArray *)matchingChats {
	// Official ShareScreen lists Saved Messages first (unless already in it),
	// then recent peers, then the rest of the chat list, deduplicated.
	int64_t saved = [[TGMessageStore shared] savedMessagesChatId];
	NSMutableArray *ordered = [NSMutableArray array];
	NSMutableSet *seen = [NSMutableSet set];
	void (^append)(NSDictionary *) = ^(NSDictionary *chat) {
		if (![chat isKindOfClass:NSDictionary.class])
			return;
		NSNumber *cid = chat[@"id"];
		if (![cid isKindOfClass:NSNumber.class])
			return;
		int64_t chatId = cid.longLongValue;
		if (chatId == self.sourceChatId || [seen containsObject:cid])
			return;
		[seen addObject:cid];
		[ordered addObject:chat];
	};

	if (saved != 0 && saved != self.sourceChatId) {
		for (NSDictionary *chat in self.chats) {
			if ([chat[@"id"] longLongValue] == saved || [chat[@"isSaved"] boolValue]) {
				append(chat);
				break;
			}
		}
	}
	if (!self.query.length) {
		for (NSDictionary *chat in self.recentChats)
			append(chat);
	}
	for (NSDictionary *chat in self.chats)
		append(chat);

	if (!self.query.length)
		return ordered;

	NSMutableArray *matches = [NSMutableArray array];
	for (NSDictionary *chat in ordered) {
		NSString *title = chat[@"title"] ?: @"";
		NSString *username = chat[@"username"] ?: @"";
		if (TGUIFormatChatMatches(title, self.query) ||
				TGUIFormatChatMatches(username, self.query))
			[matches addObject:chat];
	}
	return matches;
}

- (void)updateSendItem {
	NSUInteger count = self.selectedChatIds.count;
	self.sendButton.enabled = count > 0;
	self.sendButton.alpha = count > 0 ? TGAlphaOpaque : TGAlphaDisabled;
	NSString *label = count > 1
			? [NSString stringWithFormat:@"%@ (%lu)", TGLocalized(@"Send"), (unsigned long)count]
			: TGLocalized(@"Send");
	[self.sendButton setTitle:label forState:UIControlStateNormal];
	self.sendCountLabel.hidden = YES;
	[self updateEmptyState];
}

- (void)updateEmptyState {
	BOOL empty = [self matchingChats].count == 0;
	if (!empty){
		if (self.tableView.backgroundView)
			[self hideEmpty];
		return;
	}
	if (!self.tableView.backgroundView)
		[self showEmptyWithImage:nil title:TGLocalized(@"No Results") subtitle:nil];
}

- (NSArray *)selectedChatIdsInOrder {
	return TGSelectedChatIdsInOrder(self.chats, self.selectedChatIds);
}

- (void)showForwardOptions {
	NSString *senderOpt = self.hideSenderName
			? TGLocalized(@"Show Sender Name")
			: TGLocalized(@"Hide Sender Name");
	NSString *captionOpt = self.hideCaptions
			? TGLocalized(@"Show Captions")
			: TGLocalized(@"Hide Captions");

	__weak typeof(self) weakSelf = self;
	[TGPresent showMenuTitles:@[senderOpt, captionOpt]
	         destructiveIndex:-1
	                 fromView:nil
	             onController:self
	                 onChoice:^(NSInteger picked){
		if (picked == 0) {
			weakSelf.hideSenderName = !weakSelf.hideSenderName;
			NSString *msg = weakSelf.hideSenderName
					? TGLocalized(@"Sender names will be hidden.")
					: TGLocalized(@"Sender names will be shown.");
			[weakSelf toast:msg];
		} else if (picked == 1) {
			weakSelf.hideCaptions = !weakSelf.hideCaptions;
			NSString *msg = weakSelf.hideCaptions
					? TGLocalized(@"Captions will be removed.")
					: TGLocalized(@"Captions will be kept.");
			[weakSelf toast:msg];
		}
	}];
}

- (void)send {
	NSArray *ids = [self selectedChatIdsInOrder];
	if (!ids.count)
		return;
	BOOL hideName = self.hideSenderName;
	BOOL hideCap = self.hideCaptions;
	for (NSNumber *chatId in ids) {
		int64_t topicId = [self.selectedTopicByChat[chatId] longLongValue];
		if (self.onPickedWithOptionsAndTopic) {
			self.onPickedWithOptionsAndTopic(chatId.longLongValue, topicId, hideName, hideCap);
		} else if (self.onPickedWithOptions) {
			self.onPickedWithOptions(chatId.longLongValue, hideName, hideCap);
		} else if (self.onPicked) {
			self.onPicked(chatId.longLongValue);
		}
	}
	[self cancel];
}

- (void)fetchMissingAvatars {
	__weak typeof(self) weakSelf = self;
	CGFloat side = TGMetricListAvatar;
	for (NSDictionary *c in self.chats){
		NSNumber *fileId = c[@"photoFileId"];
		if (![fileId isKindOfClass:NSNumber.class] || self.avatars[fileId] || [self.avatarsRequested containsObject:fileId])
			continue;
		[self.avatarsRequested addObject:fileId];

		[[TGMessageStore shared] downloadFile:[fileId integerValue] completion:^(NSString *path){
			if (!path.length) return;
			dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0), ^{
				UIImage *photo = [UIImage imageWithContentsOfFile:path];
				if (!photo) return;
				// Bake the circle into the bitmap: a corner radius on a
				// recycled scrolling layer is the mask the design rules ban.
				UIImage *rounded = [TGIcons roundedImage:photo
													size:CGSizeMake(side, side)
											  radius:TGHalf(side)
											 corners:UIRectCornerAllCorners];
				dispatch_async(dispatch_get_main_queue(), ^{
					TGForwardPicker *me = weakSelf;
					if (!me || !rounded) return;
					me.avatars[fileId] = rounded;
					[me rebuildSections];
				});
			});
		}];
	}
}

#pragma mark - search

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
	self.query = [searchText stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	[self updateEmptyState];
	[self rebuildSections];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
	[searchBar resignFirstResponder];
}

#pragma mark - rows

- (void)rebuildSections {
	NSArray *matches = [self matchingChats];
	NSMutableArray *rows = [NSMutableArray arrayWithCapacity:matches.count];
	__weak typeof(self) weakSelf = self;
	for (NSUInteger index = 0; index < matches.count; index++){
		NSDictionary *c = matches[index];
		NSString *title = c[@"title"] ?: @"";
		NSNumber *chatId = c[@"id"];
		NSString *topicName = [chatId isKindOfClass:NSNumber.class]
				? self.selectedTopicTitleByChat[chatId] : nil;
		NSString *detail = topicName.length
				? [NSString stringWithFormat:@"Topic: %@", topicName]
				: (c[@"text"] ?: @"");
		NSMutableDictionary *row = TGPeerRow(chatId, title,
				detail,
				^{ [weakSelf toggleChatAtIndex:index]; });
		row[TGRowHeight] = @(kPickerRowHeight);
		if ([c[@"isVerified"] boolValue])
			row[TGRowVerified] = @YES;

		NSNumber *fileId = c[@"photoFileId"];
		UIImage *photo = [fileId isKindOfClass:NSNumber.class]
				? self.avatars[fileId] : nil;
		if ([c[@"isSaved"] boolValue])
			photo = [TGIcons savedMessagesAvatarOfSide:TGMetricListAvatar];
		if (photo)
			row[TGRowAvatarImage] = photo;

		BOOL selected = [chatId isKindOfClass:NSNumber.class] &&
				[self.selectedChatIds containsObject:chatId];
		row[TGRowAccessory] = TGRowAccessoryCheck;
		row[TGRowChecked] = @(selected);
		[rows addObject:row];
	}

	self.sections = @[TGSection(
			TGForwardPickerSectionHeader(self.query, matches.count), nil, rows)];
	[self reloadRows];
}

- (void)toggleChatAtIndex:(NSUInteger)index {
	NSArray *matches = [self matchingChats];
	if (index >= matches.count)
		return;
	NSDictionary *chat = matches[index];
	NSNumber *chatId = chat[@"id"];
	if (![chatId isKindOfClass:NSNumber.class])
		return;
	if ([self.selectedChatIds containsObject:chatId]) {
		[self.selectedChatIds removeObject:chatId];
		[self.selectedTopicByChat removeObjectForKey:chatId];
		[self.selectedTopicTitleByChat removeObjectForKey:chatId];
		[self updateSendItem];
		[self rebuildSections];
		return;
	}
	if ([chat[@"isForum"] boolValue]) {
		__weak typeof(self) weakSelf = self;
		[[TGGroupStore shared] forumTopicsForChat:chatId.longLongValue completion:^(NSArray *topics){
			TGForwardPicker *me = weakSelf;
			if (!me) return;
			if (!topics.count) {
				[me.selectedChatIds addObject:chatId];
				[me updateSendItem];
				[me rebuildSections];
				return;
			}
			NSMutableArray *titles = [NSMutableArray array];
			for (NSDictionary *t in topics)
				[titles addObject:(t[@"name"] ?: @"Topic")];
			[TGPresent showList:titles title:TGLocalized(@"Choose Topic") destructiveIndex:-1 from:me onPick:^(NSInteger picked){
				if (picked < 0 || picked >= (NSInteger)topics.count) return;
				NSDictionary *topic = topics[(NSUInteger)picked];
				int64_t topicId = [topic[@"id"] longLongValue];
				if (topicId > 0) {
					me.selectedTopicByChat[chatId] = @(topicId);
					me.selectedTopicTitleByChat[chatId] = topic[@"name"] ?: @"Topic";
				}
				[me.selectedChatIds addObject:chatId];
				[me updateSendItem];
				[me rebuildSections];
			}];
		}];
		return;
	}
	[self.selectedChatIds addObject:chatId];
	[self updateSendItem];
	[self rebuildSections];
}

@end

// vim:ft=objc
