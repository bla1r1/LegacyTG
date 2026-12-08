//
// TGBrowserViewController.h - In-app web browser (official BrowserScreen).
// Uses TGWebTLSProtocol (OpenSSL 1.1.1w TLS 1.2/1.3) on iOS 6-8 and the
// system TLS stack on iOS 9+.
//
#import "TGViewController.h"

@interface TGBrowserViewController : TGViewController

/// Optional callback when the page navigates to a Telegram (tg:// or t.me) link.
@property (nonatomic, copy) void (^onTelegramLink)(NSString *url);

- (instancetype)initWithURL:(NSURL *)url title:(NSString *)title;
/// Tab-bar mode: editable URL/search bar in the navigation bar, no Close button.
- (instancetype)initForTab;

/// User preference from Settings > Data and Storage > Web Browser.
/// Defaults to YES (Telegram in-app browser).
+ (BOOL)useInAppBrowser;
+ (void)setUseInAppBrowser:(BOOL)useInApp;

/// Open `url` in TGBrowserViewController if `useInAppBrowser` is YES and the
/// scheme is http/https; otherwise fall back to Safari via TGOpenSafeExternalURL.
+ (void)openURL:(NSURL *)url from:(UIViewController *)host;

/// Always open `url` inside TGBrowserViewController (used for card payment
/// forms and links whose TDLib webBrowserType is inApp).
+ (void)openURLInApp:(NSURL *)url title:(NSString *)title from:(UIViewController *)host;

/// Delete all in-app browser cookies, URL cache, and idle TLS connections.
+ (void)clearBrowserCookies;

@end
