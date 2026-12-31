//
// TGSearchViewController - search controller for chats and messages.
//
#import "TGWebAppLauncher.h"
#import "TGMessageStore.h"
#import "TGObservers.h"
#import "TGPerformLater.h"
#import "TGSearchViewController.h"
#import "TGLocalization.h"
#import "TGChatViewController.h"
#import "TGSearchStore.h"
#import "TGChatListStore.h"
#import "TGNameWithStatus.h"
#import "TGCustomEmojiStore.h"
#import "TGTheme.h"
#import <QuartzCore/QuartzCore.h>
#import "TGStyle.h"
#import "TGAlertSheet.h"
#import "TGPublicStoriesViewController.h"
#import "TGChatParityModel.h"
#import "TGRows.h"
#import "TGDateFormat.h"
#import "TGUIFormat.h"
#import "TGOptions.h"
#import "TGSearchScope.h"
#import "TGEmptyView.h"
#import "TGBarItem.h"
#import "TGSegmentedControl.h"
#import "TGControls.h"
#import "TGPresent.h"
#import "TGSettingsViewController.h"
#import "TGChatRowCell.h"
#import "TGRowsDataSource.h"
#import "TGPeerStore.h"
#import "TGJoinSheet.h"
#import "TGStarsCheckout.h"
#import "TGIcons.h"


@interface TGSearchViewController () <UISearchBarDelegate>
@property (nonatomic, strong) UISearchBar *bar;
@property (nonatomic, strong) UIView *scopeHost;
@property (nonatomic, strong) UIScrollView *scopeStrip;
@property (nonatomic, strong) UISegmentedControl *scopeSegments;
@property (nonatomic, assign) NSInteger scope;
@property (nonatomic, strong) NSArray *recentQueries;
@property (nonatomic, copy) NSString *noResultsQuery;
@property (nonatomic, strong) NSArray *chatHits;
@property (nonatomic, strong) NSArray *messageHits;
/// Who this account talks to most, shown before anything is typed - their
/// search opens on this rather than on a blank screen.
@property (nonatomic, strong) NSArray *frequent;
/// Where this account was last, under the frequent list.
@property (nonatomic, strong) NSArray *recent;
/// Chats opened from search - Telegram's own recently-found log, which is
/// what the remove and clear buttons act on.
@property (nonatomic, strong) NSArray *recentlyFound;
/// Contacts Telegram matched, which is its own section: a person who is not
/// a chat yet has no row among the chats.
@property (nonatomic, strong) NSArray *contactHits;
/// Hashtags Telegram answers for the prefix, and the tags this account has
/// searched for before.
@property (nonatomic, strong) NSArray *hashtagHits;
@property (nonatomic, strong) NSArray *recentTags;
/// Chat titles and recent tags that start with the query, ranked by TDLib.
@property (nonatomic, strong) NSArray *suggestions;
/// Public posts matching the query. Raw message dictionaries; the row reads
/// the chat id for a title and the content for its line.
@property (nonatomic, strong) NSArray *publicHits;
/// What Telegram will charge for public post search, and the offset of the
/// next page. The footer says both.
@property (nonatomic, strong) NSDictionary *publicLimits;
@property (nonatomic, copy) NSString *publicNextOffset;
@property (nonatomic, assign) BOOL publicLimitExceeded;
/// The query waiting for the public-search debounce. Typing a word is one
/// search, not one per letter - public queries cost an allowance.
@property (nonatomic, copy) NSString *pendingPublicQuery;
/// t.me links this account followed before it had a chat list.
@property (nonatomic, strong) NSArray *recentLinks;
@property (nonatomic, assign) BOOL tokenArchive;
@property (nonatomic, assign) NSInteger tokenFolderId;
@property (nonatomic, assign) int64_t tokenPeerId;
@property (nonatomic, assign) NSInteger tokenDateDays;
@end

/// The bar in the navigation item, which is narrower than the screen so the
/// Cancel button has somewhere to sit.
static const CGFloat kSearchBarWidth = 240.0f;



/// Old searches live in this app rather than on the account: Telegram stores
/// the log per device and clears it when the user says so, which is exactly
/// what NSUserDefaults is.
static NSString *const kRecentQueriesKey = @"TGSearchRecentQueries";
static const NSInteger kRecentQueriesLimit = 8;

/// A message hit's date, in the same short form the chat list uses.
static NSString *TGSearchDateText(NSNumber *stamp) {
	return TGUIFormatChatDate([stamp isKindOfClass:NSNumber.class] ? stamp.doubleValue : 0, TGOptionNow());
}


@implementation TGSearchViewController

- (instancetype)init {
	self = [super initWithStyle:UITableViewStylePlain];
	// hidesBackButton alone is not enough on iOS 6: after a tab switch or a
	// theme change the previous screen's Back came back over the search
	// field (seen three times on the iPod touch 4). A left item replaces the
	// back button outright, and an empty one leaves the field the room.
	self.navigationItem.hidesBackButton = YES;
	self.navigationItem.leftBarButtonItem = [TGBarItem
			itemWithView:[[UIView alloc] initWithFrame:CGRectZero]];
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindList;

	if ([self respondsToSelector:@selector(setEdgesForExtendedLayout:)])
		self.edgesForExtendedLayout = UIRectEdgeNone;

	self.chatHits = @[];
	self.messageHits = @[];
	self.hashtagHits = @[];
	self.recentTags = @[];
	self.suggestions = @[];
	self.publicHits = @[];
	self.recentLinks = @[];
	self.publicNextOffset = @"";
	self.publicLimitExceeded = NO;
	self.scope = TGSearchScopeAll;
	self.recentQueries = [[NSUserDefaults standardUserDefaults]
			arrayForKey:[[TGSearchStore shared] defaultsKeyForSearchBase:kRecentQueriesKey]] ?: @[];
	self.tableView.rowHeight = TGMetricPersonRow;
	if ([self.tableView respondsToSelector:@selector(setKeyboardDismissMode:)])
		self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;

	self.bar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, kSearchBarWidth, TGMetricRow)];
	self.bar.delegate = self;
	self.bar.placeholder = @"Search";
	// Put the search bar in leftBarButtonItem instead of titleView: on iOS 6 a
	// CGRectZero custom left item still let the previous screen's Back button
	// draw over titleView, while a real custom left item replaces Back outright.
	self.navigationItem.hidesBackButton = YES;
	self.navigationItem.titleView = nil;
	self.navigationItem.leftBarButtonItem = [TGBarItem itemWithView:self.bar];
	self.navigationItem.rightBarButtonItem = [TGBarItem itemWithRole:TGBarRoleCancel
			target:self action:@selector(cancel)];

	[self applyTheme];

	__weak typeof(self) weakSelf = self;
	[TGObservers observe:TGThemeChangedNotification owner:self usingBlock:^(NSNotification *note) {
		[weakSelf applyTheme];
		[weakSelf reloadSearchRows];
	}];

	[TGObservers observe:TGCustomEmojiLoadedNotification owner:self usingBlock:^(NSNotification *note) {
		TGSearchViewController *me = weakSelf;
		if (!me) return;
		[NSObject cancelPreviousPerformRequestsWithTarget:me selector:@selector(reloadVisibleRows) object:nil];
		[me performSelector:@selector(reloadVisibleRows) withObject:nil afterDelay:0.3];
	}];

	// A row's fate is not a control: the hold reaches what a tap cannot, and
	// the same pattern as the topics list carries it.
	UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc]
			initWithTarget:self action:@selector(rowHeld:)];
	hold.minimumPressDuration = 0.55;
	[self.tableView addGestureRecognizer:hold];

	[self buildScopeBar];
	[self rebuildSections];
	[self loadFrequentChats];
	[self loadRecentTags];
	[self loadRecentLinks];
	[self.bar becomeFirstResponder];
}

- (void)dealloc {
	_bar.delegate = nil;
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	[NSObject cancelPreviousPerformRequestsWithTarget:self];
}

- (void)reloadVisibleRows {
	NSArray *visible = [self.tableView indexPathsForVisibleRows];
	if (visible.count) {
		[self.tableView reloadRowsAtIndexPaths:visible withRowAnimation:UITableViewRowAnimationNone];
	}
}

/// A found chat's picture came. Every row on screen was drawn again for each
/// one, 0.2 to 0.4 s of an iPod touch 4, and still with the initials.
- (void)showAvatar:(UIImage *)avatar inRow:(NSMutableDictionary *)row {
	row[TGRowChatAvatarImage] = avatar;
	for (NSIndexPath *path in [self.tableView indexPathsForVisibleRows]) {
		if (TGRowsDataSourceRow(self.sections, path.section, path.row) == row)
			[(TGChatRowCell *)[self.tableView cellForRowAtIndexPath:path] updateWithRow:row];
	}
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self applyTheme];
	[self.navigationItem setHidesBackButton:YES animated:NO];
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	[self.scopeHost removeFromSuperview];
}

- (void)viewWillLayoutSubviews {
	[super viewWillLayoutSubviews];
	if (self.scopeHost && self.scopeHost.superview)
		[self layoutScopeButtons];
	[self updateEmptyState];
}

/// A scope with nothing in it says so where the rows would be. The public
/// stories row is an action, not a result, so it does not count.
- (void)updateEmptyState {
	if (!self.bar.text.length || [self showsFrequent]){
		[self hideNoResults];
		return;
	}
	NSInteger rows = 0;
	for (NSInteger section = 0; section < [self numberOfSectionsInTableView:self.tableView];
		 section++){
		// The public-stories row is an action, not a result, so it does not
		// keep the no-results label away.
		if (section == 6)
			continue;
		rows += [self tableView:self.tableView numberOfRowsInSection:section];
	}
	if (rows > 0){
		[self hideNoResults];
		return;
	}
	NSString *query = self.bar.text ?: @"";
	if (self.tableView.backgroundView && [self.noResultsQuery isEqualToString:query])
		return;
	self.noResultsQuery = query;
	[self showEmptyWithImage:nil title:TGLocalized(@"No Results")
			subtitle:TGLocalizedFormat(@"There were no results for \"%@\".\nTry a new search.", query)];
}

- (void)hideNoResults {
	if (!self.tableView.backgroundView)
		return;
	self.noResultsQuery = nil;
	[self hideEmpty];
}

- (void)applyTheme {
	TGTheme *theme = [TGTheme shared];
	[theme stylePlainTable:self.tableView];
	// Results are white rows on the page, as every settings page is; a
	// white sheet under the whole screen made the empty space look like
	// more rows.
	UIColor *page = [theme groupedBackgroundColour];
	self.view.backgroundColor = page;
	self.tableView.backgroundColor = page;
	if ([self.tableView.backgroundView isMemberOfClass:UIView.class])
		self.tableView.backgroundView.backgroundColor = page;
	if ([self.tableView.backgroundView isKindOfClass:TGEmptyView.class])
		[(TGEmptyView *)self.tableView.backgroundView applyTheme];
	[theme styleNavigationSearchBar:self.bar];
	[theme styleNavigationBar:self.navigationController.navigationBar];
	[self.navigationItem setHidesBackButton:YES animated:NO];
	if (self.scopeHost){
		[self styleScopeButtons];
	}
}

/// Rows stay white cards on the page background; a plain cell otherwise
/// takes the table's colour and the page showed through every row.
- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell
		forRowAtIndexPath:(NSIndexPath *)indexPath {
	[super tableView:tableView willDisplayCell:cell forRowAtIndexPath:indexPath];
	cell.backgroundColor = [[TGTheme shared] cardBackgroundColour];
}

#pragma mark - scope bar

/// The scopes are one strip above the results, as Telegram's are. iOS 6
/// draws scopes as a bar-style segmented control in the bar's own gradient;
/// coloured pills on a white sheet looked like a later iOS. Eight scopes do
/// not fit 320 pt, so the control scrolls sideways. The strip only appears
/// once there is a query: an empty search has no scope to narrow.
- (void)buildScopeBar {
	CGFloat width = self.view.bounds.size.width;
	UIToolbar *strip = [[UIToolbar alloc] initWithFrame:CGRectMake(0, 0, width,
			TGMetricSearchScopeRow)];
	strip.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	self.scopeHost = strip;

	self.scopeStrip = [[UIScrollView alloc] initWithFrame:strip.bounds];
	self.scopeStrip.showsHorizontalScrollIndicator = NO;
	self.scopeStrip.showsVerticalScrollIndicator = NO;
	self.scopeStrip.alwaysBounceHorizontal = YES;
	self.scopeStrip.backgroundColor = [UIColor clearColor];
	self.scopeStrip.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[strip addSubview:self.scopeStrip];

	UISegmentedControl *segments = TGBarSegments(TGSearchScopeTitles());
	segments.selectedSegmentIndex = self.scope;
	[segments addTarget:self action:@selector(scopeChanged:)
	   forControlEvents:UIControlEventValueChanged];
	[self.scopeStrip addSubview:segments];
	self.scopeSegments = segments;

	UIButton *filterBtn = TGTextButton(TGLocalized(@"Filters"), TGFontCaptionStrong(),
			self, @selector(openSearchTokenFilters));
	filterBtn.tag = 9001;
	[self.scopeStrip addSubview:filterBtn];

	[self styleScopeButtons];
	[self layoutScopeButtons];
}

- (void)styleScopeButtons {
	[[TGTheme shared] styleBarStrip:(UIToolbar *)self.scopeHost
						   segments:self.scopeSegments];
	self.scopeSegments.selectedSegmentIndex = self.scope;
}

- (void)layoutScopeButtons {
	UIView *host = self.scopeHost.superview ?: self.view;
	CGFloat width = host.bounds.size.width ?: TGMetricScreenWidth;
	CGFloat bottom = host.bounds.size.height;
	if (self.tabBarController && !self.tabBarController.tabBar.hidden &&
			host == self.tabBarController.view)
		bottom = CGRectGetMinY(self.tabBarController.tabBar.frame);
	self.scopeHost.frame = CGRectMake(TGMetricZero, bottom - TGMetricSearchScopeRow,
			width, TGMetricSearchScopeRow);
	self.scopeStrip.frame = CGRectMake(TGMetricZero, TGMetricZero, width, TGMetricSearchScopeRow);

	UISegmentedControl *segments = self.scopeSegments;
	UIFont *font = TGFontCaptionStrong();
	CGFloat total = 0;
	for (NSUInteger i = 0; i < segments.numberOfSegments; i++){
		CGFloat w = [[segments titleForSegmentAtIndex:i] sizeWithFont:font].width
				+ TGDoubled(TGMetricPadMedium);
		[segments setWidth:w forSegmentAtIndex:i];
		total += w;
	}
	segments.frame = CGRectMake(TGMetricPad, TGCenteredOrigin(TGMetricSearchScopeRow,
			TGMetricSearchScopeHeight), total, TGMetricSearchScopeHeight);
	UIView *filterBtn = [self.scopeStrip viewWithTag:9001];
	CGFloat filterW = 0;
	if ([filterBtn isKindOfClass:UIButton.class]) {
		UIButton *btn = (UIButton *)filterBtn;
		BOOL active = self.tokenArchive || self.tokenFolderId > 0 || self.tokenPeerId != 0 || self.tokenDateDays > 0;
		[btn setTitleColor:(active ? [[TGTheme shared] accentColour] : [[TGTheme shared] barButtonColour])
				  forState:UIControlStateNormal];
		filterW = ceilf([TGLocalized(@"Filters") sizeWithFont:font].width) + TGDoubled(TGMetricPadSmall);
		btn.frame = CGRectMake(TGMetricPad + total + TGMetricPadSmall,
				TGCenteredOrigin(TGMetricSearchScopeRow, TGMetricSearchScopeHeight),
				filterW, TGMetricSearchScopeHeight);
		filterW += TGMetricPadSmall;
	}
	self.scopeStrip.contentSize = CGSizeMake(total + filterW + TGDoubled(TGMetricPad),
											 TGMetricSearchScopeRow);
}

- (void)setScopeBarVisible:(BOOL)visible {
	UIView *host = self.navigationController.view ?: self.view;
	if (visible){
		if (self.scopeHost.superview != host){
			self.scopeHost.autoresizingMask = UIViewAutoresizingFlexibleWidth |
					UIViewAutoresizingFlexibleTopMargin;
			[host addSubview:self.scopeHost];
		}
		[self layoutScopeButtons];
		UIEdgeInsets inset = self.tableView.contentInset;
		inset.bottom = TGMetricSearchScopeRow;
		self.tableView.contentInset = inset;
		self.tableView.scrollIndicatorInsets = inset;
	} else {
		if (self.scopeHost.superview)
			[self.scopeHost removeFromSuperview];
		UIEdgeInsets inset = self.tableView.contentInset;
		inset.bottom = TGMetricZero;
		self.tableView.contentInset = inset;
		self.tableView.scrollIndicatorInsets = inset;
	}
}

- (void)scopeChanged:(UISegmentedControl *)segments {
	NSInteger picked = segments.selectedSegmentIndex;
	if (picked < 0 || picked >= (NSInteger)TGSearchScopeTitles().count)
		return;
	if (picked == TGSearchScopeDownloads){
		TGSettingsViewController *vc = [[TGSettingsViewController alloc] init];
		vc.page = TGSettingsPageDownloads;
		vc.hidesBottomBarWhenPushed = YES;
		[self.navigationController pushViewController:vc animated:YES];
		segments.selectedSegmentIndex = self.scope;
		return;
	}
	self.scope = picked;
	[self reloadSearchRows];
	[self.tableView scrollRectToVisible:CGRectMake(0, 0, 1, 1) animated:YES];
}

- (void)openSearchTokenFilters {
	__weak typeof(self) weakSelf = self;
	NSArray *options = @[
		self.tokenArchive ? @"Archive: On" : @"Archive: Off",
		self.tokenFolderId > 0 ? @"Folder: Selected" : @"Folder: Any",
		self.tokenPeerId != 0 ? @"Peer: Selected" : @"Peer: Any",
		self.tokenDateDays > 0 ? [NSString stringWithFormat:@"Date: %ldd", (long)self.tokenDateDays] : @"Date: Any",
		@"Clear Filters",
	];
	[TGPresent showList:options title:TGLocalized(@"Search Filters") destructiveIndex:4
			   from:self onPick:^(NSInteger idx){
		TGSearchViewController *me = weakSelf;
		if (!me) return;
		if (idx == 0) {
			me.tokenArchive = !me.tokenArchive;
			[me layoutScopeButtons];
			[me reloadSearchRows];
		} else if (idx == 1) {
			NSArray *folders = [[TGChatListStore shared] folders] ?: @[];
			if (!folders.count) {
				me.tokenFolderId = 0;
				[me layoutScopeButtons];
				[me reloadSearchRows];
				return;
			}
			NSMutableArray *titles = [NSMutableArray array];
			for (NSDictionary *f in folders) [titles addObject:(f[@"title"] ?: @"Folder")];
			[TGPresent showList:titles title:TGLocalized(@"Folder") destructiveIndex:-1 from:me onPick:^(NSInteger fIdx){
				if (fIdx < 0 || fIdx >= (NSInteger)folders.count) return;
				me.tokenFolderId = [folders[(NSUInteger)fIdx][@"id"] integerValue];
				[me layoutScopeButtons];
				[me reloadSearchRows];
			}];
		} else if (idx == 2) {
			NSArray *chats = me.chatHits.count ? me.chatHits : (me.recent.count ? me.recent : @[]);
			if (!chats.count) return;
			NSMutableArray *titles = [NSMutableArray array];
			for (NSDictionary *c in chats) [titles addObject:(c[@"title"] ?: @"Chat")];
			[TGPresent showList:titles title:TGLocalized(@"Peer") destructiveIndex:-1 from:me onPick:^(NSInteger pIdx){
				if (pIdx < 0 || pIdx >= (NSInteger)chats.count) return;
				me.tokenPeerId = [chats[(NSUInteger)pIdx][@"id"] longLongValue];
				[me layoutScopeButtons];
				[me reloadSearchRows];
			}];
		} else if (idx == 3) {
			[TGPresent showList:@[@"Any Date", @"Today", @"Last 7 Days", @"Last 30 Days"]
						  title:TGLocalized(@"Date") destructiveIndex:-1 from:me onPick:^(NSInteger dIdx){
				me.tokenDateDays = (dIdx == 1) ? 1 : (dIdx == 2) ? 7 : (dIdx == 3) ? 30 : 0;
				[me layoutScopeButtons];
				[me reloadSearchRows];
			}];
		} else if (idx == 4) {
			me.tokenArchive = NO;
			me.tokenFolderId = 0;
			me.tokenPeerId = 0;
			me.tokenDateDays = 0;
			[me layoutScopeButtons];
			[me reloadSearchRows];
		}
	}];
}

#pragma mark - recent query log

- (void)rememberQuery:(NSString *)query {
	NSString *trimmed = [query stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (!trimmed.length)
		return;
	NSMutableArray *fresh = [NSMutableArray arrayWithObject:trimmed];
	for (NSString *old in self.recentQueries)
		if (![old isEqualToString:trimmed] &&
			(NSInteger)fresh.count < kRecentQueriesLimit)
			[fresh addObject:old];
	self.recentQueries = fresh;
	[[NSUserDefaults standardUserDefaults] setObject:fresh
											  forKey:[[TGSearchStore shared] defaultsKeyForSearchBase:kRecentQueriesKey]];
}

- (void)clearRecentQueries {
	self.recentQueries = @[];
	[[NSUserDefaults standardUserDefaults] removeObjectForKey:[[TGSearchStore shared] defaultsKeyForSearchBase:kRecentQueriesKey]];
	[self reloadSearchRows];
}

- (void)cancel {
	[self.bar resignFirstResponder];
	[self.navigationController popViewControllerAnimated:YES];
}

/// Before a query there is nothing to match, and a blank list reads as a
/// broken screen. Telegram's own answer is the people you talk to most.
- (void)loadFrequentChats {
	__weak typeof(self) weakSelf = self;
	[[TGSearchStore shared] topChatsWithCompletion:^(NSArray *chats){
		TGSearchViewController *me = weakSelf;
		if (!me || me.bar.text.length)
			return;
		me.frequent = chats ?: @[];
		[me reloadSearchRows];
	}];
	[[TGSearchStore shared] recentlyOpenedChatsWithCompletion:^(NSArray *chats){
		TGSearchViewController *me = weakSelf;
		if (!me || me.bar.text.length)
			return;
		// What is already in the people row is not worth a second row.
		NSMutableSet *shown = [NSMutableSet set];
		for (NSDictionary *chat in me.frequent)
			if (chat[@"id"])
				[shown addObject:chat[@"id"]];
		NSMutableArray *rest = [NSMutableArray array];
		for (NSDictionary *chat in (chats ?: @[]))
			if (![shown containsObject:chat[@"id"]])
				[rest addObject:chat];
		me.recent = rest;
		[me reloadSearchRows];
	}];
	[self loadRecentlyFound];
}

- (void)loadRecentlyFound {
	__weak typeof(self) weakSelf = self;
	[[TGSearchStore shared] searchRecentlyFoundChats:@"" completion:^(NSArray *chats){
		TGSearchViewController *me = weakSelf;
		if (!me || me.bar.text.length)
			return;
		me.recentlyFound = chats ?: @[];
		[me reloadSearchRows];
	}];
}

- (void)loadRecentTags {
	__weak typeof(self) weakSelf = self;
	[[TGSearchStore shared] recentHashtagsWithCompletion:^(NSArray *tags){
		TGSearchViewController *me = weakSelf;
		if (!me || me.bar.text.length)
			return;
		me.recentTags = tags ?: @[];
		[me reloadSearchRows];
	}];
}

- (void)loadRecentLinks {
	__weak typeof(self) weakSelf = self;
	[[TGSearchStore shared] recentlyVisitedTMeUrlsWithReferrer:@""
											   completion:^(NSArray *urls){
		TGSearchViewController *me = weakSelf;
		if (!me || me.bar.text.length)
			return;
		me.recentLinks = urls ?: @[];
		[me reloadSearchRows];
	}];
}

/// True while the search is empty, which is when the frequent list is what
/// the table shows.
- (BOOL)showsFrequent {
	return !self.bar.text.length &&
		   (self.frequent.count > 0 || self.recent.count > 0 ||
			self.recentlyFound.count > 0 || self.recentTags.count > 0 ||
			self.recentLinks.count > 0 || self.recentQueries.count > 0);
}

/// While the search is empty the sections are the people, the places, the
/// recently-found log, the tags and the links. A row is read out of whichever
/// list its section stands for.
- (NSDictionary *)emptyStateRowAt:(NSIndexPath *)indexPath {
	NSArray *list = nil;
	if (indexPath.section == 0)
		list = self.frequent;
	else if (indexPath.section == 1)
		list = self.recent;
	else if (indexPath.section == 2)
		list = self.recentlyFound;
	return indexPath.row < (NSInteger)list.count ? list[indexPath.row] : nil;
}

/// The hold lands wherever the finger is, so the row is found from the point;
/// a miss does nothing rather than guessing the last row. Only the people row
/// answers it: Telegram ranks that list by numbers, and the only say anyone
/// has over it is to take someone out of it. The places row is a log, not a
/// ranking, and a chat falls out of it by itself the next day. A recent tag
/// has two lists behind it and the sheet offers both removals.
- (void)rowHeld:(UILongPressGestureRecognizer *)hold {
	if (hold.state != UIGestureRecognizerStateBegan || !self.showsFrequent)
		return;
	CGPoint where = [hold locationInView:self.tableView];
	NSIndexPath *path = [self.tableView indexPathForRowAtPoint:where];
	if (!path)
		return;

	if (path.section == 5){
		if (path.row >= (NSInteger)self.recentQueries.count)
			return;
		NSString *query = self.recentQueries[path.row];
		NSMutableArray *rest = [self.recentQueries mutableCopy];
		[rest removeObject:query];
		self.recentQueries = rest;
		[[NSUserDefaults standardUserDefaults] setObject:rest
												  forKey:[[TGSearchStore shared] defaultsKeyForSearchBase:kRecentQueriesKey]];
		[self reloadSearchRows];
		return;
	}

	if (path.section == 3){
		if (path.row >= (NSInteger)self.recentTags.count)
			return;
		NSString *tag = self.recentTags[path.row];
		__weak typeof(self) weakSelf = self;
		[TGPresent showMenuTitles:@[@"Remove from Recent", @"Remove"] destructiveIndex:-1
			fromView:[self.tableView cellForRowAtIndexPath:path] onController:self onChoice:^(NSInteger index){
			TGSearchViewController *me = weakSelf;
			if (!me)
				return;
			if (index == 0)
				[[TGSearchStore shared] removeRecentHashtag:tag];
			else
				[[TGSearchStore shared] removeSearchedForTag:tag];
			NSMutableArray *rest = [me.recentTags mutableCopy];
			[rest removeObject:tag];
			me.recentTags = rest;
			[me reloadSearchRows];
		}];
		return;
	}

	if (path.section != 0 && path.section != 2)
		return;
	if (path.row >= (NSInteger)(path.section == 0 ? self.frequent.count
												 : self.recentlyFound.count))
		return;

	NSDictionary *chat = path.section == 0 ? self.frequent[path.row]
										   : self.recentlyFound[path.row];
	NSString *name = chat[@"title"] ?: @"Chats";
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:nil
						title:name
					   action:@"Remove"
				  destructive:NO
					   inView:self.view
					onConfirm:^{
		if (path.section == 0)
			[[TGSearchStore shared] forgetTopChat:[chat[@"id"] longLongValue]];
		else
			[[TGSearchStore shared] forgetRecentlyFoundChat:[chat[@"id"] longLongValue]];
		TGSearchViewController *me = weakSelf;
		if (!me)
			return;
		NSMutableArray *rest = [(path.section == 0 ? me.frequent
												   : me.recentlyFound) mutableCopy];
		[rest removeObject:chat];
		if (path.section == 0)
			me.frequent = rest;
		else
			me.recentlyFound = rest;
		[me reloadSearchRows];
	}];
}

#pragma mark - scope filtering





/// TDLib hands search results as whole messages; the scope is a filter over
/// the same answer rather than a second request, which is why switching a
/// pill is instant on a 4S.


/// The messages the current scope shows. All and Messages are the same list;
/// the other scopes narrow it by what the message carries.
- (NSArray *)scopedMessageHits {
	NSArray *base = TGSearchScopedMessages(self.messageHits, self.scope);
	if (!self.tokenArchive && !self.tokenFolderId && !self.tokenPeerId && !self.tokenDateDays)
		return base;
	NSTimeInterval cutoff = self.tokenDateDays > 0
			? ([[NSDate date] timeIntervalSince1970] - self.tokenDateDays * 86400.0) : 0;
	NSMutableSet *allowedChatIds = nil;
	if (self.tokenArchive || self.tokenFolderId > 0) {
		allowedChatIds = [NSMutableSet set];
		NSArray *pool = self.tokenArchive
				? ([TGChatListStore shared].archivedChats ?: @[])
				: ([TGChatListStore shared].chats ?: @[]);
		for (NSDictionary *c in pool) {
			NSNumber *cid = c[@"id"];
			if (![cid isKindOfClass:NSNumber.class])
				continue;
			if (self.tokenFolderId > 0) {
				NSArray *fids = c[@"folderIds"];
				if (![fids isKindOfClass:NSArray.class] || ![fids containsObject:@(self.tokenFolderId)])
					continue;
			}
			[allowedChatIds addObject:cid];
		}
	}
	NSMutableArray *out = [NSMutableArray array];
	for (NSDictionary *m in base) {
		int64_t cid = [m[@"chatId"] longLongValue];
		if (self.tokenPeerId && cid != self.tokenPeerId)
			continue;
		if (allowedChatIds && ![allowedChatIds containsObject:@(cid)])
			continue;
		if (cutoff > 0 && [m[@"date"] doubleValue] < cutoff)
			continue;
		[out addObject:m];
	}
	return out;
}

- (BOOL)scopeShowsChats {
	return TGSearchScopeShowsChats(self.scope);
}

- (BOOL)scopeShowsMessages {
	return TGSearchScopeShowsMessages(self.scope);
}

- (BOOL)scopeShowsPublic {
	return TGSearchScopeShowsPublic(self.scope);
}

#pragma mark - searching

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)query {
	if (!query.length) {
		self.chatHits = @[];
		self.messageHits = @[];
		self.contactHits = @[];
		self.hashtagHits = @[];
		self.suggestions = @[];
		self.publicHits = @[];
		self.publicLimits = nil;
		self.publicLimitExceeded = NO;
		self.pendingPublicQuery = nil;
		self.scope = TGSearchScopeAll;
		[self styleScopeButtons];
		[self setScopeBarVisible:NO];
		[NSObject cancelPreviousPerformRequestsWithTarget:self
				selector:@selector(flushPublicSearch) object:nil];
		// Back to the people and the places rather than to nothing.
		[self loadFrequentChats];
		[self loadRecentTags];
		[self loadRecentLinks];
		[self reloadSearchRows];
		return;
	}

	// A new query starts on All, as Telegram's does; the pills narrow the
	// same answer once the user picks one.
	[self setScopeBarVisible:YES];

	// The loaded list first, so there is something on screen before the
	// server answers; what comes back replaces it.
	NSMutableArray *titles = [NSMutableArray array];
	for (NSDictionary *c in [TGSearchStore shared].chats)
		if ([c[@"title"] rangeOfString:query options:NSCaseInsensitiveSearch].location != NSNotFound)
			[titles addObject:c];
	self.chatHits = titles;
	self.hashtagHits = @[];
	self.suggestions = @[];
	self.publicHits = @[];
	self.publicLimitExceeded = NO;
	[self reloadSearchRows];

	__weak typeof(self) weakSelf = self;
	// Matching titles here only ever found chats already loaded, so a chat
	// this account has and has not opened, and every public chat, were
	// unfindable by name.
	[[TGSearchStore shared] searchChatsForQuery:query completion:^(NSArray *chats){
		TGSearchViewController *me = weakSelf;
		if (!me || ![me.bar.text isEqualToString:query]) return;
		me.chatHits = chats ?: @[];
		[me refreshPrefixSuggestionsForQuery:query extra:@[]];
		[me reloadSearchRows];
	}];
	[[TGSearchStore shared] searchContactsForQuery:query completion:^(NSArray *users){
		TGSearchViewController *me = weakSelf;
		if (!me || ![me.bar.text isEqualToString:query]) return;
		me.contactHits = users ?: @[];
		[me reloadSearchRows];
	}];
	[[TGSearchStore shared] searchMessages:query completion:^(NSArray *messages) {
		TGSearchViewController *me = weakSelf;
		if (!me || ![me.bar.text isEqualToString:query]) return;
		me.messageHits = messages ?: @[];
		[me reloadSearchRows];
	}];
	[[TGSearchStore shared] searchHashtags:query limit:10 completion:^(NSArray *tags){
		TGSearchViewController *me = weakSelf;
		if (!me || ![me.bar.text isEqualToString:query]) return;
		me.hashtagHits = tags ?: @[];
		[me refreshPrefixSuggestionsForQuery:query extra:tags];
		[me reloadSearchRows];
	}];
	[self refreshPrefixSuggestionsForQuery:query extra:@[]];
	[self searchPublicPostsForQuery:query];
}

/// Prefix suggestions are a local problem: the strings are the chat titles
/// this account already has and the tags it searched for. TDLib does the
/// word-prefix match, which is why "te leg" and "tel" agree here.
- (void)refreshPrefixSuggestionsForQuery:(NSString *)query extra:(NSArray *)extra {
	NSMutableArray *strings = [NSMutableArray array];
	for (NSDictionary *chat in [TGSearchStore shared].chats){
		NSString *title = chat[@"title"];
		if (title.length && ![strings containsObject:title])
			[strings addObject:title];
	}
	for (NSString *tag in self.recentTags){
		NSString *hashed = [@"#" stringByAppendingString:tag];
		if (![strings containsObject:hashed])
			[strings addObject:hashed];
	}
	for (NSString *tag in extra ?: @[]){
		NSString *hashed = [@"#" stringByAppendingString:tag];
		if (![strings containsObject:hashed])
			[strings addObject:hashed];
	}
	if (!strings.count)
		return;

	__weak typeof(self) weakSelf = self;
	[[TGSearchStore shared] stringsMatchingPrefix:strings query:query limit:10
								  completion:^(NSArray *matches){
		TGSearchViewController *me = weakSelf;
		if (!me || ![me.bar.text isEqualToString:query])
			return;
		me.suggestions = matches ?: @[];
		[me reloadSearchRows];
	}];
}

/// Public post search costs a server query, and Telegram says how many are
/// free before it is asked. The limit answer is shown whether or not the
/// search goes ahead, so a blocked row says why instead of looking broken.
/// The wait is one query per typed word rather than one per key.
- (void)searchPublicPostsForQuery:(NSString *)query {
	self.pendingPublicQuery = query;
	TGPerformLater(self, @selector(flushPublicSearch), 0.4, nil);
}

- (void)flushPublicSearch {
	NSString *query = self.pendingPublicQuery;
	if (!query.length || ![self.bar.text isEqualToString:query])
		return;
	__weak typeof(self) weakSelf = self;
	[[TGSearchStore shared] publicPostSearchLimitsForQuery:query completion:^(NSDictionary *limits){
		TGSearchViewController *me = weakSelf;
		if (!me || ![me.bar.text isEqualToString:query])
			return;
		me.publicLimits = limits;
		if (limits &&
			![limits[@"currentIsFree"] boolValue] &&
			[limits[@"remainingFree"] integerValue] <= 0){
			me.publicLimitExceeded = YES;
			[me reloadSearchRows];
			return;
		}
		[[TGSearchStore shared] searchPublicPosts:query offset:@"" limit:20 starCount:0
								  completion:^(NSArray *messages, NSString *next,
											   NSDictionary *answerLimits, BOOL exceeded){
			TGSearchViewController *live = weakSelf;
			if (!live || ![live.bar.text isEqualToString:query])
				return;
			live.publicHits = messages ?: @[];
			live.publicNextOffset = next ?: @"";
			if (answerLimits)
				live.publicLimits = answerLimits;
			live.publicLimitExceeded = exceeded;
			[live reloadSearchRows];
		}];
	}];
}

- (void)loadMorePublicPosts {
	NSString *query = self.bar.text;
	NSString *offset = self.publicNextOffset;
	if (!query.length || !offset.length || self.publicLimitExceeded)
		return;
	__weak typeof(self) weakSelf = self;
	[[TGSearchStore shared] searchPublicPosts:query offset:offset limit:20 starCount:0
							  completion:^(NSArray *messages, NSString *next,
										   NSDictionary *limits, BOOL exceeded){
		TGSearchViewController *me = weakSelf;
		if (!me || ![me.bar.text isEqualToString:query])
			return;
		NSMutableArray *joined = [me.publicHits mutableCopy];
		[joined addObjectsFromArray:messages ?: @[]];
		me.publicHits = joined;
		me.publicNextOffset = next ?: @"";
		if (limits)
			me.publicLimits = limits;
		me.publicLimitExceeded = exceeded;
		[me reloadSearchRows];
	}];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
	[self rememberQuery:searchBar.text];
	[searchBar resignFirstResponder];
}

#pragma mark - rows

- (void)reloadSearchRows {
	[self rebuildSections];
	[self.tableView reloadData];
}

- (void)rebuildSections {
	self.sections = [self showsFrequent] ? [self frequentSections]
			: [self searchSections];
}

- (NSString *)publicFooter {
	NSDictionary *limits = self.publicLimits;
	return TGSearchPublicFooter(self.scope, self.publicLimitExceeded,
			[limits[@"nextFreeIn"] integerValue],
			limits ? [limits[@"remainingFree"] integerValue] : 0);
}

- (NSMutableDictionary *)peerRowForChat:(NSDictionary *)chat detail:(id)detail {
	int64_t chatId = [chat[@"id"] longLongValue];
	BOOL saved = [chat[@"isSaved"] boolValue] ||
			(chatId != 0 && chatId == [TGChatListStore shared].savedMessagesChatId);
	NSString *title = saved ? TGLocalized(@"Saved Messages")
			: ([chat[@"title"] length] ? chat[@"title"] : @"Loading...");
	NSString *line = [detail isKindOfClass:NSString.class] ? detail : nil;
	NSMutableDictionary *row = TGPeerRow(@(chatId), title, line, nil);
	if (saved) {
		row[TGRowAvatarImage] = [TGIcons savedMessagesAvatarOfSide:TGMetricListAvatar];
	} else {
		// The cell asks the peer store for the picture when the row is on screen;
		// building a hit list must not start fifty downloads or draw fifty
		// initials the user will never see.
		row[TGRowAvatarUser] = @(chatId > 0);
	}
	return row;
}

- (NSMutableDictionary *)peerRowForContact:(NSDictionary *)contact {
	int64_t userId = [contact[@"id"] longLongValue];
	NSString *name = [contact[@"name"] length] ? contact[@"name"]
			: [[TGSearchStore shared] nameForUserId:userId];
	NSMutableDictionary *row = TGPeerRow(@(userId), name ?: @"", nil, nil);
	row[TGRowAvatarUser] = @YES;
	int64_t statusId = [[TGSearchStore shared] emojiStatusIdForUser:userId];
	if (statusId > 0)
		row[TGRowStatusEmojiId] = @(statusId);
	return row;
}

- (NSMutableDictionary *)messageResultFor:(NSDictionary *)m
								  chatKey:(NSString *)chatKey
								   titleKey:(NSString *)titleKey
									textKey:(NSString *)textKey {
	int64_t chatId = [m[chatKey] longLongValue];
	NSString *title = [m[titleKey] length] ? m[titleKey]
			: [[TGSearchStore shared] titleForChat:chatId] ?: @"Post";
	NSString *text = textKey.length ? m[textKey] : TGPublicPostText(m);
	NSString *date = TGSearchDateText(m[@"date"]);
	int64_t messageId = [m[@"id"] longLongValue];
	__weak typeof(self) weakSelf = self;
	NSMutableDictionary *row = TGMessageResultRow(@(chatId), title, text, date, ^{
		[weakSelf openChatId:chatId title:title messageId:messageId isGroup:NO];
	});
	return row;
}

- (void)openChatId:(int64_t)chatId title:(NSString *)title
		 messageId:(int64_t)messageId isGroup:(BOOL)isGroup {
	if (!chatId)
		return;
	[self.bar resignFirstResponder];
	[[TGSearchStore shared] rememberFoundChat:chatId];
	[self rememberQuery:self.bar.text];
	TGChatViewController *chat = [[TGChatViewController alloc] init];
	chat.chatId = chatId;
	chat.chatTitle = title;
	chat.isGroup = isGroup;
	if (messageId)
		chat.initialMessageId = messageId;
	chat.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:chat animated:YES];
}

- (void)openContactHit:(NSDictionary *)u {
	int64_t userId = [u[@"id"] longLongValue];
	NSString *name = [u[@"name"] length] ? u[@"name"]
			: [[TGSearchStore shared] nameForUserId:userId];
	__weak typeof(self) weakSelf = self;
	[[TGSearchStore shared] privateChatWithUser:userId completion:^(int64_t privateId){
		TGSearchViewController *me = weakSelf;
		if (!me || !privateId)
			return;
		[me openChatId:privateId title:name ?: @"" messageId:0 isGroup:NO];
	}];
}

- (void)applyQuery:(NSString *)query {
	self.bar.text = query;
	[self searchBar:self.bar textDidChange:query];
}

- (NSDictionary *)clearRowWithTitle:(NSString *)title
							 handler:(void (^)(void))handler {
	return TGRedRow(title, handler);
}

- (NSArray *)frequentSections {
	__weak typeof(self) weakSelf = self;
	NSMutableArray *people = [NSMutableArray array];
	for (NSDictionary *chat in self.frequent){
		NSMutableDictionary *row = [self peerRowForChat:chat
				detail:chat[@"previewText"]];
		int64_t chatId = [chat[@"id"] longLongValue];
		int64_t statusId = [chat[@"emojiStatusId"] longLongValue];
		if (statusId == 0 && chatId > 0)
			statusId = [[TGSearchStore shared] emojiStatusIdForUser:chatId];
		if (statusId > 0)
			row[TGRowStatusEmojiId] = @(statusId);
		row[TGRowTap] = ^{ [weakSelf openChatId:chatId
				title:chat[@"title"] ?: @"" messageId:0
				isGroup:[chat[@"isGroup"] boolValue]]; };
		[people addObject:row];
	}

	NSMutableArray *recent = [NSMutableArray array];
	for (NSDictionary *chat in self.recent){
		NSMutableDictionary *row = [self peerRowForChat:chat
				detail:chat[@"previewText"]];
		int64_t chatId = [chat[@"id"] longLongValue];
		row[TGRowTap] = ^{ [weakSelf openChatId:chatId
				title:chat[@"title"] ?: @"" messageId:0
				isGroup:[chat[@"isGroup"] boolValue]]; };
		[recent addObject:row];
	}

	NSMutableArray *found = [NSMutableArray array];
	for (NSDictionary *chat in self.recentlyFound){
		NSMutableDictionary *row = [self peerRowForChat:chat
				detail:chat[@"previewText"]];
		int64_t chatId = [chat[@"id"] longLongValue];
		row[TGRowTap] = ^{ [weakSelf openChatId:chatId
				title:chat[@"title"] ?: @"" messageId:0
				isGroup:[chat[@"isGroup"] boolValue]]; };
		[found addObject:row];
	}
	if (found.count)
		[found addObject:[self clearRowWithTitle:@"Clear" handler:^{
			[TGAlertSheet showConfirm:nil title:@"Clear" action:@"Clear"
					destructive:YES inView:weakSelf.view onConfirm:^{
				[[TGSearchStore shared] clearRecentlyFoundChats];
				weakSelf.recentlyFound = @[];
				[weakSelf reloadSearchRows];
			}];
		}]];

	NSMutableArray *tags = [NSMutableArray array];
	for (NSString *tag in self.recentTags){
		NSMutableDictionary *row = [TGTapRow([NSString stringWithFormat:@"#%@", tag],
				@"Recent", ^{ [weakSelf applyQuery:[NSString stringWithFormat:@"#%@", tag]]; })
				mutableCopy];
		row[TGRowIcon] = @"search";
		row[TGRowColour] = [[TGTheme shared] secondaryTextColour];
		[tags addObject:row];
	}
	if (tags.count)
		[tags addObject:[self clearRowWithTitle:@"Clear" handler:^{
			[TGAlertSheet showConfirm:@"Do you want to clear your search history?"
					title:@"Clear" action:@"Clear" destructive:YES
					inView:weakSelf.view onConfirm:^{
				[[TGSearchStore shared] clearSearchedForTags];
				weakSelf.recentTags = @[];
				[weakSelf reloadSearchRows];
			}];
		}]];

	NSMutableArray *links = [NSMutableArray array];
	for (NSDictionary *link in self.recentLinks){
		NSString *url = link[@"url"] ?: @"";
		NSDictionary *row = TGTapRow(url, nil, ^{
			[weakSelf openRecentTMeLink:url];
		});
		[links addObject:row];
	}

	NSMutableArray *queries = [NSMutableArray array];
	for (NSString *query in self.recentQueries){
		NSMutableDictionary *row = [TGTapRow(query, @"Recent", ^{
			[weakSelf applyQuery:query];
		}) mutableCopy];
		row[TGRowIcon] = @"search";
		row[TGRowColour] = [[TGTheme shared] secondaryTextColour];
		[queries addObject:row];
	}
	if (queries.count)
		[queries addObject:[self clearRowWithTitle:@"Clear" handler:^{
			[TGAlertSheet showConfirm:@"Do you want to clear your search history?"
					title:@"Clear" action:@"Clear" destructive:YES
					inView:weakSelf.view onConfirm:^{
				[weakSelf clearRecentQueries];
			}];
		}]];

	return @[
		TGSection(self.frequent.count ? @"People" : nil, nil, people),
		TGSection(self.recent.count ? @"Recent" : nil, nil, recent),
		TGSection(self.recentlyFound.count ? @"Recent" : nil, nil, found),
		TGSection(self.recentTags.count ? @"Hashtag search" : nil, nil, tags),
		TGSection(self.recentLinks.count ? @"RECENTLY VISITED" : nil, nil, links),
		TGSection(nil, nil, queries),
	];
}

- (NSArray *)searchSections {
	__weak typeof(self) weakSelf = self;
	BOOL all = self.scope == TGSearchScopeAll;
	BOOL chats = [self scopeShowsChats];
	NSArray *messages = [self scopedMessageHits];

	NSMutableArray *suggestions = [NSMutableArray array];
	if (all)
		for (NSString *suggestion in self.suggestions){
			[suggestions addObject:TGTapRow(suggestion, @"Suggest", ^{
				[weakSelf applyQuery:suggestion];
			})];
		}

	NSMutableArray *chatRows = [NSMutableArray array];
	if (chats) {
		NSArray *scopedChats = TGSearchScopedChats(self.chatHits, self.scope);
		for (NSDictionary *chat in scopedChats){
			int64_t chatId = [chat[@"id"] longLongValue];
			if (self.tokenPeerId && chatId != self.tokenPeerId)
				continue;
			if (self.tokenArchive && ![chat[@"isArchived"] boolValue])
				continue;
			if (self.tokenFolderId > 0) {
				NSArray *fids = chat[@"folderIds"];
				if (![fids isKindOfClass:NSArray.class] || ![fids containsObject:@(self.tokenFolderId)])
					continue;
			}
			NSDictionary *live = nil;
			for (NSDictionary *cached in [TGChatListStore shared].chats){
				if ([cached[@"id"] longLongValue] == chatId){
					live = cached;
					break;
				}
			}
			NSDictionary *source = live ?: chat;
			NSMutableDictionary *row = nil;
			if (live || [source[@"date"] doubleValue] > 0 || [source[@"unread"] integerValue] > 0){
				row = TGChatRow(source, TGSearchDateText(source[@"date"]));
				BOOL saved = [source[@"isSaved"] boolValue];
				UIImage *avatar = saved ? [TGIcons savedMessagesAvatarOfSide:TGMetricChatAvatar]
						: [[TGPeerStore shared] cachedAvatarForPeer:chatId side:TGMetricChatAvatar];
				if (!avatar){
					NSString *title = source[@"title"] ?: @"";
					avatar = [TGIcons avatarWithInitials:[TGIcons initialsForTitle:title]
													size:TGMetricChatAvatar colourId:chatId];
					if (!saved && chatId){
						[[TGPeerStore shared] loadAvatarForPeer:chatId side:TGMetricChatAvatar
													 completion:^(UIImage *loaded){
							if (loaded) [weakSelf showAvatar:loaded inRow:row];
						}];
					}
				}
				row[TGRowChatAvatarImage] = avatar;
				row[TGRowChatLayout] = [TGChatRowCell accessoriesValueForRow:row
						width:(self.tableView.bounds.size.width ?: TGMetricScreenWidth)];
			} else {
				row = [self peerRowForChat:chat detail:chat[@"text"]];
			}
			row[TGRowTap] = ^{ [weakSelf openChatId:chatId
					title:chat[@"title"] ?: @"" messageId:0
					isGroup:[chat[@"isGroup"] boolValue]]; };
			[chatRows addObject:row];
		}
	}

	NSMutableArray *contactRows = [NSMutableArray array];
	if (chats)
		for (NSDictionary *contact in self.contactHits){
			NSMutableDictionary *row = [self peerRowForContact:contact];
			row[TGRowTap] = ^{ [weakSelf openContactHit:contact]; };
			[contactRows addObject:row];
		}

	NSMutableArray *messageRows = [NSMutableArray array];
	if (self.scope != TGSearchScopeChats)
		for (NSDictionary *m in messages){
			NSMutableDictionary *row = [self messageResultFor:m
					chatKey:@"chatId" titleKey:@"chatTitle" textKey:@"text"];
			[messageRows addObject:row];
		}

	NSMutableArray *hashtags = [NSMutableArray array];
	if (self.scope != TGSearchScopeChats)
		for (NSString *tag in self.hashtagHits){
			NSString *hashed = [NSString stringWithFormat:@"#%@", tag];
			[hashtags addObject:TGTapRow(hashed, @"Public Post Search", ^{
				[weakSelf applyQuery:hashed];
			})];
		}

	NSMutableArray *publicRows = [NSMutableArray array];
	NSString *publicFooter = nil;
	if ([self scopeShowsPublic]){
		for (NSDictionary *m in self.publicHits){
			NSMutableDictionary *row = [self messageResultFor:m
					chatKey:@"chat_id" titleKey:@"chatTitle" textKey:@""];
			[publicRows addObject:row];
		}
		if (self.publicNextOffset.length && !self.publicLimitExceeded)
			[publicRows addObject:TGActionRow(@"Public Posts", ^{
				[weakSelf loadMorePublicPosts];
			})];
		publicFooter = [self publicFooter];
	}

	NSMutableArray *stories = [NSMutableArray array];
	if ([self scopeShowsPublic]){
		NSMutableDictionary *row = TGPeerRow(nil, @"Stories", nil, ^{
			TGPublicStoriesViewController *viewer =
					[[TGPublicStoriesViewController alloc]
							initWithTag:weakSelf.bar.text ?: @""];
			viewer.hidesBottomBarWhenPushed = YES;
			[weakSelf.navigationController pushViewController:viewer animated:YES];
		});
		row[TGRowAccessory] = TGRowAccessoryDisclosure;
		[stories addObject:row];
	}

	NSString *messagesHeader = nil;
	if (self.scope != TGSearchScopeChats && messages.count)
		messagesHeader = all ? @"Messages"
				: TGSearchScopeTitles()[(NSUInteger)self.scope];

	return @[
		TGSection(all && suggestions.count ? @"Suggested Chats" : nil, nil, suggestions),
		TGSection(chatRows.count ? @"Chats" : nil, nil, chatRows),
		TGSection(contactRows.count ? @"Contacts" : nil, nil, contactRows),
		TGSection(messagesHeader, nil, messageRows),
		TGSection(all && hashtags.count ? @"Hashtag search" : nil, nil, hashtags),
		TGSection(all && publicRows.count ? @"Public Posts" : nil,
				publicFooter, publicRows),
		TGSection(all ? @"Stories" : nil, nil, stories),
	];
}

/// Telegram's own link handler, trimmed to what a recent t.me URL can be:
/// a chat, a message, an invite or a plain address.
- (void)openRecentTMeLink:(NSString *)link {
	if (!link.length)
		return;
	__weak typeof(self) weakSelf = self;
	[[TGSearchStore shared] internalLinkKind:link completion:^(NSString *kind, NSString *value){
		TGSearchViewController *me = weakSelf;
		if (!me)
			return;
		if ([kind isEqualToString:@"publicChat"] && value.length){
			[[TGSearchStore shared] chatWithUsername:value completion:^(int64_t chatId, NSString *title){
				TGSearchViewController *live = weakSelf;
				if (!live || !chatId)
					return;
				TGChatViewController *chat = [[TGChatViewController alloc] init];
				chat.chatId = chatId;
				chat.chatTitle = title.length ? title : value;
				chat.hidesBottomBarWhenPushed = YES;
				[live.navigationController pushViewController:chat animated:YES];
			}];
			return;
		}
		if ([kind isEqualToString:@"message"] && value.length){
			[[TGSearchStore shared] messageLinkInfo:value completion:^(int64_t chatId, int64_t messageId, int32_t seconds){
				TGSearchViewController *live = weakSelf;
				if (!live || !chatId)
					return;
				TGChatViewController *chat = [[TGChatViewController alloc] init];
				chat.chatId = chatId;
				chat.chatTitle = [[TGSearchStore shared] titleForChat:chatId] ?: @"Chat";
				chat.initialMessageId = messageId;
				chat.initialMediaSeconds = seconds;
				chat.hidesBottomBarWhenPushed = YES;
				[live.navigationController pushViewController:chat animated:YES];
			}];
			return;
		}
		if ([kind isEqualToString:@"inviteLink"] && value.length){
			void (^opened)(int64_t, NSString *) = ^(int64_t chatId, NSString *title){
				TGSearchViewController *live = weakSelf;
				if (!live)
					return;
				TGChatViewController *chat = [[TGChatViewController alloc] init];
				chat.chatId = chatId;
				chat.chatTitle = title.length ? title : @"Chat";
				chat.hidesBottomBarWhenPushed = YES;
				[live.navigationController pushViewController:chat animated:YES];
			};
			[TGJoinSheet openLink:value inView:self.navigationController.view ?: self.view opened:opened
						  guarded:^(int64_t botId, NSString *url){
				[TGWebAppLauncher openGameURL:url title:[[TGMessageStore shared] nameForUserId:botId]
										ofBot:botId from:weakSelf];
			} paid:^(NSDictionary *card){
				[TGStarsCheckout subscribeByLink:value card:card from:weakSelf joined:opened];
			}];
			return;
		}
		[TGChatViewController openLink:link from:weakSelf];
	}];
}

@end

// vim:ft=objc
