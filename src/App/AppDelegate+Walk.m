//
// AppDelegate+Walk.m
//
#import "AppDelegate+Walk.h"
#import "TGClient.h"
#import "TGDevScreenRoute.h"
#import "TGPopupMenu.h"
#import "TGSheet.h"
#import "TGProfileStore.h"
#import "TGDevShowcase.h"
#import "TGGroupSettingsViewController.h"
#import "TGGroupSettingsViewControllerInternal.h"
#import "TGMemberListViewController.h"
#import "TGGroupMemberActions.h"
#import "TGQRCode.h"
#import "TGStyle.h"
#import "TGRows.h"

/// AppDelegate+URL's: the tab bar the routes act on, dev mode's when it is up.
@interface AppDelegate (WalkTabs)
- (UITabBarController *)activeTabBarController;
@end

@implementation AppDelegate (Walk)

- (BOOL)tg_handleWalkURL:(NSURL *)url {
#if TG_DEV
	NSString *host = url.host;
	// itglegacy://reset - nothing open over the tabs: no menu, sheet or modal,
	// so a walk step starts from the same place whatever the one before left.
	if ([host isEqualToString:@"reset"]){
		dispatch_async(dispatch_get_main_queue(), ^{
			[TGPopupMenu dismiss];
			[TGSheet dismissOpen];
			UIViewController *root = self.rootViewController ?: self.window.rootViewController;
			if (root.presentedViewController) {
				Class devCls = NSClassFromString(@"TGDevModeViewController");
				if (devCls && [root.presentedViewController isKindOfClass:devCls]) {
					UITabBarController *devTabs = (UITabBarController *)root.presentedViewController;
					if (devTabs.presentedViewController)
						[devTabs dismissViewControllerAnimated:NO completion:nil];
					if (devTabs.selectedIndex < devTabs.viewControllers.count) {
						UINavigationController *nc = devTabs.viewControllers[devTabs.selectedIndex];
						if ([nc isKindOfClass:[UINavigationController class]])
							[nc popToRootViewControllerAnimated:NO];
					}
				} else {
					[root dismissViewControllerAnimated:NO completion:nil];
				}
			}
		});
		return YES;
	}

	// itglegacy://vc/<Class>[/<chat id | @username | current>] - any screen by
	// its class, pushed on the open tab, for the emulator walk (scripts/emu.sh
	// walk). "current" is the chat or profile on top; a username is resolved
	// first, so a public group or channel stands in for one of the account's.
	if ([host isEqualToString:@"vc"]){
		NSArray *parts = [url.path componentsSeparatedByString:@"/"];
		NSString *name = parts.count > 1 ? parts[1] : @"";
		NSString *target = parts.count > 2 ? parts[2] : @"";
		Class cls = TGDevScreenClass(name, [UIViewController class]);
		if ([cls isSubclassOfClass:[UINavigationController class]])
			cls = Nil;                  // a flow, not a screen to push
		if (!cls){
			NSLog(@"vc: no screen named %@", name);
			return YES;
		}
		void (^push)(int64_t, NSString *) = ^(int64_t chatId, NSString *title){
			dispatch_async(dispatch_get_main_queue(), ^{
				UITabBarController *tabs = [self activeTabBarController];
				if (![tabs isKindOfClass:UITabBarController.class])
					return;
				UINavigationController *nc = tabs.viewControllers[tabs.selectedIndex];
				int64_t chat = chatId;
				NSString *chatTitle = title;
				UIViewController *top = nc.topViewController;
				if ([target isEqualToString:@"current"] && [top respondsToSelector:NSSelectorFromString(@"chatId")]){
					chat = [[top valueForKey:@"chatId"] longLongValue];
					chatTitle = top.title;
				}
				UIViewController *screen = TGDevScreenMake(cls, chat, chatTitle);
				if (!screen)
					return;
				screen.hidesBottomBarWhenPushed = YES;
				[nc pushViewController:screen animated:NO];
				NSLog(@"vc: %@ chat %lld", name, chat);
			});
		};
		if ([target hasPrefix:@"@"])
			[[TGClient shared] chatWithUsername:[target substringFromIndex:1] completion:push];
		else
			push(target.longLongValue, nil);
		return YES;
	}
	// itglegacy://secret/<private chat title> - a new secret chat with that
	// person, opened; the profile's Start Secret Chat without the taps.
	if ([host isEqualToString:@"secret"]){
		NSString *title = [[url.path substringFromIndex:MIN(url.path.length, 1)]
				stringByReplacingPercentEscapesUsingEncoding:NSUTF8StringEncoding];
		[[TGClient shared] searchChatsForQuery:title completion:^(NSArray *chats){
			int64_t userId = 0;
			for (NSDictionary *c in chats)
				if ([c[@"id"] longLongValue] > 0 && [c[@"title"] isEqualToString:title])
					userId = [c[@"id"] longLongValue];
			[[TGProfileStore shared] createSecretChatWithUser:userId completion:^(int64_t chatId){
				NSLog(@"secret: chat %lld with %@", chatId, title);
				if (!chatId)
					return;
				UITabBarController *tabs = [self activeTabBarController];
				UINavigationController *nc = tabs.viewControllers[tabs.selectedIndex];
				UIViewController *chat = TGDevScreenMake(NSClassFromString(@"TGChatViewController"), chatId, title);
				chat.hidesBottomBarWhenPushed = YES;
				[nc pushViewController:chat animated:NO];
			}];
		}];
		return YES;
	}
	// itglegacy://devadmin/<settings|admins|banned|rights|invites|joinrequests|qr>
	if ([host isEqualToString:@"devadmin"]) {
		NSString *sub = [[url.path substringFromIndex:MIN(url.path.length, 1)] lowercaseString];
		dispatch_async(dispatch_get_main_queue(), ^{
			UITabBarController *tabs = [self activeTabBarController];
			if (![tabs isKindOfClass:UITabBarController.class]) {
				UIViewController *root = self.rootViewController ?: self.window.rootViewController;
				Class devCls = NSClassFromString(@"TGDevModeViewController");
				if (devCls && [devCls respondsToSelector:@selector(presentFrom:)])
					[devCls performSelector:@selector(presentFrom:) withObject:root];
				tabs = [self activeTabBarController];
			}
			if (![tabs isKindOfClass:UITabBarController.class])
				return;
			if (tabs.presentedViewController)
				[tabs dismissViewControllerAnimated:NO completion:nil];
			UINavigationController *nc = tabs.viewControllers[tabs.selectedIndex];
			[nc popToRootViewControllerAnimated:NO];
			if ([sub isEqualToString:@"admins"]) {
				TGMemberListViewController *list = [[TGMemberListViewController alloc] init];
				list.chatId = kDevChatId;
				list.members = [TGDevShowcase devGroupAdmins];
				list.canAddMembers = NO;
				list.listTitle = @"Administrators";
				list.hidesBottomBarWhenPushed = YES;
				[nc pushViewController:list animated:NO];
			} else if ([sub isEqualToString:@"banned"]) {
				TGMemberListViewController *list = [[TGMemberListViewController alloc] init];
				list.chatId = kDevChatId;
				list.members = [TGDevShowcase devBannedMembers];
				list.canAddMembers = NO;
				list.listTitle = @"Removed Users";
				list.hidesBottomBarWhenPushed = YES;
				[nc pushViewController:list animated:NO];
			} else if ([sub isEqualToString:@"rights"]) {
				[TGGroupMemberActions showAdminRightsEditorForUser:20002
															 named:@"Alice"
															inChat:kDevChatId
															  from:nc.topViewController
														 onChanged:nil];
			} else if ([sub isEqualToString:@"qr"]) {
				NSString *inviteUrl = @"https://t.me/+DevShowcasePrimary";
				UIImage *qr = TGQRCodeImage(inviteUrl, TGMetricLoginQRSize);
				TGRowsViewController *qrPage = [[TGRowsViewController alloc] init];
				qrPage.title = @"QR Code";
				qrPage.sections = @[TGSection(nil, nil, @[TGPageHeaderRow(qr, nil, inviteUrl)])];
				qrPage.hidesBottomBarWhenPushed = YES;
				[nc pushViewController:qrPage animated:NO];
			} else {
				TGGroupSettingsViewController *settings = [[TGGroupSettingsViewController alloc] init];
				settings.chatId = kDevChatId;
				settings.chatTitle = @"LegacyTG Dev Group";
				settings.hidesBottomBarWhenPushed = YES;
				[nc pushViewController:settings animated:NO];
				if ([sub isEqualToString:@"invites"]) {
					dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
						[settings showAllInviteLinks];
					});
				} else if ([sub isEqualToString:@"joinrequests"]) {
					dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
						[settings showJoinRequests];
					});
				}
			}
		});
		return YES;
	}
#endif
	return NO;
}

@end
