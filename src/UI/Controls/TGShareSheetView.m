//
// TGShareSheetView.m
//
#import "TGShareSheetView.h"
#import "TGChatRowCell.h"
#import "TGRowCell.h"
#import "TGRows.h"
#import "TGControls.h"
#import "TGLabel.h"
#import "TGIcons.h"
#import "TGLocalization.h"
#import "TGPeerStore.h"
#import "TGDateFormat.h"
#import "TGStyle.h"
#import "TGTheme.h"
#import <QuartzCore/QuartzCore.h>

static const CGFloat kShareSearchH     = TGMetricRow;
static const CGFloat kShareFolderH     = 38.0f;
static const CGFloat kShareSegmentBarH = 44.0f;
static const CGFloat kShareCommentH    = 40.0f;
static const CGFloat kShareActionBarH  = 52.0f;
static const CGFloat kShareStartAtH    = 36.0f;
static const CGFloat kShareContactRowH = 56.0f;
static const CGFloat kShareCheckSide   = 22.0f;

@interface TGShareSheetView () <UISearchBarDelegate, UITextFieldDelegate, UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong, readwrite) UISearchBar *searchBar;
@property (nonatomic, strong) UIScrollView *folderStrip;
@property (nonatomic, strong) UIView *folderHair;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;

@property (nonatomic, strong) UIView *bottomPanel;
@property (nonatomic, strong) UIView *bottomHair;
@property (nonatomic, strong) UISegmentedControl *segmentControl;
@property (nonatomic, strong) UIButton *startAtButton;
@property (nonatomic, strong) UIView *commentRow;
@property (nonatomic, strong) UIView *commentWell;
@property (nonatomic, strong, readwrite) UITextField *commentField;
@property (nonatomic, strong, readwrite) UIButton *emojiButton;
@property (nonatomic, strong, readwrite) UIButton *sendButton;

@property (nonatomic, strong) NSArray *folders;
@property (nonatomic, strong) NSDictionary *unreadByFolder;
@property (nonatomic, assign) NSInteger selectedFolderId;
@property (nonatomic, assign) TGShareSheetSegment activeSegment;
@property (nonatomic, assign) BOOL multiSelectMode;

@property (nonatomic, strong) NSArray *peers;
@property (nonatomic, assign) BOOL avatarReloadPending;
@property (nonatomic, strong) NSSet *selectedIds;
@property (nonatomic, strong) NSDictionary *topicTitleByChat;

@property (nonatomic, assign) BOOL showingTopics;
@property (nonatomic, strong) NSArray *topics;
@property (nonatomic, assign) BOOL topicsLoading;

@property (nonatomic, copy) NSString *startAtTitle;
@property (nonatomic, assign) BOOL startAtChecked;
@property (nonatomic, assign) NSUInteger selectedCount;
@property (nonatomic, copy) NSString *primaryActionTitle;
@property (nonatomic, assign) BOOL emojiOpen;
@property (nonatomic, assign) CGFloat keyboardHeight;
@end

@implementation TGShareSheetView

- (instancetype)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (!self)
		return nil;

	self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

	self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectZero];
	self.searchBar.placeholder = TGLocalized(@"Search");
	self.searchBar.delegate = self;
	[self addSubview:self.searchBar];

	self.folderStrip = [[UIScrollView alloc] initWithFrame:CGRectZero];
	self.folderStrip.showsHorizontalScrollIndicator = NO;
	self.folderStrip.scrollsToTop = NO;
	self.folderStrip.hidden = YES;
	[self addSubview:self.folderStrip];

	self.folderHair = [[UIView alloc] initWithFrame:CGRectZero];
	self.folderHair.hidden = YES;
	[self addSubview:self.folderHair];

	self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
	self.tableView.dataSource = self;
	self.tableView.delegate = self;
	if ([self.tableView respondsToSelector:@selector(setKeyboardDismissMode:)])
		self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
	self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
	[self addSubview:self.tableView];

	self.emptyLabel = TGLabelWith(TGLabelBodySecondary, CGRectZero, TGLocalized(@"No Results"));
	self.emptyLabel.textAlignment = NSTextAlignmentCenter;
	self.emptyLabel.hidden = YES;
	[self addSubview:self.emptyLabel];

	self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
	self.spinner.hidesWhenStopped = YES;
	[self addSubview:self.spinner];

	self.bottomPanel = [[UIView alloc] initWithFrame:CGRectZero];
	[self addSubview:self.bottomPanel];

	self.bottomHair = [[UIView alloc] initWithFrame:CGRectZero];
	[self.bottomPanel addSubview:self.bottomHair];

	self.segmentControl = [[UISegmentedControl alloc] initWithItems:@[
		TGLocalized(@"Chats"),
		TGLocalized(@"Contacts"),
	]];
	self.segmentControl.selectedSegmentIndex = 0;
	if ([self.segmentControl respondsToSelector:@selector(setSegmentedControlStyle:)])
		self.segmentControl.segmentedControlStyle = UISegmentedControlStyleBar;
	[self.segmentControl addTarget:self action:@selector(segmentChanged:)
				  forControlEvents:UIControlEventValueChanged];
	[self.bottomPanel addSubview:self.segmentControl];

	self.startAtButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.startAtButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
	self.startAtButton.titleLabel.font = TGFontSubhead();
	self.startAtButton.hidden = YES;
	[self.startAtButton addTarget:self action:@selector(startAtTapped)
				 forControlEvents:UIControlEventTouchUpInside];
	[self.bottomPanel addSubview:self.startAtButton];

	self.commentRow = [[UIView alloc] initWithFrame:CGRectZero];
	self.commentRow.hidden = YES;
	[self.bottomPanel addSubview:self.commentRow];

	self.commentWell = [[UIView alloc] initWithFrame:CGRectZero];
	self.commentWell.layer.cornerRadius = TGMetricCornerMedium;
	self.commentWell.layer.borderWidth = TGMetricHairline;
	[self.commentRow addSubview:self.commentWell];

	self.commentField = [[UITextField alloc] initWithFrame:CGRectZero];
	self.commentField.font = TGFontBody();
	self.commentField.placeholder = TGLocalized(@"Write a message...");
	self.commentField.returnKeyType = UIReturnKeySend;
	self.commentField.delegate = self;
	self.commentField.backgroundColor = [UIColor clearColor];
	[self.commentWell addSubview:self.commentField];

	self.emojiButton = [UIButton buttonWithType:UIButtonTypeCustom];
	[self.emojiButton addTarget:self action:@selector(emojiTapped)
			   forControlEvents:UIControlEventTouchUpInside];
	[self.commentWell addSubview:self.emojiButton];

	self.sendButton = TGAccentButton(TGLocalized(@"Send"), TGFontBodyStrong(),
			self, @selector(primaryTapped));
	UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc]
			initWithTarget:self action:@selector(sendHeld:)];
	hold.minimumPressDuration = 0.35;
	[self.sendButton addGestureRecognizer:hold];
	self.sendButton.hidden = YES;
	[self.bottomPanel addSubview:self.sendButton];

	[self applyTheme];
	return self;
}

- (void)applyTheme {
	TGTheme *theme = [TGTheme shared];
	self.backgroundColor = [theme listBackgroundColour];
	self.tableView.backgroundColor = [theme listBackgroundColour];
	self.tableView.separatorColor = [theme separatorColour];
	[[TGTheme shared] styleSearchBar:self.searchBar];
	self.folderStrip.backgroundColor = [theme cardBackgroundColour];
	self.folderHair.backgroundColor = [theme separatorColour];
	self.emptyLabel.textColor = [theme secondaryTextColour];
	self.spinner.activityIndicatorViewStyle = [theme isDark]
			? UIActivityIndicatorViewStyleWhite : UIActivityIndicatorViewStyleGray;

	self.bottomPanel.backgroundColor = [theme inputBarColour];
	self.bottomHair.backgroundColor = [theme separatorColour];
	self.segmentControl.tintColor = [theme accentColour];
	self.commentWell.backgroundColor = [theme cardBackgroundColour];
	self.commentWell.layer.borderColor = [theme separatorColour].CGColor;
	self.commentField.textColor = [theme primaryTextColour];
	[self.startAtButton setTitleColor:[theme primaryTextColour] forState:UIControlStateNormal];
	[self updateEmojiIcon];
	[self rebuildFolders];
	[self.tableView reloadData];
}

- (void)updateEmojiIcon {
	UIImage *img = self.emojiOpen ? [TGIcons botKeyboard] : [TGIcons sticker];
	[self.emojiButton setImage:img forState:UIControlStateNormal];
	[TGIcons tintButton:self.emojiButton colour:[[TGTheme shared] secondaryTextColour]];
}

#pragma mark - state setters

- (void)setFolders:(NSArray *)folders
	unreadByFolder:(NSDictionary *)unreadByFolder
  selectedFolderId:(NSInteger)folderId {
	_folders = folders ?: @[];
	_unreadByFolder = unreadByFolder ?: @{};
	_selectedFolderId = folderId;
	[self rebuildFolders];
	[self setNeedsLayout];
}

- (void)setSegment:(TGShareSheetSegment)segment {
	_activeSegment = segment;
	if (self.segmentControl.selectedSegmentIndex != (NSInteger)segment)
		self.segmentControl.selectedSegmentIndex = (NSInteger)segment;
	[self setNeedsLayout];
}

- (void)setMultiSelect:(BOOL)multiSelect {
	_multiSelectMode = multiSelect;
	[self.tableView reloadData];
	[self setNeedsLayout];
}

- (void)setPeers:(NSArray *)peers
	 selectedIds:(NSSet *)selectedIds
	topicByChat:(NSDictionary *)topicTitleByChat {
	_showingTopics = NO;
	_peers = peers ?: @[];
	_selectedIds = selectedIds ?: [NSSet set];
	_topicTitleByChat = topicTitleByChat ?: @{};
	[self.spinner stopAnimating];
	self.emptyLabel.hidden = _peers.count > 0;
	[self.tableView reloadData];
	[self setNeedsLayout];
}

- (void)setTopics:(NSArray *)topics loading:(BOOL)loading {
	_showingTopics = YES;
	_topics = topics ?: @[];
	_topicsLoading = loading;
	if (loading)
		[self.spinner startAnimating];
	else
		[self.spinner stopAnimating];
	self.emptyLabel.hidden = loading || _topics.count > 0;
	[self.tableView reloadData];
	[self setNeedsLayout];
}

- (void)setStartAtTitle:(NSString *)title checked:(BOOL)checked {
	_startAtTitle = [title copy];
	_startAtChecked = checked;
	if (title.length) {
		NSString *mark = checked ? @"☑ " : @"☐ ";
		[self.startAtButton setTitle:[mark stringByAppendingString:title]
							forState:UIControlStateNormal];
	}
	[self setNeedsLayout];
}

- (void)setSelectedCount:(NSUInteger)count copyActionTitle:(NSString *)copyActionTitle {
	_selectedCount = count;
	_primaryActionTitle = [copyActionTitle copy];
	if (count > 0) {
		NSString *title = count > 1
				? [NSString stringWithFormat:@"%@ (%lu)", TGLocalized(@"Send"), (unsigned long)count]
				: TGLocalized(@"Send");
		[self.sendButton setTitle:title forState:UIControlStateNormal];
		self.sendButton.enabled = YES;
		self.sendButton.alpha = TGAlphaOpaque;
	} else if (copyActionTitle.length) {
		[self.sendButton setTitle:copyActionTitle forState:UIControlStateNormal];
		self.sendButton.enabled = YES;
		self.sendButton.alpha = TGAlphaOpaque;
	} else {
		[self.sendButton setTitle:TGLocalized(@"Send") forState:UIControlStateNormal];
		self.sendButton.enabled = NO;
		self.sendButton.alpha = TGAlphaDisabled;
	}
	[self setNeedsLayout];
}

- (void)setEmojiPanelOpen:(BOOL)open {
	_emojiOpen = open;
	[self updateEmojiIcon];
}

- (void)setBottomKeyboardHeight:(CGFloat)keyboardHeight {
	_keyboardHeight = MAX(0.0f, keyboardHeight);
	[self setNeedsLayout];
}

#pragma mark - layout

- (void)layoutSubviews {
	[super layoutSubviews];
	CGFloat w = self.bounds.size.width;
	CGFloat h = self.bounds.size.height;
	if (w <= 0 || h <= 0)
		return;

	CGFloat topY = 0.0f;
	BOOL showSearch = !self.showingTopics;
	self.searchBar.hidden = !showSearch;
	if (showSearch) {
		self.searchBar.frame = CGRectMake(0, topY, w, kShareSearchH);
		topY += kShareSearchH;
	}

	BOOL showFolders = !self.showingTopics &&
			self.activeSegment == TGShareSheetSegmentChats &&
			self.folders.count > 0;
	self.folderStrip.hidden = !showFolders;
	self.folderHair.hidden = !showFolders;
	if (showFolders) {
		self.folderStrip.frame = CGRectMake(0, topY, w, kShareFolderH);
		self.folderHair.frame = CGRectMake(0, topY + kShareFolderH - TGMetricHairline, w, TGMetricHairline);
		topY += kShareFolderH;
	}

	BOOL showSendMode = self.multiSelectMode || self.selectedCount > 0;
	BOOL showStartAt = !showSendMode && self.startAtTitle.length > 0;
	CGFloat panelH = showSendMode ? (kShareCommentH + kShareActionBarH) : kShareSegmentBarH;
	if (showStartAt)
		panelH += kShareStartAtH;
	if (self.showingTopics)
		panelH = 0.0f;

	self.bottomPanel.hidden = (panelH <= 0.0f);
	CGFloat panelY = MAX(topY, h - self.keyboardHeight - panelH);
	self.bottomPanel.frame = CGRectMake(0, panelY, w, panelH);
	self.bottomHair.frame = CGRectMake(0, 0, w, TGMetricHairline);

	CGFloat py = TGMetricHairline;
	self.startAtButton.hidden = !showStartAt;
	if (showStartAt) {
		self.startAtButton.frame = CGRectMake(TGMetricPadLarge, py,
				w - TGDoubled(TGMetricPadLarge), kShareStartAtH);
		py += kShareStartAtH;
	}

	self.segmentControl.hidden = showSendMode || self.showingTopics;
	self.commentRow.hidden = !showSendMode;
	self.sendButton.hidden = !showSendMode;

	if (showSendMode) {
		self.commentRow.frame = CGRectMake(0, py, w, kShareCommentH);
		CGFloat wellH = kShareCommentH - TGDoubled(TGMetricPadSmall);
		CGRect wellF = CGRectMake(TGMetricPad, TGMetricPadSmall,
				w - TGDoubled(TGMetricPad), wellH);
		self.commentWell.frame = wellF;
		CGFloat emojiW = wellH;
		self.emojiButton.frame = CGRectMake(wellF.size.width - emojiW - TGMetricPadTiny,
				0, emojiW, wellH);
		self.commentField.frame = CGRectMake(TGMetricPad, 0,
				MAX(0.0f, wellF.size.width - emojiW - TGMetricPad - TGMetricPadSmall), wellH);
		py += kShareCommentH;

		self.sendButton.frame = CGRectMake(TGMetricPadLarge, py + TGMetricPadSmall,
				w - TGDoubled(TGMetricPadLarge), kShareActionBarH - TGDoubled(TGMetricPadSmall));
	} else if (!self.showingTopics) {
		CGFloat segW = MIN(240.0f, w - TGDoubled(TGMetricPadLarge));
		CGFloat segH = 30.0f;
		self.segmentControl.frame = CGRectMake(floorf(TGCenteredOrigin(w, segW)),
				py + floorf(TGCenteredOrigin(kShareSegmentBarH, segH)), segW, segH);
	}

	CGFloat tableH = MAX(0.0f, panelY - topY);
	self.tableView.frame = CGRectMake(0, topY, w, tableH);
	self.emptyLabel.frame = CGRectMake(TGMetricPadLarge, topY + TGMetricPadLarge,
			w - TGDoubled(TGMetricPadLarge), TGMetricRow);
	self.spinner.center = CGPointMake(TGHalf(w), topY + TGHalf(tableH));
}

#pragma mark - folders

- (void)rebuildFolders {
	for (UIView *v in [self.folderStrip.subviews copy])
		[v removeFromSuperview];
	if (!self.folders.count)
		return;

	NSMutableArray *all = [NSMutableArray arrayWithObject:@{@"id": @0, @"title": TGLocalized(@"All")}];
	[all addObjectsFromArray:self.folders];

	CGFloat x = TGMetricPadSmall;
	CGFloat pillH = kShareFolderH - TGDoubled(TGMetricPadSmall);
	CGFloat y = TGMetricPadSmall;
	for (NSDictionary *f in all) {
		NSInteger fid = [f[@"id"] integerValue];
		NSString *title = [f[@"title"] isKindOfClass:NSString.class] ? f[@"title"] : @"";
		if (!title.length)
			continue;
		NSInteger unread = [self.unreadByFolder[@(fid)] integerValue];
		NSString *label = (fid > 0 && unread > 0)
				? [NSString stringWithFormat:@"%@ %ld", title, (long)unread]
				: title;
		BOOL active = (fid == self.selectedFolderId);
		CGFloat tw = ceilf([label sizeWithFont:TGFontSubhead()].width) + TGDoubled(TGMetricPad);
		UIButton *pill = TGPillButton(label, TGFontSubhead(), CGRectMake(x, y, tw, pillH),
				active, self, @selector(folderPillTapped:));
		pill.tag = fid;
		[self.folderStrip addSubview:pill];
		x += tw + TGMetricPadTiny;
	}
	self.folderStrip.contentSize = CGSizeMake(x + TGMetricPadSmall, kShareFolderH);
}

#pragma mark - table view

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return self.showingTopics ? (NSInteger)self.topics.count : (NSInteger)self.peers.count;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
	if (self.showingTopics || self.activeSegment == TGShareSheetSegmentContacts)
		return kShareContactRowH;
	return [TGChatRowCell heightForRow:nil];
}

- (UIView *)selectionCheckAccessory:(BOOL)selected {
	TGTheme *theme = [TGTheme shared];
	UIImageView *box = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, kShareCheckSide, kShareCheckSide)];
	box.layer.cornerRadius = TGCornerCapsule(kShareCheckSide);
	box.clipsToBounds = YES;
	if (selected) {
		box.backgroundColor = [theme accentColour];
		box.contentMode = UIViewContentModeCenter;
		box.image = [TGIcons glyphNamed:@"check" colour:[theme onAccentColour] side:TGMetricPadMedium];
	} else {
		box.backgroundColor = [UIColor clearColor];
		box.layer.borderWidth = TGMetricBorderMedium;
		box.layer.borderColor = [theme separatorColour].CGColor;
	}
	return box;
}

/// The face from the shared bounded cache, asked for only when its row is
/// drawn: every chat and contact at once was 11 MB for a thousand of them.
- (UIImage *)avatarForPeer:(NSDictionary *)peer side:(CGFloat)side {
	int64_t peerId = [peer[@"id"] longLongValue];
	if (![peer[@"photoFileId"] isKindOfClass:NSNumber.class])
		return nil;
	UIImage *cached = [[TGPeerStore shared] cachedAvatarForPeer:peerId side:side];
	if (cached)
		return cached;
	__weak typeof(self) weakSelf = self;
	[[TGPeerStore shared] loadAvatarForPeer:peerId side:side completion:^(UIImage *image){
		if (image)
			[weakSelf reloadForAvatars];
	}];
	return nil;
}

/// Faces arrive in bursts; one reload takes them all.
- (void)reloadForAvatars {
	if (self.avatarReloadPending)
		return;
	self.avatarReloadPending = YES;
	__weak typeof(self) weakSelf = self;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)),
			dispatch_get_main_queue(), ^{
		TGShareSheetView *me = weakSelf;
		me.avatarReloadPending = NO;
		[me.tableView reloadData];
	});
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	if (self.showingTopics) {
		NSDictionary *topic = self.topics[(NSUInteger)indexPath.row];
		NSString *name = [topic[@"name"] isKindOfClass:NSString.class] ? topic[@"name"] : TGLocalized(@"Topic");
		int64_t tid = [topic[@"id"] longLongValue];
		NSMutableDictionary *row = TGPeerRow(@(tid), name, @"", nil);
		row[TGRowAvatarImage] = [TGIcons avatarWithInitials:[TGIcons initialsForTitle:name]
													   size:TGMetricListAvatar
												   colourId:tid];
		row[TGRowHeight] = @(kShareContactRowH);
		TGRowCell *cell = [TGRowCell cellForTableView:tableView
												  row:row
											 rowIndex:indexPath.row
											totalRows:(NSInteger)self.topics.count];
		cell.accessoryView = nil;
		return cell;
	}

	NSDictionary *item = self.peers[(NSUInteger)indexPath.row];
	NSNumber *cid = item[@"id"];
	int64_t chatId = [cid longLongValue];
	BOOL selected = cid && [self.selectedIds containsObject:cid];

	if (self.activeSegment == TGShareSheetSegmentContacts) {
		NSString *name = [item[@"title"] isKindOfClass:NSString.class] ? item[@"title"] : @"";
		NSString *status = [item[@"status"] isKindOfClass:NSString.class] ? item[@"status"] : @"";
		NSMutableDictionary *row = TGPeerRow(cid, name, status, nil);
		row[TGRowHeight] = @(kShareContactRowH);
		UIImage *photo = [self avatarForPeer:item side:TGMetricListAvatar];
		row[TGRowAvatarImage] = photo ?: [TGIcons avatarWithInitials:[TGIcons initialsForTitle:name]
																size:TGMetricListAvatar
															colourId:chatId];
		if (self.multiSelectMode) {
			row[TGRowAccessory] = TGRowAccessoryCheck;
			row[TGRowChecked] = @(selected);
		}
		return [TGRowCell cellForTableView:tableView
									   row:row
								  rowIndex:indexPath.row
								 totalRows:(NSInteger)self.peers.count];
	}

	// Chats tab: full official chat row look (Saved Messages disc, pinned tint +
	// pin glyph, delivery ticks, date, preview snippet).
	NSString *title = [item[@"title"] isKindOfClass:NSString.class] ? item[@"title"] : @"";
	NSString *topicName = cid ? self.topicTitleByChat[cid] : nil;
	NSString *preview = topicName.length
			? [NSString stringWithFormat:@"%@: %@", TGLocalized(@"Topic"), topicName]
			: ([item[@"text"] isKindOfClass:NSString.class] ? item[@"text"] : @"");
	NSTimeInterval ts = [item[@"date"] doubleValue];
	char dateBuf[TGDateFormatBufferSize];
	NSString *dateText = (ts > 0 && TGChatDateFormat((time_t)ts, time(NULL), dateBuf, sizeof(dateBuf)) > 0)
			? [NSString stringWithUTF8String:dateBuf] : @"";
	BOOL isSaved = [item[@"isSaved"] boolValue];
	BOOL isPinned = [item[@"isPinned"] boolValue];
	BOOL isOutgoing = [item[@"outgoing"] boolValue];
	BOOL isRead = [item[@"read"] boolValue];

	UIImage *avatar = nil;
	if (isSaved) {
		avatar = [TGIcons savedMessagesAvatarOfSide:kAvatar];
	} else {
		avatar = [self avatarForPeer:item side:kAvatar];
		if (!avatar)
			avatar = [TGIcons avatarWithInitials:[TGIcons initialsForTitle:title]
											size:kAvatar
										colourId:chatId];
	}

	NSMutableDictionary *row = [NSMutableDictionary dictionary];
	row[TGRowChatId] = cid ?: @(chatId);
	row[TGRowChatAvatarId] = cid ?: @(chatId);
	row[TGRowTitle] = title;
	row[TGRowChatPreview] = preview;
	row[TGRowChatDate] = dateText;
	row[TGRowChatAvatarImage] = avatar;
	row[TGRowChatPinned] = @(isPinned && !self.multiSelectMode);
	row[TGRowChatOutgoing] = @(isOutgoing);
	row[TGRowChatRead] = @(isRead);
	row[TGRowChatMuted] = @([item[@"isMuted"] boolValue]);
	row[TGRowChatOnline] = @([item[@"isOnline"] boolValue]);
	row[TGRowChatSaved] = @(isSaved);
	if ([item[@"isVerified"] boolValue])
		row[TGRowVerified] = @YES;

	TGChatRowCell *cell = [TGChatRowCell cellForTableView:tableView row:row];
	cell.accessoryView = self.multiSelectMode ? [self selectionCheckAccessory:selected] : nil;
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	if (self.showingTopics) {
		if (indexPath.row < (NSInteger)self.topics.count && self.onTapTopic)
			self.onTapTopic(self.topics[(NSUInteger)indexPath.row]);
		return;
	}
	if (indexPath.row < (NSInteger)self.peers.count && self.onTapPeer)
		self.onTapPeer(self.peers[(NSUInteger)indexPath.row]);
}

#pragma mark - actions

- (void)folderPillTapped:(UIButton *)sender {
	if (self.onSelectFolder)
		self.onSelectFolder(sender.tag);
}

- (void)segmentChanged:(UISegmentedControl *)seg {
	_activeSegment = (TGShareSheetSegment)seg.selectedSegmentIndex;
	if (self.onSegmentChanged)
		self.onSegmentChanged(_activeSegment);
	[self setNeedsLayout];
}

- (void)startAtTapped {
	if (self.onToggleStartAt)
		self.onToggleStartAt();
}

- (void)emojiTapped {
	if (self.onToggleEmoji)
		self.onToggleEmoji();
}

- (void)primaryTapped {
	if (self.onPrimaryAction)
		self.onPrimaryAction();
}

- (void)sendHeld:(UILongPressGestureRecognizer *)hold {
	if (hold.state != UIGestureRecognizerStateBegan)
		return;
	if (self.selectedCount == 0)
		return;
	if (self.onSendHold)
		self.onSendHold(self.sendButton);
}

#pragma mark - delegates

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
	if (self.onQueryChanged)
		self.onQueryChanged(searchText ?: @"");
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
	[searchBar resignFirstResponder];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
	[textField resignFirstResponder];
	if (self.selectedCount > 0 && self.onPrimaryAction)
		self.onPrimaryAction();
	return YES;
}

- (void)dealloc {
	_commentField.delegate = nil;
	_searchBar.delegate = nil;
	_tableView.dataSource = nil;
	_tableView.delegate = nil;
}

@end
