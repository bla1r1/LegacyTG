#import "TGGiftActions.h"
#import "TGGiftFlatten.h"
#import "TGLocalization.h"

NSArray *TGGiftMenuKeys(NSDictionary *gift, int64_t myId) {
	BOOL held = [gift[@"receivedGiftId"] length] > 0;
	if (![gift[@"isCollectible"] boolValue])
		return held && [gift[@"canBeDeleted"] boolValue] ? @[@"delete"] : @[];
	NSMutableArray *keys = [NSMutableArray array];
	if ([gift[@"giftName"] length])
		[keys addObjectsFromArray:@[@"copyLink", @"share"]];
	if (held && [gift[@"craftDate"] longLongValue] > 0)
		[keys addObject:@"craft"];
	int64_t owner = [gift[@"ownerUserId"] longLongValue] ?: [gift[@"ownerChatId"] longLongValue];
	if (owner && owner != myId && [gift[@"canOffer"] boolValue])
		[keys addObject:@"offer"];
	if (owner == myId && owner && [gift[@"canBeTheme"] boolValue])
		[keys addObject:@"theme"];
	if (held && [gift[@"canBeTransferred"] boolValue])
		[keys addObject:@"transfer"];
	return keys;
}

BOOL TGGiftIsChannels(NSDictionary *gift) {
	return [gift[@"receivedGiftId"] rangeOfString:@"_"].length > 0;
}

int64_t TGGiftUpgradeCost(NSDictionary *gift, NSArray *nextPrices, NSTimeInterval now) {
	if ([gift[@"prepaidUpgradeStarCount"] longLongValue] > 0)
		return 0;
	int64_t cost = [gift[@"upgradeStarCount"] longLongValue];
	for (NSDictionary *price in nextPrices)
		if ([price[@"date"] doubleValue] <= now)
			cost = [price[@"star_count"] longLongValue];
	return cost;
}

NSInteger TGGiftCraftChance(NSArray *gifts) {
	NSInteger perMille = 0;
	for (NSDictionary *gift in gifts)
		perMille += [gift[@"craftPerMille"] integerValue];
	return MIN(perMille, (NSInteger)1000) / 10;
}

NSArray *TGGiftCraftAttributeLines(NSArray *gifts, NSArray *probabilities) {
	if (!gifts.count || gifts.count > probabilities.count)
		return @[];
	NSArray *chances = probabilities[gifts.count - 1][@"persistence_chance_per_mille"];
	NSMutableArray *lines = [NSMutableArray array];
	for (NSString *key in @[@"backdropName", @"symbolName"]) {
		NSCountedSet *names = [NSCountedSet set];
		for (NSDictionary *gift in gifts)
			if ([gift[key] length])
				[names addObject:gift[key]];
		NSMutableArray *order = [NSMutableArray array];
		for (NSDictionary *gift in gifts)
			if ([gift[key] length] && ![order containsObject:gift[key]])
				[order addObject:gift[key]];
		for (NSString *name in order) {
			NSUInteger count = [names countForObject:name];
			if (count > chances.count)
				continue;
			// "%1$@%" is no format: the percent sign stands alone in the pack.
			NSString *text = [key isEqualToString:@"backdropName"]
					? TGLocalizedKey(@"Gift.Craft.BackdropTooltip", @"**%1$@%** chance the crafted gift will have **%2$@** backdrop.")
					: TGLocalizedKey(@"Gift.Craft.SymbolTooltip", @"**%1$@%** chance the crafted gift will have **%2$@** symbol.");
			text = [text stringByReplacingOccurrencesOfString:@"%1$@"
					withString:[NSString stringWithFormat:@"%ld", (long)([chances[count - 1] integerValue] / 10)]];
			text = [text stringByReplacingOccurrencesOfString:@"%2$@" withString:name];
			[lines addObject:[text stringByReplacingOccurrencesOfString:@"**" withString:@""]];
		}
	}
	return lines;
}

NSDictionary *TGGiftCraftOutcome(NSDictionary *result, NSInteger used, NSTimeInterval now) {
	NSString *type = result[@"@type"];
	if ([type isEqualToString:@"craftGiftResultSuccess"])
		return @{@"gift" : TGFlattenReceivedGift(@{
			@"received_gift_id" : result[@"received_gift_id"] ?: @"",
			@"date" : @((long long)now),
			@"is_saved" : @YES,
			@"gift" : @{@"@type" : @"sentGiftUpgraded", @"gift" : result[@"gift"] ?: @{}},
		}) ?: @{}};
	if ([type isEqualToString:@"craftGiftResultTooEarly"])
		return @{@"title" : TGLocalized(@"Crafting Unavailable"),
				 @"text" : TGLocalized(@"This gift will become available for crafting on **%@**."),
				 @"until" : @((long long)now + [result[@"retry_after"] longLongValue])};
	if ([type isEqualToString:@"craftGiftResultInvalidGift"])
		return @{@"title" : TGLocalized(@"Crafting Unavailable"),
				 @"text" : TGLocalized(@"One of the gifts is not available for crafting.")};
	if (![type isEqualToString:@"craftGiftResultFail"])
		return @{@"text" : TGLocalized(@"An error occurred.")};
	NSString *text = TGLocalizedPluralValue(@"This crafting attempt was unsuccessful.\n**%@ gift** was lost.",
			@"This crafting attempt was unsuccessful.\n**%@ gifts** were lost.",
			[NSString stringWithFormat:@"%ld", (long)used], used);
	return @{@"title" : TGLocalized(@"Crafting Failed"), @"lost" : @YES,
			 @"text" : [text stringByReplacingOccurrencesOfString:@"**" withString:@""]};
}
