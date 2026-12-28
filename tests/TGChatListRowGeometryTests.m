//
// TGChatListRowGeometryTests.m - the trailing edge of a chat row.
//
// A pinned chat with unread messages used to lose one of its two marks: the
// cell put the count where the pin went and hid the pin when a count existed.
// The official row keeps both, so this pins the arithmetic before TGChatCell
// draws it. UIKit cannot answer the cell's own frames on this host; the pure
// helper can.
//
#import "TGTestRunner.h"
#import "TGChatListRowGeometry.h"
#import "TGOptions.h"
#import "TGStyle.h"
#include <math.h>

@interface TGChatListRowGeometryTests : XCTestCase
@end

@implementation TGChatListRowGeometryTests

static const CGFloat kRight = 320.0f;
static const CGFloat kTop = 42.0f;
static const CGFloat kBadgeW = 30.0f;
static const CGFloat kBadgeH = 18.0f;
static const CGFloat kPin = 16.0f;
static const CGFloat kGap = 8.0f;

/// A cached avatar answered at once and its reload drew the row again, so
/// the list reloaded about 12 times a second. Only a miss may ask.
- (void)testCachedAvatarIsNotAskedForAgain {
	XCTAssertFalse(TGChatListNeedsAvatarLoad(NO, 42, YES),
			@"a cached avatar must not start a load (reload loop)");
	XCTAssertTrue(TGChatListNeedsAvatarLoad(NO, 42, NO));
	XCTAssertFalse(TGChatListNeedsAvatarLoad(YES, 42, NO), @"Saved Messages draws its own");
	XCTAssertFalse(TGChatListNeedsAvatarLoad(NO, 0, NO));
}

/// The open chat lost its highlight after any reloadData: the row has to be
/// found again from the split's active chat, behind the header rows.
- (void)testActiveRowFollowsHeaderRowsAndSavedMessages {
	NSArray *chats = @[@{@"id" : @10}, @{@"id" : @20}, @{@"id" : @30}];
	NSArray *header = @[@"archive", @"saved"];
	XCTAssertEqual(TGChatListActiveRow(20, 99, header, chats), (NSInteger)3);
	XCTAssertEqual(TGChatListActiveRow(99, 99, header, chats), (NSInteger)1,
			@"Saved Messages is its own header row");
	XCTAssertEqual(TGChatListActiveRow(10, 99, @[], chats), (NSInteger)0);
	XCTAssertEqual(TGChatListActiveRow(0, 99, header, chats), (NSInteger)NSNotFound);
	XCTAssertEqual(TGChatListActiveRow(77, 99, header, chats), (NSInteger)NSNotFound);
}

/// Official splitMasterWidth: 320 in portrait, a third of 1024 in landscape.
- (void)testPadMasterWidthMatchesOfficialSplit {
	XCTAssertTrue(fabs(TGMetricPadMasterWidthForWidth(768) - 320) < 0.01);
	XCTAssertTrue(fabs(TGMetricPadMasterWidthForWidth(1024) - 341) < 0.01);
	XCTAssertTrue(fabs(TGMetricPadMasterWidthForWidth(1366) - 455) < 0.01);
	XCTAssertTrue(fabs(TGMetricPadMasterWidthForWidth(320) - 320) < 0.01,
			@"the first layout at phone size must not halve the list");
	XCTAssertTrue(fabs(TGMetricPadMasterWidthForWidth(640) - 320) < 0.01);
}

/// The park was a constant zero, so the search field and the archive row
/// were on screen at every launch. It has to clear both.
- (void)testParkHidesSearchAndArchiveRow {
	XCTAssertTrue(fabs((TGChatListParkOffset(44, @[@"archive", @"saved"], 72)) - 116) < 0.01);
	XCTAssertTrue(fabs((TGChatListParkOffset(44, @[@"saved"], 72)) - 44) < 0.01,
			@"no archive: only the search field is parked");
	XCTAssertTrue(fabs((TGChatListParkOffset(44, @[], 72)) - 44) < 0.01);
	XCTAssertGreaterThan(TGChatListParkOffset(44, @[@"archive"], 72), 0,
			@"a zero park hides nothing");
}

/// A short list (an iPad, a new account) could not scroll, so the park was
/// skipped. The inset has to make exactly enough room to reach it.
- (void)testShortListGetsRoomToPark {
	CGFloat inset = TGChatListParkBottomInset(400, 1024, 116);
	XCTAssertTrue(fabs((400 + inset - 1024) - 116) < 0.01,
			@"max offset must reach the park");
	XCTAssertTrue(fabs((TGChatListParkBottomInset(3000, 1024, 116)) - 0) < 0.01,
			@"a long list needs no inset");
	XCTAssertTrue(fabs((TGChatListParkBottomInset(400, 1024, 0)) - 0) < 0.01);
}

/// The launch snapshot keeps the preview's custom emoji, so the first paint
/// can show pictures already on disk instead of the fallback characters.
- (void)testSnapshotKeepsPreviewCustomEmojiAsNumbers {
	NSArray *kept = TGSnapshotCustomEmoji(@[
		@{@"offset" : @0, @"length" : @2, @"customEmojiId" : @"5206607081334906820"},
		@[@2, @2, @5206607081334906820LL],
		@{@"offset" : @4, @"length" : @2},
		@"junk",
	]);
	XCTAssertEqual(kept.count, (NSUInteger)2);
	XCTAssertEqualObjects(kept[0][@"customEmojiId"], @5206607081334906820LL);
	XCTAssertEqualObjects(kept[1][@"offset"], @2);
	XCTAssertNil(TGSnapshotCustomEmoji(@"not an array"));
	XCTAssertTrue([NSPropertyListSerialization propertyList:kept
			isValidForFormat:NSPropertyListXMLFormat_v1_0]);
}

- (void)testPinnedUnreadRowKeepsBothMarksAndTheyDoNotOverlap {
	CGRect badge = CGRectZero, pin = CGRectZero;
	CGFloat previewRight = 0;
	TGChatListRowAccessories(kRight, kTop, YES, kBadgeW, kBadgeH,
			YES, kPin, kGap, &badge, &pin, &previewRight);

	XCTAssertTrue(fabs(CGRectGetMaxX(badge) - kRight) < 0.01,
			@"the unread count keeps the corner");
	XCTAssertTrue(fabs(CGRectGetMidY(pin) - CGRectGetMidY(badge)) < 0.01,
			@"the pin sits on the same line as the count");
	XCTAssertLessThanOrEqual(CGRectGetMaxX(pin), CGRectGetMinX(badge),
			@"the pin must be beside the count, not under it");
	XCTAssertLessThanOrEqual(previewRight, CGRectGetMinX(pin),
			@"the preview must stop before the first mark");
}

- (void)testPinnedRowWithoutUnreadPutsThePinAtTheEdge {
	CGRect badge = CGRectZero, pin = CGRectZero;
	CGFloat previewRight = 0;
	TGChatListRowAccessories(kRight, kTop, NO, 0, kBadgeH,
			YES, kPin, kGap, &badge, &pin, &previewRight);

	XCTAssertTrue(CGRectIsEmpty(badge), @"no count, no badge");
	XCTAssertTrue(fabs(CGRectGetMaxX(pin) - kRight) < 0.01);
	XCTAssertLessThanOrEqual(previewRight, CGRectGetMinX(pin));
}

- (void)testUnreadRowWithoutPinPutsTheBadgeAtTheEdge {
	CGRect badge = CGRectZero, pin = CGRectZero;
	CGFloat previewRight = 0;
	TGChatListRowAccessories(kRight, kTop, YES, kBadgeW, kBadgeH,
			NO, kPin, kGap, &badge, &pin, &previewRight);

	XCTAssertTrue(fabs(CGRectGetMaxX(badge) - kRight) < 0.01);
	XCTAssertTrue(CGRectIsEmpty(pin), @"no pin, no pin frame");
	XCTAssertTrue(fabs(previewRight - (CGRectGetMinX(badge) - kGap)) < 0.01);
}

- (void)testPlainRowUsesTheWholeLine {
	CGRect badge = CGRectZero, pin = CGRectZero;
	CGFloat previewRight = 0;
	TGChatListRowAccessories(kRight, kTop, NO, 0, kBadgeH,
			NO, kPin, kGap, &badge, &pin, &previewRight);

	XCTAssertTrue(CGRectIsEmpty(badge));
	XCTAssertTrue(CGRectIsEmpty(pin));
	XCTAssertTrue(fabs(previewRight - kRight) < 0.01,
			@"an unpinned, read row must not reserve room for either mark");
}

- (void)testZeroFlagsTolerateNilOutPointers {
	XCTAssertNoThrow(TGChatListRowAccessories(kRight, kTop, NO, 0, kBadgeH,
			NO, kPin, kGap, NULL, NULL, NULL),
			@"callers that only want the preview edge must not need three locals");
}

- (void)testArchiveSubtitleIsSingularForOneChat {
	XCTAssertEqualObjects(TGChatListArchiveSubtitle(1), @"1 chat");
	XCTAssertEqualObjects(TGChatListArchiveSubtitle(2), @"2 chats");
	XCTAssertEqualObjects(TGChatListArchiveSubtitle(0), @"0 chats");
}

// Official ChatListItem draws the archive row's second line as the archived
// chats' titles joined by ", ", not a count; a count stays only when no
// chat has a title yet.
- (void)testArchiveText_ListsArchivedTitles {
	NSArray *archived = @[ @{ @"title" : @"Alice", @"unread" : @2 },
						   @{ @"title" : @"" },
						   @{ @"title" : @"Book club", @"isMuted" : @YES } ];
	XCTAssertEqualObjects(TGChatListArchiveText(archived), @"Alice, Book club");
	XCTAssertEqualObjects(TGChatListArchiveText(@[ @{ @"id" : @1 } ]), @"1 chat");
	XCTAssertEqualObjects(TGChatListArchiveText(nil), @"0 chats");
}

// The archive badge counts unread chats, not messages, as official's group
// reference; marked-unread chats count too.
- (void)testArchiveUnread_CountsChatsNotMessages {
	NSArray *archived = @[ @{ @"unread" : @40 }, @{ @"unread" : @0 },
						   @{ @"markedUnread" : @YES }, @{ @"unread" : @1 } ];
	XCTAssertEqual(TGChatListArchiveUnread(archived), (NSUInteger)3);
	XCTAssertEqual(TGChatListArchiveUnread(@[]), (NSUInteger)0);
}

// The Saved Messages row above the list shows that chat's own last message,
// as every other row does, once the chat is among the loaded ones.
- (void)testSavedChat_FindsTheChatById {
	NSArray *chats = @[ @{ @"id" : @5 }, @{ @"id" : @7, @"text" : @"note" } ];
	XCTAssertEqualObjects(TGChatListSavedChat(chats, 7)[@"text"], @"note");
	XCTAssertNil(TGChatListSavedChat(chats, 9));
	XCTAssertNil(TGChatListSavedChat(chats, 0));
}

- (void)testAvatarWindow_CoversTheScreenAndNotTheWholeList {
	NSRange top = TGAvatarWindow(0, 14, 176);
	XCTAssertEqual(top.location, (NSUInteger)0);
	XCTAssertEqual(top.length, (NSUInteger)14);
	NSRange middle = TGAvatarWindow(50, 14, 176);
	XCTAssertEqual(middle.location, (NSUInteger)49);
	XCTAssertEqual(middle.length, (NSUInteger)14);
}

- (void)testAvatarWindow_StopsAtTheEndOfTheList {
	NSRange end = TGAvatarWindow(170, 14, 176);
	XCTAssertEqual(end.location, (NSUInteger)169);
	XCTAssertEqual(end.length, (NSUInteger)7);
	NSRange past = TGAvatarWindow(500, 14, 176);
	XCTAssertEqual(past.length, (NSUInteger)0);
	XCTAssertEqual(TGAvatarWindow(0, 14, 0).length, (NSUInteger)0);
}

// Official ChatListNoticeItem: the password notice first and without a
// close button, the Premium one closable and opening TDLib's page.
- (void)testNotice_FromSuggestedActions {
	XCTAssertNil(TGChatListNotice(@[]));
	NSDictionary *premium = @{ @"action" : @{ @"@type" : @"suggestedActionExtendPremium",
			@"manage_premium_subscription_url" : @"https://t.me/premium" } };
	NSDictionary *password = @{ @"action" : @{ @"@type" : @"suggestedActionSetPassword", @"authorization_delay" : @7 } };
	NSDictionary *notice = TGChatListNotice(@[premium]);
	XCTAssertEqualObjects(notice[@"kind"], @"premiumGrace");
	XCTAssertEqualObjects(notice[@"url"], @"https://t.me/premium");
	XCTAssertTrue([notice[@"closable"] boolValue]);
	notice = TGChatListNotice(@[premium, password]);
	XCTAssertEqualObjects(notice[@"kind"], @"setupPassword");
	XCTAssertFalse([notice[@"closable"] boolValue]);
	XCTAssertEqualObjects(notice[@"title"], @"Protect Your Account");
	NSDictionary *birthday = @{ @"action" : @{ @"@type" : @"suggestedActionSetBirthdate" } };
	NSDictionary *photo = @{ @"action" : @{ @"@type" : @"suggestedActionSetProfilePhoto" } };
	XCTAssertEqualObjects(TGChatListNotice(@[photo, birthday])[@"kind"], @"setupBirthday");
	XCTAssertEqualObjects(TGChatListNotice(@[photo])[@"kind"], @"setupPhoto");
	XCTAssertEqualObjects(TGChatListNotice(@[photo, birthday, premium])[@"kind"], @"premiumGrace");
	NSDictionary *stars = @{ @"action" : @{ @"@type" : @"suggestedActionExtendStarSubscriptions" },
			@"missingStars" : @250, @"subscription" : @"Cats" };
	notice = TGChatListNotice(@[birthday, stars]);
	XCTAssertEqualObjects(notice[@"kind"], @"starsNeeded");
	XCTAssertTrue([notice[@"title"] hasSuffix:@"250 Stars needed for Cats"]);
	NSDictionary *custom = @{ @"action" : @{ @"@type" : @"suggestedActionCustom", @"title" : @{ @"text" : @"Hi" },
			@"description" : @{ @"text" : @"There" }, @"url" : @"https://t.me/x" } };
	XCTAssertEqualObjects(TGChatListNotice(@[birthday, custom])[@"text"], @"There");
	NSDictionary *auction = @{ @"startDate" : @1, @"endDate" : @4102444800, @"giftsPerRound" : @5, @"bid" : @10, @"bids" : @[] };
	XCTAssertEqualObjects(TGChatListNotice(@[birthday, @{ @"auctions" : @[auction] }])[@"text"], @"You're winning (1st place).");
	XCTAssertNil(TGChatListNotice(@[@{ @"action" : stars[@"action"] }]), @"nothing to say before the count is known");
	// Asked in Settings, not over the chats.
	XCTAssertNil(TGChatListNotice(@[@{ @"action" : @{ @"@type" : @"suggestedActionCheckPhoneNumber" } }]));
}

- (void)testSwipeGestureShouldBegin_RejectsVerticalAndAcceptsHorizontal {
	// Zero translation and zero velocity -> rejected
	XCTAssertFalse(TGChatListSwipeGestureShouldBegin(CGPointZero, CGPointZero));
	// Zero translation but vertical velocity -> rejected
	XCTAssertFalse(TGChatListSwipeGestureShouldBegin(CGPointZero, CGPointMake(20.0f, 250.0f)));
	// Zero translation but strong horizontal velocity -> accepted
	XCTAssertTrue(TGChatListSwipeGestureShouldBegin(CGPointZero, CGPointMake(300.0f, 20.0f)));
	// Flatter than tall horizontal delta -> accepted
	XCTAssertTrue(TGChatListSwipeGestureShouldBegin(CGPointMake(25.0f, 5.0f), CGPointZero));
	XCTAssertTrue(TGChatListSwipeGestureShouldBegin(CGPointMake(-40.0f, 10.0f), CGPointZero));
	// Taller than flat delta -> rejected
	XCTAssertFalse(TGChatListSwipeGestureShouldBegin(CGPointMake(5.0f, 30.0f), CGPointZero));
	XCTAssertFalse(TGChatListSwipeGestureShouldBegin(CGPointMake(0.0f, 15.0f), CGPointZero));
}

- (void)testTouchInsideActionButton_DistinguishesButtonSubviewsFromContentView {
	UIView *cell = [UIView new];
	UIView *contentView = [UIView new];
	[cell addSubview:contentView];

	UILabel *titleLabel = [UILabel new];
	[contentView addSubview:titleLabel];

	UIButton *actionButton = [UIButton new];
	[cell addSubview:actionButton];

	UILabel *buttonTitle = [UILabel new];
	[actionButton addSubview:buttonTitle];

	// Direct button hit -> YES
	XCTAssertTrue(TGChatListIsTouchInsideActionButton(actionButton, contentView));
	// Subview of button (e.g. titleLabel of UIButton) -> YES
	XCTAssertTrue(TGChatListIsTouchInsideActionButton(buttonTitle, contentView));
	// Subview inside cell contentView -> NO
	XCTAssertFalse(TGChatListIsTouchInsideActionButton(titleLabel, contentView));
	// Cell background itself -> NO
	XCTAssertFalse(TGChatListIsTouchInsideActionButton(cell, contentView));
	// Nil view -> NO
	XCTAssertFalse(TGChatListIsTouchInsideActionButton(nil, contentView));
}

- (void)testSafeEmojiFallback_MapsModernEmojisToIOS6Equivalents {
	// Emojis from user bug report (custom emojis with modern fallback)
	XCTAssertEqualObjects(TGChatListSafeEmojiFallback(@"🥳"), @"🎉");
	XCTAssertEqualObjects(TGChatListSafeEmojiFallback(@"🥺"), @"😊");
	XCTAssertEqualObjects(TGChatListSafeEmojiFallback(@"🥑"), @"🍏");
	XCTAssertEqualObjects(TGChatListSafeEmojiFallback(@"🦖"), @"🐊");

	// Empty string
	XCTAssertEqualObjects(TGChatListSafeEmojiFallback(@""), @"");

	// Unmapped modern emoji falls back to ✨ instead of tofu
	XCTAssertEqualObjects(TGChatListSafeEmojiFallback(@"🪅"), @"✨");
}

/// The rebuilt folder strip started at 0: choosing a folder past the edge
/// threw every pill sideways.
- (void)testFolderStripKeepsItsScrollAcrossASwitch {
	// Chosen pill already on screen: the strip stays where it was.
	XCTAssertEqual(TGFolderStripOffset(120, 200, 260, 320, 700), (CGFloat)120);
	// Chosen pill past the right edge: just far enough to show it.
	XCTAssertEqual(TGFolderStripOffset(0, 400, 470, 320, 700), (CGFloat)150);
	// Chosen pill off to the left: its left edge comes in.
	XCTAssertEqual(TGFolderStripOffset(300, 8, 60, 320, 700), (CGFloat)8);
	// Never past the content, never below 0.
	XCTAssertEqual(TGFolderStripOffset(900, 650, 700, 320, 700), (CGFloat)380);
	XCTAssertEqual(TGFolderStripOffset(50, 8, 60, 320, 200), (CGFloat)0);
}

- (void)testArchiveStoryRingPrefersUnseenOverSeen {
	XCTAssertEqual(TGChatListArchiveStoryRing(@[]), (NSInteger)0);
	XCTAssertEqual(TGChatListArchiveStoryRing(@[@{@"id" : @1, @"storyRing" : @0}]), (NSInteger)0);
	XCTAssertEqual(TGChatListArchiveStoryRing(@[@{@"id" : @1, @"storyRing" : @1}]), (NSInteger)1);
	XCTAssertEqual(TGChatListArchiveStoryRing(@[@{@"id" : @1, @"storyRing" : @1},
			@{@"id" : @2, @"storyRing" : @2}]), (NSInteger)2);
}

- (void)testArchiveMoreMenuIncludesMarkAllReadOnlyWhenUnread {
	NSArray *withUnread = TGChatListArchiveMoreMenuItems(YES);
	XCTAssertEqual(withUnread.count, (NSUInteger)3);
	XCTAssertEqualObjects(withUnread[0][@"title"], @"Select Chats");
	XCTAssertEqualObjects(withUnread[1][@"title"], @"Mark All as Read");
	XCTAssertEqualObjects(withUnread[2][@"title"], @"Archive Settings");

	NSArray *withoutUnread = TGChatListArchiveMoreMenuItems(NO);
	XCTAssertEqual(withoutUnread.count, (NSUInteger)2);
	XCTAssertEqualObjects(withoutUnread[0][@"title"], @"Select Chats");
	XCTAssertEqualObjects(withoutUnread[1][@"title"], @"Archive Settings");
}

- (void)testMyStoryTileShowsRingOnlyWhenOwnStoriesExist {
	XCTAssertFalse(TGStoryTileShowsRing(nil));
	XCTAssertFalse(TGStoryTileShowsRing(@{@"isOwn" : @YES, @"stories" : @[]}));
	XCTAssertTrue(TGStoryTileShowsRing(@{@"isOwn" : @YES, @"stories" : @[@{@"id" : @1}]}));
}

- (void)testHoldMenuIncludesContactsFolderAndSelectActions {
	NSDictionary *stranger = @{@"id" : @10, @"userId" : @10, @"isGroup" : @NO,
			@"isSaved" : @NO, @"isPinned" : @NO, @"isMuted" : @NO, @"unread" : @1};
	NSArray *titles = [TGChatListHoldMenuItems(stranger, NO, NO, YES, 0, @[]) valueForKey:@"title"];
	XCTAssertTrue([titles containsObject:@"Add to Contacts"]);
	XCTAssertTrue([titles containsObject:@"Add to Folder"]);
	XCTAssertTrue([titles containsObject:@"Select"]);
	XCTAssertTrue([titles containsObject:@"Delete Chat"]);

	NSDictionary *group = @{@"id" : @-100, @"isGroup" : @YES, @"isPinned" : @NO};
	NSArray *folderTitles = [TGChatListHoldMenuItems(group, NO, YES, YES, 5, @[]) valueForKey:@"title"];
	XCTAssertFalse([folderTitles containsObject:@"Add to Contacts"]);
	XCTAssertTrue([folderTitles containsObject:@"Remove from Folder"]);
	XCTAssertTrue([folderTitles containsObject:@"Select"]);
	XCTAssertTrue([folderTitles containsObject:@"Delete and Leave"]);
}

/// B127: a free account lost News and kept the item that moves a channel there.
- (void)testHoldMenu_OffersNewsActionsOnlyWithNews {
	NSDictionary *channel = @{@"id" : @-100, @"isGroup" : @YES, @"isChannel" : @YES};
	TGOptionReset();
	TGOptionSetBoolean("is_newsfeed_available", 1);
	TGOptionSetBoolean("need_premium_for_newsfeed", 1);
	NSArray *actions = [TGChatListHoldMenuItems(channel, NO, NO, NO, 0, @[]) valueForKey:@"action"];
	XCTAssertFalse([actions containsObject:@"Hide from Chat Lists"]);
	XCTAssertFalse([actions containsObject:@"Channels Feed"]);

	TGOptionSetBoolean("is_premium", 1);
	actions = [TGChatListHoldMenuItems(channel, NO, NO, NO, 0, @[]) valueForKey:@"action"];
	XCTAssertTrue([actions containsObject:@"Hide from Chat Lists"]);
	XCTAssertTrue([actions containsObject:@"Channels Feed"]);
	TGOptionReset();
}

- (void)testNetworkSpinnerAndProxyMarkHelpers {
	XCTAssertFalse(TGChatListShouldShowSpinner(nil));
	XCTAssertFalse(TGChatListShouldShowSpinner(@""));
	XCTAssertTrue(TGChatListShouldShowSpinner(@"Connecting..."));

	XCTAssertFalse(TGChatListHasEnabledProxy(@[]));
	XCTAssertFalse(TGChatListHasEnabledProxy(@[@{@"id" : @1, @"enabled" : @NO}]));
	XCTAssertTrue(TGChatListHasEnabledProxy(@[@{@"id" : @1, @"enabled" : @NO},
			@{@"id" : @2, @"enabled" : @YES}]));
}

- (void)testFolderUnreadCountAndPillTitle {
	NSArray *chats = @[
		@{@"id" : @1, @"unread" : @3, @"folderIds" : @[@7]},
		@{@"id" : @2, @"markedUnread" : @YES, @"folderIds" : @[@7, @8]},
		@{@"id" : @3, @"unread" : @0, @"folderIds" : @[@7]},
		@{@"id" : @4, @"unread" : @2, @"archiveOrder" : @100, @"folderIds" : @[@7]},
	];
	XCTAssertEqual(TGChatListFolderUnreadCount(0, chats), (NSInteger)2);
	XCTAssertEqual(TGChatListFolderUnreadCount(7, chats), (NSInteger)2);
	XCTAssertEqual(TGChatListFolderUnreadCount(8, chats), (NSInteger)1);
	XCTAssertEqual(TGChatListFolderUnreadCount(9, chats), (NSInteger)0);

	XCTAssertEqualObjects(TGChatListFolderPillTitle(@"Work", 0), @"Work");
	XCTAssertEqualObjects(TGChatListFolderPillTitle(@"Work", 3), @"Work · 3");
	XCTAssertEqualObjects(TGChatListFolderPillTitle(@"Work", 150), @"Work · 99+");
}

@end
