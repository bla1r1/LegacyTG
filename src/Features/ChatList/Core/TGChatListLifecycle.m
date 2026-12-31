#import "TGObservers.h"
#import "TGCustomEmojiStore.h"
#import "TGLocalization.h"
#import "TGNameWithStatus.h"
#import "TGChatListViewControllerInternal.h"
#import "TGPerf.h"
#import "TGPerformLater.h"
#import "TGChatParityModel.h"
#import "TGStatusText.h"
#import "TGStyle.h"
#import "TGClientNotifications.h"
#import "TGAlertSheet.h"
#import "TGPeerStore.h"
#import "TGDateFormat.h"
#import "TGOptions.h"
#import "TGStoryViewerViewController.h"
#import "TGStoryComposerViewController.h"
#import "TGProfileViewController.h"
#import "TGPasscode.h"
#import "TGPasscodeViewController.h"
#import "TGChatListRowGeometry.h"
#import "TGSendStore.h"
#import "TGAppActivity.h"
#import "TGLabel.h"
#import "TGControls.h"
#import "TGSettingsStore.h"
#import "TGSettingsViewController.h"


// Height of the folder pill strip above the chat list (official-style tabs).
/// The title view's box: the name, then the connection line under it. 200 pt
/// is the chat header's width on the same 320 pt bar, so neither nav button
/// loses its target to a long folder name.
static const CGFloat kListTitleWidth  = 150.0f;
static const CGFloat kListTitleHeight = TGMetricRow;
static const CGFloat kListStorySide    = 24.0f;
static const CGFloat kListStoryGap     = TGMetricPadSmall;




@implementation TGChatListViewController (TGChatListLifecycle)

#pragma mark - lifecycle
- (void)viewDidLoad {
	[super viewDidLoad];

	self.title = self.showsArchive ? TGLocalized(@"Archived Chats") : TGLocalized(@"Chats");
	[self buildListTitleView];
	[self refreshListTitleView];
	// The last list is drawn before TDLib answers, so a cold start is the
	// previous conversation list rather than a blank screen.
	self.cachedChats = (self.showsArchive || self.folderId != 0)
			? @[] : [self loadChatSnapshot];
	self.chats = self.cachedChats;
	self.avatars = [[TGImageLruCache alloc] initWithCapacity:120];
	self.avatarsRequested = [NSMutableSet set];

	self.navigationItem.rightBarButtonItem = nil;
	[self buildHeaderButtons];

	self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, TGMetricScreenWidth, TGMetricRow)];
	self.searchBar.delegate = self;
	self.searchBar.placeholder = @"Search";
	[self styleSearchBar];
	[self rebuildTableHeader];

	UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc]
			initWithTarget:self action:@selector(rowHeld:)];
	[self.tableView addGestureRecognizer:hold];
	[self installLegacySwipeActions];

	self.tableView.rowHeight = kRowHeight;
	// Each row draws its own hairline from under the text; see TGChatRowCell.
	self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
	if ([self respondsToSelector:@selector(setEdgesForExtendedLayout:)])
		self.edgesForExtendedLayout = UIRectEdgeNone;

	__weak typeof(self) weakSelf = self;
	self.view.backgroundColor = [[TGTheme shared] listBackgroundColour];
	[[TGTheme shared] stylePlainTable:self.tableView];
	[[TGTheme shared] styleNavigationBar:self.navigationController.navigationBar];
	[[TGTheme shared] styleTabBar:self.tabBarController.tabBar];

	[TGObservers observe:TGThemeChangedNotification owner:self usingBlock:^(NSNotification *note){
		[TGIcons flush];
		weakSelf.view.backgroundColor = [[TGTheme shared] listBackgroundColour];
		[[TGTheme shared] styleNavigationBar:weakSelf.navigationController.navigationBar];
		[[TGTheme shared] stylePlainTable:weakSelf.tableView];
		[[TGTheme shared] styleTabBar:weakSelf.tabBarController.tabBar];
		[weakSelf styleSearchBar];
		// Opening a chat with a theme of its own posts this too, and the title
		// of the list behind it then waited 0.7 s for the font lock.
		if (weakSelf.view.window)
			[weakSelf rebuildTableHeader];
		else
			weakSelf.headerStale = YES;
		[weakSelf.tableView reloadData];
		[weakSelf reselectActiveChatIfPad];
	}];

	[TGObservers observe:@"TGiPadActiveChatChangedNotification" owner:self usingBlock:^(NSNotification *note){
		[weakSelf reselectActiveChatIfPad];
	}];

	// Observers, not the store's single slots: the Archive is another
	// instance of this class and both have to hear.
	NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
	id chatsObserver = [center addObserverForName:TGChatListStoreChangedNotification
			object:nil queue:nil usingBlock:^(NSNotification *note){
		TGChatListViewController *me = weakSelf;
		if (!me)
			return;
		if ([note.userInfo[TGChatListStoreArchiveKey] boolValue]){
			// The note for the chats comes with this one and reloads below.
			// Only the archive's own row cannot wait: the table must not be
			// asked about a row it was never told of.
			if ([me.tableView numberOfRowsInSection:0] !=
					[me tableView:me.tableView numberOfRowsInSection:0])
				[me reloadTableKeepingSelection];
			return;
		}
		// Reset signature so folder-merged chats refresh on new messages or new chats
		me.mergedSignature = nil;
		// While the cache fills, updates arrive in floods - one per chat.
		// A reload for each means the table re-lays out dozens of times and
		// the old 4S crawls; coalescing the floods to a few ticks keeps the
		// load quick and visibly the same.
		CFTimeInterval now = CACurrentMediaTime();
		if (!me.changedSince)
			me.changedSince = now;
		TGPerformLater(me, @selector(reload), TGChatListReloadDelay(now, me.changedSince), nil);
	}];
	// A status or preview custom emoji picture arrived: the visible rows draw it,
	// at most every 0.3 s while a burst comes in.
	[TGObservers observe:TGCustomEmojiLoadedNotification owner:self usingBlock:^(NSNotification *note){
		TGChatListViewController *me = weakSelf;
		if (!me)
			return;
		me.emojiPicturesCame = YES;
		[NSObject cancelPreviousPerformRequestsWithTarget:me
				selector:@selector(reloadVisibleRows) object:nil];
		[me performSelector:@selector(reloadVisibleRows) withObject:nil afterDelay:0.3];
	}];
	// The notice over the list comes and goes with TDLib's suggested actions.
	// Back on screen: whatever was held while in the background, once.
	[TGObservers observe:TGAppActivityChangedNotification owner:self usingBlock:^(NSNotification *note){
		TGChatListViewController *me = weakSelf;
		if (!me || TGAppInBackground())
			return;
		if (me.reloadStale){
			me.reloadStale = NO;
			me.visibleRowsStale = NO;
			[me reload];
		} else if (me.visibleRowsStale){
			me.visibleRowsStale = NO;
			[me reloadVisibleRows];    // sets it again if the list is covered
		}
	}];
	[TGObservers observe:TGSuggestedActionsChangedNotification owner:self usingBlock:^(NSNotification *note){
		[[TGChatListStore shared] countMissingStars];
		[weakSelf reload];
		[weakSelf askSuggestedQuestion];
	}];
	// The rows word a draft and an author themselves, from the same chat.
	[TGObservers observe:TGAppLanguageChangedNotification owner:self usingBlock:^(NSNotification *note){
		dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf.tableView reloadData]; });
	}];
	// A send was refused or retried: the last-message mark on that chat's row
	// changes, and TGChatRow rebuilds it from the store.
	[TGObservers observe:TGSendStoreMessageStateChangedNotification owner:self usingBlock:^(NSNotification *note){
		TGChatListViewController *me = weakSelf;
		if (me)
			[me reloadVisibleRows];
	}];
	// M24: a preview thumbnail landed; the rows showing it redraw in place.
	[TGObservers observe:TGChatListPreviewImageLoadedNotification owner:self usingBlock:^(NSNotification *note){
		TGChatListViewController *me = weakSelf;
		if (me)
			[me reloadVisibleRows];
	}];
	[TGObservers observe:TGStoriesChangedNotification owner:self usingBlock:^(NSNotification *note){
		TGChatListViewController *me = weakSelf;
		if (!me)
			return;
		NSNumber *chatId = note.userInfo[@"chatId"];
		if (!chatId)
			chatId = note.userInfo[@"row"][@"chatId"];
		if (note.userInfo[@"remove"]){
			NSMutableArray *kept = [NSMutableArray array];
			for (NSDictionary *row in me.storyRows)
				if ([row[@"chatId"] longLongValue] != [chatId longLongValue])
					[kept addObject:row];
			me.storyRows = kept;
		} else if (note.userInfo[@"row"]){
			NSMutableArray *rows = [me.storyRows mutableCopy] ?: [NSMutableArray array];
			NSMutableArray *kept = [NSMutableArray array];
			for (NSDictionary *row in rows)
				if ([row[@"chatId"] longLongValue] != [chatId longLongValue])
					[kept addObject:row];
			[kept addObject:note.userInfo[@"row"]];
			[kept sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b){
				return [b[@"order"] compare:a[@"order"]];
			}];
			rows = kept;
			me.storyRows = rows;
		}
		[me rebuildTableHeader];
		[me refreshListTitleView];
		[me fetchMissingAvatars];
	}];

	id connectionObserver = [center
			addObserverForName:TGChatListStoreConnectionChangedNotification
			object:nil queue:nil usingBlock:^(NSNotification *note){
		TGConnectionState state = (TGConnectionState)
				[note.userInfo[TGChatListStoreStateKey] integerValue];
		NSString *text = note.userInfo[TGChatListStoreTextKey];
		if (!text.length)
			text = nil;
		// The list keeps its name; the network line is the second line of the
		// title view. Replacing the title took a chosen folder away on every
		// reconnect (B4), and the state is not what the screen is.
		weakSelf.connectionLine = TGNetworkSubtitleForState((NSInteger)state, text);
		if (state == TGConnectionStateReady){
			BOOL wasAnswered = weakSelf.listAnswered;
			weakSelf.listAnswered = YES;
			// A fresh account's list is empty; ready is the first moment that
			// is a fact rather than a guess. Reload so the empty state (or
			// the first chats) replaces the placeholder.
			if (!wasAnswered)
				[weakSelf reload];
		}
		[weakSelf refreshListTitleView];
	}];
	self.storeObservers = @[chatsObserver, connectionObserver];
	[self reload];
}

- (void)viewWillAppear:(BOOL)animated {
	// UITableViewController clears the selection here, and on the iPad that
	// is the open chat's highlight; the phone deselects on the tap itself.
	self.clearsSelectionOnViewWillAppear = NO;
	[super viewWillAppear:animated];
	if (self.headerStale || self.visibleRowsStale)
		[self drawChangedRows];
	if (self.headerStale) {
		self.headerStale = NO;
		[self rebuildTableHeader];
		[self parkHeaderIfNeeded];
	} else {
		// The passcode may have been set or removed in Settings.
		[self refreshListTitleView];
	}
	[self reselectActiveChatIfPad];
	[self buildHeaderButtons];
	[self refreshProxyMark];
}

- (void)viewDidAppear:(BOOL)animated {
	[super viewDidAppear:animated];
	[self askSuggestedQuestion];
	if (self.storyRowsStale)
		[self reloadStoriesIfNeeded];
	// The header cannot be parked inside viewDidLoad: the table has no
	// height yet there, so the first layout left the search field on screen.
	[self parkHeaderIfNeeded];

#if TG_DEV
	id openRow = [[NSUserDefaults standardUserDefaults] objectForKey:@"TGOpenSwipeRow"];
	if (openRow) {
		NSInteger rowIdx = [openRow integerValue];
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
			[self openSwipeActionsAtRow:rowIdx];
		});
	}
#endif
}

/// The two lines at the top of the list. The name is always there; the
/// connection line appears under it only while TDLib is not ready, the way the
/// official client keeps "Chats" and breathes "Connecting..." beneath it.
- (void)buildListTitleView {
	UIView *box = [[UIView alloc] initWithFrame:CGRectMake(TGMetricZero, TGMetricZero,
			kListTitleWidth, kListTitleHeight)];
	box.backgroundColor = [UIColor clearColor];

	UILabel *name = TGLabelWith(TGLabelBarTitle, CGRectMake(TGMetricZero,
			TGMetricBorderWidth, kListTitleWidth, TGMetricLineRow), nil);
	name.textAlignment = NSTextAlignmentCenter;
	name.lineBreakMode = NSLineBreakByTruncatingTail;
	[box addSubview:name];

	// The passcode lock used to be a left bar item. Official keeps it beside
	// the title, so it lives here and the bar keeps only Edit.
	CGFloat lockSide = TGMetricLineSubhead;
	UIButton *lock = TGGlyphButton(TGChatListLockIcon(lockSide, [[TGTheme shared] barTitleColour]),
			CGRectMake(TGMetricPadTiny, TGCenteredOrigin(kListTitleHeight, lockSide),
					lockSide, lockSide), self, @selector(lockAppTapped));
	lock.hidden = ![TGPasscode hasPasscode];
	[box addSubview:lock];
	self.listLockButton = lock;

	UIButton *proxy = TGGlyphButton(
			[TGIcons glyphNamed:@"wifi" colour:[[TGTheme shared] barTitleColour] side:lockSide],
			CGRectMake(kListTitleWidth - lockSide - TGMetricPadTiny,
					TGCenteredOrigin(kListTitleHeight, lockSide),
					lockSide, lockSide), self, @selector(proxyMarkTapped));
	proxy.hidden = !self.proxyEnabled;
	[box addSubview:proxy];
	self.listProxyButton = proxy;

	UIActivityIndicatorView *spinner = TGSpinnerMake();
	spinner.color = [[TGTheme shared] barSubtitleColour];
	spinner.transform = CGAffineTransformMakeScale(0.65f, 0.65f);
	[box addSubview:spinner];
	self.listSpinner = spinner;

	// The folder strip on the table header is the only folder switcher;
	// official keeps no chevron on the title.

	// The collapsed story: an active peer's face appears beside the title
	// once the strip is scrolled away, and tapping it opens that story.
	UIButton *story = TGGlyphButton(nil, CGRectMake(TGMetricZero,
			TGCenteredOrigin(kListTitleHeight, kListStorySide), kListStorySide,
			kListStorySide), self, @selector(openCollapsedStory));
	story.layer.cornerRadius = TGCornerCapsule(kListStorySide);
	story.clipsToBounds = YES;
	story.hidden = YES;
	[box addSubview:story];
	self.listStoryAvatar = story;

	UILabel *subtitle = TGLabelWith(TGLabelBarSubtitle, CGRectMake(TGMetricZero,
			TGMetricBorderWidth + TGMetricLineRow, kListTitleWidth,
			TGMetricLineMicro), nil);
	subtitle.textAlignment = NSTextAlignmentCenter;
	subtitle.lineBreakMode = NSLineBreakByTruncatingTail;
	subtitle.hidden = YES;
	[box addSubview:subtitle];

	self.listTitleView = box;
	self.listTitleLabel = name;
	self.listSubtitleLabel = subtitle;
	self.navigationItem.titleView = box;
}

- (void)refreshListTitleView {
	if (!self.listTitleView)
		[self buildListTitleView];

	NSString *name = [self titleForCurrentList];
	if (self.editingChats){
		NSUInteger chosen = self.tableView.indexPathsForSelectedRows.count;
		name = chosen ? TGLocalizedFormat(@"%d Selected", (int)chosen)
					  : TGLocalized(@"Chats");
	}
	if (![name isKindOfClass:NSString.class])
		name = TGLocalized(@"Chats");
	BOOL hasLine = self.connectionLine.length > 0;
	self.title = name;
	self.listTitleLabel.text = name;
	NSString *line = hasLine ? self.connectionLine : @"";
	// "Connecting" and "Updating" are different sentences under the same
	// title; replacing one with the other read as a blink. Only a visible
	// line changing needs the fade - a first appearance is the label's own
	// hidden flag.
	if (hasLine && self.listSubtitleLabel.text.length &&
			![self.listSubtitleLabel.text isEqualToString:line] &&
			self.listSubtitleLabel.window){
		CATransition *fade = [CATransition animation];
		fade.type = kCATransitionFade;
		fade.duration = TGAnimationDurationFast;
		[self.listSubtitleLabel.layer addAnimation:fade forKey:@"tg.connection"];
	}
	self.listSubtitleLabel.text = line;
	self.listSubtitleLabel.hidden = !hasLine;
	if (self.listSpinner){
		self.listSpinner.color = [[TGTheme shared] barSubtitleColour];
		if (TGChatListShouldShowSpinner(self.connectionLine)){
			CGFloat subW = [line sizeWithFont:self.listSubtitleLabel.font].width;
			CGFloat spinSide = TGMetricLineMicro;
			CGFloat spinX = MAX(TGMetricPadTiny,
					TGHalf(kListTitleWidth - subW) - spinSide - TGMetricPadTiny);
			self.listSpinner.center = CGPointMake(spinX + TGHalf(spinSide),
					TGMetricBorderWidth + TGMetricLineRow + TGHalf(TGMetricLineMicro));
			[self.listSpinner startAnimating];
		} else {
			[self.listSpinner stopAnimating];
		}
	}
	// One line centres itself in the bar; two share it, the name on top and
	// the network beneath, which is the same stack the chat header uses.
	self.listTitleLabel.frame = CGRectMake(TGMetricZero,
			hasLine ? TGMetricBorderWidth : TGCenteredOrigin(kListTitleHeight,
					TGMetricLineRow),
			kListTitleWidth, TGMetricLineRow);
	self.listTitleLabel.textColor = [[TGTheme shared] barTitleColour];
	self.listTitleLabel.shadowColor = [[TGTheme shared] navBarTextShadowColour];
	self.listSubtitleLabel.textColor = [[TGTheme shared] barSubtitleColour];
	if (self.listLockButton){
		BOOL showLock = [TGPasscode hasPasscode] && !self.editingChats;
		self.listLockButton.hidden = !showLock;
		if (showLock){
			CGFloat lockSide = TGMetricLineSubhead;
			CGFloat textWidth = [name sizeWithFont:self.listTitleLabel.font].width;
			CGFloat x = MAX(TGMetricPadTiny,
					(kListTitleWidth - textWidth) * 0.5f - lockSide - TGMetricPadTiny);
			self.listLockButton.frame = CGRectMake(x,
					hasLine ? TGCenteredOrigin(TGMetricLineRow, lockSide)
							: TGCenteredOrigin(kListTitleHeight, lockSide),
					lockSide, lockSide);
		}
	}
	if (self.listProxyButton){
		BOOL showProxy = self.proxyEnabled && !self.editingChats;
		self.listProxyButton.hidden = !showProxy;
		if (showProxy){
			CGFloat proxySide = TGMetricLineSubhead;
			CGFloat textWidth = [name sizeWithFont:self.listTitleLabel.font].width;
			CGFloat px = MIN(kListTitleWidth - proxySide - TGMetricPadTiny,
					(kListTitleWidth + textWidth) * 0.5f + TGMetricPadTiny);
			self.listProxyButton.frame = CGRectMake(px,
					hasLine ? TGCenteredOrigin(TGMetricLineRow, proxySide)
							: TGCenteredOrigin(kListTitleHeight, proxySide),
					proxySide, proxySide);
			[self.listProxyButton setImage:[TGIcons glyphNamed:@"wifi"
					colour:[[TGTheme shared] barTitleColour] side:proxySide]
					forState:UIControlStateNormal];
		}
	}

	BOOL hasFolders = NO;
	NSDictionary *story = [self collapsedStoryRow];
	BOOL showStory = story != nil && !hasLine && !self.storiesExpanded;
	self.listStoryAvatar.hidden = !showStory;

	CGSize text = [name sizeWithFont:self.listTitleLabel.font];
	CGFloat total = text.width;
	if (showStory)
		total += kListStorySide + kListStoryGap;
	CGFloat x = TGHalf(kListTitleWidth) - TGHalf(total);
	CGFloat top = CGRectGetMinY(self.listTitleLabel.frame);

	if (showStory){
		self.listStoryAvatar.frame = CGRectMake(x, TGCenteredOrigin(kListTitleHeight,
				kListStorySide), kListStorySide, kListStorySide);
		int64_t peerId = [story[@"chatId"] longLongValue];
		UIImage *image = story[@"avatarImage"];
		if (!image && peerId)
			image = [[TGPeerStore shared] cachedAvatarForPeer:peerId
													   side:kListStorySide];
		if (!image){
			NSString *title = [story[@"title"] isKindOfClass:NSString.class]
					? story[@"title"] : @"?";
			NSString *first = [TGIcons initialsForTitle:title];
			image = [TGIcons avatarWithInitials:first size:kListStorySide
									 colourId:[story[@"chatId"] longLongValue]];
		}
		[self.listStoryAvatar setImage:image forState:UIControlStateNormal];
		if (!story[@"avatarImage"] && !story[@"isOwn"] && peerId){
			__weak typeof(self) weakSelf = self;
			[[TGPeerStore shared] loadAvatarForPeer:peerId
											 side:kListStorySide
									   completion:^(UIImage *loaded){
				if (!loaded)
					return;
				[weakSelf.listStoryAvatar setImage:loaded
										  forState:UIControlStateNormal];
			}];
		}
		x += kListStorySide + kListStoryGap;
	}
	self.listTitleLabel.frame = CGRectMake(x, top, text.width, TGMetricLineRow);
}

- (void)refreshProxyMark {
	__weak typeof(self) weakSelf = self;
	[[TGSettingsStore shared] proxiesWithCompletion:^(NSArray *proxies){
		TGChatListViewController *me = weakSelf;
		if (!me) return;
		BOOL enabled = TGChatListHasEnabledProxy(proxies);
		if (me.proxyEnabled != enabled){
			me.proxyEnabled = enabled;
			[me refreshListTitleView];
		}
	}];
}

- (void)proxyMarkTapped {
	TGSettingsViewController *settings = [[TGSettingsViewController alloc] init];
	settings.page = TGSettingsPageProxy;
	settings.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:settings animated:YES];
}

/// The peer whose story collapses into the title when the strip is off
/// screen. Own stories stay in the strip; this is the first other account
/// with something to watch.

@end
