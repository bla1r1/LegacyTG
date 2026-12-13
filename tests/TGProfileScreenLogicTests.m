// TGProfileScreenLogicTests.m - Profile and Settings rules that lived in
// their screens (phase 8d): the media tab choice, the profile's text
// formatters and the sessions list split.
#import "TGTestRunner.h"
#import "TGWebAppAccess.h"
#import "TGProfilePhotos.h"
#import "TGProfileTabs.h"
#import "TGProfileLogic.h"
#import "TGStatusText.h"
#import "TGSettingsPageModels.h"
#import "TGSearchScope.h"
#import "TGGroupLogic.h"
#import "TGUIFormat.h"
#import "TGChatAutomation.h"

@interface TGProfileScreenLogicTests : XCTestCase @end

@implementation TGProfileScreenLogicTests

#pragma mark - media tabs

- (void)testTabs_SimilarChannelsGoLast {
	NSArray *tabs = TGProfileMediaTabs(@[@"media", @"links"], @"Similar Channels");
	XCTAssertEqual(tabs.count, (NSUInteger)3);
	XCTAssertEqualObjects(tabs[0], (@{@"title" : @"Media", @"kind" : @"media"}));
	XCTAssertEqualObjects(tabs.lastObject[@"kind"], @"similar");
	XCTAssertEqualObjects(tabs.lastObject[@"title"], @"Similar Channels");
	XCTAssertEqual(TGProfileMediaTabs(@[@"media"], nil).count, (NSUInteger)1);
}

- (void)testTabs_StoredOldNamesMapToTodaysTabs {
	NSArray *tabs = TGProfileMediaTabs(@[@"stories", @"media", @"files"], nil);
	XCTAssertEqualObjects(TGProfileSelectedTabKind(@"posts", tabs), @"stories");
	XCTAssertEqualObjects(TGProfileSelectedTabKind(@"gifs", tabs), @"media");
	XCTAssertEqualObjects(TGProfileSelectedTabKind(@"files", tabs), @"files");
	// A profile with GIFs has the tab, and the stored name opens it.
	NSArray *kinds = TGProfileTabKinds(NO, NO, YES, YES, NO, nil, nil);
	XCTAssertEqualObjects(kinds, (@[@"media", @"files", @"music", @"voice", @"links", @"gifs", @"groups"]));
	XCTAssertEqualObjects(TGProfileSelectedTabKind(@"gifs", TGProfileMediaTabs(kinds, nil)), @"gifs");
}

- (void)testTabs_AGoneTabFallsBackToTheFirst {
	// The stored tab was Groups on a profile that no longer has common groups.
	NSArray *tabs = TGProfileMediaTabs(@[@"media", @"files"], nil);
	XCTAssertEqualObjects(TGProfileSelectedTabKind(@"groups", tabs), @"media");
	XCTAssertEqualObjects(TGProfileSelectedTabKind(nil, tabs), @"media");
	XCTAssertNil(TGProfileSelectedTabKind(@"media", @[]));
}

- (void)testMediaSplitFilterAndMonthGrouping {
	NSArray *items = @[
		@{@"id" : @1, @"kind" : @"messagePhoto", @"date" : @1764684000},
		@{@"id" : @2, @"kind" : @"messageVideo", @"date" : @1764684000},
		@{@"id" : @3, @"kind" : @"messagePhoto", @"date" : @1700000000},
	];
	XCTAssertEqual(TGProfileMediaSplitFilter(items, 0).count, (NSUInteger)3);
	XCTAssertEqual(TGProfileMediaSplitFilter(items, 1).count, (NSUInteger)2);
	XCTAssertEqual(TGProfileMediaSplitFilter(items, 2).count, (NSUInteger)1);
	NSArray *months = TGProfileGroupItemsByMonth(items);
	XCTAssertEqual(months.count, (NSUInteger)2);
}

- (void)testTabs_GridOrList {
	for (NSString *kind in @[@"media", @"photos", @"videos", @"stories", @"archive", @"gifts", @"gifs"])
		XCTAssertTrue(TGProfileTabIsGrid(kind), @"%@", kind);
	for (NSString *kind in @[@"files", @"music", @"voice", @"links", @"groups", @"similar"])
		XCTAssertFalse(TGProfileTabIsGrid(kind), @"%@", kind);
	XCTAssertTrue(TGProfileTabIsStories(@"archive"));
	XCTAssertFalse(TGProfileTabIsStories(@"gifts"));
}

#pragma mark - formatters

- (void)testFirstURL_TextLinkThenTypedLinkWithScheme {
	NSArray *entities = @[
		@{@"offset" : @0, @"length" : @2, @"type" : @{@"@type" : @"textEntityTypeBold"}},
		@{@"offset" : @4, @"length" : @6, @"type" : @{@"@type" : @"textEntityTypeUrl"}}];
	XCTAssertEqualObjects(TGProfileFirstURL(@"hi, t.me/x now", entities).absoluteString,
			@"https://t.me/x");
	NSArray *link = @[@{@"offset" : @0, @"length" : @4,
			@"type" : @{@"@type" : @"textEntityTypeTextUrl", @"url" : @"https://a.b/c"}}];
	XCTAssertEqualObjects(TGProfileFirstURL(@"here", link).host, @"a.b");
	// An entity past the end of the text is skipped, not a crash.
	NSArray *past = @[@{@"offset" : @3, @"length" : @9, @"type" : @{@"@type" : @"textEntityTypeUrl"}}];
	XCTAssertNil(TGProfileFirstURL(@"short", past));
	XCTAssertNil(TGProfileFirstURL(@"x", nil));
}

- (void)testDuration_MinutesAndPaddedSeconds {
	XCTAssertEqualObjects(TGProfileDurationText(@65), @"1:05");
	// An hour-long track gets its hours, as every other clock in the app.
	XCTAssertEqualObjects(TGProfileDurationText(@3600), @"1:00:00");
	XCTAssertNil(TGProfileDurationText(@0));
	XCTAssertNil(TGProfileDurationText(nil));
}

- (void)testBirthday_WithAndWithoutYear {
	XCTAssertEqualObjects(TGProfileBirthdayFieldText(5, 3, 1990), @"March 5, 1990");
	XCTAssertEqualObjects(TGProfileBirthdayFieldText(5, 3, 0), @"March 5");
	XCTAssertNil(TGProfileBirthdayFieldText(0, 3, 1990));
	// A month TDLib should never send must not index past the table.
	XCTAssertEqualObjects(TGProfileBirthdayFieldText(5, 13, 0), @" 5");
}

- (void)testPhotoDate_MediumStyleOrTheTitle {
	XCTAssertEqualObjects(TGProfilePhotoDateText(0, @"en"), @"Profile Photos");
	// Noon UTC keeps the day in every time zone.
	NSString *text = TGProfilePhotoDateText(1699963200, @"en_US");
	XCTAssertTrue([text containsString:@"Nov"] && [text containsString:@"14"] &&
			[text containsString:@"2023"], @"%@", text);
}

#pragma mark - sessions

- (void)testSessions_SplitAroundThisDevice {
	NSArray *sessions = @[
		@{@"id" : @1, @"isCurrent" : @YES},
		@{@"id" : @2, @"isUnconfirmed" : @YES},
		@{@"id" : @3},
		@{@"id" : @4, @"isCurrent" : @YES, @"isUnconfirmed" : @YES},
		@{@"id" : @5}];
	NSArray *(^ids)(NSArray *) = ^NSArray *(NSArray *list){ return [list valueForKey:@"id"]; };
	XCTAssertEqualObjects(ids(TGSessionsOtherThanCurrent(sessions, YES, YES)), (@[@2, @3, @5]));
	XCTAssertEqualObjects(ids(TGSessionsOtherThanCurrent(sessions, YES, NO)), (@[@2]));
	XCTAssertEqualObjects(ids(TGSessionsOtherThanCurrent(sessions, NO, YES)), (@[@3, @5]));
	XCTAssertEqual(TGSessionsOtherThanCurrent(nil, YES, YES).count, (NSUInteger)0);
}

#pragma mark - search scopes

- (void)testSearch_EachScopeKeepsItsKind {
	NSArray *hits = @[
		@{@"id" : @1, @"kind" : @"messagePhoto"},
		@{@"id" : @2, @"kind" : @"messageVideoNote"},
		@{@"id" : @3, @"kind" : @"messageDocument"},
		@{@"id" : @4, @"kind" : @"messageAudio"},
		@{@"id" : @5, @"kind" : @"messageVoiceNote"},
		@{@"id" : @6, @"kind" : @"messageText", @"text" : @"see T.me/x"},
		@{@"id" : @7, @"kind" : @"messageText", @"text" : @"no address"}];
	NSArray *(^ids)(TGSearchScope) = ^NSArray *(TGSearchScope scope){
		return [TGSearchScopedMessages(hits, scope) valueForKey:@"id"]; };
	XCTAssertEqualObjects(ids(TGSearchScopeMedia), (@[@1, @2]));
	XCTAssertEqualObjects(ids(TGSearchScopeFiles), (@[@3]));
	XCTAssertEqualObjects(ids(TGSearchScopeMusic), (@[@4]));
	XCTAssertEqualObjects(ids(TGSearchScopeVoice), (@[@5]));
	XCTAssertEqualObjects(ids(TGSearchScopeLinks), (@[@6]));
	XCTAssertEqual(TGSearchScopedMessages(hits, TGSearchScopeMessages).count, hits.count);
	XCTAssertEqual(TGSearchScopeTitles().count, (NSUInteger)(TGSearchScopeDownloads + 1));

	NSArray *chats = @[
		@{@"id": @1, @"title": @"News", @"isChannel": @YES},
		@{@"id": @2, @"title": @"MiniAppBot", @"isBot": @YES},
		@{@"id": @3, @"title": @"Alice"},
	];
	XCTAssertEqualObjects([TGSearchScopedChats(chats, TGSearchScopeChannels) valueForKey:@"id"], (@[@1]));
	XCTAssertEqualObjects([TGSearchScopedChats(chats, TGSearchScopeApps) valueForKey:@"id"], (@[@2]));
	XCTAssertTrue(TGSearchScopeShowsChats(TGSearchScopeChannels));
	XCTAssertTrue(TGSearchScopeShowsChats(TGSearchScopeApps));
	XCTAssertTrue(TGSearchScopeShowsPublic(TGSearchScopePosts));
}

- (void)testSearch_WhichListsAScopeShows {
	XCTAssertTrue(TGSearchScopeShowsChats(TGSearchScopeAll));
	XCTAssertFalse(TGSearchScopeShowsChats(TGSearchScopeMedia));
	XCTAssertFalse(TGSearchScopeShowsMessages(TGSearchScopeChats));
	XCTAssertTrue(TGSearchScopeShowsMessages(TGSearchScopeVoice));
	XCTAssertTrue(TGSearchScopeShowsPublic(TGSearchScopeAll));
	XCTAssertFalse(TGSearchScopeShowsPublic(TGSearchScopeMessages));
}

- (void)testSearch_PublicPostLine {
	XCTAssertEqualObjects(TGPublicPostText(@{@"content" : @{@"@type" : @"messageText",
			@"text" : @{@"text" : @"  hi \n"}}}), @"hi");
	XCTAssertEqualObjects(TGPublicPostText(@{@"content" : @{@"@type" : @"messagePhoto",
			@"caption" : @{@"text" : @"cap"}}}), @"cap");
	XCTAssertEqualObjects(TGPublicPostText(@{@"content" : @{@"@type" : @"messagePoll"}}), @"Poll");
}

- (void)testSearch_PublicFooterNeverRepeatsNoResults {
	// Spent limit, no wait known: the screen's empty state says "No Results";
	// the footer said it again as a grey bar over Stories.
	XCTAssertNil(TGSearchPublicFooter(TGSearchScopeAll, YES, 0, 0));
	XCTAssertEqualObjects(TGSearchPublicFooter(TGSearchScopeAll, YES, 61, 0),
			@"free search unlocks in 2 minutes");
	XCTAssertEqualObjects(TGSearchPublicFooter(TGSearchScopeAll, NO, 0, 3),
			@"3 free searches remaining today.");
	XCTAssertNil(TGSearchPublicFooter(TGSearchScopeMessages, NO, 0, 3));
}

#pragma mark - helpers that had copies

- (void)testUserName_JoinsWhatIsThere {
	XCTAssertEqualObjects(TGProfileUserName((@{@"first_name" : @"Ann", @"last_name" : @"Lee"})), @"Ann Lee");
	XCTAssertEqualObjects(TGProfileUserName(@{@"last_name" : @"Lee"}), @"Lee");
	XCTAssertEqualObjects(TGProfileUserName(nil), @"");
}

#pragma mark - account and topic lines

- (void)testAccountValues {
	XCTAssertEqualObjects(TGFreezeDetail(nil), @"Unknown");
	XCTAssertEqualObjects(TGFreezeDetail(@{@"is_frozen" : @YES}), @"Frozen");
	XCTAssertEqualObjects(TGSubscriptionDetail((@{@"is_canceled" : @YES, @"is_payment_failed" : @YES})),
			@"Payment failed");
	XCTAssertEqualObjects(TGSubscriptionDetail(@{}), @"Active");
	XCTAssertEqualObjects(TGAgeVerificationDetail(@{@"min_age" : @18}), @"Age 18+");
	XCTAssertEqualObjects(TGAgeVerificationDetail(@{}), @"No minimum");
	XCTAssertEqualObjects(TGSoundName(@{@"id" : @7}), @"Sound 7");
	XCTAssertEqualObjects(TGNotificationGroupLabel(@"notificationGroupTypeMentions"), @"Mention");
	XCTAssertEqualObjects(TGNotificationGroupLabel(@""), @"Notifications");
}

- (void)testTopicLines {
	XCTAssertEqualObjects(TGTopicIconLine(@{@"colour" : @(0x6FB9F0)}), @"Colour 6FB9F0");
	XCTAssertEqualObjects(TGTopicIconLine((@{@"colour" : @(0x6FB9F0), @"iconEmojiId" : @5})),
			@"Custom emoji · colour 6FB9F0");
	XCTAssertEqualObjects(TGTopicStateLine((@{@"pinned" : @YES, @"closed" : @YES})), @"Pinned · Closed");
	XCTAssertEqualObjects(TGTopicStateLine(@{}), @"Open");
}

- (void)testPrivacyFooters_AreThePacksSentences {
	// The old sentences were not in the pack and stayed English in Russian.
	XCTAssertEqualObjects(TGPrivacyRuleFooterText(@"ShowProfilePhoto"),
			@"You can restrict who can see your profile photo with granular precision.");
	XCTAssertTrue([TGPrivacyRuleFooterText(@"ShowStatus") hasPrefix:@"Unless you are a Premium user"]);
	XCTAssertNil(TGPrivacyRuleFooterText(@"AllowCalls"));
	XCTAssertNil(TGPrivacyRuleFooterText(@"ShowLinkInForwardedMessages"));
}

- (void)testPhotoViewerItems_OpenTheBigSizeAsPhotoMessages {
	NSArray *items = TGProfilePhotoViewerItems(@[
		@{@"photoId" : @1, @"fileId" : @31, @"bigFileId" : @41, @"date" : @5},
		@{@"photoId" : @2, @"fileId" : @32},
		@{@"photoId" : @3}], 1001, NO);
	XCTAssertEqual(items.count, (NSUInteger)2);
	XCTAssertEqualObjects(items[0][@"kind"], @"messagePhoto");
	XCTAssertEqualObjects(items[0][@"photoId"], @31);
	XCTAssertEqualObjects(items[0][@"bigPhotoId"], @41);
	XCTAssertEqualObjects(items[1][@"bigPhotoId"], @32, @"one size opens that size");
	XCTAssertEqualObjects(items[0][@"senderId"], @1001);
	XCTAssertNil(items[0][@"profilePhotoId"], @"someone else's photo cannot be deleted");
	XCTAssertEqualObjects(TGProfilePhotoViewerItems(@[@{@"photoId" : @1, @"fileId" : @31}],
			1001, YES)[0][@"profilePhotoId"], @1);
}

- (void)testStatusGroupDigits_PartsThousandsOnly {
	XCTAssertEqualObjects(TGStatusGroupDigits(@"999 members", 999), @"999 members");
	NSString *expected = [[NSNumberFormatter localizedStringFromNumber:@9806165
			numberStyle:NSNumberFormatterDecimalStyle] stringByAppendingString:@" subscribers"];
	XCTAssertEqualObjects(TGStatusGroupDigits(@"9806165 subscribers", 9806165), expected);
}

// Parity: the status line of someone without a last seen, in official's
// order (PeerInfoData.swift: .support, .bot(subscriberCount:)).
- (void)testFixedStatus_SupportBotAndUsers {
	XCTAssertEqualObjects(TGProfileFixedStatus(@{ @"is_support" : @YES,
			@"type" : @{ @"@type" : @"userTypeRegular" } }), @"support");
	XCTAssertEqualObjects(TGProfileFixedStatus(@{ @"type" : @{ @"@type" : @"userTypeBot",
			@"active_user_count" : @0 } }), @"bot");
	XCTAssertEqualObjects(TGProfileFixedStatus(@{ @"type" : @{ @"@type" : @"userTypeBot",
			@"active_user_count" : @120 } }), @"120 users");
	XCTAssertEqualObjects(TGProfileFixedStatus(@{ @"type" : @{ @"@type" : @"userTypeBot",
			@"active_user_count" : @1 } }), @"1 user");
	XCTAssertNil(TGProfileFixedStatus(@{ @"type" : @{ @"@type" : @"userTypeRegular" } }));
	XCTAssertEqualObjects(TGProfileFixedStatus(@{ @"type" : @{ @"@type" : @"userTypeDeleted" } }), @"");
}

#pragma mark - editing in the profile

- (void)testPrivacyLine_SaysWhoSeesTheField {
	XCTAssertEqualObjects(TGProfilePrivacyLine(@"bio", @"contacts"),
			@"Only your contacts can see your bio. [Change >]()");
	XCTAssertEqualObjects(TGProfilePrivacyLine(@"birthday", @"nobody"),
			@"Nobody can see your birthday. [Change >]()");
	// Until the rule is known the bio keeps its plain hint.
	XCTAssertEqualObjects(TGProfilePrivacyLine(@"bio", nil), @"A few words about you.");
	XCTAssertNil(TGProfilePrivacyLine(@"birthday", nil));
}

- (void)testGiftCollectionTabs_VisitorSeesNoEmptyOnes {
	NSArray *collections = @[@{@"id" : @4, @"name" : @"Bears", @"giftCount" : @2},
			@{@"id" : @5, @"name" : @"Later", @"giftCount" : @0}];
	XCTAssertEqualObjects([TGGiftCollectionTabs(collections, NO) valueForKey:@"kind"], (@[@"0", @"4"]));
	XCTAssertEqualObjects([TGGiftCollectionTabs(collections, YES) valueForKey:@"kind"],
			(@[@"0", @"4", @"5", @"add"]));
	XCTAssertNil(TGGiftCollectionTabs(@[], NO));
	XCTAssertEqual(TGGiftCollectionTabs(@[], YES).count, (NSUInteger)2);
	XCTAssertNil(TGStoryAlbumTabs(@[]));
}

- (void)testGiftCollectionName_KeepsAnEmojiWhole {
	XCTAssertEqualObjects(TGGiftCollectionName(@"  Bears \n", 12), @"Bears");
	XCTAssertEqualObjects(TGGiftCollectionName(@"abcdefghijklmnop", 12), @"abcdefghijkl");
	XCTAssertEqualObjects(TGGiftCollectionName(@"abcdefghijk\U0001F381", 12), @"abcdefghijk");
	XCTAssertEqualObjects(TGGiftCollectionName(nil, 12), @"");
}

- (void)testGiftsOutsideCollection {
	NSArray *gifts = @[@{@"receivedGiftId" : @"a", @"collectionIds" : @[@4]},
			@{@"receivedGiftId" : @"b", @"collectionIds" : @[@5]}, @{@"receivedGiftId" : @""},
			@{@"receivedGiftId" : @"c"}];
	XCTAssertEqualObjects([TGGiftsOutsideCollection(gifts, 4) valueForKey:@"receivedGiftId"],
			(@[@"b", @"c"]));
}

- (void)testArrayMoving {
	NSArray *rows = @[@1, @2, @3];
	XCTAssertEqualObjects(TGProfileArrayMoving(rows, 0, 2), (@[@2, @3, @1]));
	XCTAssertEqualObjects(TGProfileArrayMoving(rows, 2, 0), (@[@3, @1, @2]));
	XCTAssertEqualObjects(TGProfileArrayMoving(rows, 0, 3), rows);
}

- (void)testInputChatPhoto_AMovieIsAnAnimation {
	NSDictionary *photo = TGInputChatPhoto(@"/tmp/a.jpg");
	XCTAssertEqualObjects(photo[@"@type"], @"inputChatPhotoStatic");
	XCTAssertEqualObjects(photo[@"photo"][@"path"], @"/tmp/a.jpg");
	photo = TGInputChatPhoto(@"/tmp/a.MP4");
	XCTAssertEqualObjects(photo[@"@type"], @"inputChatPhotoAnimation");
	XCTAssertEqualObjects(photo[@"animation"][@"path"], @"/tmp/a.MP4");
}

- (void)testWebAppAccess_IsKeptPerBotAndAccount {
	XCTAssertNil(TGWebAppAccess(91, 7001, TGWebAppAccessLocation));
	TGSetWebAppAccess(91, 7001, TGWebAppAccessLocation, NO);
	XCTAssertEqualObjects(TGWebAppAccess(91, 7001, TGWebAppAccessLocation), @NO);
	XCTAssertNil(TGWebAppAccess(92, 7001, TGWebAppAccessLocation));
	XCTAssertNil(TGWebAppAccess(91, 7002, TGWebAppAccessLocation));
	XCTAssertNil(TGWebAppAccess(91, 7001, TGWebAppAccessBiometry));
	[[NSUserDefaults standardUserDefaults] removeObjectForKey:@"TGWebAppAccess.location.91"];

	XCTAssertEqualObjects(TGWebAppAccessState(@YES, NO), @{@"available" : @NO});
	XCTAssertEqualObjects(TGWebAppAccessState(nil, YES),
			(@{@"available" : @YES, @"access_requested" : @NO, @"access_granted" : @NO}));
	XCTAssertEqualObjects(TGWebAppAccessState(@NO, YES),
			(@{@"available" : @YES, @"access_requested" : @YES, @"access_granted" : @NO}));
}

- (void)testBotAccessRows_OnlyWhatTheAppAskedFor {
	NSArray *(^kinds)(NSDictionary *) = ^(NSDictionary *info){
		return [TGProfileUserInfoRows(info) valueForKey:@"kind"];
	};
	XCTAssertFalse([kinds(@{@"isBot" : @YES}) containsObject:@"locationAccess"]);
	NSArray *asked = kinds(@{@"isBot" : @YES, @"botLocationAccess" : @NO, @"botBiometryAccess" : @YES});
	XCTAssertTrue([asked containsObject:@"locationAccess"]);
	XCTAssertTrue([asked containsObject:@"biometryAccess"]);
}

- (void)testInputChatPhoto_CarriesTheCoverFrame {
	NSString *name = TGAvatarMovieName(@"1F-2", 2.35);
	NSDictionary *photo = TGInputChatPhoto([@"/tmp" stringByAppendingPathComponent:name]);
	XCTAssertEqualObjects(photo[@"@type"], @"inputChatPhotoAnimation");
	XCTAssertTrue(fabs([photo[@"main_frame_timestamp"] doubleValue] - 2.35) < 0.001);
}

- (void)testInputChatPhoto_EmojiAndStickerOnAFill {
	NSArray *picks = TGAvatarStickers(@{@"stickers" : @[
		@{@"id" : @"8", @"set_id" : @"5", @"emoji" : @"x", @"format" : @{@"@type" : @"stickerFormatTgs"},
		  @"full_type" : @{@"custom_emoji_id" : @"5368324170671202286"},
		  @"thumbnail" : @{@"file" : @{@"id" : @31}}, @"sticker" : @{@"id" : @30}},
		@{@"id" : @"9007199254740993", @"set_id" : @"7", @"format" : @{@"@type" : @"stickerFormatWebp"},
		  @"sticker" : @{@"id" : @40}},
		@{@"id" : @"1", @"set_id" : @"0"},
	]});
	XCTAssertEqual(picks.count, (NSUInteger)2);
	XCTAssertEqualObjects(picks[0][@"thumbId"], @31);
	XCTAssertEqualObjects(picks[1][@"thumbId"], @40);

	NSString *emoji = TGStickerPhoto(picks[0], @[@1, @2, @3, @4]);
	XCTAssertTrue(TGIsStickerPhoto(emoji));
	XCTAssertFalse(TGIsStickerPhoto(@"/tmp/a.jpg"));
	NSDictionary *sticker = TGInputChatPhoto(emoji)[@"sticker"];
	XCTAssertEqualObjects(sticker[@"type"][@"custom_emoji_id"], @5368324170671202286LL);
	XCTAssertEqualObjects(sticker[@"background_fill"][@"colors"], (@[@1, @2, @3, @4]));

	sticker = TGInputChatPhoto(TGStickerPhoto(picks[1], @[@255, @16]))[@"sticker"];
	XCTAssertEqualObjects(sticker[@"type"][@"sticker_id"], @9007199254740993LL);
	XCTAssertEqualObjects(sticker[@"background_fill"][@"bottom_color"], @16);
	sticker = TGInputChatPhoto(TGStickerPhoto(picks[1], @[@255]))[@"sticker"];
	XCTAssertEqualObjects(sticker[@"background_fill"][@"@type"], @"backgroundFillSolid");
}

#pragma mark - chat automation

- (void)testAutomationKeepsWhatThePageDoesNotShow {
	NSDictionary *bot = @{@"@type" : @"businessConnectedBot", @"bot_user_id" : @7,
		@"recipients" : @{@"chat_ids" : @[@1], @"excluded_chat_ids" : @[@2], @"select_contacts" : @YES,
						  @"exclude_selected" : @YES},
		@"rights" : @{@"can_reply" : @YES, @"can_new_thing" : @YES}};
	NSDictionary *next = TGAutomationChanged(bot, @"rights", @"can_edit_bio", @YES);
	XCTAssertEqualObjects(next[@"rights"][@"can_new_thing"], @YES);
	XCTAssertEqualObjects(next[@"rights"][@"can_edit_bio"], @YES);
	XCTAssertEqualObjects(next[@"recipients"], bot[@"recipients"]);
	XCTAssertNil(bot[@"rights"][@"can_edit_bio"]);
	XCTAssertEqual(TGAutomationRightsOn(next, TGAutomationRights()[1][@"rows"]), 1);

	// What was left out must not become what the bot alone may see.
	next = TGAutomationWithExclude(bot, NO);
	XCTAssertEqualObjects(next[@"recipients"][@"chat_ids"], @[]);
	XCTAssertEqualObjects(next[@"recipients"][@"select_contacts"], @NO);
	XCTAssertEqualObjects(next[@"bot_user_id"], @7);
}

- (void)testAutomationStartsWithRepliesAlone {
	NSDictionary *rights = TGAutomationDefault()[@"rights"];
	NSInteger on = 0;
	for (NSString *key in rights)
		if (![key isEqualToString:@"@type"] && [rights[key] boolValue])
			on++;
	XCTAssertEqual(on, 1);
	XCTAssertEqual(rights.count, (NSUInteger)15);   // fourteen rights and the type
	XCTAssertNotNil(TGAutomationWarning(@"can_transfer_stars"));
	XCTAssertNil(TGAutomationWarning(@"can_reply"));
}

- (void)testUsernameFromWhatWasPasted {
	XCTAssertEqualObjects(TGUsernameFromText(@" @HelpBot "), @"HelpBot");
	XCTAssertEqualObjects(TGUsernameFromText(@"https://t.me/help_bot?start=x"), @"help_bot");
	XCTAssertEqualObjects(TGUsernameFromText(@"T.me/help_bot/"), @"help_bot");
	XCTAssertEqualObjects(TGUsernameFromText(@"@gif"), @"gif");
	XCTAssertNil(TGUsernameFromText(@"ab"));
	XCTAssertNil(TGUsernameFromText(@"help bot"));
	XCTAssertNil(TGUsernameFromText(nil));
}

#pragma mark - forum header and topic info

- (void)testForumMenu_OfficialOrderAndOnlyWhatTheAccountMayDo {
	NSDictionary *member = @{@"@type" : @"chatMemberStatusMember"};
	NSDictionary *open = @{@"can_invite_users" : @YES, @"can_create_topics" : @YES};
	XCTAssertEqualObjects(TGForumMoreMenuTitles(TGForumCanInvite(member, open),
			TGForumCanCreateTopics(member, open), TGForumCanManageTopics(member), NO),
			(@[@"Group Info", @"Add Member", @"New Topic"]));
	XCTAssertEqualObjects(TGForumMoreMenuTitles(TGForumCanInvite(member, @{}),
			TGForumCanCreateTopics(member, @{}), TGForumCanManageTopics(member), NO),
			(@[@"Group Info"]));
	NSDictionary *admin = @{@"@type" : @"chatMemberStatusAdministrator",
			@"rights" : @{@"can_manage_topics" : @YES}};
	XCTAssertEqualObjects(TGForumMoreMenuTitles(TGForumCanInvite(admin, @{}),
			TGForumCanCreateTopics(admin, @{}), TGForumCanManageTopics(admin), YES),
			(@[@"Group Info", @"New Topic", @"Show General Topic"]));
	NSDictionary *owner = @{@"@type" : @"chatMemberStatusCreator"};
	XCTAssertTrue(TGForumCanInvite(owner, nil));
	XCTAssertTrue(TGForumCanManageTopics(owner));
}

- (void)testTopicMute_ChangesOnlyTheMuteAndStopsFollowingTheChat {
	NSDictionary *current = @{@"use_default_mute_for" : @YES, @"mute_for" : @0, @"show_preview" : @NO};
	NSDictionary *muted = TGTopicMuteSettings(current, YES);
	XCTAssertTrue(TGTopicIsMuted(muted));
	XCTAssertEqualObjects(muted[@"show_preview"], @NO);
	XCTAssertEqualObjects(muted[@"use_default_mute_for"], @NO);
	XCTAssertFalse(TGTopicIsMuted(TGTopicMuteSettings(muted, NO)));
	XCTAssertFalse(TGTopicIsMuted(current));
}

- (void)testTopicInfoRows_TheLinkOnly {
	NSArray *rows = TGProfileTopicInfoRows(@"https://t.me/somegroup/12");
	XCTAssertEqual(rows.count, (NSUInteger)1);
	XCTAssertEqualObjects(rows[0][@"label"], @"Link");
	XCTAssertEqualObjects(rows[0][@"value"], @"https://t.me/somegroup/12");
	XCTAssertEqual(TGProfileTopicInfoRows(nil).count, (NSUInteger)0);
}

@end
