// TGMessageMetricsTests.m - the chat row's measurements that moved out of
// TGChatViewController+Layout.m. The screen state they read (loaded quotes,
// loaded messages, pending votes, the font size) is an argument now.
#import "TGTestRunner.h"
#import "TGMessageMetrics.h"
#import "TGMessageFlatten.h"
#import "TGMessageRowLayout.h"

@interface TGMessageMetricsTests : XCTestCase @end

@implementation TGMessageMetricsTests

#pragma mark - stamp

- (void)testStamp_ViewsAndSignatureComeBeforeTheTime {
	NSDictionary *plain = @{ @"date": @1700000000 };
	NSString *time = TGMessageStampText(plain);
	XCTAssertTrue(time.length > 0);
	NSDictionary *post = @{ @"date": @1700000000, @"viewCount": @2200000,
			@"authorSignature": @"A very long signature name" };
	NSString *stamp = TGMessageStampText(post);
	XCTAssertTrue([stamp hasSuffix:[@", " stringByAppendingString:time]]);
	XCTAssertTrue([stamp rangeOfString:@"A very long sign..."].location != NSNotFound);
	XCTAssertFalse([stamp hasPrefix:@"A very"]);
}

- (void)testStamp_BusinessBotNameBeforeTheTime {
	// Parity: official signs a Business bot's reply with the bot's name by
	// the time (StringForMessageTimestampStatus.swift).
	NSString *time = TGMessageStampText(@{ @"date": @1700000000 });
	NSString *stamp = TGMessageStampText(@{ @"date": @1700000000, @"businessBotName": @"Shop Bot" });
	XCTAssertEqualObjects(stamp, [@"Shop Bot, " stringByAppendingString:time]);
}

// Parity: a reply to one checklist task quotes the task
// (official ChatMessageReplyInfoNode, innerSubject .todoItem).
- (void)testQuote_ChecklistTask {
	NSDictionary *replied = @{ @"checklist" : @{ @"tasks" : @[
		@{ @"taskId" : @1, @"text" : @"Buy milk" },
		@{ @"taskId" : @2, @"text" : @"Call Ann" } ] } };
	NSDictionary *m = @{ @"replyId" : @5, @"replyTaskId" : @2 };
	XCTAssertEqualObjects(TGMessageQuotedTask(m, replied), @"Call Ann");
	XCTAssertEqualObjects(TGMessageQuoteText(m, replied), @"Call Ann");
	XCTAssertNil(TGMessageQuotedTask(@{ @"replyId" : @5 }, replied));
	XCTAssertNil(TGMessageQuotedTask(@{ @"replyId" : @5, @"replyTaskId" : @9 }, replied));
}

- (void)testQuote_PollOption {
	NSDictionary *replied = @{ @"pollOptions" : @[
		@{ @"id" : @"a", @"text" : @{ @"text" : @"Tea" } }, @{ @"id" : @"b", @"text" : @{ @"text" : @"Coffee" } } ] };
	NSDictionary *m = @{ @"replyId" : @5, @"replyOptionId" : @"b" };
	XCTAssertEqualObjects(TGMessageQuoteText(m, replied), @"Coffee");
}

- (void)testStamp_WidthCarriesTheEyeAndTheTicks {
	NSDictionary *in = @{ @"date": @1700000000 };
	NSDictionary *out = @{ @"date": @1700000000, @"outgoing": @YES };
	XCTAssertEqual(TGMessageStampWidth(out) - TGMessageStampWidth(in), TGMetricStampTicksRoom);
	NSDictionary *viewed = @{ @"date": @1700000000, @"viewCount": @5 };
	XCTAssertGreaterThan(TGMessageStampWidth(viewed),
			TGMessageStampWidth(in) + kStampEyeSide);
}

- (void)testStamp_InlineOnlyOnOneShortLine {
	XCTAssertTrue(TGMessageStampFitsInline(@{ @"date": @1700000000, @"text": @"ok" }, 15));
	XCTAssertFalse(TGMessageStampFitsInline(@{ @"date": @1700000000, @"text": @"a\nb" }, 15));
	XCTAssertFalse(TGMessageStampFitsInline(@{ @"date": @1700000000, @"text": @"" }, 15));
	NSString *wraps = [@"" stringByPaddingToLength:400 withString:@"word " startingAtIndex:0];
	XCTAssertFalse(TGMessageStampFitsInline(@{ @"date": @1700000000, @"text": wraps }, 15));
}

#pragma mark - quote

- (void)testQuote_NothingForAMessageThatAnswersNothing {
	XCTAssertNil(TGMessageQuoteText(@{ @"text": @"hi" }, nil));
	XCTAssertNil(TGMessageQuoteEntities(@{ @"text": @"hi" }, nil));
	XCTAssertEqual(TGMessageDecorationHeight(@{}, NO), TGMetricZero);
}

- (void)testQuote_InlineQuoteWinsThenTheLoadedOriginalThenDots {
	NSDictionary *inlineQuote = @{ @"replyId": @7, @"replyText": @"quoted",
			@"quoteEntities": @[ @1 ] };
	XCTAssertEqualObjects(TGMessageQuoteText(inlineQuote, nil), @"quoted");
	XCTAssertEqualObjects(TGMessageQuoteEntities(inlineQuote, nil), (@[ @1 ]));

	NSDictionary *reply = @{ @"replyId": @7 };
	XCTAssertEqualObjects(TGMessageQuoteText(reply, nil), @"...");
	NSDictionary *original = @{ @"id": @7, @"kind": @"messageText", @"text": @"orig",
			@"entities": @[ @2 ] };
	XCTAssertEqualObjects(TGMessageQuoteText(reply, original), @"orig");
	XCTAssertEqualObjects(TGMessageQuoteEntities(reply, original), (@[ @2 ]));
}

- (void)testQuote_AuthorIsKnownOnlyOnceTheOriginalIs {
	XCTAssertNil(TGMessageQuoteAuthor(nil, @"Alice"));
	XCTAssertEqualObjects(TGMessageQuoteAuthor(@{ @"outgoing": @NO }, @"Alice"), @"Alice");
	XCTAssertEqualObjects(TGMessageQuoteAuthor(@{ @"outgoing": @YES }, @"Alice"), @"You");
}

- (void)testDecoration_EachPartAddsItsHeight {
	NSDictionary *m = @{ @"forward": @"Bob", @"canComment": @YES,
			@"inlineRows": @[ @[], @[] ] };
	CGFloat expected = TGMetricQuoteForwardLine + kQuoteBlock + kCommentsBar;
	XCTAssertEqual(TGMessageDecorationHeight(m, YES), expected);
	XCTAssertEqual(TGMessageDecorationHeight(m, NO), expected - kQuoteBlock);
}

- (void)testComments_TitleSpacesTheCount {
	XCTAssertEqualObjects(TGMessageCommentsTitle(12), @"12 Comments");
	XCTAssertEqualObjects(TGMessageCommentsTitle(1), @"1 Comment");
	XCTAssertEqualObjects(TGMessageCommentsTitle(0), @"Leave a Comment");
}

#pragma mark - poll and checklist

- (void)testPoll_VoteButtonOnlyForAPendingMultipleAnswerDraft {
	NSDictionary *m = @{ @"id": @1, @"poll": @{ @"question": @"Q?", @"allowsMultiple": @YES,
			@"options": @[ @{ @"text": @"a" }, @{ @"text": @"b" } ] } };
	CGFloat idle = TGMessagePollHeight(m, nil);
	CGFloat drafting = TGMessagePollHeight(m, [NSIndexSet indexSetWithIndex:0]);
	XCTAssertEqual(drafting - idle, kPollVoteGap + kPollVoteHeight);
	XCTAssertEqual(TGMessagePollHeight(m, [NSIndexSet indexSet]), idle);
}

- (void)testPoll_EachOptionAddsAtLeastARow {
	NSDictionary *one = @{ @"poll": @{ @"question": @"Q?", @"options": @[ @{ @"text": @"a" } ] } };
	NSDictionary *two = @{ @"poll": @{ @"question": @"Q?",
			@"options": @[ @{ @"text": @"a" }, @{ @"text": @"b" } ] } };
	XCTAssertGreaterThanOrEqual(TGMessagePollHeight(two, nil) - TGMessagePollHeight(one, nil),
			kPollRow);
}

- (void)testChecklist_EachTaskAddsAtLeastARow {
	NSDictionary *none = @{ @"checklist": @{ @"title": @"T", @"tasks": @[] } };
	NSDictionary *two = @{ @"checklist": @{ @"title": @"T",
			@"tasks": @[ @{ @"text": @"x" }, @{ @"text": @"y" } ] } };
	XCTAssertGreaterThanOrEqual(TGMessageChecklistHeight(two) - TGMessageChecklistHeight(none),
			kChecklistTitleGap + 2 * kChecklistRow);
}

#pragma mark - service line

- (void)testService_NamesWhoActedExceptOnSelfDescribingLines {
	XCTAssertEqualObjects(TGMessageServiceLine(@{ @"text": @"joined the group" }, @"Ann", nil),
			@"Ann joined the group");
	XCTAssertEqualObjects(TGMessageServiceLine(@{ @"text": @"Group created" }, @"Ann", nil),
			@"Group created");
	XCTAssertEqualObjects(TGMessageServiceLine(@{ @"text": @"Today" }, nil, nil), @"Today");
	// Seen on the iPod: "Pavel Durov Pavel Durov suggested a new profile photo".
	XCTAssertEqualObjects(TGMessageServiceLine(@{ @"text": @"Ann suggested a new profile photo" }, @"Ann", nil),
			@"Ann suggested a new profile photo");
	XCTAssertEqualObjects(TGMessageServiceLine(@{ @"text": @"Wallet request from Fragment",
			@"kind": @"messageTonConnectRequest" }, @"Ann", nil), @"Wallet request from Fragment");
	XCTAssertTrue(TGMessageRowWantsCard(@{ @"service": @YES, @"kind": @"messageSuggestProfilePhoto",
			@"suggestedPhotoFileId": @42 }));
	XCTAssertFalse(TGMessageRowWantsCard(@{ @"service": @YES, @"kind": @"messageSuggestProfilePhoto" }));
}

- (void)testService_PinQuotesTheLoadedMessage {
	NSDictionary *pin = @{ @"text": @"pinned a message", @"kind": @"messagePinMessage",
			@"pinnedMessageId": @9 };
	NSArray *loaded = @[ @{ @"id": @9, @"kind": @"messageText", @"text": @"Hello world" } ];
	XCTAssertEqualObjects(TGMessageServiceLine(pin, @"Ann", nil), @"Ann pinned a message");
	XCTAssertEqualObjects(TGMessageServiceLine(pin, @"Ann", loaded), @"Ann pinned \"Hello world\"");
}


#pragma mark - parity fields

// Message.ImportedDateFormat: the first day comes before "Imported".
- (void)testStamp_ImportedMessageKeepsItsFirstDate {
	NSString *plain = TGMessageStampText(@{@"date" : @1700000000});
	NSString *imported = TGMessageStampText(@{@"date" : @1700000000, @"importDate" : @1600000000});
	XCTAssertTrue([imported rangeOfString:@" Imported "].location != NSNotFound, @"%@", imported);
	XCTAssertTrue([imported hasSuffix:plain]);
	XCTAssertTrue(TGMessageStampWidth(@{@"date" : @1700000000, @"importDate" : @1600000000})
			> TGMessageStampWidth(@{@"date" : @1700000000}));
}

- (void)testBoostBadge_OnlyIncomingAndCountPastOne {
	XCTAssertNil(TGMessageBoostBadgeText(@{}));
	XCTAssertNil(TGMessageBoostBadgeText(@{@"boostCount" : @3, @"outgoing" : @YES}));
	XCTAssertEqualObjects(TGMessageBoostBadgeText(@{@"boostCount" : @1}), @"");
	XCTAssertEqualObjects(TGMessageBoostBadgeText(@{@"boostCount" : @3}), @"3");
	XCTAssertTrue(TGMessageBoostBadgeWidth(@{@"boostCount" : @3}) >
			TGMessageBoostBadgeWidth(@{@"boostCount" : @1}));
	XCTAssertEqual(TGMessageBoostBadgeWidth(@{}), (CGFloat)0);
}

- (void)testLinkPreviewMedia_LargeFillsTheColumnSmallIsTheCorner {
	XCTAssertTrue(CGSizeEqualToSize(TGLinkPreviewMediaSize(@{}, 200), CGSizeZero));
	NSDictionary *small = @{@"linkPreviewPhotoId" : @5, @"linkPreviewPhotoW" : @800,
			@"linkPreviewPhotoH" : @400, @"linkPreviewLarge" : @NO};
	XCTAssertEqual(TGLinkPreviewMediaSize(small, 200).width, kLinkThumbSide);
	NSMutableDictionary *large = [small mutableCopy];
	large[@"linkPreviewLarge"] = @YES;
	CGSize size = TGLinkPreviewMediaSize(large, 200);
	XCTAssertEqual(size.width, (CGFloat)200);
	XCTAssertEqual(size.height, (CGFloat)100);
}


// The eye sits its own gap from the count, not that plus the label's slack:
// "after the views the gap is large" on every channel post.
- (void)testStampEye_GapIsTheEyePadOnly {
	NSDictionary *post = @{@"date" : @1700000000, @"viewCount" : @1800000};
	TGMessageStampParts p = TGMessageStampPlace(post, 300, 50);
	CGFloat words = TGTextSize(TGMessageStampText(post), TGFontMicro(), 0).width;
	CGFloat textStart = CGRectGetMaxX(p.text) - words;
	XCTAssertTrue(fabs(textStart - CGRectGetMaxX(p.eye) - kStampEyePad) < 0.01, @"gap %f", textStart - CGRectGetMaxX(p.eye));
	XCTAssertTrue(fabs(p.width - (300 - p.eye.origin.x)) < 0.01);
}

- (void)testStamp_AuthorSignatureShownWithoutViewCount {
	NSDictionary *m = @{@"date": @1700000000, @"authorSignature": @"Alice"};
	NSString *stamp = TGMessageStampText(m);
	XCTAssertTrue([stamp hasPrefix:@"Alice, "]);
}

- (void)testStamp_ForwardCountShownWithViewCount {
	NSDictionary *m = @{@"date": @1700000000, @"viewCount": @1200, @"forwardCount": @45};
	NSString *stamp = TGMessageStampText(m);
	XCTAssertTrue([stamp rangeOfString:@"45"].location != NSNotFound);
	XCTAssertTrue([stamp rangeOfString:@"\u2197"].location == NSNotFound);
	CGRect fwd = TGStampForwardFrame(m, CGRectMake(0, 0, 200, 14), stamp);
	XCTAssertFalse(CGRectIsEmpty(fwd));
}

- (void)testStamp_DeleteAtPrependsTimerCountdown {
	NSTimeInterval future = [[NSDate date] timeIntervalSince1970] + 95;
	NSDictionary *m = @{@"date": @1700000000, @"deleteAt": @(future)};
	NSString *stamp = TGMessageStampText(m);
	XCTAssertTrue([stamp hasPrefix:@"\u23F1 "]);
}

static NSDictionary *TGRT(NSString *text) {
	return @{@"@type": @"richTextPlain", @"text": text};
}

/// TDLib's shape: messageRichMessage{message: richMessage{blocks, is_full}}.
/// The old flatten read content.blocks and table "rows", so every real rich
/// message drew as "Rich message".
- (void)testRichMessageFlatten_ExtractsFormattingTableAndButtons {
	NSDictionary *content = @{
		@"@type": @"messageRichMessage",
		@"message": @{@"@type": @"richMessage", @"is_full": @NO, @"blocks": @[
			@{@"@type": @"pageBlockHeader", @"header": TGRT(@"Title")},
			@{@"@type": @"pageBlockTable", @"caption": TGRT(@""), @"cells": @[
				@[@{@"text": TGRT(@"A"), @"is_header": @YES}, @{@"text": TGRT(@"B"), @"is_header": @YES}],
				@[@{@"text": TGRT(@"1")}, @{@"text": TGRT(@"2")}],
			]},
			@{@"@type": @"pageBlockRelatedArticles", @"header": TGRT(@""), @"articles": @[
				@{@"title": @"Read More", @"url": @"https://telegram.org"}
			]},
		]},
	};
	NSDictionary *out = TGRichMessageFlatten(content);
	NSString *text = out[@"text"];
	XCTAssertTrue([text rangeOfString:@"Title"].location != NSNotFound);
	XCTAssertTrue([text rangeOfString:@"A | B"].location != NSNotFound);
	XCTAssertTrue([text rangeOfString:@"1 | 2"].location != NSNotFound);
	XCTAssertTrue([out[@"entities"] count] >= 2);
	XCTAssertEqual([out[@"inlineRows"] count], (NSUInteger)1);
	XCTAssertEqual([out[@"blocks"] count], (NSUInteger)3);
	XCTAssertEqualObjects(out[@"isFull"], @NO);
}

- (void)testRichMessageFlatten_FormulaQuoteDocumentButtonRowAndMentions {
	NSDictionary *content = @{@"@type": @"messageRichMessage", @"message": @{@"blocks": @[
		@{@"@type": @"pageBlockMathematicalExpression", @"expression": @"e=mc^2"},
		@{@"@type": @"pageBlockBlockQuote", @"credit": TGRT(@"Ann"), @"blocks": @[
			@{@"@type": @"pageBlockParagraph", @"text": TGRT(@"quoted")}]},
		@{@"@type": @"pageBlockDocument", @"document": @{@"file_name": @"spec.pdf"}, @"caption": @{@"text": TGRT(@"")}},
		@{@"@type": @"pageBlockButtonRow", @"buttons": @[
			@{@"text": TGRT(@"Open"), @"type": @{@"@type": @"inlineKeyboardButtonTypeUrl", @"url": @"https://t.me"},
			  @"style": @{@"@type": @"buttonStylePrimary"}}]},
		@{@"@type": @"pageBlockParagraph", @"text": @{@"@type": @"richTexts", @"texts": @[
			@{@"@type": @"richTextMention", @"text": TGRT(@"@ann"), @"username": @"ann"},
			TGRT(@" "),
			@{@"@type": @"richTextMathematicalExpression", @"expression": @"x^2"}]}},
	]}};
	NSDictionary *out = TGRichMessageFlatten(content);
	NSString *text = out[@"text"];
	XCTAssertTrue([text hasPrefix:@"e=mc^2\nquoted\n— Ann\nspec.pdf"], @"%@", text);
	XCTAssertTrue([text hasSuffix:@"@ann x^2"], @"%@", text);
	NSMutableSet *types = [NSMutableSet set];
	for (NSDictionary *e in out[@"entities"])
		[types addObject:e[@"type"][@"@type"]];
	for (NSString *type in @[@"textEntityTypeCode", @"textEntityTypeBlockQuote", @"textEntityTypeUnderline",
							 @"textEntityTypeMention"])
		XCTAssertTrue([types containsObject:type], @"%@", type);
	XCTAssertFalse([types containsObject:@"textEntityTypeMentionName"]);
	NSDictionary *button = out[@"inlineRows"][0][0];
	XCTAssertEqualObjects(button[@"text"], @"Open");
	XCTAssertEqualObjects(button[@"kind"], @"url");
	XCTAssertEqualObjects(button[@"style"], @"buttonStylePrimary");
	XCTAssertEqualObjects(out[@"isFull"], @YES);
}

- (void)testSummarizedRow_PutsOfficialHeaderOverTheSummary {
	NSDictionary *row = @{@"id": @5, @"text": @"long original", @"entities": @[]};
	NSDictionary *out = TGSummarizedRow(row, @"short");
	XCTAssertEqualObjects(out[@"text"], @"AI Summary\nTap to see original text\nshort");
	XCTAssertEqualObjects(out[@"isSummary"], @YES);
	XCTAssertEqualObjects(out[@"entities"][0][@"type"][@"@type"], @"textEntityTypeBold");
	XCTAssertEqual(TGSummarizedRow(row, @""), row);
}

- (void)testRichShownRow_PartEndsInShowMoreAndFullPageReplacesIt {
	NSDictionary *part = @{@"id": @6, @"kind": @"messageRichMessage", @"text": @"Intro",
						   @"entities": @[], @"richFull": @NO};
	NSDictionary *shown = TGRichShownRow(part, nil);
	XCTAssertEqualObjects(shown[@"text"], @"Intro\nShow more");
	XCTAssertEqualObjects(shown[@"richShowMore"], @YES);
	XCTAssertEqualObjects(shown[@"entities"][0][@"offset"], @6);

	NSDictionary *page = @{@"blocks": @[@{@"@type": @"pageBlockParagraph",
		@"text": @{@"@type": @"richTextPlain", @"text": @"Intro and the rest"}}], @"is_full": @YES};
	NSDictionary *full = TGRichShownRow(part, page);
	XCTAssertEqualObjects(full[@"text"], @"Intro and the rest");
	XCTAssertEqualObjects(full[@"richFull"], @YES);
	XCTAssertNil(full[@"richShowMore"]);

	NSDictionary *whole = @{@"kind": @"messageRichMessage", @"text": @"All", @"richFull": @YES};
	XCTAssertEqual(TGRichShownRow(whole, nil), whole);
	NSDictionary *plain = @{@"kind": @"messageText", @"text": @"x"};
	XCTAssertEqual(TGRichShownRow(plain, nil), plain);
}

- (void)testCallStatusLine_TimeThenLength {
	XCTAssertEqualObjects(TGCallStatusLine(@"12:05", 0), @"12:05");
	XCTAssertEqualObjects(TGCallStatusLine(@"12:05", 45), @"12:05, 45 seconds");
	XCTAssertEqualObjects(TGCallStatusLine(@"12:05", 60), @"12:05, 1 minute");
	XCTAssertEqualObjects(TGCallStatusLine(@"12:05", 7300), @"12:05, 2 hours");
}

- (void)testContactButtons_AsOfficial {
	XCTAssertEqualObjects(TGContactButtonTitles(YES, YES), (@[@"MESSAGE", @"ADD"]));
	XCTAssertEqualObjects(TGContactButtonTitles(YES, NO), (@[@"MESSAGE"]));
	XCTAssertEqualObjects(TGContactButtonTitles(NO, YES), (@[@"ADD CONTACT"]));
	XCTAssertEqualObjects(TGContactButtonTitles(NO, NO), (@[@"VIEW CONTACT"]));
}

- (void)testStakeOutcome_WonOrLostAndStakeInStamp {
	NSDictionary *won = @{@"stakeGrams": @1000000000LL, @"prizeGrams": @2000000000LL, @"outgoing": @YES};
	XCTAssertEqualObjects(TGStakeOutcomeLine(won, @"Me"), @"You won 2 TON");
	NSDictionary *lost = @{@"stakeGrams": @1000000000LL, @"prizeGrams": @0};
	XCTAssertEqualObjects(TGStakeOutcomeLine(lost, @"Bob"), @"Bob lost 1 TON");
	XCTAssertNil(TGStakeOutcomeLine(@{@"stakeGrams": @0}, @"Bob"));
	NSString *stamp = TGMessageStampText(@{@"date": @0, @"stakeGrams": @1000000000LL});
	XCTAssertTrue([stamp hasPrefix:@"1 TON "]);
}

@end
