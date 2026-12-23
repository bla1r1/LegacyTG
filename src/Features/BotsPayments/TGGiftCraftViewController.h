//
// TGGiftCraftViewController.h - Craft Gift: up to four collectibles of one kind
// burnt for the chance of a rarer one (official GiftCraftScreen).
//
#import "TGRowsViewController.h"

@interface TGGiftCraftViewController : TGRowsViewController
/// The gift the craft starts from, a TGFlattenReceivedGift record.
@property (nonatomic, copy) NSDictionary *gift;
@end
