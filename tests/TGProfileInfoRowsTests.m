// TGProfileInfoRowsTests.m — the profile card's rows, out of UIKit.
//
// Official draws phone, username, birthday and the long text in that order,
// gives none of them a leading glyph, and keeps the community, the personal
// channel, the linked chat and similar channels out of the info card. These
// are the rules the table reads, so a reload cannot reorder them.
#import "TGTestRunner.h"
#import "TGProfileLogic.h"
#import "TGPremiumOptions.h"
#import "TGRows.h"

@interface TGProfileInfoRowsTests : XCTestCase @end

static NSArray *Kinds(NSArray *rows) {
	NSMutableArray *out = [NSMutableArray array];
	for (NSDictionary *row in rows)
		[out addObject:row[@"kind"] ?: @""];
	return out;
}

static NSDictionary *RowOfKind(NSArray *rows, NSString *kind) {
	for (NSDictionary *row in rows)
		if ([row[@"kind"] isEqualToString:kind])
			return row;
	return nil;
}

@implementation TGProfileInfoRowsTests

- (void)testUserRowOrder_PlainRecord {
	NSArray *rows = TGProfileUserInfoRows(@{
		@"phoneNumber"      : @"15551234",
		@"activeUsernames"  : @[@"ada", @"ada_l"],
		@"birthday"         : @"10 December 1815",
		@"bio"              : @"Mathematician",
		@"note"             : @"met in London",
		@"businessLocation" : @"London",
		@"isContact"        : @NO,
		@"isOwnProfile"     : @NO,
		@"isBot"            : @NO,
		@"blocked"          : @NO,
	});
	XCTAssertEqualObjects(Kinds(rows),
			(@[@"phone", @"username", @"birthday", @"bio",
			   @"note", @"businessLocation", @"addContact", @"block"]));
	XCTAssertEqualObjects(RowOfKind(rows, @"username")[@"value"], @"@ada");
	// The other active username was read and dropped; official writes it
	// under the first.
	XCTAssertEqualObjects(RowOfKind(rows, @"username")[@"also"], @"also @ada_l");
	XCTAssertEqualObjects(RowOfKind(rows, @"phone")[@"value"], @"+1 555 123 4");
	XCTAssertEqualObjects(RowOfKind(rows, @"birthday")[@"value"], @"10 December 1815");
	XCTAssertEqualObjects(RowOfKind(rows, @"bio")[@"label"], @"Bio");
}

- (void)testUserRowOrder_WarningTakesTheAboutPlaceAfterBirthday {
	NSArray *rows = TGProfileUserInfoRows(@{
		@"phoneNumber" : @"15551234",
		@"birthday"    : @"1 January 2000",
		@"isScam"      : @YES,
		@"isContact"   : @YES,
	});
	NSArray *kinds = Kinds(rows);
	XCTAssertEqualObjects(kinds, (@[@"phone", @"birthday", @"warning"]));
}

- (void)testGroupRowOrder_CommunityLinkedAndSimilarAreNotInfoRows {
	NSArray *rows = TGProfileGroupInfoRows(@{
		@"communityId"          : @(77),
		@"communityName"        : @"Design",
		@"communitySubtitle"    : @"Community with 3 chats",
		@"username"             : @"design_group",
		@"description"          : @"A place to talk",
		@"canManage"            : @YES,
		@"isChannel"            : @NO,
		@"linkedChatTitle"      : @"Design Discussion",
		@"similarChannelsCount" : @(12),
		@"similarChannelsValue" : @"12 channels",
	});
	XCTAssertEqualObjects(Kinds(rows), (@[@"invite", @"about", @"settings"]));
	XCTAssertEqualObjects(RowOfKind(rows, @"invite")[@"label"], @"Link");
	XCTAssertEqualObjects(RowOfKind(rows, @"about")[@"label"], @"Description");
	XCTAssertEqualObjects(RowOfKind(rows, @"settings")[@"value"], @"Group Settings");
	XCTAssertNil(RowOfKind(rows, @"community"));
	XCTAssertNil(RowOfKind(rows, @"linkedChat"));
	XCTAssertNil(RowOfKind(rows, @"similarChannels"));
}

- (void)testChannelRowOrder_HasNoDiscussionOrSimilarRow {
	NSArray *rows = TGProfileGroupInfoRows(@{
		@"inviteLink"           : @"https://t.me/design_channel",
		@"description"          : @"Posts about design",
		@"canManage"            : @YES,
		@"isChannel"            : @YES,
		@"linkedChatTitle"      : @"Design Discussion",
		@"similarChannelsCount" : @(12),
		@"similarChannelsValue" : @"12 channels",
	});
	XCTAssertEqualObjects(Kinds(rows), (@[@"invite", @"about", @"settings"]));
	XCTAssertEqualObjects(RowOfKind(rows, @"invite")[@"value"],
			@"https://t.me/design_channel");
	XCTAssertEqualObjects(RowOfKind(rows, @"settings")[@"value"], @"Channel Settings");
}

- (void)testNoInfoRowKindDrawsALeadingGlyph {
	NSArray *kinds = @[@"phone", @"username", @"birthday", @"bio", @"about",
			@"note", @"invite", @"community", @"linkedChat", @"similarChannels",
			@"directMessages", @"businessLocation", @"addContact", @"warning"];
	for (NSString *kind in kinds)
		XCTAssertNil(TGProfileRowGlyphName(kind), @"%@ must not carry a glyph", kind);
	XCTAssertNil(TGProfileRowGlyphName(@"anything else"));
	XCTAssertNil(TGProfileRowGlyphName(nil));
}

- (void)testDisplayName_UsesTheNameAndFallsBackToPhone {
	XCTAssertEqualObjects(TGProfileDisplayName(
			(@{@"first_name" : @"Ada", @"last_name" : @"Lovelace"}), @""),
			@"Ada Lovelace");
	XCTAssertEqualObjects(TGProfileDisplayName(@{@"last_name" : @"Lovelace"}, @""),
			@"Lovelace");
	XCTAssertEqualObjects(TGProfileDisplayName(@{}, @"15551234"), @"+15551234");
	XCTAssertEqualObjects(TGProfileDisplayName(
			(@{@"phone_number" : @"+15559876"}), @""), @"+15559876");
	XCTAssertEqualObjects(TGProfileDisplayName(@{}, @""), @"");
}

// A bot that works in groups offered no way to add it; a verified bot
// showed nothing of its verifier.
- (void)testBot_AddToGroupOrVerification {
	NSArray *rows = TGProfileUserInfoRows(@{ @"isBot" : @YES, @"botCanJoinGroups" : @YES });
	XCTAssertEqualObjects(RowOfKind(rows, @"addBotToChat")[@"value"], @"Add to Group or Channel");
	rows = TGProfileUserInfoRows(@{ @"isBot" : @YES, @"botCanJoinGroups" : @YES, @"botVerification" : @"Verified by X" });
	XCTAssertNil(RowOfKind(rows, @"addBotToChat"));
	XCTAssertEqualObjects(RowOfKind(rows, @"verification")[@"value"], @"Verified by X");
}

- (void)testGroup_BotVerificationRow {
	NSArray *rows = TGProfileGroupInfoRows(@{
		@"username" : @"chan",
		@"description" : @"News",
		@"botVerification" : @"Verified by OfficialOrg",
	});
	XCTAssertEqualObjects(RowOfKind(rows, @"verification")[@"value"], @"Verified by OfficialOrg");
}

- (void)testGroup_BoostLevelRow {
	NSArray *rows = TGProfileGroupInfoRows(@{
		@"username" : @"chan",
		@"boostLevel" : @3,
	});
	XCTAssertEqualObjects(RowOfKind(rows, @"boosts")[@"value"], @"Level 3");
}


// PeerInfoScreenBusinessHoursItem: status, today's hours or when it opens,
// and the week for the tap.
- (void)testBusinessHours_OpenClosedAndWeek {
	NSDictionary *open = @{@"local_opening_hours" : @{@"time_zone_id" : @"x",
		@"opening_hours" : @[@{@"start_minute" : @(9 * 60), @"end_minute" : @(18 * 60)}]},
		@"next_close_in" : @3600, @"next_open_in" : @80000};
	NSDictionary *row = TGBusinessHoursRow(open, 1763200000, NO);
	XCTAssertEqualObjects(row[@"kind"], @"businessHours");
	XCTAssertTrue([row[@"value"] hasPrefix:@"Open"], @"%@", row[@"value"]);
	XCTAssertTrue([row[@"week"] hasPrefix:@"Monday: 09:00 – 18:00\nTuesday: closed"], @"%@", row[@"week"]);
	NSMutableDictionary *closed = [open mutableCopy];
	closed[@"next_close_in"] = @0;
	closed[@"next_open_in"] = @(2 * 3600 + 30);
	XCTAssertEqualObjects(TGBusinessHoursRow(closed, 1763200000, NO)[@"value"], @"Closed · Opens in 2 hours");
	closed[@"next_open_in"] = @600;
	XCTAssertEqualObjects(TGBusinessHoursRow(closed, 1763200000, NO)[@"value"], @"Closed · Opens in 10 minutes");
	XCTAssertNil(TGBusinessHoursRow(@{}, 0, NO));
}

// Parity: official opens the card of someone on an unofficial client with
// a warning (PeerInfoProfileItems.swift, InfoSection.unofficial).
- (void)testUnofficialApp_WarningComesFirst {
	NSArray *rows = TGProfileUserInfoRows(@{ @"unofficialApp" : @YES, @"name" : @"Ann",
			@"phoneNumber" : @"15551234567" });
	XCTAssertEqualObjects(rows[0][@"kind"], @"unofficial");
	XCTAssertEqualObjects(rows[0][@"value"],
			@"Ann uses an unofficial Telegram client – messages to this user may be less secure.");
	XCTAssertEqualObjects(rows[1][@"kind"], @"phone");
	NSArray *plain = TGProfileUserInfoRows(@{ @"phoneNumber" : @"15551234567" });
	XCTAssertEqualObjects(plain[0][@"kind"], @"phone");
}

// Parity: a bot's open affiliate program, with official's badge and footer
// (PeerInfoProfileItems.swift, botAffiliateProgram).
- (void)testBotAffiliateProgram_RowAndFooter {
	NSArray *rows = TGProfileUserInfoRows(@{ @"isBot" : @YES, @"name" : @"Shop",
			@"affiliatePermille" : @125 });
	NSDictionary *row = RowOfKind(rows, @"affiliate");
	XCTAssertEqualObjects(row[@"value"], @"Affiliate Program");
	XCTAssertEqualObjects(row[@"badge"], @"12.5%");
	XCTAssertEqualObjects(RowOfKind(rows, @"affiliateInfo")[@"value"],
			@"Share a link to Shop with your friends and and earn 12.5% of their spending there.");
	XCTAssertNil(RowOfKind(TGProfileUserInfoRows(@{ @"isBot" : @YES, @"affiliatePermille" : @0 }), @"affiliate"));
	XCTAssertNil(RowOfKind(TGProfileUserInfoRows(@{ @"affiliatePermille" : @100 }), @"affiliate"));
}

- (void)testPermilleText {
	XCTAssertEqualObjects(TGProfilePermilleText(100), @"10");
	XCTAssertEqualObjects(TGProfilePermilleText(125), @"12.5");
	XCTAssertEqualObjects(TGProfilePermilleText(5), @"0.5");
}

// Parity: the bot member's line in the members list.
- (void)testMemberRow_BotAccessSubtitle {
	NSDictionary *reads = TGProfileMemberRowModel(@{ @"id" : @1, @"name" : @"Bot", @"botAccess" : @"reads" }, 0);
	XCTAssertEqualObjects(reads[TGRowDetail], @"has access to messages");
	NSDictionary *blind = TGProfileMemberRowModel(@{ @"id" : @2, @"name" : @"Bot", @"botAccess" : @"noReads" }, 0);
	XCTAssertEqualObjects(blind[TGRowDetail], @"has no access to messages");
	XCTAssertNil(TGProfileMemberRowModel(@{ @"id" : @3, @"name" : @"Ann" }, 0)[TGRowDetail]);
}

- (void)testBotAndGroupExtendedRows {
	NSArray *rows = TGProfileUserInfoRows(@{
		@"isBot" : @YES,
		@"tonRevenue" : @{@"totalAmount" : @5000000000LL, @"balanceAmount" : @1250000000LL},
		@"starsRevenue" : @{@"total" : @900, @"current" : @300},
		@"botFlags" : @{@"canBeAddedToAttachmentMenu" : @YES},
		@"addedToAttachmentMenu" : @NO,
		@"canSendGift" : @YES,
		@"acceptedGiftTypes" : @{@"unlimitedGifts" : @YES, @"upgradedGifts" : @YES},
	});
	XCTAssertEqualObjects(RowOfKind(rows, @"balanceTon")[@"badge"], @"1.25 TON");
	XCTAssertEqualObjects(RowOfKind(rows, @"balanceStars")[@"badge"], @"300 ★");
	XCTAssertEqualObjects(RowOfKind(rows, @"balanceStars")[@"section"], @"balance");
	XCTAssertNotNil(RowOfKind(rows, @"attachmentMenu"));
	XCTAssertEqualObjects(RowOfKind(rows, @"acceptedGifts")[@"value"], @"Unlimited, Upgraded");

	NSArray *groupRows = TGProfileGroupInfoRows(@{@"balance" : @"5 ★"});
	XCTAssertNotNil(RowOfKind(groupRows, @"botRevenue"));
}

// Parity with PeerInfoProfileItems.swift: each of these was a bare value, a
// wrong label or no row at all.
- (void)testPhone_IsGroupedAndAFragmentNumberSaysSo {
	NSDictionary *row = RowOfKind(TGProfileUserInfoRows(@{@"phoneNumber" : @"79991234567"}), @"phone");
	XCTAssertEqualObjects(row[@"label"], @"Mobile");
	XCTAssertEqualObjects(row[@"value"], @"+7 999 123 4567");
	row = RowOfKind(TGProfileUserInfoRows(@{@"phoneNumber" : @"4915112345678"}), @"phone");
	XCTAssertEqualObjects(row[@"value"], @"+49 151 123 45678");
	row = RowOfKind(TGProfileUserInfoRows(@{@"phoneNumber" : @"88812345678"}), @"phone");
	XCTAssertEqualObjects(row[@"label"], @"anonymous number");
	XCTAssertTrue([row[@"value"] hasPrefix:@"+888 "], @"%@", row[@"value"]);
	XCTAssertFalse(TGProfilePhoneIsAnonymous(@"+79991234567"));
}

// Settings > Telegram Premium was one alert with a date; the page lists the
// plans and buys one through its bot link.
- (void)testPremiumPlans_ReadThePriceAndTheBotLink {
	NSDictionary *state = @{@"payment_options" : @[
		@{@"is_current" : @NO, @"payment_option" : @{@"currency" : @"USD", @"amount" : @3999,
			@"discount_percentage" : @40, @"month_count" : @12,
			@"payment_link" : @{@"@type" : @"internalLinkTypeBotStart",
					@"bot_username" : @"PremiumBot", @"start_parameter" : @"year"}}},
		@{@"payment_option" : @{@"currency" : @"USD", @"amount" : @0, @"month_count" : @1}},
	]};
	NSArray *plans = TGPremiumPlans(state);
	XCTAssertEqual(plans.count, 1u, @"a free plan is no plan");
	XCTAssertEqualObjects(plans[0][@"title"], @"Annual");
	XCTAssertEqualObjects(plans[0][@"price"], @"USD 39.99");
	XCTAssertEqualObjects(plans[0][@"perMonth"], @"USD 3.33/month");
	XCTAssertEqualObjects(plans[0][@"botUsername"], @"PremiumBot");
	XCTAssertEqualObjects(plans[0][@"startParameter"], @"year");
	XCTAssertEqualObjects(TGPremiumFeatureTitle(@"voiceRecognition"), @"Voice-to-Text Conversion");
	XCTAssertNil(TGPremiumFeatureTitle(@"chatBoost"));
	XCTAssertEqual(TGPremiumPlans(nil).count, 0u);
}

// A collectible name's tap only copied it; official tells where and for how
// much it was bought.
- (void)testCollectibleUsername_SaysWhereAndForHowMuch {
	NSString *text = TGProfileCollectibleUsernameText(@"durov", @{@"purchaseDate" : @1700000000,
			@"currency" : @"USD", @"amount" : @1250050, @"cryptocurrency" : @"TON",
			@"cryptocurrencyAmount" : @(5000LL * 1000000000LL)});
	XCTAssertTrue([text hasPrefix:@"The username @durov was acquired on Fragment on "], @"%@", text);
	XCTAssertTrue([text hasSuffix:@" for ~5000 TON (12500.5 USD)."], @"%@", text);
	XCTAssertEqualObjects(TGProfileBareUsername(@"https://t.me/durov"), @"durov");
	XCTAssertEqualObjects(TGProfileBareUsername(@"@durov"), @"durov");
}

// Every supergroup's update re-read whatever channel was open, about once a
// second on a busy account.
- (void)testFullInfo_OnlyThisPeersUpdateReloads {
	NSDictionary *mine = @{@"kind" : @"supergroup", @"id" : @1006503122};
	XCTAssertTrue(TGProfileOwnsFullInfo(mine, -1001006503122LL, 0));
	XCTAssertFalse(TGProfileOwnsFullInfo(mine, -1001000000001LL, 0));
	XCTAssertFalse(TGProfileOwnsFullInfo(mine, 1006503122, 1006503122));
	XCTAssertTrue(TGProfileOwnsFullInfo(@{@"kind" : @"basicGroup", @"id" : @42}, -42, 0));
	XCTAssertTrue(TGProfileOwnsFullInfo(@{@"kind" : @"user", @"id" : @42}, 42, 42));
	// The chat updates already carry the chat id, for people and groups alike.
	XCTAssertTrue(TGProfileOwnsFullInfo(@{@"kind" : @"chat", @"id" : @42}, 42, 42));
	XCTAssertTrue(TGProfileOwnsFullInfo(@{@"kind" : @"chat", @"id" : @(-1001006503122LL)}, -1001006503122LL, 0));
	XCTAssertFalse(TGProfileOwnsFullInfo(@{@"kind" : @"user", @"id" : @43}, 42, 42));
}

- (void)testBirthday_LabelSaysToday {
	NSDictionary *row = RowOfKind(TGProfileUserInfoRows(
			(@{@"birthday" : @"July 1", @"birthdayToday" : @YES})), @"birthday");
	XCTAssertEqualObjects(row[@"label"], @"birthday today");
	XCTAssertEqualObjects(row[@"value"], @"July 1");
}

- (void)testWarning_ReplacesTheDescriptionEverywhere {
	NSDictionary *user = RowOfKind(TGProfileUserInfoRows((@{@"isFake" : @YES, @"bio" : @"x"})), @"warning");
	XCTAssertTrue([user[@"value"] rangeOfString:@"impersonates"].length > 0);
	NSArray *rows = TGProfileGroupInfoRows((@{@"username" : @"c", @"description" : @"Buy now",
			@"isScam" : @YES, @"isChannel" : @YES}));
	XCTAssertEqualObjects(Kinds(rows), (@[@"invite", @"warning"]));
	XCTAssertTrue([RowOfKind(rows, @"warning")[@"value"] rangeOfString:@"this channel as a scam"].length > 0);
	rows = TGProfileGroupInfoRows((@{@"isScam" : @YES, @"isChannel" : @NO}));
	XCTAssertTrue([RowOfKind(rows, @"warning")[@"value"] rangeOfString:@"this group as a scam"].length > 0);
}

- (void)testGroup_OtherUsernamesGoUnderTheLink {
	NSArray *rows = TGProfileGroupInfoRows((@{@"username" : @"one",
			@"activeUsernames" : @[@"one", @"two", @"three"]}));
	XCTAssertEqualObjects(RowOfKind(rows, @"invite")[@"also"], @"also @two, @three");
	XCTAssertNil(RowOfKind(TGProfileGroupInfoRows(@{@"username" : @"one",
			@"activeUsernames" : @[@"one"]}), @"invite")[@"also"]);
}

- (void)testBalance_ShowsOnlyWhatWasEverEarned {
	NSDictionary *ton = @{@"totalAmount" : @5000000000LL, @"balanceAmount" : @1250000000LL};
	NSDictionary *stars = @{@"total" : @900, @"current" : @300};
	XCTAssertEqualObjects(TGProfileBalanceText(ton, stars), @"1.25 TON  300 ★");
	XCTAssertEqualObjects(TGProfileBalanceText(nil, stars), @"300 ★");
	XCTAssertEqualObjects(TGProfileBalanceText((@{@"totalAmount" : @0}), nil), @"");
	XCTAssertNil(RowOfKind(TGProfileGroupInfoRows(@{@"balance" : @""}), @"botRevenue"));
	XCTAssertEqualObjects(RowOfKind(TGProfileGroupInfoRows(@{@"balance" : @"300 ★"}), @"botRevenue")[@"badge"], @"300 ★");
	// The amount stands at the row's trailing edge; as a card label it was dropped.
	XCTAssertEqualObjects(TGProfileInfoRowModel(RowOfKind(TGProfileGroupInfoRows(
			@{@"balance" : @"300 ★"}), @"botRevenue"))[TGRowDetail], @"300 ★");
}

- (void)testBotOpenApp_AndSecretKeyRows {
	XCTAssertNotNil(RowOfKind(TGProfileUserInfoRows((@{@"isBot" : @YES, @"hasMainWebApp" : @YES})), @"openApp"));
	XCTAssertNil(RowOfKind(TGProfileUserInfoRows(@{@"hasMainWebApp" : @YES}), @"openApp"));
	XCTAssertEqualObjects([Kinds(TGProfileUserInfoRows(@{@"hasEncryptionKey" : @YES})) lastObject], @"encryptionKey");
}

- (void)testBusinessHours_UnfoldIntoTheWeek {
	NSDictionary *detail = @{@"kind" : @"businessHours", @"label" : @"business hours",
			@"value" : @"Open", @"week" : @"Monday: closed", @"expanded" : @YES};
	XCTAssertEqualObjects(TGProfileInfoRowModel(detail)[TGRowDetail], @"Open\nMonday: closed");
}

// Both clocks used to be the reader's: a shop in another zone never showed
// its own hours.
- (void)testBusinessHours_SwitchToTheirZoneOnlyWhenItDiffers {
	NSArray *mine = @[@{@"start_minute" : @(9 * 60), @"end_minute" : @(18 * 60)}];
	NSArray *theirs = @[@{@"start_minute" : @(16 * 60), @"end_minute" : @(1440 + 60)}];
	NSDictionary *info = @{@"local_opening_hours" : @{@"opening_hours" : mine},
			@"opening_hours" : @{@"time_zone_id" : @"Asia/Tokyo", @"opening_hours" : theirs},
			@"next_close_in" : @3600};
	// 2025-11-16 20:00 GMT is a Sunday in London and Monday 05:00 in Tokyo.
	NSDictionary *row = TGBusinessHoursRow(info, 1763323200, YES);
	XCTAssertEqualObjects(row[@"zoneTitle"], @"local time");
	XCTAssertEqualObjects(row[@"value"], @"Open · 16:00 – 00:00");
	XCTAssertTrue([row[@"week"] hasPrefix:@"Monday: 16:00 – 00:00\nTuesday: 00:00 – 01:00"], @"%@", row[@"week"]);
	row = TGBusinessHoursRow(info, 1763323200, NO);
	XCTAssertEqualObjects(row[@"zoneTitle"], @"my time");
	XCTAssertTrue([row[@"week"] hasPrefix:@"Monday: 09:00 – 18:00"], @"%@", row[@"week"]);
	NSDictionary *same = @{@"local_opening_hours" : @{@"opening_hours" : mine},
			@"opening_hours" : @{@"opening_hours" : mine}};
	XCTAssertNil(TGBusinessHoursRow(same, 1763323200, NO)[@"zoneTitle"]);
}

// A description stopped at its fourth line with no way to read the rest.
- (void)testCollapsedText_EndsInMoreAndNeverSplitsAnEmoji {
	BOOL (^ten)(NSString *) = ^BOOL(NSString *text){ return text.length <= 10; };
	XCTAssertNil(TGProfileCollapsedText(@"short", @"more", ten));
	XCTAssertEqualObjects(TGProfileCollapsedText(@"abcdefghijkl", @"more", ten), @"abcd… more");
	XCTAssertEqualObjects(TGProfileCollapsedText(@"abc😀defghijkl", @"more", ten), @"abc… more");
	NSDictionary *note = RowOfKind(TGProfileUserInfoRows(@{@"note" : @"x"}), @"note");
	XCTAssertEqualObjects(note[@"label"], @"notes · only visible to you");
}

- (void)testBot_ReportFootersAndManager {
	NSDictionary *plain = @{@"isBot" : @YES, @"botCanJoinGroups" : @YES, @"hasMainWebApp" : @YES};
	NSArray *rows = TGProfileUserInfoRows(plain);
	XCTAssertEqualObjects(Kinds(rows), (@[@"openApp", @"appFooter", @"botReport", @"addBotToChat", @"addBotInfo"]));
	XCTAssertTrue([TGProfileInfoRowModel(RowOfKind(rows, @"appFooter"))[TGRowLabelAbove] boolValue]);
	XCTAssertFalse([TGProfileInfoRowModel(RowOfKind(rows, @"openApp"))[TGRowLabelAbove] boolValue]);
	XCTAssertEqualObjects(RowOfKind(rows, @"appFooter")[@"value"],
			@"By launching this mini app, you agree to the Terms of Service for Mini Apps.");
	NSMutableDictionary *managed = [plain mutableCopy];
	managed[@"managerBotName"] = @"maker";
	managed[@"botCanBeEdited"] = @YES;
	rows = TGProfileUserInfoRows(managed);
	XCTAssertEqualObjects(RowOfKind(rows, @"inviteToBot")[@"value"], @"Invite to Bot");
	XCTAssertEqualObjects(RowOfKind(rows, @"botSettings")[@"value"], @"Bot Settings");
	XCTAssertNil(RowOfKind(TGProfileUserInfoRows(plain), @"botSettings"));
	XCTAssertNil(RowOfKind(rows, @"botReport"));
	XCTAssertEqualObjects(RowOfKind(rows, @"managedBy")[@"value"], @"Created and managed by @maker");
	XCTAssertTrue([RowOfKind(rows, @"appFooter")[@"value"] hasPrefix:@"By publishing"]);
}

/// "Bot Settings" opened a console for any bot, Help showed with no /help.
- (void)testBotMoreTitles_FollowTheCommands {
	XCTAssertEqualObjects(TGProfileBotMoreTitles(@[], NO), @[@"Privacy Policy"]);
	XCTAssertEqualObjects(TGProfileBotMoreTitles((@[@"start", @"help", @"settings"]), NO),
			(@[@"Privacy Policy", @"Help", @"Settings"]));
	XCTAssertEqualObjects(TGProfileBotMoreTitles((@[@"settings", @"privacy"]), NO),
			(@[@"Settings", @"Privacy Policy"]));
	XCTAssertEqualObjects(TGProfileBotMoreTitles((@[@"privacy"]), YES), @[@"Privacy Policy"]);
}

- (void)testBot_EmojiStatusSwitchStaysAfterItIsTurnedOff {
	XCTAssertNil(RowOfKind(TGProfileUserInfoRows((@{@"isBot" : @YES,
			@"botEmojiStatusAccess" : [NSNull null]})), @"emojiStatusAccess"));
	NSDictionary *row = RowOfKind(TGProfileUserInfoRows((@{@"isBot" : @YES,
			@"botEmojiStatusAccess" : @NO})), @"emojiStatusAccess");
	XCTAssertEqualObjects(row[@"section"], @"permissions");
	NSDictionary *model = TGProfileInfoRowModel(row);
	XCTAssertEqualObjects(model[TGRowKind], TGKindToggle);
	XCTAssertFalse([model[TGRowOn] boolValue]);
}

- (void)testReaction_ReplacesBlockWithDeleteAndReport {
	NSArray *rows = TGProfileUserInfoRows((@{@"fromReaction" : @YES, @"canDeleteReaction" : @YES}));
	XCTAssertEqualObjects(Kinds(rows), (@[@"addContact", @"deleteReaction", @"reportReaction"]));
	rows = TGProfileUserInfoRows((@{@"fromReaction" : @YES, @"isContact" : @YES}));
	XCTAssertEqualObjects(Kinds(rows), (@[@"reportReaction"]));
}

- (void)testCalls_SayWhatHappened {
	NSArray *rows = TGProfileCallDetails(@[
		@{@"missed" : @YES, @"outgoing" : @YES, @"date" : @1763323200, @"duration" : @9},
		@{@"missed" : @YES, @"outgoing" : @NO, @"date" : @1763323200},
		@{@"missed" : @NO, @"outgoing" : @NO, @"date" : @1763323200, @"duration" : @62}]);
	XCTAssertEqualObjects([rows valueForKey:@"label"], (@[@"Cancelled Call", @"Missed Call", @"Incoming Call"]));
	XCTAssertEqualObjects(rows[0][@"badge"], @"");
	XCTAssertEqualObjects(rows[2][@"badge"], @"1:02");
	NSArray *sections = TGProfileSectionsForFixture(@{@"details" : [rows arrayByAddingObject:
			@{@"kind" : @"phone", @"label" : @"Mobile", @"value" : @"+1"}]});
	XCTAssertEqual(sections.count, (NSUInteger)2);
	XCTAssertEqual([sections[0][@"rows"] count], (NSUInteger)3);
}

- (void)testChannelAdministrator_HasTheirOwnSection {
	NSDictionary *info = @{@"isChannel" : @YES, @"canManage" : @YES, @"canRestrict" : @YES,
			@"administratorCount" : @3, @"memberCount" : @120, @"requestCount" : @2, @"balance" : @"300 ★"};
	NSArray *rows = TGProfileGroupInfoRows(info);
	XCTAssertEqualObjects(Kinds(rows), (@[@"administrators", @"subscribers", @"joinRequests", @"botRevenue", @"settings"]));
	XCTAssertEqualObjects(RowOfKind(rows, @"joinRequests")[@"badge"], @"2");
	NSMutableDictionary *editor = [info mutableCopy];
	editor[@"canRestrict"] = @NO;
	XCTAssertEqualObjects(Kinds(TGProfileGroupInfoRows(editor)), (@[@"botRevenue", @"settings"]));
	XCTAssertEqual(TGProfileGroupInfoRows(@{@"isChannel" : @YES}).count, (NSUInteger)0);
}

// The list stopped at the first 50 people.
- (void)testMembers_BigGroupsMoveToATabAndAddMemberIsFirst {
	NSDictionary *one = @{@"id" : @5, @"name" : @"Ann"};
	NSDictionary *fixture = @{@"members" : @[one], @"memberCount" : @50,
			@"handlers" : @{@"addMember" : ^{}}};
	NSArray *sections = TGProfileSectionsForFixture(fixture);
	XCTAssertEqual(sections.count, (NSUInteger)1);
	XCTAssertEqualObjects(sections[0][@"rows"][0][TGRowTitle], @"Add Member");
	XCTAssertEqualObjects(sections[0][@"rows"][1][@"profileMember"], one);
	NSMutableDictionary *big = [fixture mutableCopy];
	big[@"memberCount"] = @51;
	XCTAssertEqual(TGProfileSectionsForFixture(big).count, (NSUInteger)0);
}

- (void)testStatusGiftName_OnlyForACollectible {
	NSDictionary *gift = @{@"emoji_status" : @{@"type" : @{
			@"@type" : @"emojiStatusTypeUpgradedGift", @"gift_name" : @"PlushPepe-1"}}};
	XCTAssertEqualObjects(TGProfileStatusGiftName(gift), @"PlushPepe-1");
	XCTAssertNil(TGProfileStatusGiftName(@{@"emoji_status" : @{@"type" : @{
			@"@type" : @"emojiStatusTypeCustomEmoji", @"custom_emoji_id" : @1}}}));
	XCTAssertNil(TGProfileStatusGiftName(@{@"emoji_status" : [NSNull null]}));
}

- (void)testProfileController_BareInitInitializesMediaCaches {
	NSString *vcSrc = [NSString stringWithContentsOfFile:
			@"/Users/dmytrom/Documents/GitHub/iTgLegacy/src/Features/Profile/TGProfileViewController.m"
			encoding:NSUTF8StringEncoding error:nil];
	XCTAssertNotNil(vcSrc);
	XCTAssertTrue([vcSrc containsString:@"- (instancetype)init {"]);
	XCTAssertTrue([vcSrc containsString:@"initWithChatId:0 userId:0 title:nil"]);
}

@end
