#import "TGStarTransaction.h"
#import "TGLocalization.h"

static NSDictionary *TGTxDict(id value) {
	return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static NSString *TGTxPermille(NSInteger permille) {
	return permille % 10 ? [NSString stringWithFormat:@"%ld.%ld", (long)(permille / 10), (long)(permille % 10)]
			: [NSString stringWithFormat:@"%ld", (long)(permille / 10)];
}

/// The pack writes these with a bare percent sign after the number, which a
/// format string would take for another argument.
static NSString *TGTxPercent(NSString *english, NSInteger permille) {
	return [TGLocalized(english) stringByReplacingOccurrencesOfString:@"%@" withString:TGTxPermille(permille)];
}

static NSString *TGTxStars(long long stars) {
	return TGLocalizedPluralValue(@"%@ Star", @"%@ Stars", [NSString stringWithFormat:@"%lld", stars], (NSInteger)stars);
}

/// Who is on the other side: TDLib names a user, a chat or a sender.
static NSDictionary *TGTxPeer(NSDictionary *type) {
	NSDictionary *sender = TGTxDict(type[@"sender_id"]) ?: TGTxDict(type[@"owner_id"]);
	if (sender)
		return sender;
	if ([type[@"user_id"] longLongValue])
		return @{@"@type" : @"messageSenderUser", @"user_id" : type[@"user_id"]};
	if ([type[@"chat_id"] longLongValue])
		return @{@"@type" : @"messageSenderChat", @"chat_id" : type[@"chat_id"]};
	return nil;
}

static NSString *TGTxMedia(NSArray *media) {
	NSInteger photos = 0, videos = 0;
	for (NSDictionary *item in media)
		if ([item[@"@type"] isEqual:@"paidMediaVideo"])
			videos++;
		else
			photos++;
	NSString *photo = photos == 1 ? TGLocalized(@"Photo") : TGLocalizedPluralValue(@"%@ Photo", @"%@ Photos",
			[NSString stringWithFormat:@"%ld", (long)photos], photos);
	NSString *video = videos == 1 ? TGLocalized(@"Video") : TGLocalizedPluralValue(@"%@ Video", @"%@ Videos",
			[NSString stringWithFormat:@"%ld", (long)videos], videos);
	if (photos && videos)
		return TGLocalizedFormat(@"%1$@ and %2$@", photo, video);
	return photos ? photo : videos ? video : @"";
}

NSDictionary *TGStarTransactionPage(NSDictionary *transaction) {
	NSDictionary *type = TGTxDict(transaction[@"type"]) ?: @{};
	NSString *kind = [type[@"@type"] isKindOfClass:NSString.class] ? type[@"@type"] : @"";
	if ([kind hasPrefix:@"starTransactionType"])
		kind = [kind substringFromIndex:@"starTransactionType".length];
	long long stars = [TGTxDict(transaction[@"star_amount"])[@"star_count"] longLongValue];
	BOOL refund = [transaction[@"is_refund"] boolValue];
	NSDictionary *gift = TGTxDict(type[@"gift"]);
	BOOL unique = [gift[@"@type"] isEqual:@"upgradedGift"];
	NSDictionary *product = TGTxDict(type[@"product_info"]);
	NSArray *media = [type[@"media"] isKindOfClass:NSArray.class] ? type[@"media"] : @[];
	NSDictionary *affiliate = TGTxDict(type[@"affiliate"]);
	NSInteger permille = [type[@"commission_per_mille"] integerValue];
	NSDictionary *peer = TGTxPeer(type);
	NSInteger messages = [type[@"message_count"] integerValue];
	NSString *manyMessages = [NSString stringWithFormat:@"%ld", (long)messages];

	NSString *title = nil, *text = @"", *via = nil, *reason = nil;
	NSString *fee = TGTxPercent(@"You receive **%@%** of the price that you charge for each incoming message.",
			1000 - permille);
	if ([kind isEqualToString:@"GiftAuctionBid"])
		title = TGLocalized(@"Gift Auction Bid");
	else if (unique) {
		title = [gift[@"title"] length] ? gift[@"title"] : TGLocalized(@"Gift");
		text = [NSString stringWithFormat:@"%@ #%@", TGLocalized(@"Collectible"), gift[@"number"] ?: @0];
		reason = [kind isEqualToString:@"GiftUpgrade"] ? TGLocalized(@"Gift Upgrade")
				: [kind isEqualToString:@"GiftPurchaseOffer"] ? TGLocalized(@"Offer to Buy")
				: [kind isEqualToString:@"UpgradedGiftPurchase"] ? TGLocalized(@"Gift Purchase")
				: [kind isEqualToString:@"UpgradedGiftSale"] ? TGLocalized(@"Gift Sale")
				: [kind isEqualToString:@"GiftTransfer"] ? TGLocalized(@"Gift Transfer") : nil;
	} else if (gift) {
		title = TGLocalized(@"Gift");
		if ([kind isEqualToString:@"GiftUpgradePurchase"])
			reason = TGLocalized(@"Gift Upgrade");
	} else if ([kind isEqualToString:@"GiveawayDeposit"]) {
		title = TGLocalized(@"Received Prize");
	} else if ([type[@"subscription_period"] longLongValue] > 0) {
		title = TGLocalized(@"Monthly Subscription Fee");
		text = [product[@"title"] length] ? product[@"title"] : @"";
	} else if ([kind isEqualToString:@"UserDeposit"]) {
		title = TGLocalized(@"Received Gift");
	} else if ([kind isEqualToString:@"AffiliateProgramCommission"]) {
		title = TGTxPercent(@"%@% Commission", permille);
		reason = TGLocalized(@"Affiliate Program");
	} else if ([kind hasPrefix:@"PaidGroupCallReaction"]) {
		title = TGLocalized(@"Live Stream Reaction");
		if (permille && !refund)
			text = TGTxPercent(@"You receive **%@%** of the amount of each reaction.", 1000 - permille);
	} else if ([kind hasPrefix:@"PaidGroupCallMessage"]) {
		title = TGLocalizedPluralValue(@"Fee for %@ Live Stream Message", @"Fee for %@ Live Stream Messages", @"1", 1);
		if (permille && !refund)
			text = fee;
	} else if ([kind hasPrefix:@"PaidMessage"]) {
		title = TGLocalizedPluralValue(@"Fee for %@ Message", @"Fee for %@ Messages", manyMessages, messages);
		if (permille && !refund)
			text = fee;
	} else if ([kind hasPrefix:@"ChannelPaidReaction"]) {
		title = TGLocalized(@"Star reaction");
	} else if ([kind isEqualToString:@"PublicPostSearch"]) {
		title = TGLocalized(@"Extra Search Fee");
	} else if ([kind isEqualToString:@"PremiumPurchase"]) {
		NSInteger months = [type[@"month_count"] integerValue];
		title = TGLocalizedPluralValue(@"Premium for %@ Month", @"Premium for %@ Months",
				[NSString stringWithFormat:@"%ld", (long)months], months);
	} else if (media.count) {
		title = TGLocalized(@"Media Purchase");
		text = TGTxMedia(media);
	} else if (product) {
		title = product[@"title"];
		text = [TGTxDict(product[@"description"])[@"text"] ?: @"" description];
	} else if ([kind isEqualToString:@"TelegramApiUsage"]) {
		NSInteger count = [type[@"request_count"] integerValue];
		title = TGLocalized(@"Paid Broadcast");
		text = TGLocalizedPluralValue(@"%@ Message", @"%@ Messages", [NSString stringWithFormat:@"%ld", (long)count], count);
	} else {
		NSDictionary *others = @{
			@"PremiumBotDeposit" : @[@"Stars Top-Up", @"Premium Bot"],
			@"AppStoreDeposit" : @[@"Stars Top-Up", @"App Store"],
			@"GooglePlayDeposit" : @[@"Stars Top-Up", @"Play Market"],
			@"FragmentDeposit" : @[@"Stars Top-Up", @"Fragment"],
			@"FragmentWithdrawal" : @[@"Stars Withdrawal", @"Fragment"],
			@"TelegramAdsWithdrawal" : @[@"Stars Withdrawal", @"Telegram Ads"]};
		NSArray *pair = others[kind];
		title = pair ? TGLocalized(pair[0]) : nil;
		via = pair ? TGLocalized(pair[1]) : nil;
	}
	if (refund)
		text = text.length ? [text stringByAppendingFormat:@"\n%@", TGLocalized(@"Refund")] : TGLocalized(@"Refund");

	NSMutableArray *table = [NSMutableArray array];
	if (reason)
		[table addObject:@{@"title" : TGLocalized(@"Reason"), @"value" : reason}];
	if (peer && ![kind isEqualToString:@"GiftAuctionBid"]) {
		NSString *role = [kind isEqualToString:@"AffiliateProgramCommission"] ? @"Mini App"
				: affiliate ? @"Referred User"
				: [kind isEqualToString:@"GiftUpgrade"] ? @"Gift From"
				: stars < 0 ? @"To" : @"From";
		[table addObject:@{@"title" : TGLocalized(role), @"sender" : peer}];
	}
	if (via)
		[table addObject:@{@"title" : TGLocalized(@"Via"), @"value" : via}];
	if ([kind isEqualToString:@"GiveawayDeposit"]) {
		[table addObject:@{@"title" : TGLocalized(@"Prize"), @"value" : TGTxStars(llabs(stars))}];
		if ([type[@"giveaway_message_id"] longLongValue])
			[table addObject:@{@"title" : TGLocalized(@"Reason"), @"value" : TGLocalized(@"Giveaway"),
					@"chatId" : type[@"chat_id"] ?: @0, @"messageId" : type[@"giveaway_message_id"]}];
	}
	if ([type[@"message_id"] longLongValue] && [type[@"chat_id"] longLongValue])
		[table addObject:@{@"title" : TGLocalized([kind hasPrefix:@"ChannelPaidReaction"] ? @"Post" : @"Media"),
				@"chatId" : type[@"chat_id"], @"messageId" : type[@"message_id"]}];
	// A bot's sale through an affiliate: who brought the buyer and their part.
	if (affiliate) {
		if ([affiliate[@"affiliate_chat_id"] longLongValue])
			[table addObject:@{@"title" : TGLocalized(@"Affiliate"), @"sender" : @{@"@type" : @"messageSenderChat",
					@"chat_id" : affiliate[@"affiliate_chat_id"]}}];
		long long share = [TGTxDict(affiliate[@"star_amount"])[@"star_count"] longLongValue];
		[table addObject:@{@"title" : TGLocalized(@"Commission"), @"value" : [NSString stringWithFormat:@"%@%% (%@)",
				TGTxPermille([affiliate[@"commission_per_mille"] integerValue]), TGTxStars(llabs(share))]}];
	}
	// What Telegram kept: the price is the amount that arrived plus its part.
	NSDictionary *commission = TGTxDict(type[@"commission_star_amount"]);
	if (permille && commission) {
		[table addObject:@{@"title" : TGLocalized(@"Paid"),
				@"value" : TGTxStars(llabs(stars) + llabs([commission[@"star_count"] longLongValue]))}];
		[table addObject:@{@"title" : TGLocalized(@"Commission"),
				@"value" : [TGTxPermille(permille) stringByAppendingString:@"%"]}];
	}
	return @{@"title" : title.length ? title : TGLocalized(@"Unsupported"), @"text" : text ?: @"",
			@"starCount" : @(stars), @"table" : table};
}
