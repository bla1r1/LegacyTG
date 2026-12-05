//
// TGWebAppLauncher.h - every way into a bot's Mini App: the profile's button,
// a key under a message, the bot's keyboard, the attachment menu, a t.me link.
//
#import <UIKit/UIKit.h>

@interface TGWebAppLauncher : NSObject

/// The bot's main app ("Open App").
+ (void)openMainAppOfBot:(int64_t)botId name:(NSString *)name chat:(int64_t)chatId
		  startParameter:(NSString *)parameter from:(UIViewController *)host;
/// t.me/bot/app.
+ (void)openApp:(NSString *)shortName ofBot:(int64_t)botId name:(NSString *)name chat:(int64_t)chatId
 startParameter:(NSString *)parameter from:(UIViewController *)host;
/// A key under a message; an empty address is the attachment menu's.
+ (void)openURL:(NSString *)url ofBot:(int64_t)botId name:(NSString *)name chat:(int64_t)chatId
		   from:(UIViewController *)host;
/// A key of the reply keyboard, whose page sends its result to the bot; or,
/// without `button`, the button over inline results.
+ (void)openSimpleURL:(NSString *)url ofBot:(int64_t)botId name:(NSString *)name
			   button:(NSString *)button from:(UIViewController *)host;

@end
