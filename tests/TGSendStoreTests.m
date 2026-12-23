// TGSendStoreTests.m - the send lifecycle: send, refusal, retry, delivery.
//
// The store is the one place a bubble's failed mark and its retry path both
// read. Requests sit in the outbox; the answers arrive through handleUpdate
// exactly as the receive loop delivers them.
#import "TGTestRunner.h"
#import "TGClient.h"
#import "TGClientInternal.h"
#import "TGSendStore.h"
#import "TGMessageStore.h"

@interface TGSendStoreTests : XCTestCase {
	NSMutableArray *_states;
}
@end

static TGClient *TGSSClient(void) {
	TGClient *c = TGClient.shared;
	[c.outbox removeAllObjects];
	[c.pendingRequests removeAllObjects];
	return c;
}

static NSDictionary *TGSSDecode(NSData *data) {
	NSString *json = [[NSString alloc] initWithData:data
										   encoding:NSUTF8StringEncoding];
	NSString *trimmed = [json componentsSeparatedByString:@"\0"][0];
	return [NSJSONSerialization JSONObjectWithData:
			[trimmed dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
}

static NSDictionary *TGSSRequest(TGClient *c, NSString *type, BOOL answered) {
	NSDictionary *found = nil;
	for (NSData *data in c.outbox){
		NSDictionary *request = TGSSDecode(data);
		if (![request[@"@type"] isEqualToString:type])
			continue;
		if (answered && !request[@"@extra"])
			continue;
		found = request;
	}
	return found;
}

static NSDictionary *TGSSMessage(int64_t messageId, int64_t chatId,
							  NSString *sendingType, NSDictionary *error) {
	NSMutableDictionary *m = [@{
		@"@type"       : @"message",
		@"id"          : @(messageId),
		@"chat_id"     : @(chatId),
		@"date"        : @(1700000000),
		@"is_outgoing" : @YES,
		@"content"     : @{
			@"@type" : @"messageText",
			@"text"  : @{@"@type" : @"formattedText", @"text" : @"hello"},
		},
	} mutableCopy];
	if (sendingType){
		NSMutableDictionary *state = [@{@"@type" : sendingType} mutableCopy];
		if (error){
			state[@"error"] = error;
			state[@"can_retry"] = @YES;
		}
		m[@"sending_state"] = state;
	}
	return m;
}

/// Answers the last request that carried @extra, the way tdjson's result does.
static void TGSSAnswer(TGClient *c, NSDictionary *answer) {
	NSDictionary *sent = nil;
	for (NSData *data in c.outbox){
		NSDictionary *request = TGSSDecode(data);
		if (request[@"@extra"])
			sent = request;
	}
	if (!sent)
		return;
	NSMutableDictionary *reply = [answer mutableCopy];
	reply[@"@extra"] = sent[@"@extra"];
	[c handleUpdate:reply];
}

@implementation TGSendStoreTests

- (void)setUp {
	[super setUp];
	_states = [NSMutableArray array];
	[[NSNotificationCenter defaultCenter] addObserver:self
			selector:@selector(sendStateChanged:)
				name:TGSendStoreMessageStateChangedNotification
			  object:nil];
	TGSSClient();
	[[TGSendStore shared] reset];
}

- (void)tearDown {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	_states = nil;
	[super tearDown];
}

- (void)sendStateChanged:(NSNotification *)note {
	[_states addObject:note.userInfo[TGSendStoreStateKey] ?: @(TGSendStateUnknown)];
}

#pragma mark - the lifecycle

- (void)testSendFailedRetrySent {
	TGClient *c = TGSSClient();
	NSDictionary *text = @{@"@type" : @"formattedText", @"text" : @"hello",
						   @"entities" : @[]};

	[[TGSendStore shared] sendFormattedText:text
									 toChat:7 thread:0 replyTo:0
							schedulingState:nil];
	NSDictionary *send = TGSSRequest(c, @"sendMessage", YES);
	XCTAssertNotNil(send, @"sendMessage must reach the outbox");
	XCTAssertEqual([send[@"chat_id"] longLongValue], 7LL);

	TGSSAnswer(c, TGSSMessage(500, 7, @"messageSendingStatePending", nil));
	XCTAssertEqual([[TGSendStore shared] stateForMessageId:500 inChat:7],
				   TGSendStateSending);
	XCTAssertEqualObjects(_states, (@[@(TGSendStateSending)]));

	[c handleUpdate:@{
		@"@type"          : @"updateMessageSendFailed",
		@"message"        : TGSSMessage(500, 7, @"messageSendingStateFailed",
				@{@"@type" : @"error", @"code" : @(429),
				  @"message" : @"Too Many Requests"}),
		@"old_message_id" : @(500),
		@"error"          : @{@"@type" : @"error", @"code" : @(429),
							  @"message" : @"Too Many Requests"},
	}];
	XCTAssertEqual([[TGSendStore shared] stateForMessageId:500 inChat:7],
				   TGSendStateFailed);
	XCTAssertEqualObjects([[TGSendStore shared] failureReasonForMessageId:500
																  inChat:7],
						  @"Too Many Requests");
	XCTAssertTrue([[TGSendStore shared] canRetryMessageId:500 inChat:7]);
	XCTAssertEqualObjects(_states, (@[@(TGSendStateSending),
									  @(TGSendStateFailed)]));

	[[TGSendStore shared] retryMessageId:500 inChat:7];
	NSDictionary *resend = TGSSRequest(c, @"resendMessages", NO);
	XCTAssertNotNil(resend, @"the retry must ask TDLib to resend");
	XCTAssertEqualObjects(resend[@"message_ids"], (@[@(500)]));
	XCTAssertEqual([[TGSendStore shared] stateForMessageId:500 inChat:7],
				   TGSendStateSending);

	[c handleUpdate:@{
		@"@type"          : @"updateMessageSendSucceeded",
		@"message"        : TGSSMessage(501, 7, nil, nil),
		@"old_message_id" : @(500),
	}];
	XCTAssertEqual([[TGSendStore shared] stateForMessageId:501 inChat:7],
				   TGSendStateSent);
	XCTAssertEqual([[TGSendStore shared] stateForMessageId:500 inChat:7],
				   TGSendStateUnknown,
				   @"the temporary id must not keep a record");
	XCTAssertEqualObjects(_states, (@[@(TGSendStateSending),
									  @(TGSendStateFailed),
									  @(TGSendStateSending),
									  @(TGSendStateSent)]));
}

/// updateMessageSendFailed carries the reason at the update level as well;
/// the message's sending_state may only say it failed.
- (void)testFailureReasonFallsBackToTheUpdateError {
	TGClient *c = TGSSClient();
	[[TGSendStore shared] sendFormattedText:
			@{@"@type" : @"formattedText", @"text" : @"hi", @"entities" : @[]}
									 toChat:8 thread:0 replyTo:0
							schedulingState:nil];
	TGSSAnswer(c, TGSSMessage(600, 8, @"messageSendingStatePending", nil));

	[c handleUpdate:@{
		@"@type"          : @"updateMessageSendFailed",
		@"message"        : TGSSMessage(600, 8, @"messageSendingStateFailed", nil),
		@"old_message_id" : @(600),
		@"error"          : @{@"@type" : @"error", @"code" : @(403),
							  @"message" : @"CHAT_WRITE_FORBIDDEN"},
	}];
	XCTAssertEqualObjects([[TGSendStore shared] failureReasonForMessageId:600
																  inChat:8],
						  @"CHAT_WRITE_FORBIDDEN");
}

- (void)testDeleteForgetsTheTrackedFailure {
	TGClient *c = TGSSClient();
	[[TGSendStore shared] sendFormattedText:
			@{@"@type" : @"formattedText", @"text" : @"hi", @"entities" : @[]}
									 toChat:9 thread:0 replyTo:0
							schedulingState:nil];
	TGSSAnswer(c, TGSSMessage(700, 9, @"messageSendingStatePending", nil));
	[c handleUpdate:@{
		@"@type"          : @"updateMessageSendFailed",
		@"message"        : TGSSMessage(700, 9, @"messageSendingStateFailed",
				@{@"@type" : @"error", @"message" : @"Nope"}),
		@"old_message_id" : @(700),
	}];
	XCTAssertEqual([[TGSendStore shared] stateForMessageId:700 inChat:9],
				   TGSendStateFailed);

	[[TGSendStore shared] deleteMessages:@[@(700)] inChat:9 revoke:YES];
	NSDictionary *request = TGSSRequest(c, @"deleteMessages", NO);
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"message_ids"], (@[@(700)]));
	XCTAssertEqual([[TGSendStore shared] stateForMessageId:700 inChat:9],
				   TGSendStateUnknown);
	XCTAssertEqualObjects([[TGSendStore shared] failureReasonForMessageId:700
																  inChat:9], @"");
}

- (void)testAdoptedHistorySeedsFailedWithoutOverwritingLiveState {
	NSDictionary *failed = TGSSMessage(800, 10, @"messageSendingStateFailed",
			@{@"@type" : @"error", @"message" : @"File is too big"});

	[[TGSendStore shared] adoptMessages:@[failed] inChat:10];
	XCTAssertEqual([[TGSendStore shared] stateForMessageId:800 inChat:10],
				   TGSendStateFailed);
	XCTAssertEqualObjects([[TGSendStore shared] failureReasonForMessageId:800
																  inChat:10],
						  @"File is too big");

	// The same page arriving after a retry must not put the failure back.
	[[TGSendStore shared] resendMessages:@[@(800)] inChat:10];
	XCTAssertEqual([[TGSendStore shared] stateForMessageId:800 inChat:10],
				   TGSendStateSending);
	[[TGSendStore shared] adoptMessages:@[failed] inChat:10];
	XCTAssertEqual([[TGSendStore shared] stateForMessageId:800 inChat:10],
				   TGSendStateSending);
}

- (void)testScheduledSendKeepsTheThreadReplyAndSchedule {
	TGClient *c = TGSSClient();
	NSDictionary *whenOnline = [TGClient scheduledWhenOnline];
	[[TGSendStore shared] sendText:@"later" toChat:11 thread:22 replyTo:33
				   schedulingState:whenOnline];

	NSDictionary *request = TGSSRequest(c, @"sendMessage", YES);
	XCTAssertNotNil(request);
	XCTAssertEqual([request[@"topic_id"][@"message_thread_id"] longLongValue], 22LL);
	XCTAssertEqual([request[@"reply_to"][@"message_id"] longLongValue], 33LL);
	XCTAssertEqualObjects(request[@"scheduling_state"][@"@type"],
						  @"messageSchedulingStateSendWhenOnline");
	// The current schema carries the state inside messageSendOptions; the
	// top-level copy stays for the older request shape.
	XCTAssertEqualObjects(request[@"options"][@"scheduling_state"][@"@type"],
						  @"messageSchedulingStateSendWhenOnline");
}

- (void)testSilentTextSendTurnsOffNotifications {
	TGClient *c = TGSSClient();
	[[TGSendStore shared] sendText:@"quiet" toChat:11 thread:0 replyTo:0
				   schedulingState:nil silent:YES];

	NSDictionary *request = TGSSRequest(c, @"sendMessage", YES);
	XCTAssertEqualObjects(request[@"options"][@"@type"], @"messageSendOptions");
	XCTAssertTrue([request[@"options"][@"disable_notification"] boolValue]);
	XCTAssertEqualObjects(request[@"options"][@"scheduling_state"], [NSNull null]);
}

- (void)testSilentFormattedSendTurnsOffNotifications {
	TGClient *c = TGSSClient();
	NSDictionary *text = @{@"@type" : @"formattedText", @"text" : @"quiet",
						   @"entities" : @[]};
	[[TGSendStore shared] sendFormattedText:text toChat:11 thread:0 replyTo:0
							schedulingState:nil silent:YES];

	NSDictionary *request = TGSSRequest(c, @"sendMessage", YES);
	XCTAssertTrue([request[@"options"][@"disable_notification"] boolValue]);
	XCTAssertEqualObjects(request[@"options"][@"@type"], @"messageSendOptions");
}

- (void)testRepeatedScheduledSendCarriesThePeriod {
	TGClient *c = TGSSClient();
	NSDictionary *state = [TGMessageStore scheduledAtDate:1700000000 repeatPeriod:86400];
	[[TGSendStore shared] sendText:@"daily" toChat:11 thread:0 replyTo:0
				   schedulingState:state];

	NSDictionary *request = TGSSRequest(c, @"sendMessage", YES);
	NSDictionary *options = request[@"options"][@"scheduling_state"];
	XCTAssertEqualObjects(options[@"@type"], @"messageSchedulingStateSendAtDate");
	XCTAssertEqual([options[@"repeat_period"] integerValue], 86400LL);
	XCTAssertEqual([options[@"send_date"] integerValue], 1700000000LL);
}

- (void)testMediaSendUsesTheSameOutboundStore {
	TGClient *c = TGSSClient();
	[[TGSendStore shared] sendStickerWithFileId:123 toChat:12 thread:0];

	NSDictionary *request = TGSSRequest(c, @"sendMessage", NO);
	XCTAssertNotNil(request);
	XCTAssertEqual([request[@"chat_id"] longLongValue], 12LL);
	XCTAssertEqualObjects(request[@"input_message_content"][@"@type"],
						  @"inputMessageSticker");
}

- (void)testDocumentSendCarriesForceFileAndCaption {
	TGClient *c = TGSSClient();
	[[TGSendStore shared] sendDocumentAtPath:@"/tmp/report.pdf" caption:@"report"
									  toChat:7 thread:0];
	NSDictionary *request = TGSSRequest(c, @"sendMessage", NO);
	XCTAssertNotNil(request);
	NSDictionary *content = request[@"input_message_content"];
	XCTAssertEqualObjects(content[@"@type"], @"inputMessageDocument");
	XCTAssertTrue([content[@"document"][@"disable_content_type_detection"] boolValue]);
	XCTAssertEqualObjects(content[@"caption"][@"text"], @"report");
}

- (void)testAudioSendCarriesTitlePerformerAndDuration {
	TGClient *c = TGSSClient();
	[[TGSendStore shared] sendAudioAtPath:@"/tmp/track.m4a" title:@"Track"
								performer:@"Artist" duration:183 caption:@""
								   toChat:7 thread:0];
	NSDictionary *request = TGSSRequest(c, @"sendMessage", NO);
	XCTAssertNotNil(request);
	NSDictionary *audio = request[@"input_message_content"][@"audio"];
	XCTAssertEqualObjects(audio[@"title"], @"Track");
	XCTAssertEqualObjects(audio[@"performer"], @"Artist");
	XCTAssertEqual([audio[@"duration"] integerValue], 183LL);
	XCTAssertEqualObjects(request[@"input_message_content"][@"caption"], [NSNull null]);
}


- (void)testGIFCaptionRidesTheAnimationContent {
	TGClient *c = TGSSClient();
	[[TGSendStore shared] sendAnimation:@{@"fileId" : @(44), @"duration" : @(2)}
								 caption:@"funny" toChat:7 thread:0];
	NSDictionary *request = TGSSRequest(c, @"sendMessage", NO);
	XCTAssertEqualObjects(request[@"input_message_content"][@"caption"][@"text"], @"funny");
}

- (void)testViewOnceTimerUsesTheTimerDestruct {
	TGClient *c = TGSSClient();
	[[TGSendStore shared] sendPhotoAtPath:@"/tmp/p.jpg" viewOnce:YES seconds:30
								   toChat:7];
	NSDictionary *request = TGSSRequest(c, @"sendMessage", NO);
	NSDictionary *destruct = request[@"input_message_content"][@"self_destruct_type"];
	XCTAssertEqualObjects(destruct[@"@type"], @"messageSelfDestructTypeTimer");
	XCTAssertEqual([destruct[@"self_destruct_time"] integerValue], 30LL);
}

- (void)testSendInlineQueryResultBuildsCorrectRequest {
	TGClient *c = TGSSClient();
	[[TGSendStore shared] sendInlineQueryResult:@"res123" queryId:987654 toChat:42 thread:100];
	NSDictionary *req = TGSSRequest(c, @"sendInlineQueryResultMessage", NO);
	XCTAssertNotNil(req);
	XCTAssertEqualObjects(req[@"chat_id"], @(42));
	XCTAssertEqual([req[@"topic_id"][@"message_thread_id"] longLongValue], 100LL);
	XCTAssertEqualObjects(req[@"query_id"], @(987654));
	XCTAssertEqualObjects(req[@"result_id"], @"res123");
}

/// A bot's "share my phone number" key sent the key's label; the bot wants the
/// user's own contact, with user_id, which is how it knows the number is
/// theirs (official sends TelegramMediaContact with the user's peer id).
- (void)testOwnContactCarriesTheUsersId {
	TGClient *c = TGSSClient();
	NSDictionary *saved = c.me;
	c.me = @{@"id" : @(4242), @"first_name" : @"Ann", @"last_name" : @"Lee",
			 @"phone" : @"15551234"};   // the key TGUpdateHandlers stores it under
	[[TGSendStore shared] sendOwnContactToChat:77];
	NSDictionary *contact = TGSSRequest(c, @"sendMessage", NO)[@"input_message_content"][@"contact"];
	c.me = saved;
	XCTAssertEqual([contact[@"user_id"] longLongValue], 4242LL);
	XCTAssertEqualObjects(contact[@"phone_number"], @"15551234");
	XCTAssertEqualObjects(contact[@"first_name"], @"Ann");
	XCTAssertEqualObjects(contact[@"last_name"], @"Lee");
}

/// A reply to a story went out as a plain message: the poster could not tell
/// which story it answers.
- (void)testStoryReplyAndForwardNameTheStory {
	TGClient *c = TGSSClient();
	[[TGSendStore shared] sendText:@"Nice" asReplyToStory:9 ofChat:5];
	NSDictionary *reply = TGSSRequest(c, @"sendMessage", NO);
	XCTAssertEqualObjects(reply[@"chat_id"], @5);
	XCTAssertEqualObjects(reply[@"reply_to"][@"@type"], @"inputMessageReplyToStory");
	XCTAssertEqualObjects(reply[@"reply_to"][@"story_id"], @9);
	c = TGSSClient();
	[[TGSendStore shared] forwardStory:9 ofChat:5 toChat:7];
	NSDictionary *sent = TGSSRequest(c, @"sendMessage", NO);
	XCTAssertEqualObjects(sent[@"chat_id"], @7);
	XCTAssertEqualObjects(sent[@"input_message_content"][@"story_poster_chat_id"], @5);
}

/// The bot named for venues is asked with the place, and its venue goes out whole.
- (void)testPlacesNearAndVenue {
	TGClient *c = TGSSClient();
	__block NSArray *venues = nil;
	[[TGSendStore shared] placesNearLatitude:52.5 longitude:13.4 query:@"cafe" inChat:7
			completion:^(NSArray *found){ venues = found; }];
	XCTAssertNotNil(TGSSRequest(c, @"searchPublicChat", NO)[@"username"]);
	TGSSAnswer(c, @{@"@type" : @"chat", @"id" : @99, @"type" : @{@"@type" : @"chatTypePrivate", @"user_id" : @99}});
	NSDictionary *ask = TGSSRequest(c, @"getInlineQueryResults", NO);
	XCTAssertEqualObjects(ask[@"user_location"][@"latitude"], @52.5);
	NSDictionary *cafe = @{@"@type" : @"venue", @"title" : @"Cafe", @"address" : @"Street 1", @"provider" : @"foursquare", @"id" : @"x"};
	TGSSAnswer(c, @{@"@type" : @"inlineQueryResults", @"results" : @[
			@{@"@type" : @"inlineQueryResultVenue", @"id" : @"1", @"venue" : cafe}]});
	XCTAssertEqualObjects(venues, @[cafe]);
	[[TGSendStore shared] sendVenue:venues[0] toChat:7 thread:0];
	XCTAssertEqualObjects(TGSSRequest(c, @"sendMessage", NO)[@"input_message_content"][@"venue"][@"id"], @"x");
}

- (void)testTargetsCoverOnlyTheirKindsOfChat {
	TGClient *c = TGSSClient();
	c.rawUsersById = (id)[@{@5 : @{@"type" : @{@"@type" : @"userTypeRegular"}}, @6 : @{@"type" : @{@"@type" : @"userTypeBot"}}} mutableCopy];
	TGSendStore *store = [TGSendStore shared];
	NSDictionary *people = @{@"allowUsers" : @YES, @"allowBots" : @NO, @"allowGroups" : @NO, @"allowSelf" : @YES};
	XCTAssertTrue([store targets:people ofBot:9 coverChat:5]);
	XCTAssertFalse([store targets:people ofBot:9 coverChat:6]);
	XCTAssertTrue([store targets:people ofBot:6 coverChat:6]);
	XCTAssertFalse([store targets:people ofBot:9 coverChat:-100]);
	c.rawUsersById = nil;
}

- (void)testPaidPhotosCarryTheirPrice {
	TGClient *c = TGSSClient();
	[[TGSendStore shared] sendPaidPhotosAtPaths:@[@"/a.jpg", @"/b.jpg"] stars:50 caption:@"Hi" toChat:-100];
	NSDictionary *content = TGSSRequest(c, @"sendMessage", NO)[@"input_message_content"];
	XCTAssertEqualObjects(content[@"@type"], @"inputMessagePaidMedia");
	XCTAssertEqualObjects(content[@"star_count"], @50);
	XCTAssertEqual([content[@"paid_media"] count], (NSUInteger)2);
	XCTAssertEqualObjects(content[@"paid_media"][1][@"type"][@"@type"], @"inputPaidMediaTypePhoto");
}

@end
