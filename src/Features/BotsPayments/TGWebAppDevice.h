//
// TGWebAppDevice.h - the parts of the phone a Mini App may ask for: where it is,
// the owner's finger, the phone number, permission to write, and its device
// and secure storage. Location and biometry are asked about once and can be
// taken back on the bot's profile ("Allow Access To").
//
#import <UIKit/UIKit.h>

@interface TGWebAppDevice : NSObject

- (instancetype)initWithBot:(int64_t)botId name:(NSString *)name;

/// YES when `event` is one of these; `reply` then gets the answer's name and
/// body once, perhaps after a question over `view`.
- (BOOL)handleEvent:(NSString *)event data:(NSDictionary *)data inView:(UIView *)view
			  reply:(void (^)(NSString *name, NSDictionary *data))reply;

@end
