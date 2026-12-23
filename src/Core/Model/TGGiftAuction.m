#import "TGGiftAuction.h"
#import "TGGiftFlatten.h"
#import "TGLocalization.h"

static NSDictionary *TGAuctionDict(id value) {
	return [value isKindOfClass:NSDictionary.class] ? value : @{};
}

static NSArray *TGAuctionList(id value) {
	return [value isKindOfClass:NSArray.class] ? value : @[];
}

NSDictionary *TGFlattenGiftAuction(NSDictionary *whole) {
	NSDictionary *gift = TGAuctionDict(whole[@"gift"]), *state = TGAuctionDict(whole[@"state"]);
	NSDictionary *info = TGAuctionDict(gift[@"auction_info"]);
	NSDictionary *drawn = TGFlattenReceivedGift(@{@"gift" : @{@"@type" : @"sentGiftRegular", @"gift" : gift}});
	NSMutableDictionary *out = [NSMutableDictionary dictionary];
	void (^put)(NSString *, id) = ^(NSString *key, id value){ if (value && value != NSNull.null) out[key] = value; };
	put(@"giftId", @([gift[@"id"] longLongValue]));
	put(@"giftTitle", drawn[@"title"]);
	put(@"fileId", drawn[@"thumbFileId"] ?: drawn[@"stickerFileId"]);
	put(@"auctionId", info[@"id"]);
	put(@"giftsPerRound", info[@"gifts_per_round"]);
	put(@"total", TGAuctionDict(gift[@"overall_limits"])[@"total_count"]);
	out[@"finished"] = @([state[@"@type"] isEqual:@"auctionStateFinished"]);
	put(@"startDate", state[@"start_date"]);
	put(@"endDate", state[@"end_date"]);
	put(@"acquired", state[@"acquired_item_count"]);
	put(@"averagePrice", state[@"average_price"]);
	put(@"onTelegram", state[@"telegram_listed_item_count"]);
	put(@"onFragment", state[@"fragment_listed_item_count"]);
	put(@"fragmentUrl", state[@"fragment_url"]);
	put(@"minBid", state[@"min_bid"]);
	put(@"left", state[@"left_item_count"]);
	put(@"round", state[@"current_round_number"]);
	put(@"roundEnd", state[@"current_round_end_date"]);
	put(@"totalRounds", state[@"total_round_count"]);
	NSMutableArray *levels = [NSMutableArray array], *rounds = [NSMutableArray array];
	for (NSDictionary *bid in TGAuctionList(state[@"bid_levels"]))
		[levels addObject:@{@"stars" : @([bid[@"star_count"] longLongValue]), @"date" : @([bid[@"bid_date"] intValue]),
							@"place" : @([bid[@"position"] intValue])}];
	for (NSDictionary *round in TGAuctionList(state[@"rounds"]))
		[rounds addObject:@{@"number" : @([round[@"number"] intValue]), @"duration" : @([round[@"duration"] intValue]),
							@"extend" : @([round[@"extend_time"] intValue]), @"top" : @([round[@"top_winner_count"] intValue])}];
	out[@"bids"] = levels;
	out[@"rounds"] = rounds;
	out[@"topBidders"] = TGAuctionList(state[@"top_bidder_user_ids"]);
	NSDictionary *mine = TGAuctionDict(state[@"user_bid"]);
	if (mine.count){
		put(@"bid", mine[@"star_count"]);
		put(@"bidDate", mine[@"bid_date"]);
		put(@"nextBid", mine[@"next_bid_star_count"]);
		put(@"bidOwnerId", TGAuctionDict(mine[@"owner_id"])[@"user_id"] ?: TGAuctionDict(mine[@"owner_id"])[@"chat_id"]);
		out[@"bidReturned"] = @([mine[@"was_returned"] boolValue]);
	}
	return out;
}

NSInteger TGGiftAuctionPlace(NSArray *levels, int64_t bid, NSTimeInterval date, BOOL *approximate) {
	if (approximate) *approximate = NO;
	NSInteger above = -1;
	for (NSUInteger i = 0; i < levels.count; i++){
		int64_t stars = [levels[i][@"stars"] longLongValue];
		// An equal bid ranks by who placed it first.
		if (bid > stars || (bid == stars && date <= [levels[i][@"date"] doubleValue]))
			break;
		above = (NSInteger)i;
	}
	if (above < 0)
		return 1;
	NSInteger place = [levels[(NSUInteger)above][@"place"] integerValue];
	NSUInteger next = (NSUInteger)above + 1;
	if (next < levels.count && [levels[next][@"place"] integerValue] == place + 1)
		return place + 1;
	if (approximate) *approximate = YES;
	return place;
}

BOOL TGGiftAuctionEnded(NSDictionary *auction, NSTimeInterval now) {
	return [auction[@"finished"] boolValue] || [auction[@"endDate"] doubleValue] < now;
}

TGGiftBidState TGGiftAuctionBidState(NSDictionary *auction, NSTimeInterval now) {
	if (!auction[@"bid"])
		return TGGiftBidNone;
	if (now < [auction[@"startDate"] doubleValue])
		return TGGiftBidEarly;
	NSInteger place = TGGiftAuctionPlace(auction[@"bids"], [auction[@"bid"] longLongValue], [auction[@"bidDate"] doubleValue], NULL);
	return [auction[@"bidReturned"] boolValue] || place > [auction[@"giftsPerRound"] integerValue]
			? TGGiftBidOutbid : TGGiftBidWinning;
}

NSString *TGGiftAuctionTimer(NSDictionary *auction, NSTimeInterval now) {
	if (TGGiftAuctionEnded(auction, now))
		return nil;
	NSTimeInterval start = [auction[@"startDate"] doubleValue];
	BOOL upcoming = now < start;
	NSInteger left = (NSInteger)((upcoming ? start : [auction[@"endDate"] doubleValue]) - now);
	NSString *text = upcoming
			? (left >= 3600 ? TGLocalized(@"auction starts in {h}:{m}:{s}") : TGLocalized(@"auction starts in {m}:{s}"))
			: (left >= 3600 ? TGLocalized(@"{h}h {m}m left") : TGLocalized(@"{m}:{s} left"));
	NSDictionary *parts = @{@"{h}" : @(left / 3600), @"{m}" : @(left / 60 % 60), @"{s}" : @(left % 60)};
	for (NSString *part in parts)
		text = [text stringByReplacingOccurrencesOfString:part
				withString:[NSString stringWithFormat:@"%02ld", (long)[parts[part] integerValue]]];
	return text;
}

static NSString *TGAuctionCount(id value) {
	return [NSNumberFormatter localizedStringFromNumber:@([value longLongValue]) numberStyle:NSNumberFormatterDecimalStyle];
}

NSArray *TGGiftAuctionTable(NSDictionary *a, NSTimeInterval now) {
	NSMutableArray *rows = [NSMutableArray array];
	void (^add)(NSString *, id) = ^(NSString *title, id value){ [rows addObject:@[title, value]]; };
	if (TGGiftAuctionEnded(a, now)){
		add(TGLocalized(@"First Sale"), a[@"startDate"] ?: @0);
		add(TGLocalized(@"Last Sale"), a[@"endDate"] ?: @0);
		if ([a[@"averagePrice"] longLongValue] > 0)
			add(TGLocalized(@"Average Price"), [@"\u2605 " stringByAppendingString:TGAuctionCount(a[@"averagePrice"])]);
		add(TGLocalized(@"Availability"), TGLocalizedFormat(@"%@ of %@ left", @"0", TGAuctionCount(a[@"total"])));
		return rows;
	}
	BOOL upcoming = now < [a[@"startDate"] doubleValue];
	add(upcoming ? TGLocalized(@"Start") : TGLocalized(@"Started"), a[@"startDate"] ?: @0);
	add(upcoming ? TGLocalized(@"End") : TGLocalized(@"Ends"), a[@"endDate"] ?: @0);
	NSInteger total = [a[@"totalRounds"] integerValue];
	if (!upcoming){
		add(TGLocalized(@"Current Round"), TGLocalizedFormat(@"%@ of %@", TGAuctionCount(a[@"round"]), TGAuctionCount(@(total))));
		add(TGLocalized(@"Availability"), TGLocalizedFormat(@"%@ of %@ left", TGAuctionCount(a[@"left"]), TGAuctionCount(a[@"total"])));
		return rows;
	}
	add(TGLocalized(@"Quantity"), TGAuctionCount(a[@"total"]));
	add(TGLocalized(@"Rounds"), TGAuctionCount(@(total)));
	NSArray *rounds = a[@"rounds"];
	for (NSUInteger i = 0; i < rounds.count; i++){
		NSDictionary *round = rounds[i];
		NSInteger first = [round[@"number"] integerValue];
		NSInteger last = i + 1 < rounds.count ? [rounds[i + 1][@"number"] integerValue] - 1 : total;
		BOOL one = first == last;
		NSInteger duration = [round[@"duration"] integerValue], extend = [round[@"extend"] integerValue];
		BOOL hours = duration % 3600 == 0;
		NSInteger length = duration / (hours ? 3600 : 60);
		NSString *number = TGAuctionCount(@(length)), *text;
		if (hours)
			text = one ? TGLocalizedPluralValue(@"%@ hour", @"%@ hours", number, length)
					: TGLocalizedPluralValue(@"%@ hour each", @"%@ hours each", number, length);
		else
			text = one ? TGLocalizedPluralValue(@"%@ minute", @"%@ minutes", number, length)
					: TGLocalizedPluralValue(@"%@ minute each", @"%@ minutes each", number, length);
		if (extend > 0){
			NSString *window = extend % 60 == 0
					? TGLocalizedPluralValue(@"%@ minute", @"%@ minutes", TGAuctionCount(@(extend / 60)), extend / 60)
					: TGLocalizedPluralValue(@"%@ second", @"%@ seconds", TGAuctionCount(@(extend)), extend);
			text = [NSString stringWithFormat:@"%@ %@", text,
					TGLocalizedFormat(@"+ %1$@ for late bids in top %2$@", window, TGAuctionCount(round[@"top"]))];
		}
		add(one ? TGLocalizedFormat(@"Round %@", TGAuctionCount(@(first)))
				: TGLocalizedFormat(@"Rounds %@", [NSString stringWithFormat:@"%ld-%ld", (long)first, (long)last]), text);
	}
	return rows;
}
