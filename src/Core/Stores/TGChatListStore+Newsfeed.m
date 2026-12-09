//
// TGChatListStore+Newsfeed.m - TDLib 1.8.72 channel newsfeed requests.
//
#import "TGChatListStore.h"
#import "TGClient.h"

static BOOL TGNewsfeedOK(NSDictionary *result) {
	return [result isKindOfClass:NSDictionary.class] &&
			![result[@"@type"] isEqualToString:@"error"];
}

static NSString *TGNewsfeedError(NSDictionary *result) {
	NSString *msg = result[@"message"];
	return ([msg isKindOfClass:NSString.class] && msg.length) ? msg : @"An error occurred.";
}

@implementation TGChatListStore (Newsfeed)

- (void)newsfeedForFolder:(int32_t)folderId
             fromPosition:(NSDictionary *)position
         fromReadPosition:(BOOL)fromRead
                   offset:(int32_t)offset
                    limit:(int32_t)limit
               completion:(void (^)(NSArray *, NSString *))completion {
	NSMutableDictionary *req = [@{
		@"@type"              : @"getNewsfeed",
		@"chat_folder_id"     : @(folderId),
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

- (void)readNewsfeedForFolder:(int32_t)folderId
                     position:(NSDictionary *)position
                   completion:(void (^)(BOOL, NSString *))completion {
	NSMutableDictionary *req = [@{
		@"@type"          : @"readNewsfeed",
		@"chat_folder_id" : @(folderId),
	} mutableCopy];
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
		NSArray *msgs = [result[@"messages"] isKindOfClass:NSArray.class] ? result[@"messages"] : @[];
		if (completion) completion(msgs, nil);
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
		NSArray *msgs = [result[@"messages"] isKindOfClass:NSArray.class] ? result[@"messages"] : @[];
		if (completion) completion(msgs, nil);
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

- (void)newsfeedSponsoredMessagesForRecommendations:(BOOL)forRecommendations
                                         completion:(void (^)(NSArray *, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"               : @"getNewsfeedSponsoredMessages",
		@"for_recommendations" : @(forRecommendations),
	} completion:^(NSDictionary *result){
		if (!TGNewsfeedOK(result)){
			if (completion) completion(nil, TGNewsfeedError(result));
			return;
		}
		NSArray *msgs = [result[@"messages"] isKindOfClass:NSArray.class] ? result[@"messages"] : @[];
		if (completion) completion(msgs, nil);
	}];
}

- (void)viewNewsfeedSponsoredMessage:(int64_t)messageId
                          completion:(void (^)(BOOL))completion {
	[[TGClient shared] request:@{
		@"@type"      : @"viewNewsfeedSponsoredMessage",
		@"message_id" : @(messageId),
	} completion:^(NSDictionary *result){
		if (completion) completion(TGNewsfeedOK(result));
	}];
}

- (void)clickNewsfeedSponsoredMessage:(int64_t)messageId
                         isMediaClick:(BOOL)isMediaClick
                       fromFullscreen:(BOOL)fromFullscreen
                           completion:(void (^)(BOOL))completion {
	[[TGClient shared] request:@{
		@"@type"           : @"clickNewsfeedSponsoredMessage",
		@"message_id"      : @(messageId),
		@"is_media_click"  : @(isMediaClick),
		@"from_fullscreen" : @(fromFullscreen),
	} completion:^(NSDictionary *result){
		if (completion) completion(TGNewsfeedOK(result));
	}];
}

- (void)reportNewsfeedSponsoredMessage:(int64_t)messageId
                              optionId:(NSString *)optionIdBase64
                            completion:(void (^)(NSDictionary *, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"      : @"reportNewsfeedSponsoredMessage",
		@"message_id" : @(messageId),
		@"option_id"  : (optionIdBase64 ?: @""),
	} completion:^(NSDictionary *result){
		if (!TGNewsfeedOK(result)){
			if (completion) completion(nil, TGNewsfeedError(result));
			return;
		}
		if (completion) completion(result, nil);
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

@end
