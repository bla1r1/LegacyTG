//
// TGNewsfeedViewController.m - channel newsfeed, recommendations, interests, and sponsored posts.
//
#import "TGNewsfeedViewController.h"
#import "TGChatListStore.h"
#import "TGChatViewController.h"
#import "TGAlertSheet.h"
#import "TGPresent.h"

@interface TGNewsfeedViewController ()
@property (nonatomic, strong) NSArray *feedMessages;
@property (nonatomic, strong) NSArray *recommendedMessages;
@property (nonatomic, strong) NSArray *sponsoredMessages;
@end

@implementation TGNewsfeedViewController

- (void)viewDidLoad {
	self.title = @"Newsfeed";
	[super viewDidLoad];
	self.pageKind = TGPageKindList;
	[self rebuild];
	[self loadFeed];
}

- (void)loadFeed {
	__weak typeof(self) weakSelf = self;
	[[TGChatListStore shared] newsfeedForFolder:0 fromPosition:nil fromReadPosition:NO
										 offset:0 limit:30
									 completion:^(NSArray *messages, NSString *error){
		if (error){ [weakSelf toast:error]; return; }
		weakSelf.feedMessages = messages ?: @[];
		[weakSelf rebuild];
	}];
	[[TGChatListStore shared] newsfeedSponsoredMessagesForRecommendations:NO
															   completion:^(NSArray *messages, NSString *error){
		if (!error && messages.count){
			weakSelf.sponsoredMessages = messages;
			for (NSDictionary *m in messages){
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
		return text.length > 80 ? [[text substringToIndex:80] stringByAppendingString:@"..."] : text;
	return content[@"@type"] ?: @"Message";
}

- (void)rebuild {
	__weak typeof(self) weakSelf = self;
	NSMutableArray *sections = [NSMutableArray array];

	NSMutableArray *actions = [NSMutableArray array];
	[actions addObject:TGFeatureOpenRow(@"Recommended", nil, ^{ [weakSelf loadRecommended:NO]; })];
	[actions addObject:TGFeatureOpenRow(@"Search Recommended", nil, ^{ [weakSelf askSearchRecommended]; })];
	[actions addObject:TGFeatureOpenRow(@"Interest Categories", nil, ^{ [weakSelf showInterestCategories]; })];
	[sections addObject:TGFeatureSection(@"Explore", nil, actions)];

	NSMutableArray *feedRows = [NSMutableArray array];
	for (NSDictionary *msg in (self.feedMessages ?: @[])){
		int64_t chatId = [msg[@"chat_id"] longLongValue];
		int64_t msgId = [msg[@"id"] longLongValue];
		int32_t date = [msg[@"date"] intValue];
		NSString *title = [[TGChatListStore shared] titleForChat:chatId] ?: [NSString stringWithFormat:@"Chat %lld", (long long)chatId];
		NSString *detail = [self summaryForMessage:msg];
		[feedRows addObject:TGFeatureOpenRow(title, detail, ^{
			NSDictionary *pos = @{@"@type" : @"newsfeedPosition", @"date" : @(date),
								  @"chat_id" : @(chatId), @"message_id" : @(msgId)};
			[[TGChatListStore shared] readNewsfeedForFolder:0 position:pos completion:nil];
			[[TGChatListStore shared] sendNewsfeedEvent:@"newsfeedActionOpenMessage"
												 chatId:chatId messageId:msgId durationMs:0 completion:nil];
			TGChatViewController *chat = [[TGChatViewController alloc] init];
			chat.chatId = chatId;
			chat.chatTitle = title;
			chat.isGroup = YES;
			chat.hidesBottomBarWhenPushed = YES;
			[weakSelf.navigationController pushViewController:chat animated:YES];
		})];
	}
	if (!feedRows.count)
		[feedRows addObject:TGFeatureRow(@"No Posts", nil, nil)];
	[sections addObject:TGFeatureSection(@"Channels", nil, feedRows)];

	if (self.recommendedMessages.count){
		NSMutableArray *recRows = [NSMutableArray array];
		for (NSDictionary *msg in self.recommendedMessages){
			int64_t chatId = [msg[@"chat_id"] longLongValue];
			int64_t msgId = [msg[@"id"] longLongValue];
			NSString *title = [[TGChatListStore shared] titleForChat:chatId] ?: [NSString stringWithFormat:@"Channel %lld", (long long)chatId];
			[recRows addObject:TGFeatureRow(title, [self summaryForMessage:msg], ^{
				[TGAlertSheet showChoices:@[@"More Like This", @"Less Like This", @"Open Channel"]
									title:title message:nil destructiveIndex:-1 inView:weakSelf.view
								 onChoice:^(NSInteger idx){
					if (idx == 0 || idx == 1){
						[[TGChatListStore shared] setNewsfeedMessageInterest:(idx == 0)
																	  chatId:chatId messageId:msgId
																  completion:^(BOOL ok, NSString *err){
							[weakSelf toast:ok ? @"Saved." : (err ?: @"An error occurred.")];
						}];
					} else {
						TGChatViewController *chat = [[TGChatViewController alloc] init];
						chat.chatId = chatId;
						chat.chatTitle = title;
						chat.isGroup = YES;
						chat.hidesBottomBarWhenPushed = YES;
						[weakSelf.navigationController pushViewController:chat animated:YES];
					}
				}];
			})];
		}
		[sections addObject:TGFeatureSection(@"Recommended", nil, recRows)];
	}

	if (self.sponsoredMessages.count){
		NSMutableArray *sponRows = [NSMutableArray array];
		for (NSDictionary *s in self.sponsoredMessages){
			int64_t mid = [s[@"message_id"] longLongValue];
			NSString *title = s[@"title"] ?: @"Sponsored";
			[sponRows addObject:TGFeatureRow(title, nil, ^{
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
			})];
		}
		[sections addObject:TGFeatureSection(@"Sponsored", nil, sponRows)];
	}

	self.sections = sections;
	[self reloadRows];
}

- (void)loadRecommended:(BOOL)refresh {
	__weak typeof(self) weakSelf = self;
	[[TGChatListStore shared] recommendedNewsfeedWithLimit:25 refresh:refresh
												completion:^(NSArray *messages, NSString *error){
		if (error){ [weakSelf toast:error]; return; }
		weakSelf.recommendedMessages = messages ?: @[];
		[weakSelf rebuild];
	}];
}

- (void)askSearchRecommended {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showInput:@"Search Recommended" message:nil placeholder:@"Query"
					   text:nil action:@"Search" inView:self.view onSubmit:^(NSString *q){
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
