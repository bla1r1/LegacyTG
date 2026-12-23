//
// TGContactsStore.m - the Contacts requests, in one place.
//
#import "TGContactsStore.h"
#import "TGLocalization.h"
#import "TGClient.h"
#import "TGClientInternal.h"
#import "TGPhoneNumberRules.h"

NSString *TGAccountInviteLinkFromUsernames(NSDictionary *usernames) {
	if ([usernames isKindOfClass:[NSDictionary class]]) {
		NSArray *active = usernames[@"active_usernames"];
		if ([active isKindOfClass:[NSArray class]] && active.count > 0) {
			NSString *first = active[0];
			if ([first isKindOfClass:[NSString class]] && first.length > 0)
				return [NSString stringWithFormat:@"https://t.me/%@", first];
		}
	}
	return @"https://t.me/";
}

NSArray *TGNormalizePhoneBookContacts(NSArray *rawContacts) {
	if (![rawContacts isKindOfClass:[NSArray class]] || !rawContacts.count)
		return @[];
	NSMutableArray *out = [NSMutableArray array];
	NSMutableSet *seenPhones = [NSMutableSet set];
	NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
	for (NSDictionary *entry in rawContacts) {
		if (![entry isKindOfClass:[NSDictionary class]])
			continue;
		NSString *first = [entry[@"firstName"] isKindOfClass:[NSString class]]
				? [entry[@"firstName"] stringByTrimmingCharactersInSet:ws] : @"";
		NSString *last = [entry[@"lastName"] isKindOfClass:[NSString class]]
				? [entry[@"lastName"] stringByTrimmingCharactersInSet:ws] : @"";
		NSString *rawPhone = [entry[@"phone"] isKindOfClass:[NSString class]]
				? entry[@"phone"] : @"";
		NSString *phone = TGStripPhoneFormatting(rawPhone);
		NSString *digits = [phone hasPrefix:@"+"] ? [phone substringFromIndex:1] : phone;
		if (digits.length < 3 || (!first.length && !last.length))
			continue;
		if ([seenPhones containsObject:phone])
			continue;
		[seenPhones addObject:phone];
		[out addObject:@{
			@"@type"        : @"importedContact",
			@"phone_number" : phone,
			@"first_name"   : first.length ? first : last,
			@"last_name"    : first.length ? last : @"",
			@"note"         : @{@"@type" : @"formattedText", @"text" : @""},
		}];
	}
	return out;
}

NSString *TGStripPhoneFormatting(NSString *formatted) {
	if (![formatted isKindOfClass:[NSString class]] || !formatted.length)
		return @"";
	NSMutableString *out = [NSMutableString stringWithCapacity:formatted.length];
	for (NSUInteger i = 0; i < formatted.length; i++) {
		unichar c = [formatted characterAtIndex:i];
		if (c == '+' && out.length == 0)
			[out appendString:@"+"];
		else if (c >= '0' && c <= '9')
			[out appendFormat:@"%C", c];
	}
	return out;
}

NSString *TGFormatPhoneNumber(NSString *raw) {
	NSString *stripped = TGStripPhoneFormatting(raw);
	if (!stripped.length)
		return @"";
	BOOL hasPlus = [stripped hasPrefix:@"+"];
	NSString *digits = hasPlus ? [stripped substringFromIndex:1] : stripped;
	if (!digits.length)
		return hasPlus ? @"+" : @"";
	if (!hasPlus)
		return digits;
	NSUInteger codeLen = TGPhoneCallingCodeLength(digits);
	if (digits.length <= codeLen)
		return [@"+" stringByAppendingString:digits];
	NSString *code = [digits substringToIndex:codeLen];
	NSString *rest = [digits substringFromIndex:codeLen];
	NSMutableString *grouped = [NSMutableString stringWithFormat:@"+%@ ", code];
	for (NSUInteger i = 0; i < rest.length; i++) {
		// Eleven digits end in a group of five rather than a lone last digit.
		if (i == 3 || i == 6 || (i == 10 && rest.length > 11))
			[grouped appendString:@" "];
		[grouped appendFormat:@"%C", [rest characterAtIndex:i]];
	}
	return grouped;
}

@implementation TGContactsStore

+ (instancetype)shared {
	static TGContactsStore *store = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ store = [[TGContactsStore alloc] init]; });
	return store;
}

#pragma mark - the address book

static NSDictionary *TGContactEntryFromUser(NSDictionary *u) {
	NSArray *active = u[@"usernames"][@"active_usernames"];
	NSString *username = ([active isKindOfClass:[NSArray class]] && active.count > 0)
			? active[0] : (u[@"username"] ?: @"");
	return @{
		@"id"          : u[@"id"] ?: @(0),
		@"first_name"  : u[@"first_name"] ?: @"",
		@"last_name"   : u[@"last_name"] ?: @"",
		@"phone"       : u[@"phone_number"] ?: @"",
		@"username"    : username ?: @"",
		@"photoFileId" : u[@"profile_photo"][@"small"][@"id"] ?: [NSNull null],
		@"status"      : u[@"status"] ?: [NSNull null],
	};
}

- (void)contactsWithCompletion:(void (^)(NSArray *))completion {
	[[TGClient shared] request:@{@"@type" : @"getContacts"} completion:^(NSDictionary *result){
		NSArray *ids = result[@"user_ids"];
		if (![ids isKindOfClass:NSArray.class]){
			if (completion) completion(@[]);
			return;
		}

		NSMutableArray *users = [NSMutableArray arrayWithCapacity:ids.count];
		NSMutableArray *missing = [NSMutableArray array];
		TGClient *client = [TGClient shared];
		for (NSNumber *uid in ids){
			NSDictionary *cached = client.rawUsersById[uid];
			if ([cached isKindOfClass:[NSDictionary class]] && cached[@"id"]) {
				[client cacheProfilePhoto:cached];
				[users addObject:TGContactEntryFromUser(cached)];
			} else {
				[missing addObject:uid];
			}
		}

		__block NSUInteger left = missing.count;
		if (!left){
			if (completion) completion(users);
			return;
		}
		for (NSNumber *uid in missing){
			[client request:@{@"@type" : @"getUser", @"user_id" : uid}
				   completion:^(NSDictionary *u){
				if ([u[@"@type"] isEqualToString:@"user"]){
					if (!client.rawUsersById)
						client.rawUsersById = [[TGObjectLruCache alloc] initWithCapacity:TGRawUserCacheCap];
					if (u[@"id"])
						client.rawUsersById[u[@"id"]] = u;
					// The photo id travels with the row, so the list can show a
					// face rather than a letter for everyone who has one.
					[client cacheProfilePhoto:u];
					[users addObject:TGContactEntryFromUser(u)];
				}
				if (--left == 0 && completion)
					completion(users);
			}];
		}
	}];
}

- (void)importedContactCountWithCompletion:(void (^)(NSInteger))completion {
	[[TGClient shared] request:@{@"@type" : @"getImportedContactCount"}
	   completion:^(NSDictionary *result){
		NSInteger count = 0;
		if ([result isKindOfClass:NSDictionary.class] &&
			![result[@"@type"] isEqualToString:@"error"])
			count = [result[@"count"] integerValue];
		if (completion) completion(count);
	}];
}

- (void)importPhoneBookContacts:(NSArray *)rawContacts
					 completion:(void (^)(NSInteger))completion {
	NSArray *normalized = TGNormalizePhoneBookContacts(rawContacts);
	if (!normalized.count) {
		[self importedContactCountWithCompletion:completion];
		return;
	}
	[[TGClient shared] request:@{
		@"@type"    : @"importContacts",
		@"contacts" : normalized,
	} completion:^(NSDictionary *result){
		(void)result;
		[self importedContactCountWithCompletion:completion];
	}];
}

#pragma mark - making and renaming a contact

- (void)addContactWithUserId:(int64_t)userId
				   firstName:(NSString *)firstName
					lastName:(NSString *)lastName
					   phone:(NSString *)phone
				  completion:(void (^)(BOOL))completion {
	[self addContactWithUserId:userId firstName:firstName lastName:lastName
						 phone:phone note:nil sharePhone:NO completion:completion];
}

- (void)addContactWithUserId:(int64_t)userId
				   firstName:(NSString *)firstName
					lastName:(NSString *)lastName
					   phone:(NSString *)phone
						note:(NSDictionary *)note
				  sharePhone:(BOOL)sharePhone
				  completion:(void (^)(BOOL))completion {
	[[TGClient shared] request:@{
		@"@type"   : @"addContact",
		@"user_id" : @(userId),
		@"contact" : @{
			@"@type"           : @"importedContact",
			@"phone_number"    : phone ?: @"",
			@"first_name"      : firstName ?: @"",
			@"last_name"       : lastName ?: @"",
			@"note"            : note ?: @{@"@type" : @"formattedText", @"text" : @""},
		},
		@"share_phone_number" : @(sharePhone),
	} completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)importContactNamed:(NSString *)firstName
				  lastName:(NSString *)lastName
					 phone:(NSString *)phone
				completion:(void (^)(int64_t))completion {
	NSString *who = [firstName ?: @"" stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	NSString *number = [phone ?: @"" stringByReplacingOccurrencesOfString:@" "
															   withString:@""];
	if (!who.length || !number.length){
		if (completion) completion(0);
		return;
	}
	[[TGClient shared] request:@{
		@"@type"    : @"importContacts",
		@"contacts" : @[@{
			@"@type"        : @"importedContact",
			@"phone_number" : number,
			@"first_name"   : who,
			@"last_name"    : [lastName ?: @"" stringByTrimmingCharactersInSet:
							 [NSCharacterSet whitespaceAndNewlineCharacterSet]],
			@"note"         : @{@"@type" : @"formattedText", @"text" : @""},
		}],
	} completion:^(NSDictionary *result){
		if (completion)
			completion([result[@"user_ids"] count]
					? [result[@"user_ids"][0] longLongValue] : 0);
	}];
}

#pragma mark - the group picker

static NSArray *TGRefusedMemberIds(NSArray *entries) {
	NSMutableArray *ids = [NSMutableArray array];
	if ([entries isKindOfClass:NSArray.class])
		for (NSDictionary *entry in entries)
			if (entry[@"user_id"])
				[ids addObject:entry[@"user_id"]];
	return ids;
}

static NSSet *sPremiumOnly;

BOOL TGRefusedMemberTakesLink(NSNumber *userId) {
	return ![sPremiumOnly containsObject:userId];
}

NSString *TGRefusedMembersText(NSArray *entries) {
	NSArray *ids = TGRefusedMemberIds(entries);
	NSMutableSet *premiumOnly = [NSMutableSet set];
	if (ids.count)
		for (NSDictionary *entry in entries)
			if ([entry[@"premium_required_to_send_messages"] boolValue] && entry[@"user_id"])
				[premiumOnly addObject:entry[@"user_id"]];
	sPremiumOnly = premiumOnly;
	if (!ids.count)
		return nil;
	NSInteger count = (NSInteger)ids.count;
	if (count > 1)
		return TGLocalizedPlural(@"%d user restrict adding them to groups.\nYou can send them an invite link as message instead.",
				@"%d users restrict adding them to groups.\nYou can send them an invite link as message instead.", count);
	NSString *name = [[TGClient shared] nameForUserId:[ids[0] longLongValue]] ?: TGLocalized(@"User");
	// Premium would have let this account invite them (TextContactsAndPremium).
	if ([[entries firstObject][@"premium_would_allow_invite"] boolValue] &&
			!TGRefusedMemberTakesLink(ids[0]))
		return TGLocalizedFormat(@"%@ accepts invitations to groups from contacts and Premium users.", name);
	if ([[entries firstObject][@"premium_would_allow_invite"] boolValue])
		return [NSString stringWithFormat:@"%@\n\n%@",
				TGLocalizedFormat(@"%@ accepts invitations to groups from contacts and Premium users.", name),
				TGLocalized(@"You can try to send an invite link instead.")];
	return TGLocalizedFormat(@"%@ restricts adding them to groups.\nYou can send them an invite link as message instead.", name);
}

/// InviteUsersToBotError and OpenResolvedUrl's sentence for each refusal.
NSString *TGBotInviteErrorText(NSInteger code, NSString *message, NSInteger count) {
	NSString *rpc = [message isKindOfClass:NSString.class] ? message : @"";
	if ([rpc isEqualToString:@"BOT_INVITE_ALREADY_STARTED"])
		return count == 1 ? TGLocalized(@"This user already has a chat with the bot.")
				: TGLocalized(@"These users already have a chat with the bot.");
	if ([rpc isEqualToString:@"USER_PRIVACY_RESTRICTED"])
		return TGLocalized(@"Privacy settings of this user don't allow inviting them to bots.");
	if ([rpc isEqualToString:@"BOT_INVITE_TOO_MANY"])
		return TGLocalized(@"You can invite up to 10 users at a time.");
	if ([@[@"BOT_INVALID", @"BOT_OWNER_REQUIRED", @"BOT_INVITE_NOT_OWNER", @"USER_BOT_INVALID"] containsObject:rpc])
		return TGLocalized(@"Only the owner of the bot can invite users.");
	if (code == 429 || [rpc isEqualToString:@"PEER_FLOOD"] || [rpc hasPrefix:@"FLOOD_WAIT_"] ||
			[rpc hasPrefix:@"FLOOD_PREMIUM_WAIT_"])
		return TGLocalized(@"Too many attempts. Please try again later.");
	return TGLocalized(@"Unable to invite users. Please try again later.");
}

- (void)inviteUsers:(NSArray *)userIds
			  toBot:(int64_t)botUserId
		 completion:(void (^)(NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"       : @"inviteUsersToBot",
		@"bot_user_id" : @(botUserId),
		@"user_ids"    : userIds ?: @[],
	} completion:^(NSDictionary *result){
		if (!completion)
			return;
		if ([result[@"@type"] isEqualToString:@"ok"])
			completion(nil);
		else
			completion(TGBotInviteErrorText([result[@"code"] integerValue], result[@"message"],
					(NSInteger)userIds.count));
	}];
}

- (void)addUser:(int64_t)userId
		 toChat:(int64_t)chatId
	 completion:(void (^)(BOOL, NSArray *, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"         : @"addChatMember",
		@"chat_id"       : @(chatId),
		@"user_id"       : @(userId),
		@"forward_limit" : @(100),
	} completion:^(NSDictionary *result){
		if (!completion)
			return;
		NSArray *entries = result[@"failed_to_add_members"];
		NSArray *failed = TGRefusedMemberIds(entries);
		BOOL errored = [result[@"@type"] isEqualToString:@"error"];
		completion(!errored && failed.count == 0, failed, TGRefusedMembersText(entries));
	}];
}

- (void)addUsers:(NSArray *)userIds
		  toChat:(int64_t)chatId
	  completion:(void (^)(BOOL, NSArray *, NSString *))completion {
	if (!userIds.count){
		if (completion) completion(NO, @[], nil);
		return;
	}
	[[TGClient shared] request:@{
		@"@type"         : @"addChatMembers",
		@"chat_id"       : @(chatId),
		@"user_ids"      : userIds,
	} completion:^(NSDictionary *result){
		if (!completion)
			return;
		NSArray *entries = result[@"failed_to_add_members"];
		NSArray *failed = TGRefusedMemberIds(entries);
		BOOL errored = [result[@"@type"] isEqualToString:@"error"];
		completion(!errored && failed.count == 0, failed, TGRefusedMembersText(entries));
	}];
}

- (void)createGroupNamed:(NSString *)title
			   withUsers:(NSArray *)userIds
			  completion:(void (^)(int64_t, NSArray *, NSString *))completion {
	if (!title.length || !userIds.count){
		if (completion) completion(0, userIds ?: @[], nil);
		return;
	}
	[[TGClient shared] request:@{
		@"@type"                    : @"createNewBasicGroupChat",
		@"user_ids"                 : userIds,
		@"title"                    : title,
		@"message_auto_delete_time" : @(0),
	} completion:^(NSDictionary *result){
		if (!completion)
			return;
		// Someone whose privacy settings refuse group invitations is reported
		// rather than silently missing from the new group.
		NSArray *entries = result[@"failed_to_add_members"][@"failed_to_add_members"];
		completion([result[@"chat_id"] longLongValue], TGRefusedMemberIds(entries), TGRefusedMembersText(entries));
	}];
}

@end
