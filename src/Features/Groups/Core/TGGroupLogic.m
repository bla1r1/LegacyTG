#import "TGGroupLogic.h"
#import "TGRows.h"
#import "TGBadge.h"
#import "TGLocalization.h"
#import "TGMemberTag.h"

void TGClearHistoryWindowForChoice(NSInteger choiceIndex, NSDate *now,
								   NSInteger *minDate, NSInteger *maxDate) {
	NSDate *when = now ?: [NSDate date];
	NSTimeInterval stamp = [when timeIntervalSince1970];
	if (choiceIndex == 2){
		// "Today" means today's window, not everything older than yesterday:
		// from local midnight to now.
		NSCalendar *calendar = [NSCalendar currentCalendar];
		NSDateComponents *parts = [calendar components:
				(NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit)
				fromDate:when];
		NSDate *midnight = [calendar dateFromComponents:parts];
		if (minDate) *minDate = (NSInteger)[midnight timeIntervalSince1970];
		if (maxDate) *maxDate = (NSInteger)stamp;
		return;
	}
	NSInteger days = choiceIndex == 0 ? 7 : 30;
	if (minDate) *minDate = 0;
	if (maxDate) *maxDate = (NSInteger)(stamp - days * 86400);
}

NSDictionary *TGInviteLinkPreferred(NSArray *links) {
	if (![links isKindOfClass:[NSArray class]])
		return nil;
	for (NSDictionary *link in links)
		if ([link[@"primary"] boolValue] && ![link[@"revoked"] boolValue])
			return link;
	for (NSDictionary *link in links)
		if (![link[@"revoked"] boolValue])
			return link;
	return nil;
}

BOOL TGProfileTypeChangeNeedsDetailsReload(BOOL wasChannel, BOOL isChannel,
										   NSUInteger detailsCount) {
	return wasChannel != isChannel && detailsCount > 0;
}

NSString *TGMemberRowName(NSDictionary *member) {
	if (![member isKindOfClass:NSDictionary.class])
		return nil;
	NSString *name = member[@"name"];
	if (![name isKindOfClass:NSString.class])
		return nil;
	name = [name stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	return name.length ? name : nil;
}

NSString *TGStripBoldMarkers(NSString *text) {
	if (!text.length)
		return @"";
	return [text stringByReplacingOccurrencesOfString:@"**" withString:@""];
}

void TGApplyMemberTag(NSMutableDictionary *row, NSDictionary *member) {
	NSString *role = member[@"status"];
	NSString *text = TGMemberTagText(role, member[@"tag"], TGLocalized(@"Owner"), TGLocalized(@"Admin"));
	if (!text.length)
		return;
	row[TGRowBadge] = text;
	row[TGRowBadgeVariant] = @([role isEqualToString:@"owner"] ? TGBadgeVariantOwner
			: [role isEqualToString:@"admin"] ? TGBadgeVariantSuccess : TGBadgeVariantMuted);
	row[TGRowBadgeInline] = @YES;
}

NSDictionary *TGGroupMemberRowModel(NSDictionary *member,
									int64_t statusEmojiId) {
	if (![member isKindOfClass:NSDictionary.class])
		return nil;
	int64_t userId = [member[@"id"] longLongValue];
	NSString *name = TGMemberRowName(member) ?: @"";
	NSMutableDictionary *row = [TGPeerRow(@(userId), name, nil, nil) mutableCopy];
	row[TGRowAvatarUser] = @YES;
	row[TGRowAccessory] = TGRowAccessoryDisclosure;
	if (statusEmojiId > 0)
		row[TGRowStatusEmojiId] = @(statusEmojiId);
	TGApplyMemberTag(row, member);
	return row;
}

NSDictionary *TGGroupInfoRowModel(NSString *title, NSString *detail,
								  BOOL opens, BOOL destructive,
								  BOOL disabled) {
	NSMutableDictionary *row = destructive
			? [TGRedRow(title, nil) mutableCopy]
			: [TGRow(TGKindDisclosure, title) mutableCopy];
	if (detail.length)
		row[TGRowDetail] = detail;
	// The value is the group's own name, description or a count; only the
	// label is ours to translate.
	row[TGRowRawDetail] = @YES;
	if (opens)
		row[TGRowOpens] = @YES;
	if (disabled)
		row[TGRowEnabled] = @NO;
	return row;
}

NSString *TGTopicIconLine(NSDictionary *info) {
	NSInteger colour = [info[@"colour"] integerValue];
	BOOL emoji = [info[@"iconEmojiId"] longLongValue] != 0;
	if (emoji)
		return [NSString stringWithFormat:@"Custom emoji · colour %06lX",
				(long)colour];
	return [NSString stringWithFormat:@"Colour %06lX", (long)colour];
}

NSString *TGTopicStateLine(NSDictionary *info) {
	NSMutableArray *parts = [NSMutableArray array];
	if ([info[@"general"] boolValue]) [parts addObject:@"General"];
	if ([info[@"pinned"] boolValue])  [parts addObject:@"Pinned"];
	if ([info[@"closed"] boolValue])  [parts addObject:@"Closed"];
	if ([info[@"hidden"] boolValue])  [parts addObject:@"Hidden"];
	if (!parts.count)                 [parts addObject:@"Open"];
	return [parts componentsJoinedByString:@" · "];
}

static void TGGroupEditAdd(NSMutableArray *sections, NSArray *rows, NSString *footer) {
	if (!rows.count)
		return;
	[sections addObject:footer ? @{@"rows" : rows, @"footer" : footer} : @{@"rows" : rows}];
}

NSArray *TGGroupEditSections(NSDictionary *state) {
	BOOL basic = [state[@"basic"] boolValue], owner = [state[@"owner"] boolValue];
	BOOL manager = owner || [state[@"manager"] boolValue];
	BOOL info = owner || [state[@"canChangeInfo"] boolValue];
	BOOL invite = [state[@"canInvite"] boolValue], canBan = owner || [state[@"canRestrict"] boolValue];
	BOOL pin = owner || [state[@"canPin"] boolValue];
	BOOL isPublic = [state[@"isPublic"] boolValue], forum = [state[@"isForum"] boolValue];
	BOOL linked = [state[@"linked"] boolValue];
	BOOL requests = [state[@"requests"] integerValue] > 0;
	NSMutableArray *sections = [NSMutableArray array];
	if (!manager) {
		TGGroupEditAdd(sections, basic ? @[] : @[@"members"], nil);
		TGGroupEditAdd(sections, @[@"leaveGroup"], nil);
		return sections;
	}
	NSMutableArray *pub = [NSMutableArray array], *data = [NSMutableArray array];
	NSMutableArray *people = [NSMutableArray array];
	NSString *topicsFooter = nil;
	if (basic) {
		// A basic group: owner's type, links, history and topics first; the
		// rest with the people (official legacyGroup branch).
		if (owner) {
			[pub addObjectsFromArray:@[@"groupType", @"inviteLinks", @"history", @"topics"]];
			topicsFooter = @"PeerInfo.OptionTopicsText";
		}
		if (info)
			[people addObject:@"reactions"];
		if (!owner && invite)
			[people addObject:@"inviteLinks"];
		if (info)
			[people addObject:@"welcome"];
		[people addObjectsFromArray:@[@"permissions", @"administrators"]];
		if (requests)
			[people addObject:@"requests"];
		TGGroupEditAdd(sections, pub, topicsFooter);
	} else {
		if (info)
			[pub addObject:@"groupType"];
		if (canBan && !isPublic && !linked && !forum)
			[pub addObject:@"history"];
		if ((owner && !isPublic) || (!owner && invite))
			[data addObject:@"inviteLinks"];
		if (linked && pin)
			[data addObject:@"linkedChannel"];
		if (info)
			[data addObjectsFromArray:@[@"reactions", @"welcome", @"appearance"]];
		if (owner) {
			[data addObject:@"topics"];
			topicsFooter = @"PeerInfo.OptionTopicsText";
		}
		[people addObjectsFromArray:@[@"members", @"permissions", @"administrators"]];
		if (requests)
			[people addObject:@"requests"];
		[people addObjectsFromArray:@[@"removed", @"recentActions"]];
		TGGroupEditAdd(sections, pub, nil);
		TGGroupEditAdd(sections, data, topicsFooter);
	}
	TGGroupEditAdd(sections, people, nil);
	if (owner)
		TGGroupEditAdd(sections, @[@"community"], @"PeerInfo.Community.GroupInfo");
	TGGroupEditAdd(sections, @[owner ? @"deleteGroup" : @"leaveGroup"], nil);
	return sections;
}

NSArray *TGGroupPermissionSpecs(BOOL forum) {
	NSMutableArray *specs = [@[
		@[@"can_send_basic_messages", @"Can Send Messages"],
		@[@"can_send_photos", @"Send Photos"],
		@[@"can_send_videos", @"Send Videos"],
		@[@"can_send_other_messages", @"Can Send Stickers & GIFs"],
		@[@"can_send_audios", @"Send Music"],
		@[@"can_send_documents", @"Send Files"],
		@[@"can_send_voice_notes", @"Send Audio Messages"],
		@[@"can_send_video_notes", @"Send Video Messages"],
		@[@"can_add_link_previews", @"Can Embed Links"],
		@[@"can_send_polls", @"Send Polls"],
		@[@"can_react_to_messages", @"Send Reactions"],
		@[@"can_invite_users", @"Add Members"],
		@[@"can_pin_messages", @"Pin Messages"],
		@[@"can_edit_tag", @"Edit Own Tags"],
	] mutableCopy];
	if (forum)
		[specs addObject:@[@"can_create_topics", @"Create Topics"]];
	[specs addObject:@[@"can_change_info", @"Change Group Info"]];
	return specs;
}

NSString *TGGroupPermissionCountLabel(NSDictionary *permissions, BOOL forum) {
	if (![permissions isKindOfClass:NSDictionary.class])
		return nil;
	NSArray *specs = TGGroupPermissionSpecs(forum);
	NSUInteger on = 0;
	for (NSArray *spec in specs)
		if ([permissions[spec[0]] boolValue])
			on++;
	return [NSString stringWithFormat:@"%lu/%lu", (unsigned long)on, (unsigned long)specs.count];
}

NSArray *TGGroupAdminRightSpecs(BOOL forum) {
	NSMutableArray *specs = [@[
		@[@"can_change_info", @"Change Group Info"],
		@[@"can_delete_messages", @"Delete Messages"],
		@[@"can_restrict_members", @"Ban Users"],
		@[@"can_invite_users", @"Invite Users via Link"],
		@[@"can_manage_tags", @"Edit Member Tags"],
		@[@"can_pin_messages", @"Pin Messages"],
	] mutableCopy];
	if (forum)
		[specs addObject:@[@"can_manage_topics", @"Manage Topics"]];
	[specs addObjectsFromArray:@[
		@[@"can_post_stories", @"Post Stories"],
		@[@"can_edit_stories", @"Edit Stories of Others"],
		@[@"can_delete_stories", @"Delete Stories of Others"],
		@[@"can_manage_video_chats", @"Manage Voice Chats"],
		@[@"can_send_welcome_messages", @"Manage Welcome Messages"],
		@[@"is_anonymous", @"Remain Anonymous"],
		@[@"can_promote_members", @"Add New Admins"],
	]];
	return specs;
}

NSArray *TGChannelAdminRightSpecs(void) {
	return @[
		@[@"can_change_info", @"Change Channel Info"],
		@[@"can_post_messages", @"Post Messages"],
		@[@"can_edit_messages", @"Edit Messages of Others"],
		@[@"can_delete_messages", @"Delete Messages of Others"],
		@[@"can_post_stories", @"Post Stories"],
		@[@"can_edit_stories", @"Edit Stories of Others"],
		@[@"can_delete_stories", @"Delete Stories of Others"],
		@[@"can_restrict_members", @"Ban Users"],
		@[@"can_invite_users", @"Add Subscribers"],
		@[@"can_manage_direct_messages", @"Manage Direct Messages"],
		@[@"can_manage_video_chats", @"Manage Live Streams"],
		@[@"can_send_welcome_messages", @"Manage Welcome Messages"],
		@[@"can_promote_members", @"Add New Admins"],
	];
}

NSString *TGGroupReactionsLabel(NSDictionary *available) {
	if (![available isKindOfClass:NSDictionary.class])
		return nil;
	if ([available[@"@type"] isEqualToString:@"chatAvailableReactionsAll"])
		return @"All Reactions";
	NSArray *list = [available[@"reactions"] isKindOfClass:NSArray.class] ? available[@"reactions"] : @[];
	return list.count ? [NSString stringWithFormat:@"%lu", (unsigned long)list.count] : @"Disabled";
}

NSArray *TGSlowModeSteps(void) {
	return @[@0, @10, @30, @60, @300, @900, @3600];
}

NSString *TGSlowModeLabel(NSInteger seconds) {
	if (seconds <= 0)
		return @"Off";
	if (seconds < 60)
		return [NSString stringWithFormat:@"%lds", (long)seconds];
	if (seconds < 3600)
		return [NSString stringWithFormat:@"%ldm", (long)(seconds / 60)];
	return [NSString stringWithFormat:@"%ldh", (long)(seconds / 3600)];
}

NSArray *TGRestrictDurations(void) {
	return @[@0, @86400, @604800, @2592000];
}

NSString *TGRestrictDurationLabel(NSInteger seconds) {
	if (seconds <= 0)
		return @"Forever";
	if (seconds >= 2592000)
		return [NSString stringWithFormat:@"%ld month%@", (long)(seconds / 2592000), seconds / 2592000 == 1 ? @"" : @"s"];
	if (seconds >= 604800)
		return [NSString stringWithFormat:@"%ld week%@", (long)(seconds / 604800), seconds / 604800 == 1 ? @"" : @"s"];
	return [NSString stringWithFormat:@"%ld day%@", (long)(seconds / 86400), seconds / 86400 == 1 ? @"" : @"s"];
}


NSDictionary *TGGroupAdminRightsStart(NSDictionary *held, BOOL channel) {
	if ([held isKindOfClass:NSDictionary.class] && held.count)
		return held;
	NSMutableDictionary *rights = [NSMutableDictionary dictionary];
	for (NSString *key in @[@"can_manage_chat", @"can_change_info", @"can_delete_messages",
			@"can_invite_users", @"can_restrict_members", @"can_pin_messages", @"can_manage_topics",
			@"can_manage_video_chats", @"can_manage_tags", @"can_send_welcome_messages"])
		rights[key] = @YES;
	rights[@"can_post_messages"] = @(channel);
	rights[@"can_edit_messages"] = @(channel);
	rights[@"can_promote_members"] = @NO;
	rights[@"is_anonymous"] = @NO;
	return rights;
}

NSString *TGInviteLinkSubtitle(NSDictionary *link, double now) {
	NSInteger joined = [link[@"members"] integerValue], limit = [link[@"memberLimit"] integerValue];
	NSString *people;
	if (joined > 0)
		people = TGLocalizedPlural(@"%d people joined", @"%d people joined", joined);
	else if (limit > 0)
		people = TGLocalizedPlural(@"%d can join", @"%d can join", limit);
	else
		people = TGLocalized(@"no one joined yet");
	double expire = [link[@"expireDate"] doubleValue];
	NSString *state = nil;
	if ([link[@"revoked"] boolValue])
		state = TGLocalized(@"revoked");
	else if (expire > 0 && expire <= now)
		state = TGLocalized(@"expired");
	else if (expire > 0) {
		NSInteger left = (NSInteger)(expire - now);
		NSString *span = left >= 86400 ? TGLocalizedPlural(@"%d day", @"%d days", left / 86400)
				: left >= 3600 ? TGLocalizedPlural(@"%d hour", @"%d hours", left / 3600)
				: TGLocalizedPlural(@"%d minute", @"%d minutes", MAX(1, left / 60));
		state = TGLocalizedFormat(@"expires in %@", span);
	}
	return state ? [NSString stringWithFormat:@"%@ • %@", people, state] : people;
}

NSArray *TGEventLogFilterSpecs(BOOL channel) {
	NSString *members = channel ? @"Subscribers and Admins" : @"Members and Admins";
	NSString *settings = channel ? @"Channel Settings" : @"Group Settings";
	return @[
		@[members, @"New Restrictions", @[@"member_restrictions"]],
		@[members, @"New Admin Rights", @[@"member_promotions"]],
		@[members, channel ? @"New Subscribers" : @"New Members", @[@"member_joins", @"member_invites"]],
		@[members, channel ? @"Subscribers Removed" : @"Members Left the Group", @[@"member_leaves"]],
		@[settings, channel ? @"Channel Info" : @"Group Info",
				@[@"info_changes", @"setting_changes", @"member_tag_changes", @"forum_changes"]],
		@[settings, @"Invite Links", @[@"invite_link_changes", @"subscription_extensions"]],
		@[settings, channel ? @"Live Streams" : @"Voice Chats", @[@"video_chat_changes"]],
		@[@"Messages", @"Deleted Messages", @[@"message_deletions"]],
		@[@"Messages", @"Edited Messages", @[@"message_edits"]],
		@[@"Messages", @"Pinned Messages", @[@"message_pins"]],
	];
}

NSDictionary *TGEventLogFilters(NSSet *off, BOOL channel) {
	if (!off.count)
		return nil;
	NSMutableDictionary *filters = [NSMutableDictionary dictionary];
	for (NSArray *spec in TGEventLogFilterSpecs(channel))
		for (NSString *key in spec[2])
			filters[key] = @(![off containsObject:spec[1]]);
	return filters;
}

NSInteger TGGroupAdminCount(NSDictionary *fullInfo, NSInteger loaded) {
	NSInteger count = [fullInfo[@"administrator_count"] integerValue];
	return count > 0 ? count : loaded;
}

BOOL TGCommunityCanAddChat(NSDictionary *community) {
	NSString *status = community[@"status"];
	if ([status isEqualToString:@"Owner"])
		return YES;
	return [status isEqualToString:@"Administrator"] && [community[@"canEditChatList"] boolValue];
}

static NSString *TGForumStatusKind(NSDictionary *status) {
	return [status isKindOfClass:NSDictionary.class] ? status[@"@type"] : nil;
}

static BOOL TGForumAdminRight(NSDictionary *status, NSString *right) {
	NSString *kind = TGForumStatusKind(status);
	if ([kind isEqualToString:@"chatMemberStatusCreator"])
		return YES;
	if (![kind isEqualToString:@"chatMemberStatusAdministrator"])
		return NO;
	NSDictionary *rights = status[@"rights"];
	return [rights isKindOfClass:NSDictionary.class] && [rights[right] boolValue];
}

static BOOL TGForumPermission(NSDictionary *permissions, NSString *key) {
	return [permissions isKindOfClass:NSDictionary.class] && [permissions[key] boolValue];
}

BOOL TGForumCanInvite(NSDictionary *status, NSDictionary *permissions) {
	return TGForumAdminRight(status, @"can_invite_users")
			|| TGForumPermission(permissions, @"can_invite_users");
}

BOOL TGForumCanManageTopics(NSDictionary *status) {
	return TGForumAdminRight(status, @"can_manage_topics");
}

BOOL TGForumCanCreateTopics(NSDictionary *status, NSDictionary *permissions) {
	return TGForumCanManageTopics(status)
			|| TGForumPermission(permissions, @"can_create_topics");
}

NSArray *TGForumMoreMenuTitles(BOOL canInvite, BOOL canCreateTopics,
		BOOL canManageTopics, BOOL generalHidden) {
	NSMutableArray *titles = [NSMutableArray arrayWithObject:@"Group Info"];
	if (canInvite)
		[titles addObject:@"Add Member"];
	if (canCreateTopics)
		[titles addObject:@"New Topic"];
	if (canManageTopics)
		[titles addObject:generalHidden ? @"Show General Topic" : @"Hide General Topic"];
	return titles;
}

NSDictionary *TGTopicMuteSettings(NSDictionary *current, BOOL mute) {
	NSMutableDictionary *next = [current isKindOfClass:NSDictionary.class]
			? [current mutableCopy] : [NSMutableDictionary dictionary];
	next[@"@type"] = @"chatNotificationSettings";
	next[@"use_default_mute_for"] = @NO;
	// Official "Mute" with no duration is forever: TDLib's largest mute_for.
	next[@"mute_for"] = @(mute ? INT32_MAX : 0);
	return next;
}

BOOL TGTopicIsMuted(NSDictionary *settings) {
	return [settings isKindOfClass:NSDictionary.class]
			&& ![settings[@"use_default_mute_for"] boolValue]
			&& [settings[@"mute_for"] integerValue] > 0;
}
