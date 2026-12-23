//
// TGGiftActions.h - what can be done with a gift from its page, and what a
// craft gives. Takes and returns TGFlattenReceivedGift records.
//
#import <Foundation/Foundation.h>

/// The ⋯ menu of official's GiftViewScreen, in its order: "copyLink", "share",
/// "craft", "offer", "theme", "transfer" for a collectible, "delete" for a
/// gift that can be deleted. `myId` is the reader.
FOUNDATION_EXPORT NSArray *TGGiftMenuKeys(NSDictionary *gift, int64_t myId);

/// The gift belongs to a channel the reader runs (StarGiftId "chat_saved").
FOUNDATION_EXPORT BOOL TGGiftIsChannels(NSDictionary *gift);

/// What the upgrade costs now: 0 when the sender paid for it, else the last
/// price that has begun, else the gift's own.
FOUNDATION_EXPORT int64_t TGGiftUpgradeCost(NSDictionary *gift, NSArray *nextPrices, NSTimeInterval now);

/// The chance of a craft from these gifts, in percent.
FOUNDATION_EXPORT NSInteger TGGiftCraftChance(NSArray *gifts);

/// One sentence per backdrop and symbol of the gifts: the chance the crafted
/// gift keeps it. `probabilities` is giftsForCrafting's list by gift count.
FOUNDATION_EXPORT NSArray *TGGiftCraftAttributeLines(NSArray *gifts, NSArray *probabilities);

/// craftGift's answer: "gift" on success, else "title" and "text"; "until" is
/// the day a gift that is too early can be crafted, for the text's %@.
FOUNDATION_EXPORT NSDictionary *TGGiftCraftOutcome(NSDictionary *result, NSInteger used, NSTimeInterval now);
