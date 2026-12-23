#import "TGProfileStore.h"
#import "TGErrorText.h"
#import "TGClient.h"
#import "TGProfilePhotos.h"
#import "TGClientInternal.h"
#import "TGStyle.h"
#import "TGGiftFlatten.h"

/// TDLib answers a failed request with @type "error" and a human sentence in
/// "message". Every screen in this category shows that sentence rather than
/// inventing a reason of its own.
static NSString *TGProfileError(NSDictionary *result) {
	if (![result[@"@type"] isEqualToString:@"error"])
		return nil;
	return TGErrorTextFromTDError(result);
}

static NSString *TGMainProfileTabName(NSDictionary *tab) {
	NSString *type = tab[@"@type"];
	if ([type isEqualToString:@"profileTabGifts"])  return @"gifts";
	if ([type isEqualToString:@"profileTabMedia"])  return @"media";
	if ([type isEqualToString:@"profileTabFiles"])  return @"files";
	if ([type isEqualToString:@"profileTabLinks"])  return @"links";
	if ([type isEqualToString:@"profileTabMusic"])  return @"music";
	if ([type isEqualToString:@"profileTabVoice"])  return @"voice";
	if ([type isEqualToString:@"profileTabGifs"])   return @"gifs";
	return @"posts";
}

static NSString *TGMainProfileTabType(NSString *name) {
	static NSDictionary *types = nil;
	if (!types)
		types = @{
			@"posts" : @"profileTabPosts",
			@"gifts" : @"profileTabGifts",
			@"media" : @"profileTabMedia",
			@"files" : @"profileTabFiles",
			@"links" : @"profileTabLinks",
			@"music" : @"profileTabMusic",
			@"voice" : @"profileTabVoice",
			@"gifs"  : @"profileTabGifs",
		};
	return types[name] ?: @"profileTabPosts";
}

static NSArray *TGAccentIdsOrDefault(NSArray *ids) {
	if (ids.count)
		return ids;
	// The schema guarantees 0-6 are always valid, so a client that has not
	// met updateAccentColors yet still has something honest to draw.
	return @[ @0, @1, @2, @3, @4, @5, @6 ];
}

@implementation TGProfileStore (Profile)

#pragma mark - the private note

- (void)setUserNote:(NSString *)note
			forUser:(int64_t)userId
		 completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"   : @"setUserNote",
		@"user_id" : @(userId),
		@"note"    : TGFormattedText(note),
	} completion:^(NSDictionary *result){
		if (completion)
			completion(TGProfileError(result) == nil, TGProfileError(result));
	}];
}

#pragma mark - close friends

- (void)closeFriendsWithCompletion:(void (^)(NSArray *))completion {
	[[TGClient shared] request:@{@"@type" : @"getCloseFriends"} completion:^(NSDictionary *result){
		NSMutableArray *ids = [NSMutableArray array];
		for (id entry in result[@"user_ids"])
			if ([entry isKindOfClass:NSNumber.class])
				[ids addObject:entry];
		if (completion)
			completion(ids);
	}];
}

- (void)setCloseFriends:(NSArray *)userIds
			 completion:(void (^)(BOOL, NSString *))completion {
	NSMutableArray *ids = [NSMutableArray array];
	for (id entry in userIds)
		if ([entry isKindOfClass:NSNumber.class])
			[ids addObject:entry];
	[[TGClient shared] request:@{
		@"@type"    : @"setCloseFriends",
		@"user_ids" : ids,
	} completion:^(NSDictionary *result){
		if (completion)
			completion(TGProfileError(result) == nil, TGProfileError(result));
	}];
}

#pragma mark - read-date privacy

- (void)readDatePrivacySettingsWithCompletion:(void (^)(BOOL))completion {
	[[TGClient shared] request:@{@"@type" : @"getReadDatePrivacySettings"}
	   completion:^(NSDictionary *result){
		if (completion)
			completion([result[@"show_read_date"] boolValue]);
	}];
}

- (void)setReadDateShown:(BOOL)shown
			  completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"    : @"setReadDatePrivacySettings",
		@"settings" : @{
			@"@type"          : @"readDatePrivacySettings",
			@"show_read_date" : @(shown),
		},
	} completion:^(NSDictionary *result){
		if (completion)
			completion(TGProfileError(result) == nil, TGProfileError(result));
	}];
}

#pragma mark - suggestions

- (void)suggestBirthdateDay:(NSInteger)day
					  month:(NSInteger)month
					   year:(NSInteger)year
					 forUser:(int64_t)userId
				  completion:(void (^)(BOOL, NSString *))completion {
	NSMutableDictionary *birthdate = [@{
		@"@type" : @"birthdate",
		@"day"   : @(day),
		@"month" : @(month),
	} mutableCopy];
	if (year > 0)
		birthdate[@"year"] = @(year);
	[[TGClient shared] request:@{
		@"@type"     : @"suggestUserBirthdate",
		@"user_id"   : @(userId),
		@"birthdate" : birthdate,
	} completion:^(NSDictionary *result){
		if (completion)
			completion(TGProfileError(result) == nil, TGProfileError(result));
	}];
}

- (void)suggestProfilePhotoAtPath:(NSString *)path
						  forUser:(int64_t)userId
					   completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"   : @"suggestUserProfilePhoto",
		@"user_id" : @(userId),
		@"photo"   : TGInputChatPhoto(path),
	} completion:^(NSDictionary *result){
		if (completion)
			completion(TGProfileError(result) == nil, TGProfileError(result));
	}];
}

- (void)setPersonalProfilePhotoAtPath:(NSString *)path
							  forUser:(int64_t)userId
						   completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"   : @"setUserPersonalProfilePhoto",
		@"user_id" : @(userId),
		// A nil picture is how the schema says "remove it".
		@"photo"   : path.length
				? TGInputChatPhoto(path)
				: [NSNull null],
	} completion:^(NSDictionary *result){
		if (completion)
			completion(TGProfileError(result) == nil, TGProfileError(result));
	}];
}

#pragma mark - the main profile tab

- (void)myMainProfileTabWithCompletion:(void (^)(NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"   : @"getUserFullInfo",
		@"user_id" : [TGClient shared].me[@"id"] ?: @0,
	} completion:^(NSDictionary *full){
		if (completion)
			completion(TGMainProfileTabName(full[@"main_profile_tab"]));
	}];
}

- (void)setMainProfileTab:(NSString *)tab
			   completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"            : @"setMainProfileTab",
		@"main_profile_tab" : @{@"@type" : TGMainProfileTabType(tab)},
	} completion:^(NSDictionary *result){
		if (completion)
			completion(TGProfileError(result) == nil, TGProfileError(result));
	}];
}

#pragma mark - birthdays and support

- (void)hideContactCloseBirthdaysWithCompletion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"hideContactCloseBirthdays"}
	   completion:^(NSDictionary *result){
		BOOL ok = TGProfileError(result) == nil;
		if (ok)
			[TGClient shared].contactCloseBirthdays = @[];
		if (completion)
			completion(ok, TGProfileError(result));
	}];
}

- (NSArray *)contactCloseBirthdayUsers {
	return [TGClient shared].contactCloseBirthdays ?: @[];
}

- (void)supportUserWithCompletion:(void (^)(NSDictionary *, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"getSupportUser"} completion:^(NSDictionary *result){
		NSString *error = TGProfileError(result);
		if (error || ![result[@"@type"] isEqualToString:@"user"]){
			if (completion)
				completion(nil, error ?: @"Telegram did not name a support account.");
			return;
		}
		NSString *name = [[NSString stringWithFormat:@"%@ %@",
				result[@"first_name"] ?: @"", result[@"last_name"] ?: @""]
				stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
		if (!name.length)
			name = result[@"usernames"][@"active_usernames"][0] ?: @"Telegram Support";
		if (completion)
			completion(@{
				@"id"       : result[@"id"] ?: @0,
				@"name"     : name,
				@"username" : result[@"usernames"][@"active_usernames"][0] ?: @"",
			}, nil);
	}];
}

#pragma mark - accent colours

- (NSArray *)availableAccentColorIds {
	return TGAccentIdsOrDefault([TGClient shared].accentColorIds);
}

- (NSArray *)availableProfileAccentColorIds {
	return TGAccentIdsOrDefault([TGClient shared].profileAccentColorIds);
}

- (void)myAccentColorsWithCompletion:(void (^)(NSInteger, NSInteger))completion {
	[[TGClient shared] request:@{@"@type" : @"getMe"} completion:^(NSDictionary *me){
		if (completion)
			completion([me[@"accent_color_id"] integerValue],
					   [me[@"profile_accent_color_id"] integerValue]);
	}];
}

- (void)myAccentColoursWithCompletion:(void (^)(NSInteger, NSInteger, int64_t, int64_t))completion {
	[[TGClient shared] request:@{@"@type" : @"getMe"} completion:^(NSDictionary *me){
		if (completion)
			completion([me[@"accent_color_id"] integerValue],
					   [me[@"profile_accent_color_id"] integerValue],
					   [me[@"background_custom_emoji_id"] longLongValue],
					   [me[@"profile_background_custom_emoji_id"] longLongValue]);
	}];
}

/// TDLib's colours are one int each, 0xRRGGBB, and the first is the colour a
/// swatch shows. Ids 0 to 6 are not in the list at all: the schema leaves them to
/// the app, so these are the same seven the initials avatars use. The palette
/// belongs to the account rather than the theme, so it is mapped here.
// TGColourFromRGB lives in TGStylePalette with the other server colours.

- (UIColor *)accentColourForId:(NSInteger)colourId profile:(BOOL)profile {
	return [[self accentColoursForId:colourId profile:profile] firstObject];
}

- (NSArray *)accentColoursForId:(NSInteger)colourId profile:(BOOL)profile {
	NSMutableArray *out = [NSMutableArray array];
	for (NSDictionary *record in (profile ? [TGClient shared].profileAccentColors : [TGClient shared].accentColors) ?: @[]){
		if (![record isKindOfClass:NSDictionary.class] || [record[@"id"] integerValue] != colourId)
			continue;
		id colours = record[@"light_theme_colors"];
		// A profile entry's palette can come empty; its cover colours are the
		// same hues. A built-in name colour carries no list at all, only the
		// id of the classic colour it stands for.
		if (profile && [colours isKindOfClass:NSDictionary.class])
			colours = [colours[@"palette_colors"] count] ? colours[@"palette_colors"] : colours[@"background_colors"];
		if ([colours isKindOfClass:NSArray.class])
			for (NSNumber *rgb in colours)
				[out addObject:TGColourFromRGB(rgb.intValue)];
		if (out.count)
			return out;
		if (!profile && record[@"built_in_accent_color_id"])
			colourId = [record[@"built_in_accent_color_id"] integerValue];
		break;
	}
	static const int32_t builtIn[] = {0xE17076, 0xEDA86C, 0xA695E7, 0x7BC862, 0x6EC9CB, 0x65AADD, 0xEE7AAE};
	if (!profile && colourId >= 0 && colourId <= 6)
		return @[TGColourFromRGB(builtIn[colourId])];
	return out;
}

- (void)giftNamed:(NSString *)name completion:(void (^)(NSDictionary *gift))completion {
	if (!name.length)
		return;
	[[TGClient shared] request:@{@"@type" : @"getUpgradedGift", @"name" : name}
	   completion:^(NSDictionary *result){
		BOOL ok = [result[@"@type"] isEqualToString:@"upgradedGift"];
		if (completion)
			completion(ok ? TGFlattenReceivedGift(@{@"gift" :
					@{@"@type" : @"sentGiftUpgraded", @"gift" : result}}) : nil);
	}];
}

- (void)similarBotsForBot:(int64_t)botId completion:(void (^)(NSArray *users))completion {
	[[TGClient shared] request:@{@"@type" : @"getBotSimilarBots", @"bot_user_id" : @(botId)}
	   completion:^(NSDictionary *result){
		NSMutableArray *users = [NSMutableArray array];
		if ([result[@"users"] isKindOfClass:NSArray.class])
			for (NSDictionary *user in result[@"users"])
				if ([user isKindOfClass:NSDictionary.class] && [user[@"id"] longLongValue])
					[users addObject:user];
		if (completion)
			completion(users);
	}];
}

- (void)openSimilarBot:(int64_t)openedBotId fromBot:(int64_t)botId {
	[[TGClient shared] send:@{@"@type" : @"openBotSimilarBot",
			@"bot_user_id" : @(botId), @"opened_bot_user_id" : @(openedBotId)}];
}

- (NSDictionary *)profileCoverForRecord:(NSDictionary *)record dark:(BOOL)dark {
	NSMutableDictionary *cover = [NSMutableDictionary dictionary];
	if (![record isKindOfClass:NSDictionary.class])
		return cover;
	NSDictionary *status = [record[@"emoji_status"] isKindOfClass:NSDictionary.class]
			? record[@"emoji_status"][@"type"] : nil;
	NSDictionary *backdrop = [status isKindOfClass:NSDictionary.class] &&
			[status[@"backdrop_colors"] isKindOfClass:NSDictionary.class]
			? status[@"backdrop_colors"] : nil;
	int64_t emojiId = 0;
	if (backdrop){
		cover[@"topColour"] = TGColourFromRGB([backdrop[@"center_color"] intValue]);
		cover[@"bottomColour"] = TGColourFromRGB([backdrop[@"edge_color"] intValue]);
		cover[@"symbolColour"] = TGColourFromRGB([backdrop[@"symbol_color"] intValue]);
		emojiId = [status[@"symbol_custom_emoji_id"] longLongValue];
	} else {
		emojiId = [record[@"profile_background_custom_emoji_id"] longLongValue];
		NSNumber *colourId = record[@"profile_accent_color_id"];
		for (NSDictionary *entry in [TGClient shared].profileAccentColors ?: @[]){
			if (!colourId || ![entry isKindOfClass:NSDictionary.class] ||
					[entry[@"id"] integerValue] != [colourId integerValue])
				continue;
			NSDictionary *set = entry[dark ? @"dark_theme_colors" : @"light_theme_colors"];
			if (![set isKindOfClass:NSDictionary.class])
				set = entry[@"light_theme_colors"];
			NSArray *colours = [set isKindOfClass:NSDictionary.class] ? set[@"background_colors"] : nil;
			if (![colours isKindOfClass:NSArray.class] || !colours.count)
				break;
			// The first colour is the main one and sits at the bottom.
			cover[@"bottomColour"] = TGColourFromRGB([colours[0] intValue]);
			cover[@"topColour"] = TGColourFromRGB([colours[colours.count > 1 ? 1 : 0] intValue]);
			break;
		}
	}
	if (emojiId)
		cover[@"emojiId"] = @(emojiId);
	return cover;
}

- (void)setAccountAccentColor:(NSInteger)accentId
		   backgroundEmojiId:(int64_t)emojiId
				  completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"                    : @"setAccentColor",
		@"accent_color_id"          : @(accentId),
		@"background_custom_emoji_id" : @(emojiId),
	} completion:^(NSDictionary *result){
		if (completion)
			completion(TGProfileError(result) == nil, TGProfileError(result));
	}];
}

- (void)setAccountProfileAccentColor:(NSInteger)accentId
				 backgroundEmojiId:(int64_t)emojiId
						completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"                            : @"setProfileAccentColor",
		@"profile_accent_color_id"          : @(accentId),
		@"profile_background_custom_emoji_id" : @(emojiId),
	} completion:^(NSDictionary *result){
		if (completion)
			completion(TGProfileError(result) == nil, TGProfileError(result));
	}];
}

- (void)setAccountAccentColorPreservingBackgroundEmoji:(NSInteger)accentId
											completion:(void (^)(BOOL, NSString *))completion {
	[self myAccentColoursWithCompletion:^(NSInteger ignoredAccent, NSInteger ignoredProfile,
										  int64_t backgroundEmojiId, int64_t ignoredProfileEmoji){
		[self setAccountAccentColor:accentId backgroundEmojiId:backgroundEmojiId
						 completion:completion];
	}];
}

- (void)setAccountProfileAccentColorPreservingBackgroundEmoji:(NSInteger)accentId
												   completion:(void (^)(BOOL, NSString *))completion {
	[self myAccentColoursWithCompletion:^(NSInteger ignoredAccent, NSInteger ignoredProfile,
										  int64_t ignoredEmoji, int64_t profileBackgroundEmojiId){
		[self setAccountProfileAccentColor:accentId
						 backgroundEmojiId:profileBackgroundEmojiId
								completion:completion];
	}];
}

#pragma mark - the sharing theme

- (void)profileShareThemeBackdropsWithCompletion:(void (^)(NSArray *, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"getProfileShareThemeBackdrops"}
	   completion:^(NSDictionary *result){
		NSString *error = TGProfileError(result);
		if (error){
			if (completion)
				completion(@[], error);
			return;
		}
		NSMutableArray *rows = [NSMutableArray array];
		for (NSDictionary *backdrop in result[@"backdrops"]){
			NSNumber *backdropId = backdrop[@"id"];
			if (![backdropId isKindOfClass:NSNumber.class])
				continue;
			[rows addObject:@{
				@"id"     : backdropId,
				@"name"   : backdrop[@"name"] ?: [NSString stringWithFormat:@"Backdrop %@",
						backdropId],
				@"colors" : backdrop[@"colors"] ?: @{},
			}];
		}
		if (completion)
			completion(rows, nil);
	}];
}

static NSDictionary *TGQRTheme(NSDictionary *colours, NSArray *emojis, BOOL tinted) {
	if (![colours isKindOfClass:NSDictionary.class])
		return nil;
	return @{
		@"top"    : TGColourFromRGB([colours[@"center_color"] intValue]),
		@"bottom" : TGColourFromRGB([colours[@"edge_color"] intValue]),
		@"symbol" : TGColourFromRGB([colours[@"symbol_color"] intValue]),
		@"text"   : TGColourFromRGB([colours[@"text_color"] intValue]),
		@"emojis" : emojis ?: @[],
		@"tinted" : @(tinted),
	};
}

- (void)qrThemeOfUser:(int64_t)userId completion:(void (^)(NSDictionary *))completion {
	[[TGClient shared] request:@{@"@type" : @"getUserFullInfo", @"user_id" : @(userId)}
	   completion:^(NSDictionary *result){
		NSDictionary *theme = [result[@"share_theme"] isKindOfClass:NSDictionary.class] ? result[@"share_theme"] : nil;
		if ([theme[@"@type"] isEqualToString:@"profileShareThemeUpgradedGift"]) {
			NSDictionary *gift = theme[@"gift"];
			int64_t symbol = [gift[@"symbol"][@"sticker"][@"full_type"][@"custom_emoji_id"] longLongValue];
			completion(TGQRTheme(gift[@"backdrop"][@"colors"], symbol ? @[@(symbol)] : nil, YES));
			return;
		}
		// The default background is this page's own.
		if (![theme[@"@type"] isEqualToString:@"profileShareThemeEmoji"] || [theme[@"use_default_background"] boolValue]) {
			completion(nil);
			return;
		}
		NSMutableArray *emojis = [NSMutableArray array];
		for (NSDictionary *emoji in theme[@"emojis"])
			[emojis addObject:[emoji[@"emoji"] length] ? emoji[@"emoji"] : @([emoji[@"custom_emoji_id"] longLongValue])];
		[self profileShareThemeBackdropsWithCompletion:^(NSArray *backdrops, NSString *error){
			for (NSDictionary *backdrop in backdrops)
				if ([backdrop[@"id"] integerValue] == [theme[@"background_backdrop_id"] integerValue]) {
					completion(TGQRTheme(backdrop[@"colors"], emojis, NO));
					return;
				}
			completion(nil);
		}];
	}];
}

- (void)setProfileShareTheme:(id)theme forChat:(int64_t)chatId
				  completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"   : @"setProfileShareTheme",
		@"chat_id" : @(chatId),
		@"theme"   : theme ?: [NSNull null],
	} completion:^(NSDictionary *result){
		if (completion)
			completion(TGProfileError(result) == nil, TGProfileError(result));
	}];
}

- (void)setProfileShareThemeForChat:(int64_t)chatId
						 backdropId:(NSInteger)backdropId
						 completion:(void (^)(BOOL, NSString *))completion {
	// The schema caps the emoji at six; one is enough to tell a themed card
	// from the default.
	[self setProfileShareTheme:@{
		@"@type"                  : @"inputProfileShareThemeEmoji",
		@"use_default_background" : @NO,
		@"background_backdrop_id" : @(backdropId),
		@"emojis"                 : @[@{@"@type" : @"emojiTypeRegular", @"emoji" : @"✨"}],
	} forChat:chatId completion:completion];
}

- (void)setProfileShareThemeForChat:(int64_t)chatId
							   gift:(NSString *)receivedGiftId
						 completion:(void (^)(BOOL, NSString *))completion {
	[self setProfileShareTheme:@{
		@"@type"            : @"inputProfileShareThemeUpgradedGift",
		@"received_gift_id" : receivedGiftId ?: @"",
	} forChat:chatId completion:completion];
}

- (void)clearProfileShareThemeForChat:(int64_t)chatId
						   completion:(void (^)(BOOL, NSString *))completion {
	[self setProfileShareTheme:nil forChat:chatId completion:completion];
}

- (void)collectiblesOfUser:(int64_t)userId completion:(void (^)(NSArray *, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"    : @"getReceivedGifts",
		@"owner_id" : @{@"@type" : @"messageSenderUser", @"user_id" : @(userId)},
		@"exclude_unlimited" : @YES, @"exclude_upgradable" : @YES, @"exclude_non_upgradable" : @YES,
		@"offset" : @"", @"limit" : @100,
	} completion:^(NSDictionary *result){
		NSMutableArray *out = [NSMutableArray array];
		for (NSDictionary *entry in result[@"gifts"]) {
			NSDictionary *flat = [entry isKindOfClass:NSDictionary.class] ? TGFlattenReceivedGift(entry) : nil;
			if (flat[@"uniqueGiftId"] && [flat[@"receivedGiftId"] length])
				[out addObject:flat];
		}
		completion(out, TGProfileError(result));
	}];
}

- (UIColor *)nameColourForUser:(int64_t)userId {
	NSDictionary *raw = [TGClient shared].rawUsersById[@(userId)];
	NSDictionary *gift = [raw[@"upgraded_gift_colors"] isKindOfClass:NSDictionary.class]
			? raw[@"upgraded_gift_colors"] : nil;
	if (gift) {
		NSNumber *rgb = gift[@"light_theme_accent_color"] ?: gift[@"dark_theme_accent_color"];
		if ([rgb isKindOfClass:NSNumber.class])
			return TGColourFromRGB([rgb unsignedIntValue]);
	}
	NSNumber *accent = raw[@"accent_color_id"];
	UIColor *chosen = [accent isKindOfClass:NSNumber.class]
			? TGColourAccentName(accent.integerValue, [TGClient shared].accentColors, NO) : nil;
	return chosen ?: TGColourPeerName(userId, NO);
}

@end
