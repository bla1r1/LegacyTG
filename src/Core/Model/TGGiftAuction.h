//
// TGGiftAuction.h - a gift's auction as the screens read it, and official's
// arithmetic over the sparse bid list (StarGiftsAuctions.swift).
//
#import <Foundation/Foundation.h>

/// giftAuctionState with the gift's own fields beside the state's. Dates are
/// Unix; "bid", "nextBid", "bidDate", "bidOwnerId" and "bidReturned" are there
/// only once the account has bid.
FOUNDATION_EXPORT NSDictionary *TGFlattenGiftAuction(NSDictionary *giftAuctionState);

/// Where a bid stands. `approximate` is YES when TDLib named no bid right
/// above it, so the place is a lower bound.
FOUNDATION_EXPORT NSInteger TGGiftAuctionPlace(NSArray *bidLevels, int64_t bid, NSTimeInterval date, BOOL *approximate);

typedef NS_ENUM(NSInteger, TGGiftBidState) {
	TGGiftBidNone,
	TGGiftBidEarly,     ///< placed before the start
	TGGiftBidWinning,
	TGGiftBidOutbid,
};
FOUNDATION_EXPORT TGGiftBidState TGGiftAuctionBidState(NSDictionary *auction, NSTimeInterval now);

/// "3h 12m left", "auction starts in 04:10"; nil once it is over.
FOUNDATION_EXPORT NSString *TGGiftAuctionTimer(NSDictionary *auction, NSTimeInterval now);

/// Official's table: rows of @[title, value]; a number is a Unix date.
FOUNDATION_EXPORT NSArray *TGGiftAuctionTable(NSDictionary *auction, NSTimeInterval now);

FOUNDATION_EXPORT BOOL TGGiftAuctionEnded(NSDictionary *auction, NSTimeInterval now);
