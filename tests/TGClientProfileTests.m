// TGClientProfileTests.m — the profile surface between two accounts: the
// private note, close friends, the read-date switch, suggested photos and
// birthdays, the sharing theme, and the account's own accent colours.
//
// These are the requests a screen now reaches. The shape matters because
// TDLib answers a wrong one with a plain "ok" that changes nothing, and the
// refusals are the part the screens show verbatim.
#import "TGTestRunner.h"
#import "TGClient.h"
#import "TGClientInternal.h"
#import "TGAccountStore.h"
#import "TGProfileStore.h"
#import "TGStoreTestSupport.h"
#import "TGSettingsStore.h"

@interface TGClientProfileTests : XCTestCase @end

static TGClient *P(void) {
	TGClient *c = TGClient.shared;
	[c.outbox removeAllObjects];
	[c.pendingRequests removeAllObjects];
	[c.chatsById removeAllObjects];
	c.me = @{@"id" : @(1001)};
	c.accentColorIds = nil;
	c.profileAccentColorIds = nil;
	c.contactCloseBirthdays = nil;
	return c;
}

static NSDictionary *decodeP(NSData *d) {
	NSString *json = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
	NSString *trimmed = [json componentsSeparatedByString:@"\0"][0];
	return [NSJSONSerialization JSONObjectWithData:
			[trimmed dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
}

static NSDictionary *lastP(TGClient *c, NSString *type) {
	NSDictionary *found = nil;
	for (NSData *d in c.outbox)
		if ([decodeP(d)[@"@type"] isEqualToString:type])
			found = decodeP(d);
	return found;
}

static void answerP(TGClient *c, NSDictionary *answer) {
	NSDictionary *sent = nil;
	for (NSData *d in c.outbox)
		if (decodeP(d)[@"@extra"])
			sent = decodeP(d);
	if (!sent)
		return;
	NSMutableDictionary *reply = [answer mutableCopy];
	reply[@"@extra"] = sent[@"@extra"];
	[c handleUpdate:reply];
}

static NSDictionary *plainP(NSDictionary *d) {
	return [NSJSONSerialization JSONObjectWithData:
			[NSJSONSerialization dataWithJSONObject:d options:0 error:nil]
			options:0 error:nil];
}

@implementation TGClientProfileTests

#pragma mark - the private note

- (void)testUserNote_SendsTheTextAndTheContact {
	TGClient *c = P();
	__block BOOL ok = NO;
	[[TGProfileStore shared] setUserNote:@"met at the conference" forUser:42
		completion:^(BOOL good, NSString *error){ ok = good; }];
	NSDictionary *r = lastP(c, @"setUserNote");
	XCTAssertEqualObjects(r[@"user_id"], @(42));
	XCTAssertEqualObjects(r[@"note"][@"text"], @"met at the conference");
	XCTAssertEqualObjects(r[@"note"][@"@type"], @"formattedText");
	answerP(c, @{@"@type" : @"ok"});
	XCTAssertTrue(ok);
}

- (void)testUserNote_AnEmptyNoteIsHowItIsRemoved {
	TGClient *c = P();
	[[TGProfileStore shared] setUserNote:@"" forUser:42 completion:nil];
	NSDictionary *r = lastP(c, @"setUserNote");
	XCTAssertEqualObjects(r[@"note"][@"text"], @"");
	XCTAssertEqualObjects(r[@"note"][@"entities"], @[]);
}

- (void)testUserNote_ARefusalCarriesTheServerSentence {
	TGClient *c = P();
	__block NSString *said = nil;
	__block BOOL ok = YES;
	[[TGProfileStore shared] setUserNote:@"hello" forUser:42 completion:^(BOOL good, NSString *error){
		ok = good; said = error;
	}];
	answerP(c, @{@"@type" : @"error", @"code" : @(400),
				  @"message" : @"USER_NOT_FOUND"});
	XCTAssertFalse(ok);
	XCTAssertEqualObjects(said, @"Telegram refused that.");
}

#pragma mark - close friends

- (void)testCloseFriends_AnswersWithTheIdsTelegramHolds {
	TGClient *c = P();
	__block NSArray *ids = nil;
	[[TGProfileStore shared] closeFriendsWithCompletion:^(NSArray *users){ ids = users; }];
	answerP(c, @{@"@type" : @"users", @"total_count" : @(2),
				  @"user_ids" : @[@11, @12]});
	XCTAssertEqualObjects(ids, (@[@11, @12]));
}

- (void)testSetCloseFriends_WritesTheWholeList {
	TGClient *c = P();
	__block BOOL ok = NO;
	[[TGProfileStore shared] setCloseFriends:@[@11, @12] completion:^(BOOL good, NSString *error){
		ok = good;
	}];
	NSDictionary *r = lastP(c, @"setCloseFriends");
	XCTAssertEqualObjects(r[@"user_ids"], (@[@11, @12]));
	answerP(c, @{@"@type" : @"ok"});
	XCTAssertTrue(ok);
}

- (void)testSetCloseFriends_ANonContactIsRefusedWithTheReason {
	TGClient *c = P();
	__block NSString *said = nil;
	[[TGProfileStore shared] setCloseFriends:@[@11] completion:^(BOOL ok, NSString *error){ said = error; }];
	answerP(c, @{@"@type" : @"error", @"code" : @(400),
				  @"message" : @"USERS_TOO_FEW"});
	XCTAssertEqualObjects(said, @"Telegram refused that.");
}

#pragma mark - read-date privacy

- (void)testReadDateSettings_ReadsTheFlag {
	TGClient *c = P();
	__block BOOL show = NO;
	[[TGProfileStore shared] readDatePrivacySettingsWithCompletion:^(BOOL value){ show = value; }];
	answerP(c, plainP(@{@"@type" : @"readDatePrivacySettings",
						@"show_read_date" : @YES}));
	XCTAssertTrue(show);
}

- (void)testReadDateSettings_WritesTheWholeRecord {
	TGClient *c = P();
	[[TGProfileStore shared] setReadDateShown:NO completion:nil];
	NSDictionary *r = lastP(c, @"setReadDatePrivacySettings");
	XCTAssertEqualObjects(r[@"settings"][@"@type"], @"readDatePrivacySettings");
	XCTAssertEqualObjects(r[@"settings"][@"show_read_date"], @NO);
}

#pragma mark - suggestions

- (void)testSuggestBirthdate_SendsDayMonthAndOptionalYear {
	TGClient *c = P();
	[[TGProfileStore shared] suggestBirthdateDay:12 month:5 year:1990 forUser:42 completion:nil];
	NSDictionary *r = lastP(c, @"suggestUserBirthdate");
	XCTAssertEqualObjects(r[@"user_id"], @(42));
	XCTAssertEqualObjects(r[@"birthdate"][@"day"], @(12));
	XCTAssertEqualObjects(r[@"birthdate"][@"month"], @(5));
	XCTAssertEqualObjects(r[@"birthdate"][@"year"], @(1990));
}

- (void)testSuggestBirthdate_AYearOfZeroIsLeftOut {
	TGClient *c = P();
	[[TGProfileStore shared] suggestBirthdateDay:12 month:5 year:0 forUser:42 completion:nil];
	NSDictionary *r = lastP(c, @"suggestUserBirthdate");
	XCTAssertNil(r[@"birthdate"][@"year"]);
}

- (void)testSuggestProfilePhoto_SendsALocalPicture {
	TGClient *c = P();
	[[TGProfileStore shared] suggestProfilePhotoAtPath:@"/tmp/face.jpg" forUser:42 completion:nil];
	NSDictionary *r = lastP(c, @"suggestUserProfilePhoto");
	XCTAssertEqualObjects(r[@"user_id"], @(42));
	XCTAssertEqualObjects(r[@"photo"][@"@type"], @"inputChatPhotoStatic");
	XCTAssertEqualObjects(r[@"photo"][@"photo"][@"path"], @"/tmp/face.jpg");
}

- (void)testPersonalProfilePhoto_SetsThePictureOnlyThisAccountSees {
	TGClient *c = P();
	[[TGProfileStore shared] setPersonalProfilePhotoAtPath:@"/tmp/face.jpg" forUser:42 completion:nil];
	NSDictionary *r = lastP(c, @"setUserPersonalProfilePhoto");
	XCTAssertEqualObjects(r[@"user_id"], @(42));
	XCTAssertEqualObjects(r[@"photo"][@"photo"][@"path"], @"/tmp/face.jpg");
}

- (void)testPersonalProfilePhoto_ANilPathIsHowItIsRemoved {
	TGClient *c = P();
	[[TGProfileStore shared] setPersonalProfilePhotoAtPath:nil forUser:42 completion:nil];
	NSDictionary *r = lastP(c, @"setUserPersonalProfilePhoto");
	XCTAssertEqualObjects(r[@"photo"], [NSNull null]);
}

#pragma mark - the main tab

- (void)testMainProfileTab_ReadsTheTabNameTheScreenUses {
	TGClient *c = P();
	__block NSString *tab = nil;
	[[TGProfileStore shared] myMainProfileTabWithCompletion:^(NSString *name){ tab = name; }];
	answerP(c, plainP(@{@"@type" : @"userFullInfo",
						@"main_profile_tab" : @{@"@type" : @"profileTabMedia"}}));
	XCTAssertEqualObjects(tab, @"media");
}

- (void)testMainProfileTab_WritesTheSchemaType {
	TGClient *c = P();
	[[TGProfileStore shared] setMainProfileTab:@"voice" completion:nil];
	NSDictionary *r = lastP(c, @"setMainProfileTab");
	XCTAssertEqualObjects(r[@"main_profile_tab"][@"@type"], @"profileTabVoice");
}

#pragma mark - birthdays and support

- (void)testHideCloseBirthdays_SendsTheRequestAndClearsTheCachedList {
	TGClient *c = P();
	c.contactCloseBirthdays = @[@{@"userId" : @7}];
	__block BOOL ok = NO;
	[[TGProfileStore shared] hideContactCloseBirthdaysWithCompletion:^(BOOL good, NSString *error){
		ok = good;
	}];
	XCTAssertNotNil(lastP(c, @"hideContactCloseBirthdays"));
	answerP(c, @{@"@type" : @"ok"});
	XCTAssertTrue(ok);
	XCTAssertEqualObjects([TGProfileStore shared].contactCloseBirthdayUsers, @[]);
}

- (void)testSupportUser_AnswersWithTheAccountTelegramNames {
	TGClient *c = P();
	__block NSDictionary *user = nil;
	[[TGProfileStore shared] supportUserWithCompletion:^(NSDictionary *u, NSString *error){ user = u; }];
	answerP(c, plainP(@{@"@type" : @"user",
						@"id" : @(777000),
						@"first_name" : @"Telegram",
						@"last_name" : @"Support",
						@"usernames" : @{@"active_usernames" : @[@"TelegramSupport"]}}));
	XCTAssertEqualObjects(user[@"id"], @(777000));
	XCTAssertEqualObjects(user[@"name"], @"Telegram Support");
}

- (void)testSupportUser_ARefusalIsNotAnAccount {
	TGClient *c = P();
	__block NSString *error = nil;
	__block NSDictionary *user = @{};
	[[TGProfileStore shared] supportUserWithCompletion:^(NSDictionary *u, NSString *e){ user = u; error = e; }];
	answerP(c, @{@"@type" : @"error", @"code" : @(400),
				  @"message" : @"SUPPORT_UNAVAILABLE"});
	XCTAssertNil(user);
	XCTAssertEqualObjects(error, @"Telegram refused that.");
}

#pragma mark - accent colours

- (void)testAccentColors_TheSchemaPromisesZeroThroughSixBeforeAnyUpdate {
	TGClient *c = P();
	XCTAssertEqualObjects([[TGProfileStore shared] availableAccentColorIds], (@[@0, @1, @2, @3, @4, @5, @6]));
}

- (void)testAccentColors_AnUpdateReplacesTheOffer {
	TGClient *c = P();
	[c handleUpdate:@{@"@type" : @"updateAccentColors",
					  @"colors" : @[],
					  @"available_accent_color_ids" : @[@0, @7]}];
	XCTAssertEqualObjects([[TGProfileStore shared] availableAccentColorIds], (@[@0, @7]));
}

- (void)testAccountAccentColor_WritesTheIdAndNoEmoji {
	TGClient *c = P();
	[[TGProfileStore shared] setAccountAccentColor:5 backgroundEmojiId:0 completion:nil];
	NSDictionary *r = lastP(c, @"setAccentColor");
	XCTAssertEqualObjects(r[@"accent_color_id"], @(5));
	XCTAssertEqualObjects(r[@"background_custom_emoji_id"], @(0));
}

- (void)testProfileAccentColor_WritesTheProfileIdAndCanTurnItOff {
	TGClient *c = P();
	[[TGProfileStore shared] setAccountProfileAccentColor:-1 backgroundEmojiId:0 completion:nil];
	NSDictionary *r = lastP(c, @"setProfileAccentColor");
	XCTAssertEqualObjects(r[@"profile_accent_color_id"], @(-1));
	XCTAssertEqualObjects(r[@"profile_background_custom_emoji_id"], @(0));
}

- (void)testMyAccentColors_ReadsBothIdsFromGetMe {
	TGClient *c = P();
	__block NSInteger accent = -99, profile = -99;
	[[TGProfileStore shared] myAccentColorsWithCompletion:^(NSInteger a, NSInteger p){
		accent = a; profile = p;
	}];
	answerP(c, plainP(@{@"@type" : @"user", @"id" : @(1001),
						@"accent_color_id" : @(3),
						@"profile_accent_color_id" : @(4)}));
	XCTAssertEqual(accent, 3);
	XCTAssertEqual(profile, 4);
}

- (void)testMyAccentColours_ReadsTheBackgroundEmojiIdsToo {
	TGClient *c = P();
	__block NSInteger accent = -99, profile = -99;
	__block int64_t emoji = -1, profileEmoji = -1;
	[[TGProfileStore shared] myAccentColoursWithCompletion:^(NSInteger a, NSInteger p,
									   int64_t e, int64_t pe){
		accent = a; profile = p; emoji = e; profileEmoji = pe;
	}];
	// int64 ids arrive as strings over JSON; the read has to survive both.
	answerP(c, plainP(@{@"@type" : @"user", @"id" : @(1001),
						@"accent_color_id" : @(3),
						@"profile_accent_color_id" : @(4),
						@"background_custom_emoji_id" : @"521234567890",
						@"profile_background_custom_emoji_id" : @"531234567890"}));
	XCTAssertEqual(accent, 3);
	XCTAssertEqual(profile, 4);
	XCTAssertEqual(emoji, 521234567890LL);
	XCTAssertEqual(profileEmoji, 531234567890LL);
}

- (void)testAccountAccentColor_ForwardsTheBackgroundEmojiId {
	TGClient *c = P();
	[[TGProfileStore shared] setAccountAccentColor:5 backgroundEmojiId:521234567890 completion:nil];
	NSDictionary *r = lastP(c, @"setAccentColor");
	XCTAssertEqualObjects(r[@"accent_color_id"], @(5));
	XCTAssertEqualObjects(r[@"background_custom_emoji_id"], @(521234567890));
}

static void P_assertColour(UIColor *colour, int rgb) {
	XCTAssertNotNil(colour);
	CGFloat r = -1, g = -1, b = -1, a = -1;
	[colour getRed:&r green:&g blue:&b alpha:&a];
	XCTAssertTrue(fabs(r - ((rgb >> 16) & 0xFF) / 255.0) < 0.001);
	XCTAssertTrue(fabs(g - ((rgb >> 8) & 0xFF) / 255.0) < 0.001);
	XCTAssertTrue(fabs(b - (rgb & 0xFF) / 255.0) < 0.001);
}

- (void)testAccentColourForId_ReadsOneIntPerColour {
	TGClient *c = P();
	c.accentColors = @[@{@"id" : @(9), @"light_theme_colors" : @[@(0x1A2B3C), @(0x445566)]}];
	P_assertColour([[TGProfileStore shared] accentColourForId:9 profile:NO], 0x1A2B3C);
	XCTAssertNil([[TGProfileStore shared] accentColourForId:99 profile:NO]);
}

/// The swatch is split between a palette's colours, as official draws it;
/// it used to fill with the first one only.
- (void)testAccentColoursForId_EveryPaletteColour {
	TGClient *c = P();
	c.accentColors = @[@{@"id" : @(9), @"light_theme_colors" : @[@(0x1A2B3C), @(0x445566)]}];
	NSArray *two = [[TGProfileStore shared] accentColoursForId:9 profile:NO];
	XCTAssertEqual(two.count, (NSUInteger)2);
	P_assertColour(two[1], 0x445566);
	XCTAssertEqual([[TGProfileStore shared] accentColoursForId:3 profile:NO].count, (NSUInteger)1,
			@"a built-in colour is one disc");
	XCTAssertEqual([[TGProfileStore shared] accentColoursForId:99 profile:YES].count, (NSUInteger)0);

	// The swatches came out black: built-in name colours carry no list, and a
	// profile entry can come with an empty palette.
	c.accentColors = @[@{@"id" : @(1), @"built_in_accent_color_id" : @(1), @"light_theme_colors" : @[]}];
	P_assertColour([[TGProfileStore shared] accentColourForId:1 profile:NO], 0xEDA86C);
	c.profileAccentColors = @[@{@"id" : @(4), @"light_theme_colors" :
			@{@"palette_colors" : @[], @"background_colors" : @[@(0x334455)]}}];
	P_assertColour([[TGProfileStore shared] accentColourForId:4 profile:YES], 0x334455);
}

- (void)testAccentColourForId_TheFirstSevenAreNotInTheList {
	TGClient *c = P();
	c.accentColors = @[];
	P_assertColour([[TGProfileStore shared] accentColourForId:3 profile:NO], 0x7BC862);
}

- (void)testAccentColourForId_ProfileColoursAreNested {
	TGClient *c = P();
	c.profileAccentColors = @[@{@"id" : @(2), @"light_theme_colors" :
			@{@"palette_colors" : @[@(0x102030)], @"background_colors" : @[@(0xFFFFFF)]}}];
	P_assertColour([[TGProfileStore shared] accentColourForId:2 profile:YES], 0x102030);
	XCTAssertNil([[TGProfileStore shared] accentColourForId:3 profile:YES]);
}

- (void)testProfileCover_WornGiftBeatsTheProfileColour {
	TGClient *c = P();
	c.profileAccentColors = @[@{@"id" : @(2), @"light_theme_colors" :
			@{@"background_colors" : @[@(0x111111), @(0x222222)]}}];
	NSDictionary *cover = [[TGProfileStore shared] profileCoverForRecord:@{
		@"profile_accent_color_id" : @(2),
		@"profile_background_custom_emoji_id" : @"500",
		@"emoji_status" : @{@"type" : @{@"@type" : @"emojiStatusTypeUpgradedGift",
			@"model_custom_emoji_id" : @"600", @"symbol_custom_emoji_id" : @"700",
			@"backdrop_colors" : @{@"center_color" : @(0xAA0000),
				@"edge_color" : @(0x00BB00), @"symbol_color" : @(0)}}},
	} dark:NO];
	XCTAssertEqualObjects(cover[@"emojiId"], @(700), @"the gift's own symbol");
	P_assertColour(cover[@"topColour"], 0xAA0000);
	P_assertColour(cover[@"bottomColour"], 0x00BB00);
	P_assertColour(cover[@"symbolColour"], 0x000000);
}

- (void)testProfileCover_ProfileColourUsesBackgroundColoursOfTheTheme {
	TGClient *c = P();
	c.profileAccentColors = @[@{@"id" : @(2),
		@"light_theme_colors" : @{@"palette_colors" : @[@(0x010101)],
			@"background_colors" : @[@(0x111111), @(0x222222)]},
		@"dark_theme_colors" : @{@"background_colors" : @[@(0x333333)]}}];
	NSDictionary *record = @{@"profile_accent_color_id" : @(2),
		@"profile_background_custom_emoji_id" : @"500",
		@"emoji_status" : @{@"type" : @{@"@type" : @"emojiStatusTypeCustomEmoji",
			@"custom_emoji_id" : @"600"}}};
	NSDictionary *light = [[TGProfileStore shared] profileCoverForRecord:record dark:NO];
	P_assertColour(light[@"bottomColour"], 0x111111);
	P_assertColour(light[@"topColour"], 0x222222);
	XCTAssertEqualObjects(light[@"emojiId"], @(500));
	XCTAssertNil(light[@"symbolColour"]);
	NSDictionary *dark = [[TGProfileStore shared] profileCoverForRecord:record dark:YES];
	P_assertColour(dark[@"topColour"], 0x333333);
	P_assertColour(dark[@"bottomColour"], 0x333333);
}

- (void)testProfileCover_NameColoursFromAGiftAreNotACover {
	P().profileAccentColors = @[];
	NSDictionary *cover = [[TGProfileStore shared] profileCoverForRecord:@{
		@"profile_accent_color_id" : @(-1),
		@"upgraded_gift_colors" : @{@"symbol_custom_emoji_id" : @"900"}} dark:NO];
	XCTAssertEqual((int)cover.count, 0);
}

- (void)testAccentChoiceKeepingEmoji_ReadsThenWritesTheSameId {
	TGClient *c = P();
	[[TGProfileStore shared] setAccountAccentColorPreservingBackgroundEmoji:5 completion:nil];
	XCTAssertNotNil(lastP(c, @"getMe"));
	answerP(c, plainP(@{@"@type" : @"user", @"id" : @(1001),
						@"background_custom_emoji_id" : @(77),
						@"profile_background_custom_emoji_id" : @(88)}));
	NSDictionary *r = lastP(c, @"setAccentColor");
	XCTAssertEqualObjects(r[@"accent_color_id"], @(5));
	XCTAssertEqualObjects(r[@"background_custom_emoji_id"], @(77));
}

- (void)testProfileAccentChoiceKeepingEmoji_UsesTheProfileEmojiId {
	TGClient *c = P();
	[[TGProfileStore shared] setAccountProfileAccentColorPreservingBackgroundEmoji:5 completion:nil];
	XCTAssertNotNil(lastP(c, @"getMe"));
	answerP(c, plainP(@{@"@type" : @"user", @"id" : @(1001),
						@"background_custom_emoji_id" : @(77),
						@"profile_background_custom_emoji_id" : @(88)}));
	NSDictionary *r = lastP(c, @"setProfileAccentColor");
	XCTAssertEqualObjects(r[@"profile_accent_color_id"], @(5));
	XCTAssertEqualObjects(r[@"profile_background_custom_emoji_id"], @(88));
}

#pragma mark - birthdays and fields

- (void)testOwnBirthday_AYearOfZeroIsLeftOutOfSetBirthdate {
	TGClient *c = P();
	[[TGProfileStore shared] setBirthdayDay:12 month:5 year:0 completion:nil];
	NSDictionary *r = lastP(c, @"setBirthdate");
	XCTAssertEqualObjects(r[@"birthdate"][@"day"], @(12));
	XCTAssertEqualObjects(r[@"birthdate"][@"month"], @(5));
	XCTAssertNil(r[@"birthdate"][@"year"]);
}

- (void)testOwnBioLength_ReadsTheServerOption {
	TGClient *c = P();
	__block NSInteger max = 0;
	[[TGProfileStore shared] bioLengthMaxWithCompletion:^(NSInteger value){ max = value; }];
	NSDictionary *r = lastP(c, @"getOption");
	XCTAssertEqualObjects(r[@"name"], @"bio_length_max");
	answerP(c, plainP(@{@"@type" : @"optionValueInteger", @"value" : @"70"}));
	XCTAssertEqual(max, 70);
}

- (void)testBirthdayPrivacy_ReadsAndWritesShowBirthdate {
	TGClient *c = P();
	__block NSString *rule = nil;
	[[TGProfileStore shared] privacyRule:@"ShowBirthdate" completion:^(NSString *value){ rule = value; }];
	NSDictionary *asked = lastP(c, @"getUserPrivacySettingRules");
	XCTAssertEqualObjects(asked[@"setting"][@"@type"],
						  @"userPrivacySettingShowBirthdate");
	answerP(c, plainP(@{@"@type" : @"userPrivacySettingRules",
						@"rules" : @[@{@"@type" : @"userPrivacySettingRuleAllowContacts"}]}));
	XCTAssertEqualObjects(rule, @"contacts");

	[[TGSettingsStore shared] setPrivacyRule:@"ShowBirthdate" to:@"everybody"];
	// The write reads the list first, so the exceptions survive it.
	XCTAssertNotNil(lastP(c, @"getUserPrivacySettingRules"));
	answerP(c, plainP(@{@"@type" : @"userPrivacySettingRules",
						@"rules" : @[@{@"@type" : @"userPrivacySettingRuleRestrictChatMembers",
									   @"chat_ids" : @[@(-100)]},
									 @{@"@type" : @"userPrivacySettingRuleAllowCloseFriends"},
									 @{@"@type" : @"userPrivacySettingRuleAllowContacts"}]}));
	NSDictionary *written = lastP(c, @"setUserPrivacySettingRules");
	XCTAssertEqualObjects(written[@"setting"][@"@type"],
						  @"userPrivacySettingShowBirthdate");
	NSArray *rules = written[@"rules"][@"rules"];
	XCTAssertEqual(rules.count, (NSUInteger)3);
	XCTAssertEqualObjects(rules[0][@"@type"], @"userPrivacySettingRuleRestrictChatMembers");
	XCTAssertEqualObjects(rules[1][@"@type"], @"userPrivacySettingRuleAllowCloseFriends");
	XCTAssertEqualObjects(rules[2][@"@type"], @"userPrivacySettingRuleAllowAll");
}

/// Groups share the lists with people, by their negative ids, and are written
/// back as a rule of their own.
- (void)testPrivacyExceptions_HoldGroups {
	TGClient *c = P();
	__block NSArray *allowed = nil;
	[[TGSettingsStore shared] privacyRuleDetails:@"ShowStatus"
			completion:^(NSString *type, NSArray *allow, NSArray *restrict, NSArray *categories){ allowed = allow; }];
	answerP(c, plainP(@{@"@type" : @"userPrivacySettingRules",
						@"rules" : @[@{@"@type" : @"userPrivacySettingRuleAllowChatMembers", @"chat_ids" : @[@(-100)]},
									 @{@"@type" : @"userPrivacySettingRuleAllowUsers", @"user_ids" : @[@7]},
									 @{@"@type" : @"userPrivacySettingRuleRestrictAll"}]}));
	XCTAssertEqualObjects(allowed, (@[@(-100), @7]));
	[[TGSettingsStore shared] setPrivacyRule:@"ShowStatus" type:@"nobody" allowUserIds:allowed
			restrictUserIds:@[@(-200)] category:nil allowed:NO completion:nil];
	answerP(c, plainP(@{@"@type" : @"userPrivacySettingRules",
						@"rules" : @[@{@"@type" : @"userPrivacySettingRuleAllowChatMembers", @"chat_ids" : @[@(-100)]}]}));
	NSArray *rules = lastP(c, @"setUserPrivacySettingRules")[@"rules"][@"rules"];
	XCTAssertEqual(rules.count, (NSUInteger)4);
	XCTAssertEqualObjects(rules[0][@"user_ids"], @[@7]);
	XCTAssertEqualObjects(rules[1][@"chat_ids"], @[@(-100)]);
	XCTAssertEqualObjects(rules[2][@"@type"], @"userPrivacySettingRuleRestrictChatMembers");
}

/// A failed read must not go on to write a catch-all over the real list.
- (void)testPrivacyWrite_FailedReadWritesNothing {
	TGClient *c = P();
	__block BOOL ok = YES;
	[[TGSettingsStore shared] setPrivacyRule:@"ShowStatus" to:@"nobody" completion:^(BOOL written, NSString *error){
		ok = written;
	}];
	XCTAssertNotNil(lastP(c, @"getUserPrivacySettingRules"));
	answerP(c, plainP(@{@"@type" : @"error", @"code" : @(500), @"message" : @"TIMEOUT"}));
	XCTAssertFalse(ok);
	XCTAssertNil(lastP(c, @"setUserPrivacySettingRules"));
}

/// A blocked user this session never loaded used to come back with an empty
/// name, a blank row on the screen; the list now asks for the user first.
- (void)testBlockedUsers_AskForUnknownNamesBeforeAnswering {
	TGClient *c = P();
	__block NSArray *rows = nil;
	[[TGSettingsStore shared] blockedUsersWithCompletion:^(NSArray *users){ rows = users; }];
	answerP(c, plainP(@{@"@type" : @"messageSenders", @"total_count" : @(2),
						@"senders" : @[@{@"@type" : @"messageSenderUser", @"user_id" : @(77)},
									   @{@"@type" : @"messageSenderUser", @"user_id" : @(78)}]}));
	XCTAssertNil(rows, @"no answer while a name is still unknown");
	answerP(c, plainP(@{@"@type" : @"user", @"id" : @(78), @"first_name" : @"Ann",
						@"last_name" : @""}));
	XCTAssertNil(rows);
	NSDictionary *first = nil;
	for (NSData *d in c.outbox)
		if ([decodeP(d)[@"@type"] isEqualToString:@"getUser"] &&
				[decodeP(d)[@"user_id"] longLongValue] == 77)
			first = decodeP(d);
	XCTAssertNotNil(first);
	NSMutableDictionary *reply = [plainP(@{@"@type" : @"user", @"id" : @(77),
			@"first_name" : @"", @"last_name" : @""}) mutableCopy];
	reply[@"@extra"] = first[@"@extra"];
	[c handleUpdate:reply];
	XCTAssertEqual(rows.count, (NSUInteger)2);
	XCTAssertEqualObjects(rows[0][@"name"], @"Deleted Account");
	XCTAssertEqualObjects(rows[1][@"name"], @"Ann");
}

#pragma mark - the sharing theme

- (void)testShareThemeBackdrops_ListsTheIdsAndNames {
	TGClient *c = P();
	__block NSArray *backdrops = nil;
	[[TGProfileStore shared] profileShareThemeBackdropsWithCompletion:^(NSArray *rows, NSString *error){
		backdrops = rows;
	}];
	answerP(c, plainP(@{@"@type" : @"profileShareThemeBackdrops",
						@"backdrops" : @[
							@{@"@type" : @"profileShareThemeBackdrop",
							  @"id" : @(9), @"name" : @"Night",
							  @"colors" : @{@"@type" : @"upgradedGiftBackdropColors"}},
							@{@"@type" : @"profileShareThemeBackdrop",
							  @"id" : @(10), @"name" : @"Dawn",
							  @"colors" : @{@"@type" : @"upgradedGiftBackdropColors"}}]}));
	XCTAssertEqual(backdrops.count, 2);
	XCTAssertEqualObjects(backdrops[1][@"name"], @"Dawn");
	XCTAssertEqualObjects(backdrops[0][@"id"], @(9));
}

- (void)testShareThemeBackdrops_ARefusalCarriesTheSentence {
	TGClient *c = P();
	__block NSString *said = nil;
	[[TGProfileStore shared] profileShareThemeBackdropsWithCompletion:^(NSArray *rows, NSString *error){
		said = error;
	}];
	answerP(c, @{@"@type" : @"error", @"code" : @(400),
				  @"message" : @"BACKDROPS_UNAVAILABLE"});
	XCTAssertEqualObjects(said, @"Telegram refused that.");
}

- (void)testShareTheme_WritesTheBackdropAndAnEmoji {
	TGClient *c = P();
	[[TGProfileStore shared] setProfileShareThemeForChat:77 backdropId:9 completion:nil];
	NSDictionary *r = lastP(c, @"setProfileShareTheme");
	XCTAssertEqualObjects(r[@"chat_id"], @(77));
	XCTAssertEqualObjects(r[@"theme"][@"@type"], @"inputProfileShareThemeEmoji");
	XCTAssertEqualObjects(r[@"theme"][@"background_backdrop_id"], @(9));
	XCTAssertEqualObjects(r[@"theme"][@"use_default_background"], @NO);
	XCTAssertEqual([r[@"theme"][@"emojis"] count], 1);
}

- (void)testShareTheme_ACollectibleIsSentByItsReceivedId {
	TGClient *c = P();
	[[TGProfileStore shared] setProfileShareThemeForChat:77 gift:@"g5" completion:nil];
	NSDictionary *r = lastP(c, @"setProfileShareTheme");
	XCTAssertEqualObjects(r[@"theme"], (@{@"@type" : @"inputProfileShareThemeUpgradedGift", @"received_gift_id" : @"g5"}));
}

- (void)testQRTheme_ACollectibleGivesItsColoursAndSymbol {
	TGClient *c = P();
	__block NSDictionary *theme = nil;
	[[TGProfileStore shared] qrThemeOfUser:7 completion:^(NSDictionary *t){ theme = t; }];
	answerP(c, plainP(@{@"@type" : @"userFullInfo", @"share_theme" : @{@"@type" : @"profileShareThemeUpgradedGift", @"gift" : @{
			@"symbol" : @{@"sticker" : @{@"full_type" : @{@"custom_emoji_id" : @"55"}}},
			@"backdrop" : @{@"colors" : @{@"center_color" : @1, @"edge_color" : @2, @"symbol_color" : @3, @"text_color" : @4}}}}}));
	XCTAssertEqualObjects(theme[@"emojis"], @[@55]);
	XCTAssertEqualObjects(theme[@"tinted"], @YES);
}

- (void)testTitleForChat_KnowsAChatOutsideTheLists {
	TGClient *c = P();
	c.chatsById[@(-100500)] = [@{@"id" : @(-100500), @"title" : @"Telegram News"} mutableCopy];
	XCTAssertEqualObjects([c titleForChat:-100500], @"Telegram News");
}

- (void)testUnfollowedChannel_IsKnownAndInNeitherList {
	TGClient *c = P();
	NSArray *listed = c.chats, *archived = c.archivedChats;
	c.chatsById[@(-100500)] = [@{@"id" : @(-100500), @"isChannel" : @YES} mutableCopy];
	c.chats = @[];
	c.archivedChats = @[];
	XCTAssertTrue([[TGMessageStore shared] isUnfollowedChannel:-100500]);
	XCTAssertTrue(![[TGMessageStore shared] isUnfollowedChannel:-100501], @"a chat nobody named");
	c.archivedChats = @[@{@"id" : @(-100500)}];
	XCTAssertTrue(![[TGMessageStore shared] isUnfollowedChannel:-100500], @"followed, archived");
	c.chats = listed;
	c.archivedChats = archived;
}

- (void)testDirectMessagesTopic_AnOfferGoesInTheOptions {
	TGClient *c = P();
	NSDictionary *offer = @{@"@type" : @"inputSuggestedPostInfo", @"send_date" : @0};
	[[TGMessageStore shared] sendText:@"Post" toDirectMessagesTopic:9 inChat:-77 offer:offer completion:nil];
	NSDictionary *r = lastP(c, @"sendMessage");
	XCTAssertEqualObjects(r[@"topic_id"][@"direct_messages_chat_topic_id"], @9);
	XCTAssertEqualObjects(r[@"options"][@"suggested_post_info"], offer);
	[[TGMessageStore shared] sendText:@"Hi" toDirectMessagesTopic:9 inChat:-77 offer:nil completion:nil];
	XCTAssertTrue(lastP(c, @"sendMessage")[@"options"] == nil);
}

- (void)testStoryMusic_GoesByItsFileToTheProfileOrSavedMessages {
	TGClient *c = P();
	NSDictionary *music = @{@"title" : @"Song", @"performer" : @"Band", @"fileId" : @5, @"duration" : @30};
	[[TGProfileStore shared] saveStoryMusic:music toProfile:YES completion:nil];
	XCTAssertEqualObjects(lastP(c, @"addProfileAudio")[@"audio"][@"audio"][@"id"], @5);
	[[TGProfileStore shared] saveStoryMusic:music toProfile:NO completion:nil];
	NSDictionary *r = lastP(c, @"sendMessage");
	XCTAssertEqualObjects(r[@"chat_id"], @1001);
	XCTAssertEqualObjects(r[@"input_message_content"][@"audio"][@"title"], @"Song");
}

- (void)testMessageCounts_OneRequestForEveryTab {
	TGClient *c = P();
	__block NSArray *counts = nil;
	[[TGProfileStore shared] messageCountsInChat:-77 topic:7
			filters:@[@"searchMessagesFilterAudio", @"searchMessagesFilterUrl"]
			completion:^(NSArray *got){ counts = got; }];
	NSDictionary *r = lastP(c, @"getChatMessageCounts");
	XCTAssertEqualObjects(r[@"topic_id"][@"forum_topic_id"], @7);
	XCTAssertEqualObjects(r[@"filters"][1][@"@type"], @"searchMessagesFilterUrl");
	answerP(c, plainP(@{@"@type" : @"chatMessageCounts", @"counts" : @[@4, @0]}));
	XCTAssertEqualObjects(counts, (@[@4, @0]));
}

- (void)testShareTheme_DefaultIsANullTheme {
	TGClient *c = P();
	[[TGProfileStore shared] clearProfileShareThemeForChat:77 completion:nil];
	NSDictionary *r = lastP(c, @"setProfileShareTheme");
	XCTAssertEqualObjects(r[@"chat_id"], @(77));
	XCTAssertEqualObjects(r[@"theme"], [NSNull null]);
}

- (void)testCloseBirthdayUpdate_KeepsTheRowsThePrivacyPageCounts {
	TGClient *c = P();
	[c handleUpdate:plainP(@{@"@type" : @"updateContactCloseBirthdays",
							 @"close_birthday_users" : @[
								 @{@"@type" : @"closeBirthdayUser",
								   @"user_id" : @(7),
								   @"birthdate" : @{@"@type" : @"birthdate",
													@"day" : @(3),
													@"month" : @(4),
													@"year" : @(0)}}]})];
	XCTAssertEqual([TGProfileStore shared].contactCloseBirthdayUsers.count, 1);
	XCTAssertEqualObjects([TGProfileStore shared].contactCloseBirthdayUsers[0][@"userId"], @(7));
}

#pragma mark - profile full info (wave 1)

static NSDate *PGDate(NSInteger year, NSInteger month, NSInteger day) {
	NSCalendar *cal = [NSCalendar currentCalendar];
	NSDateComponents *c = [[NSDateComponents alloc] init];
	c.year = year; c.month = month; c.day = day;
	return [cal dateFromComponents:c];
}

- (void)testBirthdayText_IncludesTheYearAndAge {
	NSString *text = TGProfileBirthdayText(5, 3, 1990, PGDate(2026, 7, 1));
	XCTAssertEqualObjects(text, @"March 5, 1990 (36 years old)");
}

- (void)testBirthdayText_AYearOfZeroDropsTheAge {
	NSString *text = TGProfileBirthdayText(5, 3, 0, PGDate(2026, 7, 1));
	XCTAssertEqualObjects(text, @"March 5");
}

- (void)testBirthdayText_TodayKeepsTheDateAndAge {
	NSString *text = TGProfileBirthdayText(1, 7, 1990, PGDate(2026, 7, 1));
	// The label says it is today (UserInfo.BirthdayToday); the date was lost.
	XCTAssertEqualObjects(text, @"July 1, 1990 (36 years old)");
	XCTAssertTrue(TGProfileBirthdayIsToday(1, 7, PGDate(2026, 7, 1)));
	XCTAssertFalse(TGProfileBirthdayIsToday(2, 7, PGDate(2026, 7, 1)));
}

- (void)testBirthdayText_NoDayMeansNoRow {
	XCTAssertNil(TGProfileBirthdayText(0, 3, 1990, PGDate(2026, 7, 1)));
}

- (void)testFirstUsername_AnEmptyArrayIsNilNotACrash {
	XCTAssertNil(TGFirstUsername(plainP(@{@"usernames" : @{@"active_usernames" : @[]}})));
	XCTAssertEqualObjects(TGFirstUsername(plainP(@{@"usernames" : @{@"active_usernames" : @[@"alice"]}})), @"alice");
	XCTAssertEqualObjects(TGFirstUsername(@{@"username" : @"bob"}), @"bob");
	XCTAssertEqualObjects(TGFirstUsername(@{@"username" : @"bob", @"usernames" : @{@"active_usernames" : @[]}}), @"bob");
	XCTAssertNil(TGFirstUsername(@{}));
}

- (void)testUserProfile_CarriesTheBlockFlagSoOneRequestServesBoth {
	TGClient *c = P();
	__block NSDictionary *info = nil;
	[[TGProfileStore shared] userProfile:42 completion:^(NSDictionary *i){ info = i; }];
	answerP(c, plainP(@{@"@type" : @"userFullInfo",
						@"block_list" : @{@"@type" : @"blockListMain"},
						@"bio" : @{@"@type" : @"formattedText", @"text" : @"hi"},
						@"business_info" : @{
							@"location" : @{@"address" : @"123 Main St"}
						},
						@"bot_info" : @{
							@"short_description" : @"I am a helper bot"
						}}));
	XCTAssertEqualObjects(info[@"isBlocked"], @YES);
	XCTAssertEqualObjects(info[@"bio"], @"hi");
	XCTAssertEqualObjects(info[@"businessLocation"], @"123 Main St");
	XCTAssertEqualObjects(info[@"botDescription"], @"I am a helper bot");
}

- (void)testUserProfile_FlattensTheFirstProfileAudio {
	TGClient *c = P();
	__block NSDictionary *info = nil;
	[[TGProfileStore shared] userProfile:42 completion:^(NSDictionary *i){ info = i; }];
	answerP(c, plainP(@{@"@type" : @"userFullInfo",
						// td_api.tl: first_profile_audio:audio, with the file under "audio".
						@"first_profile_audio" : @{
							@"@type" : @"audio", @"title" : @"Track", @"performer" : @"Artist",
							@"duration" : @(125),
							@"audio" : @{@"@type" : @"file", @"id" : @(99)},
							@"album_cover_thumbnail" : @{
								@"@type" : @"thumbnail", @"file" : @{@"@type" : @"file", @"id" : @(7)}}}}));
	XCTAssertEqualObjects(info[@"firstProfileAudio"][@"fileId"], @(99));
	XCTAssertEqualObjects(info[@"firstProfileAudio"][@"title"], @"Track");
	XCTAssertEqualObjects(info[@"firstProfileAudio"][@"performer"], @"Artist");
	XCTAssertEqualObjects(info[@"firstProfileAudio"][@"albumCoverId"], @(7));
}

- (void)testUserProfile_ReadsThePersonalChannelId {
	TGClient *c = P();
	__block NSDictionary *info = nil;
	[[TGProfileStore shared] userProfile:42 completion:^(NSDictionary *i){ info = i; }];
	answerP(c, plainP(@{@"@type" : @"userFullInfo", @"personal_chat_id" : @(88)}));
	XCTAssertEqualObjects(info[@"personalChatId"], @(88));
}

- (void)testUserProfile_NoPersonalChannelIsZero {
	TGClient *c = P();
	__block NSDictionary *info = nil;
	[[TGProfileStore shared] userProfile:42 completion:^(NSDictionary *i){ info = i; }];
	answerP(c, plainP(@{@"@type" : @"userFullInfo"}));
	XCTAssertEqualObjects(info[@"personalChatId"], @(0));
}

- (void)testMediaPageAppending_DropsTheRowThePreviousPageEndedWith {
	NSArray *first = @[@{@"id" : @(9)}, @{@"id" : @(8)}];
	NSArray *second = @[@{@"id" : @(8)}, @{@"id" : @(7)}];
	NSArray *joined = TGMediaPageAppending(first, second);
	XCTAssertEqual(joined.count, (NSUInteger)3);
	XCTAssertEqualObjects([joined valueForKey:@"id"], (@[@9, @8, @7]));
}

- (void)testChatProfile_ReadsTheOnlineCountFromTheCachedRow {
	TGClient *c = P();
	c.chatsById[@(77)] = [@{@"onlineMembers" : @(5)} mutableCopy];
	__block NSDictionary *got = nil;
	[c chatProfile:77 completion:^(NSDictionary *info){ got = info; }];
	answerP(c, plainP(@{@"@type" : @"chat",
						@"id" : @(77),
						@"type" : @{@"@type" : @"chatTypeSupergroup", @"supergroup_id" : @(9)}}));
	answerP(c, plainP(@{@"@type" : @"supergroup",
						@"verification_status" : @{@"@type" : @"verificationStatus",
												   @"is_verified" : @YES}}));
	answerP(c, plainP(@{@"@type" : @"supergroupFullInfo",
						@"member_count" : @(12),
						@"description" : @"about",
						@"invite_link" : @{@"@type" : @"chatInviteLink",
										   @"invite_link" : @"t.me/x"}}));
	XCTAssertEqualObjects(got[@"online"], @(5));
	XCTAssertEqualObjects(got[@"members"], @(12));
	XCTAssertEqualObjects(got[@"verified"], @YES);
}

- (void)testChatProfile_ChannelWithDirectMessages {
	TGClient *c = P();
	__block NSDictionary *got = nil;
	[c chatProfile:88 completion:^(NSDictionary *info){ got = info; }];
	answerP(c, plainP(@{@"@type" : @"chat",
						@"id" : @(88),
						@"type" : @{@"@type" : @"chatTypeSupergroup", @"supergroup_id" : @(10)}}));
	answerP(c, plainP(@{@"@type" : @"supergroup",
						@"has_direct_messages_group" : @YES,
						@"is_administered_direct_messages_group" : @YES}));
	answerP(c, plainP(@{@"@type" : @"supergroupFullInfo",
						@"direct_messages_chat_id" : @(-100999)}));
	XCTAssertEqualObjects(got[@"directMessagesChatId"], @(-100999));
	XCTAssertEqualObjects(got[@"hasDirectMessages"], @YES);
	XCTAssertEqualObjects(got[@"canManageDirectMessages"], @YES);
}

- (void)testMessageCountForFilter_SendsTheTabFilter {
	TGClient *c = P();
	__block NSInteger count = -1;
	[c messageCountInChat:77 filter:@"searchMessagesFilterAudio"
			   completion:^(NSInteger n){ count = n; }];
	NSDictionary *r = lastP(c, @"getChatMessageCount");
	XCTAssertEqualObjects(r[@"filter"][@"@type"], @"searchMessagesFilterAudio");
	XCTAssertTrue(r[@"topic_id"] == nil);
	answerP(c, plainP(@{@"@type" : @"count", @"count" : @(9)}));
	XCTAssertEqual(count, 9);
}

#pragma mark - cached emoji status accessors

- (void)testEmojiStatusIdForUser_ReadsFromRawUserCache {
	TGClient *c = P();
	c.rawUsersById[@(42)] = @{
		@"id" : @(42),
		@"emoji_status" : @{
			@"@type" : @"emojiStatus",
			@"type" : @{
				@"@type" : @"emojiStatusTypeCustomEmoji",
				@"custom_emoji_id" : @(999888),
			},
		},
	};
	XCTAssertEqual([c emojiStatusIdForUser:42], 999888LL);
}

- (void)testEmojiStatusIdForUser_UpgradedGift {
	TGClient *c = P();
	c.rawUsersById[@(43)] = @{
		@"id" : @(43),
		@"emoji_status" : @{
			@"@type" : @"emojiStatus",
			@"type" : @{
				@"@type" : @"emojiStatusTypeUpgradedGift",
				@"model_custom_emoji_id" : @(777666),
			},
		},
	};
	XCTAssertEqual([c emojiStatusIdForUser:43], 777666LL);
}

- (void)testEmojiStatusIdForUser_MissingOrZero {
	TGClient *c = P();
	XCTAssertEqual([c emojiStatusIdForUser:99], 0LL);
	XCTAssertEqual([c emojiStatusIdForUser:0], 0LL);
	XCTAssertEqual([c emojiStatusIdForUser:-5], 0LL);
}

- (void)testEmojiStatusIdForChat_ReadsFromChatsById {
	TGClient *c = P();
	c.chatsById[@(100)] = [@{@"id" : @(100), @"emojiStatusId" : @(555444)} mutableCopy];
	XCTAssertEqual([c emojiStatusIdForChat:100], 555444LL);
	XCTAssertEqual([c emojiStatusIdForChat:200], 0LL);
	XCTAssertEqual([c emojiStatusIdForChat:0], 0LL);
}

- (void)testEmojiStatusIdForChat_SavedMessagesHasNoBadge {
	TGClient *c = P();
	c.chatsById[@(101)] = [@{@"id" : @(101), @"isSaved" : @YES, @"emojiStatusId" : @(555444)} mutableCopy];
	XCTAssertEqual([c emojiStatusIdForChat:101], 0LL);
}

#pragma mark - gifts

- (void)testGiftsForOwner_UserSenderRequestShape {
	TGClient *c = P();
	NSDictionary *owner = @{@"@type" : @"messageSenderUser", @"user_id" : @(42)};
	[[TGProfileStore shared] giftsForOwner:owner offset:@"" completion:nil];
	NSDictionary *r = lastP(c, @"getReceivedGifts");
	XCTAssertEqualObjects(r[@"owner_id"][@"@type"], @"messageSenderUser");
	XCTAssertEqualObjects(r[@"owner_id"][@"user_id"], @(42));
	XCTAssertEqualObjects(r[@"offset"], @"");
	XCTAssertEqualObjects(r[@"limit"], @(50));
}

- (void)testGiftsForOwner_ChatSenderRequestShape {
	TGClient *c = P();
	NSDictionary *owner = @{@"@type" : @"messageSenderChat", @"chat_id" : @(-100555)};
	[[TGProfileStore shared] giftsForOwner:owner offset:@"page_2" completion:nil];
	NSDictionary *r = lastP(c, @"getReceivedGifts");
	XCTAssertEqualObjects(r[@"owner_id"][@"@type"], @"messageSenderChat");
	XCTAssertEqualObjects(r[@"owner_id"][@"chat_id"], @(-100555));
	XCTAssertEqualObjects(r[@"offset"], @"page_2");
	XCTAssertEqualObjects(r[@"limit"], @(50));
}

- (void)testGiftsForOwner_ParsesPagingAndGifts {
	TGClient *c = P();
	__block NSArray *receivedGifts = nil;
	__block NSString *receivedNext = nil;
	__block NSInteger receivedTotal = -1;
	NSDictionary *owner = @{@"@type" : @"messageSenderUser", @"user_id" : @(42)};
	[[TGProfileStore shared] giftsForOwner:owner offset:@"" completion:^(NSArray *gifts, NSString *nextOffset, NSInteger totalCount){
		receivedGifts = gifts;
		receivedNext = nextOffset;
		receivedTotal = totalCount;
	}];
	NSDictionary *reply = @{
		@"@type" : @"receivedGifts",
		@"total_count" : @(120),
		@"next_offset" : @"next_abc",
		@"gifts" : @[
			@{
				@"@type" : @"receivedGift",
				@"received_gift_id" : @"rg1",
				@"gift" : @{
					@"@type" : @"sentGiftRegular",
					@"gift" : @{
						@"id" : @(10),
						@"star_count" : @(5),
					},
				},
			},
		],
	};
	answerP(c, plainP(reply));
	XCTAssertEqual(receivedTotal, 120);
	XCTAssertEqualObjects(receivedNext, @"next_abc");
	XCTAssertEqual(receivedGifts.count, 1);
	XCTAssertEqualObjects(receivedGifts[0][@"receivedGiftId"], @"rg1");
}

- (void)testGiftsForUser_ForwardsToUserSender {
	TGClient *c = P();
	__block NSArray *receivedGifts = nil;
	[[TGAccountStore shared] giftsForUser:77 completion:^(NSArray *gifts){
		receivedGifts = gifts;
	}];
	NSDictionary *r = lastP(c, @"getReceivedGifts");
	XCTAssertEqualObjects(r[@"owner_id"][@"@type"], @"messageSenderUser");
	XCTAssertEqualObjects(r[@"owner_id"][@"user_id"], @(77));
	XCTAssertEqualObjects(r[@"limit"], @(50));
	NSDictionary *reply = @{
		@"@type" : @"receivedGifts",
		@"total_count" : @(1),
		@"next_offset" : @"",
		@"gifts" : @[
			@{
				@"@type" : @"receivedGift",
				@"received_gift_id" : @"rg_u77",
			},
		],
	};
	answerP(c, plainP(reply));
	XCTAssertEqual(receivedGifts.count, 1);
	XCTAssertEqualObjects(receivedGifts[0][@"receivedGiftId"], @"rg_u77");
}

@end
