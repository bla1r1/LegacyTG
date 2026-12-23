//
// TGGroupStore+Groups.m - copied from TGClient+Groups.m for the group store.
//
#import "TGLocalization.h"
#import "TGGroupStore.h"
#import "TGClient.h"
#import "TGStarsStore.h"
#import "TGProfilePhotos.h"
#import "TGClientInternal.h"
#import "TGErrorText.h"

//
// TGClient+Groups.m - making a group, who is in it, and the links that let
// people in.
//
// A chat could be left and read and nothing else: there was no request in
// this app that created one, added anyone, or produced a link. This is that
// half. Basic groups and supergroups differ in where their member list lives
// and in almost nothing else a screen cares about, so the calls here take a
// chat id and work out the rest.
//
#import "TGClientInternal.h"
#import "TGErrorText.h"

/// A member as a MessageSender, which is the only way setChatMemberStatus and
/// banChatMember will name one.
NSDictionary *TGGMemberSender(int64_t userId) {
	return @{@"@type" : @"messageSenderUser", @"user_id" : @(userId)};
}

/// The rights an administrator gets here. Not every box their client offers:
/// the ones that make sense for a group someone is promoted to run, with
/// promoting others and staying anonymous deliberately off.
static NSDictionary *TGGAdminRights(void) {
	return @{
		@"@type"                   : @"chatAdministratorRights",
		@"can_manage_chat"         : @YES,
		@"can_change_info"         : @YES,
		@"can_delete_messages"     : @YES,
		@"can_invite_users"        : @YES,
		@"can_restrict_members"    : @YES,
		@"can_pin_messages"        : @YES,
		@"can_manage_topics"       : @YES,
		@"can_manage_video_chats"  : @YES,
		@"can_post_messages"       : @NO,
		@"can_edit_messages"       : @NO,
		@"can_promote_members"     : @NO,
		@"can_post_stories"        : @NO,
		@"can_edit_stories"        : @NO,
		@"can_delete_stories"      : @NO,
		@"can_manage_direct_messages" : @NO,
		@"can_manage_tags"         : @NO,
		@"can_send_welcome_messages"  : @NO,
		@"is_anonymous"            : @NO,
	};
}

/// A member's status as one short word, for a row that has to say what
/// someone is.
NSString *TGGroupMemberStatusName(NSDictionary *status) {
	NSString *kind = status[@"@type"] ?: @"";
	if ([kind isEqualToString:@"chatMemberStatusCreator"])       return @"owner";
	if ([kind isEqualToString:@"chatMemberStatusAdministrator"]) return @"admin";
	if ([kind isEqualToString:@"chatMemberStatusRestricted"])    return @"restricted";
	if ([kind isEqualToString:@"chatMemberStatusBanned"])        return @"banned";
	if ([kind isEqualToString:@"chatMemberStatusLeft"])          return @"left";
	return @"member";
}

BOOL TGGroupMemberCanBePromoted(int64_t chatId, BOOL iAmOwner, BOOL theyAreAdmin,
		int64_t inviterId, int64_t myId) {
	// A supergroup's chat id is -100xxxxxxxxxx; a basic group's is short.
	BOOL basicGroup = chatId < 0 && chatId > -1000000000000LL;
	if (!basicGroup || iAmOwner)
		return YES;
	return !theyAreAdmin && inviterId != 0 && inviterId == myId;
}

/// Flattens chatInviteLink down to what a row shows and a tap needs.
static NSDictionary *TGGFlattenInviteLink(NSDictionary *link) {
	return @{
		@"link"        : link[@"invite_link"] ?: @"",
		@"name"        : link[@"name"] ?: @"",
		@"members"     : link[@"member_count"] ?: @(0),
		@"memberLimit" : link[@"member_limit"] ?: @(0),
		@"primary"     : link[@"is_primary"] ?: @NO,
		@"revoked"     : link[@"is_revoked"] ?: @NO,
		@"requests"    : link[@"pending_join_request_count"] ?: @(0),
		@"expireDate"  : link[@"expiration_date"] ?: @(0),
	};
}

NSDictionary *TGInviteCardTexts(NSDictionary *card) {
	BOOL channel = [card[@"isChannel"] boolValue], request = [card[@"needsRequest"] boolValue];
	NSInteger members = [card[@"members"] integerValue];
	NSString *count = [card[@"memberIds"] count]
			? TGLocalizedPlural(@"%d member:", @"%d members:", members)
			: channel ? TGLocalizedPlural(@"%d subscriber", @"%d subscribers", members)
			: TGLocalizedPlural(@"%d member", @"%d members", members);
	NSString *button = channel
			? (request ? @"Request to Join Channel" : @"Join Channel")
			: (request ? @"Request to Join Group" : @"Join Group");
	NSString *note = !request ? nil : channel
			? @"This channel accepts new subscribers only after they are approved by its admins."
			: @"This group accepts new members only after they are approved by its admins.";
	return @{
		@"count"  : members > 0 ? count : @"",
		@"mark"   : [card[@"scam"] boolValue] ? TGLocalized(@"Scam")
				: [card[@"fake"] boolValue] ? TGLocalized(@"Fake") : @"",
		@"button" : TGLocalized(button),
		@"note"   : note ? TGLocalized(note) : @"",
	};
}

@implementation TGGroupStore (Groups)

#pragma mark - making one

/// A basic group is what their New Group makes: up to 200 people, no
/// username, and it becomes a supergroup on its own when it needs to. It must
/// be created with at least one other member - TDLib refuses an empty one.
- (void)createGroupNamed:(NSString *)title
			   withUsers:(NSArray *)userIds
			  completion:(void (^)(int64_t chatId, NSArray *failedUserIds))completion {
	if (!title.length || !userIds.count){
		if (completion) completion(0, userIds ?: @[]);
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
		NSMutableArray *failed = [NSMutableArray array];
		for (NSDictionary *entry in result[@"failed_to_add_members"][@"failed_to_add_members"])
			if (entry[@"user_id"])
				[failed addObject:entry[@"user_id"]];
		completion([result[@"chat_id"] longLongValue], failed);
	}];
}

/// A supergroup or a channel: a username, no member ceiling worth the name,
/// and a history that outlives its members.
- (void)createSupergroupNamed:(NSString *)title
				  description:(NSString *)description
					isChannel:(BOOL)isChannel
				   completion:(void (^)(int64_t chatId))completion {
	if (!title.length){
		if (completion) completion(0);
		return;
	}
	[[TGClient shared] request:@{
		@"@type"                    : @"createNewSupergroupChat",
		@"title"                    : title,
		@"is_forum"                 : @NO,
		@"is_channel"               : @(isChannel),
		@"description"              : description ?: @"",
		// A chat that is not tied to a place sends the origin with an empty
		// address; TDLib wants the field whether or not there is a pin.
		@"location"                 : @{
			@"@type"   : @"chatLocation",
			@"location": @{@"@type" : @"location",
						   @"latitude" : @0, @"longitude" : @0,
						   @"horizontal_accuracy" : @0},
			@"address" : @"",
		},
		@"message_auto_delete_time" : @(0),
		@"for_import"               : @NO,
	} completion:^(NSDictionary *result){
		if (completion)
			completion([result[@"id"] longLongValue]);
	}];
}

/// Past 200 members, or when a group needs a username or admins with rights,
/// a basic group has to become a supergroup. The chat id changes.
- (void)upgradeGroupToSupergroup:(int64_t)chatId
					  completion:(void (^)(int64_t newChatId))completion {
	[[TGClient shared] request:@{@"@type" : @"upgradeBasicGroupChatToSupergroupChat",
					@"chat_id" : @(chatId)}
	   completion:^(NSDictionary *result){
		if (completion)
			completion([result[@"id"] longLongValue]);
	}];
}

#pragma mark - who is in it

/// The basic group's record, which is what a basic-group id resolves to before
/// any chat exists in the local database. `getBasicGroupFullInfo` is the other
/// half the profile reads; this one carries the member count and the status
/// word the debug resolver shows beside the name.
- (void)basicGroupInfo:(int64_t)basicGroupId
			completion:(void (^)(NSDictionary *info))completion {
	if (!basicGroupId){
		if (completion) completion(nil);
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"getBasicGroup", @"basic_group_id" : @(basicGroupId)}
	   completion:^(NSDictionary *group){
		if ([group[@"@type"] isEqualToString:@"error"]){
			if (completion) completion(nil);
			return;
		}
		// getBasicGroup carries no name; the chat record does. Resolving it
		// here means the resolver row can show the group as a name with a
		// member count rather than as an id with a result.
		[[TGClient shared] request:@{@"@type" : @"createBasicGroupChat",
						@"basic_group_id" : @(basicGroupId),
						@"force" : @NO}
		   completion:^(NSDictionary *chat){
			[[TGClient shared] mergeChat:chat];
			if (completion)
				completion(@{
					@"id"         : group[@"id"] ?: @(basicGroupId),
					@"title"      : chat[@"title"] ?: @"Group",
					@"members"    : group[@"member_count"] ?: @(0),
					@"status"     : TGGroupMemberStatusName(group[@"status"]),
					@"active"     : group[@"is_active"] ?: @NO,
					@"upgradedTo" : group[@"upgraded_to_supergroup_id"] ?: @(0),
				});
		}];
	}];
}

/// `forwardLimit` is how much of the history the new member sees in a basic
/// group; a supergroup ignores it and shows everything.
- (void)addUser:(int64_t)userId
		 toChat:(int64_t)chatId
	 completion:(void (^)(BOOL ok, NSArray *failedUserIds))completion {
	[[TGClient shared] request:@{
		@"@type"         : @"addChatMember",
		@"chat_id"       : @(chatId),
		@"user_id"       : @(userId),
		@"forward_limit" : @(100),
	} completion:^(NSDictionary *result){
		if (!completion)
			return;
		NSMutableArray *failed = [NSMutableArray array];
		for (NSDictionary *entry in result[@"failed_to_add_members"])
			if (entry[@"user_id"])
				[failed addObject:entry[@"user_id"]];
		BOOL errored = [result[@"@type"] isEqualToString:@"error"];
		completion(!errored && failed.count == 0, failed);
	}];
}

/// The picker's batch, in one request instead of one request per tick.
/// Same failed-half answer as the single-member call, so one sheet covers
/// everyone the server said no to.
- (void)addUsers:(NSArray *)userIds
		  toChat:(int64_t)chatId
	  completion:(void (^)(BOOL ok, NSArray *refused))completion {
	if (!userIds.count){
		if (completion) completion(NO, @[]);
		return;
	}
	[[TGClient shared] request:@{
		@"@type"         : @"addChatMembers",
		@"chat_id"       : @(chatId),
		@"user_ids"      : userIds,
	} completion:^(NSDictionary *result){
		if (!completion)
			return;
		NSMutableArray *failed = [NSMutableArray array];
		for (NSDictionary *entry in result[@"failed_to_add_members"])
			if (entry[@"user_id"])
				[failed addObject:entry[@"user_id"]];
		BOOL errored = [result[@"@type"] isEqualToString:@"error"];
		completion(!errored && failed.count == 0, failed);
	}];
}

/// One member's own record - status, rights, the renewal date of a
/// restriction. The member list is the aggregate; this is the detail.
- (void)chatMember:(int64_t)userId
			 inChat:(int64_t)chatId
		completion:(void (^)(NSDictionary *member))completion {
	if (!userId){
		if (completion) completion(nil);
		return;
	}
	[[TGClient shared] request:@{
		@"@type"     : @"getChatMember",
		@"chat_id"   : @(chatId),
		@"member_id" : TGGMemberSender(userId),
	} completion:^(NSDictionary *result){
		if (completion)
			completion([result[@"@type"] isEqualToString:@"error"] ? nil : result);
	}];
}

/// What members of a chat may do, as one of three presets - the full set of
/// fifteen booleans is not a sheet of switches anyone reads on a phone.
/// "All" and "read only" are the two ends, and "text" is the middle TDLib
/// itself keeps: messages and previews, no media.
+ (NSDictionary *)chatPermissionsForPreset:(NSString *)preset {
	BOOL everything, basic;
	if ([preset isEqualToString:@"all"]){
		everything = YES; basic = YES;
	} else if ([preset isEqualToString:@"text"]){
		everything = NO; basic = YES;
	} else {
		everything = NO; basic = NO;
	}
	return @{
		@"@type"                  : @"chatPermissions",
		@"can_send_basic_messages": @(basic),
		@"can_send_audios"        : @(everything),
		@"can_send_documents"     : @(everything),
		@"can_send_photos"        : @(everything),
		@"can_send_videos"        : @(everything),
		@"can_send_video_notes"   : @(everything),
		@"can_send_voice_notes"   : @(everything),
		@"can_send_polls"         : @(everything),
		@"can_send_other_messages": @(everything),
		@"can_add_link_previews"  : @(basic),
		@"can_react_to_messages"  : @(everything),
		// These four are default member rights that reach past posting:
		// renaming the group, pinning, creating topics and editing tags.
		// A message preset never turns them on; setChatPermissionsFromPreset
		// carries whatever the chat already allows instead.
		@"can_edit_tag"           : @NO,
		@"can_change_info"        : @NO,
		@"can_invite_users"       : @(basic),
		@"can_pin_messages"       : @NO,
		@"can_create_topics"      : @NO,
	};
}

- (void)setChatPermissionsFromPreset:(NSString *)preset
							   inChat:(int64_t)chatId
						  completion:(void (^)(BOOL ok))completion {
	NSMutableDictionary *permissions =
			[[TGGroupStore chatPermissionsForPreset:preset] mutableCopy];
	// The four admin-like flags are not part of what a posting preset means.
	// Keep what the chat already has rather than silently changing them.
	NSDictionary *current = [TGClient shared].chatsById[@(chatId)][@"permissions"];
	if ([current isKindOfClass:NSDictionary.class]){
		for (NSString *key in @[@"can_change_info", @"can_pin_messages",
								@"can_create_topics", @"can_edit_tag"]){
			if ([current[key] isKindOfClass:NSNumber.class])
				permissions[key] = current[key];
		}
	}
	[[TGClient shared] request:@{
		@"@type"       : @"setChatPermissions",
		@"chat_id"     : @(chatId),
		@"permissions" : permissions,
	} completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

/// Handing the whole chat over. TDLib demands the password once two-factor
/// authentication is on, which is the request's third field; the confirm
/// sheet says why this one cannot be undone.
- (void)transferOwnershipOfChat:(int64_t)chatId
						 toUser:(int64_t)userId
					   password:(NSString *)password
					 completion:(void (^)(BOOL ok))completion {
	[[TGClient shared] request:@{
		@"@type"      : @"transferChatOwnership",
		@"chat_id"    : @(chatId),
		@"user_id"    : @(userId),
		@"password"   : password ?: @"",
	} completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}
/// Search inside a chat's members. An empty query is the whole list, which is
/// how a member screen fills it[TGClient shared]. Entries carry "id", "name" and "status".
- (void)searchMembersInChat:(int64_t)chatId
					  query:(NSString *)query
				 completion:(void (^)(NSArray *members))completion {
	__weak TGClient *weakSelf = [TGClient shared];
	[[TGClient shared] request:@{
		@"@type"   : @"searchChatMembers",
		@"chat_id" : @(chatId),
		@"query"   : query ?: @"",
		@"limit"   : @(100),
		@"filter"  : @{@"@type" : @"chatMembersFilterMembers"},
	} completion:^(NSDictionary *result){
		TGClient *me = weakSelf;
		NSMutableArray *out = [NSMutableArray array];
		for (NSDictionary *member in result[@"members"]){
			int64_t userId = [member[@"member_id"][@"user_id"] longLongValue];
			if (!userId)
				continue;
			[out addObject:@{
				@"id"     : @(userId),
				@"name"   : [me nameForUserId:userId] ?: @"",
				@"status" : TGGroupMemberStatusName(member[@"status"]),
			}];
		}
		if (completion)
			completion(out);
	}];
}

static NSCache *TGRankCache(void) {
	static NSCache *cache = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		cache = [[NSCache alloc] init];
		cache.countLimit = 32;
	});
	return cache;
}

- (NSDictionary *)cachedRanksOfChat:(int64_t)chatId {
	return [TGRankCache() objectForKey:@(chatId)];
}

- (void)ranksOfChat:(int64_t)chatId completion:(void (^)(NSDictionary *ranks))completion {
	// A basic group's id is the negated group id, above the supergroup range.
	BOOL basic = chatId < 0 && chatId > -1000000000000LL;
	NSDictionary *request = basic
			? @{@"@type" : @"getBasicGroupFullInfo", @"basic_group_id" : @(-chatId)}
			: @{@"@type" : @"getChatAdministrators", @"chat_id" : @(chatId)};
	[[TGClient shared] request:request completion:^(NSDictionary *result){
		if (![result isKindOfClass:NSDictionary.class] || [result[@"@type"] isEqualToString:@"error"]){
			if (completion) completion(nil);
			return;
		}
		NSMutableDictionary *ranks = [NSMutableDictionary dictionary];
		for (NSDictionary *admin in result[@"administrators"])
			ranks[@([admin[@"user_id"] longLongValue])] = @{
				@"role" : [admin[@"is_owner"] boolValue] ? @"owner" : @"admin",
				@"tag"  : admin[@"custom_title"] ?: @"",
			};
		for (NSDictionary *member in result[@"members"]){
			NSString *role = TGMemberStatusName(member[@"status"]);
			NSString *tag = member[@"tag"] ?: @"";
			if (tag.length || [role isEqualToString:@"owner"] || [role isEqualToString:@"admin"])
				ranks[@([member[@"member_id"][@"user_id"] longLongValue])] = @{@"role" : role, @"tag" : tag};
		}
		[TGRankCache() setObject:ranks forKey:@(chatId)];
		dispatch_async(dispatch_get_main_queue(), ^{
			if (completion) completion(ranks);
		});
	}];
}

/// Only the administrators, which is a different request from the members and
/// the only one that says who the owner is. Entries carry "id", "name",
/// "owner" and "editable" - the last says whether this account may change
/// that administrator at all.
- (void)administratorsOfChat:(int64_t)chatId
				  completion:(void (^)(NSArray *admins))completion {
	__weak TGClient *weakSelf = [TGClient shared];
	[[TGClient shared] request:@{@"@type" : @"getChatAdministrators", @"chat_id" : @(chatId)}
	   completion:^(NSDictionary *result){
		TGClient *me = weakSelf;
		NSMutableArray *out = [NSMutableArray array];
		for (NSDictionary *admin in result[@"administrators"]){
			int64_t userId = [admin[@"user_id"] longLongValue];
			if (!userId)
				continue;
			[out addObject:@{
				@"id"       : @(userId),
				@"name"     : [me nameForUserId:userId] ?: @"",
				@"owner"    : admin[@"is_owner"] ?: @NO,
				@"status"   : [admin[@"is_owner"] boolValue] ? @"owner" : @"admin",
				@"tag"      : admin[@"custom_title"] ?: @"",
				@"editable" : admin[@"can_be_edited"] ?: @NO,
			}];
		}
		if (completion)
			completion(out);
	}];
}

/// Promote to administrator, demote back to a plain member, or restrict.
/// `status` is "administrator", "member" or "left"; anything else is refused
/// rather than guessed at, because the wrong one here removes people.
- (void)setMember:(int64_t)userId
		   inChat:(int64_t)chatId
		   status:(NSString *)status
	   completion:(void (^)(BOOL ok))completion {
	NSDictionary *statusObject = nil;
	if ([status isEqualToString:@"administrator"])
		statusObject = @{@"@type"  : @"chatMemberStatusAdministrator",
						 @"rights" : TGGAdminRights(),
						 @"can_be_edited" : @YES};
	else if ([status isEqualToString:@"member"])
		statusObject = @{@"@type" : @"chatMemberStatusMember",
						 @"member_until_date" : @(0)};
	else if ([status isEqualToString:@"left"])
		statusObject = @{@"@type" : @"chatMemberStatusLeft"};

	if (!statusObject){
		if (completion) completion(NO);
		return;
	}

	[[TGClient shared] request:@{
		@"@type"     : @"setChatMemberStatus",
		@"chat_id"   : @(chatId),
		@"member_id" : TGGMemberSender(userId),
		@"status"    : statusObject,
	} completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)setAdminRights:(NSDictionary *)rights
		   customTitle:(NSString *)customTitle
			   forUser:(int64_t)userId
				inChat:(int64_t)chatId
			completion:(void (^)(BOOL ok, NSString *error))completion {
	NSMutableDictionary *merged = [TGGAdminRights() mutableCopy];
	if ([rights isKindOfClass:NSDictionary.class]) {
		for (NSString *k in rights)
			merged[k] = rights[k];
	}
	NSMutableDictionary *statusObject = [@{
		@"@type" : @"chatMemberStatusAdministrator",
		@"rights" : merged,
		@"can_be_edited" : @YES,
	} mutableCopy];
	if (customTitle.length)
		statusObject[@"custom_title"] = customTitle;
	[[TGClient shared] request:@{
		@"@type"     : @"setChatMemberStatus",
		@"chat_id"   : @(chatId),
		@"member_id" : TGGMemberSender(userId),
		@"status"    : statusObject,
	} completion:^(NSDictionary *result){
		BOOL ok = ![result[@"@type"] isEqualToString:@"error"];
		if (completion)
			completion(ok, ok ? nil : TGErrorTextFromTDError(result));
	}];
}

- (void)addBot:(int64_t)botId toChat:(int64_t)chatId parameter:(NSString *)parameter
		rights:(NSDictionary *)rights completion:(void (^)(NSString *error))completion {
	// The start message invites the bot by itself, but only to a group.
	void (^start)(void) = ^{
		[[TGClient shared] request:@{@"@type" : @"sendBotStartMessage", @"bot_user_id" : @(botId),
									 @"chat_id" : @(chatId), @"parameter" : parameter ?: @""}
		   completion:^(NSDictionary *result){
			if (completion)
				completion([result[@"@type"] isEqualToString:@"error"] ? TGErrorTextFromTDError(result) : nil);
		}];
	};
	if (!rights.count){
		start();
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"setChatMemberStatus", @"chat_id" : @(chatId),
								 @"member_id" : TGGMemberSender(botId),
								 @"status" : @{@"@type" : @"chatMemberStatusAdministrator",
											   @"can_be_edited" : @YES, @"rights" : rights}}
	   completion:^(NSDictionary *result){
		if ([result[@"@type"] isEqualToString:@"error"]){
			if (completion) completion(TGErrorTextFromTDError(result));
		} else if (parameter.length)
			start();
		else if (completion)
			completion(nil);
	}];
}

- (void)bannedMembersOfChat:(int64_t)chatId
				 completion:(void (^)(NSArray *members))completion {
	[[TGClient shared] request:@{
		@"@type" : @"searchChatMembers",
		@"chat_id" : @(chatId),
		@"query" : @"",
		@"limit" : @(100),
		@"filter" : @{@"@type" : @"chatMembersFilterBanned"},
	} completion:^(NSDictionary *result){
		NSMutableArray *out = [NSMutableArray array];
		for (NSDictionary *m in result[@"members"]) {
			if (![m isKindOfClass:NSDictionary.class]) continue;
			NSDictionary *sender = m[@"member_id"];
			int64_t uid = [sender[@"user_id"] longLongValue];
			if (!uid) continue;
			NSString *name = [[TGClient shared] nameForUserId:uid] ?: @"User";
			// A banned member's inviter is the admin who removed them.
			int64_t byId = [m[@"inviter_user_id"] longLongValue];
			NSString *by = byId ? [[TGClient shared] nameForUserId:byId] : nil;
			[out addObject:@{@"id": @(uid), @"name": name, @"status": m[@"status"] ?: @{}, @"by": by ?: @""}];
		}
		if (completion) completion(out);
	}];
}

- (void)permissionsOfChat:(int64_t)chatId
			   completion:(void (^)(NSDictionary *permissions, BOOL forum))completion {
	[[TGClient shared] request:@{@"@type" : @"getChat", @"chat_id" : @(chatId)} completion:^(NSDictionary *chat){
		NSDictionary *permissions = [chat[@"permissions"] isKindOfClass:NSDictionary.class] ? chat[@"permissions"] : nil;
		BOOL forum = [chat[@"view_as_topics"] boolValue] || [chat[@"is_forum"] boolValue];
		if (completion)
			completion(permissions, forum);
	}];
}

- (void)restrictedMembersOfChat:(int64_t)chatId
					 completion:(void (^)(NSArray *members))completion {
	[[TGClient shared] request:@{
		@"@type" : @"searchChatMembers",
		@"chat_id" : @(chatId),
		@"query" : @"",
		@"limit" : @(100),
		@"filter" : @{@"@type" : @"chatMembersFilterRestricted"},
	} completion:^(NSDictionary *result){
		NSMutableArray *out = [NSMutableArray array];
		for (NSDictionary *m in result[@"members"]) {
			if (![m isKindOfClass:NSDictionary.class]) continue;
			int64_t uid = [m[@"member_id"][@"user_id"] longLongValue];
			if (!uid) continue;
			NSString *name = [[TGClient shared] nameForUserId:uid] ?: @"User";
			// A banned member's inviter is the admin who removed them.
			int64_t byId = [m[@"inviter_user_id"] longLongValue];
			NSString *by = byId ? [[TGClient shared] nameForUserId:byId] : nil;
			[out addObject:@{@"id": @(uid), @"name": name, @"status": m[@"status"] ?: @{}, @"by": by ?: @""}];
		}
		if (completion) completion(out);
	}];
}

static void TGGReply(NSDictionary *result, void (^completion)(BOOL, NSString *)) {
	if (!completion)
		return;
	BOOL error = [result[@"@type"] isEqualToString:@"error"];
	completion(!error, error ? result[@"message"] : nil);
}

- (void)setChatPermissions:(NSDictionary *)permissions
					inChat:(int64_t)chatId
				completion:(void (^)(BOOL ok, NSString *error))completion {
	NSMutableDictionary *p = [permissions mutableCopy] ?: [NSMutableDictionary dictionary];
	p[@"@type"] = @"chatPermissions";
	[[TGClient shared] request:@{@"@type" : @"setChatPermissions", @"chat_id" : @(chatId),
			@"permissions" : p} completion:^(NSDictionary *result){ TGGReply(result, completion); }];
}

- (void)restrictMember:(int64_t)userId
				inChat:(int64_t)chatId
		   permissions:(NSDictionary *)permissions
				 until:(int32_t)until
			completion:(void (^)(BOOL ok, NSString *error))completion {
	NSMutableDictionary *p = [permissions mutableCopy] ?: [NSMutableDictionary dictionary];
	p[@"@type"] = @"chatPermissions";
	[[TGClient shared] request:@{
		@"@type"     : @"setChatMemberStatus",
		@"chat_id"   : @(chatId),
		@"member_id" : TGGMemberSender(userId),
		@"status"    : @{@"@type" : @"chatMemberStatusRestricted", @"is_member" : @YES,
						 @"restricted_until_date" : @(until), @"permissions" : p},
	} completion:^(NSDictionary *result){ TGGReply(result, completion); }];
}

- (void)setAvailableReactions:(NSArray *)emojis
					 maxCount:(NSInteger)maxCount
					   inChat:(int64_t)chatId
				   completion:(void (^)(BOOL ok, NSString *error))completion {
	NSInteger count = MAX(1, MIN(maxCount, 11));
	NSDictionary *reactions;
	if (!emojis) {
		reactions = @{@"@type" : @"chatAvailableReactionsAll", @"max_reaction_count" : @(count)};
	} else {
		NSMutableArray *list = [NSMutableArray array];
		for (NSString *emoji in emojis)
			[list addObject:@{@"@type" : @"reactionTypeEmoji", @"emoji" : emoji}];
		reactions = @{@"@type" : @"chatAvailableReactionsSome", @"reactions" : list,
					  @"max_reaction_count" : @(count)};
	}
	[[TGClient shared] request:@{@"@type" : @"setChatAvailableReactions", @"chat_id" : @(chatId),
			@"available_reactions" : reactions} completion:^(NSDictionary *result){ TGGReply(result, completion); }];
}

- (void)setSlowModeDelay:(NSInteger)seconds
				  inChat:(int64_t)chatId
			  completion:(void (^)(BOOL ok, NSString *error))completion {
	[[TGClient shared] request:@{@"@type" : @"setChatSlowModeDelay", @"chat_id" : @(chatId),
			@"slow_mode_delay" : @(seconds)} completion:^(NSDictionary *result){ TGGReply(result, completion); }];
}

/// Banning is not the same as removing: a banned member cannot come back on
/// an invite link. `revokeMessages` also deletes what they wrote.
- (void)banMember:(int64_t)userId
		   inChat:(int64_t)chatId
   revokeMessages:(BOOL)revokeMessages
	   completion:(void (^)(BOOL ok))completion {
	[[TGClient shared] request:@{
		@"@type"            : @"banChatMember",
		@"chat_id"          : @(chatId),
		@"member_id"        : TGGMemberSender(userId),
		// Zero is forever, which is what banning from a phone means.
		@"banned_until_date": @(0),
		@"revoke_messages"  : @(revokeMessages),
	} completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

#pragma mark - what it is called

/// The supergroup id behind a chat id, asked for rather than guessed:
/// toggles below name a supergroup, all the app has is the chat. A basic
/// group has no supergroup; the completion answers 0 and nobody is toggled.
- (void)supergroupIdForChat:(int64_t)chatId
				 completion:(void (^)(int64_t supergroupId))completion {
	__weak TGClient *weakSelf = [TGClient shared];
	[[TGClient shared] request:@{@"@type" : @"getChat", @"chat_id" : @(chatId)}
	   completion:^(NSDictionary *chat){
		NSString *kind = chat[@"type"][@"@type"];
		NSString *id_ = chat[@"type"][@"supergroup_id"];
		if ([kind isEqualToString:@"chatTypeSupergroup"] && id_){
			if (completion) completion([id_ longLongValue]);
			return;
		}
		// A basic group turns into a supergroup the moment this matters;
		// the row the list cached can name the newer shape for us.
		id row = weakSelf.chatsById[@(chatId)][@"supergroupId"];
		if ([row isKindOfClass:NSNumber.class] && [row longLongValue]){
			if (completion) completion([row longLongValue]);
			return;
		}
		if (completion) completion(0);
	}];
}

/// Signs what members post with their names, the way a channel wall works.
- (void)setChatSignMessages:(int64_t)chatId
						 on:(BOOL)on
				 completion:(void (^)(BOOL ok))completion {
	__weak TGClient *weakSelf = [TGClient shared];
	[[TGClient shared] supergroupIdForChat:chatId completion:^(int64_t supergroupId){
		if (!supergroupId){
			if (completion) completion(NO);
			return;
		}
		// toggleSupergroupSignMessages requires both switches. The sender
		// line is a separate setting; read it from the supergroup record so
		// turning signatures on does not turn author profiles off.
		[[TGClient shared] request:@{@"@type" : @"getSupergroup",
							@"supergroup_id" : @(supergroupId)}
			 completion:^(NSDictionary *group){
			if (completion && [group[@"@type"] isEqualToString:@"error"]){
				completion(NO);
				return;
			}
			[[TGClient shared] request:@{
				@"@type"             : @"toggleSupergroupSignMessages",
				@"supergroup_id"     : @(supergroupId),
				@"sign_messages"     : @(on),
				@"show_message_sender" : group[@"show_message_sender"] ?: @NO,
			} completion:^(NSDictionary *result){
				if (completion)
					completion(![result[@"@type"] isEqualToString:@"error"]);
			}];
		}];
	}];
}

/// Members who cannot post otherwise - non-admins of a broadcast-style group
/// - are shown the composer only when this is on; on it is private and their
/// posts land in the admins' chat.
- (void)setChatJoinToSendMessages:(int64_t)chatId
							   on:(BOOL)on
					   completion:(void (^)(BOOL ok))completion {
	__weak TGClient *weakSelf = [TGClient shared];
	[[TGClient shared] supergroupIdForChat:chatId completion:^(int64_t supergroupId){
		if (!supergroupId){
			if (completion) completion(NO);
			return;
		}
		[[TGClient shared] request:@{@"@type"           : @"toggleSupergroupJoinToSendMessages",
							@"supergroup_id"   : @(supergroupId),
							@"join_to_send_messages" : @(on)}
			 completion:^(NSDictionary *result){
			if (completion)
				completion(![result[@"@type"] isEqualToString:@"error"]);
		}];
	}];
}

/// What the three toggles above sit on right now, read off the supergroup's
/// full record, so a menu row can say what the flip is about to do.
- (void)supergroupFlagsForChat:(int64_t)chatId
					completion:(void (^)(BOOL signMessages, BOOL joinToSend,
										 BOOL allHistory, BOOL ok))completion {
	__weak TGClient *weakSelf = [TGClient shared];
	[[TGClient shared] supergroupIdForChat:chatId completion:^(int64_t supergroupId){
		if (!supergroupId){
			if (completion) completion(NO, NO, NO, NO);
			return;
		}
		// sign_messages and join_to_send_messages live on the supergroup
		// record, not on supergroupFullInfo. The old keys read as NO for
		// every group, so the menu drew both switches off.
		[[TGClient shared] request:@{@"@type" : @"getSupergroup",
							@"supergroup_id" : @(supergroupId)}
			 completion:^(NSDictionary *group){
			if ([group[@"@type"] isEqualToString:@"error"]){
				if (completion) completion(NO, NO, NO, NO);
				return;
			}
			[[TGClient shared] request:@{@"@type" : @"getSupergroupFullInfo",
								@"supergroup_id" : @(supergroupId)}
				 completion:^(NSDictionary *full){
				BOOL history = ![full[@"@type"] isEqualToString:@"error"] &&
						[full[@"is_all_history_available"] boolValue];
				if (completion)
					completion([group[@"sign_messages"] boolValue],
							   [group[@"join_to_send_messages"] boolValue],
							   history, YES);
			}];
		}];
	}];
}

/// Whether the history before a member joined is visible to them. Their
/// client exposes this as a switch on a group that already has some.
- (void)setSupergroupAllHistoryAvailable:(int64_t)chatId
									  on:(BOOL)on
							  completion:(void (^)(BOOL ok))completion {
	__weak TGClient *weakSelf = [TGClient shared];
	[[TGClient shared] supergroupIdForChat:chatId completion:^(int64_t supergroupId){
		if (!supergroupId){
			if (completion) completion(NO);
			return;
		}
		[[TGClient shared] request:@{
			@"@type"                    : @"toggleSupergroupIsAllHistoryAvailable",
			@"supergroup_id"            : @(supergroupId),
			@"is_all_history_available" : @(on),
		} completion:^(NSDictionary *result){
			if (completion)
				completion(![result[@"@type"] isEqualToString:@"error"]);
		}];
	}];
}

- (void)setChat:(int64_t)chatId
		  title:(NSString *)title
	 completion:(void (^)(BOOL ok))completion {
	if (!title.length){
		if (completion) completion(NO);
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"setChatTitle", @"chat_id" : @(chatId),
					@"title" : title}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

/// A description belongs to a supergroup or a channel; a basic group has
/// nowhere to put one and TDLib says so.
- (void)setChat:(int64_t)chatId
	description:(NSString *)description
	 completion:(void (^)(BOOL ok))completion {
	[[TGClient shared] request:@{@"@type" : @"setChatDescription", @"chat_id" : @(chatId),
					@"description" : description ?: @""}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)setChat:(int64_t)chatId
	photoAtPath:(NSString *)path
	 completion:(void (^)(BOOL ok))completion {
	if (!path.length){
		if (completion) completion(NO);
		return;
	}
	[[TGClient shared] request:@{
		@"@type"   : @"setChatPhoto",
		@"chat_id" : @(chatId),
		@"photo"   : TGInputChatPhoto(path),
	} completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

#pragma mark - letting people in

/// Every link the chat has, the primary one among them. Entries are flattened
/// to "link", "name", "members", "memberLimit", "primary", "revoked" and
/// "requests".
- (void)inviteLinksForChat:(int64_t)chatId
				completion:(void (^)(NSArray *links))completion {
	[[TGClient shared] request:@{
		@"@type"              : @"getChatInviteLinks",
		@"chat_id"            : @(chatId),
		@"creator_user_id"    : @([[TGClient shared].me[@"id"] longLongValue]),
		@"is_revoked"         : @NO,
		@"offset_date"        : @(0),
		@"offset_invite_link" : @"",
		@"limit"              : @(50),
	} completion:^(NSDictionary *result){
		NSMutableArray *out = [NSMutableArray array];
		for (NSDictionary *link in result[@"invite_links"])
			if ([link[@"invite_link"] length])
				[out addObject:TGGFlattenInviteLink(link)];
		if (completion)
			completion(out);
	}];
}

/// A link of its own, so it can be revoked without taking the chat's primary
/// link down with it. A limit of zero is no limit.
- (void)createInviteLinkForChat:(int64_t)chatId
						   name:(NSString *)name
					memberLimit:(NSInteger)memberLimit
					 completion:(void (^)(NSString *link))completion {
	[[TGClient shared] request:@{
		@"@type"                : @"createChatInviteLink",
		@"chat_id"              : @(chatId),
		@"name"                 : name ?: @"",
		@"expiration_date"      : @(0),
		@"member_limit"         : @(MAX((NSInteger)0, memberLimit)),
		@"creates_join_request" : @NO,
	} completion:^(NSDictionary *result){
		if (completion)
			completion([result[@"invite_link"] length] ? result[@"invite_link"] : nil);
	}];
}

/// The chat's primary link, replaced: the old one stops working at once. This
/// is what their "Revoke Link" on the main link does.
- (void)replacePrimaryInviteLinkForChat:(int64_t)chatId
							 completion:(void (^)(NSString *link))completion {
	[[TGClient shared] request:@{@"@type" : @"replacePrimaryChatInviteLink",
					@"chat_id" : @(chatId)}
	   completion:^(NSDictionary *result){
		if (completion)
			completion([result[@"invite_link"] length] ? result[@"invite_link"] : nil);
	}];
}

- (void)revokeInviteLink:(NSString *)link
				  inChat:(int64_t)chatId
			  completion:(void (^)(BOOL ok))completion {
	if (!link.length){
		if (completion) completion(NO);
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"revokeChatInviteLink", @"chat_id" : @(chatId),
					@"invite_link" : link}
	   completion:^(NSDictionary *result){
		if (completion)
			completion([result[@"@type"] isEqualToString:@"chatInviteLinks"]);
	}];
}

/// What is behind a link before joining it: the name, how many are in, and
/// whether this account is already one of them.
- (void)checkInviteLink:(NSString *)link
			 completion:(void (^)(NSDictionary *card, NSString *error))completion {
	if (!link.length){
		if (completion) completion(nil, @"An error occurred.");
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"checkChatInviteLink", @"invite_link" : link}
	   completion:^(NSDictionary *result){
		if (!completion)
			return;
		if (![result[@"@type"] isEqualToString:@"chatInviteLinkInfo"]){
			completion(nil, @"This invite link has expired.");
			return;
		}
		NSDictionary *photo = [result[@"photo"] isKindOfClass:NSDictionary.class] ? result[@"photo"] : nil;
		NSDictionary *small = [photo[@"small"] isKindOfClass:NSDictionary.class] ? photo[@"small"] : nil;
		NSDictionary *paid = [result[@"subscription_info"] isKindOfClass:NSDictionary.class] ? result[@"subscription_info"] : nil;
		// Paid for already, but left: the plain card joins again for free.
		if ([paid[@"can_reuse"] boolValue])
			paid = nil;
		NSDictionary *marks = [result[@"verification_status"] isKindOfClass:NSDictionary.class]
				? result[@"verification_status"] : nil;
		completion(@{
			@"title"        : result[@"title"] ?: @"",
			@"about"        : result[@"description"] ?: @"",
			@"members"      : result[@"member_count"] ?: @0,
			@"memberIds"    : [result[@"member_user_ids"] isKindOfClass:NSArray.class]
					? result[@"member_user_ids"] : @[],
			@"isChannel"    : @([result[@"type"][@"@type"] isEqualToString:@"inviteLinkChatTypeChannel"]),
			@"needsRequest" : @([result[@"creates_join_request"] boolValue]),
			@"photoId"      : small[@"id"] ?: @0,
			@"colourId"     : result[@"accent_color_id"] ?: @0,
			@"verified"     : @([marks[@"is_verified"] boolValue]),
			@"scam"         : @([marks[@"is_scam"] boolValue]),
			@"fake"         : @([marks[@"is_fake"] boolValue]),
			@"formId"       : paid[@"form_id"] ?: @0,
			@"starCount"    : paid[@"pricing"][@"star_count"] ?: @0,
			// A link that only lets one look for a while still has to be
			// joined, so it gets the card.
			@"chatId"       : [result[@"accessible_for"] integerValue] > 0
					? @0 : (result[@"chat_id"] ?: @0),
		}, nil);
	}];
}

- (void)joinChatByInviteLink:(NSString *)inviteLink
				  completion:(void (^)(int64_t, BOOL, NSString *))completion {
	[[TGClient shared] joinChatByInviteLink:inviteLink completion:completion];
}

- (void)joinChatByInviteLink:(NSString *)inviteLink
					   guard:(void (^)(int64_t, NSString *))guard
				  completion:(void (^)(int64_t, BOOL, NSString *))completion {
	[[TGClient shared] joinChatByInviteLink:inviteLink guard:guard completion:completion];
}

- (void)processJoinRequest:(int64_t)userId
					inChat:(int64_t)chatId
				   approve:(BOOL)approve {
	[[TGClient shared] send:@{
		@"@type"   : @"processChatJoinRequest",
		@"chat_id" : @(chatId),
		@"user_id" : @(userId),
		@"approve" : @(approve),
	}];
}

/// The boost count a user needs to bypass the group's restrictions. The
/// request names a supergroup and the page only has the chat, so the id is
/// asked for first; a basic group has none and answers NO.
- (void)setUnrestrictBoostCount:(NSInteger)count
						 inChat:(int64_t)chatId
					 completion:(void (^)(BOOL ok, NSString *error))completion {
	[[TGClient shared] supergroupIdForChat:chatId completion:^(int64_t supergroupId){
		if (!supergroupId){
			if (completion) completion(NO, nil);
			return;
		}
		[[TGStarsStore shared] setSupergroupUnrestrictBoostCount:(int32_t)count
												   supergroupId:supergroupId
													completion:completion];
	}];
}

/// A group's sticker shelf is set on the supergroup, not the chat, and this
/// client only ever holds the chat id. A basic group has no supergroup and no
/// shelf, so it answers NO without a request.
- (void)setSupergroupStickerSet:(int64_t)setId
						inChat:(int64_t)chatId
					completion:(void (^)(BOOL))completion {
	__weak TGClient *weakSelf = [TGClient shared];
	[[TGClient shared] supergroupIdForChat:chatId completion:^(int64_t supergroupId){
		if (!supergroupId){
			if (completion) completion(NO);
			return;
		}
		[[TGClient shared] request:@{@"@type" : @"setSupergroupStickerSet",
							@"supergroup_id" : @(supergroupId),
							@"sticker_set_id" : @(setId)}
			   completion:^(NSDictionary *result){
			BOOL ok = ![result[@"@type"] isEqualToString:@"error"];
			if (!ok)
				NSLog(@"setSupergroupStickerSet: %@", result[@"message"]);
			if (completion) completion(ok);
		}];
	}];
}

- (void)setSupergroupCustomEmojiStickerSet:(int64_t)setId
									inChat:(int64_t)chatId
								completion:(void (^)(BOOL))completion {
	__weak TGClient *weakSelf = [TGClient shared];
	[[TGClient shared] supergroupIdForChat:chatId completion:^(int64_t supergroupId){
		if (!supergroupId){
			if (completion) completion(NO);
			return;
		}
		[[TGClient shared] request:@{@"@type" : @"setSupergroupCustomEmojiStickerSet",
							@"supergroup_id" : @(supergroupId),
							@"custom_emoji_sticker_set_id" : @(setId)}
			   completion:^(NSDictionary *result){
			BOOL ok = ![result[@"@type"] isEqualToString:@"error"];
			if (!ok)
				NSLog(@"setSupergroupCustomEmojiStickerSet: %@", result[@"message"]);
			if (completion) completion(ok);
		}];
	}];
}

#pragma mark - aggressive anti-spam

- (void)aggressiveAntiSpamForChat:(int64_t)chatId
					   completion:(void (^)(BOOL, BOOL, NSString *))completion {
	__weak TGClient *weakSelf = [TGClient shared];
	[[TGClient shared] supergroupIdForChat:chatId completion:^(int64_t supergroupId){
		if (!supergroupId){
			if (completion)
				completion(NO, NO, @"Telegram reports anti-spam for supergroups only.");
			return;
		}
		[[TGClient shared] request:@{@"@type" : @"getSupergroupFullInfo",
							@"supergroup_id" : @(supergroupId)}
			   completion:^(NSDictionary *full){
			if ([full[@"@type"] isEqualToString:@"error"]){
				NSString *message = full[@"message"];
				if (completion)
					completion(NO, NO, [message isKindOfClass:NSString.class]
							? message : @"Telegram did not return the group record.");
				return;
			}
			if (completion)
				completion([full[@"has_aggressive_anti_spam_enabled"] boolValue],
						   [full[@"can_toggle_aggressive_anti_spam"] boolValue], nil);
		}];
	}];
}

- (void)setChat:(int64_t)chatId
	aggressiveAntiSpam:(BOOL)on
			 completion:(void (^)(BOOL, NSString *))completion {
	__weak TGClient *weakSelf = [TGClient shared];
	[[TGClient shared] supergroupIdForChat:chatId completion:^(int64_t supergroupId){
		if (!supergroupId){
			if (completion)
				completion(NO, @"Telegram reports anti-spam for supergroups only.");
			return;
		}
		[[TGClient shared] request:@{
			@"@type" : @"toggleSupergroupHasAggressiveAntiSpamEnabled",
			@"supergroup_id" : @(supergroupId),
			@"has_aggressive_anti_spam_enabled" : @(on),
		} completion:^(NSDictionary *result){
			BOOL ok = ![result[@"@type"] isEqualToString:@"error"];
			NSString *message = result[@"message"];
			if (completion)
				completion(ok, ok ? nil : ([message isKindOfClass:NSString.class]
						? message : @"An error occurred."));
		}];
	}];
}

- (void)antiSpamFalsePositiveCandidatesForChat:(int64_t)chatId
									completion:(void (^)(NSArray *, NSString *))completion {
	NSDictionary *filters = @{
		@"@type" : @"chatEventLogFilters",
		@"message_edits" : @NO,
		@"message_deletions" : @YES,
		@"message_pins" : @NO,
		@"member_joins" : @NO,
		@"member_leaves" : @NO,
		@"member_invites" : @NO,
		@"member_promotions" : @NO,
		@"member_restrictions" : @NO,
		@"member_tag_changes" : @NO,
		@"info_changes" : @NO,
		@"setting_changes" : @NO,
		@"invite_link_changes" : @NO,
		@"video_chat_changes" : @NO,
		@"forum_changes" : @NO,
		@"subscription_extensions" : @NO,
	};
	[[TGClient shared] request:@{
		@"@type" : @"getChatEventLog",
		@"chat_id" : @(chatId),
		@"query" : @"",
		@"from_event_id" : @(0),
		@"limit" : @(100),
		@"filters" : filters,
		@"user_ids" : @[],
	} completion:^(NSDictionary *result){
		if ([result[@"@type"] isEqualToString:@"error"]){
			NSString *message = result[@"message"];
			if (completion)
				completion(nil, [message isKindOfClass:NSString.class]
						? message : @"Telegram did not return the event log.");
			return;
		}
		NSMutableArray *rows = [NSMutableArray array];
		for (NSDictionary *event in result[@"events"]){
			if (![event isKindOfClass:NSDictionary.class])
				continue;
			NSDictionary *action = event[@"action"];
			if (![action[@"@type"] isEqualToString:@"chatEventMessageDeleted"])
				continue;
			if (![action[@"can_report_anti_spam_false_positive"] boolValue])
				continue;
			NSDictionary *message = action[@"message"];
			NSDictionary *flat = TGFlattenMessage(message);
			NSString *text = flat[@"text"];
			if (![text isKindOfClass:NSString.class] || !text.length)
				text = flat[@"docName"];
			if (![text isKindOfClass:NSString.class] || !text.length)
				text = @"Message Deleted.";
			[rows addObject:@{
				@"messageId" : message[@"id"] ?: @(0),
				@"date" : event[@"date"] ?: @(0),
				@"text" : text,
				@"sender" : flat[@"senderId"] ?: @(0),
			}];
		}
		if (completion) completion(rows, nil);
	}];
}

- (void)reportAntiSpamFalsePositiveInChat:(int64_t)chatId
								messageId:(int64_t)messageId
							   completion:(void (^)(BOOL, NSString *))completion {
	__weak TGClient *weakSelf = [TGClient shared];
	[[TGClient shared] supergroupIdForChat:chatId completion:^(int64_t supergroupId){
		if (!supergroupId){
			if (completion)
				completion(NO, @"Telegram reports anti-spam for supergroups only.");
			return;
		}
		[[TGClient shared] request:@{
			@"@type" : @"reportSupergroupAntiSpamFalsePositive",
			@"supergroup_id" : @(supergroupId),
			@"message_id" : @(messageId),
		} completion:^(NSDictionary *result){
			BOOL ok = ![result[@"@type"] isEqualToString:@"error"];
			NSString *message = result[@"message"];
			if (completion)
				completion(ok, ok ? nil : ([message isKindOfClass:NSString.class]
						? message : @"An error occurred."));
		}];
	}];
}

- (void)slowModeWaitForChat:(int64_t)chatId completion:(void (^)(double))completion {
	[[TGClient shared] supergroupIdForChat:chatId completion:^(int64_t supergroupId){
		if (!supergroupId){
			if (completion) completion(0);
			return;
		}
		[[TGClient shared] request:@{@"@type" : @"getSupergroup", @"supergroup_id" : @(supergroupId)}
			   completion:^(NSDictionary *group){
			if (![group[@"is_slow_mode_enabled"] boolValue]){
				if (completion) completion(0);
				return;
			}
			[[TGClient shared] request:@{@"@type" : @"getSupergroupFullInfo", @"supergroup_id" : @(supergroupId)}
				   completion:^(NSDictionary *full){
				if (completion)
					completion(MAX(0.0, [full[@"slow_mode_delay_expires_in"] doubleValue]));
			}];
		}];
	}];
}

@end

// vim:ft=objc

// vim:ft=objc
