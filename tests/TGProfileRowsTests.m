// TGProfileRowsTests.m - the profile screens as data.
//
// The profile, Group Settings and the photo gallery only describe sections;
// TGRowsViewController draws them. These tests pin the section order for the
// three peer kinds, the media tab strip's row kind and the grid chunking.
#import "TGTestRunner.h"
#import "TGRows.h"
#import "TGProfileLogic.h"
#import "TGProfileTabs.h"
#import "TGUIFormat.h"

@interface TGProfileRowsTests : XCTestCase @end

static NSArray *ProfileRowKinds(NSArray *rows) {
	NSMutableArray *out = [NSMutableArray array];
	for (NSDictionary *row in rows)
		[out addObject:row[TGRowKind] ?: @""];
	return out;
}

static NSDictionary *InfoRow(NSString *kind, NSString *label, NSString *value) {
	return @{@"kind" : kind, @"label" : label, @"value" : value};
}

@implementation TGProfileRowsTests

- (void)testUserFixtureIsDetailsThenMedia {
	__block NSString *tappedKind = nil;
	NSArray *sections = TGProfileSectionsForFixture(@{
		@"details" : @[
			InfoRow(@"phone", @"Mobile", @"+1 555 0100"),
			InfoRow(@"bio", @"Bio", @"Mathematician"),
		],
		@"mediaTabs" : @[
			@{@"title" : @"Media", @"kind" : @"media"},
			@{@"title" : @"Files", @"kind" : @"files"},
		],
		@"mediaKind" : @"files",
		@"mediaRows" : @[TGPictureRow(@"notes.pdf", @"12 KB", nil)],
		@"handlers" : @{
			@"detail" : ^(id kind){ tappedKind = kind; },
		},
	});

	// Delete Contact is in Edit, as in official.
	XCTAssertEqual(sections.count, (NSUInteger)2);
	XCTAssertEqualObjects(ProfileRowKinds(sections[0][@"rows"]),
			(@[TGKindDisclosure, TGKindDisclosure]));
	XCTAssertEqualObjects(sections[1][@"rows"][0][TGRowKind],
			TGKindTabStrip);
	XCTAssertEqualObjects(sections[1][@"rows"][1][TGRowKind],
			TGKindPicture);

	((void (^)(void))sections[0][@"rows"][0][TGRowTap])();
	XCTAssertEqualObjects(tappedKind, @"phone");
}

- (void)testGroupFixtureKeepsCommunityBeforeTheCardAndMembersAfter {
	NSArray *sections = TGProfileSectionsForFixture(@{
		@"community" : @{
			@"id" : @(-1001),
			@"title" : @"Design",
			@"subtitle" : @"Community with 3 chats",
		},
		@"details" : @[
			InfoRow(@"invite", @"Link", @"https://t.me/design"),
			InfoRow(@"about", @"Description", @"A place to talk"),
		],
		@"members" : @[
			@{@"id" : @(1), @"name" : @"Ada", @"status" : @"owner"},
			@{@"id" : @(2), @"name" : @"Bob", @"status" : @"admin"},
		],
		@"memberCount" : @(2),
		@"mediaTabs" : @[@{@"title" : @"Media", @"kind" : @"media"}],
		@"mediaKind" : @"media",
	});

	XCTAssertEqual(sections.count, (NSUInteger)4);
	XCTAssertEqualObjects(sections[0][@"rows"][0][TGRowKind], TGKindPeerRow);
	XCTAssertEqualObjects(sections[1][@"rows"][0][TGRowKind],
			TGKindDisclosure);
	XCTAssertEqualObjects(sections[2][@"header"], @"2 members");
	XCTAssertEqualObjects(ProfileRowKinds(sections[2][@"rows"]),
			(@[TGKindPeerRow, TGKindPeerRow]));
	XCTAssertEqualObjects(sections[2][@"rows"][0][TGRowBadge], @"Owner");
	XCTAssertEqualObjects(sections[3][@"rows"][0][TGRowKind],
			TGKindTabStrip);
}

- (void)testChannelFixtureListsNoReadersAndHasNoDangerSection {
	NSArray *sections = TGProfileSectionsForFixture(@{
		@"isChannel" : @YES,
		@"details" : @[
			InfoRow(@"invite", @"Link", @"https://t.me/design_channel"),
			InfoRow(@"about", @"Description", @"Posts about design"),
		],
		@"members" : @[@{@"id" : @(7), @"name" : @"Carol"}],
		@"memberCount" : @(42),
		@"mediaTabs" : @[
			@{@"title" : @"Media", @"kind" : @"media"},
			@{@"title" : @"Similar Channels", @"kind" : @"similar"},
		],
		@"mediaKind" : @"media",
	});

	// Subscribers open from the administrator's rows, never inline.
	XCTAssertEqual(sections.count, (NSUInteger)2);
	XCTAssertEqualObjects(sections[1][@"rows"][0][TGRowKind],
			TGKindTabStrip);
	XCTAssertEqualObjects(sections[1][@"rows"][0][TGRowTabStripSelected],
			@"media");
}

- (void)testMediaTabRowIsTheSharedTabStrip {
	NSArray *tabs = @[
		@{@"title" : @"Media", @"kind" : @"media"},
		@{@"title" : @"Files", @"kind" : @"files"},
	];
	NSMutableDictionary *row = TGProfileMediaTabRowModel(tabs, nil);
	XCTAssertEqualObjects(row[TGRowKind], TGKindTabStrip);
	XCTAssertEqualObjects(row[TGRowTabStripItems], tabs);
	XCTAssertEqualObjects(row[TGRowTabStripSelected], @"media");

	NSMutableDictionary *chosen = TGProfileMediaTabRowModel(tabs, @"files");
	XCTAssertEqualObjects(chosen[TGRowTabStripSelected], @"files");
}

- (void)testGridChunksAListIntoFullLines {
	NSArray *items = @[@"0", @"1", @"2", @"3", @"4", @"5", @"6"];
	NSArray *rows = TGProfileGridRowModels(items, 3,
			^NSDictionary *(NSInteger index){
		return @{TGGridItemCaption : items[(NSUInteger)index]};
	}, nil);

	XCTAssertEqual(rows.count, (NSUInteger)3);
	XCTAssertEqualObjects(rows[0][TGRowKind], TGKindGrid);
	XCTAssertEqual([rows[0][TGRowGridItems] count], (NSUInteger)3);
	XCTAssertEqual([rows[1][TGRowGridItems] count], (NSUInteger)3);
	XCTAssertEqual([rows[2][TGRowGridItems] count], (NSUInteger)1);
	XCTAssertEqualObjects(rows[0][TGRowGridColumns], @3);
	XCTAssertEqualObjects(rows[2][TGRowGridItems][0][TGGridItemCaption],
			@"6");
}

- (void)testGridTapReportsTheGlobalIndex {
	__block NSInteger seen = -1;
	NSArray *items = @[@"a", @"b", @"c", @"d"];
	NSArray *rows = TGProfileGridRowModels(items, 2, nil,
			^(NSInteger index){ seen = index; });
	XCTAssertEqual(rows.count, (NSUInteger)2);
	void (^tap)(NSInteger) = rows[1][TGRowGridTap];
	tap(1);
	XCTAssertEqual(seen, (NSInteger)3);
}


#pragma mark - header

- (void)testChatTiles_FollowTheOfficialOrderAndKeepFive {
	XCTAssertEqualObjects(TGProfileChatTiles(@{@"isChannel" : @YES, @"isSupergroup" : @YES,
			@"isMember" : @YES, @"hasDiscussion" : @YES, @"canSearch" : @YES}),
			(@[@"mute", @"discuss", @"search", @"leave", @"more"]));
	// A sixth tile: search goes first beside Discuss.
	XCTAssertEqualObjects(TGProfileChatTiles(@{@"isChannel" : @YES, @"isSupergroup" : @YES,
			@"isMember" : @YES, @"hasDiscussion" : @YES, @"canSearch" : @YES, @"hasVideoChat" : @YES}),
			(@[@"voice", @"mute", @"discuss", @"leave", @"more"]));
	// Direct messages take the discussion's place for a reader.
	XCTAssertEqualObjects(TGProfileChatTiles(@{@"isChannel" : @YES, @"isSupergroup" : @YES,
			@"isMember" : @YES, @"hasDiscussion" : @YES, @"hasDirect" : @YES}),
			(@[@"message", @"mute", @"leave", @"more"]));
	// The owner may start one and does not leave from a tile.
	XCTAssertEqualObjects(TGProfileChatTiles(@{@"isSupergroup" : @YES, @"isMember" : @YES,
			@"canManage" : @YES, @"canStartVideoChat" : @YES}), (@[@"voice", @"mute", @"more"]));
	// A basic group has no Leave tile.
	XCTAssertEqualObjects(TGProfileChatTiles(@{@"isMember" : @YES}), (@[@"mute", @"more"]));
}

- (void)testUserTiles_FollowTheOfficialOrder {
	XCTAssertEqualObjects(TGProfileUserTiles(@{@"canCall" : @YES, @"canVideo" : @YES}),
			(@[@"message", @"call", @"video", @"mute", @"more"]));
	XCTAssertEqualObjects(TGProfileUserTiles(@{@"canCall" : @YES, @"inChat" : @YES}),
			(@[@"call", @"mute", @"search", @"more"]));
	// A bot's Stop stands after Mute and Search, and goes once it is blocked.
	XCTAssertEqualObjects(TGProfileUserTiles(@{@"isBot" : @YES, @"inChat" : @YES, @"canCall" : @YES}),
			(@[@"mute", @"search", @"stop", @"more"]));
	XCTAssertEqualObjects(TGProfileUserTiles(@{@"isBot" : @YES, @"blocked" : @YES}),
			(@[@"message", @"mute", @"more"]));
	XCTAssertEqualObjects(TGProfileUserTiles(@{@"isSupport" : @YES, @"canCall" : @YES}),
			(@[@"message", @"mute"]));
	XCTAssertEqualObjects(TGProfileUserTiles(@{@"isDeleted" : @YES, @"canCall" : @YES}),
			(@[@"message", @"mute", @"more"]));
}

- (void)testNameMarks_AWarningTakesTheStatusPlace {
	NSDictionary *fake = TGProfileNameMarks(@{@"isFake" : @YES, @"isScam" : @YES,
			@"isPremium" : @YES, @"hasStatus" : @YES});
	XCTAssertEqualObjects(fake, (@{@"tag" : @"Fake", @"verified" : @NO, @"status" : @NO, @"premium" : @NO}));
	XCTAssertEqualObjects(TGProfileNameMarks(@{@"isScam" : @YES})[@"tag"], @"Scam");
	// The mark of a verified peer stands beside its status and replaces the star.
	XCTAssertEqualObjects(TGProfileNameMarks(@{@"isVerified" : @YES, @"isPremium" : @YES, @"hasStatus" : @YES}),
			(@{@"verified" : @YES, @"status" : @YES, @"premium" : @NO}));
	XCTAssertEqualObjects(TGProfileNameMarks(@{@"isPremium" : @YES}),
			(@{@"verified" : @NO, @"status" : @NO, @"premium" : @YES}));
}

- (void)testWrappedLines_BreakAtSpacesAndInsideALongWord {
	CGFloat (^measure)(NSString *) = ^CGFloat(NSString *text){ return (CGFloat)text.length; };
	XCTAssertEqualObjects(TGWrappedLines(@"Telegram News", 20, measure), (@[@"Telegram News"]));
	XCTAssertEqualObjects(TGWrappedLines(@"one two three", 7, measure), (@[@"one two", @"three"]));
	XCTAssertEqualObjects(TGWrappedLines(@"abcdefgh", 3, measure), (@[@"abc", @"def", @"gh"]));
	XCTAssertEqualObjects(TGWrappedLines(@"", 3, measure), (@[@""]));
	// Nothing fits, and it still ends; the emoji stays whole.
	XCTAssertEqualObjects(TGWrappedLines(@"😀😀", 1, measure), (@[@"😀", @"😀"]));
}

- (void)testTabs_DropOnlyWhatIsKnownToBeEmpty {
	NSArray *kinds = @[@"stories", @"media", @"files", @"links"];
	XCTAssertEqualObjects(TGProfileTabsWithContent(kinds,
			@{@"media" : @3, @"files" : @0, @"stories" : @0}), (@[@"stories", @"media", @"links"]));
}

/// Show Calendar was missing: the calendar answer is read as days with the
/// message each one jumps to; a non-calendar answer is no days.
- (void)testCalendarDays_ReadTheDayAndItsMessage {
	NSArray *days = TGProfileCalendarDays(@{@"@type" : @"messageCalendar", @"total_count" : @7,
		@"days" : @[@{@"total_count" : @3, @"message" : @{@"id" : @(9 << 20), @"date" : @1764979200}},
			@{@"total_count" : @4, @"message" : @{@"id" : @0}}]});
	XCTAssertEqual(days.count, (NSUInteger)1);
	XCTAssertEqualObjects(days[0][@"messageId"], @(9 << 20));
	XCTAssertEqualObjects(days[0][@"count"], @3);
	XCTAssertEqual(TGProfileCalendarDays(@{@"@type" : @"error"}).count, (NSUInteger)0);
}

@end
