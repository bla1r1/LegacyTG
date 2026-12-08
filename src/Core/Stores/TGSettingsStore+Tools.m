#import "TGSettingsStore.h"
#import "TGErrorText.h"
#import "TGChatEventText.h"
#import "TGStylePalette.h"
//
// TGClient+ChatTools.m - Tier 2's chat surface: folders' shared half, invite
// links, per-chat settings, discovery, statistics, event logs and positions.
//
// The shapes here are deliberately flat. Every screen in this family is a list
// of rows, so the flatteners below turn TDLib's nested objects into the two or
// three strings a row can show before the screen ever sees them.
//
#import "TGClientInternal.h"
#include <math.h>

#pragma mark - flatteners

/// One chat id as the row shape the rest of the app already reads.
static NSDictionary *TGChatRowForId(TGClient *client, NSNumber *chatId) {
	if (![chatId isKindOfClass:NSNumber.class])
		return nil;
	NSDictionary *known = client.chatsById[chatId];
	if (known)
		return known;
	// A chat id and a user id are different namespaces; a user name looked
	// up here could belong to a different account. The title arrives with
	// the chat TDLib has not sent yet, so the row says so.
	return @{@"id" : chatId, @"title" : @"Chat"};
}

/// A list of chat ids as rows, dropping the ids that are not numbers.
NSArray *TGSettingsChatRowsForIds(TGClient *client, NSArray *ids) {
	NSMutableArray *rows = [NSMutableArray array];
	for (NSNumber *chatId in ids ?: @[]){
		NSDictionary *row = TGChatRowForId(client, chatId);
		if (row)
			[rows addObject:row];
	}
	return rows;
}

/// The words a statistic row can carry. TDLib sends doubles; the growth is
/// shown only when it is worth saying, because "+0.0%" on every line is noise.
static NSString *TGStatValue(NSDictionary *value, NSString *suffix) {
	if (![value isKindOfClass:NSDictionary.class])
		return @"-";
	double now = [value[@"value"] doubleValue];
	double growth = [value[@"growth_rate_percentage"] doubleValue];
	NSString *base = [NSString stringWithFormat:@"%ld%@", (long)llround(now),
					  suffix ?: @""];
	if (fabs(growth) < 0.05)
		return base;
	return [NSString stringWithFormat:@"%@ (%+.1f%%)", base, growth];
}

/// The custom emoji a colour change sets as the name or profile icon; 0 when
/// none or another event.
static int64_t TGEventIconEmojiId(NSDictionary *action) {
	if (![action isKindOfClass:NSDictionary.class])
		return 0;
	return [action[@"new_background_custom_emoji_id"] longLongValue]
			?: [action[@"new_profile_background_custom_emoji_id"] longLongValue];
}

/// The rows Recent Actions draws. A channel status and a colour icon are
/// custom emoji, so their emoji are looked up in one getCustomEmojiStickers
/// before the lines are made.
static void TGEventLogLines(NSArray *events, BOOL isChannel, void (^completion)(NSArray *)) {
	NSMutableArray *ids = [NSMutableArray array];
	for (NSDictionary *event in events){
		NSDictionary *status = event[@"action"][@"new_emoji_status"];
		id emojiId = [status isKindOfClass:NSDictionary.class] ? status[@"type"][@"custom_emoji_id"] : nil;
		if (emojiId)
			[ids addObject:emojiId];
		int64_t iconId = TGEventIconEmojiId(event[@"action"]);
		if (iconId)
			[ids addObject:@(iconId)];
	}
	void (^build)(NSDictionary *) = ^(NSDictionary *emojiById){
		TGClient *me = [TGClient shared];
		NSString *(^name)(int64_t) = ^NSString *(int64_t uid){
			return [me nameForUserId:uid] ?: [me titleForChat:uid];
		};
		NSMutableArray *out = [NSMutableArray arrayWithCapacity:events.count];
		for (NSDictionary *event in events){
			NSDictionary *sender = event[@"member_id"];
			int64_t senderId = [sender[@"user_id"] longLongValue] ?: [sender[@"chat_id"] longLongValue];
			NSString *actor = (senderId ? name(senderId) : nil) ?: @"Someone";
			NSDictionary *action = event[@"action"];
			NSDictionary *status = action[@"new_emoji_status"];
			if ([status isKindOfClass:NSDictionary.class]){
				NSMutableDictionary *withEmoji = [action mutableCopy];
				withEmoji[@"emoji"] = emojiById[[status[@"type"][@"custom_emoji_id"] description]] ?: @"";
				action = withEmoji;
			}
			int64_t iconId = TGEventIconEmojiId(action);
			if (iconId){
				NSMutableDictionary *withIcon = [action mutableCopy];
				withIcon[@"iconEmoji"] = emojiById[[@(iconId) description]] ?: @"";
				action = withIcon;
			}
			NSDictionary *line = TGChatEventLine(action, actor, isChannel, name);
			NSMutableDictionary *row = [@{
				@"date"   : event[@"date"] ?: @(0),
				@"title"  : line[@"title"],
				@"detail" : line[@"detail"],
			} mutableCopy];
			NSDictionary *swatch = line[@"swatch"];
			if (swatch){
				NSInteger colourId = [swatch[@"colorId"] integerValue];
				UIColor *colour = [swatch[@"profile"] boolValue]
						? TGColourProfileAccent(colourId, me.profileAccentColors, NO)
						: TGColourAccentName(colourId, me.accentColors, NO);
				if (colour){
					row[@"swatchLocation"] = swatch[@"location"];
					row[@"swatchColour"] = colour;
				}
			}
			[out addObject:row];
		}
		if (completion)
			completion(out);
	};
	if (!ids.count){
		build(nil);
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"getCustomEmojiStickers", @"custom_emoji_ids" : ids}
			completion:^(NSDictionary *result){
		NSMutableDictionary *emojiById = [NSMutableDictionary dictionary];
		for (NSDictionary *sticker in result[@"stickers"]){
			id emojiId = [sticker isKindOfClass:NSDictionary.class] ? sticker[@"full_type"][@"custom_emoji_id"] : nil;
			if (emojiId && [sticker[@"emoji"] length])
				emojiById[[emojiId description]] = sticker[@"emoji"];
		}
		build(emojiById);
	}];
}

static NSDictionary *TGEventFilterAll(void) {
	return @{
		@"@type" : @"chatEventLogFilters",
		@"message_edits" : @YES, @"message_deletions" : @YES,
		@"message_pins" : @YES, @"member_joins" : @YES,
		@"member_leaves" : @YES, @"member_invites" : @YES,
		@"member_promotions" : @YES, @"member_restrictions" : @YES,
		@"member_tag_changes" : @YES, @"info_changes" : @YES,
		@"setting_changes" : @YES, @"invite_link_changes" : @YES,
		@"video_chat_changes" : @YES, @"forum_changes" : @YES,
		@"subscription_extensions" : @YES,
	};
}

/// One page of 100, newest first, then the next from the oldest id seen.
/// ponytail: stops at 500 events; official pages on scroll instead.
static void TGEventLogPage(int64_t chatId, BOOL isChannel, int64_t fromId, NSMutableArray *raw,
		NSDictionary *filter, void (^completion)(NSArray *)) {
	[[TGClient shared] request:@{
		@"@type" : @"getChatEventLog",
		@"chat_id" : @(chatId),
		@"query" : filter[@"query"] ?: @"",
		@"from_event_id" : @(fromId),
		@"limit" : @(100),
		@"filters" : filter[@"filters"] ?: TGEventFilterAll(),
		@"user_ids" : filter[@"user_ids"] ?: @[],
	} completion:^(NSDictionary *result){
		NSArray *events = [result[@"events"] isKindOfClass:NSArray.class] ? result[@"events"] : @[];
		for (NSDictionary *event in events)
			if ([event isKindOfClass:NSDictionary.class])
				[raw addObject:event];
		int64_t last = [[raw.lastObject objectForKey:@"id"] longLongValue];
		if (events.count == 100 && raw.count < 500 && last && last != fromId){
			TGEventLogPage(chatId, isChannel, last, raw, filter, completion);
			return;
		}
		TGEventLogLines(raw, isChannel, completion);
	}];
}


static NSDictionary *TGFilterFromName(NSString *name) {
	NSString *type = @"searchMessagesFilterEmpty";
	if ([name isEqualToString:@"photo"])       type = @"searchMessagesFilterPhoto";
	else if ([name isEqualToString:@"video"])  type = @"searchMessagesFilterVideo";
	else if ([name isEqualToString:@"file"])   type = @"searchMessagesFilterDocument";
	else if ([name isEqualToString:@"link"])   type = @"searchMessagesFilterUrl";
	else if ([name isEqualToString:@"audio"])  type = @"searchMessagesFilterAudio";
	else if ([name isEqualToString:@"voice"])  type = @"searchMessagesFilterVoiceNote";
	return @{@"@type" : type};
}

@implementation TGSettingsStore (Tools)

#pragma mark - folders

- (void)chatCountForFolder:(NSDictionary *)folder
				completion:(void (^)(NSInteger count))completion {
	if (![folder isKindOfClass:NSDictionary.class]){
		if (completion) completion(0);
		return;
	}
	NSMutableDictionary *copy = [folder mutableCopy];
	copy[@"@type"] = @"chatFolder";
	[[TGClient shared] request:@{@"@type" : @"getChatFolderChatCount", @"folder" : copy}
	   completion:^(NSDictionary *result){
		if (completion)
			completion([result[@"count"] integerValue]);
	}];
}

- (void)chatsToLeaveForFolder:(NSInteger)folderId
				   completion:(void (^)(NSArray *chatIds))completion {
	[[TGClient shared] request:@{@"@type" : @"getChatFolderChatsToLeave",
					@"chat_folder_id" : @(folderId)}
	   completion:^(NSDictionary *result){
		NSArray *ids = [result[@"chat_ids"] isKindOfClass:NSArray.class]
				? result[@"chat_ids"] : @[];
		if (completion)
			completion(ids);
	}];
}

static NSString *TGChatFolderDefaultIconName(NSDictionary *folder) {
	if (![folder isKindOfClass:NSDictionary.class])
		return @"Setup";
	static NSSet *sValidIcons = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		sValidIcons = [NSSet setWithObjects:
			@"All", @"Unread", @"Unmuted", @"Bots", @"Channels", @"Groups",
			@"Private", @"Custom", @"Setup", @"Cat", @"Crown", @"Favorite",
			@"Flower", @"Game", @"Home", @"Love", @"Mask", @"Party", @"Sport",
			@"Study", @"Trade", @"Travel", @"Work", @"Airplane", @"Book",
			@"Light", @"Like", @"Money", @"Note", @"Palette", nil];
	});
	NSString *chosen = [folder[@"icon"] isKindOfClass:NSDictionary.class]
			? folder[@"icon"][@"name"] : nil;
	if ([chosen isKindOfClass:NSString.class] && [sValidIcons containsObject:chosen])
		return chosen;

	NSArray *pinned = [folder[@"pinned_chat_ids"] isKindOfClass:NSArray.class] ? folder[@"pinned_chat_ids"] : nil;
	NSArray *included = [folder[@"included_chat_ids"] isKindOfClass:NSArray.class] ? folder[@"included_chat_ids"] : nil;
	NSArray *excluded = [folder[@"excluded_chat_ids"] isKindOfClass:NSArray.class] ? folder[@"excluded_chat_ids"] : nil;
	if (pinned.count || included.count || excluded.count)
		return @"Custom";

	BOOL contacts = [folder[@"include_contacts"] boolValue];
	BOOL nonContacts = [folder[@"include_non_contacts"] boolValue];
	BOOL bots = [folder[@"include_bots"] boolValue];
	BOOL groups = [folder[@"include_groups"] boolValue];
	BOOL channels = [folder[@"include_channels"] boolValue];
	BOOL excludeRead = [folder[@"exclude_read"] boolValue];
	BOOL excludeMuted = [folder[@"exclude_muted"] boolValue];

	if (contacts || nonContacts) {
		if (!bots && !groups && !channels)
			return @"Private";
	} else {
		if (!bots && !channels)
			return groups ? @"Groups" : @"Custom";
		if (!bots && !groups)
			return @"Channels";
		if (!groups && !channels)
			return @"Bots";
	}
	if (excludeRead && !excludeMuted)
		return @"Unread";
	if (excludeMuted && !excludeRead)
		return @"Unmuted";
	return @"Custom";
}

/// Pure local equivalent of TDLib's DialogFilter::get_default_icon_name so
/// opening/editing folder icons needs no TDLib execute/request round trip.
- (void)defaultIconNameForFolder:(NSDictionary *)folder
					  completion:(void (^)(NSString *name))completion {
	if (completion)
		completion(TGChatFolderDefaultIconName(folder));
}

- (void)inviteLinksForFolder:(NSInteger)folderId
				  completion:(void (^)(NSArray *links))completion {
	[[TGClient shared] request:@{@"@type" : @"getChatFolderInviteLinks",
					@"chat_folder_id" : @(folderId)}
	   completion:^(NSDictionary *result){
		NSMutableArray *out = [NSMutableArray array];
		for (NSDictionary *link in result[@"invite_links"]){
			if (![link isKindOfClass:NSDictionary.class])
				continue;
			[out addObject:@{
				@"link"    : link[@"invite_link"] ?: @"",
				@"name"    : link[@"name"] ?: @"",
				@"chatIds" : link[@"chat_ids"] ?: @[],
			}];
		}
		if (completion)
			completion(out);
	}];
}

- (void)chatsForFolderInviteLink:(NSInteger)folderId
					  completion:(void (^)(NSArray *chatIds))completion {
	[[TGClient shared] request:@{@"@type" : @"getChatsForChatFolderInviteLink",
					@"chat_folder_id" : @(folderId)}
	   completion:^(NSDictionary *result){
		if (completion)
			completion([result[@"chat_ids"] isKindOfClass:NSArray.class]
					? result[@"chat_ids"] : @[]);
	}];
}

- (void)createInviteLinkForFolder:(NSInteger)folderId
							 name:(NSString *)name
						  chatIds:(NSArray *)chatIds
					   completion:(void (^)(NSString *link))completion {
	[[TGClient shared] request:@{
		@"@type" : @"createChatFolderInviteLink",
		@"chat_folder_id" : @(folderId),
		@"name" : name ?: @"",
		@"chat_ids" : chatIds ?: @[],
	} completion:^(NSDictionary *result){
		if (completion)
			completion([result[@"@type"] isEqualToString:@"chatFolderInviteLink"]
					? (result[@"invite_link"] ?: @"") : @"");
	}];
}

- (void)editInviteLinkForFolder:(NSInteger)folderId
						   link:(NSString *)link
						   name:(NSString *)name
						chatIds:(NSArray *)chatIds
					 completion:(void (^)(BOOL ok))completion {
	if (!link.length){
		if (completion) completion(NO);
		return;
	}
	[[TGClient shared] request:@{
		@"@type" : @"editChatFolderInviteLink",
		@"chat_folder_id" : @(folderId),
		@"invite_link" : link,
		@"name" : name ?: @"",
		@"chat_ids" : chatIds ?: @[],
	} completion:^(NSDictionary *result){
		if (completion)
			completion([result[@"@type"] isEqualToString:@"chatFolderInviteLink"]);
	}];
}

- (void)deleteInviteLinkForFolder:(NSInteger)folderId
							 link:(NSString *)link
					   completion:(void (^)(BOOL ok))completion {
	if (!link.length){
		if (completion) completion(NO);
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"deleteChatFolderInviteLink",
					@"chat_folder_id" : @(folderId),
					@"invite_link" : link}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)checkFolderInviteLink:(NSString *)link
				   completion:(void (^)(NSDictionary *folder))completion {
	if (!link.length){
		if (completion) completion(nil);
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"checkChatFolderInviteLink",
					@"invite_link" : link}
	   completion:^(NSDictionary *result){
		NSDictionary *info = result[@"chat_folder_info"];
		if (![result[@"@type"] isEqualToString:@"chatFolderInviteLinkInfo"] ||
			![info isKindOfClass:NSDictionary.class]){
			if (completion) completion(nil);
			return;
		}
		NSDictionary *out = @{
			@"id"      : info[@"id"] ?: @(0),
			@"name"    : TGPlainTitle(info[@"name"]) ?: @"Chat Folders",
			@"added"   : result[@"added_chat_ids"] ?: @[],
			@"missing" : result[@"missing_chat_ids"] ?: @[],
		};
		if (completion)
			completion(out);
	}];
}

- (void)addFolderByInviteLink:(NSString *)link
					  chatIds:(NSArray *)chatIds
				   completion:(void (^)(BOOL ok))completion {
	if (!link.length){
		if (completion) completion(NO);
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"addChatFolderByInviteLink",
					@"invite_link" : link,
					@"chat_ids" : chatIds ?: @[]}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)newChatsForFolder:(NSInteger)folderId
			   completion:(void (^)(NSArray *chatIds))completion {
	[[TGClient shared] request:@{@"@type" : @"getChatFolderNewChats",
					@"chat_folder_id" : @(folderId)}
	   completion:^(NSDictionary *result){
		if (completion)
			completion([result[@"chat_ids"] isKindOfClass:NSArray.class]
					? result[@"chat_ids"] : @[]);
	}];
}

- (void)processNewChats:(NSArray *)chatIds forFolder:(NSInteger)folderId
			 completion:(void (^)(BOOL ok))completion {
	if (!chatIds.count){
		if (completion) completion(YES);
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"processChatFolderNewChats",
					@"chat_folder_id" : @(folderId),
					@"added_chat_ids" : chatIds}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)chatListsForChat:(int64_t)chatId
			  completion:(void (^)(NSArray *lists))completion {
	[[TGClient shared] request:@{@"@type" : @"getChatListsToAddChat", @"chat_id" : @(chatId)}
	   completion:^(NSDictionary *result){
		NSArray *lists = [result[@"chat_lists"] isKindOfClass:NSArray.class]
				? result[@"chat_lists"] : @[];
		if (completion)
			completion(lists);
	}];
}

- (void)toggleFolderTags:(BOOL)on {
	[[TGClient shared] send:@{@"@type" : @"toggleChatFolderTags", @"are_tags_enabled" : @(on)}];
}

#pragma mark - invite links

- (void)inviteLink:(NSString *)link
			inChat:(int64_t)chatId
		completion:(void (^)(NSDictionary *info))completion {
	if (!link.length){
		if (completion) completion(nil);
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"getChatInviteLink", @"chat_id" : @(chatId),
					@"invite_link" : link}
	   completion:^(NSDictionary *result){
		if (![result[@"@type"] isEqualToString:@"chatInviteLink"]){
			if (completion) completion(nil);
			return;
		}
		if (completion)
			completion(@{
				@"link"        : result[@"invite_link"] ?: @"",
				@"name"        : result[@"name"] ?: @"",
				@"members"     : result[@"member_count"] ?: @(0),
				@"memberLimit" : result[@"member_limit"] ?: @(0),
				@"expiration"  : result[@"expiration_date"] ?: @(0),
				@"requests"    : result[@"pending_join_request_count"] ?: @(0),
				@"joinRequest" : result[@"creates_join_request"] ?: @NO,
				@"primary"     : result[@"is_primary"] ?: @NO,
				@"revoked"     : result[@"is_revoked"] ?: @NO,
				@"subscription": result[@"subscription_pricing"] ?: [NSNull null],
			});
	}];
}

- (void)inviteLinkCountsForChat:(int64_t)chatId
					 completion:(void (^)(NSArray *counts))completion {
	[[TGClient shared] request:@{@"@type" : @"getChatInviteLinkCounts", @"chat_id" : @(chatId)}
	   completion:^(NSDictionary *result){
		__weak TGClient *weakSelf = [TGClient shared];
		TGClient *me = [TGClient shared];
		NSMutableArray *out = [NSMutableArray array];
		for (NSDictionary *count in result[@"invite_link_counts"]){
			if (![count isKindOfClass:NSDictionary.class])
				continue;
			NSNumber *userId = count[@"user_id"] ?: @(0);
			[out addObject:@{
				@"id"      : userId,
				@"name"    : [me nameForUserId:userId.longLongValue] ?: @"Administrator",
				@"active"  : count[@"invite_link_count"] ?: @(0),
				@"revoked" : count[@"revoked_invite_link_count"] ?: @(0),
			}];
		}
		if (completion)
			completion(out);
	}];
}

- (void)membersOfInviteLink:(NSString *)link
					 inChat:(int64_t)chatId
				 completion:(void (^)(NSArray *members))completion {
	[[TGClient shared] request:@{
		@"@type" : @"getChatInviteLinkMembers",
		@"chat_id" : @(chatId),
		@"invite_link" : link ?: @"",
		@"only_with_expired_subscription" : @NO,
		@"offset_member" : [NSNull null],
		@"limit" : @(100),
	} completion:^(NSDictionary *result){
		__weak TGClient *weakSelf = [TGClient shared];
		TGClient *me = [TGClient shared];
		NSMutableArray *out = [NSMutableArray array];
		for (NSDictionary *member in result[@"members"]){
			if (![member isKindOfClass:NSDictionary.class])
				continue;
			NSNumber *userId = member[@"user_id"] ?: @(0);
			[out addObject:@{
				@"id"       : userId,
				@"name"     : [me nameForUserId:userId.longLongValue] ?: @"Member",
				@"date"     : member[@"joined_chat_date"] ?: @(0),
				@"approver" : member[@"approver_user_id"] ?: @(0),
			}];
		}
		if (completion)
			completion(out);
	}];
}

- (void)createSubscriptionInviteLink:(int64_t)chatId
								name:(NSString *)name
							   stars:(NSInteger)stars
							  period:(NSInteger)period
						  completion:(void (^)(NSString *link))completion {
	[[TGClient shared] request:@{
		@"@type" : @"createChatSubscriptionInviteLink",
		@"chat_id" : @(chatId),
		@"name" : name ?: @"",
		@"subscription_pricing" : @{
			@"@type" : @"starSubscriptionPricing",
			@"period" : @(period > 0 ? period : 2592000),
			@"star_count" : @(MAX(stars, 1)),
		},
	} completion:^(NSDictionary *result){
		if (completion)
			completion([result[@"@type"] isEqualToString:@"chatInviteLink"]
					? (result[@"invite_link"] ?: @"") : @"");
	}];
}

- (void)editSubscriptionInviteLink:(NSString *)link
							inChat:(int64_t)chatId
							  name:(NSString *)name
						completion:(void (^)(BOOL ok))completion {
	if (!link.length){
		if (completion) completion(NO);
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"editChatSubscriptionInviteLink",
					@"chat_id" : @(chatId), @"invite_link" : link,
					@"name" : name ?: @""}
	   completion:^(NSDictionary *result){
		if (completion)
			completion([result[@"@type"] isEqualToString:@"chatInviteLink"]);
	}];
}

- (void)editInviteLink:(NSString *)link
				inChat:(int64_t)chatId
				  name:(NSString *)name
			expiration:(NSInteger)expiration
		   memberLimit:(NSInteger)memberLimit
		   joinRequest:(BOOL)joinRequest
			completion:(void (^)(BOOL ok))completion {
	if (!link.length){
		if (completion) completion(NO);
		return;
	}
	[[TGClient shared] request:@{
		@"@type" : @"editChatInviteLink",
		@"chat_id" : @(chatId),
		@"invite_link" : link,
		@"name" : name ?: @"",
		@"expiration_date" : @(expiration),
		// TDLib refuses a member limit on a link that also asks for approval.
		@"member_limit" : @(joinRequest ? 0 : memberLimit),
		@"creates_join_request" : @(joinRequest),
	} completion:^(NSDictionary *result){
		if (completion)
			completion([result[@"@type"] isEqualToString:@"chatInviteLink"]);
	}];
}

- (void)deleteRevokedInviteLink:(NSString *)link
						 inChat:(int64_t)chatId
					 completion:(void (^)(BOOL ok))completion {
	[[TGClient shared] request:@{@"@type" : @"deleteRevokedChatInviteLink",
					@"chat_id" : @(chatId), @"invite_link" : link ?: @""}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)deleteAllRevokedInviteLinks:(int64_t)chatId
							creator:(int64_t)creatorId
						 completion:(void (^)(BOOL ok))completion {
	[[TGClient shared] request:@{@"@type" : @"deleteAllRevokedChatInviteLinks",
					@"chat_id" : @(chatId),
					@"creator_user_id" : @(creatorId)}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

#pragma mark - join requests and bot seams

- (void)answerJoinRequestQuery:(int64_t)queryId
						approve:(BOOL)approve
					 completion:(void (^)(BOOL ok))completion {
	[[TGClient shared] request:@{
		@"@type" : @"answerChatJoinRequestQuery",
		@"query_id" : @(queryId),
		@"result" : @{@"@type" : (approve ? @"chatJoinRequestResultApproved"
										   : @"chatJoinRequestResultDeclined")},
		@"url" : @"",
	} completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)processAllJoinRequests:(int64_t)chatId
						  link:(NSString *)link
					   approve:(BOOL)approve
					completion:(void (^)(BOOL ok))completion {
	[[TGClient shared] request:@{@"@type" : @"processChatJoinRequests",
					@"chat_id" : @(chatId),
					@"invite_link" : link ?: @"",
					@"approve" : @(approve)}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)deleteReplyMarkupInChat:(int64_t)chatId messageId:(int64_t)messageId {
	if (!messageId)
		return;
	[[TGClient shared] send:@{@"@type" : @"deleteChatReplyMarkup",
				 @"chat_id" : @(chatId), @"message_id" : @(messageId)}];
}

- (void)dismissReplyMarkupInChat:(int64_t)chatId {
	int64_t messageId = [[TGClient shared].chatsById[@(chatId)][@"replyMarkupMessageId"]
			longLongValue];
	[self deleteReplyMarkupInChat:chatId messageId:messageId];
}

#pragma mark - recently found

- (void)searchRecentlyFoundChats:(NSString *)query
					  completion:(void (^)(NSArray *chats))completion {
	[[TGClient shared] request:@{
		@"@type" : @"searchRecentlyFoundChats",
		@"query" : query ?: @"",
		@"type_filter" : [NSNull null],
		@"limit" : @(50),
	} completion:^(NSDictionary *result){
		if (completion)
			completion(TGSettingsChatRowsForIds([TGClient shared], result[@"chat_ids"]));
	}];
}

- (void)forgetRecentlyFoundChat:(int64_t)chatId {
	[[TGClient shared] send:@{@"@type" : @"removeRecentlyFoundChat", @"chat_id" : @(chatId)}];
}

- (void)clearRecentlyFoundChats {
	[[TGClient shared] send:@{@"@type" : @"clearRecentlyFoundChats"}];
}

#pragma mark - discovery

- (void)similarChatsForChat:(int64_t)chatId
				 completion:(void (^)(NSArray *chats, NSInteger total))completion {
	__weak TGClient *weakSelf = [TGClient shared];
	[[TGClient shared] request:@{@"@type" : @"getChatSimilarChatCount", @"chat_id" : @(chatId),
					@"return_local" : @NO}
	   completion:^(NSDictionary *countAnswer){
		TGClient *me = [TGClient shared];
		NSInteger total = [countAnswer[@"count"] integerValue];
		[me request:@{@"@type" : @"getChatSimilarChats", @"chat_id" : @(chatId)}
		 completion:^(NSDictionary *result){
			NSArray *rows = TGSettingsChatRowsForIds(me, result[@"chat_ids"]);
			if (completion)
				completion(rows, total > 0 ? total : (NSInteger)rows.count);
		}];
	}];
}

- (void)openSimilarChat:(int64_t)openedChatId fromChat:(int64_t)chatId {
	[[TGClient shared] send:@{@"@type" : @"openChatSimilarChat",
				 @"chat_id" : @(chatId),
				 @"opened_chat_id" : @(openedChatId)}];
}

- (void)recommendedChatsWithCompletion:(void (^)(NSArray *chats))completion {
	[[TGClient shared] request:@{@"@type" : @"getRecommendedChats"}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(TGSettingsChatRowsForIds([TGClient shared], result[@"chat_ids"]));
	}];
}

- (void)suitableDiscussionChatsWithCompletion:(void (^)(NSArray *chats))completion {
	[[TGClient shared] request:@{@"@type" : @"getSuitableDiscussionChats"}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(TGSettingsChatRowsForIds([TGClient shared], result[@"chat_ids"]));
	}];
}

- (void)suitablePersonalChatsWithCompletion:(void (^)(NSArray *chats))completion {
	[[TGClient shared] request:@{@"@type" : @"getSuitablePersonalChats"}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(TGSettingsChatRowsForIds([TGClient shared], result[@"chat_ids"]));
	}];
}

- (void)setPersonalChat:(int64_t)chatId completion:(void (^)(BOOL ok))completion {
	[[TGClient shared] request:@{@"@type" : @"setPersonalChat", @"chat_id" : @(chatId)}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)inactiveSupergroupChatsWithCompletion:(void (^)(NSArray *chats))completion {
	[[TGClient shared] request:@{@"@type" : @"getInactiveSupergroupChats"}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(TGSettingsChatRowsForIds([TGClient shared], result[@"chat_ids"]));
	}];
}

#pragma mark - public chats and usernames

- (void)createdPublicChatsOfType:(NSString *)type
					  completion:(void (^)(NSArray *chats))completion {
	NSString *kind = [type isEqualToString:@"location"]
			? @"publicChatTypeIsLocationBased" : @"publicChatTypeHasUsername";
	[[TGClient shared] request:@{@"@type" : @"getCreatedPublicChats",
					@"type" : @{@"@type" : kind}}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(TGSettingsChatRowsForIds([TGClient shared], result[@"chat_ids"]));
	}];
}

- (void)checkCreatedPublicChatsLimitForType:(NSString *)type
								 completion:(void (^)(BOOL ok, NSString *reason))completion {
	NSString *kind = [type isEqualToString:@"location"]
			? @"publicChatTypeIsLocationBased" : @"publicChatTypeHasUsername";
	[[TGClient shared] request:@{@"@type" : @"checkCreatedPublicChatsLimit",
					@"type" : @{@"@type" : kind}}
	   completion:^(NSDictionary *result){
		if ([result[@"@type"] isEqualToString:@"error"]){
			if (completion)
				completion(NO, TGErrorTextFromTDError(result));
			return;
		}
		if (completion)
			completion(YES, nil);
	}];
}

- (void)checkUsername:(NSString *)username
			   forChat:(int64_t)chatId
			completion:(void (^)(NSString *result))completion {
	[[TGClient shared] request:@{@"@type" : @"checkChatUsername", @"chat_id" : @(chatId),
					@"username" : username ?: @""}
	   completion:^(NSDictionary *result){
		NSString *kind = result[@"@type"] ?: @"";
		NSString *word = @"unknown";
		if ([kind isEqualToString:@"checkChatUsernameResultOk"])
			word = @"ok";
		else if ([kind isEqualToString:@"checkChatUsernameResultUsernameInvalid"])
			word = @"invalid";
		else if ([kind isEqualToString:@"checkChatUsernameResultUsernameOccupied"])
			word = @"occupied";
		else if ([kind isEqualToString:@"checkChatUsernameResultUsernamePurchasable"])
			word = @"purchasable";
		else if ([kind isEqualToString:@"checkChatUsernameResultPublicChatsTooMany"])
			word = @"tooMany";
		else if ([kind isEqualToString:@"checkChatUsernameResultPublicGroupsUnavailable"])
			word = @"unavailable";
		if (completion)
			completion(word);
	}];
}

#pragma mark - account-level chat preferences

- (void)newChatPrivacySettingsWithCompletion:
		(void (^)(NSDictionary *settings))completion {
	[[TGClient shared] request:@{@"@type" : @"getNewChatPrivacySettings"}
	   completion:^(NSDictionary *result){
		if (completion)
			completion([result isKindOfClass:NSDictionary.class] ? result : @{});
	}];
}

- (void)setNewChatPrivacyAllowUnknown:(BOOL)allowUnknown
						   completion:(void (^)(BOOL ok))completion {
	// The paid-message count is part of the same object and setting it to
	// zero would silently turn paid messages off, so read it first.
	__weak TGClient *weakSelf = [TGClient shared];
	[self newChatPrivacySettingsWithCompletion:^(NSDictionary *current){
		TGClient *me = [TGClient shared];
		if (!me){
			if (completion) completion(NO);
			return;
		}
		[me request:@{
			@"@type" : @"setNewChatPrivacySettings",
			@"settings" : @{
				@"@type" : @"newChatPrivacySettings",
				@"allow_new_chats_from_unknown_users" : @(allowUnknown),
				@"incoming_paid_message_star_count" :
						current[@"incoming_paid_message_star_count"] ?: @(0),
			},
		} completion:^(NSDictionary *result){
			if (completion)
				completion(![result[@"@type"] isEqualToString:@"error"]);
		}];
	}];
}

- (void)setNewChatPrivacyAllowUnknown:(BOOL)allowUnknown
					 paidMessageStars:(int64_t)stars
						   completion:(void (^)(BOOL ok, NSString *error))completion {
	[[TGClient shared] request:@{
		@"@type" : @"setNewChatPrivacySettings",
		@"settings" : @{
			@"@type" : @"newChatPrivacySettings",
			@"allow_new_chats_from_unknown_users" : @(allowUnknown),
			@"incoming_paid_message_star_count" : @(MAX((int64_t)0, stars)),
		},
	} completion:^(NSDictionary *result){
		if (!completion) return;
		BOOL ok = ![result[@"@type"] isEqualToString:@"error"];
		completion(ok, ok ? nil : result[@"message"]);
	}];
}

- (void)setGiftSettingsShowGiftButton:(BOOL)showButton
						acceptedTypes:(NSDictionary *)acceptedTypes
						   completion:(void (^)(BOOL ok, NSString *error))completion {
	NSDictionary *types = [acceptedTypes isKindOfClass:NSDictionary.class] ? acceptedTypes : @{};
	[[TGClient shared] request:@{
		@"@type" : @"setGiftSettings",
		@"settings" : @{
			@"@type" : @"giftSettings",
			@"show_gift_button" : @(showButton),
			@"accepted_gift_types" : @{
				@"@type" : @"acceptedGiftTypes",
				@"unlimited_gifts" : @([types[@"unlimitedGifts"] boolValue]),
				@"limited_gifts" : @([types[@"limitedGifts"] boolValue]),
				@"upgraded_gifts" : @([types[@"upgradedGifts"] boolValue]),
				@"premium_subscription" : @([types[@"premiumSubscription"] boolValue]),
				@"gifts_from_channels" : @([types[@"giftsFromChannels"] boolValue]),
			},
		},
	} completion:^(NSDictionary *result){
		if (!completion) return;
		BOOL ok = ![result[@"@type"] isEqualToString:@"error"];
		completion(ok, ok ? nil : result[@"message"]);
	}];
}

- (void)notificationExceptionsWithCompletion:
		(void (^)(NSArray *chats))completion {
	[[TGClient shared] request:@{@"@type" : @"getChatNotificationSettingsExceptions",
					@"scope" : [NSNull null],
					@"compare_sound" : @YES}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(TGSettingsChatRowsForIds([TGClient shared], result[@"chat_ids"]));
	}];
}

#pragma mark - the chat itself

- (void)chatRecordForChat:(int64_t)chatId
			   completion:(void (^)(NSDictionary *chat))completion {
	[[TGClient shared] request:@{@"@type" : @"getChat", @"chat_id" : @(chatId)}
	   completion:^(NSDictionary *chat){
		if (completion)
			completion([chat[@"@type"] isEqualToString:@"chat"] ? chat : nil);
	}];
}

- (void)groupFullInfoForChat:(int64_t)chatId
				  completion:(void (^)(NSDictionary *info))completion {
	[[TGClient shared] request:@{@"@type" : @"getChat", @"chat_id" : @(chatId)}
	   completion:^(NSDictionary *chat){
		NSNumber *supergroupId = chat[@"type"][@"supergroup_id"];
		if (!supergroupId){
			if (completion) completion(nil);
			return;
		}
		[[TGClient shared] request:@{@"@type" : @"getSupergroupFullInfo",
						@"supergroup_id" : supergroupId}
		   completion:^(NSDictionary *info){
			if (completion)
				completion([info[@"@type"] isEqualToString:@"supergroupFullInfo"]
						? info : nil);
		}];
	}];
}

- (void)addChat:(int64_t)chatId toList:(NSDictionary *)list
	 completion:(void (^)(BOOL ok))completion {
	if (![list isKindOfClass:NSDictionary.class]){
		if (completion) completion(NO);
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"addChatToList", @"chat_id" : @(chatId),
					@"chat_list" : list}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)ownerAfterLeavingChat:(int64_t)chatId
				   completion:(void (^)(NSDictionary *user))completion {
	[[TGClient shared] request:@{@"@type" : @"getChatOwnerAfterLeaving", @"chat_id" : @(chatId)}
	   completion:^(NSDictionary *result){
		if (![result[@"@type"] isEqualToString:@"user"]){
			if (completion) completion(nil);
			return;
		}
		NSNumber *userId = result[@"id"] ?: @(0);
		NSString *first = result[@"first_name"] ?: @"";
		NSString *last = result[@"last_name"] ?: @"";
		NSString *name = [[NSString stringWithFormat:@"%@ %@", first, last]
				stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
		if (!name.length)
			name = [[TGClient shared] nameForUserId:userId.longLongValue] ?: @"Unknown";
		if (completion)
			completion(@{@"id" : userId, @"name" : name});
	}];
}

- (void)chatStatisticsForChat:(int64_t)chatId
				   completion:(void (^)(NSArray *rows, NSString *kind))completion {
	[[TGClient shared] request:@{@"@type" : @"getChatStatistics", @"chat_id" : @(chatId),
					@"is_dark" : @NO}
	   completion:^(NSDictionary *result){
		NSMutableArray *rows = [NSMutableArray array];
		NSString *kind = result[@"@type"] ?: @"";
		if ([kind isEqualToString:@"error"]){
			if (completion)
				completion(@[], @"");
			return;
		}
		[rows addObject:@{@"title" : @"Members",
						  @"detail" : TGStatValue(result[@"member_count"], @"")}];
		if ([kind isEqualToString:@"chatStatisticsSupergroup"]){
			[rows addObject:@{@"title" : @"Messages",
							  @"detail" : TGStatValue(result[@"message_count"], @"")}];
			[rows addObject:@{@"title" : @"Viewers",
							  @"detail" : TGStatValue(result[@"viewer_count"], @"")}];
			[rows addObject:@{@"title" : @"Senders",
							  @"detail" : TGStatValue(result[@"sender_count"], @"")}];
			for (NSDictionary *sender in result[@"top_senders"]){
				NSNumber *userId = sender[@"user_id"] ?: @(0);
				[rows addObject:@{
					@"title" : [NSString stringWithFormat:@"Top sender: %@",
							[[TGClient shared] nameForUserId:userId.longLongValue] ?: @"?"],
					@"detail" : [NSString stringWithFormat:@"%@ messages",
							sender[@"sent_message_count"] ?: @(0)],
				}];
			}
		} else if ([kind isEqualToString:@"chatStatisticsChannel"]){
			[rows addObject:@{@"title" : @"Mean views",
							  @"detail" : TGStatValue(result[@"mean_message_view_count"], @"")}];
			[rows addObject:@{@"title" : @"Mean shares",
							  @"detail" : TGStatValue(result[@"mean_message_share_count"], @"")}];
			[rows addObject:@{@"title" : @"Mean reactions",
							  @"detail" : TGStatValue(result[@"mean_message_reaction_count"], @"")}];
			[rows addObject:@{@"title" : @"Notifications on",
							  @"detail" : [NSString stringWithFormat:@"%.0f%%",
									[result[@"enabled_notifications_percentage"] doubleValue]]}];
		}
		if (completion)
			completion(rows, kind);
	}];
}

- (void)eventLogForChat:(int64_t)chatId isChannel:(BOOL)isChannel
			 completion:(void (^)(NSArray *events))completion {
	TGEventLogPage(chatId, isChannel, 0, [NSMutableArray array], nil, completion);
}

- (void)eventLogForChat:(int64_t)chatId isChannel:(BOOL)isChannel query:(NSString *)query
				filters:(NSDictionary *)filters userIds:(NSArray *)userIds
			 completion:(void (^)(NSArray *events))completion {
	NSMutableDictionary *filter = [NSMutableDictionary dictionary];
	filter[@"query"] = query ?: @"";
	if (filters) {
		NSMutableDictionary *typed = [filters mutableCopy];
		typed[@"@type"] = @"chatEventLogFilters";
		filter[@"filters"] = typed;
	}
	filter[@"user_ids"] = userIds ?: @[];
	TGEventLogPage(chatId, isChannel, 0, [NSMutableArray array], filter, completion);
}

- (void)reportChatPhotoInChat:(int64_t)chatId
					   reason:(NSString *)reason
					   detail:(NSString *)detail
				   completion:(void (^)(BOOL ok))completion {
	__weak TGClient *weakSelf = [TGClient shared];
	[[TGClient shared] request:@{@"@type" : @"getChat", @"chat_id" : @(chatId)}
	   completion:^(NSDictionary *chat){
		TGClient *me = [TGClient shared];
		NSArray *sizes = chat[@"photo"][@"sizes"];
		NSNumber *fileId = [sizes.lastObject[@"photo"][@"id"] isKindOfClass:NSNumber.class]
				? sizes.lastObject[@"photo"][@"id"] : nil;
		if (!fileId || !me){
			if (completion) completion(NO);
			return;
		}
		NSString *kind = [reason isEqualToString:@"violence"] ? @"reportReasonViolence"
				: ([reason isEqualToString:@"pornography"] ? @"reportReasonPornography"
				: ([reason isEqualToString:@"childAbuse"] ? @"reportReasonChildAbuse"
				: ([reason isEqualToString:@"copyright"] ? @"reportReasonCopyright"
				: ([reason isEqualToString:@"fake"] ? @"reportReasonFake"
				: ([reason isEqualToString:@"location"] ? @"reportReasonUnrelatedLocation"
				: ([reason isEqualToString:@"custom"] ? @"reportReasonCustom"
				: @"reportReasonSpam"))))));
		[me request:@{@"@type" : @"reportChatPhoto",
					  @"chat_id" : @(chatId),
					  @"file_id" : fileId,
					  @"reason" : @{@"@type" : kind},
					  @"text" : detail ?: @""}
		 completion:^(NSDictionary *result){
			if (completion)
				completion(![result[@"@type"] isEqualToString:@"error"]);
		}];
	}];
}

- (void)defaultChatPhotoEmojiStickersWithCompletion:
		(void (^)(NSArray *stickers))completion {
	[[TGClient shared] request:@{@"@type" : @"getDefaultChatPhotoCustomEmojiStickers"}
	   completion:^(NSDictionary *result){
		NSMutableArray *out = [NSMutableArray array];
		for (NSDictionary *sticker in result[@"stickers"]){
			if (![sticker isKindOfClass:NSDictionary.class])
				continue;
			NSNumber *emojiId = sticker[@"full_type"][@"custom_emoji_id"];
			if (!emojiId)
				continue;
			[out addObject:@{
				@"emoji"         : sticker[@"emoji"] ?: @"🙂",
				@"customEmojiId" : emojiId,
				@"fileId"        : sticker[@"sticker"][@"id"] ?: @(0),
				@"setId"         : sticker[@"set_id"] ?: @(0),
			}];
		}
		if (completion)
			completion(out);
	}];
}

- (void)setEmojiPhotoForChat:(int64_t)chatId
				customEmojiId:(int64_t)customEmojiId
					   colour:(NSInteger)colour
				   completion:(void (^)(BOOL ok))completion {
	[[TGClient shared] request:@{
		@"@type" : @"setChatPhoto",
		@"chat_id" : @(chatId),
		@"photo" : @{
			@"@type" : @"inputChatPhotoSticker",
			@"sticker" : @{
				@"@type" : @"chatPhotoSticker",
				@"type" : @{
					@"@type" : @"chatPhotoStickerTypeCustomEmoji",
					@"custom_emoji_id" : @(customEmojiId),
				},
				@"background_fill" : @{
					@"@type" : @"backgroundFillSolid",
					@"color" : @(colour),
				},
			},
		},
	} completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)setChatAccentColour:(int64_t)chatId colourId:(NSInteger)colourId {
	[[TGClient shared] setChatAccentColour:chatId colourId:colourId];
}

- (void)setChatProfileAccentColour:(int64_t)chatId colourId:(NSInteger)colourId {
	[[TGClient shared] setChatProfileAccentColour:chatId colourId:colourId];
}

- (void)setChatTheme:(int64_t)chatId name:(NSString *)name
		  completion:(void (^)(BOOL ok))completion {
	[[TGClient shared] request:@{
		@"@type" : @"setChatTheme",
		@"chat_id" : @(chatId),
		@"theme" : name.length
				? @{@"@type" : @"inputChatThemeEmoji", @"name" : name}
				: [NSNull null],
	} completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)setChatBackground:(int64_t)chatId
				imagePath:(NSString *)imagePath
				   colour:(NSInteger)colour
			  onlyForSelf:(BOOL)onlyForSelf
			   completion:(void (^)(BOOL ok))completion {
	if (!imagePath.length){
		if (completion) completion(NO);
		return;
	}
	[[TGClient shared] request:@{
		@"@type" : @"setChatBackground",
		@"chat_id" : @(chatId),
		@"background" : @{
			@"@type" : @"inputBackgroundLocal",
			@"background" : @{@"@type" : @"inputFileLocal", @"path" : imagePath},
		},
		@"type" : @{
			@"@type" : @"backgroundTypeWallpaper",
			@"is_blurred" : @NO,
			@"is_moving" : @NO,
		},
		@"dark_theme_dimming" : @(0),
		// A boosted group applies its background to everyone, so only a
		// private chat may keep one to it[TGClient shared].
		@"only_for_self" : @(onlyForSelf),
	} completion:^(NSDictionary *result){
		(void)colour;
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)deleteChatBackground:(int64_t)chatId restorePrevious:(BOOL)restore {
	[[TGClient shared] send:@{@"@type" : @"deleteChatBackground", @"chat_id" : @(chatId),
				 @"restore_previous" : @(restore)}];
}

- (void)setAvailableReactionsForChat:(int64_t)chatId
								mode:(NSString *)mode
						  completion:(void (^)(BOOL ok))completion {
	NSDictionary *reactions = nil;
	if ([mode isEqualToString:@"all"]){
		reactions = @{@"@type" : @"chatAvailableReactionsAll",
					  @"max_reaction_count" : @(11)};
	} else {
		NSArray *emojis = @[@"👍", @"❤️", @"🔥"];
		NSMutableArray *list = [NSMutableArray array];
		for (NSString *emoji in emojis)
			[list addObject:@{@"@type" : @"reactionTypeEmoji", @"emoji" : emoji}];
		reactions = @{@"@type" : @"chatAvailableReactionsSome",
					  @"reactions" : list,
					  @"max_reaction_count" : @(3)};
	}
	[[TGClient shared] request:@{@"@type" : @"setChatAvailableReactions",
					@"chat_id" : @(chatId),
					@"available_reactions" : reactions}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)setSlowModeDelayForChat:(int64_t)chatId
						seconds:(NSInteger)seconds
					 completion:(void (^)(BOOL ok))completion {
	[[TGClient shared] request:@{@"@type" : @"setChatSlowModeDelay", @"chat_id" : @(chatId),
					@"slow_mode_delay" : @(seconds)}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)toggleTranslatableForChat:(int64_t)chatId on:(BOOL)on {
	[[TGClient shared] send:@{@"@type" : @"toggleChatIsTranslatable", @"chat_id" : @(chatId),
				 @"is_translatable" : @(on)}];
}

- (void)toggleProtectedContentForChat:(int64_t)chatId
								   on:(BOOL)on
						   completion:(void (^)(BOOL ok))completion {
	[[TGClient shared] request:@{@"@type" : @"toggleChatHasProtectedContent",
					@"chat_id" : @(chatId),
					@"has_protected_content" : @(on)}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)toggleDefaultSilentForChat:(int64_t)chatId on:(BOOL)on {
	[[TGClient shared] send:@{@"@type" : @"toggleChatDefaultDisableNotification",
				 @"chat_id" : @(chatId),
				 @"default_disable_notification" : @(on)}];
}

- (void)setClientNote:(NSString *)note forChat:(int64_t)chatId
		   completion:(void (^)(BOOL ok))completion {
	[[TGClient shared] request:@{@"@type" : @"setChatClientData", @"chat_id" : @(chatId),
					@"client_data" : note ?: @""}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)setDiscussionGroup:(int64_t)discussionChatId
				   forChat:(int64_t)chatId
				completion:(void (^)(BOOL ok))completion {
	[[TGClient shared] request:@{@"@type" : @"setChatDiscussionGroup",
					@"chat_id" : @(chatId),
					@"discussion_chat_id" : @(discussionChatId)}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)setLocationAddress:(NSString *)address
				   forChat:(int64_t)chatId
				completion:(void (^)(BOOL ok))completion {
	[[TGClient shared] request:@{
		@"@type" : @"setChatLocation",
		@"chat_id" : @(chatId),
		@"location" : @{
			@"@type" : @"chatLocation",
			@"location" : @{@"@type" : @"location",
							@"latitude" : @0, @"longitude" : @0,
							@"horizontal_accuracy" : @0},
			@"address" : address ?: @"",
		},
	} completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)setMemberTag:(NSString *)tag
			  forUser:(int64_t)userId
			   inChat:(int64_t)chatId
		   completion:(void (^)(BOOL ok))completion {
	[[TGClient shared] request:@{@"@type" : @"setChatMemberTag", @"chat_id" : @(chatId),
					@"user_id" : @(userId), @"tag" : tag ?: @""}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)processProtectedContentDisableRequestInChat:(int64_t)chatId
										  messageId:(int64_t)messageId
											approve:(BOOL)approve
										 completion:(void (^)(BOOL ok))completion {
	[[TGClient shared] request:@{@"@type" : @"processChatHasProtectedContentDisableRequest",
					@"chat_id" : @(chatId),
					@"request_message_id" : @(messageId),
					@"approve" : @(approve)}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

#pragma mark - positions

- (void)sparsePositionsInChat:(int64_t)chatId
					   filter:(NSString *)filter
				   fromMessage:(int64_t)messageId
					completion:(void (^)(NSInteger total, NSArray *positions))completion {
	[[TGClient shared] request:@{
		@"@type" : @"getChatSparseMessagePositions",
		@"chat_id" : @(chatId),
		@"filter" : TGFilterFromName(filter),
		@"from_message_id" : @(messageId),
		@"limit" : @(100),
		@"saved_messages_topic_id" : @(0),
	} completion:^(NSDictionary *result){
		NSMutableArray *out = [NSMutableArray array];
		for (NSDictionary *entry in result[@"positions"]){
			if (![entry isKindOfClass:NSDictionary.class])
				continue;
			[out addObject:@{
				@"position"  : entry[@"position"] ?: @(0),
				@"messageId" : entry[@"message_id"] ?: @(0),
				@"date"      : entry[@"date"] ?: @(0),
			}];
		}
		if (completion)
			completion([result[@"total_count"] integerValue], out);
	}];
}

- (void)messagePosition:(int64_t)messageId
				 inChat:(int64_t)chatId
				 filter:(NSString *)filter
			 completion:(void (^)(NSInteger position, NSInteger total))completion {
	[[TGClient shared] request:@{
		@"@type" : @"getChatMessagePosition",
		@"chat_id" : @(chatId),
		@"topic_id" : [NSNull null],
		@"filter" : TGFilterFromName(filter),
		@"message_id" : @(messageId),
	} completion:^(NSDictionary *result){
		if (completion)
			completion([result[@"count"] integerValue], 0);
	}];
}

#pragma mark - sessions

- (void)toggleSession:(int64_t)sessionId canAcceptSecretChats:(BOOL)can {
	[[TGClient shared] send:@{@"@type" : @"toggleSessionCanAcceptSecretChats",
				 @"session_id" : @(sessionId),
				 @"can_accept_secret_chats" : @(can)}];
}

#pragma mark - compatibility resolvers

- (void)chatForBasicGroup:(int64_t)basicGroupId
			   completion:(void (^)(int64_t chatId))completion {
	[[TGClient shared] request:@{@"@type" : @"createBasicGroupChat",
					@"basic_group_id" : @(basicGroupId),
					@"force" : @NO}
	   completion:^(NSDictionary *result){
		// The resolver's row also shows the group's name. Keeping the chat
		// record is what puts that title in chatsById for the row to read.
		[[TGClient shared] mergeChat:result];
		if (completion)
			completion([result[@"id"] longLongValue]);
	}];
}

- (void)chatForSupergroup:(int64_t)supergroupId
			   completion:(void (^)(int64_t chatId))completion {
	[[TGClient shared] request:@{@"@type" : @"createSupergroupChat",
					@"supergroup_id" : @(supergroupId),
					@"force" : @NO}
	   completion:^(NSDictionary *result){
		if (completion)
			completion([result[@"id"] longLongValue]);
	}];
}

- (void)chatForSecretChat:(int32_t)secretChatId
			   completion:(void (^)(int64_t chatId))completion {
	[[TGClient shared] request:@{@"@type" : @"createSecretChat",
					@"secret_chat_id" : @(secretChatId)}
	   completion:^(NSDictionary *result){
		if (completion)
			completion([result[@"id"] longLongValue]);
	}];
}

@end
