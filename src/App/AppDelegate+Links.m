//
// AppDelegate+Links.m - tg:// links from Safari and other apps, and the
// sign-in requests a site sends here.
//

#import "AppDelegate.h"
#import "TGClient.h"
#import "TGMessageStore.h"
#import "TGSiteLogin.h"
#import "TGChatViewController.h"
#import "TGPresent.h"

/// A link that arrived before the account was ready.
static NSString *gPendingLink = nil;
static BOOL gReady = NO;

@implementation AppDelegate (Links)

- (BOOL)openTelegramLink:(NSString *)link {
	if (![link.lowercaseString hasPrefix:@"tg:"])
		return NO;
	gPendingLink = [link copy];
	if (gReady && [TGClient shared].authState == TGAuthStateReady)
		[self openPendingLink];
	return YES;
}

- (void)openPendingLink {
	if (!gReady) {
		gReady = YES;
		[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(siteAsksToLogIn:)
				name:TGSiteLoginRequestedNotification object:nil];
	}
	NSString *link = gPendingLink;
	gPendingLink = nil;
	if (!link)
		return;
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] internalLinkType:link completion:^(NSDictionary *type){
		UIViewController *top = [weakSelf shownController];
		if (!top)
			return;
		// Only a link from outside may sign in to a site: official ignores the
		// same link inside a message.
		if ([type[@"@type"] isEqual:@"internalLinkTypeOauth"])
			[TGSiteLogin openRequest:type[@"url"] from:top];
		else
			[TGChatViewController openLink:link from:top];
	}];
}

/// The screen in front, inside whatever navigation it stands in.
- (UIViewController *)shownController {
	UIViewController *vc = [TGPresent topControllerFrom:self.rootViewController ?: self.window.rootViewController];
	for (;;) {
		UIViewController *next = nil;
		if ([vc isKindOfClass:UITabBarController.class])
			next = [(UITabBarController *)vc selectedViewController];
		else if ([vc isKindOfClass:UINavigationController.class])
			next = [(UINavigationController *)vc topViewController];
		if (!next)
			return vc;
		vc = next;
	}
}

- (void)siteAsksToLogIn:(NSNotification *)note {
	NSString *url = note.userInfo[@"url"];
	dispatch_async(dispatch_get_main_queue(), ^{
		UIViewController *top = [self shownController];
		if (top)
			[TGSiteLogin openRequest:url from:top];
	});
}

@end
