//
// LegacyTG - Telegram client for legacy iOS
// Copyright (C) 2026 Blair <dimazzzzz342@gmail.com>
// Licensed under GNU General Public License v3.0
//

#import <UIKit/UIKit.h>

@class TGLoginViewController;

@interface AppDelegate : UIResponder <UIApplicationDelegate>

@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) UIViewController *rootViewController;
@property (nonatomic, strong) TGLoginViewController *loginVC;

@property (nonatomic, copy) NSString *currentPhoneNumber;
@property (nonatomic, assign) BOOL showNotifications;
@property (nonatomic, assign) FILE *log;

+ (AppDelegate *)sharedDelegate;
+ (void)openChatWithId:(int64_t)chatId;
+ (void)purgeMemoryCaches;

- (void)showMainUI;
- (void)showLoginUI;
- (void)showMessage:(NSString *)message;

@end

@interface AppDelegate (Links)

/// Follows a tg:// link from outside, once the account is signed in. NO for
/// any other scheme.
- (BOOL)openTelegramLink:(NSString *)link;
/// The account is ready: the link that waited for it opens.
- (void)openPendingLink;

@end
