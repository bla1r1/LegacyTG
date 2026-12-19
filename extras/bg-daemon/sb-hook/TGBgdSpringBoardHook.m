//
// TGBgdSpringBoardHook.m - Optional MobileSubstrate helper loaded into SpringBoard.
//
// Listens for Darwin notifications posted by tg-bgd and wakes LegacyTG on
// incoming calls across iOS 6-12 without private SDK headers or Logos.
//
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>

static CFStringRef const kTGIncomingCallNote = CFSTR("org.legacy.itg.bgd.incoming_call");
static CFStringRef const kTGIncomingMsgNote  = CFSTR("org.legacy.itg.bgd.message");
static NSString *const kTGAppBundleId        = @"org.legacy.itg";

typedef int (*SBSLaunchFn)(CFStringRef identifier, Boolean suspended);

static void TGLaunchApp(void) {
	dispatch_async(dispatch_get_main_queue(), ^{
		// iOS 6-7: SpringBoardServices launcher (resolved dynamically to avoid private headers).
		static SBSLaunchFn sbsLaunch = NULL;
		static dispatch_once_t once;
		dispatch_once(&once, ^{
			void *h = dlopen("/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices",
			                 RTLD_LAZY | RTLD_LOCAL);
			if (h)
				sbsLaunch = (SBSLaunchFn)dlsym(h, "SBSLaunchApplicationWithIdentifier");
		});
		if (sbsLaunch) {
			sbsLaunch((__bridge CFStringRef)kTGAppBundleId, false);
			return;
		}
		// iOS 8-12 fallback: LaunchServices workspace.
		Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
		SEL defaultSel = NSSelectorFromString(@"defaultWorkspace");
		SEL openSel = NSSelectorFromString(@"openApplicationWithBundleID:");
		if (wsCls && [wsCls respondsToSelector:defaultSel]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
			id ws = [wsCls performSelector:defaultSel];
			if (ws && [ws respondsToSelector:openSel])
				[ws performSelector:openSel withObject:kTGAppBundleId];
#pragma clang diagnostic pop
		}
	});
}

static void TGDarwinCallback(CFNotificationCenterRef center,
                             void *observer,
                             CFStringRef name,
                             const void *object,
                             CFDictionaryRef userInfo) {
	(void)center; (void)observer; (void)object; (void)userInfo;
	if (!name)
		return;
	if (CFStringCompare(name, kTGIncomingCallNote, 0) == kCFCompareEqualTo) {
		NSLog(@"[TGBgdSBHook] incoming call signal - launching %@", kTGAppBundleId);
		TGLaunchApp();
	} else if (CFStringCompare(name, kTGIncomingMsgNote, 0) == kCFCompareEqualTo) {
		// Message banner delivery is left to the active notification path / future BulletinBoard hook.
		NSLog(@"[TGBgdSBHook] incoming message signal received");
	}
}

__attribute__((constructor))
static void TGBgdSBHookInit(void) {
	@autoreleasepool {
		CFNotificationCenterRef darwin = CFNotificationCenterGetDarwinNotifyCenter();
		CFNotificationCenterAddObserver(darwin, NULL, TGDarwinCallback,
		                                kTGIncomingCallNote, NULL,
		                                CFNotificationSuspensionBehaviorDeliverImmediately);
		CFNotificationCenterAddObserver(darwin, NULL, TGDarwinCallback,
		                                kTGIncomingMsgNote, NULL,
		                                CFNotificationSuspensionBehaviorDeliverImmediately);
		NSLog(@"[TGBgdSBHook] loaded in SpringBoard");
	}
}
