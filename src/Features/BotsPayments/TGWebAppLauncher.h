//
// TGWebAppLauncher.h - every way into a bot's Mini App: the profile's button,
// a key under a message, the bot's keyboard, the attachment menu, a t.me link.
//
#import <UIKit/UIKit.h>

/// iOS 9 brought the AES-GCM ciphers Mini App hosts require.
FOUNDATION_EXPORT BOOL TGWebAppTLSAvailable(void);

@interface TGWebAppLauncher : NSObject

/// The bot's main app ("Open App").
+ (void)openMainAppOfBot:(int64_t)botId name:(NSString *)name chat:(int64_t)chatId
		  startParameter:(NSString *)parameter mode:(NSString *)mode from:(UIViewController *)host;
/// t.me/bot/app.
+ (void)openApp:(NSString *)shortName ofBot:(int64_t)botId name:(NSString *)name chat:(int64_t)chatId
 startParameter:(NSString *)parameter mode:(NSString *)mode from:(UIViewController *)host;
/// A key under a message; an empty address is the attachment menu's.
+ (void)openURL:(NSString *)url ofBot:(int64_t)botId name:(NSString *)name chat:(int64_t)chatId
		   from:(UIViewController *)host;
/// A key of the reply keyboard, whose page sends its result to the bot; or,
/// without `button`, the button over inline results.
+ (void)openSimpleURL:(NSString *)url ofBot:(int64_t)botId name:(NSString *)name
			   button:(NSString *)button from:(UIViewController *)host;
/// A game's page (the callback answer of a game key), on the same screen
/// with no terms question, as official opens games.
+ (void)openGuardURL:(NSString *)url title:(NSString *)title ofBot:(int64_t)botId
				from:(UIViewController *)host;
+ (void)openGameURL:(NSString *)url title:(NSString *)title ofBot:(int64_t)botId
			   from:(UIViewController *)host;

@end
