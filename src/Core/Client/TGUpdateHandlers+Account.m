//
// TGUpdateHandlers+Account.m - one family of update* branches.
//
#import "TGGiftAuction.h"
#import "TGUpdateHandlers.h"
#import "TGUpdateHandlersSupport.h"
#import "TGClient.h"
#import "TGClientInternal.h"
#import "TGState.h"
#import "TGTransport.h"
#import "TGUpdateRouter.h"
#import "TGAccountSession.h"
#import "TGOptions.h"
#import "TGBase64.h"
#import "TGCall.h"
#import "TGNativeDict.h"
#include "TGUpdateType.h"

/// The records as TDLib sends them plus the flat keys the pickers read. Both
/// transports go through here: the native one used to keep the flat keys only,
/// so every palette lookup by light_theme_colors came back empty.
static NSArray *TGParsedProfileAccentColors(NSArray *colors) {
	NSMutableArray *parsed = [NSMutableArray arrayWithCapacity:colors.count];
	for (NSDictionary *entry in colors) {
		if (![entry isKindOfClass:NSDictionary.class]) continue;
		NSMutableDictionary *copy = [entry mutableCopy];
		NSDictionary *light = [entry[@"light_theme_colors"] isKindOfClass:NSDictionary.class]
				? entry[@"light_theme_colors"] : nil;
		if (light[@"background_colors"]) copy[@"backgroundColors"] = light[@"background_colors"];
		if (light[@"story_colors"]) copy[@"storyColors"] = light[@"story_colors"];
		copy[@"minChannelBoostLevel"] = entry[@"min_channel_chat_boost_level"] ?: @0;
		copy[@"minSupergroupBoostLevel"] = entry[@"min_supergroup_chat_boost_level"] ?: @0;
		[parsed addObject:copy];
	}
	return parsed;
}

@interface TGClient (TGUpdateHandlerPrivate)
- (void)markSavedMessagesRow;
@end

@implementation TGUpdateHandlers (Account)

- (void)noteStoppedDraft:(int64_t)draftId inChat:(int64_t)chatId topic:(int64_t)topicId {
	NSDictionary *state = @{
		@"chat_id"        : @(chatId),
		@"forum_topic_id" : @(topicId),
		@"draft_id"       : @(draftId),
	};
	self.client.stoppedMessageDraftValue = state;
	[[NSNotificationCenter defaultCenter]
			postNotificationName:TGChatDraftStoppedNotification object:self userInfo:state];
}

- (BOOL)handleAccountUpdates:(NSString *)type kind:(TGUpdateType)kind obj:(NSDictionary *)obj {
	switch (kind){
	case TGUpdateDefaultReactionType: {
		// The reaction their bar leads with. Kept here so the picker can put
		// it first without asking the server again.
		NSString *emoji = obj[@"reaction_type"][@"emoji"];
		if ([emoji isKindOfClass:NSString.class] && emoji.length)
			self.client.reactionDefaultEmoji = emoji;
		return YES;
	}
	case TGUpdateDiceEmojis: {
		// The emoji keyboard's dice: a lone one of these sends as a dice.
		NSArray *emojis = obj[@"emojis"];
		if ([emojis isKindOfClass:NSArray.class])
			self.client.diceEmojis = emojis;
		return YES;
	}
	case TGUpdateAnimationSearchParameters: {
		// Which bot answers GIF search, and the emoji it suggests for it.
		NSString *provider = obj[@"provider"];
		if ([provider isKindOfClass:NSString.class] && provider.length)
			self.client.gifSearchProvider = provider;
		NSArray *emojis = obj[@"emojis"];
		if ([emojis isKindOfClass:NSArray.class])
			self.client.gifSearchEmojis = emojis;
		return YES;
	}
	case TGUpdateServiceNotification: {
		// The protocol says to show these as a popup: there is no chat they
		// belong to, so the window is the only place they can land.
		NSString *text = nil;
		id content = obj[@"content"];
		if ([content isKindOfClass:NSDictionary.class]){
			id body = content[@"text"];
			if ([body isKindOfClass:NSDictionary.class])
				text = body[@"text"];
			else if ([body isKindOfClass:NSString.class])
				text = body;
		}
		if (!text.length)
			text = obj[@"type"];
		if ([text isKindOfClass:NSString.class] && text.length)
			[[NSNotificationCenter defaultCenter]
					postNotificationName:TGServiceNotificationReceivedNotification
								object:self userInfo:@{@"text" : text}];
		return YES;
	}
	case TGUpdateTermsOfService: {
		// The protocol wants these shown before the account goes on. A
		// terms object that does not ask for a popup is accepted silently;
		// the rest go to the window, which is the only surface with no chat
		// to belong to.
		NSString *termsId = obj[@"terms_of_service_id"];
		NSDictionary *terms = [obj[@"terms_of_service"] isKindOfClass:NSDictionary.class]
				? obj[@"terms_of_service"] : @{};
		id body = terms[@"text"];
		NSString *text = [body isKindOfClass:NSDictionary.class] ? body[@"text"] : nil;
		if (![text isKindOfClass:NSString.class])
			text = @"";
		BOOL popup = [terms[@"show_popup"] boolValue];
		if (![termsId isKindOfClass:NSString.class] || !termsId.length)
			return YES;
		if (popup){
			[[NSNotificationCenter defaultCenter]
					postNotificationName:TGTermsOfServiceReceivedNotification
								object:self
							userInfo:@{@"id" : termsId, @"text" : text ?: @"",
									   @"minAge" : terms[@"min_user_age"] ?: @0}];
		} else {
			[self.client acceptTermsOfService:termsId completion:nil];
		}
		return YES;
	}
	case TGUpdateUserPrivacySettingRules: {
		// A rule flipped here or on another client; the privacy page holds
		// the copy, so it re-reads rather than guessing which row moved.
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGPrivacyRulesChangedNotification object:self];
		return YES;
	}
	case TGUpdateAccentColors: {
		// Appearance offers these as the account's accent; the ids are what
		// setAccentColor takes, and 0-6 stay implicit per the schema. The
		// colour records ride along so a swatch shows the real palette.
		NSArray *ids = obj[@"available_accent_color_ids"];
		if ([ids isKindOfClass:NSArray.class])
			self.client.accentColorIds = ids;
		if ([obj[@"colors"] isKindOfClass:NSArray.class])
			self.client.accentColors = obj[@"colors"];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGAccentColorsChangedNotification object:self];
		return YES;
	}
	case TGUpdateProfileAccentColors: {
		NSArray *ids = obj[@"available_accent_color_ids"];
		if ([ids isKindOfClass:NSArray.class])
			self.client.profileAccentColorIds = ids;
		if ([obj[@"colors"] isKindOfClass:NSArray.class])
			self.client.profileAccentColors = TGParsedProfileAccentColors(obj[@"colors"]);
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGAccentColorsChangedNotification object:self];
		return YES;
	}
	case TGUpdateContactCloseBirthdays: {
		// The count is the only thing the privacy page draws, and hiding the
		// strip is what an empty answer means. Keep the rows so a future
		// birthday strip has the names ready.
		NSMutableArray *rows = [NSMutableArray array];
		for (NSDictionary *entry in obj[@"close_birthday_users"]){
			if (![entry isKindOfClass:NSDictionary.class])
				continue;
			NSNumber *userId = entry[@"user_id"];
			if (![userId isKindOfClass:NSNumber.class])
				continue;
			NSDictionary *birth = entry[@"birthdate"] ?: @{};
			[rows addObject:@{
				@"userId" : userId,
				@"day"    : birth[@"day"] ?: @0,
				@"month"  : birth[@"month"] ?: @0,
				@"year"   : birth[@"year"] ?: @0,
			}];
		}
		self.client.contactCloseBirthdays = rows;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGContactCloseBirthdaysChangedNotification object:self];
		return YES;
	}
	case TGUpdateUnconfirmedSession: {
		// A login waiting to be confirmed. The devices list is where it can
		// be confirmed or signed out, so it re-reads while it is open.
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGSessionsChangedNotification object:self];
		return YES;
	}
	case TGUpdateApplicationVerificationRequired: {
		// Telegram wants a token from the platform's verification service.
		// There is no such service on this OS, so the request is handed to
		// the settings sheet, which asks the user for the token and sends
		// the server's answer back. The id is kept on the client so the row
		// can show what is pending after the scroll is gone.
		int64_t verificationId = [obj[@"verification_id"] longLongValue];
		NSString *nonce = [obj[@"nonce"] isKindOfClass:NSString.class]
				? obj[@"nonce"] : @"";
		[self.client noteApplicationVerificationWithId:verificationId nonce:nonce];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGApplicationVerificationRequiredNotification
							  object:self
							userInfo:@{@"verificationId" : @(verificationId),
									   @"nonce" : nonce}];
		return YES;
	}
	case TGUpdateFreezeState: {
		// A restriction Telegram puts on the account, with the dates and the
		// appeal address it wants shown. Kept whole because the row is one
		// line but the sheet behind it has to answer "until when" and "where
		// do I appeal"; the Privacy page re-reads both.
		id appeal = obj[@"appeal_link"];
		self.client.freezeStateValue = @{
			@"is_frozen"     : @([obj[@"is_frozen"] boolValue]),
			@"freezing_date" : obj[@"freezing_date"] ?: @(0),
			@"deletion_date" : obj[@"deletion_date"] ?: @(0),
			@"appeal_link"   : [appeal isKindOfClass:NSString.class] ? appeal : @"",
		};
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGAccountStatusChangedNotification object:self];
		return YES;
	}
	case TGUpdateAgeVerificationParameters: {
		// The age gate: how old the country requires, which bot answers it,
		// and the country. A nil parameters clears the row rather than leaving
		// yesterday's minimum age on screen.
		id parameters = obj[@"parameters"];
		self.client.ageVerificationParametersValue =
				[parameters isKindOfClass:NSDictionary.class] ? parameters : nil;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGAccountStatusChangedNotification object:self];
		return YES;
	}
	case TGUpdateApplicationRecaptchaVerificationRequired: {
		// Telegram wants a reCAPTCHA solved before the request goes through.
		// The request is not an age-verification token: it carries the action,
		// the site key and an id of its own, so it gets its own record and the
		// Privacy row shows exactly what the server asked for.
		id action = obj[@"action"];
		id keyId = obj[@"recaptcha_key_id"];
		self.client.recaptchaVerificationRequestValue = @{
			@"verification_id"  : @([obj[@"verification_id"] longLongValue]),
			@"action"           : [action isKindOfClass:NSString.class] ? action : @"",
			@"recaptcha_key_id" : [keyId isKindOfClass:NSString.class] ? keyId : @"",
		};
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGAccountStatusChangedNotification object:self];
		return YES;
	}
	case TGUpdateUserSubscription: {
		// A subscription changed, for this account or for someone it names.
		// The update is about a user id, so it is filed by that id; the
		// Privacy page asks for the signed-in one and shows its flags.
		if (!obj[@"user_id"])
			return YES;
		// int64 may arrive as a decimal string; the dictionary key has to be
		// the same NSNumber the screen asks about.
		NSNumber *userId = @([obj[@"user_id"] longLongValue]);
		id payload = obj[@"payload"];
		NSMutableDictionary *record = [@{
			@"payload"           : [payload isKindOfClass:NSString.class] ? payload : @"",
			@"is_canceled"       : @([obj[@"is_canceled"] boolValue]),
			@"is_restored"       : @([obj[@"is_restored"] boolValue]),
			@"is_payment_failed" : @([obj[@"is_payment_failed"] boolValue]),
		} mutableCopy];
		if (!self.client.userSubscriptionsById)
			self.client.userSubscriptionsById = [NSMutableDictionary dictionary];
		self.client.userSubscriptionsById[userId] = record;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGAccountStatusChangedNotification object:self
							userInfo:@{@"userId" : userId}];
		return YES;
	}
	case TGUpdateAvailableMessageEffects: {
		// The effects the effect sheet may offer. Ids are kept as numbers so
		// the sheet can name one in getMessageEffect without re-parsing a
		// string; a second list is the sticker effects, which the same sheet
		// lists under their own label.
		self.client.reactionMessageEffectIds = TGUEffectIdList(obj[@"reaction_effect_ids"]);
		self.client.stickerMessageEffectIds = TGUEffectIdList(obj[@"sticker_effect_ids"]);
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGMessageEffectsChangedNotification object:self];
		return YES;
	}
	case TGUpdateDefaultBackground: {
		// Telegram's own background for new chats. The whole background is
		// kept because its name, id and type are what Appearance has to show;
		// for_dark_theme says which of the two defaults moved.
		id background = obj[@"background"];
		self.client.defaultBackgroundValue = @{
			@"for_dark_theme" : @([obj[@"for_dark_theme"] boolValue]),
			@"background"     : [background isKindOfClass:NSDictionary.class]
					? background : @{},
		};
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGAppearanceDefaultsChangedNotification object:self];
		return YES;
	}
	case TGUpdateEmojiChatThemes: {
		// The emoji chat themes Telegram offers. The names and their light and
		// dark settings are kept whole; Appearance lists the names and the
		// sheet behind one reads its settings.
		id themes = obj[@"chat_themes"];
		self.client.emojiChatThemesValue =
				[themes isKindOfClass:NSArray.class] ? themes : @[];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGAppearanceDefaultsChangedNotification object:self];
		return YES;
	}
	case TGUpdateWebBrowserSettings: {
		NSDictionary *settings = [obj[@"settings"] isKindOfClass:NSDictionary.class] ? obj[@"settings"] : nil;
		if (settings){
			NSArray *(^extractDomains)(id) = ^NSArray *(id raw) {
				NSMutableArray *domains = [NSMutableArray array];
				if ([raw isKindOfClass:NSArray.class]){
					for (NSDictionary *ex in raw){
						if (![ex isKindOfClass:NSDictionary.class])
							continue;
						NSString *domain = [ex[@"domain"] isKindOfClass:NSString.class] ? ex[@"domain"] : @"";
						if (domain.length)
							[domains addObject:domain.lowercaseString];
					}
				}
				return domains;
			};
			NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
			[ud setObject:extractDomains(settings[@"external_exceptions"])
				   forKey:@"TGWebBrowserExternalExceptions"];
			[ud setObject:extractDomains(settings[@"in_app_exceptions"])
				   forKey:@"TGWebBrowserInAppExceptions"];
			[ud synchronize];
		}
		return YES;
	}
	case TGUpdateTrustedMiniAppBots: {
		NSArray *rawIds = [obj[@"bot_user_ids"] isKindOfClass:NSArray.class] ? obj[@"bot_user_ids"] : @[];
		NSMutableArray *ids = [NSMutableArray arrayWithCapacity:rawIds.count];
		for (id entry in rawIds){
			int64_t bid = [entry longLongValue];
			if (bid > 0)
				[ids addObject:@(bid)];
		}
		NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
		[ud setObject:ids forKey:@"TGTrustedMiniAppBotIds"];
		[ud synchronize];
		return YES;
	}
	case TGUpdateStopMessageDraft: {
		// The bot's answer was stopped, here or on another device. It says
		// nothing about the text typed in the composer.
		if (!obj[@"chat_id"])
			return YES;
		[self noteStoppedDraft:[obj[@"draft_id"] longLongValue] inChat:[obj[@"chat_id"] longLongValue]
						 topic:[obj[@"forum_topic_id"] longLongValue]];
		return YES;
	}

	default:
		break;
	}
	if ([type isEqualToString:@"updateAttachmentMenuBots"]) {
		NSArray *raw = [obj[@"bots"] isKindOfClass:NSArray.class] ? obj[@"bots"] : @[];
		NSMutableArray *parsed = [NSMutableArray arrayWithCapacity:raw.count];
		for (NSDictionary *bot in raw) {
			if (![bot isKindOfClass:NSDictionary.class])
				continue;
			NSDictionary *iconCol = [bot[@"icon_color"] isKindOfClass:NSDictionary.class] ? bot[@"icon_color"] : @{};
			NSDictionary *nameCol = [bot[@"name_color"] isKindOfClass:NSDictionary.class] ? bot[@"name_color"] : @{};
			[parsed addObject:@{
				@"botUserId" : @([bot[@"bot_user_id"] longLongValue]),
				@"name" : bot[@"name"] ?: @"",
				@"showInAttachmentMenu" : @([bot[@"show_in_attachment_menu"] boolValue]),
				@"defaultIcon" : bot[@"default_icon"] ?: @{},
				@"iosStaticIcon" : bot[@"ios_static_icon"] ?: @{},
				@"iconLightColor" : @([iconCol[@"light_color"] integerValue]),
				@"iconDarkColor" : @([iconCol[@"dark_color"] integerValue]),
				@"nameLightColor" : @([nameCol[@"light_color"] integerValue]),
				@"nameDarkColor" : @([nameCol[@"dark_color"] integerValue]),
				@"webAppPlaceholder" : bot[@"web_app_placeholder"] ?: @{},
			}];
		}
		self.client.attachmentMenuBotsValue = parsed;
		return YES;
	}
	if ([type isEqualToString:@"updateAllowedBotUsernamePremiumSuffixes"]) {
		NSArray *suffixes = [obj[@"suffixes"] isKindOfClass:NSArray.class] ? obj[@"suffixes"] : @[];
		self.client.allowedBotUsernameSuffixesValue = suffixes;
		return YES;
	}
	if ([type isEqualToString:@"updateDefaultPaidReactionType"]) {
		self.client.defaultPaidReactionTypeValue = [obj[@"type"] isKindOfClass:NSDictionary.class] ? obj[@"type"] : nil;
		return YES;
	}
	if ([type isEqualToString:@"updateActiveGiftAuctions"]) {
		NSArray *states = [obj[@"states"] isKindOfClass:NSArray.class] ? obj[@"states"] : @[];
		self.client.activeGiftAuctionsValue = states;
		[[NSNotificationCenter defaultCenter] postNotificationName:TGSuggestedActionsChangedNotification object:nil];
		return YES;
	}
	if ([type isEqualToString:@"updateGiftAuctionState"]) {
		NSDictionary *auction = TGFlattenGiftAuction(obj[@"state"]);
		[[NSNotificationCenter defaultCenter] postNotificationName:TGGiftAuctionChangedNotification object:auction];
		return YES;
	}
	return NO;
}

- (BOOL)handleNativeAccountEvent:(TGNativeTypeId)typeId data:(const void *)data {
	switch (typeId) {
	case TG_TYPE_updateDefaultReactionType: {
		const TGNative_updateDefaultReactionType *u = (const TGNative_updateDefaultReactionType *)data;
		if (u->reaction_type.type_id == TG_TYPE_reactionTypeEmoji &&
		    u->reaction_type.as.reactionTypeEmoji.emoji &&
		    u->reaction_type.as.reactionTypeEmoji.emoji[0]) {
			self.client.reactionDefaultEmoji = @(u->reaction_type.as.reactionTypeEmoji.emoji);
		}
		return YES;
	}
	case TG_TYPE_updateDiceEmojis: {
		const TGNative_updateDiceEmojis *u = (const TGNative_updateDiceEmojis *)data;
		NSMutableArray *emojis = [NSMutableArray arrayWithCapacity:u->emojis_count];
		for (size_t i = 0; i < u->emojis_count; ++i) {
			if (u->emojis[i])
				[emojis addObject:@(u->emojis[i])];
		}
		self.client.diceEmojis = emojis;
		return YES;
	}
	case TG_TYPE_updateAnimationSearchParameters: {
		const TGNative_updateAnimationSearchParameters *u =
				(const TGNative_updateAnimationSearchParameters *)data;
		if (u->provider && u->provider[0])
			self.client.gifSearchProvider = @(u->provider);
		NSMutableArray *emojis = [NSMutableArray arrayWithCapacity:u->emojis_count];
		for (size_t i = 0; i < u->emojis_count; ++i) {
			if (u->emojis[i])
				[emojis addObject:@(u->emojis[i])];
		}
		self.client.gifSearchEmojis = emojis;
		return YES;
	}
	case TG_TYPE_updateUserPrivacySettingRules:
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGPrivacyRulesChangedNotification object:self];
		return YES;
	case TG_TYPE_updateUnconfirmedSession:
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGSessionsChangedNotification object:self];
		return YES;
	case TG_TYPE_updateApplicationVerificationRequired: {
		const TGNative_updateApplicationVerificationRequired *u =
				(const TGNative_updateApplicationVerificationRequired *)data;
		NSString *nonce = (u->nonce && u->nonce[0]) ? @(u->nonce) : @"";
		[self.client noteApplicationVerificationWithId:u->verification_id nonce:nonce];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGApplicationVerificationRequiredNotification
							  object:self
							userInfo:@{@"verificationId" : @(u->verification_id),
									   @"nonce" : nonce}];
		return YES;
	}
	case TG_TYPE_updateFreezeState: {
		const TGNative_updateFreezeState *u = (const TGNative_updateFreezeState *)data;
		self.client.freezeStateValue = @{
			@"is_frozen"     : @(u->is_frozen != 0),
			@"freezing_date" : @(u->freezing_date),
			@"deletion_date" : @(u->deletion_date),
			@"appeal_link"   : (u->appeal_link && u->appeal_link[0]) ? @(u->appeal_link) : @"",
		};
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGAccountStatusChangedNotification object:self];
		return YES;
	}
	case TG_TYPE_updateApplicationRecaptchaVerificationRequired: {
		const TGNative_updateApplicationRecaptchaVerificationRequired *u =
				(const TGNative_updateApplicationRecaptchaVerificationRequired *)data;
		self.client.recaptchaVerificationRequestValue = @{
			@"verification_id"  : @(u->verification_id),
			@"action"           : (u->action && u->action[0]) ? @(u->action) : @"",
			@"recaptcha_key_id" : (u->recaptcha_key_id && u->recaptcha_key_id[0]) ? @(u->recaptcha_key_id) : @"",
		};
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGAccountStatusChangedNotification object:self];
		return YES;
	}
	case TG_TYPE_updateUserSubscription: {
		const TGNative_updateUserSubscription *u = (const TGNative_updateUserSubscription *)data;
		NSNumber *userId = @(u->user_id);
		NSMutableDictionary *record = [@{
			@"payload"           : (u->payload && u->payload[0]) ? @(u->payload) : @"",
			@"is_canceled"       : @(u->is_canceled != 0),
			@"is_restored"       : @(u->is_restored != 0),
			@"is_payment_failed" : @(u->is_payment_failed != 0),
		} mutableCopy];
		if (!self.client.userSubscriptionsById)
			self.client.userSubscriptionsById = [NSMutableDictionary dictionary];
		self.client.userSubscriptionsById[userId] = record;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGAccountStatusChangedNotification object:self
							userInfo:@{@"userId" : userId}];
		return YES;
	}
	case TG_TYPE_updateAvailableMessageEffects: {
		const TGNative_updateAvailableMessageEffects *u =
				(const TGNative_updateAvailableMessageEffects *)data;
		NSMutableArray *rxIds = [NSMutableArray arrayWithCapacity:u->reaction_effect_ids_count];
		for (size_t i = 0; i < u->reaction_effect_ids_count; ++i)
			[rxIds addObject:@(u->reaction_effect_ids[i])];
		NSMutableArray *stIds = [NSMutableArray arrayWithCapacity:u->sticker_effect_ids_count];
		for (size_t i = 0; i < u->sticker_effect_ids_count; ++i)
			[stIds addObject:@(u->sticker_effect_ids[i])];
		self.client.reactionMessageEffectIds = rxIds;
		self.client.stickerMessageEffectIds = stIds;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGMessageEffectsChangedNotification object:self];
		return YES;
	}
	case TG_TYPE_updateStopMessageDraft: {
		const TGNative_updateStopMessageDraft *u = (const TGNative_updateStopMessageDraft *)data;
		[self noteStoppedDraft:u->draft_id inChat:u->chat_id topic:u->forum_topic_id];
		return YES;
	}
	case TG_TYPE_updateAllowedBotUsernamePremiumSuffixes: {
		const TGNative_updateAllowedBotUsernamePremiumSuffixes *u =
				(const TGNative_updateAllowedBotUsernamePremiumSuffixes *)data;
		NSMutableArray *suffixes = [NSMutableArray arrayWithCapacity:u->suffixes_count];
		for (size_t i = 0; i < u->suffixes_count; ++i) {
			if (u->suffixes[i])
				[suffixes addObject:@(u->suffixes[i])];
		}
		self.client.allowedBotUsernameSuffixesValue = suffixes;
		return YES;
	}
	case TG_TYPE_updateServiceNotification: {
		const TGNative_updateServiceNotification *u = (const TGNative_updateServiceNotification *)data;
		NSString *text = nil;
		if (u->content.type_id == TG_TYPE_messageText &&
		    u->content.as.messageText.text.text &&
		    u->content.as.messageText.text.text[0]) {
			text = @(u->content.as.messageText.text.text);
		} else if (u->type && u->type[0]) {
			text = @(u->type);
		}
		if (text.length) {
			[[NSNotificationCenter defaultCenter]
					postNotificationName:TGServiceNotificationReceivedNotification
								  object:self userInfo:@{@"text" : text}];
		}
		return YES;
	}
	case TG_TYPE_updateTermsOfService: {
		const TGNative_updateTermsOfService *u = (const TGNative_updateTermsOfService *)data;
		if (!u->terms_of_service_id || !u->terms_of_service_id[0])
			return YES;
		NSString *termsId = @(u->terms_of_service_id);
		if (u->terms_of_service.show_popup) {
			NSString *text = (u->terms_of_service.text.text && u->terms_of_service.text.text[0])
					? @(u->terms_of_service.text.text) : @"";
			[[NSNotificationCenter defaultCenter]
					postNotificationName:TGTermsOfServiceReceivedNotification
								  object:self
								userInfo:@{@"id" : termsId,
										   @"text" : text,
										   @"minAge" : @(u->terms_of_service.min_user_age)}];
		} else {
			[self.client acceptTermsOfService:termsId completion:nil];
		}
		return YES;
	}
	case TG_TYPE_updateContactCloseBirthdays: {
		const TGNative_updateContactCloseBirthdays *u =
				(const TGNative_updateContactCloseBirthdays *)data;
		NSMutableArray *rows = [NSMutableArray arrayWithCapacity:u->close_birthday_users_count];
		for (size_t i = 0; i < u->close_birthday_users_count; ++i) {
			const TGNative_closeBirthdayUser *e = &u->close_birthday_users[i];
			[rows addObject:@{
				@"userId" : @(e->user_id),
				@"day"    : @(e->birthdate.day),
				@"month"  : @(e->birthdate.month),
				@"year"   : @(e->birthdate.year),
			}];
		}
		self.client.contactCloseBirthdays = rows;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGContactCloseBirthdaysChangedNotification object:self];
		return YES;
	}
	case TG_TYPE_updateAccentColors: {
		const TGNative_updateAccentColors *u = (const TGNative_updateAccentColors *)data;
		NSMutableArray *ids = [NSMutableArray arrayWithCapacity:u->available_accent_color_ids_count];
		for (size_t i = 0; i < u->available_accent_color_ids_count; ++i)
			[ids addObject:@(u->available_accent_color_ids[i])];
		self.client.accentColorIds = ids;
		NSMutableArray *colors = [NSMutableArray arrayWithCapacity:u->colors_count];
		for (size_t i = 0; i < u->colors_count; ++i) {
			const TGNative_accentColor *c = &u->colors[i];
			NSMutableArray *light = [NSMutableArray arrayWithCapacity:c->light_theme_colors_count];
			for (size_t j = 0; j < c->light_theme_colors_count; ++j)
				[light addObject:@(c->light_theme_colors[j])];
			NSMutableArray *dark = [NSMutableArray arrayWithCapacity:c->dark_theme_colors_count];
			for (size_t j = 0; j < c->dark_theme_colors_count; ++j)
				[dark addObject:@(c->dark_theme_colors[j])];
			[colors addObject:@{
				@"id" : @(c->id),
				@"built_in_accent_color_id" : @(c->built_in_accent_color_id),
				@"light_theme_colors" : light,
				@"dark_theme_colors" : dark,
				@"min_channel_chat_boost_level" : @(c->min_channel_chat_boost_level),
			}];
		}
		self.client.accentColors = colors;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGAccentColorsChangedNotification object:self];
		return YES;
	}
	case TG_TYPE_updateProfileAccentColors: {
		const TGNative_updateProfileAccentColors *u = (const TGNative_updateProfileAccentColors *)data;
		NSMutableArray *ids = [NSMutableArray arrayWithCapacity:u->available_accent_color_ids_count];
		for (size_t i = 0; i < u->available_accent_color_ids_count; ++i)
			[ids addObject:@(u->available_accent_color_ids[i])];
		self.client.profileAccentColorIds = ids;
		NSMutableArray *parsed = [NSMutableArray arrayWithCapacity:u->colors_count];
		for (size_t i = 0; i < u->colors_count; ++i) {
			NSDictionary *entry = TGNativeDictFrom_profileAccentColor(&u->colors[i]);
			if (entry) [parsed addObject:entry];
		}
		self.client.profileAccentColors = TGParsedProfileAccentColors(parsed);
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGAccentColorsChangedNotification object:self];
		return YES;
	}
	case TG_TYPE_updateAgeVerificationParameters: {
		const TGNative_updateAgeVerificationParameters *u =
				(const TGNative_updateAgeVerificationParameters *)data;
		if (u->parameters.min_age > 0 ||
		    (u->parameters.verification_bot_username && u->parameters.verification_bot_username[0])) {
			self.client.ageVerificationParametersValue = @{
				@"min_age" : @(u->parameters.min_age),
				@"verification_bot_username" : (u->parameters.verification_bot_username && u->parameters.verification_bot_username[0])
						? @(u->parameters.verification_bot_username) : @"",
				@"country" : (u->parameters.country && u->parameters.country[0]) ? @(u->parameters.country) : @"",
			};
		} else {
			self.client.ageVerificationParametersValue = nil;
		}
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGAccountStatusChangedNotification object:self];
		return YES;
	}
	default:
		return NO;
	}
}

@end

// vim:ft=objc
