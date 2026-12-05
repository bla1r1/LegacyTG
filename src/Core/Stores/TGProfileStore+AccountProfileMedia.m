#import "TGProfileStore.h"
#import "TGClient.h"
#import "TGClientInternal.h"
#import "TGStatusText.h"
#import "TGGiftFlatten.h"
#import "TGProfilePhotos.h"
#import "TGClient+AccountProfileMedia.h"
#import "TGClient+AccountSupport.h"

NSString *const TGProfilePhotosChangedNotification = @"TGProfilePhotosChangedNotification";

@implementation TGProfileStore (AccountProfileMedia)

#pragma mark - profile photos, link, groups in common

/// A profile photo taken off the account by the id the chatPhoto carried.
- (void)deleteProfilePhoto:(int64_t)photoId
				completion:(void (^)(BOOL))completion {
	if (!photoId){
		if (completion) completion(NO);
		return;
	}
	[[TGClient shared] request:@{
		@"@type"            : @"deleteProfilePhoto",
		@"profile_photo_id" : @(photoId),
	} completion:^(NSDictionary *result){
		BOOL ok = ![result[@"@type"] isEqualToString:@"error"];
		if (ok)
			[[NSNotificationCenter defaultCenter]
					postNotificationName:TGProfilePhotosChangedNotification object:nil];
		if (completion)
			completion(ok);
	}];
}

- (void)setMainProfilePhoto:(int64_t)photoId completion:(void (^)(BOOL))completion {
	[[TGClient shared] request:@{
		@"@type" : @"setProfilePhoto",
		@"photo" : @{@"@type" : @"inputChatPhotoPrevious", @"chat_photo_id" : @(photoId)},
		@"is_public" : @NO,
	} completion:^(NSDictionary *result){
		BOOL ok = ![result[@"@type"] isEqualToString:@"error"];
		if (ok)
			[[NSNotificationCenter defaultCenter]
					postNotificationName:TGProfilePhotosChangedNotification object:nil];
		if (completion)
			completion(ok);
	}];
}

- (void)photosOfUser:(int64_t)userId chat:(int64_t)chatId
		  completion:(void (^)(NSArray *))completion {
	if (!completion)
		return;
	NSDictionary *list = nil, *full = nil;
	if (userId > 0){
		list = @{@"@type" : @"getUserProfilePhotos", @"user_id" : @(userId),
				 @"offset" : @0, @"limit" : @50};
		full = @{@"@type" : @"getUserFullInfo", @"user_id" : @(userId)};
	} else if (chatId < 0){
		list = @{@"@type" : @"searchChatMessages", @"chat_id" : @(chatId), @"query" : @"",
				 @"from_message_id" : @0, @"offset" : @0, @"limit" : @50,
				 @"filter" : @{@"@type" : @"searchMessagesFilterChatPhoto"}};
		static const int64_t kSupergroupBase = -1000000000000LL;
		full = chatId < kSupergroupBase
				? @{@"@type" : @"getSupergroupFullInfo", @"supergroup_id" : @(kSupergroupBase - chatId)}
				: @{@"@type" : @"getBasicGroupFullInfo", @"basic_group_id" : @(-chatId)};
	} else {
		completion(nil);
		return;
	}
	[[TGClient shared] request:list completion:^(NSDictionary *found){
		BOOL listFailed = [found[@"@type"] isEqualToString:@"error"];
		NSArray *history = userId > 0 ? found[@"photos"]
				: TGProfilePhotosInMessages(found[@"messages"]);
		[[TGClient shared] request:full completion:^(NSDictionary *info){
			NSArray *photos = TGProfilePhotoHistory(info, history);
			// A refusal with nothing to show is not "no photos".
			completion(listFailed && !photos.count ? nil : photos);
		}];
	}];
}

/// The signed-in account's own t.me link - Telegram gives it only for the
/// current user, so there is no asking for someone else's.
- (void)myUserLink:(void (^)(NSString *))completion {
	[[TGClient shared] request:@{
		@"@type"                 : @"getUserLink",
		@"remove_messages_fee"   : @NO,
		@"return_permanent_link" : @YES,
		@"revoke_previous_links" : @NO,
	} completion:^(NSDictionary *result){
		if (completion) completion(result[@"url"] ?: @"");
	}];
}

/// The chats two accounts are in together, named off the answer itself, so
/// a tap opens it like any chat the list holds.
- (void)groupsInCommonWithUser:(int64_t)userId
					completion:(void (^)(NSArray *))completion {
	[[TGClient shared] request:@{
		@"@type"          : @"getGroupsInCommon",
		@"user_id"        : @(userId),
		@"offset_chat_id" : @(0),
		@"limit"          : @(50),
	} completion:^(NSDictionary *result){
		NSMutableArray *out = [NSMutableArray array];
		for (NSDictionary *chat in result[@"chats"]){
			NSString *title = chat[@"title"] ?: @"";
			if (!title.length)
				continue;
			[out addObject:@{@"chatId" : chat[@"id"] ?: @0,
							  @"title" : title}];
		}
		if (completion) completion(out);
	}];
}


@end
