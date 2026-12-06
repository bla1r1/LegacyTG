#import "TGErrorText.h"

static NSString * const kTGDefaultErrorText = @"Telegram refused that.";

static NSDictionary<NSString *, NSString *> *TGErrorTable(void) {
	static NSDictionary<NSString *, NSString *> *table = nil;
	if (!table) {
		table = @{
			@"PHONE_NUMBER_INVALID" : @"Invalid phone number, please try again.",
			@"PHONE_NUMBER_BANNED" : @"This phone number is banned.",
			@"PHONE_NUMBER_FLOOD" : @"Sorry, you have deleted and re-created your account too many times recently. Please wait for a few days before signing up again.",
			@"PHONE_NUMBER_UNOCCUPIED" : @"This phone number is not registered on Telegram.",
			@"PHONE_CODE_INVALID" : @"Invalid code, please try again.",
			@"PHONE_CODE_EXPIRED" : @"Code expired, please start over.",
			@"PHONE_CODE_EMPTY" : @"Please enter the confirmation code.",
			@"PHONE_CODE_HASH_EMPTY" : @"The confirmation session expired. Please try again.",
			@"CODE_INVALID" : @"Invalid code, please try again.",
			@"EMAIL_CODE_INVALID" : @"Invalid code, please try again.",
			@"PASSWORD_HASH_INVALID" : @"Invalid password",
			@"PASSWORD_EMPTY" : @"Please enter a valid password.",
			@"NEW_PASSWORD_INVALID" : @"Please enter a valid password.",
			@"SRP_ID_INVALID" : @"Password check expired. Please try again.",
			@"SESSION_PASSWORD_NEEDED" : @"Two-step verification password is required.",
			@"EMAIL_INVALID" : @"Please enter a valid email address.",
			@"EMAIL_NOT_ALLOWED" : @"This email address is not allowed.",
			@"EMAIL_VERIFY_EXPIRED" : @"Code expired, please start over.",
			@"TOKEN_INVALID" : @"This login link is invalid or expired.",
			@"AUTH_TOKEN_EXPIRED" : @"This login link has expired.",
			@"AUTH_TOKEN_ALREADY_ACCEPTED" : @"This login link has already been used.",
			@"CHAT_ADMIN_REQUIRED" : @"You need administrator rights to do this.",
			@"CHAT_NOT_MODIFIED" : @"No changes were made.",
			@"CHAT_RESTRICTED" : @"This chat is restricted.",
			@"CHAT_WRITE_FORBIDDEN" : @"You cannot send messages in this chat.",
			@"CHAT_SEND_MEDIA_FORBIDDEN" : @"You cannot send media in this chat.",
			@"CHAT_SEND_POLL_FORBIDDEN" : @"You cannot send polls in this chat.",
			@"CHAT_SEND_STICKERS_FORBIDDEN" : @"You cannot send stickers in this chat.",
			@"CHAT_SEND_GIFS_FORBIDDEN" : @"You cannot send GIFs in this chat.",
			@"CHANNEL_PRIVATE" : @"This channel is private.",
			@"CHANNEL_PUBLIC_GROUP_NA" : @"This group is no longer available.",
			@"CHANNELS_ADMIN_PUBLIC_TOO_MUCH" : @"You have too many public channels.",
			@"USER_NOT_MUTUAL_CONTACT" : @"This user can only be added by mutual contacts.",
			@"USER_PRIVACY_RESTRICTED" : @"This user's privacy settings do not allow this.",
			@"USER_ALREADY_PARTICIPANT" : @"This user is already a member.",
			@"USER_NOT_PARTICIPANT" : @"This user is not a member of the chat.",
			@"USERS_TOO_MUCH" : @"This group has reached its member limit.",
			@"USER_CHANNELS_TOO_MUCH" : @"You have joined too many channels and supergroups.",
			@"USER_IS_BLOCKED" : @"You have blocked this user.",
			@"YOU_BLOCKED_USER" : @"You have blocked this user.",
			@"INPUT_USER_DEACTIVATED" : @"This account has been deleted.",
			@"PEER_ID_INVALID" : @"This chat could not be found.",
			@"USER_ID_INVALID" : @"This user could not be found.",
			@"INVITE_HASH_EXPIRED" : @"This invite link has expired.",
			@"INVITE_HASH_INVALID" : @"This invite link is invalid.",
			@"INVITE_HASH_EMPTY" : @"This invite link is invalid.",
			@"INVITE_REQUEST_SENT" : @"Your request to join has been sent.",
			@"MESSAGE_NOT_MODIFIED" : @"The message was not changed.",
			@"MESSAGE_DELETE_FORBIDDEN" : @"You cannot delete this message.",
			@"MESSAGE_EDIT_TIME_EXPIRED" : @"This message can no longer be edited.",
			@"MESSAGE_TOO_LONG" : @"The message is too long.",
			@"MESSAGE_EMPTY" : @"The message cannot be empty.",
			@"MESSAGE_ID_INVALID" : @"This message could not be found.",
			@"USERNAME_INVALID" : @"This username is invalid.",
			@"USERNAME_OCCUPIED" : @"This username is already taken.",
			@"USERNAME_NOT_MODIFIED" : @"The username was not changed.",
			@"USERNAME_NOT_OCCUPIED" : @"No user or chat has this username.",
			@"STICKERSET_INVALID" : @"This sticker pack could not be found.",
			@"STICKERSET_NOT_MODIFIED" : @"The sticker pack was not changed.",
			@"STICKER_PNG_DIMENSIONS" : @"Sticker dimensions are invalid.",
			@"STICKER_TGS_NOTGS" : @"Invalid animated sticker file.",
			@"STICKER_VIDEO_BIG" : @"Video sticker file is too large.",
			@"BOT_METHOD_INVALID" : @"This action is only available to bots.",
			@"BOT_DOMAIN_INVALID" : @"The bot domain is invalid.",
			@"FRESH_CHANGE_ADMINS_FORBIDDEN" : @"For security, you must wait before changing admins on a new device.",
			@"FRESH_RESET_AUTHORISATION_FORBIDDEN" : @"For security, you must wait before terminating sessions on a new device.",
			@"ABOUT_TOO_LONG" : @"The bio is too long.",
			@"FIRSTNAME_INVALID" : @"This first name is not allowed, please try another.",
			@"LASTNAME_INVALID" : @"Sorry, this last name can't be used.",
			@"BIRTHDATE_INVALID" : @"Please enter a valid birthdate.",
			@"GROUPCALL_FORBIDDEN" : @"You cannot join this call.",
			@"PAYMENT_PROVIDER_INVALID" : @"Payment provider is unavailable.",
			@"REACTION_INVALID" : @"This reaction is not available here.",
			@"POLL_ANSWERS_INVALID" : @"Please provide valid poll options.",
			@"POLL_OPTION_DUPLICATE" : @"Poll options must be unique.",
			@"POLL_OPTION_INVALID" : @"One of the poll options is invalid.",
			@"POLL_QUESTION_INVALID" : @"Please enter a valid poll question.",
			@"PINNED_DIALOGS_TOO_MUCH" : @"You have reached the pinned chats limit.",
			@"FILTERS_TOO_MUCH" : @"You have reached the chat folders limit.",
			@"CALL_PROTOCOL_LAYER_INVALID" : @"The other device needs to update Telegram for this call.",
			@"PARTICIPANT_VERSION_OUTDATED" : @"The other user needs to update Telegram for this call.",
		};
	}
	return table;
}

static BOOL TGIsRawErrorToken(NSString *text) {
	if (!text.length)
		return NO;
	BOOL hasLetter = NO;
	for (NSUInteger i = 0; i < text.length; i++) {
		unichar c = [text characterAtIndex:i];
		if (c >= 'A' && c <= 'Z') {
			hasLetter = YES;
		} else if ((c >= '0' && c <= '9') || c == '_') {
			continue;
		} else {
			return NO;
		}
	}
	return hasLetter;
}

static NSString *TGStripHTTPPrefix(NSString *text) {
	static NSArray<NSString *> *prefixes = nil;
	if (!prefixes) {
		prefixes = @[
			@"Bad Request: ",
			@"Unauthorized: ",
			@"Forbidden: ",
			@"Not Found: ",
			@"Conflict: ",
			@"Internal Server Error: ",
		];
	}
	for (NSString *prefix in prefixes) {
		if ([text hasPrefix:prefix])
			return [[text substringFromIndex:prefix.length]
					stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	}
	return text;
}

NSString *TGErrorTextFromMessage(NSString *message) {
	if (![message isKindOfClass:NSString.class])
		return kTGDefaultErrorText;
	NSString *trimmed = [message stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (!trimmed.length)
		return kTGDefaultErrorText;

	trimmed = TGStripHTTPPrefix(trimmed);
	if (!trimmed.length)
		return kTGDefaultErrorText;

	NSString *mapped = TGErrorTable()[trimmed];
	if (mapped.length)
		return mapped;

	if ([trimmed hasPrefix:@"FLOOD_WAIT_"]) {
		NSInteger secs = [[trimmed substringFromIndex:11] integerValue];
		return secs > 0
				? [NSString stringWithFormat:@"Too many requests. Please wait %ld seconds.", (long)secs]
				: @"Too many requests. Please try again later.";
	}
	if ([trimmed hasPrefix:@"Too Many Requests: retry after "]) {
		NSInteger secs = [[trimmed substringFromIndex:31] integerValue];
		return secs > 0
				? [NSString stringWithFormat:@"Too many requests. Please wait %ld seconds.", (long)secs]
				: @"Too many requests. Please try again later.";
	}
	if ([trimmed hasPrefix:@"SLOWMODE_WAIT_"]) {
		NSInteger secs = [[trimmed substringFromIndex:14] integerValue];
		return secs > 0
				? [NSString stringWithFormat:@"Slow mode is enabled. Please wait %ld seconds.", (long)secs]
				: @"Slow mode is enabled. Please wait before sending another message.";
	}

	if (TGIsRawErrorToken(trimmed))
		return kTGDefaultErrorText;

	return trimmed;
}

NSString *TGErrorTextFromCodeAndMessage(NSInteger code, NSString *message) {
	if (code == 429 && (![message isKindOfClass:NSString.class] || !message.length))
		return @"Too many requests. Please try again later.";
	return TGErrorTextFromMessage(message);
}

/// Official iOS answers every sign-in failure it has no phrase for with
/// Login.UnknownError, and every flood wait with Login.CodeFloodError: the
/// seconds count is not shown at sign-in.
NSString *TGLoginErrorTextFromMessage(NSString *message) {
	NSString *trimmed = [message isKindOfClass:NSString.class]
			? TGStripHTTPPrefix([message stringByTrimmingCharactersInSet:
					[NSCharacterSet whitespaceAndNewlineCharacterSet]])
			: nil;
	// The dictionary path has already mapped the message: a sentence from
	// the table stands, the mapped flood wait becomes the sign-in one.
	if ([trimmed hasPrefix:@"FLOOD_WAIT_"] || [trimmed hasPrefix:@"Too Many Requests"] ||
			[trimmed hasPrefix:@"Too many requests"])
		return @"Too many attempts, please try again later.";
	if (trimmed.length && [TGErrorTable().allValues containsObject:trimmed])
		return trimmed;
	NSString *mapped = trimmed.length ? TGErrorTable()[trimmed] : nil;
	return mapped.length ? mapped : @"An error occurred, please try again later.";
}

NSString *TGErrorTextFromTDError(NSDictionary *error) {
	if (![error isKindOfClass:NSDictionary.class])
		return kTGDefaultErrorText;
	NSInteger code = [error[@"code"] integerValue];
	NSString *message = [error[@"message"] isKindOfClass:NSString.class] ? error[@"message"] : nil;
	return TGErrorTextFromCodeAndMessage(code, message);
}
