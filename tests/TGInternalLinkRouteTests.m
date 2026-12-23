// TGInternalLinkRouteTests.m - where an in-app link opens, from TDLib's
// InternalLinkType (official TelegramUI OpenResolvedUrl.swift).
#import "TGTestRunner.h"
#import "TGInternalLinkRoute.h"

@interface TGInternalLinkRouteTests : XCTestCase @end

@implementation TGInternalLinkRouteTests

- (void)testWebAppLinks_NameTheBotTheAppAndTheParameter {
	NSDictionary *main = TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeMainWebApp",
			@"bot_username" : @"shop", @"start_parameter" : @"a"});
	XCTAssertEqualObjects(main, (@{@"route" : @"webApp", @"botUsername" : @"shop",
			@"shortName" : @"", @"startParameter" : @"a", @"mode" : @"fullSize"}));
	NSDictionary *app = TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeWebApp",
			@"bot_username" : @"shop", @"web_app_short_name" : @"cart",
			@"mode" : @{@"@type" : @"webAppOpenModeCompact"}});
	XCTAssertEqualObjects(app[@"mode"], @"compact");
	XCTAssertEqualObjects(app[@"shortName"], @"cart");
	XCTAssertNil(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeWebApp"}));
}

- (void)testInstantView_CarriesTheFallback {
	NSDictionary *route = TGInternalLinkRoute(@{ @"@type" : @"internalLinkTypeInstantView",
			@"url" : @"https://t.me/iv?url=x", @"fallback_url" : @"https://example.com/x" });
	XCTAssertEqualObjects(route[@"route"], @"instantView");
	XCTAssertEqualObjects(route[@"fallback"], @"https://example.com/x");
}

- (void)testStory_PosterAndId {
	NSDictionary *route = TGInternalLinkRoute(@{ @"@type" : @"internalLinkTypeStory",
			@"story_poster_username" : @"durov", @"story_id" : @(12) });
	XCTAssertEqualObjects(route[@"route"], @"story");
	XCTAssertEqualObjects(route[@"username"], @"durov");
	XCTAssertEqualObjects(route[@"storyId"], @12);
	XCTAssertNil(TGInternalLinkRoute(@{ @"@type" : @"internalLinkTypeStory",
			@"story_poster_username" : @"durov", @"story_id" : @(0) }));
}

- (void)testLiveStory_OpensThePostersStories {
	NSDictionary *route = TGInternalLinkRoute(@{ @"@type" : @"internalLinkTypeLiveStory",
			@"story_poster_username" : @"news" });
	XCTAssertEqualObjects(route[@"route"], @"story");
	XCTAssertEqualObjects(route[@"storyId"], @0);
}

- (void)testDirectMessages_ChannelUsername {
	NSDictionary *route = TGInternalLinkRoute(@{ @"@type" : @"internalLinkTypeDirectMessagesChat",
			@"channel_username" : @"shop" });
	XCTAssertEqualObjects(route[@"route"], @"directMessages");
	XCTAssertEqualObjects(route[@"username"], @"shop");
}

- (void)testSettings_SectionToPage {
	NSDictionary *privacy = TGInternalLinkRoute(@{ @"@type" : @"internalLinkTypeSettings",
			@"section" : @{ @"@type" : @"settingsSectionPrivacyAndSecurity", @"subsection" : @"" } });
	XCTAssertEqualObjects(privacy[@"page"], @"privacy");
	NSDictionary *devices = TGInternalLinkRoute(@{ @"@type" : @"internalLinkTypeSettings",
			@"section" : @{ @"@type" : @"settingsSectionDevices", @"subsection" : @"" } });
	XCTAssertEqualObjects(devices[@"page"], @"sessions");
	NSDictionary *premium = TGInternalLinkRoute(@{ @"@type" : @"internalLinkTypeSettings",
			@"section" : @{ @"@type" : @"settingsSectionPremium" } });
	XCTAssertEqualObjects(premium[@"page"], @"root");
}

- (void)testSettings_NewSectionsToTheirPages {
	NSDictionary *(^route)(NSString *) = ^(NSString *section){
		return TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeSettings",
				@"section" : @{@"@type" : section, @"subsection" : @""}});
	};
	XCTAssertEqualObjects(route(@"settingsSectionMyStars")[@"page"], @"stars");
	XCTAssertEqualObjects(route(@"settingsSectionBusiness")[@"page"], @"business");
	XCTAssertEqualObjects(route(@"settingsSectionInAppBrowser")[@"page"], @"data");
	XCTAssertEqualObjects(route(@"settingsSectionPrivacyPolicy")[@"page"], @"privacyPolicy");
	XCTAssertEqualObjects(route(@"settingsSectionFaq")[@"page"], @"faq");
	XCTAssertEqualObjects(route(@"settingsSectionQrCode")[@"page"], @"qrCode");
}

- (void)testPages_ContactsCallsProfile {
	NSDictionary *contacts = TGInternalLinkRoute(@{ @"@type" : @"internalLinkTypeContactsPage",
			@"section" : @"new" });
	XCTAssertEqualObjects(contacts[@"name"], @"contacts");
	XCTAssertEqualObjects(contacts[@"section"], @"new");
	XCTAssertEqualObjects(TGInternalLinkRoute(@{ @"@type" : @"internalLinkTypeCallsPage",
			@"section" : @"" })[@"name"], @"calls");
	XCTAssertEqualObjects(TGInternalLinkRoute(@{ @"@type" : @"internalLinkTypeMyProfilePage",
			@"section" : @"" })[@"name"], @"profile");
}

- (void)testOtherTypesKeepTheOldPath {
	XCTAssertNil(TGInternalLinkRoute(@{ @"@type" : @"internalLinkTypePublicChat", @"chat_username" : @"x" }));
	XCTAssertNil(TGInternalLinkRoute(nil));
}

/// A subsection with its own page opens it (official handleSettingsPathUrl);
/// a row of a page opens the page.
- (void)testSettings_SubsectionToItsPage {
	NSDictionary *(^route)(NSString *, NSString *) = ^(NSString *section, NSString *sub){
		return TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeSettings",
				@"section" : @{@"@type" : section, @"subsection" : sub}});
	};
	XCTAssertEqualObjects(route(@"settingsSectionPrivacyAndSecurity", @"blocked/edit")[@"page"], @"blocked");
	NSDictionary *rule = route(@"settingsSectionPrivacyAndSecurity", @"last-seen/never");
	XCTAssertEqualObjects(rule[@"page"], @"privacyRule");
	XCTAssertEqualObjects(rule[@"rule"], @"ShowStatus");
	XCTAssertEqualObjects(route(@"settingsSectionPrivacyAndSecurity", @"2sv")[@"page"], @"privacy");
	XCTAssertEqualObjects(route(@"settingsSectionDataAndStorage", @"proxy/add-proxy")[@"page"], @"proxy");
	XCTAssertEqualObjects(route(@"settingsSectionDataAndStorage", @"storage")[@"page"], @"storage");
	XCTAssertEqualObjects(route(@"settingsSectionDataAndStorage", @"save-to-photos/chats")[@"page"], @"autosave");
	XCTAssertEqualObjects(route(@"settingsSectionAppearance", @"wallpapers/set")[@"page"], @"wallpaper");
	XCTAssertEqualObjects(route(@"settingsSectionAppearance", @"auto-night-mode")[@"page"], @"autoNight");
	XCTAssertEqualObjects(route(@"settingsSectionNotifications", @"in-app-sounds")[@"page"], @"notifications");
	XCTAssertEqualObjects(route(@"settingsSectionDevices", @"terminate-sessions")[@"page"], @"sessions");
	XCTAssertEqualObjects(route(@"settingsSectionAppearance", @"")[@"page"], @"appearance");
}

- (void)testExtendedInternalLinkRoutes {
	XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeBackground", @"background_name" : @"bg"})[@"route"], @"background");
	XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeBotAddToChannel", @"bot_username" : @"b"})[@"route"], @"botAddToChannel");
	XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeBotStartInGroup", @"bot_username" : @"b"})[@"route"], @"botStartInGroup");
	XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeMessageDraft", @"text" : @{@"text" : @"hi"}, @"contains_link" : @YES})[@"containsLink"], @YES);
	XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeGiftCollection", @"gift_owner_username" : @"u", @"collection_id" : @5})[@"collectionId"], @5);
	XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeStoryAlbum", @"story_album_owner_username" : @"u", @"story_album_id" : @2})[@"albumId"], @2);
	XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeStarPurchase", @"star_count" : @100})[@"starCount"], @100);
	XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeRequestManagedBot", @"manager_bot_username" : @"m"})[@"managerUsername"], @"m");
}

- (void)testProxyLink_CarriesTheServerNotAUsername {
	NSDictionary *r = TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeProxy",
		@"proxy" : @{@"server" : @"1.2.3.4", @"port" : @443,
					 @"type" : @{@"@type" : @"proxyTypeMtproto", @"secret" : @"ee00"}}});
	XCTAssertEqualObjects(r[@"route"], @"proxy");
	XCTAssertEqualObjects(r[@"server"], @"1.2.3.4");
	XCTAssertEqual([r[@"port"] intValue], 443);
	XCTAssertEqualObjects(r[@"kind"], @"mtproto");
	XCTAssertEqualObjects(r[@"secret"], @"ee00");
	NSDictionary *socks = TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeProxy",
		@"proxy" : @{@"server" : @"h", @"port" : @1080,
					 @"type" : @{@"@type" : @"proxyTypeSocks5", @"username" : @"u", @"password" : @"p"}}});
	XCTAssertEqualObjects(socks[@"kind"], @"socks5");
	XCTAssertEqualObjects(socks[@"username"], @"u");
}

- (void)testFolderLanguageAndVideoChatLinks {
	XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeChatFolderInvite",
		@"invite_link" : @"https://t.me/addlist/abc"})[@"link"], @"https://t.me/addlist/abc");
	XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeLanguagePack",
		@"language_pack_id" : @"uk"})[@"packId"], @"uk");
	NSDictionary *call = TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeVideoChat",
		@"chat_username" : @"durov", @"invite_hash" : @"h4sh", @"is_live_stream" : @NO});
	XCTAssertEqualObjects(call[@"inviteHash"], @"h4sh");
	XCTAssertEqualObjects(call[@"route"], @"videoChat");
	XCTAssertEqualObjects(call[@"username"], @"durov");
}

- (void)testAttachmentBotLinks_KeepTheChat {
	NSDictionary *named = TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeAttachmentMenuBot",
		@"bot_username" : @"wallet", @"url" : @"tg://x", @"target_chat" : @{@"@type" : @"targetChatInternalLink",
			@"link" : @{@"@type" : @"internalLinkTypePublicChat", @"chat_username" : @"durov"}}});
	XCTAssertEqualObjects(named[@"route"], @"attachmentBot");
	XCTAssertEqualObjects(named[@"chat"], @"durov");
	NSDictionary *chosen = TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeAttachmentMenuBot",
		@"bot_username" : @"wallet", @"url" : @"", @"target_chat" : @{@"@type" : @"targetChatChosen"}});
	XCTAssertEqualObjects(chosen[@"choose"], @YES);
}

- (void)testPeerLinks_KeepTheTextAndTheProfileFlag {
	XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypePublicChat",
		@"chat_username" : @"durov", @"draft_text" : @"Hi", @"open_profile" : @NO}),
		(@{@"route" : @"publicChat", @"username" : @"durov", @"text" : @"Hi", @"profile" : @NO}));
	XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeUserPhoneNumber",
		@"phone_number" : @"100", @"draft_text" : @"", @"open_profile" : @YES}),
		(@{@"route" : @"phoneNumber", @"phone" : @"100", @"text" : @"", @"profile" : @YES}));
	XCTAssertNil(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypePublicChat",
		@"chat_username" : @"durov", @"draft_text" : @"", @"open_profile" : @NO}));
}

- (void)testSettingsLinks_ToTheRootsOwnRows {
	NSDictionary *pages = @{@"settingsSectionAskQuestion" : @"askQuestion",
			@"settingsSectionSearch" : @"search", @"settingsSectionSendGift" : @"sendGift"};
	for (NSString *section in pages)
		XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeSettings",
				@"section" : @{@"@type" : section}})[@"page"], pages[section]);
}

- (void)testBusinessInvoiceAndPremiumLinks {
	XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeBusinessChat", @"link_name" : @"abc"}),
		(@{@"route" : @"businessChat", @"linkName" : @"abc"}));
	XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeInvoice", @"invoice_name" : @"xyz"}),
		(@{@"route" : @"invoice", @"name" : @"xyz"}));
	XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypePremiumFeaturesPage", @"referrer" : @""}),
		(@{@"route" : @"premium"}));
	XCTAssertNil(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeBusinessChat"}));
	XCTAssertNil(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeInvoice", @"invoice_name" : @""}));
}

- (void)testLinksToScreensThatUsedToOpenAPage {
	NSDictionary *plain = @{@"internalLinkTypeSavedMessages" : @"savedMessages",
			@"internalLinkTypeNewGroupChat" : @"newMessage", @"internalLinkTypeNewChannelChat" : @"newChannel",
			@"internalLinkTypeNewStory" : @"newStory", @"internalLinkTypeSearch" : @"search"};
	for (NSString *kind in plain)
		XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : kind})[@"route"], plain[kind]);
	XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypePremiumGiftCode", @"code" : @"abc"}),
		(@{@"route" : @"giftCode", @"code" : @"abc"}));
	XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeUpgradedGift", @"name" : @"Cap-1"}),
		(@{@"route" : @"gift", @"name" : @"Cap-1"}));
	XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeChatAffiliateProgram",
		@"username" : @"shop", @"referrer" : @"r1"}),
		(@{@"route" : @"affiliate", @"username" : @"shop", @"referrer" : @"r1"}));
	XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypePhoneNumberConfirmation",
		@"hash" : @"h", @"phone_number" : @"1555"}),
		(@{@"route" : @"confirmPhone", @"hash" : @"h", @"phone" : @"1555"}));
	XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypeGame",
		@"bot_username" : @"gamebot", @"game_short_name" : @"run"}),
		(@{@"route" : @"game", @"botUsername" : @"gamebot", @"game" : @"run"}));
	XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : @"internalLinkTypePremiumGiftPurchase"})[@"page"], @"sendGift");
}

/// A kind with no screen here must not reach the path guess, which read
/// t.me/addtheme/x as a chat called "addtheme".
- (void)testLinkWithoutAScreenOpensInTheBrowser {
	for (NSString *kind in @[@"internalLinkTypeTheme", @"internalLinkTypePremiumGiftCode",
							 @"internalLinkTypeChatBoost"])
		XCTAssertEqualObjects(TGInternalLinkRoute(@{@"@type" : kind})[@"route"], @"external", @"%@", kind);
	// The path guess still gets the kinds it reads correctly.
	for (NSString *kind in @[@"internalLinkTypePublicChat", @"internalLinkTypeBotStart",
							 @"internalLinkTypeMessage", @"internalLinkTypeChatInvite",
							 @"internalLinkTypeUnknownDeepLink"])
		XCTAssertNil(TGInternalLinkRoute(@{@"@type" : kind}), @"%@", kind);
}

@end
