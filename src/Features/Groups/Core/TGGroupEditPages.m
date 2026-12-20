#import "TGGroupSettingsViewController.h"
#import "TGGroupSettingsViewControllerInternal.h"
#import "TGLocalization.h"
#import "TGAlertSheet.h"
#import "TGGroupLogic.h"
#import "TGGroupStore.h"
#import "TGPeerStore.h"
#import "TGRows.h"
#import "TGRowsViewController.h"
#import "TGPresent.h"
#import "TGReactionPicker.h"
#import "TGGroupMemberActions.h"
#import "TGDevShowcase.h"
#import "TGCommunitiesViewController.h"
#import "TGCommunityViewController.h"
#import "TGProfileStore.h"
#import "TGStickerStore.h"

//
// TGGroupSettingsViewController (TGGroupEditPages) - a group's edit page as
// official draws it (PeerInfoProfileItems, editing): TGGroupEditSections
// decides the rows, and each row opens the page official opens. Every page
// is rebuilt from the controller's state, so a change made on it shows at
// once on both.
//

@implementation TGGroupSettingsViewController (TGGroupEditPages)

- (UIView *)alertHost {
	UIViewController *top = self.navigationController.topViewController;
	return top.isViewLoaded && top.view.window ? top.view : self.view;
}

#pragma mark - the edit page

- (BOOL)groupIsPublic {
	return self.editable.length > 0 || self.active.count > 0;
}

- (NSDictionary *)groupEditState {
	BOOL basic = [self isBasicGroupChat];
	return @{
		@"basic" : @(basic),
		@"owner" : @(self.isOwner),
		@"manager" : @(self.canManage),
		@"canChangeInfo" : @(self.canChangeInfo),
		@"canInvite" : @(self.canInvite),
		@"canRestrict" : @(self.canRestrict),
		@"canPin" : @([self.myRights[@"can_pin_messages"] boolValue]),
		@"isPublic" : @([self groupIsPublic]),
		@"isForum" : @([self.settings[@"isForum"] boolValue]),
		@"linked" : @([self.groupInfo[@"linked_chat_id"] longLongValue] != 0),
		@"requests" : @(self.joinRequestCount),
	};
}

- (NSString *)countText:(NSInteger)count {
	return count > 0 ? [NSString stringWithFormat:@"%ld", (long)count] : nil;
}

- (NSDictionary *)groupEditRow:(NSString *)rowId {
	__weak typeof(self) weakSelf = self;
	BOOL forum = [self.settings[@"isForum"] boolValue];
	if ([rowId isEqualToString:@"groupType"])
		return [self valueRow:TGLocalized(@"Group Type")
				detail:[self groupIsPublic] ? TGLocalized(@"Public") : TGLocalized(@"Private")
				action:@"groupTypePage" opens:YES destructive:NO disabled:NO];
	if ([rowId isEqualToString:@"history"])
		return [self valueRow:TGLocalized(@"Chat History")
				detail:self.allHistory ? TGLocalized(@"Visible") : TGLocalized(@"Hidden")
				action:@"historyPage" opens:YES destructive:NO disabled:NO];
	if ([rowId isEqualToString:@"inviteLinks"])
		return [self valueRow:TGLocalized(@"Invite Links") detail:nil
				action:@"inviteLinks" opens:YES destructive:NO disabled:NO];
	if ([rowId isEqualToString:@"linkedChannel"]) {
		int64_t linked = [self.groupInfo[@"linked_chat_id"] longLongValue];
		TGPeer *peer = [[TGPeerStore shared] peerForId:linked];
		NSString *title = peer.username.length ? [@"@" stringByAppendingString:peer.username] : peer.title;
		return [self valueRow:TGLocalized(@"Linked Channel") detail:title
				action:@"linkedChannel" opens:YES destructive:NO disabled:NO];
	}
	if ([rowId isEqualToString:@"reactions"]) {
		NSString *label = TGGroupReactionsLabel(self.chat[@"available_reactions"]);
		return [self valueRow:TGLocalized(@"Reactions") detail:label ? TGLocalized(label) : nil
				action:@"reactionsPage" opens:YES destructive:NO disabled:NO];
	}
	if ([rowId isEqualToString:@"welcome"])
		return [self valueRow:TGLocalized(@"Welcome Message") detail:nil
				action:@"welcome" opens:YES destructive:NO disabled:NO];
	if ([rowId isEqualToString:@"appearance"])
		return [self valueRow:TGLocalized(@"Appearance") detail:nil
				action:@"appearancePage" opens:YES destructive:NO disabled:NO];
	if ([rowId isEqualToString:@"topics"])
		return [self valueRow:TGLocalized(@"Topics")
				detail:forum ? TGLocalized(@"Enabled") : TGLocalized(@"Disabled")
				action:@"topicsPage" opens:YES destructive:NO disabled:NO];
	if ([rowId isEqualToString:@"members"])
		return [self valueRow:TGLocalized(@"Members") detail:[self countText:self.memberCount]
				action:@"members" opens:YES destructive:NO disabled:NO];
	if ([rowId isEqualToString:@"permissions"])
		return [self valueRow:TGLocalized(@"Permissions")
				detail:TGGroupPermissionCountLabel(self.chat[@"permissions"], forum)
				action:@"permissionsPage" opens:YES destructive:NO disabled:!self.canRestrict];
	if ([rowId isEqualToString:@"administrators"])
		return [self valueRow:TGLocalized(@"Administrators")
				detail:[self countText:TGGroupAdminCount(self.groupInfo, (NSInteger)self.admins.count)]
				action:@"administrators" opens:YES destructive:NO disabled:NO];
	if ([rowId isEqualToString:@"requests"])
		return [self valueRow:TGLocalized(@"Member Requests") detail:[self countText:self.joinRequestCount]
				action:@"joinRequests" opens:YES destructive:NO disabled:NO];
	if ([rowId isEqualToString:@"removed"])
		return [self valueRow:TGLocalized(@"Removed Users")
				detail:[self countText:[self.groupInfo[@"banned_count"] integerValue]]
				action:@"removedUsers" opens:YES destructive:NO disabled:NO];
	if ([rowId isEqualToString:@"recentActions"])
		return [self valueRow:TGLocalized(@"Recent Actions") detail:nil
				action:@"recentActions" opens:YES destructive:NO disabled:NO];
	if ([rowId isEqualToString:@"community"]) {
		int64_t community = [self.groupInfo[@"community_id"] longLongValue];
		// Official: the community the group is in, then Remove Group from
		// Community; outside one, Add Group to a Community with its footer.
		if (community)
			return [self valueRow:TGLocalized(@"Remove Group from Community") detail:nil
					action:@"removeFromCommunity" opens:NO destructive:YES disabled:NO];
		return [TGActionRow(TGLocalized(@"Add Group to a Community"), ^{
			[weakSelf openCommunity];
		}) mutableCopy];
	}
	if ([rowId isEqualToString:@"communityName"]) {
		int64_t community = [self.groupInfo[@"community_id"] longLongValue];
		NSString *name = nil;
		for (NSDictionary *row in [TGProfileStore shared].communities)
			if ([row[@"id"] longLongValue] == community)
				name = row[@"name"];
		return [self valueRow:name.length ? name : TGLocalized(@"Community") detail:nil
				action:@"viewCommunity" opens:YES destructive:NO disabled:NO];
	}
	if ([rowId isEqualToString:@"deleteGroup"])
		return [self valueRow:TGLocalized(@"Delete Group") detail:nil
				action:@"deleteChat" opens:NO destructive:YES disabled:NO];
	return [self valueRow:TGLocalized(@"Leave Group") detail:nil
			action:@"leave" opens:NO destructive:YES disabled:NO];
}

- (NSArray *)groupEditSections {
	NSMutableArray *sections = [NSMutableArray array];
	for (NSDictionary *section in TGGroupEditSections([self groupEditState])) {
		NSMutableArray *rows = [NSMutableArray array];
		BOOL inCommunity = [self.groupInfo[@"community_id"] longLongValue] != 0;
		for (NSString *rowId in section[@"rows"]) {
			if ([rowId isEqualToString:@"community"] && inCommunity)
				[rows addObject:[self groupEditRow:@"communityName"]];
			[rows addObject:[self groupEditRow:rowId]];
		}
		NSString *footerKey = section[@"footer"];
		if ([footerKey hasPrefix:@"PeerInfo.Community"] && inCommunity)
			footerKey = nil;
		NSString *footer = nil;
		if ([footerKey isEqualToString:@"PeerInfo.OptionTopicsText"])
			footer = TGLocalized(@"The group chat will be divided into topics created by admins or users.");
		else if (footerKey)
			footer = TGLocalized(@"Make your group part of a community with multiple related chats");
		[sections addObject:TGSection(nil, footer, rows)];
	}
	return sections;
}

#pragma mark - pages

/// One sub-page, rebuilt from `build` now and whenever the settings change.
- (TGRowsViewController *)openPage:(NSString *)title build:(NSArray *(^)(void))build {
	TGRowsViewController *page = [[TGRowsViewController alloc] init];
	page.title = title;
	page.hidesBottomBarWhenPushed = YES;
	page.sections = build();
	__weak TGRowsViewController *weakPage = page;
	self.pageRefresh = ^{
		TGRowsViewController *shown = weakPage;
		if (!shown)
			return;
		shown.sections = build();
		[shown reloadRows];
	};
	[TGPresent openController:page from:self];
	return page;
}

/// Official ChannelVisibilityController for a group: Public or Private,
/// then the link that goes with it and who may write.
- (void)openGroupTypePage {
	__weak typeof(self) weakSelf = self;
	[self openPage:TGLocalized(@"Group Type") build:^NSArray *{
		TGGroupSettingsViewController *me = weakSelf;
		if (!me)
			return @[];
		BOOL isPublic = [me groupIsPublic];
		NSMutableArray *sections = [NSMutableArray array];
		[sections addObject:TGSection(TGLocalized(@"GROUP TYPE"),
				isPublic ? TGLocalized(@"Public groups can be found in search, chat history is available to everyone and anyone can join.")
						 : TGLocalized(@"Private groups can only be joined if you were invited or have an invite link."), @[
			TGCheckRow(TGLocalized(@"Public"), nil, isPublic, ^{
				if ([weakSelf groupIsPublic])
					return;
				if ([weakSelf isBasicGroupChat])
					[weakSelf confirmUpgrade];
				else
					[weakSelf editUsername];
			}),
			TGCheckRow(TGLocalized(@"Private"), nil, !isPublic, ^{
				if ([weakSelf groupIsPublic])
					[weakSelf disableAllUsernames];
			}),
		])];
		if (isPublic) {
			[sections addObject:TGSection(TGLocalized(@"PUBLIC LINK"),
					TGLocalized(@"People can share this link with others and find your group using Telegram search."), @[
				[me valueRow:@"t.me/" detail:me.editable.length ? me.editable : TGLocalized(@"None")
						action:@"username" opens:YES destructive:NO disabled:!me.canChangeInfo],
			])];
			if (me.active.count > 1) {
				NSMutableArray *rows = [NSMutableArray array];
				for (NSString *name in me.active)
					[rows addObject:[me switchRow:[@"@" stringByAppendingString:name] detail:nil
							key:[@"@" stringByAppendingString:name] on:YES enabled:me.canChangeInfo]];
				for (NSString *name in me.disabled)
					[rows addObject:[me switchRow:[@"@" stringByAppendingString:name] detail:nil
							key:[@"@" stringByAppendingString:name] on:NO enabled:me.canChangeInfo]];
				[sections addObject:TGSection(TGLocalized(@"Username"), nil, rows)];
			}
			if (![me isBasicGroupChat]) {
				BOOL onlyMembers = me.joinToSend;
				[sections addObject:TGSection(TGLocalized(@"WHO CAN SEND MESSAGES?"), nil, @[
					TGCheckRow(TGLocalized(@"Everyone"), nil, !onlyMembers, ^{
						if (weakSelf.joinToSend)
							[weakSelf setBehaviour:@"join" on:NO];
					}),
					TGCheckRow(TGLocalized(@"Only Members"), nil, onlyMembers, ^{
						if (!weakSelf.joinToSend)
							[weakSelf setBehaviour:@"join" on:YES];
					}),
				])];
				if (onlyMembers)
					[sections addObject:TGSection(nil,
							TGLocalized(@"Turn this on if you want users to be able to send messages only after they are approved by an admin."), @[
						[me switchRow:TGLocalized(@"Approve New Members") detail:nil key:@"joinRequests"
								on:[me.settings[@"joinByRequest"] boolValue] enabled:me.canChangeInfo],
					])];
			}
		} else {
			[sections addObject:TGSection(TGLocalized(@"Invite Link"),
					TGLocalized(@"People can join your group by following this link. You can revoke the link at any time."), @[
				[me valueRow:TGLocalized(@"Invite Link") detail:me.inviteLink.length ? me.inviteLink : nil
						action:@"invite" opens:YES destructive:NO disabled:!me.canInvite],
			])];
		}
		return sections;
	}];
}

/// Official GroupPreHistorySetupController.
- (void)openHistoryPage {
	__weak typeof(self) weakSelf = self;
	[self openPage:TGLocalized(@"Chat History Settings") build:^NSArray *{
		TGGroupSettingsViewController *me = weakSelf;
		BOOL visible = me.allHistory;
		void (^choose)(BOOL) = ^(BOOL on){
			TGGroupSettingsViewController *again = weakSelf;
			if (!again || again.allHistory == on)
				return;
			// A basic group keeps its history hidden; showing it needs a
			// supergroup, as official upgrades it first.
			if ([again isBasicGroupChat])
				[again confirmUpgrade];
			else
				[again setBehaviour:@"history" on:on];
		};
		return @[TGSection(TGLocalized(@"HISTORY FOR NEW MEMBERS"),
				visible ? TGLocalized(@"New members will see messages that were sent before they joined.")
						: TGLocalized(@"New members won't see earlier messages."), @[
			TGCheckRow(TGLocalized(@"Visible"), nil, visible, ^{ choose(YES); }),
			TGCheckRow(TGLocalized(@"Hidden"), nil, !visible, ^{ choose(NO); }),
		])];
	}];
}

/// Official PeerAllowedReactionsScreen for a group: all, some or none, and
/// with "some" the reactions to pick.
- (void)openReactionsPage {
	__weak typeof(self) weakSelf = self;
	[self openPage:TGLocalized(@"Reactions") build:^NSArray *{
		TGGroupSettingsViewController *me = weakSelf;
		NSDictionary *available = me.chat[@"available_reactions"];
		BOOL all = [available[@"@type"] isEqualToString:@"chatAvailableReactionsAll"] || !available;
		NSMutableArray *chosen = [NSMutableArray array];
		for (NSDictionary *r in ([available[@"reactions"] isKindOfClass:NSArray.class] ? available[@"reactions"] : @[]))
			if ([r[@"emoji"] isKindOfClass:NSString.class])
				[chosen addObject:r[@"emoji"]];
		BOOL none = !all && !chosen.count;
		NSInteger maxCount = [available[@"max_reaction_count"] integerValue];
		if (!maxCount)
			maxCount = 11;
		NSString *footer = all ? TGLocalized(@"Members of this group can use any emoji as reactions to messages.")
				: none ? TGLocalized(@"Members of the group can't add any reactions to messages.")
					   : TGLocalized(@"Members of the group can use only some allowed emoji as reactions to messages.");
		NSMutableArray *sections = [NSMutableArray arrayWithObject:TGSection(nil, footer, @[
			TGCheckRow(TGLocalized(@"All Reactions"), nil, all, ^{ [weakSelf setReactions:nil maxCount:maxCount]; }),
			TGCheckRow(TGLocalized(@"Some Reactions"), nil, !all && !none, ^{
				[weakSelf setReactions:[TGReactionPicker defaultReactions] maxCount:maxCount];
			}),
			TGCheckRow(TGLocalized(@"No Reactions"), nil, none, ^{ [weakSelf setReactions:@[] maxCount:maxCount]; }),
		])];
		if (!all && !none) {
			NSMutableArray *rows = [NSMutableArray array];
			for (NSString *emoji in [TGReactionPicker defaultReactions]) {
				NSMutableDictionary *row = [TGSwitchRow(emoji, [chosen containsObject:emoji], ^(BOOL on){
					NSMutableArray *next = [chosen mutableCopy];
					if (on)
						[next addObject:emoji];
					else
						[next removeObject:emoji];
					[weakSelf setReactions:next maxCount:maxCount];
				}) mutableCopy];
				row[TGRowRawTitle] = @YES;
				[rows addObject:row];
			}
			[sections addObject:TGSection(TGLocalized(@"AVAILABLE REACTIONS"), nil, rows)];
		}
		// Only a channel limits how many different reactions a post carries.
		if ([me isChannelChat] && !none) {
			NSMutableArray *steps = [NSMutableArray array];
			for (NSInteger n = 1; n <= 11; n++) {
				NSInteger count = n;
				[steps addObject:TGCheckRow(TGLocalizedPlural(@"1 reaction", @"%d reactions", count),
						nil, count == maxCount, ^{
					[weakSelf setReactions:all ? nil : chosen maxCount:count];
				})];
			}
			[sections addObject:TGSection(TGLocalized(@"MAXIMUM REACTIONS PER POST"),
					TGLocalized(@"Limit the number of different reactions that can be added to a post, including already published posts."),
					steps)];
		}
		return sections;
	}];
}

- (void)setReactions:(NSArray *)emojis maxCount:(NSInteger)maxCount {
	__weak typeof(self) weakSelf = self;
	[[TGGroupStore shared] setAvailableReactions:emojis maxCount:maxCount inChat:self.chatId completion:^(BOOL ok, NSString *error){
		TGGroupSettingsViewController *me = weakSelf;
		if (!me)
			return;
		if (!ok) {
			[me showRefusal:error title:TGLocalized(@"Reactions")];
			return;
		}
		NSMutableDictionary *chat = [me.chat mutableCopy];
		if (!emojis) {
			chat[@"available_reactions"] = @{@"@type" : @"chatAvailableReactionsAll",
					@"max_reaction_count" : @(maxCount)};
		} else {
			NSMutableArray *list = [NSMutableArray array];
			for (NSString *emoji in emojis)
				[list addObject:@{@"@type" : @"reactionTypeEmoji", @"emoji" : emoji}];
			chat[@"available_reactions"] = @{@"@type" : @"chatAvailableReactionsSome", @"reactions" : list,
					@"max_reaction_count" : @(maxCount)};
		}
		me.chat = chat;
		[me rebuild];
	}];
}

- (void)openTopicsPage {
	__weak typeof(self) weakSelf = self;
	[self openPage:TGLocalized(@"Topics") build:^NSArray *{
		TGGroupSettingsViewController *me = weakSelf;
		return @[TGSection(nil, TGLocalized(@"The group chat will be divided into topics created by admins or users."), @[
			[me switchRow:TGLocalized(@"Topics") detail:nil key:@"forum"
					on:[me.settings[@"isForum"] boolValue] enabled:me.isOwner],
		])];
	}];
}

/// Official's group Appearance keeps the group's emoji and sticker packs;
/// colours, status and wallpaper need boost levels this client does not
/// draw yet.
- (void)openAppearancePage {
	__weak typeof(self) weakSelf = self;
	// Set ids are int64 and TDLib sends them as strings: integerValue would
	// clamp them on armv7.
	self.packTitles = [NSMutableDictionary dictionary];
	NSDictionary *packs = @{
		@"customEmojiStickers" : @([self.groupInfo[@"custom_emoji_sticker_set_id"] longLongValue]),
		@"groupStickers"       : @([self.groupInfo[@"sticker_set_id"] longLongValue]),
	};
	[packs enumerateKeysAndObjectsUsingBlock:^(NSString *action, NSNumber *setId, BOOL *stop){
		[[TGStickerStore shared] titleOfSet:setId completion:^(NSString *title){
			TGGroupSettingsViewController *me = weakSelf;
			if (!me || !title.length)
				return;
			me.packTitles[action] = title;
			if (me.pageRefresh)
				me.pageRefresh();
		}];
	}];
	[self openPage:TGLocalized(@"Appearance") build:^NSArray *{
		TGGroupSettingsViewController *me = weakSelf;
		NSMutableArray *sections = [NSMutableArray arrayWithObject:TGSection(nil,
				TGLocalized(@"Choose an emoji pack that will be available to all members within the group."), @[
			[me valueRow:TGLocalized(@"Group Emoji Pack")
					detail:me.packTitles[@"customEmojiStickers"]
					action:@"customEmojiStickers"
					opens:YES destructive:NO disabled:!me.canChangeInfo],
		])];
		if ([me.groupInfo[@"can_set_sticker_set"] boolValue])
			[sections addObject:TGSection(nil, nil, @[
				[me valueRow:TGLocalized(@"Group Stickers")
						detail:me.packTitles[@"groupStickers"]
						action:@"groupStickers"
						opens:YES destructive:NO disabled:!me.canChangeInfo],
			])];
		return sections;
	}];
}

#pragma mark - permissions

/// Official ChannelPermissionsController: what every member may do, slow
/// mode, and the exceptions.
- (void)openPermissionsPage {
	__weak typeof(self) weakSelf = self;
	if (![self isBasicGroupChat])
		[[TGGroupStore shared] restrictedMembersOfChat:self.chatId completion:^(NSArray *members){
			weakSelf.exceptions = members;
			if (weakSelf.pageRefresh)
				weakSelf.pageRefresh();
		}];
	[self openPage:TGLocalized(@"Permissions") build:^NSArray *{
		TGGroupSettingsViewController *me = weakSelf;
		if (!me)
			return @[];
		BOOL forum = [me.settings[@"isForum"] boolValue];
		NSDictionary *permissions = [me.chat[@"permissions"] isKindOfClass:NSDictionary.class]
				? me.chat[@"permissions"] : @{};
		NSMutableArray *rows = [NSMutableArray array];
		for (NSArray *spec in TGGroupPermissionSpecs(forum)) {
			NSString *key = spec[0];
			NSMutableDictionary *row = [TGSwitchRow(TGLocalized(spec[1]), [permissions[key] boolValue], ^(BOOL on){
				[weakSelf setPermission:key on:on];
			}) mutableCopy];
			// Official: a public group's members never pin or change its info.
			BOOL locked = [me groupIsPublic] && ([key isEqualToString:@"can_pin_messages"] ||
					[key isEqualToString:@"can_change_info"]);
			row[TGRowEnabled] = @(me.canRestrict && !locked);
			[rows addObject:row];
		}
		NSMutableArray *sections = [NSMutableArray arrayWithObject:
				TGSection(TGLocalized(@"WHAT CAN MEMBERS OF THIS GROUP DO?"), nil, rows)];
		if (![me isBasicGroupChat]) {
			NSInteger delay = [me.groupInfo[@"slow_mode_delay"] integerValue];
			// Official's "Do Not Restrict Boosters": a group that already
			// slows people down, or that mutes sending altogether, can lift
			// both for the users who boosted it.
			NSInteger boostCount = [me.groupInfo[@"unrestrict_boost_count"] integerValue];
			BOOL restrictsSending = NO;
			for (NSString *key in permissions){
				if ([key hasPrefix:@"can_send_"] && ![permissions[key] boolValue])
					restrictsSending = YES;
			}
			if ([me isSupergroupChat] && (delay > 0 || restrictsSending)) {
				NSMutableArray *boostRows = [NSMutableArray array];
				NSMutableDictionary *boostSwitch = [TGSwitchRow(
						TGLocalized(@"Do Not Restrict Boosters"), boostCount > 0, ^(BOOL on){
					[weakSelf setUnrestrictBoosters:on ? 1 : 0];
				}) mutableCopy];
				boostSwitch[TGRowEnabled] = @(me.canRestrict);
				[boostRows addObject:boostSwitch];
				if (boostCount > 0) {
					for (NSInteger n = 1; n <= 5; n++) {
						NSInteger count = n;
						NSMutableDictionary *step = [TGCheckRow(
								TGLocalizedPlural(@"%d Boost", @"%d Boosts", count), nil,
								count == boostCount, ^{
							[weakSelf setUnrestrictBoosters:count];
						}) mutableCopy];
						step[TGRowEnabled] = @(me.canRestrict);
						[boostRows addObject:step];
					}
				}
				[sections addObject:TGSection(nil,
						boostCount > 0
								? TGLocalized(@"Choose how many boosts a user must give to the group to bypass restrictions on sending messages.")
								: TGLocalized(@"Turn this on to always allow users who boosted your group to send messages and media."),
						boostRows)];
			}
			NSMutableArray *steps = [NSMutableArray array];
			for (NSNumber *step in TGSlowModeSteps()) {
				NSInteger seconds = step.integerValue;
				[steps addObject:TGCheckRow(TGLocalized(TGSlowModeLabel(seconds)), nil, seconds == delay, ^{
					[weakSelf setSlowMode:seconds];
				})];
			}
			[sections addObject:TGSection(TGLocalized(@"SLOWMODE"),
					TGLocalized(@"Members will be restricted to send one message per this interval."), steps)];
			NSMutableArray *exceptions = [NSMutableArray arrayWithObject:TGAddRow(TGLocalized(@"Add Exception"), ^{
				[weakSelf addException];
			})];
			for (NSDictionary *member in me.exceptions) {
				NSDictionary *captured = member;
				NSMutableDictionary *row = TGPeerRow(member[@"id"], member[@"name"], nil, ^{
					[weakSelf editException:captured];
				});
				row[TGRowAvatarUser] = @YES;
				row[TGRowAccessory] = TGRowAccessoryDisclosure;
				[exceptions addObject:row];
			}
			[sections addObject:TGSection(TGLocalized(@"EXCEPTIONS"), nil, exceptions)];
			[sections addObject:TGSection(nil, nil, @[
				[me valueRow:TGLocalized(@"Removed Users") detail:nil action:@"removedUsers" opens:YES
						destructive:NO disabled:NO],
			])];
			if (![me.settings[@"isBroadcast"] boolValue])
				[sections addObject:TGSection(nil, nil, @[
					[me valueRow:TGLocalized(@"Convert to Broadcast Group") detail:nil action:@"broadcast"
							opens:YES destructive:NO disabled:!me.isOwner],
				])];
		}
		return sections;
	}];
}

- (void)setPermission:(NSString *)key on:(BOOL)on {
	NSMutableDictionary *permissions = [self.chat[@"permissions"] isKindOfClass:NSDictionary.class]
			? [self.chat[@"permissions"] mutableCopy] : [NSMutableDictionary dictionary];
	permissions[key] = @(on);
	// Links ride on text: no messages, no links (groupPermissionDependencies).
	if ([key isEqualToString:@"can_send_basic_messages"] && !on)
		permissions[@"can_add_link_previews"] = @NO;
	if ([key isEqualToString:@"can_add_link_previews"] && on)
		permissions[@"can_send_basic_messages"] = @YES;
	__weak typeof(self) weakSelf = self;
	[[TGGroupStore shared] setChatPermissions:permissions inChat:self.chatId completion:^(BOOL ok, NSString *error){
		TGGroupSettingsViewController *me = weakSelf;
		if (!me)
			return;
		if (ok) {
			NSMutableDictionary *chat = [me.chat mutableCopy];
			chat[@"permissions"] = permissions;
			me.chat = chat;
		} else {
			[me showRefusal:error title:TGLocalized(@"Permissions")];
		}
		[me rebuild];
	}];
}

- (void)setSlowMode:(NSInteger)seconds {
	__weak typeof(self) weakSelf = self;
	[[TGGroupStore shared] setSlowModeDelay:seconds inChat:self.chatId completion:^(BOOL ok, NSString *error){
		TGGroupSettingsViewController *me = weakSelf;
		if (!me)
			return;
		if (ok) {
			NSMutableDictionary *info = [me.groupInfo mutableCopy] ?: [NSMutableDictionary dictionary];
			info[@"slow_mode_delay"] = @(seconds);
			me.groupInfo = info;
		} else {
			[me showRefusal:error title:TGLocalized(@"Slow Mode")];
		}
		[me rebuild];
	}];
}

- (void)setUnrestrictBoosters:(NSInteger)count {
	__weak typeof(self) weakSelf = self;
	[[TGGroupStore shared] setUnrestrictBoostCount:count inChat:self.chatId completion:^(BOOL ok, NSString *error){
		TGGroupSettingsViewController *me = weakSelf;
		if (!me)
			return;
		if (ok) {
			NSMutableDictionary *info = [me.groupInfo mutableCopy] ?: [NSMutableDictionary dictionary];
			info[@"unrestrict_boost_count"] = @(count);
			me.groupInfo = info;
		} else {
			[me showRefusal:error title:TGLocalized(@"Do Not Restrict Boosters")];
		}
		[me rebuild];
	}];
}

/// Add Exception picks a member, then opens the same editor.
- (void)addException {
	__weak typeof(self) weakSelf = self;
	NSMutableArray *names = [NSMutableArray array];
	NSMutableArray *picked = [NSMutableArray array];
	for (NSDictionary *member in self.members) {
		NSString *role = [member[@"status"] isKindOfClass:NSString.class] ? member[@"status"] : @"";
		if ([role isEqualToString:@"owner"] || [role isEqualToString:@"admin"])
			continue;
		[names addObject:member[@"name"] ?: TGLocalized(@"Member")];
		[picked addObject:member];
		if (names.count == 20)
			break;
	}
	if (!names.count)
		return;
	[TGPresent showMenuTitles:names destructiveIndex:-1 fromView:nil onController:self.navigationController.topViewController
			onChoice:^(NSInteger index){
		[weakSelf editException:picked[(NSUInteger)index]];
	}];
}

/// Official ChannelBannedMemberController, shared with the member menu.
- (void)editException:(NSDictionary *)member {
	__weak typeof(self) weakSelf = self;
	[TGGroupMemberActions showRestrictEditorForMember:member inChat:self.chatId
			defaults:[self.chat[@"permissions"] isKindOfClass:NSDictionary.class] ? self.chat[@"permissions"] : nil
			forum:[self.settings[@"isForum"] boolValue] from:self.navigationController.topViewController
			onChanged:^{ [weakSelf openPermissionsPageRefresh]; }];
}

#pragma mark - administrators

/// Members a list can pick from: not the owner, not an admin, at most 20,
/// as a menu (official opens a member search; 20 fit a sheet).
- (void)pickMember:(NSString *)title skipAdmins:(BOOL)skipAdmins onPick:(void (^)(NSDictionary *member))onPick {
	NSMutableArray *names = [NSMutableArray array], *picked = [NSMutableArray array];
	for (NSDictionary *member in self.members) {
		NSString *role = [member[@"status"] isKindOfClass:NSString.class] ? member[@"status"] : @"";
		if ([role isEqualToString:@"owner"] || (skipAdmins && [role isEqualToString:@"admin"]))
			continue;
		[names addObject:[member[@"name"] length] ? member[@"name"] : TGLocalized(@"Member")];
		[picked addObject:member];
		if (names.count == 20)
			break;
	}
	if (!names.count)
		return;
	(void)title;
	[TGPresent showMenuTitles:names destructiveIndex:-1 fromView:nil onController:self.navigationController.topViewController
			onChoice:^(NSInteger index){ onPick(picked[(NSUInteger)index]); }];
}

/// Official ChannelAdminsController for a group: Recent Actions, the
/// anti-spam switch, then the admins and Add Admin.
- (void)openAdministratorsPage {
	__weak typeof(self) weakSelf = self;
	[self openPage:TGLocalized(@"Administrators") build:^NSArray *{
		TGGroupSettingsViewController *me = weakSelf;
		NSMutableArray *sections = [NSMutableArray array];
		[sections addObject:TGSection(nil, nil, @[
			[me valueRow:TGLocalized(@"Recent Actions") detail:nil action:@"recentActions" opens:YES
					destructive:NO disabled:NO],
		])];
		if (me.canToggleAntiSpam && ![me isBasicGroupChat])
			[sections addObject:TGSection(nil,
					TGLocalized(@"Telegram will filter more spam but may occasionally affect ordinary messages. You can report false positives in Recent Actions."), @[
				[me switchRow:TGLocalized(@"Aggressive Anti-Spam") detail:nil key:@"antispam"
						on:me.aggressiveAntiSpam enabled:YES],
			])];
		NSMutableArray *rows = [NSMutableArray array];
		BOOL forum = [me.settings[@"isForum"] boolValue];
		for (NSDictionary *admin in me.admins) {
			NSDictionary *captured = admin;
			BOOL owner = [admin[@"owner"] boolValue];
			NSString *tag = [admin[@"tag"] length] ? admin[@"tag"] : TGLocalized(owner ? @"Owner" : @"Admin");
			NSMutableDictionary *row = TGPeerRow(admin[@"id"], admin[@"name"], nil, ^{
				TGGroupSettingsViewController *again = weakSelf;
				if (owner || !(again.isOwner || [captured[@"editable"] boolValue])) {
					[TGGroupMemberActions openProfileForMember:captured from:again.navigationController.topViewController];
					return;
				}
				[TGGroupMemberActions showAdminRightsEditorForUser:[captured[@"id"] longLongValue]
						named:captured[@"name"] inChat:again.chatId channel:again.isChannelChat forum:forum
						from:again.navigationController.topViewController onChanged:^{ [weakSelf load]; }];
			});
			row[TGRowAvatarUser] = @YES;
			row[TGRowAccessory] = tag;
			[rows addObject:row];
		}
		if (me.isOwner || [me.myRights[@"can_promote_members"] boolValue])
			[rows addObject:TGAddRow(TGLocalized(@"Add Admin"), ^{
				[weakSelf pickMember:nil skipAdmins:YES onPick:^(NSDictionary *member){
					TGGroupSettingsViewController *again = weakSelf;
					[TGGroupMemberActions showAdminRightsEditorForUser:[member[@"id"] longLongValue]
							named:member[@"name"] inChat:again.chatId channel:again.isChannelChat forum:forum
							from:again.navigationController.topViewController onChanged:^{ [weakSelf load]; }];
				}];
			})];
		[sections addObject:TGSection(nil, me.isChannelChat
				? TGLocalized(@"You can add admins to help you manage your channel.")
				: TGLocalized(@"You can add admins to help you manage your group."), rows)];
		return sections;
	}];
}

#pragma mark - removed users

/// Official ChannelBlacklistController: Remove User, then the removed list;
/// a removed person opens View User Info, Add To Group or Delete.
- (void)openRemovedUsersPage {
	__weak typeof(self) weakSelf = self;
	__block NSArray *removed = @[];
	[self openPage:TGLocalized(@"Removed Users") build:^NSArray *{
		NSMutableArray *sections = [NSMutableArray array];
		[sections addObject:TGSection(nil, weakSelf.isChannelChat
				? TGLocalized(@"Users removed from the channel by admins cannot rejoin it via invite links.")
				: TGLocalized(@"Users removed from the group by admins cannot rejoin it via invite links."), @[
			TGAddRow(TGLocalized(@"Remove User"), ^{
				[weakSelf pickMember:nil skipAdmins:YES onPick:^(NSDictionary *member){
					[[TGGroupStore shared] banMember:[member[@"id"] longLongValue] inChat:weakSelf.chatId
							revokeMessages:NO completion:^(BOOL ok){ if (ok) [weakSelf reloadRemoved]; }];
				}];
			}),
		])];
		NSMutableArray *rows = [NSMutableArray array];
		for (NSDictionary *member in removed) {
			NSDictionary *captured = member;
			NSString *by = [member[@"by"] length] ? TGLocalizedFormat(@"Removed by %@", member[@"by"]) : nil;
			NSMutableDictionary *row = TGPeerRow(member[@"id"], member[@"name"], by, ^{
				[weakSelf removedUserTapped:captured];
			});
			row[TGRowAvatarUser] = @YES;
			[rows addObject:row];
		}
		if (rows.count)
			[sections addObject:TGSection(TGLocalized(@"REMOVED USERS"), nil, rows)];
		return sections;
	}];
	self.removedRefresh = ^(NSArray *members){
		removed = members ?: @[];
		if (weakSelf.pageRefresh)
			weakSelf.pageRefresh();
	};
	[self reloadRemoved];
}

- (void)reloadRemoved {
	__weak typeof(self) weakSelf = self;
#if TG_DEV
	if (TGIsDevChat(self.chatId)) {
		if (self.removedRefresh)
			self.removedRefresh([TGDevShowcase devBannedMembers]);
		return;
	}
#endif
	[[TGGroupStore shared] bannedMembersOfChat:self.chatId completion:^(NSArray *members){
		if (weakSelf.removedRefresh)
			weakSelf.removedRefresh(members);
	}];
}

- (void)removedUserTapped:(NSDictionary *)member {
	__weak typeof(self) weakSelf = self;
	int64_t userId = [member[@"id"] longLongValue];
	NSArray *titles = @[TGLocalized(@"View User Info"), TGLocalized(@"Add To Group"), TGLocalized(@"Delete")];
	[TGPresent showMenuTitles:titles destructiveIndex:2 fromView:nil
			onController:self.navigationController.topViewController onChoice:^(NSInteger index){
		TGGroupSettingsViewController *me = weakSelf;
		if (index == 0) {
			[TGGroupMemberActions openProfileForMember:member from:me.navigationController.topViewController];
			return;
		}
		// Add To Group lets them back in as a member; Delete only lifts the
		// ban, so an invite link works for them again.
		[[TGGroupStore shared] setMember:userId inChat:me.chatId status:index == 1 ? @"member" : @"left"
				completion:^(BOOL ok){
			if (!ok) {
				[TGAlertSheet showMessage:TGLocalized(@"An error occurred.") title:titles[(NSUInteger)index]
						inView:[weakSelf alertHost]];
				return;
			}
			[weakSelf reloadRemoved];
		}];
	}];
}

- (void)openPermissionsPageRefresh {
	__weak typeof(self) weakSelf = self;
	[[TGGroupStore shared] restrictedMembersOfChat:self.chatId completion:^(NSArray *members){
		weakSelf.exceptions = members;
		if (weakSelf.pageRefresh)
			weakSelf.pageRefresh();
	}];
}

#pragma mark - community

/// Official CommunitiesScreen: create one with this group, or add it to
/// one this account runs.
- (void)openCommunity {
	__weak typeof(self) weakSelf = self;
	TGCommunitiesViewController *list = [[TGCommunitiesViewController alloc] init];
	list.chatId = self.chatId;
	list.chatKind = self.isChannelChat ? @"channel" : @"group";
	list.onAdded = ^(int64_t communityId){ [weakSelf setCommunityId:communityId]; };
	list.hidesBottomBarWhenPushed = YES;
	[TGPresent openController:list from:self];
}

- (void)setCommunityId:(int64_t)communityId {
	NSMutableDictionary *info = [self.groupInfo mutableCopy] ?: [NSMutableDictionary dictionary];
	info[@"community_id"] = @(communityId);
	self.groupInfo = info;
	[self rebuild];
}

- (void)viewCommunity {
	int64_t community = [self.groupInfo[@"community_id"] longLongValue];
	NSDictionary *row = nil;
	for (NSDictionary *candidate in [TGProfileStore shared].communities)
		if ([candidate[@"id"] longLongValue] == community)
			row = candidate;
	TGCommunityViewController *screen = [[TGCommunityViewController alloc]
			initWithCommunity:row ?: @{@"id" : @(community)}];
	screen.hidesBottomBarWhenPushed = YES;
	[TGPresent openController:screen from:self];
}

- (void)removeFromCommunity {
	int64_t community = [self.groupInfo[@"community_id"] longLongValue];
	__weak typeof(self) weakSelf = self;
	[[TGGroupStore shared] removeChat:self.chatId fromCommunity:community completion:^(BOOL ok, NSString *error){
		if (!ok) {
			[weakSelf showRefusal:error title:TGLocalized(@"Community")];
			return;
		}
		[weakSelf setCommunityId:0];
	}];
}

@end
