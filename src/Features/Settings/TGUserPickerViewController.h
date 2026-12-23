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

/// A user type ticked over the people ("Premium Users"); none when nil.
@property (nonatomic, copy) NSString *categoryTitle;
@property (nonatomic, assign) BOOL categorySelected;

/// Groups are offered under the people; their ids are negative.
@property (nonatomic, assign) BOOL offersGroups;

@property (nonatomic, copy) void (^onDone)(NSSet *selectedUserIds);

@end
