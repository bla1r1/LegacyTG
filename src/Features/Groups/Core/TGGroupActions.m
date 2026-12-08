#import "TGGroupSettingsViewController.h"
#import "TGTheme.h"
#import "TGStyle.h"
#import "TGRows.h"
#import "TGAlertSheet.h"
#import "TGSnackbar.h"
#import "TGContactsViewController.h"
#import "TGChatToolsViewController.h"
#import "TGGroupMemberActions.h"
#import "TGMemberCell.h"
#import "TGProfileViewController.h"
#import "TGIcons.h"
#import "TGGroupCallViewController.h"
#import "TGVideoChatSetupViewController.h"
#import "TGAntiSpamViewController.h"
#import "TGGroupSettingsViewController.h"
#import "TGGroupSwitch.h"
#import "TGGroupSettingsViewControllerInternal.h"
#import "TGPageViewController.h"
#import "TGPresent.h"
#import "TGGroupLogic.h"
#import "TGRows.h"
#import "TGSettingsStore.h"
#import "TGMessageStore.h"
#import "TGStarsStore.h"
#import "TGStatisticsViewController.h"
#if TG_DEV
#import "TGDevShowcase.h"
#endif
#import "TGUIFormat.h"
#import "TGLocalization.h"



//
// TGGroupSettingsViewController.m - one screen for everything a group is.
//
// The group profile's More menu used to grow one row per setting: Photo,
// Name, Description, Invite Link, Permissions, Sign Messages, Join to Send,
// All History, Welcome Messages, Direct Messages, Import, Send as, Clear by
// Date, Chat Tools. Each row asked the server what it sat on and answered
// with a sheet. A settings screen can show the value, group the rows by what
// they change, and leave the profile menu for the things a profile does.
//
// The chat id is the only thing the caller passes. Every action here names
// that id directly, so nothing is routed through the profile controller
// behind this screen.
//

/// The rows a section can hold. A switch draws a UISwitch, a member row a
/// face, and everything else a value with a chevron.
typedef NS_ENUM(NSInteger, TGGroupRowKind) {
	TGGroupRowInfo = 0,
	TGGroupRowAction,
	TGGroupRowSwitch,
	TGGroupRowUsername,
	TGGroupRowMember,
};

/// A switch that names the setting it changes, so a reload can rebuild rows
/// without an index pointing at the wrong one.





@implementation TGGroupSettingsViewController (TGGroupActions)

#pragma mark - actions

- (void)runAction:(NSString *)action {
	if ([action isEqualToString:@"photo"])        { [self editPhoto]; return; }
	if ([action isEqualToString:@"invite"])       { [self showInviteLink]; return; }
	if ([action isEqualToString:@"tab"])          { [self chooseMainTab]; return; }
	if ([action isEqualToString:@"upgrade"])      { [self confirmUpgrade]; return; }
	if ([action isEqualToString:@"addMembers"])   { [self addMembers]; return; }
	if ([action isEqualToString:@"findMember"])   { [self findMember]; return; }
	if ([action isEqualToString:@"members"])      { [self showMembersList]; return; }
	if ([action isEqualToString:@"administrators"]){ [self openAdministratorsPage]; return; }
	if ([action isEqualToString:@"removedUsers"]) { [self openRemovedUsersPage]; return; }
	if ([action isEqualToString:@"linkedChannel"]){ [self openLinkedChannel]; return; }
	if ([action isEqualToString:@"recentActions"]){ [self showRecentActions]; return; }
	if ([action isEqualToString:@"statistics"])   { [self showStatistics]; return; }
	if ([action isEqualToString:@"boosts"])       { [self showBoosts]; return; }
	if ([action isEqualToString:@"permissions"])  { [self choosePermissions]; return; }
	if ([action isEqualToString:@"slow"])         { [self chooseSlowMode]; return; }
	if ([action isEqualToString:@"broadcast"])    { [self confirmBroadcast]; return; }
	if ([action isEqualToString:@"welcome"])      { [self showWelcomeMessages]; return; }
	if ([action isEqualToString:@"joinRequests"]) { [self showJoinRequests]; return; }
	if ([action isEqualToString:@"chatTools"])    { [self openChatTools]; return; }
	if ([action isEqualToString:@"groupCall"])    { [self openGroupCall]; return; }
	if ([action isEqualToString:@"videoChat"])    { [self openVideoChatSetup]; return; }
	if ([action isEqualToString:@"directMessages"]){ [self chooseDirectMessages]; return; }
	if ([action isEqualToString:@"import"])       { [self importMessages]; return; }
	if ([action isEqualToString:@"sendAs"])       { [self showSendAs]; return; }
	if ([action isEqualToString:@"clearByDate"])  { [self clearByDate]; return; }
	if ([action isEqualToString:@"groupStickers"]){ [self chooseStickerSet:NO]; return; }
	if ([action isEqualToString:@"customEmojiStickers"]){ [self chooseStickerSet:YES]; return; }
	if ([action isEqualToString:@"groupType"])    { [self chooseGroupType]; return; }
	if ([action isEqualToString:@"groupTypePage"]) { [self openGroupTypePage]; return; }
	if ([action isEqualToString:@"historyPage"])  { [self openHistoryPage]; return; }
	if ([action isEqualToString:@"reactionsPage"]){ [self openReactionsPage]; return; }
	if ([action isEqualToString:@"topicsPage"])   { [self openTopicsPage]; return; }
	if ([action isEqualToString:@"appearancePage"]){ [self openAppearancePage]; return; }
	if ([action isEqualToString:@"permissionsPage"]){ [self openPermissionsPage]; return; }
	if ([action isEqualToString:@"inviteLinks"])  { [self showAllInviteLinks]; return; }
	if ([action isEqualToString:@"community"])    { [self openCommunity]; return; }
	if ([action isEqualToString:@"viewCommunity"]){ [self viewCommunity]; return; }
	if ([action isEqualToString:@"removeFromCommunity"]){ [self removeFromCommunity]; return; }
	if ([action isEqualToString:@"antispamFalsePositive"]){
		TGAntiSpamViewController *antiSpam = [[TGAntiSpamViewController alloc] init];
		antiSpam.chatId = self.chatId;
		antiSpam.chatTitle = self.chatTitle;
		antiSpam.hidesBottomBarWhenPushed = YES;
		[self.navigationController pushViewController:antiSpam animated:YES];
		return;
	}
	if ([action isEqualToString:@"username"])     { [self editUsername]; return; }
	if ([action isEqualToString:@"removeUsername"]){ [self removeUsername]; return; }
	if ([action isEqualToString:@"disableUsernames"]){ [self disableAllUsernames]; return; }
	if ([action isEqualToString:@"leave"])        { [self leaveChat]; return; }
	if ([action isEqualToString:@"deleteChat"])   { [self deleteChatForEveryone]; return; }
}


/// Official's Recent Actions: the last 48 hours of service actions, one row
/// each, searched by text and filtered by kind and admin (official
/// ChatRecentActionsFilterController behind the Filter button).
- (void)showRecentActions {
	__weak typeof(self) weakSelf = self;
	BOOL channel = [self isChannelChat];
	TGPageTemplate *template = [TGPageTemplate templateWithKind:TGPageKindList];
	template.title = TGLocalized(@"Recent Actions");
	template.search = TGPageSearchInList;
	template.searchPlaceholder = TGLocalized(@"Search");
	template.barActionTitle = TGLocalized(@"Filter");
	template.emptyTitle = channel
			? TGLocalized(@"No service actions were taken by the channel's subscribers and admins in the last 48 hours.")
			: TGLocalized(@"No service actions were taken by the group's members and admins in the last 48 hours.");
	TGPageViewController *page = [[TGPageViewController alloc] initWithTemplate:template];
	page.hidesBottomBarWhenPushed = YES;
	__weak TGPageViewController *weakPage = page;
	__block NSString *query = @"";
	__block NSSet *off = [NSSet set];
	__block NSArray *adminIds = @[];
	int64_t chatId = self.chatId;
	void (^reload)(void) = ^{
		NSString *asked = query;
		[[TGSettingsStore shared] eventLogForChat:chatId isChannel:channel query:asked
				filters:TGEventLogFilters(off, channel) userIds:adminIds completion:^(NSArray *events){
			TGPageViewController *shown = weakPage;
			if (!shown || ![asked isEqualToString:query])
				return;
			NSMutableArray *rows = [NSMutableArray arrayWithCapacity:events.count];
			for (NSDictionary *event in events) {
				NSString *when = TGAppDate([event[@"date"] doubleValue], NSDateFormatterShortStyle,
						NSDateFormatterShortStyle) ?: @"";
				NSString *detail = [event[@"detail"] length]
						? [NSString stringWithFormat:@"%@ · %@", when, event[@"detail"]] : when;
				NSMutableDictionary *row = [TGSubtitleRow(event[@"title"] ?: @"", detail, nil) mutableCopy];
				if (event[@"swatchColour"]) {
					row[TGRowTitleSwatchLocation] = event[@"swatchLocation"];
					row[TGRowTitleSwatchColour] = event[@"swatchColour"];
				}
				[rows addObject:row];
			}
			shown.sections = rows.count ? @[TGSection(nil, nil, rows)] : @[];
			[shown reloadRows];
		}];
	};
	page.onSearch = ^(NSString *text){
		query = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] ?: @"";
		reload();
	};
	page.onBarAction = ^{
		[weakSelf openEventLogFilterOff:off admins:adminIds channel:channel onApply:^(NSSet *newOff, NSArray *ids){
			off = newOff;
			adminIds = ids;
			reload();
		}];
	};
	[TGPresent openController:page from:self];
	reload();
}

/// Official ChatRecentActionsFilterController: kinds by section, then the
/// admins, then Apply Filter.
- (void)openEventLogFilterOff:(NSSet *)startOff admins:(NSArray *)startAdmins channel:(BOOL)channel
		onApply:(void (^)(NSSet *off, NSArray *adminIds))onApply {
	NSMutableSet *off = [startOff mutableCopy];
	NSMutableSet *picked = [NSMutableSet setWithArray:startAdmins];
	NSArray *admins = self.admins ?: @[];
	__block __weak TGRowsViewController *weakPage = nil;
	__block NSArray *(^build)(void) = nil;
	void (^refresh)(void) = ^{
		weakPage.sections = build();
		[weakPage reloadRows];
	};
	build = ^NSArray *{
		NSMutableArray *rows = [NSMutableArray array];
		NSString *section = nil;
		NSMutableArray *sections = [NSMutableArray array];
		for (NSArray *spec in TGEventLogFilterSpecs(channel)) {
			if (section && ![section isEqualToString:spec[0]]) {
				[sections addObject:TGSection(sections.count ? nil : TGLocalized(@"FILTER ACTIONS BY TYPE"), nil, rows)];
				rows = [NSMutableArray array];
			}
			section = spec[0];
			NSString *title = spec[1];
			[rows addObject:TGCheckRow(TGLocalized(title), nil, ![off containsObject:title], ^{
				if ([off containsObject:title]) [off removeObject:title]; else [off addObject:title];
				refresh();
			})];
		}
		[sections addObject:TGSection(nil, nil, rows)];
		NSMutableArray *people = [NSMutableArray arrayWithObject:
				TGCheckRow(TGLocalized(@"Show Actions by All Admins"), nil, picked.count == 0, ^{
			[picked removeAllObjects];
			refresh();
		})];
		for (NSDictionary *admin in admins) {
			NSNumber *adminId = admin[@"id"];
			NSMutableDictionary *row = TGPeerRow(adminId, admin[@"name"], nil, ^{
				if ([picked containsObject:adminId]) [picked removeObject:adminId]; else [picked addObject:adminId];
				refresh();
			});
			row[TGRowAvatarUser] = @YES;
			if ([picked containsObject:adminId])
				row[TGRowAccessory] = TGRowAccessoryCheck;
			[people addObject:row];
		}
		[sections addObject:TGSection(TGLocalized(@"FILTER ACTIONS BY ADMINS"), nil, people)];
		[sections addObject:TGSection(nil, nil, @[TGActionRow(TGLocalized(@"Apply Filter"), ^{
			onApply(off, picked.allObjects);
			[weakPage.navigationController popViewControllerAnimated:YES];
		})])];
		return sections;
	};
	TGRowsViewController *page = [[TGRowsViewController alloc] initWithPageKind:TGPageKindPicker];
	page.title = TGLocalized(@"Filter");
	page.hidesBottomBarWhenPushed = YES;
	page.sections = build();
	weakPage = page;
	[TGPresent openController:page from:self.navigationController.topViewController];
}

- (void)showStatistics {
#if TG_DEV
	if (TGIsDevChat(self.chatId)){
		TGStatisticsViewController *stats = [[TGStatisticsViewController alloc]
				initWithChatId:self.chatId rows:[TGDevShowcase statisticsRows]];
		stats.hidesBottomBarWhenPushed = YES;
		[self.navigationController pushViewController:stats animated:YES];
		return;
	}
#endif
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] chatStatisticsForChat:self.chatId completion:^(NSArray *rows, NSString *kind){
		(void)kind;
		TGGroupSettingsViewController *me = weakSelf;
		if (!me)
			return;
		if (!rows.count){
			[TGAlertSheet showMessage:TGLocalized(@"An error occurred.") title:nil inView:[me alertHost]];
			return;
		}
		TGStatisticsViewController *stats = [[TGStatisticsViewController alloc]
				initWithChatId:me.chatId rows:rows];
		stats.hidesBottomBarWhenPushed = YES;
		[me.navigationController pushViewController:stats animated:YES];
	}];
}

/// Boosts live on the Statistics screen's second tab, as official.
- (void)showBoosts {
	TGStatisticsViewController *stats = [[TGStatisticsViewController alloc] initWithChatId:self.chatId rows:@[]];
	stats.channel = [self isChannelChat];
	stats.hidesBottomBarWhenPushed = YES;
	[TGPresent openController:stats from:self];
	[stats showBoostsTab];
}

@end
