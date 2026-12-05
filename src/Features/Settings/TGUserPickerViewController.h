//
// TGUserPickerViewController.h - contact picker for privacy exception lists.
//
#import <UIKit/UIKit.h>
#import "TGRowsViewController.h"

@interface TGUserPickerViewController : TGRowsViewController

- (instancetype)initWithSelectedUserIds:(NSSet *)userIds title:(NSString *)title;

/// The most people that can be ticked, 0 for no limit, and what the next tap says.
@property (nonatomic, assign) NSUInteger maxCount;
@property (nonatomic, copy) NSString *maxCountText;

@property (nonatomic, copy) void (^onDone)(NSSet *selectedUserIds);

@end
