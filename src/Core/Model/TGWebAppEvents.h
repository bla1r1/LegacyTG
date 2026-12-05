//
// TGWebAppEvents.h - what a Mini App says to its client and how it is answered.
// The page posts (event, JSON) pairs; the client calls receiveEvent back.
//
#import <Foundation/Foundation.h>

/// Puts TelegramWebviewProxy into the page. Safe to run again and again: the
/// web view has no hook before the page's own scripts, so it is repeated while
/// the page loads.
FOUNDATION_EXPORT NSString *const TGWebAppBridgeScript;
/// Takes everything the page has posted since the last call, as JSON.
FOUNDATION_EXPORT NSString *const TGWebAppDrainScript;
/// The scheme the page pokes to say there is something to take.
FOUNDATION_EXPORT NSString *const TGWebAppScheme;

/// The drained queue as @{name, data}, anything malformed left out.
FOUNDATION_EXPORT NSArray *TGWebAppEventsFromQueue(NSString *json);
/// The script that hands `name` and `data` to the page.
FOUNDATION_EXPORT NSString *TGWebAppReceiveScript(NSString *name, NSDictionary *data);
/// theme_params out of the address Telegram built, nil when it has none.
FOUNDATION_EXPORT NSDictionary *TGWebAppThemeParams(NSString *url);
/// @{name, data} refusing a request this client does not serve, so the page
/// is not left waiting for an answer; nil when it expects none.
FOUNDATION_EXPORT NSDictionary *TGWebAppRefusal(NSString *event, NSDictionary *data);
/// The buttons of web_app_open_popup as @{id, title}: at most three, with
/// Telegram's own words for ok, close and cancel.
FOUNDATION_EXPORT NSArray *TGWebAppPopupButtons(NSDictionary *data);
/// "#rrggbb" to 0xRRGGBB, -1 for anything else.
FOUNDATION_EXPORT long TGWebAppColour(id value);
