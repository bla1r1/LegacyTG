//
// TGUsernameSettingsViewController.h - the account's usernames: the editable
// one, which names are switched on, and the order they appear in.
//
#import <UIKit/UIKit.h>
#import "TGRowsViewController.h"

@interface TGUsernameSettingsViewController : TGRowsViewController
/// An owned bot's links instead of the account's.
@property (nonatomic, assign) int64_t botUserId;
@end
