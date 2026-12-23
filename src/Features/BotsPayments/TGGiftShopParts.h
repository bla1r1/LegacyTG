//
// TGGiftShopParts.h - what the shop and the auction share: the form a gift is
// sent from and the store of resold ones.
//
#import "TGGiftShopViewController.h"

FOUNDATION_EXPORT NSString *TGGiftStars(int64_t count);
/// Official copy without its bold marks.
FOUNDATION_EXPORT NSString *TGGiftPlain(NSString *marked);

@interface TGGiftSendViewController : TGRowsViewController
@property (nonatomic, strong) TGGiftShopViewController *shop;
@property (nonatomic, copy) NSDictionary *gift;
/// An auction's form: the button places a bid and the block takes over.
@property (nonatomic, copy) void (^onBid)(TGGiftSendViewController *form, NSString *text, BOOL hidesName);
@end

@interface TGGiftStoreViewController : TGGridRowsViewController
@property (nonatomic, strong) TGGiftShopViewController *shop;
@property (nonatomic, copy) NSDictionary *gift;
@end
