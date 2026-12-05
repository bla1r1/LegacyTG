//
// TGEditPeerViewController.h - the Edit of somebody else's profile: a contact's
// name, the note and photo only this account sees, or the record of a bot the
// account owns.
//
#import <UIKit/UIKit.h>
#import "TGRowsViewController.h"

@interface TGEditPeerViewController : TGRowsViewController

- (instancetype)initWithUserId:(int64_t)userId;

@end
