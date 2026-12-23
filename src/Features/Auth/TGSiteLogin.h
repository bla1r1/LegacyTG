//
// TGSiteLogin.h - "Log in to example.com" with this Telegram account.
//
#import <UIKit/UIKit.h>

@interface TGSiteLogin : NSObject

/// Asks about the sign-in request behind `url` (official
/// AuthConfirmationScreen): the emoji of the other device where the site
/// wants one, then the site, the device and the place, then the phone number.
+ (void)openRequest:(NSString *)url from:(UIViewController *)host;

/// The page alone, for a request already read.
+ (void)confirm:(NSDictionary *)info url:(NSString *)url code:(NSString *)code from:(UIViewController *)host;

@end
