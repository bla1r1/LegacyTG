//
// TGWebAppAccess.h - what a bot's Mini App was allowed on this device. Telegram
// keeps no such record, so each account keeps its own, as official does.
//
#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

extern NSString *const TGWebAppAccessLocation;
extern NSString *const TGWebAppAccessBiometry;

/// nil until the bot has asked, then whether it may.
NSNumber *TGWebAppAccess(NSInteger account, int64_t botId, NSString *kind);
void TGSetWebAppAccess(NSInteger account, int64_t botId, NSString *kind, BOOL allowed);

/// The body of location_checked and the first half of biometry_info_received.
NSDictionary *TGWebAppAccessState(NSNumber *access, BOOL available);

#ifdef __cplusplus
}
#endif
