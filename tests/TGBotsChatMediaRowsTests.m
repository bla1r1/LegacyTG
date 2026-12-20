// TGBotsChatMediaRowsTests.m - the row lists of the Bots/Chat/Media/Dev screens.
//
// Each screen used to decide its rows inside UITableView data source methods,
// where a host test cannot see them. The rows now come from pure functions;
// these checks pin order, fallbacks and the values that change with state.
#define TGROW_MODELS_ONLY 1
#import "TGTestRunner.h"
#import "TGGiftViewController.h"
#import "TGScheduledViewController.h"
#import "TGEphemeralViewController.h"
#import "TGForwardPicker.h"
#import "TGStorySettingsViewController.h"
#import "TGFileInfoViewController.h"
#import "TGDevFileToolsViewController.h"
#import "TGStarsGiftsViewController.h"
#import "TGRows.h"

@interface TGBotsChatMediaRowsTests : XCTestCase @end

static NSArray *BotsChatMediaTitles(NSArray *rows) {
	NSMutableArray *titles = [NSMutableArray arrayWithCapacity:rows.count];
	for (NSDictionary *row in rows)
		[titles addObject:row[@"title"]];
	return titles;
}

@implementation TGBotsChatMediaRowsTests

- (void)setUp {
	[super setUp];
	TGSetAppLanguage(nil);
	TGSetTelegramLanguageLookup(nil);
	TGSetTelegramLanguagePlurals(nil);
}

- (void)tearDown {
	TGSetTelegramLanguageLookup(nil);
	TGSetTelegramLanguagePlurals(nil);
	TGSetAppLanguage(nil);
	[super tearDown];
}

#pragma mark - gift

- (void)testGift_RegularDetailIsDateThenValue {
	XCTAssertEqualObjects(TGGiftDetailRowTitles(@{@"starCount" : @5}),
			(@[@"Date", @"Value"]));
}

- (void)testGift_CollectibleAddsModelSymbolBackdrop {
	XCTAssertEqualObjects(TGGiftDetailRowTitles(@{@"isCollectible" : @YES}),
			(@[@"Date", @"Model", @"Symbol", @"Backdrop"]));
	XCTAssertEqualObjects(TGGiftDetailRowTitles(@{
		@"isCollectible" : @YES,
		@"valueAmount" : @100,
		@"valueCurrency" : @"USD",
	}), (@[@"Date", @"Model", @"Symbol", @"Backdrop", @"Value"]));
}

- (void)testGift_CollectibleUniqueTableRows {
	XCTAssertEqualObjects(TGGiftDetailRowTitles(@{
		@"isCollectible" : @YES, @"ownerUserId" : @7, @"hostChatId" : @(-5),
		@"issuedTotal" : @100,
	}), (@[@"Date", @"Owner", @"Telegram", @"Model", @"Symbol", @"Backdrop", @"Availability"]));
	XCTAssertEqualObjects(TGGiftAttributeDetail(@"Pepe", @"1.2%"), @"Pepe \u00B7 1.2%");
	XCTAssertEqualObjects(TGGiftAttributeDetail(@"Pepe", @""), @"Pepe");
	XCTAssertEqualObjects(TGGiftReleasedByText(@"cats"), @"released by @cats");
	XCTAssertNil(TGGiftReleasedByText(@""));
	// Grouped in the user's locale, as official's groupingSeparator is.
	NSNumberFormatter *grouping = [[NSNumberFormatter alloc] init];
	grouping.numberStyle = NSNumberFormatterDecimalStyle;
	NSString *expected = [NSString stringWithFormat:@"%@/%@ issued",
			[grouping stringFromNumber:@1500], [grouping stringFromNumber:@20000]];
	XCTAssertEqualObjects(TGGiftIssuedText(1500, 20000), expected);
	XCTAssertTrue([TGGiftIssuedText(1500, 20000) hasSuffix:@" issued"]);
	XCTAssertEqualObjects(TGGiftOriginalText(nil, @"Ann", @"Nov 1, 2026", nil),
			@"Gifted to Ann on Nov 1, 2026.");
	XCTAssertEqualObjects(TGGiftOriginalText(@"Bob", @"Ann", @"Nov 1, 2026", @"hi"),
			@"Gifted by Bob to Ann on Nov 1, 2026 with comment \"hi\".");
}

#pragma mark - scheduled messages

- (void)testScheduled_UsesTheMessageTextAndFallsBackToMessage {
	NSTimeInterval now = 1700000000;
	NSArray *models = TGScheduledRowModels(@[
		@{@"text" : @"Ship it", @"date" : @(now + 7200)},
		@{@"date" : @(now + 7200)},
	], now);
	XCTAssertEqualObjects(BotsChatMediaTitles(models), (@[@"Ship it", @"Message"]));
	XCTAssertTrue([models[0][@"detail"] length] > 0);
	XCTAssertEqualObjects(models[0][@"detail"],
			TGScheduledRowDetail(now + 7200, now));
	models = TGScheduledRowModels(@[@{@"whenOnline" : @YES}, @{@"date" : @(now + 7200), @"repeatPeriod" : @(604800)}], now);
	XCTAssertEqualObjects(models[0][@"detail"], @"Scheduled until online");
	XCTAssertTrue([models[1][@"detail"] hasSuffix:@"weekly"]);
}

/// A video Telegram is still converting waits on the conversion, not on a
/// clock, so its row says so instead of naming a time.
- (void)testScheduled_AVideoStillBeingConvertedSaysSo {
	NSTimeInterval now = 1700000000;
	NSArray *models = TGScheduledRowModels(@[@{
			@"text" : @"Clip", @"date" : @(now + 7200), @"whenVideoProcessed" : @YES}], now);
	XCTAssertEqualObjects(models[0][@"detail"],
			@"The video will be published once converted and optimized.");
}

#pragma mark - ephemeral

- (void)testEphemeral_ActionOrderAndStateFallbacks {
	XCTAssertEqualObjects(TGEphemeralActionTitles(), (@[
		@"Send Message", @"Edit Message", @"Edit Caption", @"Delete Message",
		@"Remove", @"Clear",
	]));
	XCTAssertEqualObjects(TGEphemeralSectionTitles(),
			(@[@"Target", @"Requests", @"Result"]));
	XCTAssertEqualObjects(TGEphemeralReceiverDetail(42), @"42");
	XCTAssertEqualObjects(TGEphemeralReceiverDetail(0), @"Choose a Bot");
	XCTAssertEqualObjects(TGEphemeralReplyDetail(7), @"7");
	XCTAssertEqualObjects(TGEphemeralReplyDetail(0), @"None");
	XCTAssertEqualObjects(TGEphemeralResultDetail(@"hi"), @"Sent: hi");
	XCTAssertNil(TGEphemeralResultDetail(nil));
}

#pragma mark - forward picker

- (void)testForwardPicker_OnlyTheRecentListGetsAHeading {
	XCTAssertEqualObjects(TGForwardPickerSectionHeader(@"", 2),
			@"Recent chats");
	XCTAssertNil(TGForwardPickerSectionHeader(@"an", 2));
	XCTAssertNil(TGForwardPickerSectionHeader(@"", 0));
}

- (void)testForwardPicker_ShareScreenOrderingSubtitleAndTimestamps {
	// Timestamp formatting matches official ShareScreen.
	XCTAssertEqualObjects(TGForwardPickerTimestampText(0), @"0:00");
	XCTAssertEqualObjects(TGForwardPickerTimestampText(83), @"1:23");
	XCTAssertEqualObjects(TGForwardPickerTimestampText(3723), @"1:02:03");
	XCTAssertEqualObjects(TGForwardPickerTimestampLinkSuffix(0), @"");
	XCTAssertEqualObjects(TGForwardPickerTimestampLinkSuffix(45), @"?t=45");
	XCTAssertEqualObjects(TGForwardPickerTimestampLinkSuffix(83), @"?t=1m23s");
	XCTAssertEqualObjects(TGForwardPickerTimestampLinkSuffix(3723), @"?t=1h2m3s");

	// Subtitle adapts to empty, selected peers, and forum topic drill-down.
	XCTAssertEqualObjects(TGForwardPickerSubtitle(@[], nil), @"Select Chats");
	XCTAssertEqualObjects(TGForwardPickerSubtitle(@[@"Saved Messages", @"Dmytro"], nil),
			@"Saved Messages, Dmytro");
	XCTAssertEqualObjects(TGForwardPickerSubtitle(@[@"Dmytro"], @"LegacyTG Forum"),
			@"Select Topic");

	// Peer ordering: Saved Messages first, then recent, then main, deduplicated,
	// excluding sourceChatId and read-only channels, respecting folder & query.
	NSArray *chats = @[
		@{@"id": @100, @"title": @"Saved Messages", @"isSaved": @YES},
		@{@"id": @200, @"title": @"Dmytro", @"folderIds": @[@1]},
		@{@"id": @300, @"title": @"ReadOnly Channel", @"isChannel": @YES, @"canSendMessages": @NO},
		@{@"id": @400, @"title": @"Group Chat", @"folderIds": @[@2]},
		@{@"id": @500, @"title": @"Source Chat"},
	];
	NSArray *recent = @[@{@"id": @400, @"title": @"Group Chat", @"folderIds": @[@2]}];
	NSArray *remote = @[@{@"id": @600, @"title": @"Remote Dmytro"}];

	NSArray *all = TGForwardPickerOrderedChats(chats, recent, remote, 100, 500, 0, @"");
	XCTAssertEqual(all.count, (NSUInteger)3);
	XCTAssertEqual([all[0][@"id"] longLongValue], 100); // Saved Messages first
	XCTAssertEqual([all[1][@"id"] longLongValue], 400); // Recent next
	XCTAssertEqual([all[2][@"id"] longLongValue], 200); // Main chat after, read-only & source excluded

	NSArray *folder1 = TGForwardPickerOrderedChats(chats, recent, remote, 100, 500, 1, @"");
	XCTAssertEqual(folder1.count, (NSUInteger)1);
	XCTAssertEqual([folder1[0][@"id"] longLongValue], 200);

	NSArray *search = TGForwardPickerOrderedChats(chats, recent, remote, 100, 500, 0, @"dmytro");
	XCTAssertEqual(search.count, (NSUInteger)2);
	XCTAssertEqual([search[0][@"id"] longLongValue], 200);
	XCTAssertEqual([search[1][@"id"] longLongValue], 600);
}

#pragma mark - file info

- (void)testFileInfo_BytesAndDetailOrder {
	// The sheet prints sizes with TGBytes, like every other screen.
	XCTAssertEqualObjects(TGFileInfoBytesText(0), @"0 KB");
	XCTAssertEqualObjects(TGFileInfoBytesText(512), @"512 B");
	XCTAssertEqualObjects(TGFileInfoBytesText(1536), @"2 KB");
	XCTAssertEqualObjects(TGFileInfoBytesText(1024 * 1024), @"1 MB");

	NSArray *rows = TGFileInfoDetailModels(@{
		@"size" : @2048, @"expectedSize" : @4096,
		@"localPath" : @"/tmp/a.txt",
	}, @{@"extension" : @"txt", @"mime" : @"text/plain",
		@"cleanName" : @"a"}, @"a.txt", 1024, YES);
	XCTAssertEqualObjects(BotsChatMediaTitles(rows), (@[
		@"Name", @"Type", @"Clean Name", @"Size", @"Expected Size",
		@"Downloaded", @"Local Path", @"Remote ID",
	]));
	XCTAssertEqualObjects(rows[1][@"detail"], @"txt - text/plain");
	XCTAssertEqualObjects(rows[3][@"detail"], @"2 KB");
	XCTAssertEqualObjects(rows[5][@"detail"], @"1 KB of 2 KB");
	XCTAssertEqualObjects(rows[6][@"detail"], @"/tmp/a.txt");
}

- (void)testFileInfo_ActionsNeedTheLocalBytes {
	XCTAssertEqualObjects(TGFileInfoActionTitles(NO, @""), (@[@"Copy"]));
	XCTAssertEqualObjects(TGFileInfoActionTitles(YES, @"PNG"),
			(@[@"Share", @"Save to Photos", @"Copy", @"Delete"]));
	XCTAssertEqualObjects(TGFileInfoActionTitles(YES, @"pdf"),
			(@[@"Share", @"Copy", @"Delete"]));
}

#pragma mark - dev file tools

- (void)testDevFileTools_ProgressAndResultRows {
	XCTAssertEqualObjects(TGDevFileToolsProgressText(@"Uploading", 0.42f),
			@"Uploading  42%");
	XCTAssertEqualObjects(TGDevFileToolsProgressText(nil, 0.0f), @"Working  0%");

	NSArray *rows = TGDevFileToolsResultModels(@"/tmp/a.txt", 12,
			@"one\ntwo");
	XCTAssertEqualObjects(BotsChatMediaTitles(rows), (@[@"Path", @"Size", @"one two"]));
	XCTAssertEqualObjects(rows[1][@"detail"], @"12 bytes");
}

#pragma mark - story notification exceptions

/// An exception that is not muted put nil into a dictionary literal: opening
/// Story Notifications crashed for anyone who had one.
- (void)testStoryException_UnmutedChatHasARowWithoutDetail {
	__block NSDictionary *row = nil;
	XCTAssertNoThrow((row = TGStoryExceptionRow(@{@"title" : @"Ann", @"muteStories" : @NO})));
	XCTAssertEqualObjects(row[@"title"], @"Ann");
	XCTAssertNil(row[@"detail"]);
	XCTAssertEqualObjects(TGStoryExceptionRow(@{@"muteStories" : @YES})[@"detail"],
			@"Notifications are muted.");
}

#pragma mark - stars ledger

- (void)testStarsLedger_KeepsTitleDateAmountAndDirection {
	NSArray *models = TGStarsLedgerRowModels(@[
		@{@"title" : @"Gift Purchase", @"subtitle" : @"1 Jan",
		  @"amount" : @"-5 Stars", @"isOutgoing" : @YES},
		@{@"title" : @"Refund", @"subtitle" : @"2 Jan",
		  @"amount" : @"+5 Stars"},
	]);
	XCTAssertEqualObjects(BotsChatMediaTitles(models),
			(@[@"Gift Purchase", @"Refund"]));
	XCTAssertEqualObjects(models[0][@"amount"], @"-5 Stars");
	XCTAssertTrue([models[0][@"isOutgoing"] boolValue]);
	XCTAssertFalse([models[1][@"isOutgoing"] boolValue]);
}

#pragma mark - shared keys

- (void)testRowKeysAreTheOnesTheScreensSet {
	NSMutableDictionary *row = [TGTapRow(@"note", nil, nil) mutableCopy];
	row[TGRowTitleLines] = @0;
	row[TGRowAccessory] = @"+5 Stars";
	row[TGRowAccessoryColour] = [UIColor redColor];
	XCTAssertEqualObjects(row[TGRowTitleLines], @0);
	XCTAssertEqualObjects(row[TGRowAccessory], @"+5 Stars");
	XCTAssertEqualObjects(row[TGRowAccessoryColour], [UIColor redColor]);
}

@end
