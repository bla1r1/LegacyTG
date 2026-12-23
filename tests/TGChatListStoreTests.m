// TGChatListStoreTests.m - the M24 row facts the chat list draws.
//
// The store keeps the compact count, the folder tag and the reaction/poll
// badge; the row model only maps them to UI keys.
#import "TGTestRunner.h"
#import "TGClient.h"
#import "TGClientInternal.h"
#import "TGChatListStore.h"
#import "TGRows.h"

@interface TGChatListStoreTests : XCTestCase @end

@implementation TGChatListStoreTests

- (void)setUp {
	[TGClient shared].folders = @[];
}

- (void)tearDown {
	[TGClient shared].folderTagsEnabled = NO;
	[TGClient shared].folders = @[];
}

- (void)testCompactCountStopsAt99 {
	TGChatListStore *store = [TGChatListStore shared];
	XCTAssertEqualObjects([store compactBadgeTextForCount:0], @"");
	XCTAssertEqualObjects([store compactBadgeTextForCount:1], @"1");
	XCTAssertEqualObjects([store compactBadgeTextForCount:99], @"99");
	XCTAssertEqualObjects([store compactBadgeTextForCount:100], @"99+");
	XCTAssertEqualObjects([store compactBadgeTextForCount:9999], @"99+");
}

- (void)testFolderTagMapsChatListsToNames {
	[TGClient shared].folderTagsEnabled = YES;
	[TGClient shared].folders = @[
		@{@"id" : @(4), @"title" : @"Work"},
		@{@"id" : @(7), @"title" : @"Family"},
	];
	NSDictionary *chat = @{
		@"id" : @(10),
		@"chatLists" : @[
			@{@"@type" : @"chatListFolder", @"chat_folder_id" : @(4)},
			@{@"@type" : @"chatListFolder", @"chat_folder_id" : @(7)},
		],
	};
	XCTAssertEqualObjects([[TGChatListStore shared] folderTagForChat:chat],
			@"Work, Family");
	// The account turned folder tags off: no row carries one.
	[TGClient shared].folderTagsEnabled = NO;
	XCTAssertEqualObjects([[TGChatListStore shared] folderTagForChat:chat], @"");
}

- (void)testTrailingBadgeCombinesFolderReactionAndPoll {
	[TGClient shared].folderTagsEnabled = YES;
	[TGClient shared].folders = @[@{@"id" : @(4), @"title" : @"Work"}];
	NSDictionary *chat = @{
		@"id" : @(10),
		@"chatLists" : @[@{@"@type" : @"chatListFolder", @"chat_folder_id" : @(4)}],
		@"previewReactionSummary" : @"\U0001F44D 3",
		@"previewPollVotes" : @(12),
	};
	XCTAssertEqualObjects([[TGChatListStore shared] trailingBadgeForChat:chat],
			@"Work · \U0001F44D 3 · Poll · 12");
}

/// The thumbnails are keyed by TDLib file id, and every account's database
/// numbers its files from the start: after a switch the same id is another
/// account's picture.
- (void)testAccountSwitchDropsPreviewThumbnails {
	TGChatListStore *store = [TGChatListStore shared];
	// No public way in without a real download; the ivars are the cache.
	[[store valueForKey:@"previewImages"] setObject:@"picture" forKey:@(555)];
	[[store valueForKey:@"previewRequests"] addObject:@(556)];
	XCTAssertNotNil([store cachedPreviewImageForFileId:@(555)]);

	[[NSNotificationCenter defaultCenter]
			postNotificationName:TGAccountDidSwitchNotification object:nil];

	XCTAssertNil([store cachedPreviewImageForFileId:@(555)]);
	XCTAssertEqual([[store valueForKey:@"previewRequests"] count], (NSUInteger)0,
			@"a request in flight belongs to the old account's file");
}

- (void)testRowModelCarriesTheM24Facts {
	[TGClient shared].folderTagsEnabled = YES;
	[TGClient shared].folders = @[@{@"id" : @(4), @"title" : @"Work"}];
	NSDictionary *chat = @{
		@"id" : @(10),
		@"title" : @"Ann",
		@"date" : @(1700000000),
		@"previewText" : @"photo",
		@"previewKind" : @"photo",
		@"previewFileId" : @(555),
		@"chatLists" : @[@{@"@type" : @"chatListFolder", @"chat_folder_id" : @(4)}],
		@"previewReactionSummary" : @"\U0001F44D 2",
	};
	NSDictionary *row = TGChatRow(chat, @"12:00");
	XCTAssertEqualObjects(row[TGRowChatPreviewKind], @"photo");
	XCTAssertEqualObjects(row[TGRowChatPreviewFileId], @(555));
	XCTAssertEqualObjects(row[TGRowChatPreviewBadge],
			@"Work · \U0001F44D 2");
}

- (void)testGroupTypingPreviewNamesTheSender {
	TGClient *c = [TGClient shared];
	c.usersById[@(5)] = @"Ann";
	c.chatsById[@(7)] = [@{@"id" : @(7), @"isGroup" : @YES} mutableCopy];
	[c handleUpdate:@{
		@"@type" : @"updateChatAction",
		@"chat_id" : @(7),
		@"sender_id" : @{@"user_id" : @(5)},
		@"action" : @{@"@type" : @"chatActionTyping"},
	}];
	XCTAssertEqualObjects(c.chatsById[@(7)][@"action"], @"Ann: typing...");
}

- (void)testChatBackgroundStoredAndClearedFromChat {
	TGClient *c = [TGClient shared];
	NSDictionary *bg = @{
		@"@type" : @"chatBackground",
		@"background" : @{
			@"@type" : @"background",
			@"id" : @1001,
			@"type" : @{
				@"@type" : @"backgroundTypeFill",
				@"fill" : @{@"@type" : @"backgroundFillSolid", @"color" : @(0x112233)},
			},
		},
	};
	[c mergeChat:@{@"id" : @(42), @"title" : @"Bg", @"background" : bg}];
	NSDictionary *stored = [[TGChatListStore shared] chatBackgroundForChat:42 dark:NO];
	XCTAssertEqualObjects(stored[@"background"][@"id"], @1001);

	[c handleUpdate:@{@"@type" : @"updateChatBackground", @"chat_id" : @(42)}];
	XCTAssertTrue([[TGChatListStore shared] chatBackgroundForChat:42 dark:NO] == nil);
}

/// A theme set on a chat never reached its wallpaper: it was stored and read
/// by nothing.
- (void)testChatTheme_IsTheWallpaperWhenThereIsNoOther {
	[TGClient shared].chatsById[@77] = [@{@"chatTheme" : @{@"@type" : @"chatThemeEmoji", @"name" : @"duck"}} mutableCopy];
	NSDictionary *bg = [[TGChatListStore shared] chatBackgroundForChat:77 dark:NO];
	XCTAssertEqualObjects(bg[@"background"][@"type"][@"theme_name"], @"duck");
	NSDictionary *own = @{@"background" : @{@"id" : @5}};
	NSDictionary *settings = @{@"background" : @{@"id" : @6}};
	[TGClient shared].chatsById[@77] = [@{@"chatTheme" : @{@"@type" : @"chatThemeGift",
			@"gift_theme" : @{@"light_settings" : settings, @"dark_settings" : settings}}} mutableCopy];
	XCTAssertEqualObjects([[TGChatListStore shared] chatBackgroundForChat:77 dark:NO][@"background"][@"id"], @6);
	[TGClient shared].chatsById[@77] = [@{@"chatBackground" : own, @"chatTheme" : @{@"@type" : @"chatThemeEmoji", @"name" : @"x"}} mutableCopy];
	XCTAssertEqualObjects([[TGChatListStore shared] chatBackgroundForChat:77 dark:NO], own);
	[[TGClient shared].chatsById removeObjectForKey:@77];
}

/// Ticks and the unread divider in a forum topic took the whole group's marks.
- (void)testTopicReads_AreTheTopicsOwn {
	TGClient *c = [TGClient shared];
	c.chatsById[@78] = [@{@"readInbox" : @100, @"readOutbox" : @200} mutableCopy];
	XCTAssertEqual([c lastReadInChat:78 thread:3 outbox:YES], 200LL);
	[c handleUpdate:@{@"@type" : @"updateForumTopic", @"chat_id" : @78, @"forum_topic_id" : @3,
			@"last_read_inbox_message_id" : @10, @"last_read_outbox_message_id" : @20}];
	XCTAssertEqual([c lastReadInChat:78 thread:3 outbox:YES], 20LL);
	XCTAssertEqual([c lastReadInChat:78 thread:3 outbox:NO], 10LL);
	XCTAssertEqual([c lastReadInChat:78 thread:0 outbox:YES], 200LL);
	[c.chatsById removeObjectForKey:@78];
}

@end
