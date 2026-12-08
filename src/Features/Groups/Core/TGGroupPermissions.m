#import "TGGroupSettingsViewController.h"
#import "TGLocalization.h"
#import "TGTheme.h"
#import "TGStyle.h"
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
#import "TGGroupStore.h"
#import "TGMessageStore.h"
#import "TGPresent.h"
#import "TGUIFormat.h"
#import "TGDevShowcase.h"
#import "TGRows.h"
#import "TGRowsViewController.h"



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





@implementation TGGroupSettingsViewController (TGGroupPermissions)

#pragma mark - permissions and behaviour

- (void)choosePermissions {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:@[@"All", @"Messages", @"Read-Only Mode"]
						title:@"Permissions"
			 destructiveIndex:-1
					   inView:[self alertHost]
					 onChoice:^(NSInteger index){
		NSString *preset = index == 0 ? @"all" : (index == 1 ? @"text" : @"read");
		[[TGGroupStore shared] setChatPermissionsFromPreset:preset
												 inChat:weakSelf.chatId
											  completion:^(BOOL ok){
			TGGroupSettingsViewController *me = weakSelf;
			if (!ok){
				[TGAlertSheet showMessage:@"An error occurred."
										  title:@"Permissions" inView:[me alertHost]];
				return;
			}
			[me load];
		}];
	}];
}

- (void)chooseSlowMode {
	NSArray *titles = @[@"Off",
						TGLocalizedPluralValue(@"%@ second", @"%@ seconds", @"5", 5),
						TGLocalizedPluralValue(@"%@ second", @"%@ seconds", @"10", 10),
						TGLocalizedPluralValue(@"%@ second", @"%@ seconds", @"30", 30),
						TGLocalizedPluralValue(@"%@ minute", @"%@ minutes", @"1", 1),
						TGLocalizedPluralValue(@"%@ minute", @"%@ minutes", @"5", 5),
						TGLocalizedPluralValue(@"%@ minute", @"%@ minutes", @"15", 15),
						TGLocalizedPluralValue(@"%@ hour", @"%@ hours", @"1", 1)];
	static const NSInteger seconds[] = {0, 5, 10, 30, 60, 300, 900, 3600};
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:titles title:@"Slow Mode" destructiveIndex:-1
					   inView:[self alertHost] onChoice:^(NSInteger index){
		[[TGMessageStore shared] setSlowModeDelayForChat:weakSelf.chatId
										   seconds:seconds[index]
										completion:^(BOOL ok){
			TGGroupSettingsViewController *me = weakSelf;
			if (!ok){
				[TGAlertSheet showMessage:@"An error occurred."
									title:@"Slow Mode" inView:[me alertHost]];
				return;
			}
			NSMutableDictionary *changed = [me.groupInfo mutableCopy];
			changed[@"slow_mode_delay"] = @(seconds[index]);
			me.groupInfo = changed;
			[me rebuild];
		}];
	}];
}

- (void)confirmBroadcast {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:@"Broadcast groups can have over %@ members, but only admins can send messages in them."
						title:@"Convert to Broadcast Group"
					   action:@"Convert"
				  destructive:YES
					   inView:[self alertHost]
					onConfirm:^{
		[[TGGroupStore shared] convertSupergroupToBroadcastInChat:weakSelf.chatId
				completion:^(BOOL ok, NSString *error){
			TGGroupSettingsViewController *me = weakSelf;
			if (!ok){
				[me showRefusal:error title:@"Broadcast Group"];
				return;
			}
			NSMutableDictionary *changed = [me.settings mutableCopy];
			changed[@"isBroadcast"] = @YES;
			me.settings = changed;
			[me rebuild];
		}];
	}];
}

/// Official InviteRequestsController: each request with the bio and the
/// day it came, Add to Group or Dismiss.
- (void)showJoinRequests {
	__weak typeof(self) weakSelf = self;
	__block NSArray *requests = @[];
	TGRowsViewController *page = [self openPage:TGLocalized(@"Member Requests") build:^NSArray *{
		NSMutableArray *rows = [NSMutableArray array];
		for (NSDictionary *request in requests) {
			NSDictionary *captured = request;
			NSString *bio = [request[@"bio"] isKindOfClass:NSString.class] ? request[@"bio"] : @"";
			double date = [request[@"date"] doubleValue];
			NSString *when = date > 0 ? TGAppDate(date, NSDateFormatterShortStyle, NSDateFormatterNoStyle) : nil;
			NSMutableDictionary *row = TGPeerRow(request[@"id"], request[@"name"] ?: TGLocalized(@"Member"),
					bio.length ? bio : nil, ^{ [weakSelf joinRequestTapped:captured]; });
			row[TGRowAvatarUser] = @YES;
			if (when)
				row[TGRowAccessory] = when;
			[rows addObject:row];
		}
		return rows.count ? @[TGSection(nil, nil, rows)] : @[];
	}];
	page.emptyTitle = TGLocalized(@"No Member Requests");
	page.emptySubtitle = TGLocalized(@"You have no pending requests to join the group.");
	self.requestsRefresh = ^(NSArray *fresh){
		requests = fresh ?: @[];
		if (weakSelf.pageRefresh)
			weakSelf.pageRefresh();
	};
	[self reloadJoinRequests];
}

- (void)reloadJoinRequests {
	__weak typeof(self) weakSelf = self;
#if TG_DEV
	if (TGIsDevChat(self.chatId)) {
		if (self.requestsRefresh)
			self.requestsRefresh([TGDevShowcase devJoinRequests]);
		return;
	}
#endif
	[[TGMessageStore shared] joinRequestsForChat:self.chatId completion:^(NSArray *requests){
		if (weakSelf.requestsRefresh)
			weakSelf.requestsRefresh(requests);
	}];
}

- (void)joinRequestTapped:(NSDictionary *)request {
	__weak typeof(self) weakSelf = self;
	int64_t userId = [request[@"id"] longLongValue];
	[TGPresent showMenuTitles:@[TGLocalized(@"Add to Group"), TGLocalized(@"Dismiss")] destructiveIndex:1
			fromView:nil onController:self.navigationController.topViewController onChoice:^(NSInteger index){
		TGGroupSettingsViewController *me = weakSelf;
		[[TGMessageStore shared] processJoinRequest:userId inChat:me.chatId approve:index == 0];
		UIViewController *top = me.navigationController.topViewController;
		if (index == 0 && [top isKindOfClass:TGRowsViewController.class])
			[(TGRowsViewController *)top toast:TGLocalizedFormat(@"%@ has been added to the group.", request[@"name"] ?: @"")];
		me.joinRequestCount = MAX(0, me.joinRequestCount - 1);
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
			[weakSelf reloadJoinRequests];
		});
	}];
}

/// The group's welcome messages as a page: each one to edit or swipe
/// away, Create a Welcome Message, Delete All. Text is what this client
/// composes; media stays TDLib-side.
- (void)showWelcomeMessages {
	__weak typeof(self) weakSelf = self;
	int64_t chatId = self.chatId;
	__block NSArray *welcomes = @[];
	void (^reload)(void) = ^{
#if TG_DEV
		if (TGIsDevChat(chatId)) {
			welcomes = @[@{@"id" : @1, @"text" : @"Welcome to the LegacyTG dev group! Read the pinned message first."}];
			if (weakSelf.pageRefresh)
				weakSelf.pageRefresh();
			return;
		}
#endif
		[[TGGroupStore shared] welcomeMessagesOfChat:chatId completion:^(NSArray *fresh){
			welcomes = fresh ?: @[];
			if (weakSelf.pageRefresh)
				weakSelf.pageRefresh();
		}];
	};
	void (^failed)(BOOL) = ^(BOOL ok){
		if (!ok)
			[TGAlertSheet showMessage:TGLocalized(@"An error occurred.") title:TGLocalized(@"Welcome Message")
					inView:[weakSelf alertHost]];
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), reload);
	};
	[self openPage:TGLocalized(@"Welcome Message") build:^NSArray *{
		NSMutableArray *rows = [NSMutableArray arrayWithObject:TGAddRow(TGLocalized(@"Create a Welcome Message"), ^{
			[TGAlertSheet showInput:TGLocalized(@"Create a Welcome Message") message:nil
					placeholder:TGLocalized(@"Welcome Message") text:nil action:TGLocalized(@"Add")
					inView:[weakSelf alertHost] onSubmit:^(NSString *typed){
				[[TGGroupStore shared] addWelcomeMessageToChat:chatId text:typed completion:failed];
			}];
		})];
		for (NSDictionary *welcome in welcomes) {
			int64_t welcomeId = [welcome[@"id"] longLongValue];
			NSString *text = [welcome[@"text"] length] ? welcome[@"text"] : TGLocalized(@"No text");
			NSMutableDictionary *row = [TGTapRow(text, nil, ^{
				[TGAlertSheet showInput:TGLocalized(@"Welcome Message") message:nil
						placeholder:TGLocalized(@"Welcome Message") text:welcome[@"text"] action:TGLocalized(@"Save")
						inView:[weakSelf alertHost] onSubmit:^(NSString *typed){
					[[TGGroupStore shared] setWelcomeMessage:welcomeId inChat:chatId text:typed completion:failed];
				}];
			}) mutableCopy];
			row[TGRowSwipeTitle] = TGLocalized(@"Delete");
			row[TGRowSwipe] = ^{
				[[TGGroupStore shared] deleteWelcomeMessage:welcomeId inChat:chatId];
				failed(YES);
			};
			[rows addObject:row];
		}
		NSMutableArray *sections = [NSMutableArray arrayWithObject:TGSection(nil, nil, rows)];
		if (welcomes.count)
			[sections addObject:TGSection(nil, nil, @[TGRedRow(TGLocalized(@"Delete All"), ^{
				[TGAlertSheet showConfirm:TGLocalized(@"Delete All") title:TGLocalized(@"Welcome Message")
						action:TGLocalized(@"Delete All") destructive:YES inView:[weakSelf alertHost] onConfirm:^{
					[[TGGroupStore shared] clearAllWelcomeMessagesInChat:chatId];
					failed(YES);
				}];
			})])];
		return sections;
	}];
	reload();
}


@end
