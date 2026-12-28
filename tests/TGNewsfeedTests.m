// TGNewsfeedTests.m - the News pages' settings, requests and parsing.
//
// A free account gets 403 from every newsfeed request, so on the bench phone
// the feed itself is never seen: these shapes come from td_api.tl 1.8.73.
#import "TGTestRunner.h"
#import "TGClient.h"
#import "TGClientInternal.h"
#import "TGClientNotifications.h"
#import "TGChatListStore.h"
#import "TGNewsfeed.h"
#import "TGOptions.h"
#import "TGUpdateHandlers.h"

@interface TGNewsfeedTests : XCTestCase
@end

static NSDictionary *TGNFLast(NSString *type) {
	NSDictionary *found = nil;
	for (NSData *data in TGClient.shared.outbox){
		NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
		NSDictionary *request = [NSJSONSerialization JSONObjectWithData:
				[[json componentsSeparatedByString:@"\0"][0] dataUsingEncoding:NSUTF8StringEncoding]
				options:0 error:nil];
		if ([request[@"@type"] isEqualToString:type])
			found = request;
	}
	return found;
}

static void TGNFAnswer(NSString *type, NSDictionary *answer) {
	NSMutableDictionary *reply = [answer mutableCopy];
	reply[@"@extra"] = TGNFLast(type)[@"@extra"];
	[TGClient.shared handleUpdate:reply];
}

static NSDictionary *TGNFPost(int64_t chatId, int64_t messageId, NSString *text) {
	return @{@"@type" : @"message", @"id" : @(messageId), @"chat_id" : @(chatId), @"content" : @{
			@"@type" : @"messageText", @"text" : @{@"@type" : @"formattedText", @"text" : text}}};
}

static void TGNFOption(NSString *name, NSDictionary *value) {
	[TGClient.shared handleUpdate:@{@"@type" : @"updateOption", @"name" : name, @"value" : value}];
}

static NSDictionary *TGNFBool(BOOL value) {
	return @{@"@type" : @"optionValueBoolean", @"value" : @(value)};
}

static NSDictionary *TGNFRefusal(void) {
	return @{@"@type" : @"error", @"code" : @403, @"message" : @"PREMIUM_ACCOUNT_REQUIRED"};
}

static NSArray *TGNFSizes(NSArray *batches) {
	NSMutableArray *sizes = [NSMutableArray array];
	for (NSArray *batch in batches)
		[sizes addObject:@(batch.count)];
	return sizes;
}

@implementation TGNewsfeedTests

- (void)setUp {
	[super setUp];
	[TGClient.shared.outbox removeAllObjects];
	[TGClient.shared.pendingRequests removeAllObjects];
	TGClient.shared.newsfeedSettingsValue = nil;
}

- (void)tearDown {
	TGClient.shared.newsfeedSettingsValue = nil;
	[super tearDown];
}

- (void)sendSettings {
	[TGClient.shared handleUpdate:@{@"@type" : @"updateNewsfeedSettings", @"settings" : @{
		@"@type" : @"newsfeedSettings", @"exclude_archived_chats" : @YES,
		@"chat_folder_ids" : @[@2, @5], @"is_recommended_newsfeed_selected" : @YES,
		@"use_expanded_view" : @YES,
		@"recommended_newsfeed_translation_language_code" : @"uk",
		@"recommended_newsfeed_do_not_translate_language_codes" : @[@"en"]}}];
}

/// The update was only a signal to reload; its settings were dropped.
- (void)testSettingsUpdate_IsKeptAndPassedOn {
	__block NSDictionary *told = nil;
	id token = [[NSNotificationCenter defaultCenter] addObserverForName:TGNewsfeedChangedNotification
			object:nil queue:nil usingBlock:^(NSNotification *note){ told = note.userInfo; }];
	[self sendSettings];
	NSDictionary *settings = [[TGChatListStore shared] newsfeedSettings];
	XCTAssertEqualObjects(settings[@"excludeArchived"], @YES);
	XCTAssertEqualObjects(settings[@"folderIds"], (@[@2, @5]));
	XCTAssertEqualObjects(settings[@"forYou"], @YES);
	XCTAssertEqualObjects(settings[@"expanded"], @YES);
	XCTAssertEqualObjects(settings[@"translateTo"], @"uk");
	XCTAssertEqualObjects(settings[@"doNotTranslate"], @[@"en"]);
	XCTAssertEqualObjects(told[@"settings"], settings);

	// A read position is not a change of settings.
	[TGClient.shared handleUpdate:@{@"@type" : @"updateNewsfeedReadPosition",
			@"read_position" : @{@"@type" : @"newsfeedPosition", @"date" : @7}}];
	XCTAssertNil(told[@"settings"]);
	XCTAssertEqualObjects(told[@"readPosition"][@"date"], @7);
	XCTAssertEqualObjects([[TGChatListStore shared] newsfeedSettings], settings);
	[[NSNotificationCenter defaultCenter] removeObserver:token];
}

- (void)testSettingsRequests {
	TGChatListStore *store = [TGChatListStore shared];
	[self sendSettings];

	[store setNewsfeedFolderIds:@[@2] excludeArchived:NO completion:nil];
	NSDictionary *sources = TGNFLast(@"setNewsfeedSources");
	XCTAssertEqualObjects(sources[@"chat_folder_ids"], @[@2]);
	XCTAssertEqualObjects(sources[@"exclude_archived_chats"], @NO);

	[store setNewsfeedForYouSelected:NO completion:nil];
	XCTAssertEqualObjects(TGNFLast(@"setNewsfeedRecommendedTabSelected")[@"is_selected"], @NO);

	[store setNewsfeedExpanded:NO completion:nil];
	XCTAssertEqualObjects(TGNFLast(@"setNewsfeedExpandedView")[@"use_expanded_view"], @NO);

	[store setNewsfeedTranslateTo:@"de" doNotTranslate:@[@"en", @"ru"] completion:nil];
	NSDictionary *translation = TGNFLast(@"setRecommendedNewsfeedTranslationSettings");
	XCTAssertEqualObjects(translation[@"language_code"], @"de");
	XCTAssertEqualObjects(translation[@"do_not_translate_language_codes"], (@[@"en", @"ru"]));

	// Shown before the server answers.
	NSDictionary *now = store.newsfeedSettings;
	XCTAssertEqualObjects(now[@"folderIds"], @[@2]);
	XCTAssertEqualObjects(now[@"forYou"], @NO);
	XCTAssertEqualObjects(now[@"expanded"], @NO);
	XCTAssertEqualObjects(now[@"translateTo"], @"de");
}

- (void)testRefusedSetting_GoesBackAndLeavesTheOthers {
	TGChatListStore *store = [TGChatListStore shared];
	[self sendSettings];
	__block NSString *said = nil;
	[store setNewsfeedFolderIds:@[] excludeArchived:NO completion:^(BOOL ok, NSString *error){
		said = ok ? @"ok" : error;
	}];
	[store setNewsfeedExpanded:NO completion:nil];
	TGNFAnswer(@"setNewsfeedSources", TGNFRefusal());
	XCTAssertEqualObjects(said, @"PREMIUM_ACCOUNT_REQUIRED");
	XCTAssertEqualObjects(store.newsfeedSettings[@"folderIds"], (@[@2, @5]));
	XCTAssertEqualObjects(store.newsfeedSettings[@"excludeArchived"], @YES);
	XCTAssertEqualObjects(store.newsfeedSettings[@"expanded"], @NO);
}

/// The News page asks for its feed again on the second notice: on the first the
/// server still answers with the old folders.
- (void)testSavedSetting_IsToldTwice {
	[self sendSettings];
	NSMutableArray *pending = [NSMutableArray array];
	id token = [[NSNotificationCenter defaultCenter] addObserverForName:TGNewsfeedChangedNotification
			object:nil queue:nil usingBlock:^(NSNotification *note){
		[pending addObject:note.userInfo[@"pending"]];
	}];
	[[TGChatListStore shared] setNewsfeedFolderIds:@[@2] excludeArchived:NO completion:nil];
	XCTAssertEqualObjects(pending, @[@YES]);
	TGNFAnswer(@"setNewsfeedSources", @{@"@type" : @"ok"});
	XCTAssertEqualObjects(pending, (@[@YES, @NO]));
	XCTAssertEqualObjects([[TGChatListStore shared] newsfeedSettings][@"folderIds"], @[@2]);
	[[NSNotificationCenter defaultCenter] removeObserver:token];
}

- (void)testHiddenChats {
	TGChatListStore *store = [TGChatListStore shared];
	__block NSArray *ids = nil;
	__block NSString *next = nil;
	[store newsfeedHiddenChatsFromOffset:nil completion:^(NSArray *chatIds, NSString *offset, NSString *error){
		ids = chatIds;
		next = offset;
	}];
	NSDictionary *asked = TGNFLast(@"getNewsfeedHiddenChats");
	XCTAssertEqualObjects(asked[@"offset"], @"");
	XCTAssertEqualObjects(asked[@"query"], @"");
	XCTAssertTrue([asked[@"limit"] intValue] > 0 && [asked[@"limit"] intValue] <= 100);
	TGNFAnswer(@"getNewsfeedHiddenChats", @{@"@type" : @"newsfeedHiddenChats", @"total_count" : @3,
		@"next_offset" : @"more", @"chats" : @[
			@{@"@type" : @"newsfeedHiddenChat", @"chat_id" : @-1001, @"hide_date" : @9},
			@{@"@type" : @"newsfeedHiddenChat", @"chat_id" : @-1002, @"hide_date" : @8}]});
	XCTAssertEqualObjects(ids, (@[@-1001, @-1002]));
	XCTAssertEqualObjects(next, @"more");

	__block NSString *said = nil;
	[store setNewsfeedChat:-1001 hidden:YES completion:^(BOOL ok, NSString *error){ said = error; }];
	NSDictionary *hide = TGNFLast(@"setNewsfeedChatIsHidden");
	XCTAssertEqualObjects(hide[@"chat_id"], @-1001);
	XCTAssertEqualObjects(hide[@"is_hidden"], @YES);
	TGNFAnswer(@"setNewsfeedChatIsHidden", @{@"@type" : @"error", @"code" : @400,
			@"message" : @"HIDDEN_CHANNELS_LIMIT"});
	XCTAssertTrue([TGNewsfeedErrorText(said) hasPrefix:@"You've hidden the maximum number of channels."]);
	XCTAssertEqualObjects(TGNewsfeedErrorText(@"PREMIUM_ACCOUNT_REQUIRED"),
			@"This setting is available only to the subscribers of Telegram Premium.");
}

/// For You read `messages`, which newsfeedRecommendations does not have, so
/// the tab was empty for the accounts that do get a feed.
- (void)testRecommendations_AreReadFromItems {
	NSDictionary *photo = @{@"@type" : @"message", @"id" : @21, @"chat_id" : @-7,
			@"content" : @{@"@type" : @"messagePhoto", @"caption" : @{@"text" : @""}}};
	NSDictionary *captioned = @{@"@type" : @"message", @"id" : @22, @"chat_id" : @-7,
			@"content" : @{@"@type" : @"messagePhoto", @"caption" : @{@"text" : @"Album"}}};
	NSDictionary *answer = @{@"@type" : @"newsfeedRecommendations", @"recommendation_id" : @"1", @"items" : @[
		@{@"@type" : @"newsfeedItemMessage", @"message" : TGNFPost(-5, 11, @"One")},
		@{@"@type" : @"newsfeedItemInterestCategories"},
		@{@"@type" : @"newsfeedItemMessageAlbum", @"messages" : @[photo, captioned]},
		@{@"@type" : @"newsfeedItemMessageAlbum", @"messages" : @[photo]},
	]};
	__block NSArray *posts = nil;
	[[TGChatListStore shared] recommendedNewsfeedWithLimit:25 refresh:NO
			completion:^(NSArray *messages, NSString *error){ posts = messages; }];
	TGNFAnswer(@"getRecommendedNewsfeed", answer);
	XCTAssertEqualObjects([posts valueForKey:@"id"], (@[@11, @22, @21]));

	posts = nil;
	[[TGChatListStore shared] searchRecommendedNewsfeed:@"x" limit:25
			completion:^(NSArray *messages, NSString *error){ posts = messages; }];
	TGNFAnswer(@"searchRecommendedNewsfeed", answer);
	XCTAssertEqual(posts.count, (NSUInteger)3);
}

- (void)testRefusal_ReachesThePage {
	__block NSString *said = nil;
	__block NSArray *posts = @[];
	[[TGChatListStore shared] newsfeedFromPosition:nil fromReadPosition:NO offset:0 limit:30
			completion:^(NSArray *messages, NSString *error){ posts = messages; said = error; }];
	TGNFAnswer(@"getNewsfeed", TGNFRefusal());
	XCTAssertNil(posts);
	XCTAssertEqualObjects(said, @"PREMIUM_ACCOUNT_REQUIRED");
}

- (void)testTranslation_RequestAndAnswer {
	NSArray *posts = @[TGNFPost(-5, 11, @"One"), TGNFPost(-6, 11, @"Two"), TGNFPost(-5, 12, @"Three")];
	__block NSDictionary *texts = nil;
	[[TGChatListStore shared] translateNewsfeedMessages:posts to:@"uk"
			completion:^(NSDictionary *translated){ texts = translated; }];
	NSDictionary *asked = TGNFLast(@"translateNewsfeedMessages");
	XCTAssertEqualObjects(asked[@"to_language_code"], @"uk");
	XCTAssertEqual([asked[@"message_full_ids"] count], (NSUInteger)3);
	XCTAssertEqualObjects(asked[@"message_full_ids"][1][@"@type"], @"messageFullId");
	XCTAssertEqualObjects(asked[@"message_full_ids"][1][@"chat_id"], @-6);
	XCTAssertEqualObjects(asked[@"message_full_ids"][1][@"message_id"], @11);
	TGNFAnswer(@"translateNewsfeedMessages", @{@"@type" : @"formattedTexts", @"texts" : @[
		@{@"@type" : @"formattedText", @"text" : @"Один"},
		@{@"@type" : @"formattedText", @"text" : @""},
		@{@"@type" : @"formattedText", @"text" : @"Три"}]});
	// Two channels can use one message id, so the id alone would mix them up.
	XCTAssertEqualObjects(texts, (@{@"-5:11" : @"Один", @"-5:12" : @"Три"}));
}

#ifdef __APPLE__
// The language comes from CoreFoundation, which GNUstep does not have.
- (void)testTranslationBatches {
	NSString *english = @"The city council approved the new budget on Monday after a long debate.";
	NSString *russian = @"Городской совет утвердил новый бюджет в понедельник после долгих споров.";
	NSString *german = @"Der Stadtrat hat am Montag nach langer Debatte den neuen Haushalt beschlossen.";
	NSDictionary *settings = @{@"translateTo" : @"de", @"doNotTranslate" : @[@"ru"]};
	NSArray *posts = @[TGNFPost(-1, 1, english), TGNFPost(-1, 2, russian),
			TGNFPost(-1, 3, german), TGNFPost(-1, 4, @"")];
	NSArray *batches = TGNewsfeedTranslationBatches(posts, settings, nil);
	XCTAssertEqual(batches.count, (NSUInteger)1);
	XCTAssertEqualObjects([batches[0] valueForKey:@"id"], @[@1]);
	XCTAssertEqual(TGNewsfeedTranslationBatches(posts, settings,
			[NSSet setWithObject:@"-1:1"]).count, (NSUInteger)0);
	XCTAssertEqual(TGNewsfeedTranslationBatches(posts,
			@{@"translateTo" : @""}, nil).count, (NSUInteger)0);

	NSMutableArray *many = [NSMutableArray array];
	for (int i = 1; i <= 45; i++)
		[many addObject:TGNFPost(-1, i, english)];
	batches = TGNewsfeedTranslationBatches(many, settings, nil);
	XCTAssertEqualObjects(TGNFSizes(batches), (@[@20, @20, @5]));

	// 32000 characters is the other limit: three posts of 12000 need two requests.
	NSString *tall = [@"" stringByPaddingToLength:12000 withString:english startingAtIndex:0];
	batches = TGNewsfeedTranslationBatches(@[TGNFPost(-1, 1, tall), TGNFPost(-1, 2, tall),
			TGNFPost(-1, 3, tall)], settings, nil);
	XCTAssertEqualObjects(TGNFSizes(batches), (@[@2, @1]));
}
#endif

- (void)testSourceFolders_OnlyThoseWithChannels {
	NSArray *folders = @[@{@"id" : @2, @"title" : @"News"}, @{@"id" : @3, @"title" : @"Family"},
			@{@"id" : @4, @"title" : @"Old"}];
	NSArray *chats = @[@{@"id" : @-1, @"isChannel" : @YES, @"folderIds" : @[@2]},
			@{@"id" : @-2, @"isChannel" : @YES, @"folderIds" : @[@2]},
			@{@"id" : @7, @"isChannel" : @NO, @"folderIds" : @[@3]}];
	NSArray *rows = TGNewsfeedSourceFolders(folders, chats, @[@4]);
	XCTAssertEqualObjects([rows valueForKey:@"id"], (@[@2, @4]));
	XCTAssertEqualObjects([rows valueForKey:@"count"], (@[@2, @0]));
}

// Official shows News to a free account only while the server asks for no Premium.
- (void)testOffered_NotToAFreeAccountWhenPremiumIsNeeded {
	TGOptionReset();
	XCTAssertFalse(TGNewsfeedIsOffered());

	// The options come one by one. A tab that shows after the first and goes
	// after the second would blink at every launch.
	TGNFOption(@"is_newsfeed_available", TGNFBool(YES));
	XCTAssertFalse(TGNewsfeedIsOffered());
	TGNFOption(@"need_premium_for_newsfeed", TGNFBool(YES));
	XCTAssertFalse(TGNewsfeedIsOffered());

	TGNFOption(@"is_premium", TGNFBool(YES));
	XCTAssertTrue(TGNewsfeedIsOffered());
	TGNFOption(@"is_premium", @{@"@type" : @"optionValueEmpty"});
	XCTAssertFalse(TGNewsfeedIsOffered());

	TGNFOption(@"need_premium_for_newsfeed", TGNFBool(NO));
	XCTAssertTrue(TGNewsfeedIsOffered());
	TGNFOption(@"is_newsfeed_available", TGNFBool(NO));
	XCTAssertFalse(TGNewsfeedIsOffered());
	TGOptionReset();
}

- (void)testOffered_OnlyAChangeIsAnnounced {
	TGOptionReset();
	__block int posted = 0;
	id token = [[NSNotificationCenter defaultCenter]
			addObserverForName:TGNewsfeedOfferedChangedNotification object:nil queue:nil
					usingBlock:^(NSNotification *note){ posted++; }];
	for (NSString *name in @[@"is_newsfeed_available", @"need_premium_for_newsfeed"])
		TGNFOption(name, TGNFBool(YES));
	XCTAssertEqual(posted, 0);
	TGNFOption(@"is_premium", TGNFBool(YES));
	TGNFOption(@"is_premium", TGNFBool(YES));
	XCTAssertEqual(posted, 1);

	// The same over the bridge, which is how the app gets its options.
	TGNative_updateOption option = {0};
	option.name = "is_premium";
	option.value.type_id = TG_TYPE_optionValueBoolean;
	[[TGUpdateHandlers shared] handleNativeEvent:TG_TYPE_updateOption requestId:0 data:&option];
	XCTAssertFalse(TGNewsfeedIsOffered());
	XCTAssertEqual(posted, 2);
	[[NSNotificationCenter defaultCenter] removeObserver:token];
	TGOptionReset();
}

@end
