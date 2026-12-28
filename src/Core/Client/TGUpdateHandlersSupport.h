//
// TGUpdateHandlersSupport.h - pure helpers shared by the update families.
//
#import <Foundation/Foundation.h>

static inline NSString *TGUPlainTitle(id value){
	while ([value isKindOfClass:NSDictionary.class])
		value = value[@"text"];
	return [value isKindOfClass:NSString.class] ? value : nil;
}

static inline NSString *TGUFolderTitle(NSDictionary *f){
	NSString *answer = TGUPlainTitle(f[@"title"]) ?: TGUPlainTitle(f[@"name"]);
	return answer.length ? answer : @"";
}

static inline NSString *TGUFirstActiveUsername(NSDictionary *user){
	id usernames = user[@"usernames"];
	if (![usernames isKindOfClass:NSDictionary.class])
		return nil;
	id names = usernames[@"active_usernames"];
	return [names isKindOfClass:NSArray.class] ? [names firstObject] : nil;
}

/// The ring round a chat-list avatar from active_story_state: 0 none, 1 seen
/// (grey), 2 unseen or live (accent), as official ChatListItem draws it.
static inline NSInteger TGUStoryRing(id state){
	if (![state isKindOfClass:NSDictionary.class])
		return 0;
	NSString *type = state[@"@type"];
	if ([type isEqualToString:@"activeStoryStateRead"])
		return 1;
	if ([type isEqualToString:@"activeStoryStateUnread"] || [type isEqualToString:@"activeStoryStateLive"])
		return 2;
	return 0;
}

/// client.me, from getMe's answer or our own updateUser.
static inline NSDictionary *TGUOwnRecord(NSDictionary *user){
	return @{
		@"id"         : user[@"id"] ?: @(0),
		@"first_name" : user[@"first_name"] ?: @"",
		@"last_name"  : user[@"last_name"] ?: @"",
		@"username"   : TGUFirstActiveUsername(user) ?: (user[@"username"] ?: @""),
		@"phone"      : user[@"phone_number"] ?: @"",
		@"is_premium" : user[@"is_premium"] ?: @NO,
	};
}

/// Whether an updateUser changes what screens draw for that person: the name,
/// the @name, the picture, the colours or Premium. Presence and the rest come
/// as their own updates, so screens are not rebuilt for every record TDLib
/// resends.
static inline BOOL TGUUserLooksChanged(NSDictionary *was, NSDictionary *now){
	if (!was)
		return YES;
	for (NSString *key in @[@"first_name", @"last_name", @"accent_color_id",
			@"profile_accent_color_id", @"background_custom_emoji_id",
			@"profile_background_custom_emoji_id", @"emoji_status", @"is_premium"]){
		id a = was[key], b = now[key];
		if (a != b && ![a isEqual:b])
			return YES;
	}
	id photoWas = was[@"profile_photo"][@"id"], photoNow = now[@"profile_photo"][@"id"];
	if (photoWas != photoNow && ![photoWas isEqual:photoNow])
		return YES;
	id namesWas = was[@"usernames"], namesNow = now[@"usernames"];
	return namesWas != namesNow && ![namesWas isEqual:namesNow];
}

static inline NSArray *TGUEffectIdList(id value){
	if (![value isKindOfClass:NSArray.class])
		return @[];
	NSMutableArray *ids = [NSMutableArray array];
	for (id raw in value){
		if (![raw isKindOfClass:NSNumber.class] && ![raw isKindOfClass:NSString.class])
			continue;
		[ids addObject:@([raw longLongValue])];
	}
	return ids;
}
