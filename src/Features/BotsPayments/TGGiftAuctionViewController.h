//
// TGGiftAuctionViewController - a gift's auction: what is on offer, who leads,
// and the account's own bid (official GiftAuctionViewScreen and BidScreen).
//
#import "TGRowsViewController.h"

@class TGGiftShopViewController;

@interface TGGiftAuctionViewController : TGRowsViewController
/// `shop` names who the gift is for; nil is this account.
- (instancetype)initWithAuctionId:(NSString *)auctionId shop:(TGGiftShopViewController *)shop;
/// One auction opens as itself, several as a list. Takes TGFlattenGiftAuction rows.
+ (UIViewController *)screenForAuctions:(NSArray *)auctions;
@end
