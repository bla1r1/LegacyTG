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
#import "TGListViewController.h"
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
	if ([action isEqualToString:@"name"])         { [self editName]; return; }
	if ([action isEqualToString:@"description"])  { [self editDescription]; return; }
	if ([action isEqualToString:@"invite"])       { [self showInviteLink]; return; }
	if ([action isEqualToString:@"tab"])          { [self chooseMainTab]; return; }
	if ([action isEqualToString:@"upgrade"])      { [self confirmUpgrade]; return; }
	if ([action isEqualToString:@"addMembers"])   { [self addMembers]; return; }
	if ([action isEqualToString:@"findMember"])   { [self findMember]; return; }
	if ([action isEqualToString:@"members"])      { [self showMembersList]; return; }
	if ([action isEqualToString:@"administrators"]){ [self showAdministratorsList]; return; }
	if ([action isEqualToString:@"removedUsers"]) { [self showRemovedUsersList]; return; }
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
/// each - the sentence, then when and what changed.
- (void)showRecentActions {
	__weak typeof(self) weakSelf = self;
	BOOL channel = [self isChannelChat];
	[[TGSettingsStore shared] eventLogForChat:self.chatId isChannel:channel completion:^(NSArray *events){
		TGGroupSettingsViewController *me = weakSelf;
		if (!me)
			return;
		NSMutableArray *rows = [NSMutableArray arrayWithCapacity:events.count];
		for (NSDictionary *event in events){
			NSString *when = TGAppDate([event[@"date"] doubleValue], NSDateFormatterShortStyle,
					NSDateFormatterShortStyle) ?: @"";
			NSString *detail = [event[@"detail"] length]
					? [NSString stringWithFormat:@"%@ · %@", when, event[@"detail"]] : when;
			NSMutableDictionary *row = [@{@"title" : event[@"title"] ?: @"", @"detail" : detail}
					mutableCopy];
			if (event[@"swatchColour"]){
				row[TGRowTitleSwatchLocation] = event[@"swatchLocation"];
				row[TGRowTitleSwatchColour] = event[@"swatchColour"];
			}
			[rows addObject:row];
		}
		TGListViewController *list = [[TGListViewController alloc] init];
		list.listTitle = TGLocalized(@"Recent Actions");
		list.rows = rows;
		list.emptyText = channel
				? TGLocalized(@"No service actions were taken by the channel's subscribers and admins in the last 48 hours.")
				: TGLocalized(@"No service actions were taken by the group's members and admins in the last 48 hours.");
		list.offersCopy = YES;
		list.hidesBottomBarWhenPushed = YES;
		[me.navigationController pushViewController:list animated:YES];
	}];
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
			[TGAlertSheet showMessage:TGLocalized(@"An error occurred.") title:nil inView:me.view];
			return;
		}
		TGStatisticsViewController *stats = [[TGStatisticsViewController alloc]
				initWithChatId:me.chatId rows:rows];
		stats.hidesBottomBarWhenPushed = YES;
		[me.navigationController pushViewController:stats animated:YES];
	}];
}

- (void)showBoosts {
	__weak typeof(self) weakSelf = self;
	[[TGStarsStore shared] chatBoostStatusForChat:self.chatId completion:^(NSDictionary *status, NSString *error){
		TGGroupSettingsViewController *me = weakSelf;
		if (!me)
			return;
		if (!status){
			[me showRefusal:error title:TGLocalized(@"Boosts")];
			return;
		}
		NSMutableArray *rows = [NSMutableArray array];
		[rows addObject:@{@"title" : TGLocalized(@"Level"),
						  @"detail" : [NSString stringWithFormat:@"%@", status[@"level"] ?: @0]}];
		[rows addObject:@{@"title" : TGLocalized(@"Boosts"),
						  @"detail" : [NSString stringWithFormat:@"%@ / %@",
								  status[@"boostCount"] ?: @0,
								  status[@"nextLevelBoostCount"] ?: @0]}];
		[rows addObject:@{@"title" : TGLocalized(@"Premium Members"),
						  @"detail" : [NSString stringWithFormat:@"%@", status[@"premiumMemberCount"] ?: @0]}];
		NSString *boostUrl = status[@"boostUrl"];
		if (boostUrl.length)
			[rows addObject:@{@"title" : TGLocalized(@"Boost Link"),
							  @"detail" : boostUrl}];
		TGListViewController *list = [[TGListViewController alloc] init];
		list.listTitle = TGLocalized(@"Boosts");
		list.rows = rows;
		list.offersCopy = YES;
		list.hidesBottomBarWhenPushed = YES;
		[me.navigationController pushViewController:list animated:YES];
	}];
}

@end
