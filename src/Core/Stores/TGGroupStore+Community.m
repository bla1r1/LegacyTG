//
// TGGroupStore+Community.m - copied from TGClient+Communities.m for the group store.
//
#import "TGGroupStore.h"
#import "TGClient.h"
#import "TGClientInternal.h"

#import "TGClient+Communities.h"
#import "TGClientInternal.h"
#import "TGClient+FeatureSupport.h"

@implementation TGGroupStore (Communities)

#pragma mark - communities

- (NSArray *)communities {
	NSMutableArray *out = [NSMutableArray array];
	for (NSNumber *ident in [TGClient shared].communityOrder){
		NSDictionary *row = [TGClient shared].communitiesById[ident];
		if (row)
			[out addObject:row];
	}
	return out;
}

- (NSDictionary *)cachedCommunityFullInfo:(int64_t)communityId {
	NSDictionary *info = [TGClient shared].communityFullInfoById[@(communityId)];
	return [info isKindOfClass:NSDictionary.class] ? info : nil;
}

- (void)createCommunity:(NSString *)name
                 chatId:(int64_t)chatId
                 hidden:(BOOL)hidden
             completion:(void (^)(int64_t, NSString *))completion {
	NSString *clean = [name stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (!clean.length || !chatId){
		if (completion)
			completion(0, @"A community needs a name and a chat.");
		return;
	}
	[[TGClient shared] request:@{
		@"@type"         : @"createCommunity",
		@"name"          : clean,
		@"chat_id"       : @(chatId),
		@"is_chat_hidden": @(hidden),
	} completion:^(NSDictionary *result){
		BOOL ok = TGFeatureOK(result);
		int64_t communityId = ok ? [result[@"id"] longLongValue] : 0;
		if (completion)
			completion(communityId, ok ? nil : TGFeatureErrorText(result));
	}];
}

- (void)addChat:(int64_t)chatId toCommunity:(int64_t)communityId
		 hidden:(BOOL)hidden completion:(void (^)(BOOL ok, NSString *error))completion {
	[[TGClient shared] request:@{@"@type" : @"addCommunityChat", @"community_id" : @(communityId),
			@"chat_id" : @(chatId), @"is_hidden" : @(hidden)} completion:^(NSDictionary *result){
		BOOL ok = TGFeatureOK(result);
		if (completion)
			completion(ok, ok ? nil : TGFeatureErrorText(result));
	}];
}

- (void)removeChat:(int64_t)chatId fromCommunity:(int64_t)communityId
		completion:(void (^)(BOOL ok, NSString *error))completion {
	[[TGClient shared] request:@{@"@type" : @"removeCommunityChat", @"community_id" : @(communityId),
			@"chat_id" : @(chatId)} completion:^(NSDictionary *result){
		BOOL ok = TGFeatureOK(result);
		if (completion)
			completion(ok, ok ? nil : TGFeatureErrorText(result));
	}];
}

- (void)joinedCommunitiesWithCompletion:(void (^)(NSArray *communityIds))completion {
	[[TGClient shared] request:@{@"@type" : @"getJoinedCommunities"} completion:^(NSDictionary *result){
		NSArray *ids = [result[@"community_ids"] isKindOfClass:NSArray.class] ? result[@"community_ids"] : @[];
		if (completion)
			completion(ids);
	}];
}

- (void)communityFullInfo:(int64_t)communityId
               completion:(void (^)(NSDictionary *, NSString *))completion {
	if (!communityId){
		if (completion)
			completion(nil, @"No community was chosen.");
		return;
	}
	__weak TGClient *weakSelf = [TGClient shared];
	[[TGClient shared] request:@{
		@"@type"        : @"getCommunityFullInfo",
		@"community_id" : @(communityId),
	} completion:^(NSDictionary *result){
		if (!TGFeatureOK(result)){
			if (completion)
				completion(nil, TGFeatureErrorText(result));
			return;
		}
		NSMutableArray *chats = [NSMutableArray array];
		for (NSDictionary *chat in TGFeatureArray(result[@"chats"])){
			int64_t chatId = [chat[@"chat_id"] longLongValue];
			if (!chatId)
				continue;
			[chats addObject:[@{
				@"chatId"        : @(chatId),
				@"title"         : TGFeatureChatTitle(chatId) ?: [NSString stringWithFormat:
										@"Chat %lld", (long long)chatId],
				@"canViewHistory": chat[@"can_view_history"] ?: @NO,
				@"hidden"        : chat[@"is_hidden"] ?: @NO,
			} mutableCopy]];
		}
		NSDictionary *info = @{
			@"photoFileId"         : TGFeaturePhotoFileId(result[@"photo"]) ?: @(0),
			@"chats"               : chats,
			@"administratorCount"  : result[@"administrator_count"] ?: @(0),
			@"bannedCount"         : result[@"banned_count"] ?: @(0),
			@"addChatRequestCount" : result[@"add_chat_request_count"] ?: @(0),
		};
		weakSelf.communityFullInfoById[@(communityId)] = info;
		if (completion)
			completion(info, nil);
	}];
}

- (void)setCommunityName:(int64_t)communityId
                    name:(NSString *)name
              completion:(void (^)(BOOL, NSString *))completion {
	NSString *clean = [name stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (!clean.length){
		if (completion)
			completion(NO, @"A community needs a name.");
		return;
	}
	[[TGClient shared] request:@{
		@"@type"        : @"setCommunityName",
		@"community_id" : @(communityId),
		@"name"         : clean,
	} completion:^(NSDictionary *result){
		BOOL ok = TGFeatureOK(result);
		if (ok && communityId){
			NSMutableDictionary *row = [TGClient shared].communitiesById[@(communityId)];
			if (row)
				row[@"name"] = clean;
		}
		if (completion)
			completion(ok, ok ? nil : TGFeatureErrorText(result));
	}];
}

- (void)setCommunityPhoto:(int64_t)communityId
                     path:(NSString *)path
               completion:(void (^)(BOOL, NSString *))completion {
	id photo = path.length
			? @{@"@type" : @"inputChatPhotoStatic",
				@"photo" : @{@"@type" : @"inputFileLocal", @"path" : path}}
			: [NSNull null];
	[[TGClient shared] request:@{
		@"@type"        : @"setCommunityPhoto",
		@"community_id" : @(communityId),
		@"photo"        : photo,
	} completion:^(NSDictionary *result){
		BOOL ok = TGFeatureOK(result);
		if (completion)
			completion(ok, ok ? nil : TGFeatureErrorText(result));
	}];
}

- (void)setCommunityPermissions:(int64_t)communityId
                  canEditChatList:(BOOL)canEditChatList
                      completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"        : @"setCommunityPermissions",
		@"community_id" : @(communityId),
		@"permissions"  : @{
			@"@type"             : @"communityPermissions",
			@"can_edit_chat_list": @(canEditChatList),
		},
	} completion:^(NSDictionary *result){
		BOOL ok = TGFeatureOK(result);
		if (ok && communityId){
			NSMutableDictionary *row = [TGClient shared].communitiesById[@(communityId)];
			if (row)
				row[@"canEditChatList"] = @(canEditChatList);
		}
		if (completion)
			completion(ok, ok ? nil : TGFeatureErrorText(result));
	}];
}

- (void)deleteCommunity:(int64_t)communityId
             completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"        : @"deleteCommunity",
		@"community_id" : @(communityId),
	} completion:^(NSDictionary *result){
		BOOL ok = TGFeatureOK(result);
		if (ok && communityId){
			[[TGClient shared].communitiesById removeObjectForKey:@(communityId)];
			[[TGClient shared].communityOrder removeObject:@(communityId)];
			[[TGClient shared].communityFullInfoById removeObjectForKey:@(communityId)];
		}
		if (completion)
			completion(ok, ok ? nil : TGFeatureErrorText(result));
	}];
}


#pragma mark - update cache

- (void)applyCommunityUpdate:(NSDictionary *)update {
	NSDictionary *community = TGFeatureDict(update[@"community"]);
	NSNumber *ident = community[@"id"];
	if (![ident isKindOfClass:NSNumber.class])
		return;
	if (![TGClient shared].communitiesById)
		[TGClient shared].communitiesById = [NSMutableDictionary dictionary];
	if (![TGClient shared].communityOrder)
		[TGClient shared].communityOrder = [NSMutableArray array];
	NSDictionary *row = @{
		@"id"             : ident,
		@"name"           : community[@"name"] ?: @"",
		@"haveAccess"     : community[@"have_access"] ?: @NO,
		@"date"           : community[@"date"] ?: @(0),
		@"status"         : TGFeatureCommunityStatus(TGFeatureDict(community[@"status"])),
		@"photoFileId"    : TGFeaturePhotoFileId(community[@"photo"]) ?: @(0),
		@"canEditChatList": TGFeatureDict(community[@"permissions"])[@"can_edit_chat_list"] ?: @NO,
	};
	[TGClient shared].communitiesById[ident] = [row mutableCopy];
	if (![[TGClient shared].communityOrder containsObject:ident])
		[[TGClient shared].communityOrder insertObject:ident atIndex:0];
	[[NSNotificationCenter defaultCenter]
			postNotificationName:TGCommunitiesChangedNotification object:nil];
}

- (void)applyCommunityFullInfoUpdate:(NSDictionary *)update {
	NSNumber *ident = update[@"community_id"];
	NSDictionary *info = TGFeatureDict(update[@"community_full_info"]);
	if (![ident isKindOfClass:NSNumber.class] || !info.count)
		return;
	if (![TGClient shared].communityFullInfoById)
		[TGClient shared].communityFullInfoById = [NSMutableDictionary dictionary];
	NSMutableArray *chats = [NSMutableArray array];
	for (NSDictionary *chat in TGFeatureArray(info[@"chats"])){
		int64_t chatId = [chat[@"chat_id"] longLongValue];
		if (!chatId)
			continue;
		[chats addObject:[@{
			@"chatId"        : @(chatId),
			@"title"         : TGFeatureChatTitle(chatId) ?: [NSString stringWithFormat:
									@"Chat %lld", (long long)chatId],
			@"canViewHistory": chat[@"can_view_history"] ?: @NO,
			@"hidden"        : chat[@"is_hidden"] ?: @NO,
		} mutableCopy]];
	}
	[TGClient shared].communityFullInfoById[ident] = @{
		@"photoFileId"         : TGFeaturePhotoFileId(info[@"photo"]) ?: @(0),
		@"chats"               : chats,
		@"administratorCount"  : info[@"administrator_count"] ?: @(0),
		@"bannedCount"         : info[@"banned_count"] ?: @(0),
		@"addChatRequestCount" : info[@"add_chat_request_count"] ?: @(0),
	};
	[[NSNotificationCenter defaultCenter]
			postNotificationName:TGCommunitiesChangedNotification object:nil];
}

- (void)suitableCommunityChatsWithCompletion:(void (^)(NSArray *, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"getSuitableCommunityChats"}
	   completion:^(NSDictionary *result){
		if (!TGFeatureOK(result)){
			if (completion) completion(nil, TGFeatureErrorText(result));
			return;
		}
		if (completion) completion(TGFeatureArray(result[@"chat_ids"]), nil);
	}];
}

- (void)communityAdministrators:(int64_t)communityId
                     completion:(void (^)(NSArray *, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"getCommunityAdministrators",
					@"community_id" : @(communityId)}
	   completion:^(NSDictionary *result){
		if (!TGFeatureOK(result)){
			if (completion) completion(nil, TGFeatureErrorText(result));
			return;
		}
		if (completion) completion(TGFeatureArray(result[@"administrators"]), nil);
	}];
}

- (void)communityBannedMembers:(int64_t)communityId
                         query:(NSString *)query
                        offset:(int32_t)offset
                         limit:(int32_t)limit
                    completion:(void (^)(NSArray *, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"getCommunityBannedMembers",
					@"community_id" : @(communityId),
					@"query" : (query ?: @""),
					@"offset" : @(MAX((int32_t)0, offset)),
					@"limit" : @(MAX((int32_t)1, MIN(limit, (int32_t)100)))}
	   completion:^(NSDictionary *result){
		if (!TGFeatureOK(result)){
			if (completion) completion(nil, TGFeatureErrorText(result));
			return;
		}
		if (completion) completion(TGFeatureArray(result[@"members"]), nil);
	}];
}

- (void)communityAddChatRequests:(int64_t)communityId
                          offset:(NSString *)offset
                           limit:(int32_t)limit
                      completion:(void (^)(NSArray *, NSString *))completion {
	[[TGClient shared] requestPages:@{@"@type" : @"getCommunityAddChatRequests",
					@"community_id" : @(communityId),
					@"offset" : (offset ?: @""),
					@"limit" : @(MAX((int32_t)1, MIN(limit, (int32_t)100)))}
	   listKey:@"requests" cap:TGPagedListCap completion:^(NSDictionary *result){
		if (!TGFeatureOK(result)){
			if (completion) completion(nil, TGFeatureErrorText(result));
			return;
		}
		if (completion) completion(TGFeatureArray(result[@"requests"]), nil);
	}];
}

- (void)processCommunityAddChatRequest:(int64_t)communityId
                                chatId:(int64_t)chatId
                               approve:(BOOL)approve
                            completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"processCommunityAddChatRequest",
					@"community_id" : @(communityId),
					@"chat_id" : @(chatId),
					@"approve" : @(approve)}
	   completion:^(NSDictionary *result){
		BOOL ok = TGFeatureOK(result);
		if (completion) completion(ok, ok ? nil : TGFeatureErrorText(result));
	}];
}

- (void)processCommunityAddChatRequests:(int64_t)communityId
                                approve:(BOOL)approve
                             completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"processCommunityAddChatRequests",
					@"community_id" : @(communityId),
					@"approve" : @(approve)}
	   completion:^(NSDictionary *result){
		BOOL ok = TGFeatureOK(result);
		if (completion) completion(ok, ok ? nil : TGFeatureErrorText(result));
	}];
}

- (void)setCommunity:(int64_t)communityId
      chatsCollapsed:(BOOL)collapsed
          completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"toggleCommunityAreChatsCollapsed",
					@"community_id" : @(communityId),
					@"are_chats_collapsed" : @(collapsed)}
	   completion:^(NSDictionary *result){
		BOOL ok = TGFeatureOK(result);
		if (completion) completion(ok, ok ? nil : TGFeatureErrorText(result));
	}];
}

- (void)setCommunity:(int64_t)communityId
               muted:(BOOL)muted
          completion:(void (^)(BOOL, NSString *))completion {
	NSDictionary *settings = @{
		@"@type" : @"chatNotificationSettings",
		@"use_default_mute_for" : @NO,
		@"mute_for" : @(muted ? 2147483647 : 0),
		@"use_default_sound" : @YES,
		@"use_default_show_preview" : @YES,
		@"use_default_mute_stories" : @YES,
		@"use_default_story_sound" : @YES,
		@"use_default_show_story_poster" : @YES,
		@"use_default_disable_pinned_message_notifications" : @YES,
		@"use_default_disable_mention_notifications" : @YES,
	};
	[[TGClient shared] request:@{@"@type" : @"setCommunityNotificationSettings",
					@"community_id" : @(communityId),
					@"notification_settings" : settings}
	   completion:^(NSDictionary *result){
		BOOL ok = TGFeatureOK(result);
		if (completion) completion(ok, ok ? nil : TGFeatureErrorText(result));
	}];
}

- (void)setCommunity:(int64_t)communityId
              userId:(int64_t)userId
              banned:(BOOL)banned
          completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"toggleCommunityMemberIsBanned",
					@"community_id" : @(communityId),
					@"member_id" : @{@"@type" : @"messageSenderUser", @"user_id" : @(userId)},
					@"is_banned" : @(banned)}
	   completion:^(NSDictionary *result){
		BOOL ok = TGFeatureOK(result);
		if (completion) completion(ok, ok ? nil : TGFeatureErrorText(result));
	}];
}

- (void)setCommunity:(int64_t)communityId
              userId:(int64_t)userId
         adminRights:(NSDictionary *)rights
          completion:(void (^)(BOOL, NSString *))completion {
	NSMutableDictionary *r = [@{
		@"@type" : @"communityAdministratorRights",
		@"can_manage_community" : @([rights[@"can_manage_community"] boolValue]),
		@"can_change_info" : @([rights[@"can_change_info"] boolValue]),
		@"can_edit_chat_list" : @([rights[@"can_edit_chat_list"] boolValue]),
		@"can_promote_members" : @([rights[@"can_promote_members"] boolValue]),
		@"can_ban_members" : @([rights[@"can_ban_members"] boolValue]),
	} mutableCopy];
	[[TGClient shared] request:@{@"@type" : @"setCommunityMemberAdministratorRights",
					@"community_id" : @(communityId),
					@"user_id" : @(userId),
					@"rights" : r}
	   completion:^(NSDictionary *result){
		BOOL ok = TGFeatureOK(result);
		if (completion) completion(ok, ok ? nil : TGFeatureErrorText(result));
	}];
}

- (void)communityMemberChats:(int64_t)communityId
                      userId:(int64_t)userId
                  completion:(void (^)(NSArray *, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"getCommunityMemberChats",
					@"community_id" : @(communityId),
					@"member_id" : @{@"@type" : @"messageSenderUser", @"user_id" : @(userId)}}
	   completion:^(NSDictionary *result){
		if (!TGFeatureOK(result)){
			if (completion) completion(nil, TGFeatureErrorText(result));
			return;
		}
		NSMutableArray *all = [NSMutableArray array];
		[all addObjectsFromArray:TGFeatureArray(result[@"owned_chat_ids"])];
		[all addObjectsFromArray:TGFeatureArray(result[@"joined_chat_ids"])];
		if (completion) completion(all, nil);
	}];
}


@end

// vim:ft=objc
