// TGMessageStoreTests.m - the Chat message boundary forwards to the client.
//
// The store is the only type a Chat screen imports. Until a method grows its
// own state, it must answer exactly what TGClient answers, including the
// properties and callbacks the chat hands back.
#import "TGTestRunner.h"
#import "TGClient.h"

FOUNDATION_EXPORT NSDictionary *TGInlineBotEntryFromUser(NSDictionary *user);
#import "TGClientInternal.h"
#import "TGMessageStore.h"

@interface TGMessageStoreTests : XCTestCase @end

@implementation TGMessageStoreTests

- (void)setUp {
	[[TGClient shared].outbox removeAllObjects];
}

- (void)testReadPropertiesAreTheClientsOwn {
	[TGClient shared].me = @{@"id" : @(1001), @"first_name" : @"Ann"};
	XCTAssertEqual([TGMessageStore shared].savedMessagesChatId,
				   [TGClient shared].savedMessagesChatId);
	XCTAssertEqualObjects([TGMessageStore shared].me, [TGClient shared].me);
	XCTAssertEqualObjects([TGMessageStore shared].chats, [TGClient shared].chats);
}

- (void)testMessageActionsReachTheOutbox {
	[[TGMessageStore shared] reactTo:5 inChat:7 emoji:@"\U0001F44D"];

	NSDictionary *request = nil;
	for (NSData *data in [TGClient shared].outbox){
		NSString *json = [[NSString alloc] initWithData:data
											   encoding:NSUTF8StringEncoding];
		NSString *trimmed = [json componentsSeparatedByString:@"\0"][0];
		NSDictionary *parsed = [NSJSONSerialization JSONObjectWithData:
				[trimmed dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
		if ([parsed[@"@type"] isEqualToString:@"addMessageReaction"])
			request = parsed;
	}
	XCTAssertNotNil(request);
	XCTAssertEqual([request[@"message_id"] longLongValue], 5LL);
	XCTAssertEqual([request[@"chat_id"] longLongValue], 7LL);
}

- (void)testCallbacksAreTheClientSlots {
	__block int64_t seenChat = 0;
	[TGMessageStore shared].onMessage = ^(int64_t chatId, NSDictionary *message,
			int64_t deletedId){
		seenChat = chatId;
	};
	XCTAssertNotNil([TGClient shared].onMessage);
	[TGClient shared].onMessage(42, nil, 0);
	XCTAssertEqual(seenChat, 42LL);
	[TGMessageStore shared].onMessage = nil;
	XCTAssertNil([TGClient shared].onMessage);
}

/// Chats stack (chat > profile > Send Message). With one slot the inner chat
/// took the feed and cleared it on the way out; the outer one heard nothing
/// after that. Each screen has a listener of its own now.
- (void)testTwoChatListenersEachHearTheirOwnChat {
	TGMessageStore *store = [TGMessageStore shared];
	TGClient *c = [TGClient shared];
	__block NSInteger outer = 0, inner = 0, typing = 0;
	id outerToken = [store addListenerForChat:10 thread:0
			onMessage:nil onChanged:^(NSSet *ids){ outer++; }
			onChatAction:^(NSString *action){ typing++; }
			onSecretChat:nil];
	id innerToken = [store addListenerForChat:20 thread:0
			onMessage:nil onChanged:^(NSSet *ids){ inner++; }
			onChatAction:nil onSecretChat:nil];

	[c handleUpdate:@{@"@type" : @"updateMessageContent", @"chat_id" : @(10), @"message_id" : @(1)}];
	[c handleUpdate:@{@"@type" : @"updateMessageContent", @"chat_id" : @(20), @"message_id" : @(2)}];
	XCTAssertEqual(outer, (NSInteger)1);
	XCTAssertEqual(inner, (NSInteger)1);

	// The inner chat is popped. The outer one goes on hearing.
	[store removeChatListener:innerToken];
	[c handleUpdate:@{@"@type" : @"updateMessageContent", @"chat_id" : @(10), @"message_id" : @(1)}];
	[c handleUpdate:@{@"@type" : @"updateMessageContent", @"chat_id" : @(20), @"message_id" : @(2)}];
	XCTAssertEqual(outer, (NSInteger)2);
	XCTAssertEqual(inner, (NSInteger)1);

	[c handleUpdate:@{@"@type" : @"updateChatAction", @"chat_id" : @(10),
					  @"sender_id" : @{@"@type" : @"messageSenderUser", @"user_id" : @(7)},
					  @"action" : @{@"@type" : @"chatActionTyping"}}];
	XCTAssertEqual(typing, (NSInteger)1);

	[store removeChatListener:outerToken];
	[c handleUpdate:@{@"@type" : @"updateMessageContent", @"chat_id" : @(10), @"message_id" : @(1)}];
	XCTAssertEqual(outer, (NSInteger)2);
}

/// "typing..." came up in every topic of a forum while the person wrote in one.
- (void)testTypingReachesOnlyTheTopicItIsIn {
	TGMessageStore *store = [TGMessageStore shared];
	TGClient *c = [TGClient shared];
	__block NSInteger five = 0, seven = 0, whole = 0;
	id a = [store addListenerForChat:30 thread:5 onMessage:nil onChanged:nil
			onChatAction:^(NSString *action){ five++; } onSecretChat:nil];
	id b = [store addListenerForChat:30 thread:7 onMessage:nil onChanged:nil
			onChatAction:^(NSString *action){ seven++; } onSecretChat:nil];
	id w = [store addListenerForChat:30 thread:0 onMessage:nil onChanged:nil
			onChatAction:^(NSString *action){ whole++; } onSecretChat:nil];
	[c handleUpdate:@{@"@type" : @"updateChatAction", @"chat_id" : @(30),
					  @"topic_id" : @{@"@type" : @"messageTopicForum", @"forum_topic_id" : @(5)},
					  @"sender_id" : @{@"@type" : @"messageSenderUser", @"user_id" : @(7)},
					  @"action" : @{@"@type" : @"chatActionTyping"}}];
	XCTAssertEqual(five, (NSInteger)1);
	XCTAssertEqual(seven, (NSInteger)0);
	XCTAssertEqual(whole, (NSInteger)1);
	[store removeChatListener:a];
	[store removeChatListener:b];
	[store removeChatListener:w];
}

/// B130: whatever was written in the group landed in the topic on screen.
- (void)testNewMessageReachesOnlyTheTopicItIsIn {
	TGMessageStore *store = [TGMessageStore shared];
	TGClient *c = [TGClient shared];
	NSMutableArray *five = [NSMutableArray array], *whole = [NSMutableArray array];
	__block int64_t deleted = 0;
	id a = [store addListenerForChat:31 thread:5 onMessage:^(NSDictionary *message, int64_t deletedId){
		if (message) [five addObject:message[@"id"]]; else deleted = deletedId;
	} onChanged:nil onChatAction:nil onSecretChat:nil];
	id w = [store addListenerForChat:31 thread:0 onMessage:^(NSDictionary *message, int64_t deletedId){
		if (message) [whole addObject:message[@"id"]];
	} onChanged:nil onChatAction:nil onSecretChat:nil];
	NSArray *topics = @[
		@{@"@type" : @"messageTopicForum", @"forum_topic_id" : @5},
		@{@"@type" : @"messageTopicForum", @"forum_topic_id" : @7},
		@{@"@type" : @"messageTopicThread", @"message_thread_id" : @5},
		@{@"@type" : @"messageTopicThread", @"message_thread_id" : @7},
		@{@"@type" : @"messageTopicSavedMessages", @"saved_messages_topic_id" : @5},
		@{@"@type" : @"messageTopicSavedMessages", @"saved_messages_topic_id" : @7},
		[NSNull null],
	];
	for (NSUInteger i = 0; i < topics.count; i++)
		[c handleUpdate:@{@"@type" : @"updateNewMessage", @"message" : @{
			@"@type" : @"message", @"id" : @(i + 1), @"chat_id" : @31, @"topic_id" : topics[i],
			@"content" : @{@"@type" : @"messageText"}}}];
	XCTAssertEqualObjects(five, (@[@1, @3, @5]));
	XCTAssertEqual(whole.count, topics.count);

	// Your own, once the server has it, and a deletion, which names no topic.
	[c handleUpdate:@{@"@type" : @"updateMessageSendSucceeded", @"old_message_id" : @90, @"message" : @{
		@"@type" : @"message", @"id" : @91, @"chat_id" : @31, @"topic_id" : topics[1],
		@"content" : @{@"@type" : @"messageText"}}}];
	XCTAssertEqualObjects(five, (@[@1, @3, @5]));
	XCTAssertEqual(deleted, (int64_t)90);
	[store removeChatListener:a];
	[store removeChatListener:w];
}

- (void)testClassSchedulingHelpersAnswerTheSameRecords {
	XCTAssertEqualObjects([TGMessageStore scheduledWhenOnline],
						  [TGClient scheduledWhenOnline]);
	XCTAssertEqualObjects([TGMessageStore scheduledAtDate:1700000000],
						  [TGClient scheduledAtDate:1700000000]);
	XCTAssertEqualObjects([TGMessageStore scheduledAtDate:1700000000 repeatPeriod:86400],
						  [TGClient scheduledAtDate:1700000000 repeatPeriod:86400]);
	XCTAssertEqual([[TGMessageStore scheduledAtDate:1700000000 repeatPeriod:86400][@"repeat_period"]
			integerValue], 86400LL);
}

- (void)testStoreAnswersTheDeclaredSelectorAtRuntime {
	XCTAssertTrue([[TGMessageStore shared]
			respondsToSelector:@selector(titleForChat:)]);
	XCTAssertTrue([[TGMessageStore shared]
			respondsToSelector:@selector(reactTo:inChat:emoji:)]);
}


- (void)testBotCommandRows_FlattenEveryBot {
	NSArray *rows = TGBotCommandRows(@[
		@{@"bot_user_id" : @7, @"commands" : @[@{@"command" : @"start", @"description" : @"Go"}]},
		@{@"bot_user_id" : @8, @"commands" : @[@{@"command" : @"help", @"description" : @"?"},
											   @{@"command" : @"", @"description" : @"dropped"}]}]);
	XCTAssertEqual(rows.count, (NSUInteger)2);
	XCTAssertEqualObjects(rows[1][@"command"], @"help");
	XCTAssertEqualObjects(rows[1][@"botId"], @8);
	XCTAssertEqual(TGBotCommandRows((id)[NSNull null]).count, (NSUInteger)0);
}

- (void)testPinnedMessagesBuildsSearchFilter {
	[[TGMessageStore shared] pinnedMessagesForChat:555 thread:0 completion:nil];
	NSDictionary *request = nil;
	for (NSData *data in [TGClient shared].outbox){
		NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
		NSString *trimmed = [json componentsSeparatedByString:@"\0"][0];
		NSDictionary *parsed = [NSJSONSerialization JSONObjectWithData:
				[trimmed dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
		if ([parsed[@"@type"] isEqualToString:@"searchChatMessages"])
			request = parsed;
	}
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"chat_id"], @(555));
	XCTAssertEqualObjects(request[@"filter"][@"@type"], @"searchMessagesFilterPinned");
}

- (void)testQueryInlineBotBuildsSearchPublicChatRequest {
	[[TGMessageStore shared] queryInlineBot:@"gif" query:@"cat" inChat:777 completion:nil];
	NSDictionary *request = nil;
	for (NSData *data in [TGClient shared].outbox){
		NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
		NSString *trimmed = [json componentsSeparatedByString:@"\0"][0];
		NSDictionary *parsed = [NSJSONSerialization JSONObjectWithData:
				[trimmed dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
		if ([parsed[@"@type"] isEqualToString:@"searchPublicChat"])
			request = parsed;
	}
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"username"], @"gif");
}

- (void)testForwardMessagesWithOptionsBuildsCorrectRequest {
	[[TGMessageStore shared] forwardMessages:@[@(123), @(456)]
	                                fromChat:10
	                                  toChat:20
	                                sendCopy:YES
	                           removeCaption:YES];
	NSDictionary *request = nil;
	for (NSData *data in [TGClient shared].outbox){
		NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
		NSString *trimmed = [json componentsSeparatedByString:@"\0"][0];
		NSDictionary *parsed = [NSJSONSerialization JSONObjectWithData:
				[trimmed dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
		if ([parsed[@"@type"] isEqualToString:@"forwardMessages"])
			request = parsed;
	}
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"from_chat_id"], @(10));
	XCTAssertEqualObjects(request[@"chat_id"], @(20));
	XCTAssertEqualObjects(request[@"message_ids"], (@[@(123), @(456)]));
	XCTAssertEqualObjects(request[@"send_copy"], @YES);
	XCTAssertEqualObjects(request[@"remove_caption"], @YES);
}

- (void)testSendFormattedTextWithQuoteBuildsInputTextQuote {
	[[TGSendStore shared] sendFormattedText:@{@"@type" : @"formattedText", @"text" : @"replying"}
	                                 toChat:42
	                                 thread:0
	                                replyTo:99
	                        schedulingState:nil
	                                options:@{@"quote" : @"quoted excerpt"}];
	NSDictionary *request = nil;
	for (NSData *data in [TGClient shared].outbox){
		NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
		NSString *trimmed = [json componentsSeparatedByString:@"\0"][0];
		NSDictionary *parsed = [NSJSONSerialization JSONObjectWithData:
				[trimmed dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
		if ([parsed[@"@type"] isEqualToString:@"sendMessage"] && [parsed[@"chat_id"] isEqual:@(42)])
			request = parsed;
	}
	XCTAssertNotNil(request);
	NSDictionary *replyTo = request[@"reply_to"];
	XCTAssertEqualObjects(replyTo[@"@type"], @"inputMessageReplyToMessage");
	XCTAssertEqualObjects(replyTo[@"message_id"], @(99));
	NSDictionary *quote = replyTo[@"quote"];
	XCTAssertNotNil(quote);
	XCTAssertEqualObjects(quote[@"@type"], @"inputTextQuote");
	XCTAssertEqualObjects(quote[@"text"][@"text"], @"quoted excerpt");
}

- (void)testInlineBotEntryReadsPlaceholderAndFlags {
	NSDictionary *entry = TGInlineBotEntryFromUser(@{
		@"id" : @901,
		@"username" : @"gif",
		@"first_name" : @"Tenor",
		@"type" : @{
			@"@type" : @"userTypeBot",
			@"is_inline" : @YES,
			@"need_location" : @YES,
			@"inline_query_placeholder" : @"Search GIFs",
		},
	});
	XCTAssertEqualObjects(entry[@"username"], @"gif");
	XCTAssertEqualObjects(entry[@"inlinePlaceholder"], @"Search GIFs");
	XCTAssertEqualObjects(entry[@"isInline"], @YES);
	XCTAssertEqualObjects(entry[@"needLocation"], @YES);
}

@end
