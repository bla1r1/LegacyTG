// TGClientMessagesFunctionsTests.m — the message functions the second wave
// of screens ask for: what a t.me message link resolves to, whether a
// compose with a user can go through at all, the drafts broom, the global
// auto-delete timer, and the two supergroup switches the group menu grew.
//
// Requests sit in the outbox where their shape can be asserted, answers
// come back through handleUpdate the way the receive loop delivers them.
#import "TGTestRunner.h"
#import "TGTransport.h"
#import "TGMessageStore.h"
#import "TGSendStore.h"
#import "TGClient.h"
#import "TGClientInternal.h"
#import "TGBase64.h"
#import "TGSettingsStore.h"
#import "TGStoreTestSupport.h"
#import "TGGroupStore.h"
#import "TGProfileStore.h"

@interface TGClientMessagesFunctionsTests : XCTestCase @end

static TGClient *M(void) {
	TGClient *c = TGClient.shared;
	[c.outbox removeAllObjects];
	[c.pendingRequests removeAllObjects];
	c.me = @{@"id" : @(1001)};
	// A loaded chat row, for the cached-supergroup-id branch.
	[c.chatsById removeAllObjects];
	c.chatsById[@(77)] = [@{@"id" : @(77), @"title" : @"Legacy Club",
							@"supergroupId" : @(9001)} mutableCopy];
	// A fresh chat each test; one prior instance would answer the wrong test.
	c.chats = @[];
	return c;
}

static NSDictionary *decodeM(NSData *d) {
	NSString *json = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
	NSString *trimmed = [json componentsSeparatedByString:@"\0"][0];
	return [NSJSONSerialization JSONObjectWithData:
			[trimmed dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
}

static NSDictionary *lastM(TGClient *c, NSString *type) {
	NSDictionary *found = nil;
	for (NSData *d in c.outbox)
		if ([decodeM(d)[@"@type"] isEqualToString:type])
			found = decodeM(d);
	return found;
}

static NSUInteger countM(TGClient *c, NSString *type) {
	NSUInteger n = 0;
	for (NSData *d in c.outbox)
		if ([decodeM(d)[@"@type"] isEqualToString:type])
			n++;
	return n;
}

static void answerM(TGClient *c, NSDictionary *answer) {
	NSDictionary *sent = nil;
	for (NSData *d in c.outbox)
		if (decodeM(d)[@"@extra"])
			sent = decodeM(d);
	if (!sent)
		return;
	NSMutableDictionary *reply = [answer mutableCopy];
	reply[@"@extra"] = sent[@"@extra"];
	[c handleUpdate:reply];
}

/// A literal inside a test file is the compiler's NSConstantDictionary,
/// whose subscripts answer nil one level down. Real answers from TDLib are
/// parsed dictionaries, so the wire shape is what the app sees; the helper
/// is the same round trip.
static NSDictionary *plain(NSDictionary *d) {
	return [NSJSONSerialization JSONObjectWithData:
			[NSJSONSerialization dataWithJSONObject:d options:0 error:nil]
			options:0 error:nil];
}

static const char *ctFakeTdExecError(void *client, const char *request) {
	return "{\"@type\":\"error\",\"code\":400,\"message\":\"PARSE_ERROR\"}";
}

static const char *ctFakeTdExecMarkdown(void *client, const char *request) {
	return "{\"@type\":\"formattedText\",\"text\":\"bold text\",\"entities\":[{\"@type\":\"textEntity\",\"offset\":0,\"length\":4,\"type\":{\"@type\":\"textEntityTypeBold\"}}]}";
}

@implementation TGClientMessagesFunctionsTests

// ─── message links ───────────────────────────────────────────────────────────

- (void)testMessageLinkInfo_NamesTheChatAndTheMessage {
	TGClient *c = M();
	__block int64_t chatId = 0, messageId = 0;
	[[TGMessageStore shared] messageLinkInfo:@"https://t.me/duplex/42"
							completion:^(int64_t aChat, int64_t aMessage, int32_t aTime){
		chatId = aChat; messageId = aMessage;
	}];

	NSDictionary *r = lastM(c, @"getMessageLinkInfo");
	XCTAssertEqualObjects(r[@"url"], @"https://t.me/duplex/42");

	// int53 arrives as a string; a naïve integerValue on a number would
	// break the day TDLib stops stringifying it - both shapes answer this.
	answerM(c, @{@"@type" : @"messageLinkInfo",
				 @"chat_id" : @"77123",
				 @"message" : @{@"@type" : @"message", @"id" : @(456)}});
	XCTAssertEqual(chatId, 77123LL);
	XCTAssertEqual(messageId, 456LL);
}

- (void)testMessageLinkInfo_ARefusalIsAZeroChat {
	TGClient *c = M();
	__block int64_t chatId = -1, messageId = -1;
	[[TGMessageStore shared] messageLinkInfo:@"https://t.me/gone/1"
							completion:^(int64_t aChat, int64_t aMessage, int32_t aTime){
		chatId = aChat; messageId = aMessage;
	}];
	answerM(c, @{@"@type" : @"error", @"code" : @(400),
				 @"message" : @"MESSAGE_LINK_NOT_FOUND"});
	XCTAssertEqual(chatId, 0LL);
	XCTAssertEqual(messageId, 0LL);
}

- (void)testMessageLinkInfo_AnEmptyLinkSkipsTheRoundTrip {
	TGClient *c = M();
	__block int64_t chatId = -1;
	[[TGMessageStore shared] messageLinkInfo:@"" completion:^(int64_t aChat, int64_t aMessage, int32_t aTime){ chatId = aChat; }];
	XCTAssertEqual(chatId, 0LL);
	XCTAssertNil(lastM(c, @"getMessageLinkInfo"));
}

// ─── can send ────────────────────────────────────────────────────────────────

- (void)testCanSendMessageToUser_AllFourAnswersGetWords {
	TGClient *c = M();
	__block NSString *got = nil;

	[[TGProfileStore shared] canSendMessageToUser:5 completion:^(NSString *r){ got = r; }];
	XCTAssertEqualObjects(lastM(c, @"canSendMessageToUser")[@"user_id"], @(5));
	answerM(c, @{@"@type" : @"canSendMessageToUserResultOk"});
	XCTAssertEqualObjects(got, @"ok");

	[c.outbox removeAllObjects];
	got = nil;
	[[TGProfileStore shared] canSendMessageToUser:5 completion:^(NSString *r){ got = r; }];
	answerM(c, @{@"@type" : @"canSendMessageToUserResultUserHasPaidMessages",
				 @"outgoing_paid_message_star_count" : @(25)});
	// Paying is not free, but it is a go - the caller names the price.
	XCTAssertEqualObjects(got, @"paidMessages");

	[c.outbox removeAllObjects];
	got = nil;
	[[TGProfileStore shared] canSendMessageToUser:5 completion:^(NSString *r){ got = r; }];
	answerM(c, @{@"@type" : @"canSendMessageToUserResultUserRestrictsNewChats"});
	XCTAssertEqualObjects(got, @"userRestrictsNewChats");

	[c.outbox removeAllObjects];
	got = nil;
	[[TGProfileStore shared] canSendMessageToUser:5 completion:^(NSString *r){ got = r; }];
	answerM(c, @{@"@type" : @"canSendMessageToUserResultUserIsDeleted"});
	XCTAssertEqualObjects(got, @"userDeleted");

	// A zero user asks nothing and answers the refuse word.
	[c.outbox removeAllObjects];
	got = nil;
	[[TGProfileStore shared] canSendMessageToUser:0 completion:^(NSString *r){ got = r; }];
	XCTAssertEqualObjects(got, @"userDeleted");
	XCTAssertNil(lastM(c, @"canSendMessageToUser"));
}

// ─── drafts and the default timer ────────────────────────────────────────────

- (void)testClearAllDraftMessages_SendsAndNeedsNoExtra {
	TGClient *c = M();
	[[TGSettingsStore shared] clearAllDraftMessages];
	NSDictionary *r = lastM(c, @"clearAllDraftMessages");
	XCTAssertNotNil(r);
	// No completion was handed in, so no @extra rides along: one-shot.
	XCTAssertNil(r[@"@extra"]);
}

- (void)testDefaultAutoDelete_OffAndWeekReadBack {
	TGClient *c = M();
	__block NSInteger got = -99;
	[[TGSettingsStore shared] defaultMessageAutoDeleteTimeWithCompletion:^(NSInteger seconds){
		got = seconds;
	}];
	answerM(c, @{@"@type" : @"messageAutoDeleteTime", @"time" : @(604800)});
	XCTAssertEqual(got, 604800);

	[c.outbox removeAllObjects];
	[[TGSettingsStore shared] setDefaultMessageAutoDeleteTime:0];
	NSDictionary *r = lastM(c, @"setDefaultMessageAutoDeleteTime");
	// Zero is the answer for "off": the timer lives until set again.
	XCTAssertEqual([r[@"auto_delete_seconds"] integerValue], 0);
}

// ─── the three supergroup switches ───────────────────────────────────────────

- (void)testSupergroupFlags_TheRecordCarriesBothSwitches {
	TGClient *c = M();
	__block BOOL sign = NO, join = NO, all = NO, ok = NO;
	[[TGGroupStore shared] supergroupFlagsForChat:77 completion:^(BOOL s, BOOL j, BOOL a, BOOL o){
		sign = s; join = j; all = a; ok = o;
	}];
	NSDictionary *chat = lastM(c, @"getChat");
	XCTAssertEqual([chat[@"chat_id"] longLongValue], 77LL);
	answerM(c, @{@"@type" : @"chat",
				 @"type" : @{@"@type" : @"chatTypeSupergroup", @"supergroup_id" : @"9001"}});
	NSDictionary *group = lastM(c, @"getSupergroup");
	XCTAssertEqualObjects(group[@"supergroup_id"], @(9001));
	answerM(c, @{@"@type" : @"supergroup",
				 @"sign_messages" : @YES, @"join_to_send_messages" : @NO});
	NSDictionary *full = lastM(c, @"getSupergroupFullInfo");
	XCTAssertEqualObjects(full[@"supergroup_id"], @(9001));
	answerM(c, @{@"@type" : @"supergroupFullInfo",
				 @"is_all_history_available" : @YES});
	XCTAssertTrue(ok);
	XCTAssertTrue(sign);
	XCTAssertFalse(join);
	XCTAssertTrue(all);
}

- (void)testSupergroupFlags_ABasicGroupIsNotASupergroup {
	TGClient *c = M();
	[c.chatsById removeObjectForKey:@(77)];
	__block BOOL ok = YES;
	[[TGGroupStore shared] supergroupFlagsForChat:77 completion:^(BOOL s, BOOL j, BOOL a, BOOL o){ ok = o; }];
	answerM(c, @{@"@type" : @"chat",
				 @"type" : @{@"@type" : @"chatTypeBasicGroup", @"basic_group_id" : @"17"}});
	XCTAssertFalse(ok);
	// No toggle was named for a chat that has no such switch.
	XCTAssertNil(lastM(c, @"getSupergroupFullInfo"));
}

- (void)testAllHistory_TheToggleNamesTheSupergroupAndTheFlag {
	TGClient *c = M();
	[[TGGroupStore shared] setSupergroupAllHistoryAvailable:77 on:NO completion:nil];
	answerM(c, @{@"@type" : @"chat",
				 @"type" : @{@"@type" : @"chatTypeSupergroup", @"supergroup_id" : @"9001"}});
	NSDictionary *r = lastM(c, @"toggleSupergroupIsAllHistoryAvailable");
	XCTAssertEqualObjects(r[@"supergroup_id"], @(9001));
	XCTAssertFalse([r[@"is_all_history_available"] boolValue]);
}

- (void)testSignMessages_TheToggleNamesTheSupergroupAndKeepsSenderLine {
	TGClient *c = M();
	[[TGGroupStore shared] setChatSignMessages:77 on:YES completion:nil];

	// The chat id alone is not the toggle's key: getChat resolves the
	// supergroup first, and the toggle names the supergroup.
	NSDictionary *chat = lastM(c, @"getChat");
	XCTAssertNotNil(chat);
	answerM(c, @{@"@type" : @"chat",
				 @"type" : @{@"@type" : @"chatTypeSupergroup", @"supergroup_id" : @"9001"}});
	NSDictionary *group = lastM(c, @"getSupergroup");
	XCTAssertEqualObjects(group[@"supergroup_id"], @(9001));
	answerM(c, @{@"@type" : @"supergroup",
				 @"sign_messages" : @NO, @"show_message_sender" : @YES});
	NSDictionary *r = lastM(c, @"toggleSupergroupSignMessages");
	XCTAssertEqualObjects(r[@"supergroup_id"], @(9001));
	XCTAssertTrue([r[@"sign_messages"] boolValue]);
	// The required second field is the supergroup's current value, not a
	// default that would switch author profiles off.
	XCTAssertTrue([r[@"show_message_sender"] boolValue]);
}

- (void)testJoinToSend_CachedRowKeyServesWhenTheTypeIsGone {
	TGClient *c = M();
	[[TGGroupStore shared] setChatJoinToSendMessages:77 on:YES completion:nil];
	// The chat is a basic group on TDLib's side, but the list's row knows it
	// became a supergroup moments ago: the cached key is the toggle's key.
	answerM(c, @{@"@type" : @"chat",
				 @"type" : @{@"@type" : @"chatTypeBasicGroup", @"basic_group_id" : @"17"}});
	NSDictionary *r = lastM(c, @"toggleSupergroupJoinToSendMessages");
	XCTAssertEqualObjects(r[@"supergroup_id"], @(9001));
	XCTAssertTrue([r[@"join_to_send_messages"] boolValue]);
	XCTAssertNil(r[@"join_to_send"]);
}

- (void)testSignMessages_RefusalsSaidNotPassedThrough {
	TGClient *c = M();
	__block BOOL ok = YES;
	[[TGGroupStore shared] setChatSignMessages:77 on:YES completion:^(BOOL done){ ok = done; }];
	answerM(c, @{@"@type" : @"chat",
				 @"type" : @{@"@type" : @"chatTypeSupergroup", @"supergroup_id" : @"9001"}});
	answerM(c, @{@"@type" : @"supergroup", @"sign_messages" : @NO,
				 @"show_message_sender" : @NO});
	answerM(c, @{@"@type" : @"error", @"code" : @(400),
				 @"message" : @"PREMIUM_ACCOUNTS_REQUIRED"});
	XCTAssertFalse(ok);
}

// ─── parts two to six: links, moderation, saved topics, welcome ───────────

- (void)testCalendarJump_AnswersTheMessageAndTheTotal {
	TGClient *c = M();
	__block int64_t landId = 0;
	__block NSInteger total = 0;
	[c calendarJumpForChat:31 endDate:1700000000
			completion:^(int64_t id2, NSInteger count){
		landId = id2; total = count;
	}];
	NSDictionary *r = lastM(c, @"getChatMessageCalendar");
	XCTAssertEqual([r[@"chat_id"] longLongValue], 31LL);
	// A plain chat sends no topic: td_api.tl has no "main" topic type, and the
	// server refused the request while one was sent (B26).
	XCTAssertNil(r[@"topic_id"]);
	// int53 arrives as a string; both spellings stand for the same answer.
	NSDictionary *answer = @{@"@type" : @"messageCalendar",
							 @"last_message_id" : @"5551",
							 @"total_count" : @(120),
							 @"messages" : @[@{@"@type" : @"message",
											   @"id" : @(5551)}]};
	NSDictionary *sent = nil;
	for (NSData *data in c.outbox)
		if (decodeM(data)[@"@extra"])
			sent = decodeM(data);
	NSMutableDictionary *reply = [answer mutableCopy];
	reply[@"@extra"] = sent[@"@extra"];
	[c handleUpdate:reply];
	XCTAssertEqual(landId, 5551LL);
	XCTAssertEqual(total, 120);
}

static NSDictionary *altV(int side, NSString *codec, int fileId) {
	return @{@"width" : @(side), @"height" : @(side / 2), @"codec" : codec,
			 @"video" : @{@"id" : @(fileId)}};
}

- (void)testPlayableVideo_TooBigForTheDecoderTakesTheLargestCopyThatFits {
	NSDictionary *video = @{@"width" : @(1920), @"height" : @(1080), @"video" : @{@"id" : @(1)}};
	NSArray *copies = @[altV(1920, @"h264", 2), altV(1280, @"h265", 3),
						altV(1280, @"h264", 4), altV(640, @"h264", 5)];
	NSNumber *fallback = nil;
	// The A4 stops at 720p; a 1080p original played a black screen (B29).
	XCTAssertEqualObjects(TGPlayableVideoFileId(video, copies, 1280, &fallback), @(4));
	XCTAssertEqualObjects(fallback, @(5));
}

- (void)testPlayableVideo_ASquareIsMeasuredOnItsShortSideToo {
	// Telegram's own clips: 1080x1080, with a 480x480 copy. Downloading the
	// original cost 3.9 MB only to be refused on an A4.
	NSDictionary *video = @{@"width" : @(1080), @"height" : @(1080), @"video" : @{@"id" : @(1)}};
	NSDictionary *copy = @{@"width" : @(480), @"height" : @(480), @"codec" : @"h264",
						   @"video" : @{@"id" : @(2)}};
	XCTAssertEqualObjects(TGPlayableVideoFileId(video, @[copy], 1280, nil), @(2));
	XCTAssertEqualObjects(TGPlayableVideoFileId(video, @[copy], 1920, nil), @(1));
}

- (void)testPlayableVideo_AnOriginalThatFitsIsKeptWithACopyInReserve {
	NSDictionary *video = @{@"width" : @(1280), @"height" : @(720), @"video" : @{@"id" : @(1)}};
	NSNumber *fallback = nil;
	XCTAssertEqualObjects(TGPlayableVideoFileId(video, @[altV(640, @"h264", 5)], 1280, &fallback), @(1));
	XCTAssertEqualObjects(fallback, @(5));
}

- (void)testPlayableVideo_NoUsableCopyMeansTheOriginal {
	NSDictionary *video = @{@"width" : @(3840), @"height" : @(2160), @"video" : @{@"id" : @(1)}};
	NSNumber *fallback = nil;
	XCTAssertEqualObjects(TGPlayableVideoFileId(video, @[altV(640, @"av1", 5)], 1280, &fallback), @(1));
	XCTAssertNil(fallback);
	XCTAssertEqualObjects(TGPlayableVideoFileId(video, nil, 1280, &fallback), @(1));
}

- (void)testPlayableVideoVintage_TakesTheCopyInside720OnItsLongSide {
	NSDictionary *video = @{@"width" : @(1280), @"height" : @(720), @"video" : @{@"id" : @(1)}};
	NSArray *copies = @[altV(1280, @"h264", 2), altV(640, @"h264", 3)];
	NSNumber *fallback = nil;
	int width = 0, height = 0;
	// 1280x720 is 720p in 16:9 terms, but the software decoder is measured
	// on the long side and a 640x360 copy is the one it can keep up with.
	XCTAssertEqualObjects(TGPlayableVideoFileIdVintage(video, copies, &fallback,
													   &width, &height), @(3));
	XCTAssertNil(fallback);
	XCTAssertEqual(width, 640);
	XCTAssertEqual(height, 320);
}

- (void)testPlayableVideoVintage_ASquare480CopySurvivesTheLongSideRule {
	NSDictionary *video = @{@"width" : @(1080), @"height" : @(1080), @"video" : @{@"id" : @(1)}};
	NSDictionary *copy = @{@"width" : @(480), @"height" : @(480), @"codec" : @"h264",
						   @"video" : @{@"id" : @(2)}};
	NSNumber *fallback = nil;
	int width = 0, height = 0;
	// The old 16:9 short-side rule would throw this copy away at a 720 limit.
	XCTAssertEqualObjects(TGPlayableVideoFileIdVintage(video, @[copy], &fallback,
													   &width, &height), @(2));
	XCTAssertNil(fallback);
	XCTAssertEqual(width, 480);
	XCTAssertEqual(height, 480);
	XCTAssertEqualObjects(TGPlayableVideoFileIdVintage(
			@{@"width" : @(640), @"height" : @(360), @"video" : @{@"id" : @(1)}},
			nil, nil, NULL, NULL), @(1));
}

- (void)testPlayableVideo_TheOnlyCopyIsNotItsOwnFallback {
	NSDictionary *video = @{@"width" : @(1920), @"height" : @(1080), @"video" : @{@"id" : @(1)}};
	NSNumber *fallback = nil;
	XCTAssertEqualObjects(TGPlayableVideoFileId(video, @[altV(640, @"h264", 5)], 1280, &fallback), @(5));
	XCTAssertNil(fallback);
}

- (void)testHistoryAroundMessage_PutsTheTargetInsideThePage {
	TGClient *c = M();
	__block NSArray *got = nil;
	[[TGMessageStore shared] historyForChat:32 thread:0 aroundMessageId:500 limit:40 completion:^(NSArray *rows){ got = rows; }];
	NSDictionary *r = lastM(c, @"getChatHistory");
	XCTAssertEqual([r[@"from_message_id"] longLongValue], 500LL);
	// Offset 0 would leave message 500 out of its own page (B28).
	XCTAssertEqual([r[@"offset"] integerValue], -20);
	XCTAssertEqual([r[@"limit"] integerValue], 40);
	answerM(c, @{@"@type" : @"messages", @"messages" : @[
		@{@"@type" : @"message", @"id" : @(501), @"content" : @{@"@type" : @"messageText"}},
		@{@"@type" : @"message", @"id" : @(500), @"content" : @{@"@type" : @"messageText"}}]});
	XCTAssertEqual([got.firstObject[@"id"] longLongValue], 500LL, @"oldest first");
	XCTAssertEqual([got.lastObject[@"id"] longLongValue], 501LL);
}

/// A chat whose last message is known is read from it: from 0 TDLib answers
/// a chat it has not loaded with one message, and the page came a call later.
- (void)testHistory_StartsFromTheKnownLastMessage {
	TGClient *c = M();
	c.chatsById[@(33)] = [@{@"lastId" : @(900)} mutableCopy];
	__block NSArray *got = nil;
	[[TGMessageStore shared] historyForChat:33 thread:0 limit:2 completion:^(NSArray *rows){ got = rows; }];
	NSDictionary *r = lastM(c, @"getChatHistory");
	XCTAssertEqual([r[@"from_message_id"] longLongValue], 900LL);
	XCTAssertEqual([r[@"offset"] integerValue], -1, @"offset 0 would leave the last message out");
	answerM(c, @{@"@type" : @"messages", @"messages" : @[
		@{@"@type" : @"message", @"id" : @(900), @"content" : @{@"@type" : @"messageText"}}]});
	// One short of the limit: the walk goes on backwards from the oldest.
	NSDictionary *next = lastM(c, @"getChatHistory");
	XCTAssertEqual([next[@"from_message_id"] longLongValue], 900LL);
	XCTAssertEqual([next[@"offset"] integerValue], 0);
	answerM(c, @{@"@type" : @"messages", @"messages" : @[
		@{@"@type" : @"message", @"id" : @(899), @"content" : @{@"@type" : @"messageText"}}]});
	XCTAssertEqual(got.count, (NSUInteger)2);
	XCTAssertEqual([got.lastObject[@"id"] longLongValue], 900LL, @"oldest first");
	[c.chatsById removeObjectForKey:@(33)];
}

- (void)testMessageCount_TopicOrWholeChat {
	TGClient *c = M();
	__block NSInteger count = -1;
	[[TGMessageStore shared] messageCountInChat:32 thread:77 completion:^(NSInteger got){ count = got; }];
	NSDictionary *r = lastM(c, @"getChatMessageCount");
	// The thread selects the topic it counts; zero means the whole chat.
	XCTAssertEqualObjects(r[@"topic_id"][@"@type"], @"messageTopicThread");
	XCTAssertTrue([r[@"topic_id"][@"message_thread_id"] longLongValue] == 77LL);
	answerM(c, @{@"@type" : @"count", @"count" : @(42)});
	XCTAssertEqual(count, 42);
}

- (void)testViewersAndReadDate_NamesWhoAndWhyNot {
	TGClient *c = M();
	__block NSArray *viewers = nil;
	[[TGMessageStore shared] viewersOfMessage:100 inChat:33 completion:^(NSArray *list){ viewers = list; }];
	answerM(c, @{@"@type" : @"messageViewers",
				 @"viewers" : @[@{@"@type" : @"messageViewer",
								  @"user_id" : @55,
								  @"view_date" : @(1700000000)}]});
	XCTAssertEqual(viewers.count, (NSUInteger)1);

	[c.outbox removeAllObjects];
	__block NSTimeInterval date = -1;
	__block NSString *reason = nil;
	[[TGMessageStore shared] readDateOfMessage:100 inChat:33 completion:^(NSTimeInterval got, NSString *why){
		date = got; reason = why;
	}];
	answerM(c, @{@"@type" : @"messageReadDateUserPrivacyRestricted"});
	XCTAssertEqual(date, 0);
	XCTAssertEqualObjects(reason, @"They hide their read receipts");
}

- (void)testAddedReactions_AndAnAdminUndo {
	TGClient *c = M();
	__block NSArray *rows = nil;
	[c addedReactionsOfMessage:100 inChat:33 emoji:@"🔥" offset:nil
					   completion:^(NSArray *got, NSString *next){
		rows = got;
	}];
	NSDictionary *r = lastM(c, @"getMessageAddedReactions");
	XCTAssertEqualObjects(r[@"reaction_type"][@"emoji"], @"🔥");
	answerM(c, @{@"@type" : @"addedReactions",
				 @"total_count" : @(2),
				 @"reactions" : @[@{@"@type" : @"addedReaction",
								   @"type" : @{@"@type" : @"reactionTypeEmoji",
											  @"emoji" : @"🔥"},
								   @"sender_id" : @{@"@type" : @"messageSenderUser",
													@"user_id" : @(9)},
								   @"is_outgoing" : @NO, @"date" : @(1)}],
				 @"next_offset" : @""});
	XCTAssertEqual(rows.count, (NSUInteger)1);
	XCTAssertEqualObjects(rows[0][@"sender"][@"user_id"], @(9));

	[c.outbox removeAllObjects];
	[[TGMessageStore shared] deleteReactionsOfSender:@{@"@type" : @"messageSenderUser", @"user_id" : @(9)}
					 ofMessage:100 inChat:33];
	XCTAssertEqualObjects(lastM(c, @"deleteMessageReactionsFromSender")[@"sender_id"][@"user_id"], @(9));
	[c.outbox removeAllObjects];
	[[TGMessageStore shared] deleteAllReactionsOfSender:@{@"@type" : @"messageSenderUser", @"user_id" : @(9)} inChat:33];
	XCTAssertNotNil(lastM(c, @"deleteAllRecentMessageReactionsFromSender"));
}

/// The reactor list reads addedReaction's own date and is_outgoing, and a
/// custom emoji is asked for by id because there is no character to send.
- (void)testAddedReactions_CarriesTheDateAndMineAndAcceptsACustomType {
	TGClient *c = M();
	__block NSArray *rows = nil;
	__block NSString *next = nil;
	[c addedReactionsOfMessage:100 inChat:33 emoji:@"🔥" offset:nil
					   completion:^(NSArray *got, NSString *more){
		rows = got; next = more;
	}];
	answerM(c, @{@"@type" : @"addedReactions",
				 @"total_count" : @(2),
				 @"reactions" : @[
					@{@"@type" : @"addedReaction",
					  @"type" : @{@"@type" : @"reactionTypeEmoji", @"emoji" : @"🔥"},
					  @"sender_id" : @{@"@type" : @"messageSenderUser", @"user_id" : @(9)},
					  @"is_outgoing" : @YES, @"date" : @(1712345678)},
					@{@"@type" : @"addedReaction",
					  @"type" : @{@"@type" : @"reactionTypeEmoji", @"emoji" : @"🔥"},
					  @"sender_id" : @{@"@type" : @"messageSenderUser", @"user_id" : @(10)},
					  @"is_outgoing" : @NO, @"date" : @(1712345679)}],
				 @"next_offset" : @"next-page"});
	XCTAssertEqual(rows.count, (NSUInteger)2);
	XCTAssertEqual([rows[0][@"date"] longLongValue], 1712345678LL);
	XCTAssertTrue([rows[0][@"mine"] boolValue]);
	XCTAssertFalse([rows[1][@"mine"] boolValue]);
	XCTAssertEqualObjects(next, @"next-page");

	[c.outbox removeAllObjects];
	[c addedReactionsOfMessage:100 inChat:33
				  reactionType:@{@"@type" : @"reactionTypeCustomEmoji",
								 @"custom_emoji_id" : @(999)}
						offset:@"next-page"
					completion:^(NSArray *got, NSString *more){}];
	NSDictionary *r = lastM(c, @"getMessageAddedReactions");
	XCTAssertEqualObjects(r[@"reaction_type"][@"@type"], @"reactionTypeCustomEmoji");
	XCTAssertEqualObjects(r[@"reaction_type"][@"custom_emoji_id"], @(999));
	XCTAssertEqualObjects(r[@"offset"], @"next-page");
}

/// A refused viewer list is nil rather than an empty array, which is how the
/// screen knows to fall back to the read date instead of drawing nothing.
- (void)testViewers_AnErrorAnswerIsNilNotAnEmptyList {
	TGClient *c = M();
	__block NSArray *viewers = @[];
	[[TGMessageStore shared] viewersOfMessage:100 inChat:33 completion:^(NSArray *list){ viewers = list; }];
	answerM(c, @{@"@type" : @"error", @"code" : @400,
				 @"message" : @"viewers unavailable"});
	XCTAssertNil(viewers);
}

- (void)testClearByDateAndBySender_CarryTheirRanges {
	TGClient *c = M();
	[[TGGroupStore shared] deleteChatMessagesByDate:33 minDate:0 maxDate:1000 revoke:YES];
	NSDictionary *r = lastM(c, @"deleteChatMessagesByDate");
	XCTAssertTrue([r[@"revoke"] boolValue]);

	[c.outbox removeAllObjects];
	[[TGGroupStore shared] deleteChatMessagesBySender:@{@"@type" : @"messageSenderUser", @"user_id" : @(9)}
							 inChat:33 revoke:YES];
	NSDictionary *bySender = lastM(c, @"deleteChatMessagesBySender");
	XCTAssertEqualObjects(bySender[@"sender_id"][@"user_id"], @(9));
}

- (void)testWelcomeMessages_TheRoundTripOfOne {
	TGClient *c = M();
	__block NSArray *welcomes = nil;
	[[TGGroupStore shared] welcomeMessagesOfChat:40 completion:^(NSArray *got){ welcomes = got; }];
	// The load answers nothing; the rows arrive on the update, the chat row
	// takes them through applyChatUpdate, and the wrapper hears the
	// full-info announcement that rides it.
	NSMutableDictionary *u = [@{} mutableCopy];
	u[@"@type"] = @"updateChatWelcomeMessages";
	u[@"chat_id"] = @(40);
	NSMutableDictionary *w = [@{} mutableCopy];
	w[@"id"] = @(3);
	NSMutableDictionary *content = [@{} mutableCopy];
	content[@"messageText"] = @{@"text" : @{@"text" : @"Welcome aboard"}};
	w[@"content"] = content;
	u[@"messages"] = @[w];
	[c handleUpdate:u];
	XCTAssertEqual(welcomes.count, (NSUInteger)1);
	XCTAssertEqualObjects(welcomes[0][@"text"], @"Welcome aboard");

	[c.outbox removeAllObjects];
	[[TGGroupStore shared] addWelcomeMessageToChat:40 text:@"Hello!" completion:nil];
	XCTAssertEqualObjects(lastM(c, @"addChatWelcomeMessage")[@"input_message_content"][@"@type"], @"inputMessageText");

	[c.outbox removeAllObjects];
	[[TGGroupStore shared] setWelcomeMessage:3 inChat:40 text:@"New text" completion:nil];
	XCTAssertEqual([lastM(c, @"editChatWelcomeMessage")[@"welcome_message_id"] integerValue], 3);

	[c.outbox removeAllObjects];
	[[TGGroupStore shared] deleteWelcomeMessage:3 inChat:40];
	XCTAssertNotNil(lastM(c, @"deleteChatWelcomeMessage"));
	[c.outbox removeAllObjects];
	[[TGGroupStore shared] clearAllWelcomeMessagesInChat:40];
	XCTAssertNotNil(lastM(c, @"deleteAllChatWelcomeMessages"));
}

- (void)testSentFilesAndCallHistory_TheDataPagePair {
	TGClient *c = M();
	__block NSArray *docs = nil;
	[[TGSettingsStore shared] sentDocuments:nil completion:^(NSArray *got){ docs = got; }];
	NSMutableDictionary *doc = [@{} mutableCopy];
	doc[@"@type"] = @"message";
	doc[@"id"] = @(7);
	doc[@"chat_id"] = @"77";
	doc[@"content"] = @{@"@type" : @"messageDocument"};
	NSMutableDictionary *answer = [@{} mutableCopy];
	answer[@"@type"] = @"foundMessages";
	answer[@"total_count"] = @(1);
	answer[@"messages"] = @[doc];
	answerM(c, answer);
	XCTAssertEqual(docs.count, (NSUInteger)1);
	[c.outbox removeAllObjects];
	[[TGSettingsStore shared] clearAllCallMessages];
	XCTAssertNotNil(lastM(c, @"deleteAllCallMessages"));
}

- (void)testSendAs_ListAndSet {
	TGClient *c = M();
	__block NSArray *senders = nil;
	[[TGGroupStore shared] availableMessageSendersInChat:41 completion:^(NSArray *got){ senders = got; }];
	NSMutableDictionary *sender = [@{} mutableCopy];
	sender[@"@type"] = @"messageSenderUser";
	sender[@"user_id"] = @(1001);
	NSMutableDictionary *answer = [@{} mutableCopy];
	answer[@"@type"] = @"chatMessageSenders";
	answer[@"message_senders"] = @[sender];
	answerM(c, answer);
	XCTAssertEqual(senders.count, (NSUInteger)1);
	[c.outbox removeAllObjects];
	[[TGGroupStore shared] setMessageSender:senders[0] inChat:41 completion:nil];
	NSDictionary *r = lastM(c, @"setChatMessageSender");
	XCTAssertTrue([r[@"message_sender_id"][@"user_id"] longLongValue] == 1001LL);
}

- (void)testSavedTopics_StreamAndPin {
	TGClient *c = M();
	[c loadSavedMessagesTopics];
	XCTAssertNotNil(lastM(c, @"loadSavedMessagesTopics"));
	// The topic row arrives on the update, one dispatch without an @extra.
	NSMutableDictionary *t = [@{} mutableCopy];
	t[@"@type"] = @"savedMessagesTopic";
	t[@"id"] = @"300";
	t[@"type"] = @{@"@type" : @"savedMessagesTopicTypeMyNotes"};
	t[@"is_pinned"] = @YES;
	t[@"order"] = @"9";
	t[@"date"] = @(1700000000);
	[c handleUpdate:@{@"@type" : @"updateSavedMessagesTopic", @"topic" : t}];
	NSArray *topics = [c savedTopics];
	XCTAssertEqual(topics.count, (NSUInteger)1);
	XCTAssertEqualObjects(topics[0][@"title"], @"My Notes");
	XCTAssertTrue([topics[0][@"pinned"] boolValue]);
	[c.outbox removeAllObjects];
	[c toggleSavedTopicPinned:300 pinned:NO];
	XCTAssertFalse([lastM(c, @"toggleSavedMessagesTopicIsPinned")[@"is_pinned"] boolValue]);
	[c.outbox removeAllObjects];
	[c setPinnedSavedTopics:@[@(300), @(301)]];
	NSDictionary *pinned = lastM(c, @"setPinnedSavedMessagesTopics");
	XCTAssertEqualObjects(pinned[@"saved_messages_topic_ids"], (@[@(300), @(301)]));
}

- (void)testSavedTags_AndTaggedSearch {
	TGClient *c = M();
	__block NSArray *tags = nil;
	[c savedTopicsTags:300 completion:^(NSArray *got){ tags = got; }];
	NSMutableDictionary *tagType = [@{} mutableCopy];
	tagType[@"@type"] = @"reactionTypeEmoji";
	tagType[@"emoji"] = @"🔥";
	NSMutableDictionary *tag = [@{} mutableCopy];
	tag[@"tag"] = tagType;
	tag[@"label"] = @"work";
	tag[@"count"] = @(4);
	NSMutableDictionary *answer = [@{} mutableCopy];
	answer[@"@type"] = @"savedMessagesTags";
	answer[@"tags"] = @[tag];
	answerM(c, answer);
	XCTAssertEqual(tags.count, (NSUInteger)1);
	[c.outbox removeAllObjects];
	[c labelSavedTag:tagType label:@"work"];
	XCTAssertEqualObjects(lastM(c, @"setSavedMessagesTagLabel")[@"label"], @"work");
	[c.outbox removeAllObjects];
	__block NSArray *found = nil;
	[c searchSavedMessagesInTopic:300 query:@"" tag:nil from:0
						   completion:^(NSArray *list, int64_t next){ found = list; }];
	XCTAssertTrue([lastM(c, @"searchSavedMessages")[@"tag"] isKindOfClass:[NSNull class]]);
	NSMutableDictionary *foundAnswer = [@{} mutableCopy];
	foundAnswer[@"@type"] = @"foundChatMessages";
	foundAnswer[@"total_count"] = @(0);
	foundAnswer[@"messages"] = @[@{@"@type" : @"message", @"id" : @(1)}];
	foundAnswer[@"next_from_message_id"] = @"5";
	answerM(c, foundAnswer);
	XCTAssertEqual(found.count, (NSUInteger)1);
}

- (void)testTagSearch_AndRecentLocations_SendWhatTheServerAsks {
	TGClient *c = M();
	__block NSArray *wall = nil;
	[c publicMessagesByTag:@"#nochats" offset:nil
				completion:^(NSArray *list, NSString *next){ wall = list; }];
	NSDictionary *r = lastM(c, @"searchPublicMessagesByTag");
	XCTAssertEqualObjects(r[@"tag"], @"#nochats");
	[c handleUpdate:plain(@{@"@type" : @"foundMessages", @"total_count" : @(0),
							@"messages" : @[]})];
	XCTAssertEqual(wall.count, (NSUInteger)0);

	[c.outbox removeAllObjects];
	__block NSArray *locations = nil;
	[[TGMessageStore shared] recentLocationsInChat:41 completion:^(NSArray *got){ locations = got; }];
	NSDictionary *loc = lastM(c, @"searchChatRecentLocationMessages");
	XCTAssertEqual([loc[@"limit"] integerValue], 20);
	[c handleUpdate:plain(@{@"@type" : @"messages", @"total_count" : @(0),
							@"messages" : @[]})];
	XCTAssertEqual(locations.count, (NSUInteger)0);
}

- (void)testTranslateAndEmbed_SaidWhatItSays {
	TGClient *c = M();
	__block NSString *said = nil;
	[[TGMessageStore shared] translateMessage:100 inChat:41 toCode:@"ru" completion:^(NSString *text){ said = text; }];
	XCTAssertEqualObjects(lastM(c, @"translateMessageText")[@"to_language_code"], @"ru");
	NSMutableDictionary *answer = [@{} mutableCopy];
	answer[@"@type"] = @"formattedText";
	answer[@"text"] = @"Привет";
	answer[@"entities"] = @[];
	answerM(c, answer);
	XCTAssertEqualObjects(said, @"Привет");
	[c.outbox removeAllObjects];
	__block NSString *code = nil;
	[[TGMessageStore shared] embeddingCodeOfMessage:100 inChat:41 album:NO completion:^(NSString *got){ code = got; }];
	XCTAssertFalse([lastM(c, @"getMessageEmbeddingCode")[@"for_album"] boolValue]);
	answer = [@{} mutableCopy];
	answer[@"@type"] = @"text";
	answer[@"text"] = @"<iframe/>";
	answerM(c, answer);
	XCTAssertEqualObjects(code, @"<iframe/>");
}

- (void)testForwards_TheChannelQuestion {
	TGClient *c = M();
	__block NSArray *wall = nil;
	[[TGMessageStore shared] publicForwardsOfMessage:100 inChat:41 completion:^(NSArray *list){ wall = list; }];
	[c handleUpdate:plain(@{@"@type" : @"foundMessages", @"total_count" : @(0),
							@"messages" : @[]})];
	XCTAssertEqual(wall.count, (NSUInteger)0);
}

- (void)testBase64Decode_RoundTripsBothPaths {
	// The host runtime answers the iOS 7 spelling; on the 6.1.6 device the
	// same call used to throw (NSConcreteData has no such selector, B14).
	NSString *b64 = @"0gkAFgAASQEAAQAALQAALQAALQwAAAwAABQAABoAAAAA";
	XCTAssertTrue([TGBase64Decode(b64) isKindOfClass:[NSData class]]);
	XCTAssertEqual([TGBase64Decode(b64) length], (NSUInteger)33);

	// Empty and nil are empty answers, not throws - a voice note without a
	// waveform and a call without keys both land here.
	XCTAssertEqualObjects(TGBase64Decode(@""), [NSData data]);
	XCTAssertEqualObjects(TGBase64Decode(nil), [NSData data]);

	// The encoder the call engine sends its payload with round-trips.
	NSData *payload = TGBase64Decode(b64);
	NSString *back = TGBase64Encode(payload);
	XCTAssertTrue([TGBase64Decode(back) isEqual:payload]);
}

#pragma mark - the message as a record

- (void)testAddLocalMessage_KeepsTheNoteInTheChat {
	TGClient *c = M();
	__block int64_t made = -1;
	[[TGSettingsStore shared] addLocalTextMessage:@"" toChat:41 completion:^(int64_t messageId){
		made = messageId;
	}];
	XCTAssertEqual(countM(c, @"addLocalMessage"), (NSUInteger)0);
	XCTAssertEqual(made, 0LL);

	[[TGSettingsStore shared] addLocalTextMessage:@"remember this" toChat:41
				completion:^(int64_t messageId){ made = messageId; }];
	NSDictionary *r = lastM(c, @"addLocalMessage");
	XCTAssertEqualObjects(r[@"chat_id"], @(41));
	XCTAssertEqualObjects(r[@"sender_id"][@"@type"], @"messageSenderUser");
	XCTAssertEqual([r[@"sender_id"][@"user_id"] longLongValue], 1001LL);
	XCTAssertEqualObjects(r[@"input_message_content"][@"text"][@"text"],
						  @"remember this");
	answerM(c, plain(@{@"@type" : @"message", @"id" : @(77)}));
	XCTAssertEqual(made, 77LL);
}

- (void)testClickAnimatedEmoji_AnswersWithTheStickerEmoji {
	TGClient *c = M();
	__block NSString *emoji = nil;
	[[TGMessageStore shared] clickAnimatedEmojiMessage:55 inChat:41 completion:^(NSString *got){
		emoji = got;
	}];
	NSDictionary *r = lastM(c, @"clickAnimatedEmojiMessage");
	XCTAssertEqualObjects(r[@"chat_id"], @(41));
	XCTAssertEqualObjects(r[@"message_id"], @(55));
	// The wrapped shape TDLib's JSON uses for some builds.
	answerM(c, plain(@{@"@type" : @"sticker",
						@"sticker" : @{@"@type" : @"sticker", @"emoji" : @"🎲"}}));
	XCTAssertEqualObjects(emoji, @"🎲");

	// And the bare Sticker object other builds answer with.
	[[TGMessageStore shared] clickAnimatedEmojiMessage:55 inChat:41 completion:^(NSString *got){
		emoji = got;
	}];
	answerM(c, plain(@{@"@type" : @"sticker", @"emoji" : @"🎯"}));
	XCTAssertEqualObjects(emoji, @"🎯");

	[[TGMessageStore shared] clickAnimatedEmojiMessage:55 inChat:41 completion:^(NSString *got){
		emoji = got;
	}];
	answerM(c, @{@"@type" : @"error", @"code" : @(404),
				 @"message" : @"Not Found"});
	XCTAssertNil(emoji);
}

- (void)testClearReplyMarkup_SendsAnEmptyKeyboard {
	TGClient *c = M();
	__block BOOL ok = NO;
	[[TGMessageStore shared] clearReplyMarkupOfMessage:55 inChat:41 completion:^(BOOL made){ ok = made; }];
	NSDictionary *r = lastM(c, @"editMessageReplyMarkup");
	XCTAssertEqualObjects(r[@"@type"], @"editMessageReplyMarkup");
	XCTAssertEqualObjects(r[@"reply_markup"][@"@type"], @"replyMarkupInlineKeyboard");
	XCTAssertEqual([r[@"reply_markup"][@"rows"] count], (NSUInteger)0);
	answerM(c, plain(@{@"@type" : @"ok"}));
	XCTAssertTrue(ok);

	[[TGMessageStore shared] clearReplyMarkupOfMessage:55 inChat:41 completion:^(BOOL made){ ok = made; }];
	answerM(c, @{@"@type" : @"error", @"code" : @(400),
				 @"message" : @"BOT_METHOD_INVALID"});
	XCTAssertFalse(ok);
}

- (void)testCallbackQueryMessage_NamesAllThreeIdsAndFlattens {
	TGClient *c = M();
	__block NSDictionary *got = nil;
	[[TGSettingsStore shared] callbackQueryMessage:55 inChat:41 callbackQueryId:9001
				 completion:^(NSDictionary *message){ got = message; }];
	NSDictionary *r = lastM(c, @"getCallbackQueryMessage");
	XCTAssertEqualObjects(r[@"chat_id"], @(41));
	XCTAssertEqualObjects(r[@"message_id"], @(55));
	XCTAssertEqualObjects(r[@"callback_query_id"], @(9001));
	answerM(c, plain(@{@"@type" : @"message", @"id" : @(55),
						@"content" : @{@"@type" : @"messageText",
									   @"text" : @{@"@type" : @"formattedText",
												   @"text" : @"from the bot"}}}));
	XCTAssertEqualObjects(got[@"text"], @"from the bot");

	[[TGSettingsStore shared] callbackQueryMessage:55 inChat:41 callbackQueryId:9001
				 completion:^(NSDictionary *message){ got = message; }];
	answerM(c, @{@"@type" : @"error", @"code" : @(400),
				 @"message" : @"QUERY_ID_INVALID"});
	XCTAssertNil(got);
}

- (void)testLocalMessage_ReadsTheCacheOnly {
	TGClient *c = M();
	__block NSDictionary *got = nil;
	[c localMessageWithId:55 inChat:41 completion:^(NSDictionary *message){
		got = message;
	}];
	NSDictionary *r = lastM(c, @"getMessageLocally");
	XCTAssertEqualObjects(r[@"chat_id"], @(41));
	XCTAssertEqualObjects(r[@"message_id"], @(55));
	answerM(c, plain(@{@"@type" : @"message", @"id" : @(55),
						@"content" : @{@"@type" : @"messageText",
									   @"text" : @{@"@type" : @"formattedText",
												   @"text" : @"cached"}}}));
	XCTAssertEqualObjects(got[@"text"], @"cached");

	[c localMessageWithId:55 inChat:41 completion:^(NSDictionary *message){
		got = message;
	}];
	answerM(c, @{@"@type" : @"error", @"code" : @(404),
				 @"message" : @"Not Found"});
	XCTAssertNil(got);
}

- (void)testMessagePosition_SendsTheEmptyFilterAndNullTopic {
	TGClient *c = M();
	__block NSInteger position = 0;
	[c positionOfMessage:55 inChat:41 thread:0 completion:^(NSInteger found){
		position = found;
	}];
	NSDictionary *r = lastM(c, @"getChatMessagePosition");
	XCTAssertEqualObjects(r[@"filter"][@"@type"], @"searchMessagesFilterEmpty");
	XCTAssertTrue(r[@"topic_id"] == [NSNull null]);
	answerM(c, plain(@{@"@type" : @"count", @"count" : @(7)}));
	XCTAssertEqual(position, 7);

	// A forum topic is named by its own MessageTopic, not left chat-wide.
	c.chatsById[@(41)] = [@{@"id" : @(41), @"isForum" : @YES} mutableCopy];
	[c positionOfMessage:55 inChat:41 thread:77 completion:^(NSInteger found){
		position = found;
	}];
	r = lastM(c, @"getChatMessagePosition");
	XCTAssertEqualObjects(r[@"topic_id"][@"@type"], @"messageTopicForum");
	XCTAssertEqualObjects(r[@"topic_id"][@"forum_topic_id"], @(77));
	answerM(c, plain(@{@"@type" : @"count", @"count" : @(3)}));
	XCTAssertEqual(position, 3);

	// Saved Messages topics have their own MessageTopic spelling.
	c.chatsById[@(41)] = [@{@"id" : @(41), @"isSaved" : @YES} mutableCopy];
	[c positionOfMessage:55 inChat:41 thread:12 completion:^(NSInteger found){
		position = found;
	}];
	r = lastM(c, @"getChatMessagePosition");
	XCTAssertEqualObjects(r[@"topic_id"][@"@type"], @"messageTopicSavedMessages");
	XCTAssertEqualObjects(r[@"topic_id"][@"saved_messages_topic_id"], @(12));
}

- (void)testSparsePositions_ClampsTheLimitAndNamesTheSavedTopic {
	TGClient *c = M();
	__block NSArray *ids = nil;
	[c sparsePositionsInChat:41 fromMessageId:55 thread:0 limit:1
				  completion:^(NSArray *found){ ids = found; }];
	NSDictionary *r = lastM(c, @"getChatSparseMessagePositions");
	// TDLib refuses a limit under 50; the client lifts it rather than
	// letting the request die.
	XCTAssertEqualObjects(r[@"limit"], @(50));
	XCTAssertEqualObjects(r[@"saved_messages_topic_id"], @(0));
	answerM(c, plain(@{@"@type" : @"messagePositions", @"total_count" : @(2),
						@"positions" : @[@(90), @(80)]}));
	XCTAssertEqualObjects(ids, (@[@(90), @(80)]));

	// The schema's only topic field is the Saved Messages one. A forum
	// topic cannot narrow this call, so its map stays chat-wide.
	c.chatsById[@(41)] = [@{@"id" : @(41), @"isForum" : @YES} mutableCopy];
	[c sparsePositionsInChat:41 fromMessageId:55 thread:77 limit:50
				  completion:nil];
	XCTAssertEqualObjects(lastM(c, @"getChatSparseMessagePositions")[@"saved_messages_topic_id"],
						  @(0));

	c.chatsById[@(41)] = [@{@"id" : @(41), @"isSaved" : @YES} mutableCopy];
	[c sparsePositionsInChat:41 fromMessageId:55 thread:12 limit:50
				  completion:nil];
	XCTAssertEqualObjects(lastM(c, @"getChatSparseMessagePositions")[@"saved_messages_topic_id"],
						  @(12));
}

- (void)testMessageStatistics_IsNilUnlessItIsTheStatisticsObject {
	TGClient *c = M();
	__block NSDictionary *stats = nil;
	[[TGMessageStore shared] statisticsOfMessage:55 inChat:41 completion:^(NSDictionary *found){
		stats = found;
	}];
	NSDictionary *r = lastM(c, @"getMessageStatistics");
	XCTAssertEqualObjects(r[@"is_dark"], @NO);
	answerM(c, plain(@{@"@type" : @"messageStatistics",
						@"message_interaction_graph" : @{@"@type" : @"statisticalGraphData",
														@"json_data" : @"{}"},
						@"message_reaction_graph" : @{@"@type" : @"statisticalGraphData",
													 @"json_data" : @"{}"}}));
	XCTAssertNotNil(stats[@"message_interaction_graph"]);

	[[TGMessageStore shared] statisticsOfMessage:55 inChat:41 completion:^(NSDictionary *found){
		stats = found;
	}];
	answerM(c, @{@"@type" : @"error", @"code" : @(400),
				 @"message" : @"CHAT_STATISTICS_FORBIDDEN"});
	XCTAssertNil(stats);
}

- (void)testViewMetrics_ClampsRatioAndSendsTheReport {
	TGClient *c = M();
	__block BOOL ok = NO;
	[[TGMessageStore shared] reportViewOfMessage:55 inChat:41 timeInViewMs:1000
		 activeTimeInViewMs:1000 heightRatio:2500 seenRangeRatio:1200
				completion:^(BOOL made){ ok = made; }];
	NSDictionary *r = lastM(c, @"sendMessageViewMetrics");
	XCTAssertEqualObjects(r[@"time_in_view_ms"], @(1000));
	XCTAssertEqualObjects(r[@"height_to_viewport_ratio_per_mille"], @(1000));
	XCTAssertEqualObjects(r[@"seen_range_ratio_per_mille"], @(1000));
	answerM(c, plain(@{@"@type" : @"ok"}));
	XCTAssertTrue(ok);
}

- (void)testSetReactions_NamesTheEmojiAndIsABotRequest {
	TGClient *c = M();
	__block BOOL ok = NO;
	[[TGSettingsStore shared] setReactions:@[@"👍", @""] onMessage:55 inChat:41
		 completion:^(BOOL made){ ok = made; }];
	NSDictionary *r = lastM(c, @"setMessageReactions");
	NSArray *types = r[@"reaction_types"];
	XCTAssertEqual(types.count, (NSUInteger)1);
	XCTAssertEqualObjects(types[0][@"@type"], @"reactionTypeEmoji");
	XCTAssertEqualObjects(types[0][@"emoji"], @"👍");
	answerM(c, plain(@{@"@type" : @"ok"}));
	XCTAssertTrue(ok);

	[[TGSettingsStore shared] setReactions:@[@"👍"] onMessage:55 inChat:41 completion:^(BOOL made){ ok = made; }];
	answerM(c, @{@"@type" : @"error", @"code" : @(400),
				 @"message" : @"BOT_METHOD_INVALID"});
	XCTAssertFalse(ok);
}

- (void)testMessageEffect_ReadsTheEmojiAndPremiumFlag {
	TGClient *c = M();
	__block NSDictionary *effect = nil;
	[[TGMessageStore shared] messageEffectWithId:123 completion:^(NSDictionary *found){ effect = found; }];
	XCTAssertEqualObjects(lastM(c, @"getMessageEffect")[@"effect_id"], @(123));
	answerM(c, plain(@{@"@type" : @"messageEffect", @"id" : @(123),
						@"emoji" : @"🔥", @"is_premium" : @YES,
						@"type" : @{@"@type" : @"messageEffectTypeEmojiReaction"}}));
	XCTAssertEqualObjects(effect[@"emoji"], @"🔥");
	XCTAssertTrue([effect[@"premium"] boolValue]);

	[[TGMessageStore shared] messageEffectWithId:124 completion:^(NSDictionary *found){ effect = found; }];
	answerM(c, plain(@{@"@type" : @"messageEffect", @"id" : @(124), @"emoji" : @"🎉",
						@"type" : @{@"@type" : @"messageEffectTypeEmojiReaction",
									@"effect_animation" : @{@"sticker" : @{@"id" : @(777)}}}}));
	XCTAssertEqualObjects(effect[@"animationFileId"], @(777));
	[[TGMessageStore shared] messageEffectWithId:125 completion:^(NSDictionary *found){ effect = found; }];
	answerM(c, plain(@{@"@type" : @"messageEffect", @"id" : @(125), @"emoji" : @"❤",
						@"type" : @{@"@type" : @"messageEffectTypePremiumSticker",
									@"sticker" : @{@"full_type" : @{@"premium_animation" : @{@"id" : @(888)}}}}}));
	XCTAssertEqualObjects(effect[@"animationFileId"], @(888));

	[[TGMessageStore shared] messageEffectWithId:123 completion:^(NSDictionary *found){ effect = found; }];
	answerM(c, @{@"@type" : @"error", @"code" : @(404),
				 @"message" : @"Not Found"});
	XCTAssertNil(effect);
}

- (void)testMessageFileType_NamesPrivateGroupAndUnknown {
	TGClient *c = M();
	__block NSDictionary *type = nil;
	[[TGGroupStore shared] messageFileTypeForHead:@"" completion:^(NSDictionary *found){ type = found; }];
	XCTAssertEqual(countM(c, @"getMessageFileType"), (NSUInteger)0);
	XCTAssertNil(type);

	[[TGGroupStore shared] messageFileTypeForHead:@"{\"name\":\"Alex\"}" completion:^(NSDictionary *found){
		type = found;
	}];
	XCTAssertEqualObjects(lastM(c, @"getMessageFileType")[@"message_file_head"],
						  @"{\"name\":\"Alex\"}");
	answerM(c, plain(@{@"@type" : @"messageFileTypePrivate", @"name" : @"Alex"}));
	XCTAssertEqualObjects(type[@"kind"], @"private");
	XCTAssertEqualObjects(type[@"title"], @"Alex");

	[[TGGroupStore shared] messageFileTypeForHead:@"{\"name\":\"Club\"}" completion:^(NSDictionary *found){
		type = found;
	}];
	answerM(c, plain(@{@"@type" : @"messageFileTypeGroup", @"title" : @"Club"}));
	XCTAssertEqualObjects(type[@"kind"], @"group");

	[[TGGroupStore shared] messageFileTypeForHead:@"what" completion:^(NSDictionary *found){ type = found; }];
	answerM(c, plain(@{@"@type" : @"messageFileTypeUnknown"}));
	XCTAssertEqualObjects(type[@"kind"], @"unknown");
}

- (void)testImportConfirmation_AndTheImportItself {
	TGClient *c = M();
	__block NSString *said = nil;
	[[TGGroupStore shared] importConfirmationTextForChat:41 completion:^(NSString *text){ said = text; }];
	XCTAssertEqualObjects(lastM(c, @"getMessageImportConfirmationText")[@"chat_id"], @(41));
	answerM(c, plain(@{@"@type" : @"text", @"text" : @"Import 10 messages?"}));
	XCTAssertEqualObjects(said, @"Import 10 messages?");

	__block BOOL ok = NO;
	[[TGGroupStore shared] importMessagesFromFile:@"/tmp/export.json"
				attachedFiles:@[@"/tmp/1.jpg"]
					 intoChat:41
				   completion:^(BOOL made){ ok = made; }];
	NSDictionary *r = lastM(c, @"importMessages");
	XCTAssertEqualObjects(r[@"message_file"][@"@type"], @"inputFileLocal");
	XCTAssertEqualObjects(r[@"message_file"][@"path"], @"/tmp/export.json");
	XCTAssertEqualObjects(r[@"attached_files"][0][@"path"], @"/tmp/1.jpg");
	answerM(c, plain(@{@"@type" : @"ok"}));
	XCTAssertTrue(ok);
}

- (void)testPreparedInlineMessage_ReadsTheBotResult {
	TGClient *c = M();
	__block NSDictionary *prepared = nil;
	[[TGSettingsStore shared] preparedInlineMessageFromBot:1001 preparedMessageId:@"p-1"
						 completion:^(NSDictionary *found){ prepared = found; }];
	NSDictionary *r = lastM(c, @"getPreparedInlineMessage");
	XCTAssertEqualObjects(r[@"bot_user_id"], @(1001));
	XCTAssertEqualObjects(r[@"prepared_message_id"], @"p-1");
	answerM(c, plain(@{@"@type" : @"preparedInlineMessage",
						@"id" : @"prep-9",
						@"result" : @{@"@type" : @"inlineQueryResultArticle"},
						@"chat_types" : @{@"allow_user_chats" : @YES,
										  @"allow_group_chats" : @NO}}));
	XCTAssertEqualObjects(prepared[@"id"], @"prep-9");
	XCTAssertTrue([prepared[@"allowUsers"] boolValue]);
	XCTAssertFalse([prepared[@"allowGroups"] boolValue]);
}

- (void)testSavePreparedInlineMessage_BuildsAnArticle {
	TGClient *c = M();
	__block NSString *preparedId = nil;
	[[TGSettingsStore shared] savePreparedInlineMessageForUser:7 text:@"Hello" title:@"Greeting"
							 completion:^(NSString *found){ preparedId = found; }];
	NSDictionary *r = lastM(c, @"savePreparedInlineMessage");
	XCTAssertEqualObjects(r[@"user_id"], @(7));
	XCTAssertEqualObjects(r[@"result"][@"@type"], @"inputInlineQueryResultArticle");
	XCTAssertEqualObjects(r[@"result"][@"title"], @"Greeting");
	XCTAssertEqualObjects(r[@"result"][@"input_message_content"][@"text"][@"text"],
						  @"Hello");
	answerM(c, plain(@{@"@type" : @"preparedInlineMessageId",
						@"id" : @"p-2", @"expiration_date" : @(0)}));
	XCTAssertEqualObjects(preparedId, @"p-2");

	[[TGSettingsStore shared] savePreparedInlineMessageForUser:7 text:@"" title:@"Greeting"
							 completion:^(NSString *found){ preparedId = found; }];
	XCTAssertNil(preparedId);
}

- (void)testTextDraft_SendsAndStopsTheStream {
	TGClient *c = M();
	__block BOOL ok = NO;
	[[TGSettingsStore shared] sendTextDraft:@"Thinking" toChat:41 topic:0 draftId:777 canStop:YES
				keep:NO completion:^(BOOL made){ ok = made; }];
	NSDictionary *r = lastM(c, @"sendTextMessageDraft");
	XCTAssertEqualObjects(r[@"chat_id"], @(41));
	XCTAssertEqualObjects(r[@"forum_topic_id"], @(0));
	XCTAssertEqualObjects(r[@"draft_id"], @(777));
	XCTAssertEqualObjects(r[@"can_stop"], @YES);
	XCTAssertEqualObjects(r[@"keep_on_stop"], @NO);
	XCTAssertEqualObjects(r[@"text"][@"text"], @"Thinking");
	answerM(c, plain(@{@"@type" : @"ok"}));
	XCTAssertTrue(ok);

	[[TGSettingsStore shared] stopTextDraft:777 inChat:41 topic:0 completion:^(BOOL made){ ok = made; }];
	r = lastM(c, @"stopPendingMessage");
	XCTAssertEqualObjects(r[@"draft_id"], @(777));
	XCTAssertTrue(r[@"topic_id"] == [NSNull null]);
	answerM(c, plain(@{@"@type" : @"ok"}));
	XCTAssertTrue(ok);
}

- (void)testDirectMessagesGroup_CarriesTheSwitchAndPrice {
	TGClient *c = M();
	__block BOOL ok = NO;
	[[TGGroupStore shared] setDirectMessagesEnabled:YES paidStars:1 inChat:41
					 completion:^(BOOL made){ ok = made; }];
	NSDictionary *r = lastM(c, @"setChatDirectMessagesGroup");
	XCTAssertEqualObjects(r[@"chat_id"], @(41));
	XCTAssertEqualObjects(r[@"is_enabled"], @YES);
	XCTAssertEqualObjects(r[@"paid_message_star_count"], @(1));
	answerM(c, plain(@{@"@type" : @"ok"}));
	XCTAssertTrue(ok);

	// Off says zero stars, whatever the old price was.
	[[TGGroupStore shared] setDirectMessagesEnabled:NO paidStars:5 inChat:41 completion:nil];
	r = lastM(c, @"setChatDirectMessagesGroup");
	XCTAssertEqualObjects(r[@"is_enabled"], @NO);
	XCTAssertEqualObjects(r[@"paid_message_star_count"], @(0));
}

#pragma mark - the deprecated history spellings still have a path

- (void)testTopicHistory_UsesTheForumCallAndFallsBackToTheThreadCall {
	TGClient *c = M();
	__block NSArray *got = nil;
	[[TGMessageStore shared] historyForChat:41 thread:77 limit:20 completion:^(NSArray *messages){
		got = messages;
	}];
	NSDictionary *r = lastM(c, @"getForumTopicHistory");
	XCTAssertEqualObjects(r[@"chat_id"], @(41));
	XCTAssertEqualObjects(r[@"forum_topic_id"], @(77));
	answerM(c, plain(@{@"@type" : @"messages", @"total_count" : @(1),
						@"messages" : @[@{@"@type" : @"message", @"id" : @(5),
										  @"content" : @{@"@type" : @"messageText",
														 @"text" : @{@"@type" : @"formattedText",
																	 @"text" : @"in the topic"}}}]}));
	XCTAssertEqual(got.count, (NSUInteger)1);
	XCTAssertEqualObjects(got[0][@"text"], @"in the topic");

	// A plain thread has no forum id: the topic call refuses, and the
	// message-thread call is still what answers it.
	[c.outbox removeAllObjects];
	[[TGMessageStore shared] historyForChat:41 thread:88 limit:20 completion:^(NSArray *messages){
		got = messages;
	}];
	answerM(c, @{@"@type" : @"error", @"code" : @(400),
				 @"message" : @"TOPIC_ID_INVALID"});
	r = lastM(c, @"getMessageThreadHistory");
	XCTAssertEqualObjects(r[@"message_id"], @(88));
	answerM(c, plain(@{@"@type" : @"messages", @"total_count" : @(1),
						@"messages" : @[@{@"@type" : @"message", @"id" : @(6),
										  @"content" : @{@"@type" : @"messageText",
														 @"text" : @{@"@type" : @"formattedText",
																	 @"text" : @"in the thread"}}}]}));
	XCTAssertEqualObjects(got[0][@"text"], @"in the thread");
}

- (void)testSavedTopicHistory_UsesItsOwnCallAndClears {
	TGClient *c = M();
	c.chatsById[@(41)] = [@{@"id" : @(41), @"isSaved" : @YES} mutableCopy];
	__block NSArray *got = nil;
	[[TGMessageStore shared] historyForChat:41 thread:12 limit:20 completion:^(NSArray *messages){
		got = messages;
	}];
	NSDictionary *r = lastM(c, @"getSavedMessagesTopicHistory");
	XCTAssertEqualObjects(r[@"saved_messages_topic_id"], @(12));
	XCTAssertEqualObjects(r[@"limit"], @(20));
	answerM(c, plain(@{@"@type" : @"messages", @"total_count" : @(1),
						@"messages" : @[@{@"@type" : @"message", @"id" : @(7),
										  @"content" : @{@"@type" : @"messageText",
														 @"text" : @{@"@type" : @"formattedText",
																	 @"text" : @"saved note"}}}]}));
	XCTAssertEqualObjects(got[0][@"text"], @"saved note");

	[c deleteSavedTopicHistory:12];
	XCTAssertEqualObjects(lastM(c, @"deleteSavedMessagesTopicHistory")[@"saved_messages_topic_id"],
						  @(12));
}

/// B130: only a topic's first page was asked of the topic; the ones before and
/// after it, and the one around a reply, were the whole group's.
- (void)testTopicHistory_EveryPageIsTheTopics {
	TGClient *c = M();
	TGMessageStore *store = [TGMessageStore shared];
	[store historyForChat:41 thread:77 fromMessageId:900 offset:-20 limit:20 completion:nil];
	NSDictionary *r = lastM(c, @"getForumTopicHistory");
	XCTAssertEqualObjects(r[@"forum_topic_id"], @(77));
	XCTAssertEqualObjects(r[@"from_message_id"], @(900));
	XCTAssertEqualObjects(r[@"offset"], @(-20));

	[store historyForChat:41 thread:77 aroundMessageId:500 limit:40 completion:nil];
	r = lastM(c, @"getForumTopicHistory");
	XCTAssertEqualObjects(r[@"from_message_id"], @(500));
	XCTAssertEqualObjects(r[@"offset"], @(-20));

	// A comments thread: the same page of the thread call.
	[store historyForChat:41 thread:88 fromMessageId:900 offset:-20 limit:20 completion:nil];
	answerM(c, @{@"@type" : @"error", @"code" : @(400), @"message" : @"TOPIC_ID_INVALID"});
	r = lastM(c, @"getMessageThreadHistory");
	XCTAssertEqualObjects(r[@"message_id"], @(88));
	XCTAssertEqualObjects(r[@"from_message_id"], @(900));
	XCTAssertEqualObjects(r[@"offset"], @(-20));

	c.chatsById[@(41)] = [@{@"id" : @(41), @"isSaved" : @YES} mutableCopy];
	[store historyForChat:41 thread:12 fromMessageId:900 offset:-20 limit:20 completion:nil];
	r = lastM(c, @"getSavedMessagesTopicHistory");
	XCTAssertEqualObjects(r[@"saved_messages_topic_id"], @(12));
	XCTAssertEqualObjects(r[@"from_message_id"], @(900));
	XCTAssertEqualObjects(r[@"offset"], @(-20));
	XCTAssertNil(lastM(c, @"getChatHistory"));
	[c.chatsById removeObjectForKey:@(41)];
}

/// A day is looked up in the whole chat, and its message may be another topic's.
- (void)testMessageAtDate_InATopicIsTheTopics {
	TGClient *c = M();
	__block NSDictionary *got = nil;
	[[TGMessageStore shared] messageAtDate:1700000000 inChat:41 thread:77 completion:^(NSDictionary *m){ got = m; }];
	answerM(c, @{@"@type" : @"message", @"id" : @(600), @"content" : @{@"@type" : @"messageText"}});
	XCTAssertNil(got);
	NSDictionary *r = lastM(c, @"getForumTopicHistory");
	XCTAssertEqualObjects(r[@"from_message_id"], @(601), @"600 itself may be the topic's");
	XCTAssertEqualObjects(r[@"limit"], @(1));
	answerM(c, @{@"@type" : @"messages", @"messages" : @[
		@{@"@type" : @"message", @"id" : @(580), @"content" : @{@"@type" : @"messageText"}}]});
	XCTAssertEqualObjects(got[@"id"], @(580));
}

- (void)testPersonalChatHistory_ClampsTheLimit {
	TGClient *c = M();
	__block NSArray *got = nil;
	[[TGSettingsStore shared] personalChatHistoryForUser:7 limit:99 completion:^(NSArray *messages){
		got = messages;
	}];
	NSDictionary *r = lastM(c, @"getPersonalChatHistory");
	XCTAssertEqualObjects(r[@"user_id"], @(7));
	XCTAssertEqualObjects(r[@"limit"], @(20));
	answerM(c, plain(@{@"@type" : @"messages", @"total_count" : @(1),
						@"messages" : @[@{@"@type" : @"message", @"id" : @(8),
										  @"content" : @{@"@type" : @"messageText",
														 @"text" : @{@"@type" : @"formattedText",
																	 @"text" : @"bot view"}}}]}));
	XCTAssertEqualObjects(got[0][@"text"], @"bot view");
}

- (void)testInlineMessageEdits_NameTheInlineIdAndTheNewContent {
	TGClient *c = M();
	__block BOOL ok = NO;

	[[TGSettingsStore shared] editInlineMessageText:@"AAH" text:@"new words"
				  completion:^(BOOL made){ ok = made; }];
	NSDictionary *r = lastM(c, @"editInlineMessageText");
	XCTAssertEqualObjects(r[@"inline_message_id"], @"AAH");
	XCTAssertEqualObjects(r[@"input_message_content"][@"text"][@"text"], @"new words");
	answerM(c, plain(@{@"@type" : @"ok"}));
	XCTAssertTrue(ok);

	[[TGSettingsStore shared] editInlineMessageCaption:@"AAH" caption:@"new caption"
					 completion:^(BOOL made){ ok = made; }];
	r = lastM(c, @"editInlineMessageCaption");
	XCTAssertEqualObjects(r[@"caption"][@"text"], @"new caption");
	answerM(c, plain(@{@"@type" : @"ok"}));
	XCTAssertTrue(ok);

	[[TGSettingsStore shared] clearInlineMessageReplyMarkup:@"AAH" completion:^(BOOL made){ ok = made; }];
	r = lastM(c, @"editInlineMessageReplyMarkup");
	XCTAssertEqualObjects(r[@"reply_markup"][@"@type"], @"replyMarkupInlineKeyboard");
	answerM(c, plain(@{@"@type" : @"ok"}));
	XCTAssertTrue(ok);

	[[TGSettingsStore shared] editInlineMessagePhoto:@"AAH" photoId:55 caption:@"shot"
				   completion:^(BOOL made){ ok = made; }];
	r = lastM(c, @"editInlineMessageMedia");
	XCTAssertEqualObjects(r[@"input_message_content"][@"@type"], @"inputMessagePhoto");
	XCTAssertEqualObjects(r[@"input_message_content"][@"photo"][@"photo"][@"id"], @(55));
	answerM(c, plain(@{@"@type" : @"ok"}));
	XCTAssertTrue(ok);

	[[TGSettingsStore shared] editInlineMessageLiveLocation:@"AAH" latitude:1.5 longitude:2.5
						  completion:^(BOOL made){ ok = made; }];
	r = lastM(c, @"editInlineMessageLiveLocation");
	XCTAssertEqualObjects(r[@"location"][@"location"][@"latitude"], @(1.5));
	XCTAssertEqualObjects(r[@"location"][@"location"][@"longitude"], @(2.5));
	answerM(c, plain(@{@"@type" : @"ok"}));
	XCTAssertTrue(ok);

	// An empty id is not worth a request; the sheet never sends one, and
	// the guard keeps a malformed one from reaching the wire.
	[[TGSettingsStore shared] editInlineMessageText:@"" text:@"x" completion:^(BOOL made){ ok = made; }];
	XCTAssertFalse(ok);
}

// ─── view-once photos and videos ─────────────────────────────────────────────

/// The one-time picture goes out with the same self destruct a one-time voice
/// note uses: gone the moment it is opened, not after a timer.
- (void)testSendPhotoOnce_CarriesImmediateSelfDestruct {
	TGClient *c = M();
	[[TGSendStore shared] sendPhotoAtPath:@"/tmp/once.jpg" viewOnce:YES toChat:7];

	NSDictionary *content = lastM(c, @"sendMessage")[@"input_message_content"];
	XCTAssertEqualObjects(content[@"@type"], @"inputMessagePhoto");
	XCTAssertEqualObjects(content[@"photo"][@"photo"][@"path"], @"/tmp/once.jpg");
	XCTAssertEqualObjects(content[@"self_destruct_type"][@"@type"],
			@"messageSelfDestructTypeImmediately");
}

/// The old send keeps its shape: TDLib's "no self destruct" is a null, and it
/// must not pick up the one-time mark just because the method grew a sibling.
- (void)testSendPhotoPlain_CarriesNoSelfDestruct {
	TGClient *c = M();
	[[TGSendStore shared] sendPhotoAtPath:@"/tmp/plain.jpg" toChat:7];

	NSDictionary *content = lastM(c, @"sendMessage")[@"input_message_content"];
	XCTAssertEqualObjects(content[@"@type"], @"inputMessagePhoto");
	XCTAssertTrue(content[@"self_destruct_type"] == [NSNull null]
			|| content[@"self_destruct_type"] == nil);
}

- (void)testSendVideoOnce_CarriesImmediateSelfDestruct {
	TGClient *c = M();
	[[TGSendStore shared] sendVideoAtPath:@"/tmp/once.mov" viewOnce:YES toChat:7];

	NSDictionary *content = lastM(c, @"sendMessage")[@"input_message_content"];
	XCTAssertEqualObjects(content[@"@type"], @"inputMessageVideo");
	XCTAssertEqualObjects(content[@"video"][@"video"][@"path"], @"/tmp/once.mov");
	XCTAssertEqualObjects(content[@"self_destruct_type"][@"@type"],
			@"messageSelfDestructTypeImmediately");
}

- (void)testSendVideoPlain_CarriesNoSelfDestruct {
	TGClient *c = M();
	[[TGSendStore shared] sendVideoAtPath:@"/tmp/plain.mov" toChat:7];

	NSDictionary *content = lastM(c, @"sendMessage")[@"input_message_content"];
	XCTAssertEqualObjects(content[@"@type"], @"inputMessageVideo");
	XCTAssertTrue(content[@"self_destruct_type"] == [NSNull null]
			|| content[@"self_destruct_type"] == nil);
}

// ─── formatted text with custom emoji (Task E1) ──────────────────────────────

- (void)testSendFormattedText_PutsEntitiesThroughUntouched {
	TGClient *c = M();
	NSDictionary *formatted = @{
		@"@type" : @"formattedText",
		@"text"  : @"hello 😀",
		@"entities" : @[
			@{
				@"@type"  : @"textEntity",
				@"offset" : @(6),
				@"length" : @(2),
				@"type"   : @{
					@"@type"           : @"textEntityTypeCustomEmoji",
					@"custom_emoji_id" : @(9999LL),
				},
			},
		],
	};

	[c sendFormattedText:formatted toChat:123 thread:0 replyTo:0];

	NSDictionary *sent = lastM(c, @"sendMessage");
	XCTAssertEqualObjects(sent[@"chat_id"], @(123));
	XCTAssertTrue(sent[@"topic_id"] == nil || [sent[@"topic_id"] isKindOfClass:NSNull.class]);
	XCTAssertTrue(sent[@"reply_to"] == nil);

	NSDictionary *content = sent[@"input_message_content"];
	XCTAssertEqualObjects(content[@"@type"], @"inputMessageText");
	XCTAssertEqualObjects(content[@"text"][@"text"], @"hello 😀");
	NSArray *entities = content[@"text"][@"entities"];
	XCTAssertEqual(entities.count, 1U);
	XCTAssertEqualObjects(entities[0][@"offset"], @(6));
	XCTAssertEqualObjects(entities[0][@"length"], @(2));
	XCTAssertEqualObjects(entities[0][@"type"][@"custom_emoji_id"], @(9999LL));
}

/// "Add an animated effect": the picked id goes as messageSendOptions.effect_id
/// with every other option field present, silence kept.
- (void)testSendFormattedText_EffectIdBecomesSendOption {
	TGClient *c = M();
	NSDictionary *formatted = @{@"@type" : @"formattedText", @"text" : @"boom", @"entities" : @[]};
	[c sendFormattedText:formatted toChat:5 thread:0 replyTo:0 schedulingState:nil
				 options:@{@"effectId" : @(5104841245755180586LL), @"disable_notification" : @YES}
			  completion:nil];
	NSDictionary *options = lastM(c, @"sendMessage")[@"options"];
	XCTAssertEqualObjects(options[@"@type"], @"messageSendOptions");
	XCTAssertEqualObjects(options[@"effect_id"], @(5104841245755180586LL));
	XCTAssertEqualObjects(options[@"disable_notification"], @YES);
	XCTAssertNotNil(options[@"scheduling_state"]);
}

- (void)testSendFormattedText_ReplyFromAnotherChatNamesThatChat {
	TGClient *c = M();
	NSDictionary *formatted = @{@"@type" : @"formattedText", @"text" : @"x", @"entities" : @[]};
	[c sendFormattedText:formatted toChat:5 thread:0 replyTo:300 schedulingState:nil
				 options:@{@"replyChatId" : @9, @"quote" : @"part", @"quotePosition" : @2} completion:nil];
	NSDictionary *reply = lastM(c, @"sendMessage")[@"reply_to"];
	XCTAssertEqualObjects(reply[@"@type"], @"inputMessageReplyToExternalMessage");
	XCTAssertEqualObjects(reply[@"chat_id"], @9);
	XCTAssertEqualObjects(reply[@"message_id"], @300);
	XCTAssertEqualObjects(reply[@"quote"][@"text"][@"text"], @"part");
	[c sendFormattedText:formatted toChat:5 thread:0 replyTo:300 schedulingState:nil
				 options:@{@"replyChatId" : @5} completion:nil];
	XCTAssertEqualObjects(lastM(c, @"sendMessage")[@"reply_to"][@"@type"], @"inputMessageReplyToMessage");
}

- (void)testSendFormattedText_ReplyToPresentWhenNonZero {
	TGClient *c = M();
	NSDictionary *formatted = @{
		@"@type"    : @"formattedText",
		@"text"     : @"replying",
		@"entities" : @[],
	};

	[c sendFormattedText:formatted toChat:100 thread:200 replyTo:300];

	NSDictionary *sent = lastM(c, @"sendMessage");
	XCTAssertEqualObjects(sent[@"chat_id"], @(100));
	XCTAssertEqual([sent[@"topic_id"][@"message_thread_id"] longLongValue], 200LL);
	XCTAssertEqualObjects(sent[@"reply_to"][@"@type"], @"inputMessageReplyToMessage");
	XCTAssertEqualObjects(sent[@"reply_to"][@"message_id"], @(300));
}

- (void)testSendFormattedText_NilPayloadSendsEmptyFormattedText {
	TGClient *c = M();
	[c sendFormattedText:nil toChat:123 thread:0 replyTo:0];

	NSDictionary *sent = lastM(c, @"sendMessage");
	NSDictionary *content = sent[@"input_message_content"];
	XCTAssertEqualObjects(content[@"text"][@"@type"], @"formattedText");
	XCTAssertEqualObjects(content[@"text"][@"text"], @"");
	XCTAssertEqual([content[@"text"][@"entities"] count], 0U);
}

- (void)testSendFormattedText_LoneDiceEmojiSendsAsDice {
	TGClient *c = M();
	c.diceEmojis = @[@"🎲"];

	[c sendFormattedText:@{@"@type" : @"formattedText", @"text" : @"🎲", @"entities" : @[]}
				  toChat:123 thread:0 replyTo:0];
	XCTAssertEqualObjects(lastM(c, @"sendMessage")[@"input_message_content"],
						  (@{@"@type" : @"inputMessageDice", @"emoji" : @"🎲",
							 @"clear_draft" : @YES}));

	// The keyboard's ball carries a variation selector the list does not.
	c.diceEmojis = @[@"🎲", @"\u26BD"];
	[c sendFormattedText:@{@"@type" : @"formattedText", @"text" : @"\u26BD\uFE0F", @"entities" : @[]}
				  toChat:123 thread:0 replyTo:0];
	XCTAssertEqualObjects(lastM(c, @"sendMessage")[@"input_message_content"][@"emoji"], @"\u26BD");

	// Telegram refuses a dice in a secret chat.
	c.chatsById[@(124)] = [@{@"isSecret" : @YES} mutableCopy];
	[c sendFormattedText:@{@"@type" : @"formattedText", @"text" : @"🎲", @"entities" : @[]}
				  toChat:124 thread:0 replyTo:0];
	XCTAssertEqualObjects(lastM(c, @"sendMessage")[@"input_message_content"][@"@type"],
						  @"inputMessageText");

	// Text around the emoji is text, not a dice.
	[c sendFormattedText:@{@"@type" : @"formattedText", @"text" : @"🎲 hi", @"entities" : @[]}
				  toChat:123 thread:0 replyTo:0];
	XCTAssertEqualObjects(lastM(c, @"sendMessage")[@"input_message_content"][@"@type"],
						  @"inputMessageText");

	// Without the update, the emoji is just text.
	c.diceEmojis = @[];
	[c sendFormattedText:@{@"@type" : @"formattedText", @"text" : @"🎲", @"entities" : @[]}
				  toChat:123 thread:0 replyTo:0];
	XCTAssertEqualObjects(lastM(c, @"sendMessage")[@"input_message_content"][@"@type"],
						  @"inputMessageText");
}

- (void)testEditMessage_CarriesEntities {
	TGClient *c = M();
	NSDictionary *formatted = @{
		@"@type" : @"formattedText",
		@"text"  : @"edited 😀",
		@"entities" : @[
			@{
				@"@type"  : @"textEntity",
				@"offset" : @(7),
				@"length" : @(2),
				@"type"   : @{
					@"@type"           : @"textEntityTypeCustomEmoji",
					@"custom_emoji_id" : @(8888LL),
				},
			},
		],
	};

	[c editMessage:555 inChat:444 formattedText:formatted];
	// The message was sent with its preview off; the edit must not bring it back.
	answerM(c, @{@"@type" : @"message", @"id" : @(555), @"content" : @{@"@type" : @"messageText",
			@"link_preview_options" : @{@"@type" : @"linkPreviewOptions", @"is_disabled" : @YES}}});

	NSDictionary *sent = lastM(c, @"editMessageText");
	XCTAssertEqualObjects(sent[@"chat_id"], @(444));
	XCTAssertEqualObjects(sent[@"message_id"], @(555));

	NSDictionary *content = sent[@"input_message_content"];
	XCTAssertEqualObjects(content[@"@type"], @"inputMessageText");
	XCTAssertEqualObjects(content[@"link_preview_options"][@"is_disabled"], @YES);
	XCTAssertEqualObjects(content[@"text"][@"text"], @"edited 😀");
	NSArray *entities = content[@"text"][@"entities"];
	XCTAssertEqual(entities.count, 1U);
	XCTAssertEqualObjects(entities[0][@"type"][@"custom_emoji_id"], @(8888LL));
}

- (void)testMarkdownParsed_ReturnsInputWhenTDLibAnswersError {
	TGClient *c = M();
	NSDictionary *input = @{
		@"@type"    : @"formattedText",
		@"text"     : @"*hello* 😀",
		@"entities" : @[
			@{
				@"@type"  : @"textEntity",
				@"offset" : @(8),
				@"length" : @(2),
				@"type"   : @{
					@"@type"           : @"textEntityTypeCustomEmoji",
					@"custom_emoji_id" : @(123LL),
				},
			},
		],
	};

	// When td_exec is NULL, executeSynchronously returns nil -> markdownParsed returns input
	[[TGTransport shared] testSetExecute:NULL];
	NSDictionary *out1 = [c markdownParsed:input];
	XCTAssertEqualObjects(out1, input);

	// When td_exec returns error -> markdownParsed returns input
	[[TGTransport shared] testSetExecute:ctFakeTdExecError];
	NSDictionary *out2 = [c markdownParsed:input];
	XCTAssertEqualObjects(out2, input);

	// When td_exec returns formattedText -> returns parsed result
	[[TGTransport shared] testSetExecute:ctFakeTdExecMarkdown];
	NSDictionary *out3 = [c markdownParsed:input];
	XCTAssertEqualObjects(out3[@"text"], @"bold text");
	XCTAssertEqual([out3[@"entities"] count], 1U);

	[[TGTransport shared] testSetExecute:NULL];
}

- (void)testMarkdownForEditing_ReturnsInputWhenTDLibAnswersError {
	TGClient *c = M();
	NSDictionary *input = @{
		@"@type"    : @"formattedText",
		@"text"     : @"hello",
		@"entities" : @[],
	};

	[[TGTransport shared] testSetExecute:NULL];
	NSDictionary *out1 = [c markdownForEditing:input];
	XCTAssertEqualObjects(out1, input);

	[[TGTransport shared] testSetExecute:ctFakeTdExecError];
	NSDictionary *out2 = [c markdownForEditing:input];
	XCTAssertEqualObjects(out2, input);

	[[TGTransport shared] testSetExecute:NULL];
}

- (void)testReplyKeyboard_EnsureChatRowOnUpdateAndDoNotCacheError {
	TGClient *c = M();
	int64_t chatId = 99887766;
	[c.chatsById removeObjectForKey:@(chatId)];

	// updateChatReplyMarkup arriving before mergeChat: still creates the chat row
	// and stores the reply keyboard so opening the chat shows it.
	[c handleUpdate:@{
		@"@type" : @"updateChatReplyMarkup",
		@"chat_id" : @(chatId),
		@"reply_markup_message" : @{
			@"@type" : @"message",
			@"id" : @42,
			@"reply_markup" : @{
				@"@type" : @"replyMarkupShowKeyboard",
				@"rows" : @[@[@{@"text" : @"Start"}]],
			},
		},
	}];
	XCTAssertNotNil(c.chatsById[@(chatId)]);
	XCTAssertEqualObjects(c.chatsById[@(chatId)][@"replyMarkupMessageId"], @42);

	__block NSDictionary *kb = nil;
	[c replyKeyboardForChat:chatId completion:^(NSDictionary *keyboard) {
		kb = keyboard;
	}];
	XCTAssertNotNil(kb);
	XCTAssertEqualObjects(kb[@"rows"], (@[@[@"Start"]]));

	// If replyKeyboard is not cached yet and getMessage returns an error,
	// replyKeyboard must NOT be cached as NSNull so a retry can succeed later.
	[c.chatsById[@(chatId)] removeObjectForKey:@"replyKeyboard"];
	[c replyKeyboardForChat:chatId completion:nil];
	NSData *rawReq = [[TGTransport shared].outbox lastObject];
	NSDictionary *req = [rawReq isKindOfClass:NSData.class]
			? [NSJSONSerialization JSONObjectWithData:rawReq options:0 error:nil]
			: (NSDictionary *)rawReq;
	[c handleUpdate:@{
		@"@type" : @"error",
		@"code" : @404,
		@"message" : @"Not Found",
		@"@extra" : req[@"@extra"] ?: @"",
	}];
	XCTAssertNil(c.chatsById[@(chatId)][@"replyKeyboard"]);
}

@end
