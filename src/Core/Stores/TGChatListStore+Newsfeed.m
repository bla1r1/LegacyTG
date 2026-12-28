//
// TGChatListStore+Newsfeed.m - TDLib 1.8.73 channel newsfeed requests.
//
#import "TGChatListStore.h"
#import "TGClient.h"
#import "TGClientInternal.h"
#import "TGClientNotifications.h"
#import "TGNewsfeed.h"

static BOOL TGNewsfeedOK(NSDictionary *result) {
	return [result isKindOfClass:NSDictionary.class] &&
			![result[@"@type"] isEqualToString:@"error"];
}

static NSString *TGNewsfeedError(NSDictionary *result) {
	NSString *msg = result[@"message"];
	return ([msg isKindOfClass:NSString.class] && msg.length) ? msg : @"An error occurred.";
}

@implementation TGChatListStore (Newsfeed)

- (void)newsfeedFromPosition:(NSDictionary *)position
            fromReadPosition:(BOOL)fromRead
                      offset:(int32_t)offset
                       limit:(int32_t)limit
                  completion:(void (^)(NSArray *, NSString *))completion {
	NSMutableDictionary *req = [@{
		@"@type"              : @"getNewsfeed",
		@"from_read_position" : @(fromRead),
		@"offset"             : @(offset),
		@"limit"              : @(MAX((int32_t)1, MIN(limit, (int32_t)100))),
	} mutableCopy];
	if ([position isKindOfClass:NSDictionary.class])
		req[@"from_position"] = position;
	[[TGClient shared] request:req completion:^(NSDictionary *result){
		if (!TGNewsfeedOK(result)){
			if (completion) completion(nil, TGNewsfeedError(result));
			return;
		}
		NSArray *msgs = [result[@"messages"] isKindOfClass:NSArray.class] ? result[@"messages"] : @[];
		if (completion) completion(msgs, nil);
	}];
}

- (void)readNewsfeedAtPosition:(NSDictionary *)position
                    completion:(void (^)(BOOL, NSString *))completion {
	NSMutableDictionary *req = [@{@"@type" : @"readNewsfeed"} mutableCopy];
	if ([position isKindOfClass:NSDictionary.class])
		req[@"position"] = position;
	[[TGClient shared] request:req completion:^(NSDictionary *result){
		BOOL ok = TGNewsfeedOK(result);
		if (completion) completion(ok, ok ? nil : TGNewsfeedError(result));
	}];
}

- (void)recommendedNewsfeedWithLimit:(int32_t)limit
                             refresh:(BOOL)refresh
                          completion:(void (^)(NSArray *, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"   : @"getRecommendedNewsfeed",
		@"limit"   : @(MAX((int32_t)1, MIN(limit, (int32_t)100))),
		@"refresh" : @(refresh),
	} completion:^(NSDictionary *result){
		if (!TGNewsfeedOK(result)){
			if (completion) completion(nil, TGNewsfeedError(result));
			return;
		}
		if (completion) completion(TGNewsfeedRecommendedMessages(result), nil);
	}];
}

- (void)searchRecommendedNewsfeed:(NSString *)query
                            limit:(int32_t)limit
                       completion:(void (^)(NSArray *, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type" : @"searchRecommendedNewsfeed",
		@"query" : (query ?: @""),
		@"limit" : @(MAX((int32_t)1, MIN(limit, (int32_t)100))),
	} completion:^(NSDictionary *result){
		if (!TGNewsfeedOK(result)){
			if (completion) completion(nil, TGNewsfeedError(result));
			return;
		}
		if (completion) completion(TGNewsfeedRecommendedMessages(result), nil);
	}];
}

- (void)newsfeedInterestCategoriesWithCompletion:(void (^)(NSArray *, NSArray *, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"getNewsfeedInterestCategories"}
	   completion:^(NSDictionary *result){
		if (!TGNewsfeedOK(result)){
			if (completion) completion(nil, nil, TGNewsfeedError(result));
			return;
		}
		NSArray *cats = [result[@"categories"] isKindOfClass:NSArray.class] ? result[@"categories"] : @[];
		NSArray *sel = [result[@"selected_category_ids"] isKindOfClass:NSArray.class] ? result[@"selected_category_ids"] : @[];
		if (completion) completion(cats, sel, nil);
	}];
}

- (void)setNewsfeedInterestCategoryIds:(NSArray *)categoryIds
                            completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"        : @"setNewsfeedInterestCategories",
		@"category_ids" : (categoryIds ?: @[]),
	} completion:^(NSDictionary *result){
		BOOL ok = TGNewsfeedOK(result);
		if (completion) completion(ok, ok ? nil : TGNewsfeedError(result));
	}];
}

- (void)setNewsfeedMessageInterest:(BOOL)interesting
                            chatId:(int64_t)chatId
                         messageId:(int64_t)messageId
                        completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"          : @"setNewsfeedMessageInterest",
		@"chat_id"        : @(chatId),
		@"message_id"     : @(messageId),
		@"is_interesting" : @(interesting),
	} completion:^(NSDictionary *result){
		BOOL ok = TGNewsfeedOK(result);
		if (completion) completion(ok, ok ? nil : TGNewsfeedError(result));
	}];
}

- (void)sendNewsfeedEvent:(NSString *)actionType
                   chatId:(int64_t)chatId
                messageId:(int64_t)messageId
               durationMs:(int32_t)durationMs
               completion:(void (^)(BOOL))completion {
	NSString *type = ([actionType hasPrefix:@"newsfeedAction"] ? actionType : @"newsfeedActionOpenMessage");
	[[TGClient shared] request:@{
		@"@type"       : @"sendNewsfeedEvent",
		@"chat_id"     : @(chatId),
		@"message_id"  : @(messageId),
		@"action"      : @{@"@type" : type},
		@"duration_ms" : @(MAX((int32_t)0, durationMs)),
	} completion:^(NSDictionary *result){
		if (completion) completion(TGNewsfeedOK(result));
	}];
}

- (void)setChat:(int64_t)chatId hiddenFromChatLists:(BOOL)hidden
     completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"                    : @"toggleChatIsHiddenFromChatLists",
		@"chat_id"                  : @(chatId),
		@"is_hidden_from_chat_lists": @(hidden),
	} completion:^(NSDictionary *result){
		BOOL ok = TGNewsfeedOK(result);
		if (completion) completion(ok, ok ? nil : TGNewsfeedError(result));
	}];
}

#pragma mark - settings

- (NSDictionary *)newsfeedSettings {
	return [TGClient shared].newsfeedSettingsValue;
}

/// Shows `changes` at once and puts the old values back when the server
/// refuses. TDLib's own updateNewsfeedSettings follows a success.
- (void)sendNewsfeedSettings:(NSDictionary *)request
					 changes:(NSDictionary *)changes
				  completion:(void (^)(BOOL, NSString *))completion {
	NSDictionary *before = self.newsfeedSettings ?: @{};
	[self applyNewsfeedSettings:changes over:before pending:YES];
	[[TGClient shared] request:request completion:^(NSDictionary *result){
		BOOL ok = TGNewsfeedOK(result);
		if (!ok){
			// Only the keys of this change: another one may have landed since.
			NSMutableDictionary *old = [NSMutableDictionary dictionary];
			for (NSString *key in changes)
				if (before[key])
					old[key] = before[key];
			[self applyNewsfeedSettings:old over:self.newsfeedSettings ?: @{} pending:NO];
		} else {
			// Said again now that the server has it: a feed asked for before
			// this still came from the old sources.
			[self applyNewsfeedSettings:@{} over:self.newsfeedSettings ?: @{} pending:NO];
		}
		if (completion) completion(ok, ok ? nil : TGNewsfeedError(result));
	}];
}

- (void)applyNewsfeedSettings:(NSDictionary *)changes over:(NSDictionary *)settings
					  pending:(BOOL)pending {
	NSMutableDictionary *now = [settings mutableCopy];
	[now addEntriesFromDictionary:changes];
	[TGClient shared].newsfeedSettingsValue = now;
	[[NSNotificationCenter defaultCenter]
			postNotificationName:TGNewsfeedChangedNotification
						  object:[TGClient shared]
						userInfo:@{@"settings" : now, @"pending" : @(pending)}];
}

- (void)setNewsfeedFolderIds:(NSArray *)folderIds
			 excludeArchived:(BOOL)excludeArchived
				  completion:(void (^)(BOOL, NSString *))completion {
	NSArray *ids = folderIds ?: @[];
	[self sendNewsfeedSettings:@{
		@"@type"                  : @"setNewsfeedSources",
		@"exclude_archived_chats" : @(excludeArchived),
		@"chat_folder_ids"        : ids,
	} changes:@{@"folderIds" : ids, @"excludeArchived" : @(excludeArchived)}
				completion:completion];
}

- (void)setNewsfeedForYouSelected:(BOOL)selected
					   completion:(void (^)(BOOL, NSString *))completion {
	[self sendNewsfeedSettings:@{
		@"@type"       : @"setNewsfeedRecommendedTabSelected",
		@"is_selected" : @(selected),
	} changes:@{@"forYou" : @(selected)} completion:completion];
}

- (void)setNewsfeedExpanded:(BOOL)expanded
				 completion:(void (^)(BOOL, NSString *))completion {
	[self sendNewsfeedSettings:@{
		@"@type"             : @"setNewsfeedExpandedView",
		@"use_expanded_view" : @(expanded),
	} changes:@{@"expanded" : @(expanded)} completion:completion];
}

- (void)setNewsfeedTranslateTo:(NSString *)languageCode
				doNotTranslate:(NSArray *)languageCodes
					completion:(void (^)(BOOL, NSString *))completion {
	NSString *target = languageCode ?: @"";
	NSArray *skip = languageCodes ?: @[];
	[self sendNewsfeedSettings:@{
		@"@type"                           : @"setRecommendedNewsfeedTranslationSettings",
		@"language_code"                   : target,
		@"do_not_translate_language_codes" : skip,
	} changes:@{@"translateTo" : target, @"doNotTranslate" : skip} completion:completion];
}

- (void)newsfeedHiddenChatsFromOffset:(NSString *)offset
						   completion:(void (^)(NSArray *, NSString *, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"  : @"getNewsfeedHiddenChats",
		@"query"  : @"",
		@"offset" : (offset ?: @""),
		@"limit"  : @50,
	} completion:^(NSDictionary *result){
		if (!completion)
			return;
		if (!TGNewsfeedOK(result)){
			completion(nil, nil, TGNewsfeedError(result));
			return;
		}
		NSString *next = [result[@"next_offset"] isKindOfClass:NSString.class]
				? result[@"next_offset"] : @"";
		completion(TGNewsfeedHiddenChatIds(result), next, nil);
	}];
}

- (void)setNewsfeedChat:(int64_t)chatId hidden:(BOOL)hidden
			 completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"     : @"setNewsfeedChatIsHidden",
		@"chat_id"   : @(chatId),
		@"is_hidden" : @(hidden),
	} completion:^(NSDictionary *result){
		BOOL ok = TGNewsfeedOK(result);
		if (completion) completion(ok, ok ? nil : TGNewsfeedError(result));
	}];
}

- (void)translateNewsfeedMessages:(NSArray *)messages
							   to:(NSString *)languageCode
					   completion:(void (^)(NSDictionary *))completion {
	NSMutableArray *ids = [NSMutableArray array];
	for (NSDictionary *message in messages)
		[ids addObject:@{@"@type"      : @"messageFullId",
						 @"chat_id"    : message[@"chat_id"] ?: @0,
						 @"message_id" : message[@"id"] ?: @0}];
	[[TGClient shared] request:@{
		@"@type"            : @"translateNewsfeedMessages",
		@"message_full_ids" : ids,
		@"to_language_code" : (languageCode ?: @""),
	} completion:^(NSDictionary *result){
		if (!completion)
			return;
		// The answer holds one text for each post, in the order asked; an
		// empty one means there was nothing to translate.
		NSMutableDictionary *texts = [NSMutableDictionary dictionary];
		NSArray *answered = [result[@"texts"] isKindOfClass:NSArray.class] ? result[@"texts"] : @[];
		for (NSUInteger i = 0; i < MIN(answered.count, messages.count); i++){
			NSDictionary *formatted = answered[i];
			NSString *text = [formatted isKindOfClass:NSDictionary.class] ? formatted[@"text"] : nil;
			if ([text isKindOfClass:NSString.class] && text.length)
				texts[TGNewsfeedMessageKey(messages[i])] = text;
		}
		completion(texts);
	}];
}

@end
