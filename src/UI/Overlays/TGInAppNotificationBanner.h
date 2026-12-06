//
// TGInAppNotificationBanner.h - in-app notification banner for incoming messages.
//
#import <UIKit/UIKit.h>

@interface TGInAppNotificationBanner : UIView

+ (void)showForChatId:(int64_t)chatId
                title:(NSString *)title
                 text:(NSString *)text
               avatar:(UIImage *)avatar
             onTapped:(void (^)(int64_t chatId))onTapped;

+ (void)dismissCurrentAnimated:(BOOL)animated;

/// The in-app alert without a banner, or beside one.
+ (void)playSound:(BOOL)sound vibrate:(BOOL)vibrate;

/// The chat's photo once it has loaded; the banner showed initials until then.
/// Ignored unless the banner up is still that chat's.
+ (void)setAvatar:(UIImage *)avatar forChatId:(int64_t)chatId;

@end
