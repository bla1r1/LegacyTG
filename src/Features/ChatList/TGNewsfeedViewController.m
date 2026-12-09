//
// TGNewsfeedViewController.m - official-style News tab: Added | For You stream
// with channel post cards, search, interest categories, and sponsored posts.
//
#import "TGNewsfeedViewController.h"
#import "TGChatListStore.h"
#import "TGChatViewController.h"
#import "TGSegmentedControl.h"
#import "TGBarItem.h"
#import "TGAlertSheet.h"
#import "TGPresent.h"
#import "TGTheme.h"

@interface TGNewsfeedViewController ()
@property (nonatomic, strong) UISegmentedControl *tabControl;
@property (nonatomic, assign) BOOL showingForYou;
@property (nonatomic, strong) NSArray *feedMessages;
@property (nonatomic, strong) NSArray *recommendedMessages;
@property (nonatomic, strong) NSArray *sponsoredMessages;
@property (nonatomic, copy) NSString *activeSearchQuery;
@end

@implementation TGNewsfeedViewController

- (instancetype)init {
	return [super initWithPageKind:TGPageKindList];
}

- (void)viewDidLoad {
	self.title = @"News";
	[super viewDidLoad];

	self.tabControl = TGBarSegments(@[@"Added", @"For You"]);
	self.tabControl.selectedSegmentIndex = 0;
	[self.tabControl addTarget:self action:@selector(tabChanged:)
			  forControlEvents:UIControlEventValueChanged];
	self.navigationItem.titleView = self.tabControl;

	UIBarButtonItem *moreItem = [TGBarItem itemWithRole:TGBarRoleMore
												 target:self
												 action:@selector(showFeedMenu)];
	UIBarButtonItem *searchItem = [TGBarItem itemWithRole:TGBarRoleSearch
												   target:self
												   action:@selector(askSearchRecommended)];
	self.navigationItem.rightBarButtonItems = @[moreItem, searchItem];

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
	if (!self.showingForYou)
		[self loadCurrentTab:NO];
}

- (void)tabChanged:(UISegmentedControl *)sender {
	self.showingForYou = (sender.selectedSegmentIndex == 1);
	self.activeSearchQuery = nil;
	[self rebuild];
	[self loadCurrentTab:NO];
}

- (void)loadCurrentTab:(BOOL)refresh {
	__weak typeof(self) weakSelf = self;
	BOOL forYou = self.showingForYou;
	if (!forYou){
		[[TGChatListStore shared] newsfeedForFolder:0 fromPosition:nil fromReadPosition:NO
											 offset:0 limit:30
										 completion:^(NSArray *messages, NSString *error){
			if (!error)
				weakSelf.feedMessages = messages ?: @[];
			[weakSelf rebuild];
		}];
	} else {
		[[TGChatListStore shared] recommendedNewsfeedWithLimit:25 refresh:refresh
													completion:^(NSArray *messages, NSString *error){
			if (!error)
				weakSelf.recommendedMessages = messages ?: @[];
			[weakSelf rebuild];
		}];
	}
	[[TGChatListStore shared] newsfeedSponsoredMessagesForRecommendations:forYou
															   completion:^(NSArray *messages, NSString *error){
		if (!error){
			weakSelf.sponsoredMessages = messages ?: @[];
			for (NSDictionary *m in weakSelf.sponsoredMessages){
				int64_t mid = [m[@"message_id"] longLongValue];
				if (mid)
					[[TGChatListStore shared] viewNewsfeedSponsoredMessage:mid completion:nil];
			}
			[weakSelf rebuild];
		}
	}];
}

- (NSString *)summaryForMessage:(NSDictionary *)msg {
	NSDictionary *content = [msg[@"content"] isKindOfClass:NSDictionary.class] ? msg[@"content"] : @{};
	NSString *text = content[@"text"][@"text"] ?: content[@"caption"][@"text"];
	if ([text isKindOfClass:NSString.class] && text.length)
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
				[[TGChatListStore shared] readNewsfeedForFolder:0 position:pos completion:nil];
				[[TGChatListStore shared] sendNewsfeedEvent:@"newsfeedActionOpenMessage"
													 chatId:chatId messageId:msgId durationMs:0 completion:nil];
				[weakSelf openChannel:chatId title:title];
			} else {
				[TGAlertSheet showChoices:@[@"Open Channel", @"More Like This", @"Less Like This", @"Hide from Chat Lists"]
									title:title message:nil destructiveIndex:-1 inView:weakSelf.view
								 onChoice:^(NSInteger idx){
					if (idx == 0){
						[[TGChatListStore shared] sendNewsfeedEvent:@"newsfeedActionOpenChat"
															 chatId:chatId messageId:msgId durationMs:0 completion:nil];
						[weakSelf openChannel:chatId title:title];
					} else if (idx == 1 || idx == 2){
						[[TGChatListStore shared] setNewsfeedMessageInterest:(idx == 1)
																	  chatId:chatId messageId:msgId
																  completion:^(BOOL ok, NSString *err){
							[weakSelf toast:ok ? @"Feedback sent." : (err ?: @"An error occurred.")];
						}];
					} else if (idx == 3){
						[[TGChatListStore shared] setChat:chatId hiddenFromChatLists:YES
											   completion:^(BOOL ok, NSString *err){
							[weakSelf toast:ok ? @"Hidden from chat lists." : (err ?: @"An error occurred.")];
						}];
					}
				}];
			}
		});
		[rows addObject:row];
	}

	for (NSDictionary *s in (self.sponsoredMessages ?: @[])){
		int64_t mid = [s[@"message_id"] longLongValue];
		NSString *title = s[@"title"] ?: @"Sponsored";
		NSString *body = [self summaryForMessage:s];
		NSMutableDictionary *row = TGMessageResultRow(@(mid), title, body, @"Ad", ^{
			[TGAlertSheet showChoices:@[@"Open", @"Report"] title:title message:nil
					 destructiveIndex:1 inView:weakSelf.view onChoice:^(NSInteger idx){
				if (idx == 0){
					[[TGChatListStore shared] clickNewsfeedSponsoredMessage:mid
															   isMediaClick:NO fromFullscreen:NO completion:nil];
				} else {
					[[TGChatListStore shared] reportNewsfeedSponsoredMessage:mid optionId:@""
																  completion:^(NSDictionary *res, NSString *err){
						[weakSelf toast:err ?: @"Reported."];
					}];
				}
			}];
		});
		[rows addObject:row];
	}

	if (rows.count){
		NSString *header = (self.showingForYou && self.activeSearchQuery.length)
				? [NSString stringWithFormat:@"Results for \"%@\"", self.activeSearchQuery]
				: nil;
		self.sections = @[TGSection(header, nil, rows)];
		self.emptyTitle = nil;
		self.emptySubtitle = nil;
	} else {
		self.sections = @[];
		if (self.showingForYou){
			self.emptyTitle = @"No Recommendations";
			self.emptySubtitle = @"Recommended posts from public channels will appear here.";
		} else {
			self.emptyTitle = @"No Posts";
			self.emptySubtitle = @"Posts from channels you follow will appear here.";
		}
	}
	[self reloadRows];
}

- (void)showFeedMenu {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:@[@"Interest Categories", @"Refresh"]
						title:@"News" message:nil destructiveIndex:-1 inView:self.view
					 onChoice:^(NSInteger idx){
		if (idx == 0)
			[weakSelf showInterestCategories];
		else
			[weakSelf loadCurrentTab:YES];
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
			if (error){ [weakSelf toast:error]; return; }
			weakSelf.recommendedMessages = messages ?: @[];
			[weakSelf rebuild];
		}];
	}];
}

- (void)showInterestCategories {
	__weak typeof(self) weakSelf = self;
	[[TGChatListStore shared] newsfeedInterestCategoriesWithCompletion:
			^(NSArray *categories, NSArray *selectedIds, NSString *error){
		if (error){ [weakSelf toast:error]; return; }
		if (!categories.count){ [weakSelf toast:@"No categories."]; return; }
		NSMutableArray *titles = [NSMutableArray array];
		NSMutableSet *selected = [NSMutableSet setWithArray:selectedIds ?: @[]];
		for (NSDictionary *c in categories){
			NSNumber *cid = c[@"id"];
			BOOL on = cid && [selected containsObject:cid];
			[titles addObject:[NSString stringWithFormat:@"%@%@",
					c[@"name"] ?: @"Category", on ? @" ✓" : @""]];
		}
		[TGPresent showList:titles title:@"Interests" destructiveIndex:-1 from:weakSelf
					 onPick:^(NSInteger idx){
			if (idx < 0 || idx >= (NSInteger)categories.count) return;
			NSNumber *cid = categories[idx][@"id"];
			if (!cid) return;
			if ([selected containsObject:cid]) [selected removeObject:cid];
			else [selected addObject:cid];
			[[TGChatListStore shared] setNewsfeedInterestCategoryIds:selected.allObjects
														  completion:^(BOOL ok, NSString *err){
				[weakSelf toast:ok ? @"Updated." : (err ?: @"An error occurred.")];
			}];
		}];
	}];
}

@end
