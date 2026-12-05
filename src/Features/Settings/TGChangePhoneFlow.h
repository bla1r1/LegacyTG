//
// TGChangePhoneFlow.h - Change Number: what moves with the account, the new
// number, then the code Telegram sends to it. The old number keeps working
// until the code is checked.
//
#import <UIKit/UIKit.h>

@interface TGChangePhoneFlow : NSObject

+ (void)startFrom:(UIViewController *)host changed:(void (^)(void))changed;

@end
