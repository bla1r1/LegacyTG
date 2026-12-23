//
// TGGiftShopViewController - official's "Send a Gift": every gift with its
// price, the form a gift is sent from, and the store of resold ones.
//
#import "TGRowsViewController.h"

@interface TGGiftShopViewController : TGGridRowsViewController
@property (nonatomic, copy) NSString *ownerKind;          // "user" or "chat"
@property (nonatomic, assign) int64_t ownerId;
@property (nonatomic, copy) NSString *ownerName;
@property (nonatomic, copy) NSDictionary *acceptedTypes;  // the profile's acceptedGiftTypes
@end
