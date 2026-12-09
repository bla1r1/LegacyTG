#import "TGChatViewControllerInternal.h"
#import "TGAlertSheet.h"
#import "TGMessageStore.h"
#import "TGGroupStore.h"
#import "TGMessageFlatten.h"
#import "TGLocalization.h"
#import "TGBarItem.h"
#import "TGPresent.h"
#import "TGControls.h"
#import "TGStyle.h"
#import "TGTheme.h"
#import <objc/runtime.h>

static char kTGSearchFilterKey;
static char kTGSearchSenderIdKey;
static char kTGSearchSenderNameKey;
static char kTGSearchDateDaysKey;
static char kTGSearchChipBarKey;
static char kTGSearchSavedHeaderKey;
static char kTGSearchNavBarKey;
static char kTGSearchHitsKey;
static char kTGSearchHitIndexKey;
static char kTGSearchCountLabelKey;
static char kTGSearchUpBtnKey;
static char kTGSearchDownBtnKey;

@implementation TGChatViewController (Search)

#pragma mark - search

static NSArray *TGChatSearchFilterSpecs(void) {
	return @[
		@{@"title": @"All",    @"filter": @""},
		@{@"title": @"Photos", @"filter": @"searchMessagesFilterPhoto"},
		@{@"title": @"Videos", @"filter": @"searchMessagesFilterVideo"},
		@{@"title": @"Files",  @"filter": @"searchMessagesFilterDocument"},
		@{@"title": @"Links",  @"filter": @"searchMessagesFilterUrl"},
		@{@"title": @"Music",  @"filter": @"searchMessagesFilterAudio"},
		@{@"title": @"Voice",  @"filter": @"searchMessagesFilterVoiceNote"},
	];
}

- (NSString *)activeSearchFilter {
	return objc_getAssociatedObject(self, &kTGSearchFilterKey) ?: @"";
}

- (void)setActiveSearchFilter:(NSString *)filter {
	objc_setAssociatedObject(self, &kTGSearchFilterKey, filter, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

- (int64_t)activeSearchSenderId {
	return [objc_getAssociatedObject(self, &kTGSearchSenderIdKey) longLongValue];
}

- (void)setActiveSearchSenderId:(int64_t)senderId name:(NSString *)name {
	objc_setAssociatedObject(self, &kTGSearchSenderIdKey, @(senderId), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	objc_setAssociatedObject(self, &kTGSearchSenderNameKey, name, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

- (NSInteger)activeSearchDateDays {
	return [objc_getAssociatedObject(self, &kTGSearchDateDaysKey) integerValue];
}

- (void)setActiveSearchDateDays:(NSInteger)days {
	objc_setAssociatedObject(self, &kTGSearchDateDaysKey, @(days), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void)rebuildSearchChips {
	UIScrollView *strip = objc_getAssociatedObject(self, &kTGSearchChipBarKey);
	if (!strip) return;
	for (UIView *sub in [strip.subviews copy])
		[sub removeFromSuperview];

	TGTheme *theme = [TGTheme shared];
	strip.backgroundColor = [theme cardBackgroundColour];
	NSString *curFilter = [self activeSearchFilter];
	int64_t senderId = [self activeSearchSenderId];
	NSString *senderName = objc_getAssociatedObject(self, &kTGSearchSenderNameKey);
	NSInteger dateDays = [self activeSearchDateDays];

	NSMutableArray *chips = [NSMutableArray array];
	for (NSDictionary *spec in TGChatSearchFilterSpecs()) {
		BOOL on = [curFilter isEqualToString:spec[@"filter"]] &&
				  !(spec[@"filter"] && ![spec[@"filter"] length] && (senderId != 0 || dateDays > 0));
		[chips addObject:@{@"title": spec[@"title"], @"tag": @([chips count]), @"active": @(on)}];
	}
	NSString *senderTitle = senderId ? (senderName.length ? senderName : @"Sender") : @"Sender";
	[chips addObject:@{@"title": senderTitle, @"tag": @(100), @"active": @(senderId != 0)}];
	NSString *dateTitle = dateDays > 0 ? [NSString stringWithFormat:@"%ldd", (long)dateDays] : @"Date";
	[chips addObject:@{@"title": dateTitle, @"tag": @(101), @"active": @(dateDays > 0)}];

	CGFloat x = TGMetricPadSmall;
	CGFloat h = TGMetricRow - TGDoubled(TGMetricPadSmall);
	CGFloat y = TGMetricPadSmall;
	for (NSDictionary *chip in chips) {
		NSString *title = TGLocalized(chip[@"title"]);
		BOOL active = [chip[@"active"] boolValue];
		CGFloat w = ceilf(TGTextSize(title, TGFontSubhead(), 0).width) + TGDoubled(TGMetricPad);
		UIButton *btn = TGPillButton(title, TGFontSubhead(), CGRectMake(x, y, w, h),
				active, self, @selector(searchChipTapped:));
		btn.tag = [chip[@"tag"] integerValue];
		[strip addSubview:btn];
		x += w + TGMetricPadTiny;
	}
	strip.contentSize = CGSizeMake(x + TGMetricPadSmall, TGMetricRow);
}

- (void)searchChipTapped:(UIButton *)sender {
	NSInteger tag = sender.tag;
	if (tag == 100) {
		if ([self activeSearchSenderId] != 0) {
			[self setActiveSearchSenderId:0 name:nil];
			[self rebuildSearchChips];
			[self runChatSearchWithQuery:self.chatSearchBar.text ?: @""];
			return;
		}
		__weak typeof(self) weakSelf = self;
		[[TGGroupStore shared] searchMembersInChat:self.chatId query:@"" completion:^(NSArray *members){
			TGChatViewController *me = weakSelf;
			if (!me || !members.count) return;
			NSMutableArray *names = [NSMutableArray array];
			for (NSDictionary *m in members)
				[names addObject:(m[@"name"] ?: @"User")];
			[TGPresent showList:names title:TGLocalized(@"Filter by Sender") destructiveIndex:-1
					   from:me onPick:^(NSInteger picked){
				if (picked < 0 || picked >= (NSInteger)members.count) return;
				NSDictionary *member = members[(NSUInteger)picked];
				[me setActiveSearchSenderId:[member[@"id"] longLongValue] name:member[@"name"]];
				[me rebuildSearchChips];
				[me runChatSearchWithQuery:me.chatSearchBar.text ?: @""];
			}];
		}];
		return;
	}
	if (tag == 101) {
		__weak typeof(self) weakSelf = self;
		[TGPresent showList:@[
				TGLocalized(@"Any Date"),
				TGLocalized(@"Today"),
				TGLocalized(@"Last 7 Days"),
				TGLocalized(@"Last 30 Days"),
			]
					  title:TGLocalized(@"Filter by Date")
		   destructiveIndex:-1 from:self onPick:^(NSInteger picked){
			if (picked < 0) return;
			NSInteger days = (picked == 1) ? 1 : (picked == 2) ? 7 : (picked == 3) ? 30 : 0;
			[weakSelf setActiveSearchDateDays:days];
			[weakSelf rebuildSearchChips];
			[weakSelf runChatSearchWithQuery:weakSelf.chatSearchBar.text ?: @""];
		}];
		return;
	}
	NSArray *specs = TGChatSearchFilterSpecs();
	if (tag >= 0 && tag < (NSInteger)specs.count) {
		NSString *filter = specs[(NSUInteger)tag][@"filter"];
		[self setActiveSearchFilter:filter];
		if (!filter.length) {
			[self setActiveSearchSenderId:0 name:nil];
			[self setActiveSearchDateDays:0];
		}
		[self rebuildSearchChips];
		[self runChatSearchWithQuery:self.chatSearchBar.text ?: @""];
	}
}

/// The table already knows how to draw a list of flattened messages, so search
/// just swaps the list underneath it rather than building a second screen.
- (void)toggleChatSearch {
	if (self.chatSearchBar){
		[self endChatSearch];
		return;
	}

	CGRect b = self.view.bounds;
	CGFloat barW = MIN(240.0f, b.size.width - TGMetricRow - TGMetricPadLarge);
	self.chatSearchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, barW, TGMetricRow)];
	[[TGTheme shared] styleNavigationSearchBar:self.chatSearchBar];
	self.chatSearchBar.delegate = self;
	self.chatSearchBar.placeholder = TGLocalized(@"Search in chat");
	self.searchSavedTitleView = self.navigationItem.titleView;
	self.searchSavedRightItems = self.navigationItem.rightBarButtonItems
			?: (self.navigationItem.rightBarButtonItem ? @[self.navigationItem.rightBarButtonItem] : nil);
	self.navigationItem.rightBarButtonItems = nil;
	self.navigationItem.rightBarButtonItem = [TGBarItem itemWithRole:TGBarRoleCancel
			target:self action:@selector(endChatSearch)];
	// Custom leftBarButtonItem replaces Back cleanly on iOS 6 without overlap.
	[self.navigationItem setHidesBackButton:YES animated:NO];
	self.navigationItem.titleView = nil;
	self.navigationItem.leftBarButtonItem = [TGBarItem itemWithView:self.chatSearchBar];
	[self.chatSearchBar setShowsCancelButton:NO animated:NO];
	[self.chatSearchBar becomeFirstResponder];

	self.messagesBeforeSearch = self.messages;

	[self setActiveSearchFilter:@""];
	[self setActiveSearchSenderId:0 name:nil];
	[self setActiveSearchDateDays:0];
	// Pin the filter strip directly below the navigation bar so it stays
	// reachable while scrolling through search hits.
	UIScrollView *strip = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 0, b.size.width, TGMetricRow)];
	strip.backgroundColor = [[TGTheme shared] cardBackgroundColour];
	strip.showsHorizontalScrollIndicator = NO;
	strip.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(0, TGMetricRow - TGMetricHairline, b.size.width, TGMetricHairline)];
	sep.backgroundColor = [[TGTheme shared] separatorColour];
	sep.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[strip addSubview:sep];
	objc_setAssociatedObject(self, &kTGSearchChipBarKey, strip, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	[self rebuildSearchChips];
	[self.view addSubview:strip];
	UIEdgeInsets insets = self.table.contentInset;
	insets.top += TGMetricRow;
	self.table.contentInset = insets;
	self.table.scrollIndicatorInsets = insets;

	// Official-style bottom search navigation bar: Calendar jump, "1 of N", and up/down arrows.
	CGRect navFrame = self.inputBar ? self.inputBar.frame
			: CGRectMake(0, b.size.height - kInputHeight, b.size.width, kInputHeight);
	UIView *navBar = TGComposerStripView(navFrame);
	navBar.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
	TGTheme *theme = [TGTheme shared];
	CGFloat side = TGMetricSelectionActionSide;
	CGFloat glyph = TGMetricSelectionActionGlyphSide;

	UIButton *calBtn = TGRoundGlyphButton(@"schedule", [theme accentColour], side, glyph,
			TGLocalized(@"Date"), self, @selector(showJumpToDateSheet));
	calBtn.frame = CGRectMake(TGMetricPad, TGCenteredOrigin(navFrame.size.height, side), side, side);
	calBtn.autoresizingMask = UIViewAutoresizingFlexibleRightMargin;
	[navBar addSubview:calBtn];

	UIButton *downBtn = TGRoundGlyphButton(@"chevronDown", [theme accentColour], side, glyph,
			TGLocalized(@"Next"), self, @selector(searchNextHit));
	downBtn.frame = CGRectMake(navFrame.size.width - side - TGMetricPad,
			TGCenteredOrigin(navFrame.size.height, side), side, side);
	downBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
	[navBar addSubview:downBtn];

	UIButton *upBtn = TGRoundGlyphButton(@"chevronUp", [theme accentColour], side, glyph,
			TGLocalized(@"Previous"), self, @selector(searchPrevHit));
	upBtn.frame = CGRectMake(CGRectGetMinX(downBtn.frame) - side - TGMetricPadSmall,
			TGCenteredOrigin(navFrame.size.height, side), side, side);
	upBtn.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
	[navBar addSubview:upBtn];

	CGFloat labelLeft = CGRectGetMaxX(calBtn.frame) + TGMetricPad;
	CGFloat labelW = MAX(0.0f, CGRectGetMinX(upBtn.frame) - TGMetricPad - labelLeft);
	UILabel *countLabel = TGLabelWith(TGLabelSubhead, CGRectMake(labelLeft, 0, labelW, navFrame.size.height), nil);
	countLabel.textAlignment = NSTextAlignmentCenter;
	countLabel.textColor = [theme secondaryTextColour];
	countLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[navBar addSubview:countLabel];

	[self.view addSubview:navBar];
	self.inputBar.hidden = YES;

	objc_setAssociatedObject(self, &kTGSearchNavBarKey, navBar, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	objc_setAssociatedObject(self, &kTGSearchCountLabelKey, countLabel, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	objc_setAssociatedObject(self, &kTGSearchUpBtnKey, upBtn, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	objc_setAssociatedObject(self, &kTGSearchDownBtnKey, downBtn, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	objc_setAssociatedObject(self, &kTGSearchHitsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	objc_setAssociatedObject(self, &kTGSearchHitIndexKey, @0, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	[self updateSearchNavBar];
}

- (void)updateSearchNavBar {
	NSArray *hits = objc_getAssociatedObject(self, &kTGSearchHitsKey);
	NSInteger idx = [objc_getAssociatedObject(self, &kTGSearchHitIndexKey) integerValue];
	UILabel *countLabel = objc_getAssociatedObject(self, &kTGSearchCountLabelKey);
	UIButton *upBtn = objc_getAssociatedObject(self, &kTGSearchUpBtnKey);
	UIButton *downBtn = objc_getAssociatedObject(self, &kTGSearchDownBtnKey);

	NSUInteger total = hits.count;
	BOOL hasQuery = (self.chatSearchBar.text.length > 0 || [self activeSearchFilter].length > 0 ||
			[self activeSearchSenderId] != 0 || [self activeSearchDateDays] > 0);
	if (!hasQuery) {
		countLabel.text = @"";
	} else if (total == 0) {
		countLabel.text = TGLocalized(@"No Results");
	} else {
		countLabel.text = [NSString stringWithFormat:@"%ld / %lu", (long)(idx + 1), (unsigned long)total];
	}
	BOOL canUp = total > 0 && idx + 1 < (NSInteger)total;
	BOOL canDown = total > 0 && idx > 0;
	upBtn.enabled = canUp;
	upBtn.alpha = canUp ? TGAlphaOpaque : TGAlphaDisabled;
	downBtn.enabled = canDown;
	downBtn.alpha = canDown ? TGAlphaOpaque : TGAlphaDisabled;
}

- (void)jumpToCurrentSearchHit {
	NSArray *hits = objc_getAssociatedObject(self, &kTGSearchHitsKey);
	NSInteger idx = [objc_getAssociatedObject(self, &kTGSearchHitIndexKey) integerValue];
	if (idx < 0 || idx >= (NSInteger)hits.count)
		return;
	NSDictionary *hit = hits[(NSUInteger)idx];
	int64_t mid = [hit[@"id"] longLongValue];
	if (mid)
		[self showMessageId:mid gone:TGLocalized(@"Message Deleted.")];
	[self updateSearchNavBar];
}

- (void)searchPrevHit {
	NSArray *hits = objc_getAssociatedObject(self, &kTGSearchHitsKey);
	NSInteger idx = [objc_getAssociatedObject(self, &kTGSearchHitIndexKey) integerValue];
	if (idx + 1 < (NSInteger)hits.count) {
		objc_setAssociatedObject(self, &kTGSearchHitIndexKey, @(idx + 1), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
		[self jumpToCurrentSearchHit];
	}
}

- (void)searchNextHit {
	NSInteger idx = [objc_getAssociatedObject(self, &kTGSearchHitIndexKey) integerValue];
	if (idx > 0) {
		objc_setAssociatedObject(self, &kTGSearchHitIndexKey, @(idx - 1), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
		[self jumpToCurrentSearchHit];
	}
}

- (void)endChatSearch {
	UISearchBar *bar = self.chatSearchBar;
	if (!bar)
		return;
	self.chatSearchBar = nil;
	[bar resignFirstResponder];

	UIScrollView *strip = objc_getAssociatedObject(self, &kTGSearchChipBarKey);
	if (strip) {
		[strip removeFromSuperview];
		UIEdgeInsets insets = self.table.contentInset;
		insets.top = MAX(0.0f, insets.top - TGMetricRow);
		self.table.contentInset = insets;
		self.table.scrollIndicatorInsets = insets;
	}
	UIView *navBar = objc_getAssociatedObject(self, &kTGSearchNavBarKey);
	if (navBar)
		[navBar removeFromSuperview];
	self.inputBar.hidden = NO;
	objc_setAssociatedObject(self, &kTGSearchNavBarKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	objc_setAssociatedObject(self, &kTGSearchHitsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	objc_setAssociatedObject(self, &kTGSearchHitIndexKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	objc_setAssociatedObject(self, &kTGSearchCountLabelKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	objc_setAssociatedObject(self, &kTGSearchUpBtnKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	objc_setAssociatedObject(self, &kTGSearchDownBtnKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	objc_setAssociatedObject(self, &kTGSearchSavedHeaderKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	objc_setAssociatedObject(self, &kTGSearchChipBarKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

	if (self.messagesBeforeSearch){
		self.messages = self.messagesBeforeSearch;
		self.messagesBeforeSearch = nil;
		[self.table reloadData];
	}

	self.navigationItem.leftBarButtonItem = nil;
	self.navigationItem.titleView = self.searchSavedTitleView;
	self.searchSavedTitleView = nil;
	self.navigationItem.rightBarButtonItem = nil;
	self.navigationItem.rightBarButtonItems = self.searchSavedRightItems;
	self.searchSavedRightItems = nil;
	[self.navigationItem setHidesBackButton:NO animated:NO];
}

- (void)searchBarCancelButtonClicked:(id)searchBar {
	[self endChatSearch];
}

- (void)searchBar:(id)searchBar textDidChange:(NSString *)query {
	[self runChatSearchWithQuery:query ?: @""];
}

- (void)runChatSearchWithQuery:(NSString *)query {
	NSString *filter = [self activeSearchFilter];
	int64_t senderId = [self activeSearchSenderId];
	NSInteger dateDays = [self activeSearchDateDays];
	if (!query.length && !filter.length && senderId == 0 && dateDays == 0){
		objc_setAssociatedObject(self, &kTGSearchHitsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
		objc_setAssociatedObject(self, &kTGSearchHitIndexKey, @0, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
		[self updateSearchNavBar];
		if (self.messagesBeforeSearch) {
			self.messages = self.messagesBeforeSearch;
			[self.table reloadData];
		}
		return;
	}

	NSString *clean = [query stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	NSString *tag = [clean hasPrefix:@"#"] ? [clean substringFromIndex:1] : clean;
	NSString *flatTag = tag.length ? tag : nil;
	__weak typeof(self) weakSelf = self;
	void (^takeAnswer)(NSArray *raw, BOOL alreadyFlat) = ^void(NSArray *raw, BOOL alreadyFlat){
		TGChatViewController *me = weakSelf;
		if (!me) return;
		NSMutableArray *flat = [NSMutableArray array];
		NSTimeInterval cutoff = dateDays > 0
				? ([[NSDate date] timeIntervalSince1970] - dateDays * 86400.0) : 0;
		for (NSDictionary *m in raw ?: @[]){
			NSDictionary *f = alreadyFlat ? m : TGFlattenMessage(m);
			if (!f) continue;
			if (cutoff > 0 && [f[@"date"] doubleValue] < cutoff)
				continue;
			[flat addObject:f];
		}
		objc_setAssociatedObject(self, &kTGSearchHitsKey, flat, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
		objc_setAssociatedObject(self, &kTGSearchHitIndexKey, @0, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
		if (!filter.length && senderId == 0 && dateDays == 0 && me.messagesBeforeSearch.count > 0) {
			// Plain text search keeps full chat context and jumps directly to hits via ↑/↓.
			me.messages = me.messagesBeforeSearch;
			[me.table reloadData];
			[me updateSearchNavBar];
			if (flat.count > 0)
				[me jumpToCurrentSearchHit];
		} else {
			me.messages = [[flat reverseObjectEnumerator] allObjects];
			[me.table reloadData];
			[me updateSearchNavBar];
		}
	};

	if ([clean hasPrefix:@"#"]){
		if ([TGMessageStore shared].savedMessagesChatId == self.chatId && self.threadId){
			[[TGMessageStore shared] searchSavedMessagesInTopic:self.threadId
													  query:@""
														tag:@{@"@type" : @"reactionTypeEmoji",
															  @"emoji" : flatTag ?: @""}
														   from:0
													completion:^(NSArray *found, int64_t next){
				takeAnswer(found, NO);
			}];
		} else {
			[[TGMessageStore shared] publicMessagesByTag:flatTag ?: @""
											offset:nil
										completion:^(NSArray *found, NSString *next){
				takeAnswer(found, NO);
			}];
		}
		return;
	}

	[[TGMessageStore shared] searchInChat:self.chatId
									query:query
								   filter:(filter.length ? filter : nil)
							 senderUserId:senderId
								  topicId:self.threadId
							   completion:^(NSArray *found){
		TGChatViewController *me = weakSelf;
		if (!me || ![me.chatSearchBar.text isEqualToString:(query ?: @"")])
			return;
		takeAnswer(found, YES);
	}];
}

@end
