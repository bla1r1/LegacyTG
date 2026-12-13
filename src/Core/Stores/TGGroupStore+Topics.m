//
// TGGroupStore+Topics.m - copied from TGClient+ChatMembers.mm for the group store.
//
#import "TGChatPageCache.h"
#import "TGGroupStore.h"
#import "TGErrorText.h"
#import "TGClient.h"
#import "TGClientInternal.h"

#import "TGClient+ChatMembers.h"
#import "TGClientInternal.h"
#ifndef typeof
#define typeof __typeof__
#endif


@implementation TGGroupStore (ChatMembers)

#pragma mark - members

/// One TDLib member as a row. The role is the status word the group screen
/// and the badge both read, and "owner" is the one status that is allowed to
/// hand the group over - so it travels as a flag rather than being spelled
/// out again by every caller.
NSDictionary *TGGMemberRowForMember(NSDictionary *member, NSString *name) {
	if (![member isKindOfClass:NSDictionary.class])
		return nil;
	int64_t userId = [member[@"member_id"][@"user_id"] longLongValue];
	if (!userId)
		return nil;
	NSDictionary *status = [member[@"status"] isKindOfClass:NSDictionary.class]
			? member[@"status"] : @{};
	NSString *word = TGMemberStatusName(status);
	// chatMember.tag is the member's tag, or the custom title when the
	// member is an administrator. It is what the badge shows instead of the
	// generic role word.
	NSString *tag = [member[@"tag"] isKindOfClass:NSString.class]
			? [member[@"tag"] stringByTrimmingCharactersInSet:
					[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";
	return @{
		@"id"     : @(userId),
		@"name"   : name ?: @"",
		@"status" : word,
		@"tag"    : tag ?: @"",
		@"owner"  : @([word isEqualToString:@"owner"]),
	};
}

- (void)membersOfChat:(int64_t)chatId completion:(void (^)(NSArray *))completion {
	__weak TGClient *weakSelf = [TGClient shared];
	[[TGClient shared] request:@{@"@type" : @"getChat", @"chat_id" : @(chatId)}
	   completion:^(NSDictionary *chat){
		NSDictionary *type = chat[@"type"];
		NSString *kind = type[@"@type"];

		void (^collect)(NSArray *) = ^(NSArray *members){
			TGClient *me = weakSelf;
			NSMutableArray *out = [NSMutableArray array];
			for (NSDictionary *member in members){
				NSDictionary *row = TGGMemberRowForMember(member,
						[me nameForUserId:[member[@"member_id"][@"user_id"] longLongValue]]);
				if (row)
					[out addObject:row];
			}
			if (completion) completion(out);
		};

		if ([kind isEqualToString:@"chatTypeBasicGroup"]){
			[[TGClient shared] request:@{
				@"@type"          : @"getBasicGroupFullInfo",
				@"basic_group_id" : type[@"basic_group_id"],
			} completion:^(NSDictionary *full){ collect(full[@"members"]); }];
			return;
		}
		if ([kind isEqualToString:@"chatTypeSupergroup"]){
			[[TGClient shared] request:@{
				@"@type"        : @"getSupergroupMembers",
				@"supergroup_id": type[@"supergroup_id"],
				@"filter"       : @{@"@type" : @"supergroupMembersFilterRecent"},
				@"offset"       : @(0),
				@"limit"        : @(50),
			} completion:^(NSDictionary *result){ collect(result[@"members"]); }];
			return;
		}
		if (completion) completion(@[]);
	}];
}

- (void)canSendInChat:(int64_t)chatId completion:(void (^)(BOOL, BOOL))completion {
	__weak TGClient *weakSelf = [TGClient shared];
	[[TGClient shared] request:@{@"@type" : @"getChat", @"chat_id" : @(chatId)}
	   completion:^(NSDictionary *chat){
		TGClient *me = weakSelf;
		if (!me) {
			if (completion) completion(NO, NO);
			return;
		}
		NSDictionary *type = chat[@"type"];
		BOOL isSupergroup = [type[@"@type"] isEqualToString:@"chatTypeSupergroup"];
		BOOL isChannel = isSupergroup && [type[@"is_channel"] boolValue];
		BOOL canSend = [chat[@"permissions"][@"can_send_basic_messages"] boolValue];
		if (isChannel) {
			canSend = [chat[@"can_be_edited"] boolValue] ||
					  [chat[@"permissions"][@"can_send_basic_messages"] boolValue];
		}
		if (canSend || !isSupergroup) {
			if (completion) completion(canSend, isChannel);
			return;
		}
		[me request:@{@"@type" : @"getSupergroup", @"supergroup_id" : type[@"supergroup_id"]}
		 completion:^(NSDictionary *group){
			BOOL directGroup = [group[@"is_direct_messages_group"] boolValue];
			if (completion) completion(directGroup, isChannel);
		}];
	}];
}

- (void)deleteChat:(int64_t)chatId {
	[[TGClient shared].chatsById removeObjectForKey:@(chatId)];
	[[TGClient shared] rebuildChats];

	// A group has to be left as well, or it comes straight back on the next
	// message.
	[[TGClient shared] request:@{@"@type" : @"getChat", @"chat_id" : @(chatId)}
	   completion:^(NSDictionary *chat){
		NSString *kind = chat[@"type"][@"@type"];
		BOOL isMembership = [kind isEqualToString:@"chatTypeSupergroup"] ||
							[kind isEqualToString:@"chatTypeBasicGroup"];
		[[TGClient shared] send:@{
			@"@type"       : @"deleteChatHistory",
			@"chat_id"     : @(chatId),
			@"remove_from_chat_list" : @YES,
			@"revoke"      : @NO,
		}];
		if (isMembership)
			[[TGClient shared] send:@{@"@type" : @"leaveChat", @"chat_id" : @(chatId)}];
	}];
}

/// Not leaving: the group or channel itself goes, for every member. TDLib
/// only allows it to the owner, and says so otherwise.
- (void)deleteChatForEveryone:(int64_t)chatId completion:(void (^)(NSString *error))completion {
	[[TGClient shared] request:@{@"@type" : @"deleteChat", @"chat_id" : @(chatId)}
	   completion:^(NSDictionary *result){
		BOOL ok = [result[@"@type"] isEqualToString:@"ok"];
		if (ok) {
			[[TGClient shared].chatsById removeObjectForKey:@(chatId)];
			[[TGClient shared] rebuildChats];
		}
		if (completion)
			completion(ok ? nil : (TGErrorTextFromTDError(result)));
	}];
}

/// The pinned chats in this order, top first. Telegram takes the whole list;
/// a chat left out is unpinned.
- (void)setPinnedChatIds:(NSArray *)chatIds {
	[[TGClient shared] send:@{@"@type" : @"setPinnedChats",
				 @"chat_list" : @{@"@type" : @"chatListMain"},
				 @"chat_ids" : chatIds ?: @[]}];
}

- (void)setChat:(int64_t)chatId joined:(BOOL)joined {
	[[TGClient shared] send:@{@"@type" : joined ? @"joinChat" : @"leaveChat", @"chat_id" : @(chatId)}];
}

- (void)pinnedMessageForChat:(int64_t)chatId
                  completion:(void (^)(NSDictionary *))completion {
	[[TGClient shared] request:@{@"@type" : @"getChatPinnedMessage", @"chat_id" : @(chatId)}
	   completion:^(NSDictionary *m){
		if (completion)
			completion([m[@"@type"] isEqualToString:@"message"] ? TGFlattenMessage(m) : nil);
	}];
}

- (void)setChat:(int64_t)chatId pinned:(BOOL)pinned {
	[[TGClient shared] send:@{
		@"@type"     : @"toggleChatIsPinned",
		@"chat_list" : @{@"@type" : @"chatListMain"},
		@"chat_id"   : @(chatId),
		@"is_pinned" : @(pinned),
	}];
}

/// A folder is a chat list of its own in TDLib, so this is getChats against
/// that list; the rows themselves are the ones the client already holds.
- (void)chatsInFolder:(NSInteger)folderId completion:(void (^)(NSArray *))completion {
	__weak TGClient *weakSelf = [TGClient shared];
	[[TGClient shared] request:@{
		@"@type"     : @"getChats",
		@"chat_list" : @{@"@type" : @"chatListFolder",
						 @"chat_folder_id" : @(folderId)},
		@"limit"     : @(100),
	} completion:^(NSDictionary *result){
		TGClient *me = weakSelf;
		if (!me){
			if (completion) completion(@[]);
			return;
		}
		NSMutableArray *out = [NSMutableArray array];
		for (NSNumber *chatId in result[@"chat_ids"]){
			NSDictionary *info = me.chatsById[chatId];
			// An unknown id is still a chat the folder holds: this folder
			// walk is often the first time tdlib hears about it, and its
			// info update runs behind the answer. A pending placeholder
			// keeps the merge honest (it counts the drop and retries)
			// instead of shrinking folder lists silently.
			if (info)
				[out addObject:info];
			else
				[out addObject:@{@"id" : chatId, @"pending" : @YES}];
		}
		NSLog(@"TGClient: folder %ld holds %lu chats",
				(long)folderId, (unsigned long)out.count);
		if (completion) completion(out);
	}];
}

/// One forumTopic in the shape the topic list and the Topic Info screen read.
/// `topic` is a forumTopic; getForumTopic answers with the same object, so
/// both paths share this and cannot disagree about a count or a flag.
NSDictionary *TGForumTopicsNextOffset(NSDictionary *result, NSInteger pageSize) {
	if (![result isKindOfClass:NSDictionary.class])
		return nil;
	NSArray *topics = [result[@"topics"] isKindOfClass:NSArray.class] ? result[@"topics"] : @[];
	int64_t date = [result[@"next_offset_date"] longLongValue];
	int64_t messageId = [result[@"next_offset_message_id"] longLongValue];
	int64_t topicId = [result[@"next_offset_forum_topic_id"] longLongValue];
	// A short page is the last one; zero offsets mean TDLib has no more.
	if ((NSInteger)topics.count < pageSize || (!date && !messageId && !topicId))
		return nil;
	return @{@"offset_date" : @(date), @"offset_message_id" : @(messageId),
			 @"offset_forum_topic_id" : @(topicId)};
}

static NSDictionary *TGGForumTopicRow(NSDictionary *topic) {
	if (![topic isKindOfClass:NSDictionary.class])
		return nil;
	NSDictionary *info = topic[@"info"];
	if (![info isKindOfClass:NSDictionary.class])
		info = topic;
	NSDictionary *icon = [info[@"icon"] isKindOfClass:NSDictionary.class]
			? info[@"icon"] : nil;
	NSDictionary *creator = [info[@"creator_id"] isKindOfClass:NSDictionary.class]
			? info[@"creator_id"] : nil;
	NSDictionary *last = [topic[@"last_message"] isKindOfClass:NSDictionary.class]
			? topic[@"last_message"] : nil;
	id thread = info[@"forum_topic_id"] ?: info[@"message_thread_id"];
	if (![thread isKindOfClass:NSNumber.class])
		thread = @(0);
	NSDictionary *settings = [topic[@"notification_settings"]
			isKindOfClass:NSDictionary.class] ? topic[@"notification_settings"] : nil;
	NSString *title = last ? (TGMessagePreview(last) ?: @"") : @"";
	return @{
		@"threadId" : thread,
		@"name"     : info[@"name"] ?: @"",
		@"text"     : title,
		@"date"     : last[@"date"] ?: @(0),
		@"unread"   : topic[@"unread_count"] ?: @(0),
		@"unreadMentions" : topic[@"unread_mention_count"] ?: @(0),
		@"unreadReactions" : topic[@"unread_reaction_count"] ?: @(0),
		@"unreadPollVotes" : topic[@"unread_poll_vote_count"] ?: @(0),
		@"pinned"   : topic[@"is_pinned"] ?: @NO,
		@"order"    : topic[@"order"] ?: @(0),
		@"general"  : info[@"is_general"] ?: @NO,
		@"closed"   : info[@"is_closed"] ?: @NO,
		@"hidden"   : info[@"is_hidden"] ?: @NO,
		@"outgoing" : info[@"is_outgoing"] ?: @NO,
		@"implicitName" : info[@"is_name_implicit"] ?: @NO,
		@"created"  : info[@"creation_date"] ?: @(0),
		@"creatorId" : creator[@"user_id"] ?: @(0),
		@"colour"   : icon[@"color"] ?: @(0),
		@"iconEmojiId" : icon[@"custom_emoji_id"] ?: @(0),
		@"notificationSettings" : settings ?: @{},
	};
}

/// A forum keeps several threads in one chat; each topic reads like a chat row.
/// TDLib hands topics a hundred at a time with the offsets of the next page
/// (forumTopics.next_offset_*); the list is walked to its end, at most
/// TGForumTopicPagesMax pages, so a forum past a hundred topics is whole.
static const NSInteger TGForumTopicPageSize = 100;
static const NSInteger TGForumTopicPagesMax = 10;

static NSString *TGForumTopicsPath(int64_t chatId) {
	int64_t account = [[TGClient shared].me[@"id"] longLongValue];
	if (!account || !chatId)
		return nil;
	return [[TGChatPageCache directoryForAccount:account] stringByAppendingPathComponent:
			[NSString stringWithFormat:@"topics-%lld.json", chatId]];
}

- (NSArray *)savedForumTopicsForChat:(int64_t)chatId {
	NSString *path = TGForumTopicsPath(chatId);
	NSData *data = path ? [NSData dataWithContentsOfFile:path] : nil;
	id topics = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
	return [topics isKindOfClass:NSArray.class] ? topics : nil;
}

- (void)forumTopicsForChat:(int64_t)chatId completion:(void (^)(NSArray *))completion {
	NSMutableArray *out = [NSMutableArray array];
	[self forumTopicsForChat:chatId offset:nil page:0 into:out completion:^(NSArray *topics){
		NSString *path = TGForumTopicsPath(chatId);
		// Topic rows carry only JSON values; one that does not is skipped,
		// never half-written.
		if (path && topics.count && [NSJSONSerialization isValidJSONObject:topics]){
			NSData *data = [NSJSONSerialization dataWithJSONObject:topics options:0 error:NULL];
			[[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
									  withIntermediateDirectories:YES attributes:nil error:NULL];
			[data writeToFile:path atomically:YES];
		}
		if (completion) completion(topics);
	}];
}

- (void)forumTopicsForChat:(int64_t)chatId
					offset:(NSDictionary *)offset
					  page:(NSInteger)page
					  into:(NSMutableArray *)out
				completion:(void (^)(NSArray *))completion {
	__weak typeof(self) weakSelf = self;
	[[TGClient shared] request:@{
		@"@type"                 : @"getForumTopics",
		@"chat_id"               : @(chatId),
		@"query"                 : @"",
		@"offset_date"           : offset[@"offset_date"] ?: @(0),
		@"offset_message_id"     : offset[@"offset_message_id"] ?: @(0),
		@"offset_forum_topic_id" : offset[@"offset_forum_topic_id"] ?: @(0),
		@"limit"                 : @(TGForumTopicPageSize),
	} completion:^(NSDictionary *result){
		for (NSDictionary *topic in result[@"topics"]){
			NSDictionary *row = TGGForumTopicRow(topic);
			if (row)
				[out addObject:row];
		}
		NSDictionary *next = TGForumTopicsNextOffset(result, TGForumTopicPageSize);
		if (next && page + 1 < TGForumTopicPagesMax && weakSelf){
			[weakSelf forumTopicsForChat:chatId offset:next page:page + 1
									into:out completion:completion];
			return;
		}
		NSLog(@"TGClient: %lu forum topics", (unsigned long)out.count);
		if (completion) completion(out);
	}];
}

- (void)forumTopic:(int64_t)threadId
            inChat:(int64_t)chatId
        completion:(void (^)(NSDictionary *))completion {
	if (!chatId || !threadId){
		if (completion) completion(nil);
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"getForumTopic",
					@"chat_id" : @(chatId),
					@"forum_topic_id" : @(threadId)}
	   completion:^(NSDictionary *result){
		if ([result[@"@type"] isEqualToString:@"error"]){
			NSLog(@"getForumTopic %lld/%lld: %@",
				  (long long)chatId, (long long)threadId, result[@"message"]);
			if (completion) completion(nil);
			return;
		}
		if (completion) completion(TGGForumTopicRow(result));
	}];
}

- (void)forumTopicLinkForTopic:(int64_t)threadId
                         inChat:(int64_t)chatId
                     completion:(void (^)(NSString *))completion {
	if (!chatId || !threadId){
		if (completion) completion(nil);
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"getForumTopicLink",
					@"chat_id" : @(chatId),
					@"forum_topic_id" : @(threadId)}
	   completion:^(NSDictionary *result){
		if ([result[@"@type"] isEqualToString:@"error"]){
			NSLog(@"getForumTopicLink %lld/%lld: %@",
				  (long long)chatId, (long long)threadId, result[@"message"]);
			if (completion) completion(nil);
			return;
		}
		NSString *link = result[@"link"];
		if (completion) completion(link.length ? link : nil);
	}];
}

- (void)readAllForumTopicMentionsInChat:(int64_t)chatId
                                  topic:(int64_t)threadId
                             completion:(void (^)(BOOL, NSString *))completion {
	if (!chatId || !threadId){
		if (completion) completion(NO, @"That topic has no id.");
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"readAllForumTopicMentions",
					@"chat_id" : @(chatId),
					@"forum_topic_id" : @(threadId)}
	   completion:^(NSDictionary *result){
		BOOL ok = ![result[@"@type"] isEqualToString:@"error"];
		NSString *error = ok ? nil : (TGErrorTextFromTDError(result));
		if (!ok)
			NSLog(@"readAllForumTopicMentions %lld/%lld: %@",
				  (long long)chatId, (long long)threadId, error);
		if (completion) completion(ok, error);
	}];
}

- (void)readAllForumTopicPollVotesInChat:(int64_t)chatId
                                   topic:(int64_t)threadId
                              completion:(void (^)(BOOL, NSString *))completion {
	if (!chatId || !threadId){
		if (completion) completion(NO, @"That topic has no id.");
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"readAllForumTopicPollVotes",
					@"chat_id" : @(chatId),
					@"forum_topic_id" : @(threadId)}
	   completion:^(NSDictionary *result){
		BOOL ok = ![result[@"@type"] isEqualToString:@"error"];
		NSString *error = ok ? nil : (TGErrorTextFromTDError(result));
		if (!ok)
			NSLog(@"readAllForumTopicPollVotes %lld/%lld: %@",
				  (long long)chatId, (long long)threadId, error);
		if (completion) completion(ok, error);
	}];
}

- (void)setForumTopicNotificationSettings:(NSDictionary *)settings
                                    topic:(int64_t)threadId
                                   inChat:(int64_t)chatId
                               completion:(void (^)(BOOL, NSString *))completion {
	if (![settings isKindOfClass:NSDictionary.class] || !chatId || !threadId){
		if (completion) completion(NO, @"That topic has no settings to write.");
		return;
	}
	NSMutableDictionary *record = [settings mutableCopy];
	record[@"@type"] = @"chatNotificationSettings";
	[[TGClient shared] request:@{@"@type" : @"setForumTopicNotificationSettings",
					@"chat_id" : @(chatId),
					@"forum_topic_id" : @(threadId),
					@"notification_settings" : record}
	   completion:^(NSDictionary *result){
		BOOL ok = ![result[@"@type"] isEqualToString:@"error"];
		NSString *error = ok ? nil : (TGErrorTextFromTDError(result));
		if (!ok)
			NSLog(@"setForumTopicNotificationSettings %lld/%lld: %@",
				  (long long)chatId, (long long)threadId, error);
		if (completion) completion(ok, error);
	}];
}

- (void)setPinnedForumTopics:(NSArray *)topicIds
                      inChat:(int64_t)chatId
                  completion:(void (^)(BOOL, NSString *))completion {
	if (!chatId){
		if (completion) completion(NO, @"That chat has no id.");
		return;
	}
	NSMutableArray *ids = [NSMutableArray array];
	for (NSNumber *topicId in topicIds ?: @[])
		if ([topicId isKindOfClass:NSNumber.class])
			[ids addObject:@([topicId longLongValue])];
	[[TGClient shared] request:@{@"@type" : @"setPinnedForumTopics",
					@"chat_id" : @(chatId),
					@"forum_topic_ids" : ids}
	   completion:^(NSDictionary *result){
		BOOL ok = ![result[@"@type"] isEqualToString:@"error"];
		NSString *error = ok ? nil : (TGErrorTextFromTDError(result));
		if (!ok)
			NSLog(@"setPinnedForumTopics %lld: %@", (long long)chatId, error);
		if (completion) completion(ok, error);
	}];
}

- (void)toggleGeneralForumTopicHidden:(BOOL)hidden
                               inChat:(int64_t)chatId
                           completion:(void (^)(BOOL, NSString *))completion {
	if (!chatId){
		if (completion) completion(NO, @"That chat has no id.");
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"toggleGeneralForumTopicIsHidden",
					@"chat_id" : @(chatId),
					@"is_hidden" : @(hidden)}
	   completion:^(NSDictionary *result){
		BOOL ok = ![result[@"@type"] isEqualToString:@"error"];
		NSString *error = ok ? nil : (TGErrorTextFromTDError(result));
		if (!ok)
			NSLog(@"toggleGeneralForumTopicIsHidden %lld: %@",
				  (long long)chatId, error);
		if (completion) completion(ok, error);
	}];
}

- (void)readAllForumTopicReactionsInChat:(int64_t)chatId
                                  topic:(int64_t)threadId
                             completion:(void (^)(BOOL))completion {
	if (!chatId || !threadId){
		if (completion) completion(NO);
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"readAllForumTopicReactions",
					@"chat_id" : @(chatId),
					@"forum_topic_id" : @(threadId)}
	   completion:^(NSDictionary *result){
		BOOL ok = ![result[@"@type"] isEqualToString:@"error"];
		if (!ok)
			NSLog(@"readAllForumTopicReactions %lld/%lld: %@",
					(long long)chatId, (long long)threadId, result[@"message"]);
		if (completion) completion(ok);
	}];
}

/// TDLib takes an RGB value, not a palette index, and the server accepts only
/// these six hues. The screen names them in the same order.
static NSInteger TGGForumTopicColour(NSInteger index) {
	static const NSInteger hues[] = {
		0x6FB9F0, 0xFFD67E, 0xCB86DB, 0x8EEE98, 0xFF93B2, 0xFB6F5F
	};
	NSInteger count = (NSInteger)(sizeof(hues) / sizeof(hues[0]));
	if (index < 0)
		index = 0;
	return hues[index % count];
}

/// A topic made: its thread id is what every later edit answers through.
/// A topic made without a name is what tapping "General" makes, and TDLib
/// names it it[TGClient shared].
- (void)createForumTopicInChat:(int64_t)chatId
						  name:(NSString *)name
				   iconColour:(NSInteger)colour
				  iconEmojiId:(int64_t)iconEmojiId
				   completion:(void (^)(int64_t threadId, NSString *name))completion {
	if (!name.length){
		if (completion) completion(0, nil);
		return;
	}
	[[TGClient shared] request:@{
		@"@type"            : @"createForumTopic",
		@"chat_id"          : @(chatId),
		@"name"             : name,
		@"is_name_implicit" : @NO,
		@"icon"             : @{@"@type" : @"forumTopicIcon",
								@"color" : @(TGGForumTopicColour(colour)),
								@"custom_emoji_id" : @(iconEmojiId)},
	} completion:^(NSDictionary *info){
		if (completion)
			completion([info[@"forum_topic_id"] integerValue],
					   info[@"name"] ?: name);
	}];
}

/// The default set is a sticker set under the hood; only the emoji character
/// and its id matter to the picker, so the thumbnails are left alone.
- (void)forumTopicDefaultIconsWithCompletion:(void (^)(NSArray *))completion {
	[[TGClient shared] request:@{@"@type" : @"getForumTopicDefaultIcons"}
	   completion:^(NSDictionary *result){
		NSMutableArray *out = [NSMutableArray array];
		for (NSDictionary *sticker in result[@"stickers"]){
			if (![sticker isKindOfClass:NSDictionary.class])
				continue;
			NSNumber *emojiId = sticker[@"full_type"][@"custom_emoji_id"];
			NSString *emoji = sticker[@"emoji"];
			if (!emojiId || !emoji.length)
				continue;
			[out addObject:@{@"id" : emojiId, @"emoji" : emoji}];
		}
		NSLog(@"TGClient: %lu default topic icons",
			  (unsigned long)out.count);
		if (completion) completion(out);
	}];
}

/// An empty name means "keep the old one", so this touches only the icon.
/// 0 is a real value here: it removes the emoji and leaves the colour.
- (void)setForumTopicIcon:(int64_t)iconEmojiId
				 threadId:(int64_t)threadId
				   inChat:(int64_t)chatId
			   completion:(void (^)(BOOL ok))completion {
	[[TGClient shared] request:@{
		@"@type"                 : @"editForumTopic",
		@"chat_id"               : @(chatId),
		@"forum_topic_id"        : @(threadId),
		@"name"                  : @"",
		@"edit_icon_custom_emoji" : @YES,
		@"icon_custom_emoji_id"  : @(iconEmojiId),
	} completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

/// Renaming a topic does not touch its icon; an emoji id renames with it.
- (void)renameForumTopic:(int64_t)threadId
				   inChat:(int64_t)chatId
					 name:(NSString *)name
			 iconEmojiId:(int64_t)iconEmojiId
			  completion:(void (^)(BOOL ok))completion {
	if (!name.length){
		if (completion) completion(NO);
		return;
	}
	[[TGClient shared] request:@{
		@"@type"                : @"editForumTopic",
		@"chat_id"              : @(chatId),
		@"forum_topic_id"       : @(threadId),
		@"name"                 : name,
		@"edit_icon_custom_emoji" : @(iconEmojiId != 0),
		@"icon_custom_emoji_id"  : @(iconEmojiId),
	} completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

/// Closing, pinning and deleting a topic: the one topic, said plainly.
- (void)toggleForumTopic:(int64_t)threadId inChat:(int64_t)chatId closed:(BOOL)closed {
	[[TGClient shared] send:@{
		@"@type"          : @"toggleForumTopicIsClosed",
		@"chat_id"        : @(chatId),
		@"forum_topic_id" : @(threadId),
		@"is_closed"      : @(closed),
	}];
}

- (void)toggleForumTopic:(int64_t)threadId inChat:(int64_t)chatId pinned:(BOOL)pinned {
	[[TGClient shared] send:@{
		@"@type"          : @"toggleForumTopicIsPinned",
		@"chat_id"        : @(chatId),
		@"forum_topic_id" : @(threadId),
		@"is_pinned"      : @(pinned),
	}];
}

- (void)deleteForumTopic:(int64_t)threadId inChat:(int64_t)chatId {
	[[TGClient shared] send:@{
		@"@type"          : @"deleteForumTopic",
		@"chat_id"        : @(chatId),
		@"forum_topic_id" : @(threadId),
	}];
}

/// A forum shown as one flow of messages instead of a list of topics - the
/// channel's own trick. What it is now is read off the chat, so the flip
/// asks first and then says what it did.
- (void)setChatViewAsTopics:(int64_t)chatId
			   viewAsTopics:(BOOL)viewAsTopics
				 completion:(void (^)(BOOL ok))completion {
	[[TGClient shared] request:@{
		@"@type"         : @"toggleChatViewAsTopics",
		@"chat_id"       : @(chatId),
		@"view_as_topics" : @(viewAsTopics),
	} completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

/// The channel's direct-messages group, switched on or off. A non-zero price
/// only travels with the "on" state; TDLib keeps the old price otherwise.
- (void)setDirectMessagesEnabled:(BOOL)enabled
					   paidStars:(NSInteger)paidStars
						  inChat:(int64_t)chatId
					  completion:(void (^)(BOOL ok))completion {
	[[TGClient shared] request:@{
		@"@type"                 : @"setChatDirectMessagesGroup",
		@"chat_id"               : @(chatId),
		@"is_enabled"            : @(enabled),
		@"paid_message_star_count" : @(enabled ? MAX((NSInteger)0, paidStars) : 0),
	} completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

/// Whether a forum is being shown as topics right now, read off the chat.
- (void)chatWithViewAsTopics:(int64_t)chatId
				  completion:(void (^)(BOOL viewAsTopics))completion {
	[[TGClient shared] request:@{@"@type" : @"getChat", @"chat_id" : @(chatId)}
	   completion:^(NSDictionary *chat){
		if (completion)
			completion([chat[@"view_as_topics"] boolValue]);
	}];
}

- (void)chatProfile:(int64_t)chatId completion:(void (^)(NSDictionary *))completion {
	__weak TGClient *weakSelf = [TGClient shared];
	// The online count only arrives as updateChatOnlineMemberCount and lives
	// on the cached list row, never on the getChat answer below.
	NSNumber *online = weakSelf.chatsById[@(chatId)][@"onlineMembers"];
	[[TGClient shared] request:@{@"@type" : @"getChat", @"chat_id" : @(chatId)}
	   completion:^(NSDictionary *chat){
		NSString *kind = chat[@"type"][@"@type"];
		__block BOOL verified = NO;
		__block BOOL hasDM = NO;
		__block BOOL adminDM = NO;
		void (^answer)(NSDictionary *) = ^(NSDictionary *full){
			int64_t dmId = [full[@"direct_messages_chat_id"] longLongValue];
			int64_t commId = [full[@"community_id"] longLongValue];
			if (completion) completion(@{
				@"description" : full[@"description"] ?: @"",
				@"members"     : full[@"member_count"] ?: @0,
				@"inviteLink"  : full[@"invite_link"][@"invite_link"] ?: @"",
				@"online"      : online ?: @0,
				@"verified"    : @(verified),
				@"linkedChatId": full[@"linked_chat_id"] ?: @0,
				@"directMessagesChatId": @(dmId),
				@"communityId" : @(commId),
				@"hasDirectMessages": @(hasDM || dmId != 0),
				@"canManageDirectMessages": @(adminDM),
			});
		};

		if ([kind isEqualToString:@"chatTypeSupergroup"]){
			NSNumber *supergroupId = chat[@"type"][@"supergroup_id"];
			// The mark is on the supergroup record, not on its full info.
			[[TGClient shared] request:@{@"@type" : @"getSupergroup", @"supergroup_id" : supergroupId}
				   completion:^(NSDictionary *group){
				verified = [group[@"verification_status"][@"is_verified"] boolValue];
				hasDM = [group[@"has_direct_messages_group"] boolValue];
				adminDM = [group[@"is_administered_direct_messages_group"] boolValue];
				[[TGClient shared] request:@{@"@type" : @"getSupergroupFullInfo",
									@"supergroup_id" : supergroupId}
					   completion:answer];
			}];
		} else if ([kind isEqualToString:@"chatTypeBasicGroup"]){
			[[TGClient shared] request:@{@"@type" : @"getBasicGroupFullInfo",
								@"basic_group_id" : chat[@"type"][@"basic_group_id"]}
				   completion:answer];
		} else {
			answer(@{});
		}
	}];
}

- (BOOL)isChatMuted:(int64_t)chatId {
	return [[TGClient shared].chatsById[@(chatId)][@"isMuted"] boolValue];
}

- (BOOL)chatIsSavedMessages:(int64_t)chatId {
	if (chatId != 0 && chatId == [[TGClient shared] savedMessagesChatId])
		return YES;
	return [[TGClient shared].chatsById[@(chatId)][@"isSaved"] boolValue];
}

- (void)clearHistoryInChat:(int64_t)chatId {
	[[TGClient shared] clearHistoryInChat:chatId revoke:NO];
}

- (void)clearHistoryInChat:(int64_t)chatId revoke:(BOOL)revoke {
	// Without remove_from_chat_list this empties the chat and leaves it there,
	// which is what "clear history" means as opposed to "delete chat".
	[[TGClient shared] send:@{
		@"@type"                 : @"deleteChatHistory",
		@"chat_id"               : @(chatId),
		@"remove_from_chat_list" : @NO,
		@"revoke"                : @(revoke),
	}];
}

- (void)setChat:(int64_t)chatId autoDeleteSeconds:(NSInteger)seconds {
	[[TGClient shared] send:@{
		@"@type"   : @"setChatMessageAutoDeleteTime",
		@"chat_id" : @(chatId),
		@"message_auto_delete_time" : @(seconds),
	}];
}

- (void)chatWithUsername:(NSString *)username
              completion:(void (^)(int64_t, NSString *))completion {
	// searchPublicChat resolves the name and puts the chat in the local
	// database in one step, which is what a link or a QR code needs.
	[[TGClient shared] request:@{
		@"@type"    : @"searchPublicChat",
		@"username" : username ?: @"",
	} completion:^(NSDictionary *chat){
		if (completion)
			completion([chat[@"id"] longLongValue], chat[@"title"]);
	}];
}

- (void)joinChatByInviteLink:(NSString *)inviteLink
                  completion:(void (^)(int64_t, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"       : @"joinChatByInviteLink",
		@"invite_link" : inviteLink ?: @"",
	} completion:^(NSDictionary *chat){
		if (completion)
			completion([chat[@"id"] longLongValue], chat[@"title"]);
	}];
}

- (void)openChat:(int64_t)chatId {
	[[TGClient shared] send:@{
		@"@type"   : @"openChat",
		@"chat_id" : @(chatId),
	}];
}

/// The unsent message in the composer, kept on Telegram's side so it is there
/// on the next launch and on every other device. An empty text clears it.
- (void)setDraft:(NSString *)text
		  inChat:(int64_t)chatId
		  thread:(int64_t)threadId
		 replyTo:(int64_t)replyToId {
	NSMutableDictionary *request = [@{
		@"@type"             : @"setChatDraftMessage",
		@"chat_id"           : @(chatId),
		@"message_thread_id" : @(threadId),
	} mutableCopy];

	if (text.length){
		NSMutableDictionary *draft = [@{
			@"@type"                : @"draftMessage",
			@"input_message_text"   : @{
				@"@type" : @"inputMessageText",
				@"text"  : @{@"@type" : @"formattedText", @"text" : text},
			},
		} mutableCopy];
		if (replyToId != 0)
			draft[@"reply_to"] = @{@"@type" : @"inputMessageReplyToMessage",
								   @"message_id" : @(replyToId)};
		request[@"draft_message"] = draft;
	}
	// With no draft_message at all the draft is cleared, which is what an
	// empty composer means.

	[[TGClient shared] send:request];

	// The chat list shows the draft in place of the last message, and the
	// update that confirms this takes a round trip.
	NSMutableDictionary *cached = [[TGClient shared].chatsById[@(chatId)] mutableCopy];
	if (cached){
		cached[@"draft"] = text ?: @"";
		[TGClient shared].chatsById[@(chatId)] = cached;
		[[TGClient shared] rebuildChats];
	}
}

/// What was last typed into this chat and not sent, from whichever client
/// typed it. Empty when there is none.
- (NSString *)draftForChat:(int64_t)chatId {
	NSString *draft = [TGClient shared].chatsById[@(chatId)][@"draft"];
	return [draft isKindOfClass:NSString.class] ? draft : @"";
}

/// The blue dot you put there your[TGClient shared]. Telegram keeps it per chat, and it
/// survives until the chat is opened.
- (void)setChat:(int64_t)chatId markedUnread:(BOOL)unread {
	[[TGClient shared] send:@{
		@"@type"                : @"toggleChatIsMarkedAsUnread",
		@"chat_id"              : @(chatId),
		@"is_marked_as_unread"  : @(unread),
	}];
}

/// Clears the @ and the reaction badge on a chat. Reading the messages does
/// not do it: Telegram counts mentions and reactions separately from unread.
- (void)readAllMentionsAndReactionsInChat:(int64_t)chatId {
	[[TGClient shared] send:@{@"@type" : @"readAllChatMentions",  @"chat_id" : @(chatId)}];
	[[TGClient shared] send:@{@"@type" : @"readAllChatReactions", @"chat_id" : @(chatId)}];
}

@end

// vim:ft=objc
