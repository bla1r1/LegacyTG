//
// TGNewContactViewController - a new contact: first name, last name, phone.
//
#import <UIKit/UIKit.h>
#import "TGRowsViewController.h"

@interface TGNewContactViewController : TGRowsViewController

/// Where the fields start, when the chat adds a name it already knows.
/// Set before the view loads.
@property (nonatomic, copy) NSString *first;
@property (nonatomic, copy) NSString *last;
@property (nonatomic, copy) NSString *phone;

/// Somebody Telegram already knows: the form asks for the name alone and adds
/// them by id, whether or not their number is visible.
@property (nonatomic, assign) int64_t userId;

/// A profile whose owner hides their number from this account
/// (need_phone_number_privacy_exception) offers "Share My Phone Number",
/// on by default, under the fields (official NewContactScreen
/// shareViaException). `shareName` fills its footer.
@property (nonatomic, assign) BOOL offersPhoneShare;
@property (nonatomic, copy) NSString *shareName;

@end
