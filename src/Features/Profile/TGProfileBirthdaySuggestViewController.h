//
// TGProfileBirthdaySuggestViewController - suggest a birthday to another user.
//
#import <UIKit/UIKit.h>
#import "TGViewController.h"

@interface TGProfileBirthdaySuggestViewController : TGViewController

@property (nonatomic, assign) int64_t userId;
/// The first name, for the title.
@property (nonatomic, copy) NSString *name;

@end
