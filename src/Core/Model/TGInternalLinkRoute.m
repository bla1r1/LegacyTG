#import "TGInternalLinkRoute.h"

static NSString *TGLinkString(NSDictionary *type, NSString *key) {
	id value = type[key];
	return [value isKindOfClass:NSString.class] ? value : @"";
}

/// settingsSection* to the page official opens for it (TelegramUI
/// OpenResolvedUrl.swift, .settings(section)); the chat maps the name to its
/// own page. A section this client has no page for opens Settings itself.
static NSString *TGLinkSettingsPage(NSDictionary *section) {
	NSString *kind = [section isKindOfClass:NSDictionary.class] ? section[@"@type"] : nil;
	if (![kind isKindOfClass:NSString.class])
		return @"root";
	NSDictionary *pages = @{
		@"settingsSectionAppearance"         : @"appearance",
		@"settingsSectionChatFolders"        : @"folders",
		@"settingsSectionDataAndStorage"     : @"data",
		@"settingsSectionLanguage"           : @"language",
		@"settingsSectionNotifications"      : @"notifications",
		@"settingsSectionPowerSaving"        : @"powerSaving",
		@"settingsSectionPrivacyAndSecurity" : @"privacy",
		@"settingsSectionDevices"            : @"sessions",
		@"settingsSectionEditProfile"        : @"editProfile",
		@"settingsSectionMyStars"            : @"stars",
		@"settingsSectionBusiness"           : @"business",
		@"settingsSectionInAppBrowser"       : @"data",
		@"settingsSectionPrivacyPolicy"      : @"privacyPolicy",
		@"settingsSectionFaq"                : @"faq",
		@"settingsSectionQrCode"             : @"qrCode",
		@"settingsSectionAskQuestion"        : @"askQuestion",
		@"settingsSectionSearch"             : @"search",
		@"settingsSectionSendGift"           : @"sendGift",
	};
	return pages[kind] ?: @"root";
}

/// The page a subsection opens when this client has one (official resolves
/// "<section>/<subsection>" in handleSettingsPathUrl and opens that item's
/// screen). Rows of a page - toggles, "edit", a reset - open the section page,
/// which is where official focuses them. The privacy rules carry their key.
static NSDictionary *TGLinkSettingsSubpage(NSString *page, NSString *subsection) {
	NSString *head = [[subsection componentsSeparatedByString:@"/"] firstObject];
	if (!head.length)
		return nil;
	NSDictionary *byPage = @{
		@"privacy" : @{
			@"blocked"  : @{@"page" : @"blocked"},
			@"passcode" : @{@"page" : @"passcode"},
			@"last-seen"      : @{@"page" : @"privacyRule", @"rule" : @"ShowStatus"},
			@"profile-photos" : @{@"page" : @"privacyRule", @"rule" : @"ShowProfilePhoto"},
			@"phone-number"   : @{@"page" : @"privacyRule", @"rule" : @"ShowPhoneNumber"},
			@"birthday"       : @{@"page" : @"privacyRule", @"rule" : @"ShowBirthdate"},
			@"calls"          : @{@"page" : @"privacyRule", @"rule" : @"AllowCalls"},
			@"invites"        : @{@"page" : @"privacyRule", @"rule" : @"AllowChatInvites"},
			@"forwards"       : @{@"page" : @"privacyRule", @"rule" : @"ShowLinkInForwardedMessages"},
		},
		@"data" : @{
			@"proxy"          : @{@"page" : @"proxy"},
			@"save-to-photos" : @{@"page" : @"autosave"},
			@"storage"        : @{@"page" : @"storage"},
		},
		@"appearance" : @{
			@"wallpapers"      : @{@"page" : @"wallpaper"},
			@"night-mode"      : @{@"page" : @"autoNight"},
			@"auto-night-mode" : @{@"page" : @"autoNight"},
		},
	};
	return byPage[page][head];
}

/// The link's own size for a Mini App; full size when it names none.
static NSString *TGLinkWebAppMode(NSDictionary *mode) {
	NSString *kind = [mode isKindOfClass:NSDictionary.class] ? TGLinkString(mode, @"@type") : nil;
	if ([kind isEqualToString:@"webAppOpenModeCompact"])
		return @"compact";
	return [kind isEqualToString:@"webAppOpenModeFullScreen"] ? @"fullScreen" : @"fullSize";
}

NSDictionary *TGInternalLinkRoute(NSDictionary *type) {
	if (![type isKindOfClass:NSDictionary.class])
		return nil;
	NSString *kind = TGLinkString(type, @"@type");

	// A site's sign-in link counts only when it comes from outside the app
	// (AppDelegate+Links); in a message it does nothing, as in official.
	if ([kind isEqualToString:@"internalLinkTypeOauth"])
		return @{@"route" : @"ignored"};
	if ([kind isEqualToString:@"internalLinkTypeInstantView"]) {
		NSString *url = TGLinkString(type, @"url");
		if (!url.length)
			return nil;
		return @{@"route" : @"instantView", @"url" : url,
				 @"fallback" : TGLinkString(type, @"fallback_url")};
	}
	if ([kind isEqualToString:@"internalLinkTypeStory"]) {
		NSString *username = TGLinkString(type, @"story_poster_username");
		int64_t storyId = [type[@"story_id"] longLongValue];
		if (!username.length || !storyId)
			return nil;
		return @{@"route" : @"story", @"username" : username, @"storyId" : @(storyId)};
	}
	// A live story link names only the poster: their current stories open,
	// the live one among them.
	if ([kind isEqualToString:@"internalLinkTypeLiveStory"]) {
		NSString *username = TGLinkString(type, @"story_poster_username");
		return username.length ? @{@"route" : @"story", @"username" : username, @"storyId" : @0} : nil;
	}
	if ([kind isEqualToString:@"internalLinkTypeDirectMessagesChat"]) {
		NSString *username = TGLinkString(type, @"channel_username");
		return username.length ? @{@"route" : @"directMessages", @"username" : username} : nil;
	}
	if ([kind isEqualToString:@"internalLinkTypeSettings"]) {
		NSDictionary *section = [type[@"section"] isKindOfClass:NSDictionary.class]
				? type[@"section"] : nil;
		NSString *page = TGLinkSettingsPage(section);
		NSDictionary *sub = TGLinkSettingsSubpage(page, TGLinkString(section, @"subsection"));
		if (sub) {
			NSMutableDictionary *route = [sub mutableCopy];
			route[@"route"] = @"settings";
			return route;
		}
		return @{@"route" : @"settings", @"page" : page};
	}
	// With neither a text nor "open profile" the path fallback opens these.
	BOOL phone = [kind isEqualToString:@"internalLinkTypeUserPhoneNumber"];
	if (phone || [kind isEqualToString:@"internalLinkTypePublicChat"]) {
		NSString *name = TGLinkString(type, phone ? @"phone_number" : @"chat_username");
		NSString *text = TGLinkString(type, @"draft_text");
		BOOL profile = [type[@"open_profile"] boolValue];
		if (!name.length || (!text.length && !profile))
			return nil;
		return @{@"route" : phone ? @"phoneNumber" : @"publicChat",
				 phone ? @"phone" : @"username" : name,
				 @"text" : text, @"profile" : @(profile)};
	}
	if ([kind isEqualToString:@"internalLinkTypeBusinessChat"]) {
		NSString *name = TGLinkString(type, @"link_name");
		return name.length ? @{@"route" : @"businessChat", @"linkName" : name} : nil;
	}
	if ([kind isEqualToString:@"internalLinkTypeInvoice"]) {
		NSString *name = TGLinkString(type, @"invoice_name");
		return name.length ? @{@"route" : @"invoice", @"name" : name} : nil;
	}
	if ([kind isEqualToString:@"internalLinkTypePremiumFeaturesPage"])
		return @{@"route" : @"premium"};
	if ([kind isEqualToString:@"internalLinkTypeCallsPage"])
		return @{@"route" : @"tab", @"name" : @"calls"};
	// "new" is official's Add Contact form (OpenResolvedUrl.swift, .contacts(.new)).
	if ([kind isEqualToString:@"internalLinkTypeContactsPage"])
		return @{@"route" : @"tab", @"name" : @"contacts",
				 @"section" : TGLinkString(type, @"section")};
	if ([kind isEqualToString:@"internalLinkTypeMyProfilePage"])
		return @{@"route" : @"tab", @"name" : @"profile"};
	if ([kind isEqualToString:@"internalLinkTypeBackground"]) {
		NSString *name = TGLinkString(type, @"background_name");
		return name.length ? @{@"route" : @"background", @"backgroundName" : name} : nil;
	}
	if ([kind isEqualToString:@"internalLinkTypeBotAddToChannel"]) {
		NSString *bot = TGLinkString(type, @"bot_username");
		return bot.length ? @{@"route" : @"botAddToChannel", @"botUsername" : bot,
							  @"rights" : [type[@"administrator_rights"] isKindOfClass:NSDictionary.class]
									  ? type[@"administrator_rights"] : @{}} : nil;
	}
	if ([kind isEqualToString:@"internalLinkTypeBotStartInGroup"]) {
		NSString *bot = TGLinkString(type, @"bot_username");
		return bot.length ? @{@"route" : @"botStartInGroup", @"botUsername" : bot,
							  @"startParameter" : TGLinkString(type, @"start_parameter"),
							  @"rights" : [type[@"administrator_rights"] isKindOfClass:NSDictionary.class]
									  ? type[@"administrator_rights"] : @{}} : nil;
	}
	// Links to a screen of the app that carry nothing.
	NSString *screen = @{
		@"internalLinkTypeSavedMessages"  : @"savedMessages",
		@"internalLinkTypeNewPrivateChat" : @"newMessage",
		@"internalLinkTypeNewGroupChat"   : @"newMessage",
		@"internalLinkTypeNewChannelChat" : @"newChannel",
		@"internalLinkTypeNewStory"       : @"newStory",
		@"internalLinkTypeSearch"         : @"search",
	}[kind];
	if (screen)
		return @{@"route" : screen};
	if ([kind isEqualToString:@"internalLinkTypePremiumGiftPurchase"])
		return @{@"route" : @"settings", @"page" : @"sendGift"};
	if ([kind isEqualToString:@"internalLinkTypePremiumGiftCode"]) {
		NSString *code = TGLinkString(type, @"code");
		if (code.length)
			return @{@"route" : @"giftCode", @"code" : code};
	}
	if ([kind isEqualToString:@"internalLinkTypeGiftAuction"]) {
		NSString *auction = TGLinkString(type, @"auction_id");
		if (auction.length)
			return @{@"route" : @"auction", @"id" : auction};
	}
	if ([kind isEqualToString:@"internalLinkTypeUpgradedGift"]) {
		NSString *name = TGLinkString(type, @"name");
		if (name.length)
			return @{@"route" : @"gift", @"name" : name};
	}
	if ([kind isEqualToString:@"internalLinkTypeChatAffiliateProgram"]) {
		NSString *username = TGLinkString(type, @"username");
		if (username.length)
			return @{@"route" : @"affiliate", @"username" : username,
					 @"referrer" : TGLinkString(type, @"referrer")};
	}
	if ([kind isEqualToString:@"internalLinkTypePhoneNumberConfirmation"]) {
		NSString *hash = TGLinkString(type, @"hash"), *phone = TGLinkString(type, @"phone_number");
		if (hash.length && phone.length)
			return @{@"route" : @"confirmPhone", @"hash" : hash, @"phone" : phone};
	}
	if ([kind isEqualToString:@"internalLinkTypeGame"]) {
		NSString *bot = TGLinkString(type, @"bot_username"), *game = TGLinkString(type, @"game_short_name");
		if (bot.length && game.length)
			return @{@"route" : @"game", @"botUsername" : bot, @"game" : game};
	}
	if ([kind isEqualToString:@"internalLinkTypeMessageDraft"]) {
		NSDictionary *ft = [type[@"text"] isKindOfClass:NSDictionary.class] ? type[@"text"] : @{};
		NSString *text = TGLinkString(ft, @"text");
		return @{@"route" : @"messageDraft", @"text" : text,
				 @"containsLink" : @([type[@"contains_link"] boolValue])};
	}
	if ([kind isEqualToString:@"internalLinkTypeGiftCollection"]) {
		NSString *user = TGLinkString(type, @"gift_owner_username");
		return user.length ? @{@"route" : @"giftCollection", @"username" : user,
							   @"collectionId" : @([type[@"collection_id"] integerValue])} : nil;
	}
	if ([kind isEqualToString:@"internalLinkTypeStoryAlbum"]) {
		NSString *user = TGLinkString(type, @"story_album_owner_username");
		return user.length ? @{@"route" : @"storyAlbum", @"username" : user,
							   @"albumId" : @([type[@"story_album_id"] integerValue])} : nil;
	}
	if ([kind isEqualToString:@"internalLinkTypeStarPurchase"]) {
		return @{@"route" : @"starPurchase",
				 @"starCount" : @([type[@"star_count"] longLongValue]),
				 @"purpose" : [type[@"purpose"] isKindOfClass:NSDictionary.class] ? type[@"purpose"] : @{}};
	}
	if ([kind isEqualToString:@"internalLinkTypeMainWebApp"] || [kind isEqualToString:@"internalLinkTypeWebApp"]) {
		NSString *bot = TGLinkString(type, @"bot_username");
		return bot.length ? @{@"route" : @"webApp", @"botUsername" : bot,
							  @"shortName" : TGLinkString(type, @"web_app_short_name"),
							  @"startParameter" : TGLinkString(type, @"start_parameter"),
							  @"mode" : TGLinkWebAppMode(type[@"mode"])} : nil;
	}
	if ([kind isEqualToString:@"internalLinkTypeRequestManagedBot"]) {
		return @{@"route" : @"requestManagedBot",
				 @"managerUsername" : TGLinkString(type, @"manager_bot_username"),
				 @"suggestedName" : TGLinkString(type, @"suggested_bot_name"),
				 @"suggestedUsername" : TGLinkString(type, @"suggested_bot_username")};
	}
	if ([kind isEqualToString:@"internalLinkTypeProxy"]) {
		NSDictionary *proxy = [type[@"proxy"] isKindOfClass:NSDictionary.class] ? type[@"proxy"] : nil;
		NSDictionary *ptype = [proxy[@"type"] isKindOfClass:NSDictionary.class] ? proxy[@"type"] : nil;
		NSString *pkind = TGLinkString(ptype, @"@type");
		NSString *server = TGLinkString(proxy, @"server");
		if (!server.length)
			return nil;
		return @{@"route" : @"proxy", @"server" : server, @"port" : @([proxy[@"port"] intValue]),
				 @"kind" : [pkind isEqualToString:@"proxyTypeMtproto"] ? @"mtproto"
						 : [pkind isEqualToString:@"proxyTypeHttp"] ? @"http" : @"socks5",
				 @"secret" : TGLinkString(ptype, @"secret"),
				 @"username" : TGLinkString(ptype, @"username"),
				 @"password" : TGLinkString(ptype, @"password")};
	}
	if ([kind isEqualToString:@"internalLinkTypeChatFolderInvite"]) {
		NSString *link = TGLinkString(type, @"invite_link");
		return link.length ? @{@"route" : @"folderInvite", @"link" : link} : nil;
	}
	if ([kind isEqualToString:@"internalLinkTypeLanguagePack"]) {
		NSString *pack = TGLinkString(type, @"language_pack_id");
		return pack.length ? @{@"route" : @"languagePack", @"packId" : pack} : nil;
	}
	// Official opens the chat and offers to join (OpenResolvedUrl.swift,
	// .joinVoiceChat); here the chat opens with its call bar to tap.
	if ([kind isEqualToString:@"internalLinkTypeVideoChat"]) {
		NSString *username = TGLinkString(type, @"chat_username");
		return username.length ? @{@"route" : @"videoChat", @"username" : username,
				@"inviteHash" : TGLinkString(type, @"invite_hash")} : nil;
	}
	// A bot of the attachment menu, opened in this chat, one to pick, or one
	// the link names.
	if ([kind isEqualToString:@"internalLinkTypeAttachmentMenuBot"]) {
		NSString *bot = TGLinkString(type, @"bot_username");
		NSDictionary *target = [type[@"target_chat"] isKindOfClass:NSDictionary.class] ? type[@"target_chat"] : nil;
		NSDictionary *link = [target[@"link"] isKindOfClass:NSDictionary.class] ? target[@"link"] : nil;
		return bot.length ? @{@"route" : @"attachmentBot", @"username" : bot, @"url" : TGLinkString(type, @"url"),
				@"choose" : @([target[@"@type"] isEqual:@"targetChatChosen"]),
				@"chat" : TGLinkString(link, @"chat_username")} : nil;
	}
	if ([kind isEqualToString:@"internalLinkTypeTextCompositionStyle"]) {
		NSString *style = TGLinkString(type, @"style_name");
		return style.length ? @{@"route" : @"textStyle", @"name" : style} : nil;
	}
	// These the chat still reads from the path or getDeepLinkInfo, which gets
	// them right. Every other kind has no screen here, and the path guess
	// read t.me/proxy, t.me/addtheme/x or t.me/giftcode/x as a chat with
	// that name; those open as a page instead.
	static NSSet *byPath;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		byPath = [NSSet setWithArray:@[@"internalLinkTypePublicChat", @"internalLinkTypeMessage",
			@"internalLinkTypeChatInvite", @"internalLinkTypeStickerSet",
			@"internalLinkTypeUserPhoneNumber", @"internalLinkTypeUserToken",
			@"internalLinkTypeBotStart",
			@"internalLinkTypeUnknownDeepLink"]];
	});
	if (!kind.length || [byPath containsObject:kind])
		return nil;
	return @{@"route" : @"external"};
}
