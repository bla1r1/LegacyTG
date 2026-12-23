//
// TGGiftShopLogic.h - what a tap on a gift in "Send a Gift" does, by official's
// rules (GiftOptionsScreen).
//
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, TGGiftTap) {
	TGGiftTapSend,      ///< the form with a message
	TGGiftTapStore,     ///< sold out here, resold by its owners
	TGGiftTapSoldOut,
	TGGiftTapLimit,     ///< this account has sent all it may
	TGGiftTapAuction,
};

/// `gift` is a row of -availableGiftsWithCompletion:. A channel is not sent a
/// gift of a limited edition, only a resold one.
static inline TGGiftTap TGGiftTapFor(NSDictionary *gift, BOOL toChannel) {
	BOOL resold = [gift[@"resaleCount"] integerValue] > 0;
	BOOL spent = [gift[@"hasUserLimit"] boolValue] && [gift[@"userRemaining"] integerValue] == 0;
	if (spent && !resold)
		return TGGiftTapLimit;
	if ([gift[@"isAuction"] boolValue] && !resold)
		return TGGiftTapAuction;
	if ([gift[@"isLimited"] boolValue] &&
			([gift[@"overallRemaining"] integerValue] == 0 || spent || toChannel))
		return resold ? TGGiftTapStore : TGGiftTapSoldOut;
	return TGGiftTapSend;
}

/// "All Gifts" or "Collectibles": the sold-out ones their owners resell.
/// Birthday gifts go first on a birthday; what the receiver does not accept is
/// left out, except a limited gift that can still be bought as a unique one.
static inline NSArray *TGGiftShopRows(NSArray *gifts, BOOL collectibles, NSDictionary *accepted) {
	NSMutableArray *rows = [NSMutableArray array];
	for (NSDictionary *gift in gifts){
		BOOL limited = [gift[@"isLimited"] boolValue];
		BOOL resold = [gift[@"resaleCount"] integerValue] > 0;
		if (collectibles && !resold)
			continue;
		if (accepted.count){
			BOOL plain = [accepted[limited ? @"limitedGifts" : @"unlimitedGifts"] boolValue];
			BOOL unique = [accepted[@"upgradedGifts"] boolValue] &&
					(resold || [gift[@"upgradeStarCount"] longLongValue] > 0);
			if (!plain && !unique)
				continue;
		}
		[rows addObject:gift];
	}
	return rows;
}
