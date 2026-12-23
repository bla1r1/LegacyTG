// TGClientDraftsTests.m — the requests behind the daily things that were
// missing: the draft, "typing...", taking a reaction off, marking a voice
// note played, resending what failed, pinning, and the self-set unread dot.
//
// Each of these is one request, and each was absent rather than wrong, so
// what a test can hold is the shape that goes out and the shape that comes
// back in. tdjson is never loaded on the host, so requests sit in the outbox
// where they can be read.
#import "TGTestRunner.h"
#import "TGSuggestedOffer.h"
#import "TGSendStore.h"
#import "TGMessageStore.h"
#import "TGClient.h"
#import "TGClientInternal.h"
#import "TGPasscode.h"
#import "TGURLSafety.h"

@interface TGClientDraftsTests : XCTestCase @end

static TGClient *D(void) {
	TGClient *c = TGClient.shared;
	[c.outbox removeAllObjects];
	[c.chatsById removeAllObjects];
	return c;
}

/// The last outbox request whose JSON names this type, decoded. Last, not
/// first: a test that sends twice is asking about the second one.
static NSDictionary *lastRequestOfType(TGClient *c, NSString *type) {
	NSString *needle = [NSString stringWithFormat:@"\"%@\"", type];
	NSDictionary *found = nil;
	for (NSData *d in c.outbox){
		NSString *json = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
		if (![json containsString:needle])
			continue;
		NSString *trimmed = [json componentsSeparatedByString:@"\0"][0];
		NSDictionary *request = [NSJSONSerialization JSONObjectWithData:
				[trimmed dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
		if ([request[@"@type"] isEqualToString:type])
			found = request;
	}
	return found;
}

static NSUInteger countRequestsOfType(TGClient *c, NSString *type) {
	NSUInteger n = 0;
	for (NSData *d in c.outbox){
		NSString *json = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
		NSString *trimmed = [json componentsSeparatedByString:@"\0"][0];
		NSDictionary *request = [NSJSONSerialization JSONObjectWithData:
				[trimmed dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
		if ([request[@"@type"] isEqualToString:type])
			n++;
	}
	return n;
}

@implementation TGClientDraftsTests

#pragma mark - drafts

/// The whole point of the draft: text typed and not sent has to leave the
/// device, or it is lost the moment the chat closes.
- (void)testDraft_CarriesTheTextAsFormattedText {
	TGClient *c = D();
	[c setDraft:@"half a thought" inChat:7 thread:0 replyTo:0];

	NSDictionary *r = lastRequestOfType(c, @"setChatDraftMessage");
	XCTAssertNotNil(r, @"setChatDraftMessage must reach the outbox");
	XCTAssertEqual([r[@"chat_id"] longLongValue], 7LL);
	XCTAssertEqualObjects(r[@"draft_message"][@"content"][@"@type"], @"draftMessageContentText");
	XCTAssertEqualObjects(r[@"draft_message"][@"content"][@"text"][@"text"], @"half a thought");
	XCTAssertNil(r[@"draft_message"][@"input_message_text"], @"TDLib no longer has this field");
}

/// Clearing is the absence of draft_message, not an empty one: TDLib reads an
/// empty inputMessageText as an error and would leave the old draft standing.
- (void)testDraft_EmptyTextClearsRatherThanSendsAnEmptyDraft {
	TGClient *c = D();
	[c setDraft:@"" inChat:7 thread:0 replyTo:0];

	NSDictionary *r = lastRequestOfType(c, @"setChatDraftMessage");
	XCTAssertNotNil(r);
	XCTAssertNil(r[@"draft_message"], @"an empty draft must be no draft at all");
}

/// A draft written as a reply has to come back as a reply, or the thread is
/// lost between devices.
- (void)testDraft_KeepsWhatItWasReplyingTo {
	TGClient *c = D();
	[c setDraft:@"on second thought" inChat:7 thread:0 replyTo:99];

	NSDictionary *draft = lastRequestOfType(c, @"setChatDraftMessage")[@"draft_message"];
	XCTAssertEqualObjects(draft[@"reply_to"][@"@type"], @"inputMessageReplyToMessage");
	XCTAssertEqual([draft[@"reply_to"][@"message_id"] longLongValue], 99LL);
}

/// A post offered to a channel keeps its price and date with the draft, both ways.
- (void)testDraft_KeepsTheOfferOfASuggestedPost {
	TGClient *c = D();
	NSDictionary *offer = TGSuggestedOffer(50, 1900000000);
	[c setDraft:@"my post" inChat:7 thread:0 replyTo:0 offer:offer];
	NSDictionary *draft = lastRequestOfType(c, @"setChatDraftMessage")[@"draft_message"];
	XCTAssertEqualObjects(draft[@"suggested_post_info"], offer);
	XCTAssertEqualObjects(TGDraftMessageOffer(draft), offer);
	XCTAssertNil(TGDraftMessageOffer(@{@"suggested_post_info" : [NSNull null]}));
}

- (void)testSuggestedOffer_Line {
	XCTAssertEqualObjects(TGSuggestedOfferLine(TGSuggestedOffer(0, 0)), @"Tap to offer a price for publishing");
	XCTAssertEqualObjects(TGSuggestedOfferLine(TGSuggestedOffer(50, 0)), @"50 Stars for publishing anytime");
	XCTAssertTrue([TGSuggestedOfferLine(TGSuggestedOffer(1, 1900000000)) hasPrefix:@"1 Star, "]);
	XCTAssertEqualObjects(TGSuggestedOfferLine((@{@"price" : @{@"@type" : @"suggestedPostPriceGram", @"gram_cent_count" : @250}})),
			@"2.5 GRAM for publishing anytime");
}

/// A rich draft of another device reached the chat list as no draft at all.
- (void)testDraft_ARichOneIsReadByItsWords {
	NSDictionary *draft = @{@"content" : @{@"@type" : @"draftMessageContentRichMessage", @"message" : @{@"blocks" : @[
			@{@"@type" : @"pageBlockParagraph", @"text" : @{@"@type" : @"richTextPlain", @"text" : @"one"}},
			@{@"@type" : @"pageBlockParagraph", @"text" : @{@"@type" : @"richTextPlain", @"text" : @"two"}}]}}};
	XCTAssertEqualObjects(TGDraftMessageText(draft), @"one\ntwo");
}

/// The chat list shows a draft in place of the last message, so it must be
/// readable the moment it is set and not a round trip later.
- (void)testDraft_IsReadableBackFromTheCacheAtOnce {
	TGClient *c = D();
	c.chatsById[@(7)] = [@{@"id" : @(7), @"title" : @"Someone"} mutableCopy];

	[c setDraft:@"pending" inChat:7 thread:0 replyTo:0];
	XCTAssertEqualObjects([c draftForChat:7], @"pending");

	[c setDraft:@"" inChat:7 thread:0 replyTo:0];
	XCTAssertEqualObjects([c draftForChat:7], @"");
}

/// A chat nobody has loaded has no draft rather than nil, because the caller
/// puts the answer straight into a text field.
- (void)testDraft_UnknownChatIsEmptyAndNotNil {
	XCTAssertEqualObjects([D() draftForChat:4242], @"");
}

#pragma mark - typing

- (void)testTyping_SendsTheActionAndCancelsWithTheSameShape {
	TGClient *c = D();
	[[TGMessageStore shared] sendTypingToChat:5 thread:3];
	NSDictionary *typing = lastRequestOfType(c, @"sendChatAction");
	XCTAssertEqualObjects(typing[@"action"][@"@type"], @"chatActionTyping");
	XCTAssertNotNil(typing[@"topic_id"]);

	[[TGMessageStore shared] cancelTypingInChat:5 thread:3];
	XCTAssertEqualObjects(lastRequestOfType(c, @"sendChatAction")[@"action"][@"@type"],
						  @"chatActionCancel");
	XCTAssertEqual(countRequestsOfType(c, @"sendChatAction"), (NSUInteger)2);
}

#pragma mark - reactions

/// Putting one on worked; taking it off had no request at all, which is why
/// a reaction could not be undone.
- (void)testReaction_RemoveSendsTheEmojiItIsRemoving {
	TGClient *c = D();
	[[TGMessageStore shared] removeReaction:@"\U0001F44D" fromMessage:11 inChat:7];

	NSDictionary *r = lastRequestOfType(c, @"removeMessageReaction");
	XCTAssertNotNil(r);
	XCTAssertEqual([r[@"message_id"] longLongValue], 11LL);
	XCTAssertEqualObjects(r[@"reaction_type"][@"emoji"], @"\U0001F44D");
}

/// Nothing to remove means nothing sent: the menu offers Remove only when
/// there is one, and a stray request would clear someone else's.
- (void)testReaction_RemoveWithNoEmojiSendsNothing {
	TGClient *c = D();
	[[TGMessageStore shared] removeReaction:nil fromMessage:11 inChat:7];
	[[TGMessageStore shared] removeReaction:@"" fromMessage:11 inChat:7];
	XCTAssertEqual(countRequestsOfType(c, @"removeMessageReaction"), (NSUInteger)0);
}

/// The menu needs to know which emoji is yours to offer taking it back off,
/// and is_chosen is the only thing that says so.
- (void)testReaction_MyOwnIsTheChosenOne {
	NSDictionary *m = @{@"interaction_info" : @{@"reactions" : @{@"reactions" : @[
			@{@"type" : @{@"emoji" : @"\U0001F525"}, @"total_count" : @(3)},
			@{@"type" : @{@"emoji" : @"\U00002764"}, @"total_count" : @(1),
			  @"is_chosen" : @YES}]}}};
	XCTAssertEqualObjects(TGMyReactionEmoji(m), @"\U00002764");
}

/// A custom emoji has no character to draw or to send back, so it is not
/// something the menu can offer to remove.
- (void)testReaction_CustomEmojiIsNotOfferedAsMine {
	NSDictionary *m = @{@"interaction_info" : @{@"reactions" : @{@"reactions" : @[
			@{@"type" : @{@"@type" : @"reactionTypeCustomEmoji"},
			  @"total_count" : @(1), @"is_chosen" : @YES}]}}};
	XCTAssertNil(TGMyReactionEmoji(m));
}

- (void)testReaction_NoneChosenIsNil {
	XCTAssertNil(TGMyReactionEmoji(@{}));
	XCTAssertNil(TGMyReactionEmoji(@{@"interaction_info" : @{@"reactions" :
			@{@"reactions" : @[@{@"type" : @{@"emoji" : @"\U0001F44D"},
								 @"total_count" : @(2)}]}}}));
}

#pragma mark - played, failed, pinned, unread

- (void)testOpenContent_NamesTheMessageAndSkipsAZeroId {
	TGClient *c = D();
	[[TGMessageStore shared] openContentOfMessage:0 inChat:7];
	XCTAssertEqual(countRequestsOfType(c, @"openMessageContent"), (NSUInteger)0);

	[[TGMessageStore shared] openContentOfMessage:31 inChat:7];
	NSDictionary *r = lastRequestOfType(c, @"openMessageContent");
	XCTAssertEqual([r[@"message_id"] longLongValue], 31LL);
	XCTAssertEqual([r[@"chat_id"] longLongValue], 7LL);
}

/// A failed message is the only kind worth a Retry row, and the flattened
/// message is where the menu reads that from.
- (void)testFailed_FlagComesFromTheSendingState {
	NSDictionary *base = @{@"id" : @(5), @"date" : @(1),
			@"content" : @{@"@type" : @"messageText",
						   @"text" : @{@"text" : @"hi"}}};
	XCTAssertFalse([TGFlattenMessage(base)[@"failed"] boolValue]);

	NSMutableDictionary *failing = [base mutableCopy];
	failing[@"sending_state"] = @{@"@type" : @"messageSendingStateFailed"};
	XCTAssertTrue([TGFlattenMessage(failing)[@"failed"] boolValue]);

	NSMutableDictionary *pending = [base mutableCopy];
	pending[@"sending_state"] = @{@"@type" : @"messageSendingStatePending"};
	XCTAssertFalse([TGFlattenMessage(pending)[@"failed"] boolValue],
				   @"still on its way is not the same as failed");
}

- (void)testResend_CarriesTheIdsAndIgnoresAnEmptyList {
	TGClient *c = D();
	[[TGSendStore shared] resendMessages:@[] inChat:7];
	XCTAssertEqual(countRequestsOfType(c, @"resendMessages"), (NSUInteger)0);

	[[TGSendStore shared] resendMessages:@[@(5), @(6)] inChat:7];
	NSDictionary *r = lastRequestOfType(c, @"resendMessages");
	XCTAssertEqualObjects(r[@"message_ids"], (@[@(5), @(6)]));
}

- (void)testPin_PinsQuietlyAndUnpinsByItself {
	TGClient *c = D();
	[[TGMessageStore shared] pinMessage:12 inChat:7 notify:NO];
	NSDictionary *pin = lastRequestOfType(c, @"pinChatMessage");
	XCTAssertTrue([pin[@"disable_notification"] boolValue],
				  @"notify:NO must disable the notification, not enable it");
	XCTAssertFalse([pin[@"only_for_self"] boolValue]);

	[[TGMessageStore shared] unpinMessage:12 inChat:7];
	XCTAssertEqual([lastRequestOfType(c, @"unpinChatMessage")[@"message_id"]
			longLongValue], 12LL);
}

- (void)testMarkedUnread_SendsBothDirections {
	TGClient *c = D();
	[c setChat:7 markedUnread:YES];
	XCTAssertTrue([lastRequestOfType(c, @"toggleChatIsMarkedAsUnread")
			[@"is_marked_as_unread"] boolValue]);

	[c setChat:7 markedUnread:NO];
	XCTAssertFalse([lastRequestOfType(c, @"toggleChatIsMarkedAsUnread")
			[@"is_marked_as_unread"] boolValue]);
}

/// Two badges, two requests: reading the messages clears neither, and the
/// chat screen sends both on opening.
- (void)testReadAllBadges_SendsMentionsAndReactions {
	TGClient *c = D();
	[c readAllMentionsAndReactionsInChat:7];
	XCTAssertNotNil(lastRequestOfType(c, @"readAllChatMentions"));
	XCTAssertNotNil(lastRequestOfType(c, @"readAllChatReactions"));
}

/// The dot you set yourself is not the unread count, so the chat list has to
/// carry it separately or the menu offers the wrong one of the two.
- (void)testMarkedUnread_ReachesTheChatListAsItsOwnFlag {
	TGClient *c = D();
	[c handleUpdate:@{@"@type" : @"updateNewChat", @"chat" : @{
			@"@type" : @"chat", @"id" : @(7), @"title" : @"Someone",
			@"unread_count" : @(0),
			@"is_marked_as_unread" : @YES,
			@"positions" : @[@{@"@type" : @"chatPosition",
							   @"list" : @{@"@type" : @"chatListMain"},
							   @"order" : @"10"}]}}];
	XCTAssertTrue([c.chatsById[@(7)][@"markedUnread"] boolValue]);
	XCTAssertEqual([c.chatsById[@(7)][@"unread"] integerValue], (NSInteger)0);
}

/// The device said this one: sending a draft on the way out of every chat
/// meant a clear-draft request per chat, and a channel this account does not
/// administer refuses it - the log filled with "Need administrator rights in
/// the channel chat" for drafts nobody had typed. The screen now compares
/// what was typed against what is stored, so the cache has to answer that
/// question truthfully.
- (void)testDraft_WhatIsStoredIsWhatWasSentSoAChatWithNoDraftNeedsNoRequest {
	TGClient *c = D();
	c.chatsById[@(7)] = [@{@"id" : @(7), @"title" : @"Channel"} mutableCopy];

	// Nothing typed, nothing stored: the screen's own test is equality, and
	// it has to come out equal.
	XCTAssertEqualObjects([c draftForChat:7], @"");

	[c setDraft:@"half a thought" inChat:7 thread:0 replyTo:0];
	XCTAssertEqualObjects([c draftForChat:7], @"half a thought");

	// And back to nothing once it is cleared, so leaving the chat again is
	// not another request.
	[c setDraft:@"" inChat:7 thread:0 replyTo:0];
	XCTAssertEqualObjects([c draftForChat:7], @"");
}

- (void)testUnreadMentionsAndReactions_ParsedOnUpdateNewChat {
	TGClient *c = D();
	[c handleUpdate:@{@"@type" : @"updateNewChat", @"chat" : @{
			@"@type" : @"chat", @"id" : @(42), @"title" : @"Group",
			@"unread_count" : @(5),
			@"unread_mention_count" : @(2),
			@"unread_reaction_count" : @(3),
			@"positions" : @[@{@"@type" : @"chatPosition",
							   @"list" : @{@"@type" : @"chatListMain"},
							   @"order" : @"10"}]}}];
	NSDictionary *chat = c.chatsById[@(42)];
	XCTAssertNotNil(chat);
	XCTAssertEqual([chat[@"unreadMentions"] integerValue], (NSInteger)2);
	XCTAssertEqual([chat[@"unreadReactions"] integerValue], (NSInteger)3);
}

- (void)testPasscode_LifecycleAndLock {
	[TGPasscode clearPasscode];
	XCTAssertFalse([TGPasscode hasPasscode]);
	XCTAssertFalse([TGPasscode verifyPasscode:@"1234"]);

	[TGPasscode setPasscode:@"1234"];
	XCTAssertTrue([TGPasscode hasPasscode]);
	XCTAssertTrue([TGPasscode verifyPasscode:@"1234"]);
	XCTAssertFalse([TGPasscode verifyPasscode:@"0000"]);
	XCTAssertFalse([TGPasscode verifyPasscode:@"123"]);

	[TGPasscode setLocked:YES];
	XCTAssertTrue([TGPasscode isLocked]);
	[TGPasscode setLocked:NO];
	XCTAssertFalse([TGPasscode isLocked]);

	[TGPasscode setAutoLockTimeout:60];
	XCTAssertEqual([TGPasscode autoLockTimeout], (NSInteger)60);
	XCTAssertEqualObjects([TGPasscode autoLockTitleForSeconds:60], @"If away for 1 min");

	[TGPasscode clearPasscode];
	XCTAssertFalse([TGPasscode hasPasscode]);
}

/// Builds up to this one kept a bare SHA-256 of the PIN in the defaults. The
/// first correct entry moves it to the salted record and removes the hash; a
/// wrong entry leaves it where it was.
- (void)testPasscode_LegacyHashMovesOnFirstCorrectEntry {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	[TGPasscode clearPasscode];
	// SHA-256("1234")
	[d setObject:@"03ac674216f3e15c761ee1a5e255f067953623c8b388b4459e13f978d7c846f4"
		  forKey:@"TGPasscodeHash"];
	XCTAssertTrue([TGPasscode hasPasscode]);

	XCTAssertFalse([TGPasscode verifyPasscode:@"0000"]);
	XCTAssertNotNil([d stringForKey:@"TGPasscodeHash"]);

	XCTAssertTrue([TGPasscode verifyPasscode:@"1234"]);
	XCTAssertNil([d stringForKey:@"TGPasscodeHash"]);
	XCTAssertTrue([TGPasscode hasPasscode]);
	XCTAssertTrue([TGPasscode verifyPasscode:@"1234"]);
	XCTAssertFalse([TGPasscode verifyPasscode:@"0000"]);

	[TGPasscode clearPasscode];
}

/// Four wrong entries are free; the fifth starts a wait, during which even
/// the right PIN is refused, and the wait survives in the defaults.
- (void)testPasscode_WrongEntriesStartAWait {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	[TGPasscode clearPasscode];
	[TGPasscode setPasscode:@"1234"];

	for (int i = 0; i < 4; i++)
		XCTAssertFalse([TGPasscode verifyPasscode:@"0000"]);
	XCTAssertEqual([TGPasscode retryDelay], (NSTimeInterval)0);
	XCTAssertFalse([TGPasscode verifyPasscode:@"0000"]);
	XCTAssertGreaterThan([TGPasscode retryDelay], (NSTimeInterval)0);
	XCTAssertLessThanOrEqual([TGPasscode retryDelay], (NSTimeInterval)60);
	XCTAssertFalse([TGPasscode verifyPasscode:@"1234"]);

	// The wait is over: the right PIN opens and the count starts again.
	[d setDouble:[NSProcessInfo processInfo].systemUptime - 1 forKey:@"TGPasscodeRetryAfter"];
	XCTAssertEqual([TGPasscode retryDelay], (NSTimeInterval)0);
	XCTAssertTrue([TGPasscode verifyPasscode:@"1234"]);
	XCTAssertEqual([d integerForKey:@"TGPasscodeFailedAttempts"], (NSInteger)0);

	[TGPasscode clearPasscode];
}

- (void)testURLSafety_AllowsOnlySafeSchemes {
	XCTAssertTrue(TGIsSafeExternalURLString(@"https://telegram.org"));
	XCTAssertTrue(TGIsSafeExternalURLString(@"HTTP://example.com/a"));
	XCTAssertTrue(TGIsSafeExternalURLString(@"tg://resolve?domain=telegram"));
	XCTAssertTrue(TGIsSafeExternalURLString(@"telegram://msg?text=hi"));
	XCTAssertTrue(TGIsSafeExternalURLString(@"mailto:security@example.com"));

	XCTAssertFalse(TGIsSafeExternalURLString(@"javascript:alert(1)"));
	XCTAssertFalse(TGIsSafeExternalURLString(@"file:///etc/passwd"));
	XCTAssertFalse(TGIsSafeExternalURLString(@"itms-services://?action=download-manifest&url=https://x"));
	XCTAssertFalse(TGIsSafeExternalURLString(@"tel:+1234567890"));
	XCTAssertFalse(TGIsSafeExternalURLString(@"sms:+1234567890"));
	XCTAssertFalse(TGIsSafeExternalURLString(@"cydia://package/com.example"));
	XCTAssertFalse(TGIsSafeExternalURLString(@"prefs:root=WIFI"));
	XCTAssertFalse(TGIsSafeExternalURLString(@""));
	XCTAssertFalse(TGIsSafeExternalURL(nil));
	XCTAssertFalse(TGOpenSafeExternalURL([NSURL URLWithString:@"file:///etc/passwd"]));
	XCTAssertTrue(TGOpenSafeExternalURL([NSURL URLWithString:@"https://t.me/telegram"]));
}

#pragma mark - topics and the current draft shape

/// TDLib names the topic with topic_id: a message_thread_id key is dropped,
/// and a message typed in a forum topic went to General.
- (void)testSend_InAForumTopicNamesTheTopic {
	TGClient *c = D();
	c.chatsById[@(8)] = [@{@"id" : @(8), @"isForum" : @YES} mutableCopy];
	[c sendText:@"hi" toChat:8 thread:12];
	NSDictionary *r = lastRequestOfType(c, @"sendMessage");
	XCTAssertNil(r[@"message_thread_id"]);
	XCTAssertEqualObjects(r[@"topic_id"][@"@type"], @"messageTopicForum");
	XCTAssertEqual([r[@"topic_id"][@"forum_topic_id"] intValue], 12);

	[c setDraft:@"later" inChat:8 thread:12 replyTo:0];
	NSDictionary *d = lastRequestOfType(c, @"setChatDraftMessage");
	XCTAssertNil(d[@"message_thread_id"]);
	XCTAssertEqual([d[@"topic_id"][@"forum_topic_id"] intValue], 12);

	[[TGMessageStore shared] sendTypingToChat:8 thread:12];
	NSDictionary *t = lastRequestOfType(c, @"sendChatAction");
	XCTAssertNil(t[@"message_thread_id"]);
	XCTAssertEqual([t[@"topic_id"][@"forum_topic_id"] intValue], 12);
}

/// A draft typed on another device arrives as content: draftMessageContentText.
- (void)testDraft_FromAnotherDeviceIsRead {
	TGClient *c = D();
	c.chatsById[@(9)] = [@{@"id" : @(9), @"title" : @"Someone"} mutableCopy];
	[c handleUpdate:@{@"@type" : @"updateChatDraftMessage", @"chat_id" : @(9),
		@"draft_message" : @{@"@type" : @"draftMessage", @"date" : @1,
			@"content" : @{@"@type" : @"draftMessageContentText",
				@"text" : @{@"@type" : @"formattedText", @"text" : @"from the phone"}}}}];
	XCTAssertEqualObjects([c draftForChat:9], @"from the phone");
}

/// A topic keeps its own draft: the chat's draft must not fill a topic, and
/// the topic's comes back when the topic opens again.
- (void)testDraft_ATopicKeepsItsOwn {
	TGClient *c = D();
	c.chatsById[@(10)] = [@{@"id" : @(10), @"isForum" : @YES, @"draft" : @"chat"} mutableCopy];
	XCTAssertEqualObjects([c draftForChat:10 thread:5], @"");
	[c setDraft:@"topic" inChat:10 thread:5 replyTo:0];
	XCTAssertEqualObjects([c draftForChat:10 thread:5], @"topic");
	XCTAssertEqualObjects([c draftForChat:10], @"chat");
}

@end
