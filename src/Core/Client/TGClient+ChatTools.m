//
// TGClient+ChatTools.m - Tier 2's chat surface: folders' shared half, invite
// links, per-chat settings, discovery, statistics, event logs and positions.
//
// The shapes here are deliberately flat. Every screen in this family is a list
// of rows, so the flatteners below turn TDLib's nested objects into the two or
// three strings a row can show before the screen ever sees them.
//
#import "TGClientInternal.h"
#import "TGChatStatistics.h"
#import "TGErrorText.h"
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
NSArray *TGChatRowsForIds(TGClient *client, NSArray *ids) {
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

@implementation TGClient (ChatTools)

#pragma mark - folders

/// getChatFolderDefaultIconName is one of the few requests TDLib answers
/// without a round trip. The execute path needs a client; when the host test
/// has none the request path still gives the same answer.
- (void)chatListsForChat:(int64_t)chatId
			  completion:(void (^)(NSArray *lists))completion {
	[self request:@{@"@type" : @"getChatListsToAddChat", @"chat_id" : @(chatId)}
	   completion:^(NSDictionary *result){
		NSArray *lists = [result[@"chat_lists"] isKindOfClass:NSArray.class]
				? result[@"chat_lists"] : @[];
		if (completion)
			completion(lists);
	}];
}

#pragma mark - invite links

#pragma mark - join requests and bot seams

- (void)processAllJoinRequests:(int64_t)chatId
						  link:(NSString *)link
					   approve:(BOOL)approve
					completion:(void (^)(BOOL ok))completion {
	[self request:@{@"@type" : @"processChatJoinRequests",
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
	[self send:@{@"@type" : @"deleteChatReplyMarkup",
				 @"chat_id" : @(chatId), @"message_id" : @(messageId)}];
}

- (void)dismissReplyMarkupInChat:(int64_t)chatId {
	int64_t messageId = [self.chatsById[@(chatId)][@"replyMarkupMessageId"]
			longLongValue];
	[self deleteReplyMarkupInChat:chatId messageId:messageId];
}

#pragma mark - recently found

- (void)searchRecentlyFoundChats:(NSString *)query
					  completion:(void (^)(NSArray *chats))completion {
	[self request:@{
		@"@type" : @"searchRecentlyFoundChats",
		@"query" : query ?: @"",
		@"type_filter" : [NSNull null],
		@"limit" : @(50),
	} completion:^(NSDictionary *result){
		if (completion)
			completion(TGChatRowsForIds(self, result[@"chat_ids"]));
	}];
}

#pragma mark - discovery

- (void)recommendedChatsWithCompletion:(void (^)(NSArray *chats))completion {
	[self request:@{@"@type" : @"getRecommendedChats"}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(TGChatRowsForIds(self, result[@"chat_ids"]));
	}];
}

- (void)suitableDiscussionChatsWithCompletion:(void (^)(NSArray *chats))completion {
	[self request:@{@"@type" : @"getSuitableDiscussionChats"}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(TGChatRowsForIds(self, result[@"chat_ids"]));
	}];
}

#pragma mark - public chats and usernames

#pragma mark - account-level chat preferences

#pragma mark - the chat itself

- (void)chatRecordForChat:(int64_t)chatId
			   completion:(void (^)(NSDictionary *chat))completion {
	[self request:@{@"@type" : @"getChat", @"chat_id" : @(chatId)}
	   completion:^(NSDictionary *chat){
		if (completion)
			completion([chat[@"@type"] isEqualToString:@"chat"] ? chat : nil);
	}];
}

- (void)groupFullInfoForChat:(int64_t)chatId
				  completion:(void (^)(NSDictionary *info))completion {
	[self request:@{@"@type" : @"getChat", @"chat_id" : @(chatId)}
	   completion:^(NSDictionary *chat){
		NSNumber *supergroupId = chat[@"type"][@"supergroup_id"];
		if (!supergroupId){
			if (completion) completion(nil);
			return;
		}
		[self request:@{@"@type" : @"getSupergroupFullInfo",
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
	[self request:@{@"@type" : @"addChatToList", @"chat_id" : @(chatId),
					@"chat_list" : list}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)ownerAfterLeavingChat:(int64_t)chatId
				   completion:(void (^)(NSDictionary *user))completion {
	[self request:@{@"@type" : @"getChatOwnerAfterLeaving", @"chat_id" : @(chatId)}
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
			name = [self nameForUserId:userId.longLongValue] ?: @"Unknown";
		if (completion)
			completion(@{@"id" : userId, @"name" : name});
	}];
}

- (void)chatStatisticsForChat:(int64_t)chatId
				   completion:(void (^)(NSArray *rows, NSString *kind))completion {
	[self request:@{@"@type" : @"getChatStatistics", @"chat_id" : @(chatId),
					@"is_dark" : @NO}
	   completion:^(NSDictionary *result){
		NSMutableArray *rows = [NSMutableArray array];
		NSString *kind = result[@"@type"] ?: @"";
		if ([kind isEqualToString:@"error"]){
			if (completion)
				completion(@[], @"");
			return;
		}
		// The overview and the lists come from the model; a recent post is
		// named by its text, fetched in one getMessages first.
		NSArray *postIds = TGChatStatisticsPostIds(result);
		__weak typeof(self) weakSelf = self;
		void (^finish)(NSDictionary *) = ^(NSDictionary *texts){
			TGClient *me = weakSelf;
			[rows addObjectsFromArray:TGChatStatisticsRows(result, ^NSString *(int64_t userId){
				return [me nameForUserId:userId];
			}, ^NSString *(int64_t messageId){
				return texts[@(messageId)];
			})];
			[me appendStatisticsGraphs:result kind:kind to:rows];
			if (completion)
				completion(rows, kind);
		};
		if (!postIds.count) {
			finish(@{});
			return;
		}
		[self request:@{@"@type" : @"getMessages", @"chat_id" : @(chatId), @"message_ids" : postIds}
		   completion:^(NSDictionary *answer){
			NSMutableDictionary *texts = [NSMutableDictionary dictionary];
			for (NSDictionary *message in [answer[@"messages"] isKindOfClass:NSArray.class] ? answer[@"messages"] : @[]) {
				if (![message isKindOfClass:NSDictionary.class] || !message[@"id"])
					continue;
				NSDictionary *content = message[@"content"];
				NSString *text = content[@"text"][@"text"] ?: content[@"caption"][@"text"];
				if ([text isKindOfClass:NSString.class] && text.length)
					texts[message[@"id"]] = [[text componentsSeparatedByString:@"\n"] firstObject];
			}
			finish(texts);
		}];
	}];
}

- (void)appendStatisticsGraphs:(NSDictionary *)result kind:(NSString *)kind to:(NSMutableArray *)rows {
	{
		// The graphs follow in official's order (ChannelStatsController,
		// GroupStatsController), each under its section title; a row
		// carrying "graph" is drawn, not listed.
		NSArray *graphs = [kind isEqualToString:@"chatStatisticsChannel"] ? @[
			@[@"member_count_graph", @"GROWTH"], @[@"join_graph", @"FOLLOWERS"],
			@[@"mute_graph", @"NOTIFICATIONS"], @[@"view_count_by_hour_graph", @"VIEWS BY HOURS"],
			@[@"view_count_by_source_graph", @"VIEWS BY SOURCE"],
			@[@"join_by_source_graph", @"FOLLOWERS BY SOURCE"], @[@"language_graph", @"LANGUAGES"],
			@[@"message_interaction_graph", @"INTERACTIONS"],
			@[@"instant_view_interaction_graph", @"INSTANT VIEW INTERACTIONS"],
			@[@"message_reaction_graph", @"REACTIONS BY EMOTION"],
			@[@"story_interaction_graph", @"STORIES INTERACTIONS"],
			@[@"story_reaction_graph", @"STORIES REACTIONS BY EMOTION"],
		] : @[
			@[@"member_count_graph", @"GROWTH"], @[@"join_graph", @"GROUP MEMBERS"],
			@[@"join_by_source_graph", @"NEW MEMBERS BY SOURCE"],
			@[@"language_graph", @"MEMBERS' PRIMARY LANGUAGE"],
			@[@"message_content_graph", @"MESSAGES"], @[@"action_graph", @"ACTIONS"],
			@[@"day_graph", @"TOP HOURS"], @[@"week_graph", @"TOP DAYS OF WEEK"],
		];
		for (NSArray *pair in graphs){
			NSDictionary *graph = result[pair[0]];
			if ([graph isKindOfClass:NSDictionary.class])
				[rows addObject:@{@"title" : pair[1], @"graph" : graph}];
		}
	}
}

- (void)reportChatPhotoInChat:(int64_t)chatId
					   reason:(NSString *)reason
					   detail:(NSString *)detail
				   completion:(void (^)(BOOL ok))completion {
	__weak typeof(self) weakSelf = self;
	[self request:@{@"@type" : @"getChat", @"chat_id" : @(chatId)}
	   completion:^(NSDictionary *chat){
		TGClient *me = weakSelf;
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
				: ([reason isEqualToString:@"drugs"] ? @"reportReasonIllegalDrugs"
				: ([reason isEqualToString:@"personal"] ? @"reportReasonPersonalDetails"
				: ([reason isEqualToString:@"custom"] ? @"reportReasonCustom"
				: @"reportReasonSpam"))))))));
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
	[self request:@{@"@type" : @"getDefaultChatPhotoCustomEmojiStickers"}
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
	[self request:@{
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
	int64_t emojiId = [self.chatsById[@(chatId)][@"backgroundCustomEmojiId"] longLongValue];
	[self send:@{@"@type" : @"setChatAccentColor", @"chat_id" : @(chatId),
				 @"accent_color_id" : @(colourId),
				 @"background_custom_emoji_id" : @(emojiId)}];
}

- (void)setChatProfileAccentColour:(int64_t)chatId colourId:(NSInteger)colourId {
	int64_t emojiId = [self.chatsById[@(chatId)][@"profileBackgroundCustomEmojiId"] longLongValue];
	[self send:@{@"@type" : @"setChatProfileAccentColor", @"chat_id" : @(chatId),
				 @"profile_accent_color_id" : @(colourId),
				 @"profile_background_custom_emoji_id" : @(emojiId)}];
}

- (void)setChatTheme:(int64_t)chatId name:(NSString *)name
		  completion:(void (^)(BOOL ok))completion {
	[self request:@{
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
	(void)colour;
	[self setChatBackground:chatId wallpaper:(imagePath.length ? @{@"path" : imagePath} : @{})
				onlyForSelf:onlyForSelf completion:^(BOOL ok, NSString *error){
		if (completion) completion(ok);
	}];
}

- (void)setChatBackground:(int64_t)chatId
				wallpaper:(NSDictionary *)wallpaper
			  onlyForSelf:(BOOL)onlyForSelf
			   completion:(void (^)(BOOL ok, NSString *error))completion {
	NSString *path = [wallpaper[@"path"] isKindOfClass:NSString.class] ? wallpaper[@"path"] : nil;
	int64_t backgroundId = [wallpaper[@"backgroundId"] longLongValue];
	if (!path.length && !backgroundId){
		if (completion) completion(NO, @"No background to set.");
		return;
	}
	NSDictionary *input = path.length
			? @{@"@type" : @"inputBackgroundLocal",
				@"background" : @{@"@type" : @"inputFileLocal", @"path" : path}}
			: @{@"@type" : @"inputBackgroundRemote", @"background_id" : @(backgroundId)};
	[self request:@{
		@"@type" : @"setChatBackground",
		@"chat_id" : @(chatId),
		@"background" : input,
		@"type" : TGBackgroundTypeWithEffects(wallpaper[@"type"], [wallpaper[@"blurred"] boolValue],
				[wallpaper[@"moving"] boolValue]),
		@"dark_theme_dimming" : @(MAX(0, MIN(100, [wallpaper[@"dimming"] integerValue]))),
		// False sets it for both sides of a private chat; a boosted group
		// applies its background to everyone.
		@"only_for_self" : @(onlyForSelf),
	} completion:^(NSDictionary *result){
		BOOL ok = ![result[@"@type"] isEqualToString:@"error"];
		if (completion) completion(ok, ok ? nil : TGErrorTextFromTDError(result));
	}];
}

- (void)deleteChatBackground:(int64_t)chatId restorePrevious:(BOOL)restore {
	[self send:@{@"@type" : @"deleteChatBackground", @"chat_id" : @(chatId),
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
	[self request:@{@"@type" : @"setChatAvailableReactions",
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
	[self request:@{@"@type" : @"setChatSlowModeDelay", @"chat_id" : @(chatId),
					@"slow_mode_delay" : @(seconds)}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)toggleTranslatableForChat:(int64_t)chatId on:(BOOL)on {
	[self send:@{@"@type" : @"toggleChatIsTranslatable", @"chat_id" : @(chatId),
				 @"is_translatable" : @(on)}];
}

- (void)toggleProtectedContentForChat:(int64_t)chatId
								   on:(BOOL)on
						   completion:(void (^)(BOOL ok))completion {
	[self request:@{@"@type" : @"toggleChatHasProtectedContent",
					@"chat_id" : @(chatId),
					@"has_protected_content" : @(on)}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)toggleDefaultSilentForChat:(int64_t)chatId on:(BOOL)on {
	[self send:@{@"@type" : @"toggleChatDefaultDisableNotification",
				 @"chat_id" : @(chatId),
				 @"default_disable_notification" : @(on)}];
}

- (void)setClientNote:(NSString *)note forChat:(int64_t)chatId
		   completion:(void (^)(BOOL ok))completion {
	[self request:@{@"@type" : @"setChatClientData", @"chat_id" : @(chatId),
					@"client_data" : note ?: @""}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(![result[@"@type"] isEqualToString:@"error"]);
	}];
}

- (void)setDiscussionGroup:(int64_t)discussionChatId
				   forChat:(int64_t)chatId
				completion:(void (^)(BOOL ok))completion {
	[self request:@{@"@type" : @"setChatDiscussionGroup",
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
	[self request:@{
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

#pragma mark - positions

- (void)sparsePositionsInChat:(int64_t)chatId
					   filter:(NSString *)filter
				   fromMessage:(int64_t)messageId
					completion:(void (^)(NSInteger total, NSArray *positions))completion {
	[self request:@{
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

#pragma mark - sessions

#pragma mark - compatibility resolvers

@end
