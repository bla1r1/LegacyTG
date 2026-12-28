//
// TGNewsfeedViewController.m - official-style News tab: Added | For You stream
// with channel post cards, search, and News Settings behind the More button.
//
#import "TGNewsfeedViewController.h"
#import "TGChatListStore.h"
#import "TGChatViewController.h"
#import "TGSegmentedControl.h"
#import "TGBarItem.h"
#import "TGAlertSheet.h"
#import "TGPresent.h"
#import "TGPresentRules.h"
#import "TGTheme.h"
#import "TGStyle.h"
#import "TGLocalization.h"
#import "TGClientNotifications.h"
#import "TGMessageFlatten.h"
#import "TGNewsfeed.h"
#import "TGNewsfeedSettingsViewController.h"

@interface TGNewsfeedViewController ()
@property (nonatomic, strong) UISegmentedControl *tabControl;
@property (nonatomic, assign) BOOL showingForYou;
@property (nonatomic, strong) NSArray *feedMessages;
@property (nonatomic, strong) NSArray *recommendedMessages;
@property (nonatomic, copy) NSString *activeSearchQuery;
@property (nonatomic, strong) UIBarButtonItem *moreItem;
/// The settings the page was last drawn with, to tell which one changed.
@property (nonatomic, copy) NSDictionary *settings;
/// The folders and the archive switch the posts of Added were asked with.
@property (nonatomic, copy) NSArray *feedSources;
@property (nonatomic, assign) BOOL feedRefused;
@property (nonatomic, assign) BOOL recommendedRefused;
/// Translated posts of For You by TGNewsfeedMessageKey, the keys asked for
/// so far, and those the user wants to read as they were written.
@property (nonatomic, strong) NSMutableDictionary *translations;
@property (nonatomic, strong) NSMutableSet *translationAsked;
@property (nonatomic, strong) NSMutableSet *originals;
@end

@implementation TGNewsfeedViewController

- (instancetype)init {
	return [super initWithPageKind:TGPageKindList];
}

- (void)viewDidLoad {
	self.title = @"News";
	[super viewDidLoad];

	self.tabControl = TGBarSegments(@[@"Added", @"For You"]);
	self.translations = [NSMutableDictionary dictionary];
	self.translationAsked = [NSMutableSet set];
	self.originals = [NSMutableSet set];
	self.settings = [[TGChatListStore shared] newsfeedSettings];
	self.showingForYou = [self.settings[@"forYou"] boolValue];
	self.tabControl.selectedSegmentIndex = self.showingForYou ? 1 : 0;
	[self.tabControl addTarget:self action:@selector(tabChanged:)
			  forControlEvents:UIControlEventValueChanged];
	self.navigationItem.titleView = self.tabControl;

	self.moreItem = [TGBarItem itemWithRole:TGBarRoleMore
									  target:self
									  action:@selector(showFeedMenu)];
	UIBarButtonItem *searchItem = [TGBarItem itemWithRole:TGBarRoleSearch
												   target:self
												   action:@selector(askSearchRecommended)];
	self.navigationItem.rightBarButtonItems = @[self.moreItem, searchItem];

	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(newsfeedChanged:)
												 name:TGNewsfeedChangedNotification
											   object:nil];
	[self rebuild];
	[self loadCurrentTab:NO];
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)newsfeedChanged:(NSNotification *)note {
	NSDictionary *now = note.userInfo[@"settings"];
	if (!now){
		if (!self.showingForYou)
			[self loadCurrentTab:NO];
		return;
	}
	NSDictionary *before = self.settings;
	self.settings = now;
	// The tab another device left open is for the next visit; it is taken
	// over here only when the page opened before TDLib had sent the settings.
	if (!before && [now[@"forYou"] boolValue] != self.showingForYou){
		self.showingForYou = [now[@"forYou"] boolValue];
		self.tabControl.selectedSegmentIndex = self.showingForYou ? 1 : 0;
		[self rebuild];
		[self loadCurrentTab:NO];
		return;
	}
	if (![now[@"translateTo"] isEqual:before[@"translateTo"]] ||
			![now[@"doNotTranslate"] isEqual:before[@"doNotTranslate"]]){
		[self.translations removeAllObjects];
		[self.translationAsked removeAllObjects];
		[self.originals removeAllObjects];
		[self translateRecommended];
	}
	[self rebuild];
	// Asked before the server has the change, the feed would be the old one.
	if (!self.showingForYou && ![note.userInfo[@"pending"] boolValue] &&
			![[self sources] isEqual:self.feedSources])
		[self loadCurrentTab:NO];
}

- (NSArray *)sources {
	return @[self.settings[@"folderIds"] ?: @[], self.settings[@"excludeArchived"] ?: @NO];
}

- (void)tabChanged:(UISegmentedControl *)sender {
	self.showingForYou = (sender.selectedSegmentIndex == 1);
	self.activeSearchQuery = nil;
	[self rebuild];
	[self loadCurrentTab:NO];
	// A refusal changes nothing the user can see: the tab is open.
	[[TGChatListStore shared] setNewsfeedForYouSelected:self.showingForYou completion:nil];
}

- (void)loadCurrentTab:(BOOL)refresh {
	__weak typeof(self) weakSelf = self;
	BOOL forYou = self.showingForYou;
	if (!forYou){
		self.feedSources = [self sources];
		[[TGChatListStore shared] newsfeedFromPosition:nil fromReadPosition:NO
												offset:0 limit:30
											completion:^(NSArray *messages, NSString *error){
			weakSelf.feedRefused = (error != nil);
			if (!error)
				weakSelf.feedMessages = messages ?: @[];
			[weakSelf rebuild];
		}];
	} else {
		[[TGChatListStore shared] recommendedNewsfeedWithLimit:25 refresh:refresh
													completion:^(NSArray *messages, NSString *error){
			weakSelf.recommendedRefused = (error != nil);
			if (!error)
				weakSelf.recommendedMessages = messages ?: @[];
			[weakSelf rebuild];
			[weakSelf translateRecommended];
		}];
	}
}

/// Found posts and Added stay as written; official translates For You alone.
- (void)translateRecommended {
	NSString *target = self.settings[@"translateTo"];
	if (!self.showingForYou || self.activeSearchQuery.length || !target.length)
		return;
	__weak typeof(self) weakSelf = self;
	for (NSArray *batch in TGNewsfeedTranslationBatches(self.recommendedMessages,
			self.settings, self.translationAsked)){
		for (NSDictionary *message in batch)
			[self.translationAsked addObject:TGNewsfeedMessageKey(message)];
		[[TGChatListStore shared] translateNewsfeedMessages:batch to:target
												 completion:^(NSDictionary *texts){
			if (!texts.count || ![weakSelf.settings[@"translateTo"] isEqual:target])
				return;
			[weakSelf.translations addEntriesFromDictionary:texts];
			[weakSelf rebuild];
		}];
	}
}

/// The translation shown for a post now, or nil.
- (NSString *)translationForMessage:(NSDictionary *)msg {
	NSString *key = TGNewsfeedMessageKey(msg);
	return self.showingForYou && !self.activeSearchQuery.length &&
			![self.originals containsObject:key] ? self.translations[key] : nil;
}

- (NSString *)summaryForMessage:(NSDictionary *)msg {
	NSDictionary *content = [msg[@"content"] isKindOfClass:NSDictionary.class] ? msg[@"content"] : @{};
	NSString *text = [self translationForMessage:msg] ?: TGNewsfeedMessageText(msg);
	if (text.length)
		return text;
	NSString *kind = content[@"@type"];
	if ([kind isEqualToString:@"messagePhoto"]) return @"Photo";
	if ([kind isEqualToString:@"messageVideo"]) return @"Video";
	if ([kind isEqualToString:@"messageAnimation"]) return @"GIF";
	if ([kind isEqualToString:@"messageDocument"]) return @"File";
	if ([kind isEqualToString:@"messageVoiceNote"]) return @"Voice message";
	if ([kind isEqualToString:@"messagePoll"]) return @"Poll";
	return @"Post";
}

- (NSString *)dateLabelForTimestamp:(int32_t)ts {
	if (ts <= 0) return @"";
	static NSDateFormatter *timeFmt, *dateFmt;
	if (!timeFmt){
		timeFmt = [[NSDateFormatter alloc] init];
		timeFmt.dateFormat = @"HH:mm";
		dateFmt = [[NSDateFormatter alloc] init];
		dateFmt.dateFormat = @"d MMM";
	}
	NSDate *d = [NSDate dateWithTimeIntervalSince1970:ts];
	BOOL today = (fabs([d timeIntervalSinceNow]) < 86400.0);
	return today ? [timeFmt stringFromDate:d] : [dateFmt stringFromDate:d];
}

- (void)openChannel:(int64_t)chatId title:(NSString *)title {
	TGChatViewController *chat = [[TGChatViewController alloc] init];
	chat.chatId = chatId;
	chat.chatTitle = title;
	chat.isGroup = YES;
	chat.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:chat animated:YES];
}

- (void)rebuild {
	__weak typeof(self) weakSelf = self;
	NSArray *items = self.showingForYou ? (self.recommendedMessages ?: @[]) : (self.feedMessages ?: @[]);
	NSMutableArray *rows = [NSMutableArray array];

	for (NSDictionary *msg in items){
		int64_t chatId = [msg[@"chat_id"] longLongValue];
		int64_t msgId = [msg[@"id"] longLongValue];
		int32_t date = [msg[@"date"] intValue];
		NSString *title = [[TGChatListStore shared] titleForChat:chatId];
		if (!title.length)
			title = [NSString stringWithFormat:@"Channel %lld", (long long)chatId];
		NSString *body = [self summaryForMessage:msg];
		NSString *when = [self dateLabelForTimestamp:date];
		BOOL forYou = self.showingForYou;

		NSMutableDictionary *row = TGMessageResultRow(@(chatId), title, body, when, ^{
			if (!forYou){
				NSDictionary *pos = @{@"@type" : @"newsfeedPosition", @"date" : @(date),
									  @"chat_id" : @(chatId), @"message_id" : @(msgId)};
				[[TGChatListStore shared] readNewsfeedAtPosition:pos completion:nil];
				[[TGChatListStore shared] sendNewsfeedEvent:@"newsfeedActionOpenMessage"
													 chatId:chatId messageId:msgId durationMs:0 completion:nil];
				[weakSelf openChannel:chatId title:title];
			} else {
				[weakSelf showMenuForPost:msg title:title];
			}
		});
		if ([self.settings[@"expanded"] boolValue])
			[self expandRow:row message:msg];
		[rows addObject:row];
	}

	if (rows.count){
		NSString *header = (self.showingForYou && self.activeSearchQuery.length)
				? [NSString stringWithFormat:@"Results for \"%@\"", self.activeSearchQuery]
				: nil;
		self.sections = @[TGSection(header, nil, rows)];
		self.emptyTitle = nil;
		self.emptySubtitle = nil;
	} else if (self.showingForYou ? self.recommendedRefused : self.feedRefused){
		// Official's error row, for every refusal: a free account is refused
		// with PREMIUM_ACCOUNT_REQUIRED and sees the same.
		self.emptyTitle = nil;
		self.emptySubtitle = nil;
		self.sections = @[TGSection(nil, nil, @[TGButtonRow(TGLocalized(@"Couldn't load posts"), nil,
				TGLocalized(@"Retry"), ^{ [weakSelf loadCurrentTab:NO]; }, nil)])];
	} else {
		self.sections = @[];
		// Nothing is said about the feed before the server has answered.
		BOOL answered = (self.showingForYou ? self.recommendedMessages : self.feedMessages) != nil;
		self.emptySubtitle = nil;
		self.emptyTitle = !answered ? nil : self.showingForYou
				? TGLocalized(@"No posts for you yet")
				: TGLocalized(@"Posts from your channels appear here");
	}
	[self reloadRows];
}

/// The Expanded view: the text to twelve lines and the picture under it.
- (void)expandRow:(NSMutableDictionary *)row message:(NSDictionary *)msg {
	row[TGRowMessageLines] = @(TGNewsExpandedLines);
	NSDictionary *flat = TGFlattenMessage(msg);
	CGFloat width = [flat[@"mediaWidth"] doubleValue], height = [flat[@"mediaHeight"] doubleValue];
	if ([flat[@"photoId"] isKindOfClass:NSNumber.class] && width > 0 && height > 0){
		row[TGRowMessagePicture] = flat[@"photoId"];
		row[TGRowMessagePictureRatio] = @(height / width);
	}
}

- (void)showMenuForPost:(NSDictionary *)msg title:(NSString *)title {
	int64_t chatId = [msg[@"chat_id"] longLongValue];
	int64_t msgId = [msg[@"id"] longLongValue];
	NSString *key = TGNewsfeedMessageKey(msg);
	NSMutableArray *choices = [@[@"Open Channel", @"More Like This", @"Less Like This",
			@"Hide from Chat Lists"] mutableCopy];
	if (self.translations[key] && !self.activeSearchQuery.length)
		[choices addObject:[self.originals containsObject:key]
				? TGLocalized(@"Show Translation") : TGLocalized(@"Show Original")];
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:choices title:title message:nil destructiveIndex:-1 inView:self.view
					 onChoice:^(NSInteger idx){
		TGChatListStore *store = [TGChatListStore shared];
		if (idx == 0){
			[store sendNewsfeedEvent:@"newsfeedActionOpenChat"
							  chatId:chatId messageId:msgId durationMs:0 completion:nil];
			[weakSelf openChannel:chatId title:title];
		} else if (idx == 1 || idx == 2){
			[store setNewsfeedMessageInterest:(idx == 1) chatId:chatId messageId:msgId
								   completion:^(BOOL ok, NSString *err){
				if (!ok)
					[weakSelf refused:err];
				else if (idx == 1)
					[weakSelf toast:@"Feedback sent."];
				else
					[weakSelf askWhyHidden:msg title:title];
			}];
		} else if (idx == 3){
			[store setChat:chatId hiddenFromChatLists:YES completion:^(BOOL ok, NSString *err){
				[weakSelf toast:ok ? @"Hidden from chat lists." : (err ?: @"An error occurred.")];
			}];
		} else if (idx == 4){
			if ([weakSelf.originals containsObject:key])
				[weakSelf.originals removeObject:key];
			else
				[weakSelf.originals addObject:key];
			[weakSelf rebuild];
		}
	}];
}

/// An alert, not a toast: these sentences are longer than a toast's one line.
- (void)refused:(NSString *)error {
	[TGAlertSheet showMessage:TGNewsfeedErrorText(error) title:nil inView:self.view];
}

- (void)dropRecommendedWhere:(BOOL (^)(NSDictionary *msg))gone {
	NSMutableArray *left = [NSMutableArray array];
	for (NSDictionary *msg in self.recommendedMessages)
		if (!gone(msg))
			[left addObject:msg];
	self.recommendedMessages = left;
	[self rebuild];
}

/// A post marked as not interesting leaves the feed and asks why; hiding the
/// whole channel is one of the answers and is undone in News Settings.
- (void)askWhyHidden:(NSDictionary *)msg title:(NSString *)title {
	NSString *key = TGNewsfeedMessageKey(msg);
	NSNumber *chatId = msg[@"chat_id"];
	[self dropRecommendedWhere:^BOOL(NSDictionary *other){
		return [TGNewsfeedMessageKey(other) isEqualToString:key];
	}];
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:@[
		[NSString stringWithFormat:TGLocalized(@"Don't show posts from %@"), title],
		TGLocalized(@"Don't show posts like this"),
	] title:TGLocalized(@"Post hidden. Tell us more?") message:nil destructiveIndex:-1
					   inView:self.view onChoice:^(NSInteger idx){
		if (idx == 1){
			// The mark that hid the post is this answer already.
			[weakSelf toast:TGLocalized(@"You'll see fewer posts like this")];
			return;
		}
		[[TGChatListStore shared] setNewsfeedChat:chatId.longLongValue hidden:YES
									   completion:^(BOOL ok, NSString *err){
			if (!ok){
				[weakSelf refused:err];
				return;
			}
			[weakSelf dropRecommendedWhere:^BOOL(NSDictionary *other){
				return [other[@"chat_id"] isEqual:chatId];
			}];
			[weakSelf toast:[NSString stringWithFormat:
					TGLocalized(@"You won't see posts from %@"), title]];
		}];
	}];
}

/// Official's News menu: reload, the two ways to show posts, and the settings
/// page (Android's own button on this bar; the left end here is Back).
- (void)showFeedMenu {
	BOOL expanded = [self.settings[@"expanded"] boolValue];
	NSArray *titles = @[@"Refresh", TGLocalized(@"Compact"), TGLocalized(@"Expanded"),
			TGLocalized(@"News Settings")];
	NSMutableArray *items = [NSMutableArray arrayWithCapacity:titles.count];
	for (NSDictionary *item in TGMenuItems(titles, -1))
		[items addObject:[item mutableCopy]];
	items[0][@"icon"] = @"reload";
	items[0][@"separatorAfter"] = @YES;
	items[expanded ? 2 : 1][@"checked"] = @YES;
	items[2][@"separatorAfter"] = @YES;
	items[3][@"icon"] = @"settings";
	__weak typeof(self) weakSelf = self;
	[TGPresent showMenu:items fromBarItem:self.moreItem side:TGBarSideRight onController:self
			   onChoice:^(NSInteger index, NSString *title){
		(void)title;
		if (index == 0)
			[weakSelf loadCurrentTab:YES];
		else if (index == 1 || index == 2)
			[weakSelf setExpanded:(index == 2)];
		else if (index == 3)
			[TGPresent openController:[[TGNewsfeedSettingsViewController alloc] init] from:weakSelf];
	}];
}

- (void)setExpanded:(BOOL)expanded {
	if ([self.settings[@"expanded"] boolValue] == expanded)
		return;
	__weak typeof(self) weakSelf = self;
	[[TGChatListStore shared] setNewsfeedExpanded:expanded completion:^(BOOL ok, NSString *error){
		if (!ok)
			[weakSelf refused:error];
	}];
}

- (void)askSearchRecommended {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showInput:@"Search News" message:nil placeholder:@"Search recommended posts"
					   text:self.activeSearchQuery action:@"Search" inView:self.view
				   onSubmit:^(NSString *q){
		weakSelf.showingForYou = YES;
		weakSelf.tabControl.selectedSegmentIndex = 1;
		weakSelf.activeSearchQuery = q;
		[[TGChatListStore shared] searchRecommendedNewsfeed:q limit:25
												 completion:^(NSArray *messages, NSString *error){
			if (error){ [weakSelf refused:error]; return; }
			weakSelf.recommendedRefused = NO;
			weakSelf.recommendedMessages = messages ?: @[];
			[weakSelf rebuild];
		}];
	}];
}

@end
