//
// TGProfilePhotosViewController.h - every photo a person, group or channel has had,
// as the shared picture grid.
//
#import <UIKit/UIKit.h>
#import "TGRowsViewController.h"

@interface TGProfilePhotosViewController : TGGridRowsViewController

/// A person's photos, or with userId 0 those of the group or channel `chatId`.
- (instancetype)initWithUserId:(int64_t)userId chatId:(int64_t)chatId;

@end
