//
// TGMessageStore+History.m - the history requests the Chat owns.
//
// The paging window and the offset math stay in the chat view; this file owns
// the TDLib calls, the forum/thread fallback and the flattening of each page.
//
#import "TGMessageStore.h"
#import "TGClient.h"
#import "TGClientInternal.h"
#import "TGClient+SavedMessages.h"

@implementation TGMessageStore (History)

- (void)historyForChat:(int64_t)chatId
                thread:(int64_t)threadId
                 limit:(NSInteger)limit
            completion:(void (^)(NSArray *))completion {
	if (threadId == 0)
		[self historyForChat:chatId limit:limit completion:completion];
	else
		[self historyForChat:chatId thread:threadId fromMessageId:0 offset:0
					   limit:limit completion:completion];
}

- (void)historyForChat:(int64_t)chatId
                thread:(int64_t)threadId
         fromMessageId:(int64_t)fromMessageId
                offset:(NSInteger)offset
                 limit:(NSInteger)limit
            completion:(void (^)(NSArray *))completion {
	if (threadId == 0){
		[self historyForChat:chatId fromMessageId:fromMessageId offset:offset
					   limit:limit completion:completion];
		return;
	}

	// A Saved Messages topic is not a message thread; TDLib keeps its own
	// history call for it, and the thread call answers nothing there.
	if ([[TGClient shared] chatIsSavedMessages:chatId]){
		[[TGClient shared] historyForSavedTopic:threadId fromMessageId:fromMessageId
										 offset:offset limit:limit completion:completion];
		return;
	}

	// A forum topic has a topic call of its own. A plain supergroup thread
	// has no forum id, so an error falls back to the message-thread call.
	NSMutableDictionary *ask = [@{
		@"@type"           : @"getForumTopicHistory",
		@"chat_id"         : @(chatId),
		@"forum_topic_id"  : @(threadId),
		@"from_message_id" : @(fromMessageId),
		@"offset"          : @(offset),
		@"limit"           : @(limit),
	} mutableCopy];
	[[TGClient shared] request:ask completion:^(NSDictionary *result){
		NSArray *msgs = result[@"messages"];
		if ([msgs isKindOfClass:NSArray.class]){
			NSMutableArray *out = [NSMutableArray arrayWithCapacity:msgs.count];
			for (NSDictionary *m in [[msgs reverseObjectEnumerator] allObjects])
				[out addObject:TGFlattenMessage(m)];
			if (completion) completion(out);
			return;
		}
		ask[@"@type"] = @"getMessageThreadHistory";
		ask[@"message_id"] = @(threadId);
		[ask removeObjectForKey:@"forum_topic_id"];
		[[TGClient shared] request:ask completion:^(NSDictionary *threadResult){
			NSArray *threadMsgs = threadResult[@"messages"];
			if (![threadMsgs isKindOfClass:NSArray.class]){
				NSLog(@"TGMessageStore: thread history -> %@", threadResult[@"@type"]);
				if (completion) completion(@[]);
				return;
			}
			NSMutableArray *out = [NSMutableArray arrayWithCapacity:threadMsgs.count];
			for (NSDictionary *m in [[threadMsgs reverseObjectEnumerator] allObjects])
				[out addObject:TGFlattenMessage(m)];
			if (completion) completion(out);
		}];
	}];
}

- (int64_t)lastMessageIdInChat:(int64_t)chatId {
	return [[TGClient shared].chatsById[@(chatId)][@"lastId"] longLongValue];
}

/// From the chat's last message, offset -1 so the page holds it (offset 0
/// leaves from_message_id out, B28), and a backward walk after it.
static const NSInteger kTGHistoryFromLastOffset = -1;

- (void)historyForChat:(int64_t)chatId
                 limit:(NSInteger)limit
            completion:(void (^)(NSArray *))completion {
	// From 0 TDLib answers a chat it has not loaded with the one message it
	// holds (0.7 s on the iPod touch 4), and the page comes on the second
	// call: from the last message the first call reads a whole batch.
	int64_t last = [self lastMessageIdInChat:chatId];
	if (last <= 0){
		[self historyForChat:chatId fromMessageId:0 limit:limit completion:completion];
		return;
	}
	[self fetchHistoryChunkForChat:chatId fromMessageId:last offset:kTGHistoryFromLastOffset
							 limit:limit collected:[NSMutableArray array] completion:completion];
}

- (void)historyForChat:(int64_t)chatId
         fromMessageId:(int64_t)fromMessageId
                 limit:(NSInteger)limit
            completion:(void (^)(NSArray *))completion {
	[self historyForChat:chatId fromMessageId:fromMessageId offset:0
				   limit:limit completion:completion];
}

- (void)historyForChat:(int64_t)chatId
                thread:(int64_t)threadId
       aroundMessageId:(int64_t)messageId
                 limit:(NSInteger)limit
            completion:(void (^)(NSArray *))completion {
	// Offset 0 starts just before from_message_id and leaves it out, so a jump
	// fetched the page next to its target and then could not find it (B28).
	[self historyForChat:chatId thread:threadId fromMessageId:messageId offset:-(limit / 2)
				   limit:limit completion:completion];
}

- (void)messageAtDate:(NSTimeInterval)date
			   inChat:(int64_t)chatId
			   thread:(int64_t)threadId
		   completion:(void (^)(NSDictionary *message))completion {
	[[TGClient shared] messageAtDate:date inChat:chatId completion:^(NSDictionary *found){
		int64_t foundId = [found[@"id"] longLongValue];
		if (!threadId || !foundId){
			if (completion) completion(found);
			return;
		}
		// TDLib looks a day up in the whole chat only: the topic's last
		// message up to that one is the topic's answer.
		[self historyForChat:chatId thread:threadId fromMessageId:foundId + 1 offset:0
					   limit:1 completion:^(NSArray *messages){
			if (completion) completion(messages.lastObject);
		}];
	}];
}

- (void)historyForChat:(int64_t)chatId
         fromMessageId:(int64_t)fromMessageId
                offset:(NSInteger)offset
                 limit:(NSInteger)limit
            completion:(void (^)(NSArray *))completion {
	// getChatHistory returns only what TDLib already holds, and picks the
	// batch size itself - a first call on a cold chat often answers with one
	// message. Walk backwards (or forwards if offset < 0) until we have enough.
	NSMutableArray *collected = [NSMutableArray array];
	[self fetchHistoryChunkForChat:chatId
					 fromMessageId:fromMessageId
							offset:offset
							 limit:limit
						 collected:collected
						completion:completion];
}

- (void)fetchHistoryChunkForChat:(int64_t)chatId
                   fromMessageId:(int64_t)fromMessageId
                          offset:(NSInteger)offset
                           limit:(NSInteger)limit
                       collected:(NSMutableArray *)collected
                      completion:(void (^)(NSArray *))completion {
	[[TGClient shared] request:@{
		@"@type"           : @"getChatHistory",
		@"chat_id"         : @(chatId),
		@"from_message_id" : @(fromMessageId),
		@"offset"          : @(offset),
		@"limit"           : @(limit),
		@"only_local"      : @NO,
	} completion:^(NSDictionary *result){
		NSArray *msgs = result[@"messages"];

		if (![msgs isKindOfClass:NSArray.class] || msgs.count == 0){
			// End of the chat, or an error - hand back what we have, oldest
			// first, which is the order a chat view wants.
			if (completion)
				completion([[collected reverseObjectEnumerator] allObjects]);
			return;
		}

		for (NSDictionary *m in msgs)
			[collected addObject:TGFlattenMessage(m)];

		if (offset < 0 && offset != kTGHistoryFromLastOffset){
			// Fetching newer messages: TDLib returns messages newest first.
			// Reverse them so they are in chronological order (oldest first).
			if (completion)
				completion([[collected reverseObjectEnumerator] allObjects]);
			return;
		}

		int64_t oldest = [[msgs lastObject][@"id"] longLongValue];
		if ((NSInteger)collected.count >= limit || oldest == 0){
			if (completion)
				completion([[collected reverseObjectEnumerator] allObjects]);
			return;
		}

		[self fetchHistoryChunkForChat:chatId
						 fromMessageId:oldest
								offset:0
								 limit:limit - collected.count
							 collected:collected
							completion:completion];
	}];
}

- (void)pinnedMessagesForChat:(int64_t)chatId thread:(int64_t)threadId
				   completion:(void (^)(NSArray *messages))completion {
	[[TGClient shared] request:@{
		@"@type"           : @"searchChatMessages",
		@"chat_id"         : @(chatId),
		@"topic_id"        : TGMessageTopicForThread([TGClient shared], chatId, threadId),
		@"query"           : @"",
		@"from_message_id" : @0,
		@"offset"          : @0,
		@"limit"           : @100,
		@"filter"          : @{@"@type" : @"searchMessagesFilterPinned"},
	} completion:^(NSDictionary *result){
		NSMutableArray *out = [NSMutableArray array];
		NSArray *raw = [result[@"messages"] isKindOfClass:NSArray.class] ? result[@"messages"] : nil;
		for (NSDictionary *m in raw) {
			NSDictionary *flat = TGFlattenMessage(m);
			if (flat)
				[out addObject:flat];
		}
		if (completion)
			completion(out);
	}];
}

- (void)queryInlineBot:(NSString *)botUsername
                 query:(NSString *)query
                inChat:(int64_t)chatId
            completion:(void (^)(NSArray *results, int64_t queryId))completion {
	[self queryInlineBot:botUsername query:query inChat:chatId offset:@""
	      fullCompletion:^(NSArray *results, int64_t queryId, NSDictionary *button, NSString *nextOffset, int64_t botUserId){
		if (completion)
			completion(results, queryId);
	}];
}

- (void)queryInlineBot:(NSString *)botUsername
                 query:(NSString *)query
                inChat:(int64_t)chatId
                offset:(NSString *)offset
        fullCompletion:(void (^)(NSArray *results, int64_t queryId, NSDictionary *button, NSString *nextOffset, int64_t botUserId))completion {
	void (^fail)(void) = ^{ if (completion) completion(@[], 0, nil, @"", 0); };
	if (!botUsername.length || !chatId) {
		fail();
		return;
	}
	NSString *cleanUsername = [botUsername hasPrefix:@"@"] ? [botUsername substringFromIndex:1] : botUsername;
	static NSMutableDictionary *sBotUserIdCache = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		sBotUserIdCache = [NSMutableDictionary dictionary];
	});

	void (^performQuery)(NSNumber *) = ^(NSNumber *botUserId){
		[[TGClient shared] request:@{
			@"@type"       : @"getInlineQueryResults",
			@"bot_user_id" : botUserId,
			@"chat_id"     : @(chatId),
			@"query"       : query ?: @"",
			@"offset"      : offset ?: @"",
		} completion:^(NSDictionary *result){
			NSArray *items = [result[@"results"] isKindOfClass:NSArray.class] ? result[@"results"] : @[];
			int64_t queryId = [result[@"inline_query_id"] longLongValue];
			NSDictionary *button = [result[@"button"] isKindOfClass:NSDictionary.class] ? result[@"button"] : nil;
			NSString *nextOffset = [result[@"next_offset"] isKindOfClass:NSString.class] ? result[@"next_offset"] : @"";
			if (completion)
				completion(items, queryId, button, nextOffset, [botUserId longLongValue]);
		}];
	};

	NSNumber *cachedId = sBotUserIdCache[cleanUsername.lowercaseString];
	if (cachedId) {
		performQuery(cachedId);
		return;
	}

	[[TGClient shared] request:@{@"@type" : @"searchPublicChat", @"username" : cleanUsername}
	                completion:^(NSDictionary *bot){
		NSNumber *botUserId = bot[@"type"][@"user_id"];
		if (![botUserId isKindOfClass:NSNumber.class]) {
			fail();
			return;
		}
		sBotUserIdCache[cleanUsername.lowercaseString] = botUserId;
		performQuery(botUserId);
	}];
}

NSDictionary *TGInlineBotEntryFromUser(NSDictionary *user) {
	if (![user isKindOfClass:NSDictionary.class])
		return nil;
	NSArray *active = [user[@"usernames"][@"active_usernames"] isKindOfClass:NSArray.class]
			? user[@"usernames"][@"active_usernames"] : nil;
	NSString *username = active.count ? active[0]
			: ([user[@"username"] isKindOfClass:NSString.class] ? user[@"username"] : nil);
	if (!username.length)
		return nil;
	NSString *first = [user[@"first_name"] isKindOfClass:NSString.class] ? user[@"first_name"] : @"";
	NSString *last = [user[@"last_name"] isKindOfClass:NSString.class] ? user[@"last_name"] : @"";
	NSString *name = [[NSString stringWithFormat:@"%@ %@", first, last]
			stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
	if (!name.length)
		name = username;
	NSNumber *photoId = user[@"profile_photo"][@"small"][@"id"];
	NSDictionary *type = [user[@"type"] isKindOfClass:NSDictionary.class] ? user[@"type"] : nil;
	NSString *placeholder = [type[@"inline_query_placeholder"] isKindOfClass:NSString.class]
			? type[@"inline_query_placeholder"] : @"";
	NSMutableDictionary *entry = [NSMutableDictionary dictionaryWithDictionary:@{
		@"id"                : user[@"id"] ?: @0,
		@"username"          : username,
		@"name"              : name,
		@"inlinePlaceholder" : placeholder,
		@"isInline"          : @([type[@"is_inline"] boolValue]),
		@"needLocation"      : @([type[@"need_location"] boolValue]),
	}];
	if ([photoId isKindOfClass:NSNumber.class] && [photoId integerValue] > 0)
		entry[@"photoFileId"] = photoId;
	return entry;
}

- (void)recentInlineBots:(void (^)(NSArray *bots))completion {
	[[TGClient shared] request:@{@"@type" : @"getRecentInlineBots"} completion:^(NSDictionary *result){
		NSMutableArray *out = [NSMutableArray array];
		NSArray *users = [result[@"users"] isKindOfClass:NSArray.class] ? result[@"users"] : nil;
		for (NSDictionary *user in users) {
			NSDictionary *entry = TGInlineBotEntryFromUser(user);
			if (entry)
				[out addObject:entry];
		}
		if (completion)
			completion(out);
	}];
}

- (void)openBot:(int64_t)botUserId
 startParameter:(NSString *)parameter
     completion:(void (^)(int64_t chatId))completion {
	if (!botUserId) {
		if (completion) completion(0);
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"createPrivateChat", @"user_id" : @(botUserId), @"force" : @YES}
	                completion:^(NSDictionary *chat){
		int64_t chatId = [chat[@"id"] longLongValue];
		if (chatId && parameter.length) {
			[[TGClient shared] send:@{
				@"@type"       : @"sendBotStartMessage",
				@"bot_user_id" : @(botUserId),
				@"chat_id"     : @(chatId),
				@"parameter"   : parameter,
			}];
		}
		if (completion)
			completion(chatId);
	}];
}

- (void)botCommandsForChat:(int64_t)chatId completion:(void (^)(NSArray *commands))completion {
	TGClient *client = [TGClient shared];
	void (^finish)(NSArray *) = ^(NSArray *sets){
		if (completion)
			completion(TGBotCommandRows(sets));
	};
	[client chatRecordForChat:chatId completion:^(NSDictionary *chat){
		NSDictionary *type = chat[@"type"];
		NSString *kind = type[@"@type"];
		if ([kind isEqualToString:@"chatTypePrivate"]){
			[client request:@{@"@type" : @"getUserFullInfo", @"user_id" : type[@"user_id"] ?: @0}
				 completion:^(NSDictionary *full){
				NSDictionary *bot = [full[@"bot_info"] isKindOfClass:NSDictionary.class] ? full[@"bot_info"] : nil;
				finish(bot ? @[@{@"bot_user_id" : type[@"user_id"] ?: @0,
								 @"commands" : bot[@"commands"] ?: @[]}] : @[]);
			}];
		} else if ([kind isEqualToString:@"chatTypeBasicGroup"]){
			[client request:@{@"@type" : @"getBasicGroupFullInfo",
							  @"basic_group_id" : type[@"basic_group_id"] ?: @0}
				 completion:^(NSDictionary *full){ finish(full[@"bot_commands"]); }];
		} else if ([kind isEqualToString:@"chatTypeSupergroup"] && ![type[@"is_channel"] boolValue]){
			[client request:@{@"@type" : @"getSupergroupFullInfo",
							  @"supergroup_id" : type[@"supergroup_id"] ?: @0}
				 completion:^(NSDictionary *full){ finish(full[@"bot_commands"]); }];
		} else {
			finish(@[]);
		}
	}];
}

- (void)botMenuButtonForChat:(int64_t)chatId completion:(void (^)(NSString *, NSString *))completion {
	// A private chat's id is its user's id.
	if (chatId <= 0) {
		if (completion) completion(nil, nil);
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"getUserFullInfo", @"user_id" : @(chatId)}
				   completion:^(NSDictionary *full){
		NSDictionary *button = [full[@"bot_info"] isKindOfClass:NSDictionary.class]
				? full[@"bot_info"][@"menu_button"] : nil;
		NSString *text = [button isKindOfClass:NSDictionary.class] ? button[@"text"] : nil;
		NSString *url = [button isKindOfClass:NSDictionary.class] ? button[@"url"] : nil;
		BOOL ok = [text isKindOfClass:NSString.class] && text.length && [url isKindOfClass:NSString.class];
		if (completion) completion(ok ? text : nil, ok ? url : nil);
	}];
}

@end
