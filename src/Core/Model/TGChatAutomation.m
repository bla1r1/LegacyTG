#import "TGChatAutomation.h"

static NSDictionary *TGAutomationDict(id value) {
	return [value isKindOfClass:NSDictionary.class] ? value : @{};
}

NSArray *TGAutomationRights(void) {
	return @[
		@{@"title" : @"Manage Messages", @"rows" : @[
			@[@"can_reply", @"Reply to Messages"],
			@[@"can_read_messages", @"Mark Messages as Read"],
			@[@"can_delete_sent_messages", @"Delete Sent Messages"],
			@[@"can_delete_all_messages", @"Delete Received Messages"]]},
		@{@"title" : @"Manage Profile", @"rows" : @[
			@[@"can_edit_name", @"Edit Name"],
			@[@"can_edit_bio", @"Edit Bio"],
			@[@"can_edit_profile_photo", @"Edit Profile Photo"],
			@[@"can_edit_username", @"Edit Username"]]},
		@{@"title" : @"Manage Gifts and Stars", @"rows" : @[
			@[@"can_view_gifts_and_stars", @"View Gifts"],
			@[@"can_sell_gifts", @"Sell Gifts"],
			@[@"can_change_gift_settings", @"Change Gift Settings"],
			@[@"can_transfer_and_upgrade_gifts", @"Transfer and Upgrade Gifts"],
			@[@"can_transfer_stars", @"Transfer Stars"]]},
		@{@"title" : @"Manage Stories", @"rows" : @[
			@[@"can_manage_stories", @"Manage Stories"]]},
	];
}

NSDictionary *TGAutomationDefault(void) {
	NSMutableDictionary *rights = [@{@"@type" : @"businessBotRights"} mutableCopy];
	for (NSDictionary *section in TGAutomationRights())
		for (NSArray *row in section[@"rows"])
			rights[row[0]] = @([row[0] isEqualToString:@"can_reply"]);
	return TGAutomationWithExclude(@{@"@type" : @"businessConnectedBot", @"bot_user_id" : @0,
									 @"rights" : rights}, YES);
}

NSDictionary *TGAutomationChanged(NSDictionary *bot, NSString *part, NSString *key, id value) {
	NSMutableDictionary *out = [TGAutomationDict(bot) mutableCopy];
	NSMutableDictionary *inner = part ? [TGAutomationDict(out[part]) mutableCopy] : out;
	inner[key] = value;
	if (part)
		out[part] = inner;
	return out;
}

NSDictionary *TGAutomationWithExclude(NSDictionary *bot, BOOL exclude) {
	return TGAutomationChanged(bot, nil, @"recipients", @{
		@"@type" : @"businessRecipients", @"chat_ids" : @[], @"excluded_chat_ids" : @[],
		@"select_existing_chats" : @NO, @"select_new_chats" : @NO,
		@"select_contacts" : @NO, @"select_non_contacts" : @NO,
		@"exclude_selected" : @(exclude)});
}

NSInteger TGAutomationRightsOn(NSDictionary *bot, NSArray *rows) {
	NSInteger on = 0;
	for (NSArray *row in rows)
		on += [TGAutomationDict(bot[@"rights"])[row[0]] boolValue] ? 1 : 0;
	return on;
}

NSString *TGAutomationWarning(NSString *right) {
	if ([right isEqualToString:@"can_transfer_and_upgrade_gifts"] || [right isEqualToString:@"can_sell_gifts"])
		return @"The bot **%@** will be able to **manage your gifts**, including giving them away to other users.";
	if ([right isEqualToString:@"can_transfer_stars"])
		return @"The bot **%@** will be able to **transfer your stars**.";
	if ([right isEqualToString:@"can_edit_username"])
		return @"The bot **%@** will be able to **set and remove usernames** for your account, which may result in the loss of your current username.";
	return nil;
}

NSString *TGUsernameFromText(NSString *text) {
	NSString *name = [text ?: @"" stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	for (NSString *prefix in @[@"https://", @"http://", @"www.", @"t.me/", @"telegram.me/", @"@"])
		if (name.length >= prefix.length && [[name substringToIndex:prefix.length] caseInsensitiveCompare:prefix] == NSOrderedSame)
			name = [name substringFromIndex:prefix.length];
	NSRange end = [name rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"/?#"]];
	if (end.length)
		name = [name substringToIndex:end.location];
	NSCharacterSet *other = [[NSCharacterSet characterSetWithCharactersInString:
			@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_"] invertedSet];
	return name.length >= 3 && ![name rangeOfCharacterFromSet:other].length ? name : nil;
}
