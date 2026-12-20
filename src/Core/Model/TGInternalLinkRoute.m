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

NSDictionary *TGInternalLinkRoute(NSDictionary *type) {
	if (![type isKindOfClass:NSDictionary.class])
		return nil;
	NSString *kind = TGLinkString(type, @"@type");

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
							  @"startParameter" : TGLinkString(type, @"start_parameter")} : nil;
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
		return username.length ? @{@"route" : @"videoChat", @"username" : username} : nil;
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
			@"internalLinkTypeBotStart", @"internalLinkTypeGame",
			@"internalLinkTypeAttachmentMenuBot", @"internalLinkTypeUnknownDeepLink"]];
	});
	if (!kind.length || [byPath containsObject:kind])
		return nil;
	return @{@"route" : @"external"};
}
