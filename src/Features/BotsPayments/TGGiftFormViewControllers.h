//
// TGGiftFormViewControllers.h - the two forms behind the gift page: Upgrade
// Gift and Offer to Buy.
//
#import "TGRowsViewController.h"

@interface TGGiftUpgradeViewController : TGRowsViewController
@property (nonatomic, copy) NSDictionary *gift;
/// The collectible the gift turned into, a TGFlattenReceivedGift record.
@property (nonatomic, copy) void (^onUpgraded)(NSDictionary *gift);
@end

@interface TGGiftOfferViewController : TGRowsViewController
@property (nonatomic, copy) NSDictionary *gift;
@end
