// TGSettingsProfileGroupRowsTests.m - the row models behind storage, device,
// profile, group and story screens.
//
// Data and Storage, Storage, This Device, Your Color, the story sheet, the
// profile card and group settings all described their rows inside a data
// source method, where a host test could not see them. The pure builders are
// pinned here: value order, the official size shape, the raw-text flags that
// keep an account's bio untranslated, and the member rows that became
// TGPeerRow.
#import "TGTestRunner.h"
#import "TGRows.h"
#import "TGSettingsFormatting.h"
#import "TGProfileLogic.h"
#import "TGGroupLogic.h"
#import "TGStoryText.h"
#import "TGBadge.h"

@interface TGSettingsProfileGroupRowsTests : XCTestCase @end

@implementation TGSettingsProfileGroupRowsTests

- (void)tearDown {
	TGSetTelegramLanguageLookup(nil);
	TGSetAppLanguage(nil);
}

- (void)testAutoDownloadValueUsesTheOfficialShortShape {
	TGSetTelegramLanguageLookup(nil);
	long long mb = 1024LL * 1024;
	// Official prints whole MB from 10 MB up and one decimal below it; the
	// value column beside "Using Wi-Fi" cut "121,5 МБ" to "121,…".
	XCTAssertEqualObjects(
			TGSettingsAutoDownloadBytesForLanguage(121 * mb + mb / 2, @"en"),
			@"121 MB");
	XCTAssertEqualObjects(
			TGSettingsAutoDownloadBytesForLanguage(121 * mb, @"en"), @"121 MB");
	XCTAssertEqualObjects(
			TGSettingsAutoDownloadBytesForLanguage(mb + mb / 2, @"en"),
			@"1.5 MB");
	XCTAssertEqualObjects(
			TGSettingsAutoDownloadBytesForLanguage(mb + mb / 2, @"ru"),
			@"1,5 MB");
	XCTAssertEqualObjects(
			TGSettingsAutoDownloadBytesForLanguage(500 * 1024, @"en"),
			@"500 KB");

	TGSetTelegramLanguageLookup(@{@"MB" : @"МБ"});
	XCTAssertEqualObjects(
			TGSettingsAutoDownloadBytesForLanguage(mb + mb / 2, @"ru"),
			@"1,5 МБ");
}

- (void)testPowerSavingHeightIsMeasuredFromBothLines {
	CGFloat oneLine = TGRowsToggleInfoHeight(TGMetricLineRow, TGMetricLineCaption);
	CGFloat threeLines = TGRowsToggleInfoHeight(TGMetricLineRow,
			TGMetricLineCaption * 3);
	XCTAssertGreaterThanOrEqual(oneLine, TGMetricActionTile);
	XCTAssertGreaterThan(threeLines, oneLine + TGMetricLineCaption);
	// One title and one detail line with the two paddings and the gap.
	CGFloat expected = TGMetricPad + TGMetricLineRow + TGMetricPadTiny +
			TGMetricLineCaption + TGMetricPad;
	XCTAssertLessThan(fabs(oneLine - expected), 0.51);
}

- (void)testStorageCategoryRowsKeepShareSizeAndCheck {
	NSArray *categories = @[
		@{@"name" : @"Photos", @"bytes" : @(1024 * 1024),
		  @"kinds" : @[@"photo"]},
		@{@"name" : @"Videos", @"bytes" : @(2 * 1024 * 1024),
		  @"kinds" : @[@"video", @"animation"]},
	];
	NSArray *rows = TGSettingsStorageCategoryRowModels(categories,
			3 * 1024 * 1024, [NSSet setWithObject:@"photo"]);
	XCTAssertEqual(rows.count, (NSUInteger)2);
	XCTAssertEqualObjects(rows[0][TGRowTitle], @"Photos  33.3%");
	XCTAssertTrue([rows[0][TGRowChecked] boolValue]);
	XCTAssertFalse([rows[1][TGRowChecked] boolValue]);
	XCTAssertEqualObjects(rows[0][@"storageKinds"], (@[@"photo"]));
	XCTAssertTrue([rows[1][TGRowDetail] hasSuffix:@"MB"]);
}

- (void)testProfileInfoRowKeepsTheLabelAndMarksAccountTextRaw {
	NSDictionary *phone = TGProfileInfoRowModel(@{
		@"kind" : @"phone", @"label" : @"Mobile", @"value" : @"+1 555",
	});
	XCTAssertEqualObjects(phone[TGRowTitle], @"Mobile");
	XCTAssertEqualObjects(phone[TGRowDetail], @"+1 555");
	XCTAssertTrue([phone[TGRowSubtitle] boolValue]);
	XCTAssertTrue([phone[TGRowRawDetail] boolValue]);
	XCTAssertNil(phone[TGRowRawTitle]);

	NSDictionary *bio = TGProfileInfoRowModel(@{
		@"kind" : @"bio", @"label" : @"", @"value" : @"Am a teapot",
	});
	XCTAssertEqualObjects(bio[TGRowTitle], @"Am a teapot");
	XCTAssertNil(bio[TGRowDetail]);
	XCTAssertTrue([bio[TGRowRawTitle] boolValue]);

	NSDictionary *settings = TGProfileInfoRowModel(@{
		@"kind" : @"settings", @"label" : @"Group Settings", @"value" : @"",
	});
	XCTAssertTrue([settings[TGRowOpens] boolValue]);
}

- (void)testProfileMemberRowIsAPeerRowWithItsRoleBadge {
	NSDictionary *admin = TGProfileMemberRowModel(@{
		@"id" : @(42), @"name" : @"Alice", @"status" : @"admin",
		@"tag" : @"", @"tagRole" : @"",
	}, 0);
	XCTAssertEqualObjects(admin[TGRowPeerId], @(42));
	XCTAssertEqualObjects(admin[TGRowTitle], @"Alice");
	XCTAssertEqualObjects(admin[TGRowBadge], @"Admin");
	XCTAssertEqualObjects(admin[TGRowBadgeVariant], @(TGBadgeVariantSuccess));
	XCTAssertTrue([admin[TGRowBadgeInline] boolValue]);
	XCTAssertEqualObjects(admin[TGRowAccessory], TGRowAccessoryDisclosure);
	XCTAssertTrue([admin[TGRowAvatarUser] boolValue]);

	NSDictionary *owner = TGProfileMemberRowModel(@{
		@"id" : @(7), @"name" : @"Bob", @"status" : @"owner", @"tag" : @"Boss",
	}, 9001);
	XCTAssertEqualObjects(owner[TGRowBadge], @"Boss");
	XCTAssertEqualObjects(owner[TGRowBadgeVariant], @(TGBadgeVariantOwner));

	// A plain member carries the tag the group gave them, and nothing without.
	NSDictionary *tagged = TGProfileMemberRowModel(@{
		@"id" : @(8), @"name" : @"Eve", @"status" : @"member", @"tag" : @"Baker",
	}, 0);
	XCTAssertEqualObjects(tagged[TGRowBadge], @"Baker");
	XCTAssertEqualObjects(tagged[TGRowBadgeVariant], @(TGBadgeVariantMuted));
	XCTAssertNil(TGProfileMemberRowModel(@{
		@"id" : @(9), @"name" : @"Kim", @"status" : @"member", @"tag" : @"",
	}, 0)[TGRowBadge]);
	XCTAssertEqualObjects(owner[TGRowStatusEmojiId], @(9001));
}

- (void)testGroupInfoRowOpensAndDestructiveStayDistinct {
	NSDictionary *info = TGGroupInfoRowModel(@"Members", @"1 234", YES, NO, NO);
	XCTAssertEqualObjects(info[TGRowKind], TGKindDisclosure);
	XCTAssertEqualObjects(info[TGRowTitle], @"Members");
	XCTAssertEqualObjects(info[TGRowDetail], @"1 234");
	XCTAssertTrue([info[TGRowOpens] boolValue]);
	XCTAssertTrue([info[TGRowRawDetail] boolValue]);

	NSDictionary *leave = TGGroupInfoRowModel(@"Leave Group", nil, YES, YES, NO);
	XCTAssertEqualObjects(leave[TGRowKind], TGKindDestructive);

	NSDictionary *disabled = TGGroupInfoRowModel(@"Slow Mode", @"No right",
			NO, NO, YES);
	XCTAssertEqualObjects(disabled[TGRowEnabled], @NO);
	XCTAssertFalse([disabled[TGRowOpens] boolValue]);
}

- (void)testGroupMemberRowCarriesTheFaceAndTheDisclosure {
	NSDictionary *member = @{
		@"id" : @(55), @"name" : @"Carol", @"status" : @"member",
	};
	NSDictionary *row = TGGroupMemberRowModel(member, 0);
	XCTAssertEqualObjects(row[TGRowKind], TGKindPeerRow);
	XCTAssertEqualObjects(row[TGRowPeerId], @(55));
	XCTAssertEqualObjects(row[TGRowAccessory], TGRowAccessoryDisclosure);
	XCTAssertNil(row[TGRowBadge]);
}

- (void)testStorySheetRowsKeepTheOfficialOrder {
	NSDictionary *story = @{
		@"date" : @(1700000000), @"viewers" : @(12), @"forwards" : @(3),
		@"reactions" : @(4), @"privacy" : @"everyone",
		@"isPostedToChatPage" : @YES,
	};
	NSArray *info = TGStoryInfoRowsModel(story);
	XCTAssertEqual(info.count, (NSUInteger)10);
	XCTAssertEqualObjects(info[0][TGRowTitle], @"Posted Stories");
	XCTAssertEqualObjects(info[1][TGRowTitle], @"Views");
	XCTAssertEqualObjects(info[1][TGRowDetail], @"12");
	XCTAssertEqualObjects(info[5][TGRowTitle], @"Chat");
	XCTAssertEqualObjects(info[5][TGRowDetail], @"Yes");
	XCTAssertEqualObjects(info[6][TGRowTitle], @"Interactions");
	XCTAssertEqualObjects(info[9][TGRowTitle], @"Report Story");

	XCTAssertTrue([info[0][TGRowSubtitle] boolValue]);
	XCTAssertEqualObjects(info[0][TGRowDetailLines], @4);
}

- (void)testCentredDestructiveRowCarriesTheFlagAndTheTap {
	__block BOOL tapped = NO;
	NSDictionary *row = TGCentredDestructiveRow(@"Log out", ^{ tapped = YES; });
	XCTAssertEqualObjects(row[TGRowKind], TGKindDestructive);
	XCTAssertTrue([row[TGRowCentred] boolValue]);
	((void (^)(void))row[TGRowTap])();
	XCTAssertTrue(tapped);
}

- (void)testSegmentWidthFitsTheWholeTranslatedWord {
	UIFont *font = TGFontCaption();
	CGFloat measured = ceilf([@"Пропущ." sizeWithFont:font].width);
	CGFloat width = TGSettingsSegmentWidth(@"Пропущ.", font, TGMetricPadSmall);
	XCTAssertGreaterThanOrEqual(width, measured + TGDoubled(TGMetricPadSmall) - 0.01);
	// Two segments at the measured width and the old half-screen split would
	// have clipped the word; the full widths still leave the bar room.
	CGFloat all = TGSettingsSegmentWidth(@"Все", font, TGMetricPadSmall);
	XCTAssertLessThan(all + width, TGMetricScreenWidth - TGMetricPadLarge);
}

- (void)testDeviceCapabilityRowPutsOnInTheDetail {
	NSDictionary *available = TGDeviceCapabilityRowModel(@"Video Calls",
			YES, @"Requires iOS 8");
	XCTAssertEqualObjects(available[TGRowTitle], @"Video Calls");
	XCTAssertEqualObjects(available[TGRowDetail], @"On");
	NSDictionary *missing = TGDeviceCapabilityRowModel(@"Video Calls",
			NO, @"Requires iOS 8");
	XCTAssertEqualObjects(missing[TGRowDetail], @"Requires iOS 8");
}

/// The description wrapped to three lines in a row measured for two: the
/// width forgot the group's inset and the wider switch before iOS 7.
- (void)testToggleInfoTextWidth_LegacyChromeIsNarrowerThanModern {
	CGFloat modern = TGRowsToggleInfoTextWidth(320, YES, NO, YES);
	CGFloat legacy = TGRowsToggleInfoTextWidth(320, YES, YES, YES);
	XCTAssertEqual(modern - legacy,
			2 * TGMetricGroupedInsetLegacy + TGMetricSwitchWLegacy - TGMetricSwitchW);
	// On the iPod touch 4 the labels have 147 pt between the icon and the
	// switch; the measured width must fit inside that.
	XCTAssertTrue(legacy <= 147);
	XCTAssertTrue(TGRowsToggleInfoTextWidth(320, YES, YES, NO) > legacy,
			@"a row without an icon has more room");
	XCTAssertEqual(TGRowsToggleInfoTextWidth(10, YES, YES, YES), TGMetricRow,
			@"never below one row's worth");
}

// Official's edit page for a private supergroup's owner, in its order.
- (void)testGroupEdit_OwnerOfPrivateSupergroupInOfficialOrder {
	NSArray *s = TGGroupEditSections(@{@"owner": @YES, @"requests": @2});
	XCTAssertEqualObjects(s[0][@"rows"], (@[@"groupType", @"history"]));
	XCTAssertEqualObjects(s[1][@"rows"], (@[@"inviteLinks", @"reactions", @"welcome", @"appearance", @"topics"]));
	XCTAssertEqualObjects(s[1][@"footer"], @"PeerInfo.OptionTopicsText");
	XCTAssertEqualObjects(s[2][@"rows"], (@[@"members", @"permissions", @"administrators", @"requests",
			@"removed", @"recentActions"]));
	XCTAssertEqualObjects(s[3][@"rows"], (@[@"community"]));
	XCTAssertEqualObjects(s[4][@"rows"], (@[@"deleteGroup"]));
}

// A public or linked group has no Chat History row and no invite links for
// its owner; an admin without rights sees only the people section.
- (void)testGroupEdit_PublicLinkedAndPlainAdmin {
	NSArray *s = TGGroupEditSections(@{@"owner": @YES, @"isPublic": @YES, @"linked": @YES});
	XCTAssertEqualObjects(s[0][@"rows"], (@[@"groupType"]));
	XCTAssertEqualObjects(s[1][@"rows"], (@[@"linkedChannel", @"reactions", @"welcome", @"appearance", @"topics"]));
	NSArray *admin = TGGroupEditSections(@{@"manager": @YES});
	XCTAssertEqualObjects(admin[0][@"rows"], (@[@"members", @"permissions", @"administrators", @"removed",
			@"recentActions"]));
	XCTAssertEqualObjects([admin lastObject][@"rows"], (@[@"leaveGroup"]));
	NSArray *member = TGGroupEditSections(@{});
	XCTAssertEqualObjects(member[0][@"rows"], (@[@"members"]));
}

- (void)testGroupEdit_BasicGroupOwner {
	NSArray *s = TGGroupEditSections(@{@"basic": @YES, @"owner": @YES});
	XCTAssertEqualObjects(s[0][@"rows"], (@[@"groupType", @"inviteLinks", @"history", @"topics"]));
	XCTAssertEqualObjects(s[1][@"rows"], (@[@"reactions", @"welcome", @"permissions", @"administrators"]));
}

- (void)testGroupPermissions_OfficialListAndCount {
	NSArray *specs = TGGroupPermissionSpecs(NO);
	XCTAssertEqual(specs.count, (NSUInteger)15);
	XCTAssertEqualObjects(specs[0][0], @"can_send_basic_messages");
	XCTAssertEqualObjects([specs lastObject][0], @"can_change_info");
	XCTAssertEqual(TGGroupPermissionSpecs(YES).count, (NSUInteger)16);
	XCTAssertEqualObjects(TGGroupPermissionCountLabel(@{@"can_send_basic_messages": @YES,
			@"can_send_photos": @YES, @"can_invite_users": @YES}, NO), @"3/15");
	XCTAssertNil(TGGroupPermissionCountLabel(nil, NO));
}

- (void)testGroupAdminRights_OfficialOrder {
	NSArray *specs = TGGroupAdminRightSpecs(NO);
	XCTAssertEqualObjects(specs[0][0], @"can_change_info");
	XCTAssertEqualObjects(specs[3][1], @"Invite Users via Link");
	XCTAssertEqualObjects([specs lastObject][0], @"can_promote_members");
	XCTAssertEqual(TGGroupAdminRightSpecs(YES).count, specs.count + 1);
	NSMutableArray *group = [NSMutableArray array], *channel = [NSMutableArray array];
	for (NSArray *spec in specs)
		[group addObject:spec[0]];
	for (NSArray *spec in TGChannelAdminRightSpecs())
		[channel addObject:spec[0]];
	XCTAssertTrue([group containsObject:@"can_post_stories"]);
	for (NSString *right in @[@"can_edit_stories", @"can_restrict_members", @"can_manage_direct_messages"])
		XCTAssertTrue([channel containsObject:right]);
}

- (void)testGroupLabels_ReactionsSlowModeDuration {
	XCTAssertEqualObjects(TGGroupReactionsLabel(@{@"@type": @"chatAvailableReactionsAll"}), @"All Reactions");
	XCTAssertEqualObjects(TGGroupReactionsLabel(@{@"@type": @"chatAvailableReactionsSome", @"reactions": @[]}), @"Disabled");
	XCTAssertEqualObjects(TGGroupReactionsLabel(@{@"@type": @"chatAvailableReactionsSome",
			@"reactions": @[@{}, @{}]}), @"2");
	XCTAssertEqualObjects(TGSlowModeLabel(0), @"Off");
	XCTAssertEqualObjects(TGSlowModeLabel(30), @"30s");
	XCTAssertEqualObjects(TGSlowModeLabel(900), @"15m");
	XCTAssertEqualObjects(TGSlowModeLabel(3600), @"1h");
	XCTAssertEqualObjects(TGRestrictDurationLabel(0), @"Forever");
	XCTAssertEqualObjects(TGRestrictDurationLabel(604800), @"1 week");
}

/// An admin's editor starts from what Telegram holds; a new admin from
/// official's preset, which never grants anonymity or adding admins.
- (void)testGroupAdminRights_StartFromHeldElsePreset {
	NSDictionary *held = @{@"can_change_info": @NO, @"can_pin_messages": @YES};
	XCTAssertEqualObjects(TGGroupAdminRightsStart(held, NO), held);
	NSDictionary *fresh = TGGroupAdminRightsStart(nil, NO);
	XCTAssertEqualObjects(fresh[@"can_delete_messages"], @YES);
	XCTAssertEqualObjects(fresh[@"can_promote_members"], @NO);
	XCTAssertEqualObjects(fresh[@"is_anonymous"], @NO);
	XCTAssertEqualObjects(fresh[@"can_post_messages"], @NO);
	XCTAssertEqualObjects(TGGroupAdminRightsStart(@{}, YES)[@"can_post_messages"], @YES);
}

- (void)testInviteLinkSubtitle_JoinedLimitAndState {
	XCTAssertEqualObjects(TGInviteLinkSubtitle(@{}, 1000), @"no one joined yet");
	XCTAssertEqualObjects(TGInviteLinkSubtitle(@{@"memberLimit": @20}, 1000), @"20 can join");
	XCTAssertEqualObjects(TGInviteLinkSubtitle(@{@"members": @7, @"revoked": @YES}, 1000), @"7 people joined • revoked");
	XCTAssertEqualObjects(TGInviteLinkSubtitle(@{@"members": @1, @"expireDate": @900}, 1000), @"1 people joined • expired");
	XCTAssertEqualObjects(TGInviteLinkSubtitle(@{@"members": @2, @"expireDate": @(1000 + 2 * 86400 + 5)}, 1000),
			@"2 people joined • expires in 2 days");
}

- (void)testEventLogFilters_OfficialKindsAndFlags {
	NSArray *specs = TGEventLogFilterSpecs(NO);
	XCTAssertEqual(specs.count, 10u);
	XCTAssertEqualObjects(specs[0][1], @"New Restrictions");
	XCTAssertEqualObjects(specs[3][1], @"Members Left the Group");
	XCTAssertEqualObjects(TGEventLogFilterSpecs(YES)[2][1], @"New Subscribers");
	XCTAssertNil(TGEventLogFilters([NSSet set], NO));
	NSDictionary *f = TGEventLogFilters([NSSet setWithObject:@"New Members"], NO);
	XCTAssertEqualObjects(f[@"member_joins"], @NO);
	XCTAssertEqualObjects(f[@"member_invites"], @NO);
	XCTAssertEqualObjects(f[@"message_pins"], @YES);
	XCTAssertEqual(f.count, 15u);
}

- (void)testAffiliateSetup_ChoicesOnlyGrow {
	NSArray *fresh = TGAffiliateCommissionChoices(0);
	XCTAssertEqualObjects(fresh.firstObject, @10);
	XCTAssertEqualObjects(fresh.lastObject, @900);
	NSArray *running = TGAffiliateCommissionChoices(120);
	XCTAssertEqualObjects(running.firstObject, @120);
	XCTAssertEqualObjects(running[1], @150);
	XCTAssertEqualObjects(TGAffiliateDurationChoices(0, NO), (@[@1, @3, @6, @12, @24, @36, @0]));
	XCTAssertEqualObjects(TGAffiliateDurationChoices(6, YES), (@[@6, @12, @24, @36, @0]));
	XCTAssertEqualObjects(TGAffiliateDurationChoices(0, YES), (@[@0]));
	XCTAssertEqualObjects(TGAffiliateDurationText(0), @"Lifetime");
	XCTAssertEqualObjects(TGAffiliateDurationText(24), @"2 years");
	XCTAssertEqualObjects(TGAffiliateDurationText(3), @"3 months");
}

- (void)testGroupCounts_AdminCountAndCommunityRights {
	XCTAssertEqual(TGGroupAdminCount(@{@"administrator_count": @7}, 3), 7);
	XCTAssertEqual(TGGroupAdminCount(@{}, 3), 3);
	XCTAssertTrue(TGCommunityCanAddChat(@{@"status": @"Owner"}));
	XCTAssertFalse(TGCommunityCanAddChat(@{@"status": @"Administrator"}));
	XCTAssertTrue(TGCommunityCanAddChat(@{@"status": @"Administrator", @"canEditChatList": @YES}));
	XCTAssertFalse(TGCommunityCanAddChat(@{@"status": @"Member", @"canEditChatList": @YES}));
}

@end
