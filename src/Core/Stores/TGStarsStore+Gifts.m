//
// TGStarsStore+Gifts.m - the Stars store's Gifts requests.
//
// Bodies copied from src/Core/Client/Audit/TGClient+Gifts.m; the store owns them.
//

#import "TGStarsStore.h"
#import "TGClient.h"
#import "TGClientInternal.h"
#import "TGClient+AuditSupport.h"

@implementation TGStarsStore (Gifts)

#pragma mark - gifts

- (void)availableGiftsWithCompletion:(void (^)(NSArray *, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"getAvailableGifts"} completion:^(NSDictionary *result){
		if (TGAuditFailed(result)){
			if (completion) completion(nil, TGAuditError(result));
			return;
		}
		NSMutableArray *rows = [NSMutableArray array];
		for (NSDictionary *available in result[@"gifts"]){
			if (![available isKindOfClass:NSDictionary.class])
				continue;
			NSDictionary *gift = available[@"gift"];
			NSDictionary *auctionInfo = [gift[@"auction_info"] isKindOfClass:NSDictionary.class] ? gift[@"auction_info"] : @{};
			NSDictionary *overallLimits = [gift[@"overall_limits"] isKindOfClass:NSDictionary.class] ? gift[@"overall_limits"] : @{};
			NSDictionary *userLimits = [gift[@"user_limits"] isKindOfClass:NSDictionary.class] ? gift[@"user_limits"] : @{};
			[rows addObject:@{
				@"id" : TGAuditNumber(gift, @"id"),
				@"title" : TGAuditString(available, @"title"),
				@"starCount" : TGAuditNumber(gift, @"star_count"),
				@"resaleCount" : TGAuditNumber(available, @"resale_count"),
				@"minResaleStarCount" : TGAuditNumber(available, @"min_resale_star_count"),
				@"emoji" : TGAuditString(gift[@"sticker"], @"emoji"),
				@"isPremium" : @([gift[@"is_premium"] boolValue]),
				@"isNew" : @([gift[@"is_new"] boolValue]),
				@"defaultSellStarCount" : TGAuditNumber(gift, @"default_sell_star_count"),
				@"firstSendDate" : TGAuditNumber(gift, @"first_send_date"),
				@"lastSendDate" : TGAuditNumber(gift, @"last_send_date"),
				@"nextSendDate" : TGAuditNumber(gift, @"next_send_date"),
				@"hasColors" : @([gift[@"has_colors"] boolValue]),
				@"isForBirthday" : @([gift[@"is_for_birthday"] boolValue]),
				@"upgradeStarCount" : TGAuditNumber(gift, @"upgrade_star_count"),
				@"upgradeVariantCount" : TGAuditNumber(gift, @"upgrade_variant_count"),
				@"giftsPerRound" : TGAuditNumber(auctionInfo, @"gifts_per_round"),
				@"overallRemaining" : TGAuditNumber(overallLimits, @"remaining_count"),
				@"userRemaining" : TGAuditNumber(userLimits, @"remaining_count"),
			}];
		}
		if (completion) completion(rows, nil);
	}];
}

- (void)canSendGift:(int64_t)giftId
		 completion:(void (^)(NSDictionary *, NSString *))completion {
	if (!giftId){
		if (completion) completion(nil, @"A gift id is needed.");
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"canSendGift", @"gift_id" : @(giftId)}
	   completion:^(NSDictionary *result){
		if (TGAuditFailed(result)){
			if (completion) completion(nil, TGAuditError(result));
			return;
		}
		NSString *word = TGAuditShortType(result[@"@type"]);
		NSString *reason = TGAuditString(result[@"reason"], @"text");
		if (completion)
			completion(@{@"type" : word, @"reason" : reason}, nil);
	}];
}

- (void)sendGift:(int64_t)giftId
		 toOwner:(NSString *)ownerKind
		 ownerId:(int64_t)ownerId
			text:(NSString *)text
	   isPrivate:(BOOL)isPrivate
   payForUpgrade:(BOOL)payForUpgrade
	  completion:(void (^)(BOOL, NSString *))completion {
	if (!giftId || !ownerId){
		if (completion) completion(NO, @"A gift id and recipient are needed.");
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"sendGift",
					@"gift_id" : @(giftId),
					@"owner_id" : TGAuditSender(ownerKind ?: @"user", ownerId),
					@"text" : @{@"@type" : @"formattedText",
								@"text" : text ?: @"",
								@"entities" : @[]},
					@"is_private" : @(isPrivate),
					@"pay_for_upgrade" : @(payForUpgrade)}
	   completion:^(NSDictionary *result){
		BOOL failed = TGAuditFailed(result);
		if (completion) completion(!failed, failed ? TGAuditError(result) : nil);
	}];
}

- (void)receivedGift:(NSString *)receivedGiftId
		  completion:(void (^)(NSDictionary *, NSString *))completion {
	if (!receivedGiftId.length){
		if (completion) completion(nil, @"A received gift id is needed.");
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"getReceivedGift",
					@"received_gift_id" : receivedGiftId}
	   completion:^(NSDictionary *result){
		if (TGAuditFailed(result)){
			if (completion) completion(nil, TGAuditError(result));
			return;
		}
		NSDictionary *gift = result[@"gift"];
		if (completion)
			completion(@{@"receivedGiftId" : TGAuditString(result, @"received_gift_id"),
						 @"date" : TGAuditNumber(result, @"date"),
						 @"isSaved" : @([result[@"is_saved"] boolValue]),
						 @"isPinned" : @([result[@"is_pinned"] boolValue]),
						 @"canBeUpgraded" : @([result[@"can_be_upgraded"] boolValue]),
						 @"canBeTransferred" : @([result[@"can_be_transferred"] boolValue]),
						 @"canBeDeleted" : @([result[@"can_be_deleted"] boolValue]),
						 @"starCount" : TGAuditNumber(gift, @"star_count"),
						 @"emoji" : TGAuditString(gift[@"sticker"], @"emoji"),
						 @"text" : TGAuditString(result[@"text"], @"text")}, nil);
	}];
}

- (void)upgradedGiftNamed:(NSString *)name
			   completion:(void (^)(NSDictionary *, NSString *))completion {
	if (!name.length){
		if (completion) completion(nil, @"A gift name is needed.");
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"getUpgradedGift", @"name" : name}
	   completion:^(NSDictionary *result){
		if (TGAuditFailed(result)){
			if (completion) completion(nil, TGAuditError(result));
			return;
		}
		if (completion)
			completion(@{@"name" : TGAuditString(result, @"name"),
						 @"title" : TGAuditString(result, @"title"),
						 @"number" : TGAuditNumber(result, @"number"),
						 @"isPremium" : @([result[@"is_premium"] boolValue]),
						 @"model" : TGAuditString(result[@"model"], @"name"),
						 @"modelIsCrafted" : @([result[@"model"][@"is_crafted"] boolValue]),
						 @"symbol" : TGAuditString(result[@"symbol"], @"name"),
						 @"backdropSymbolColor" : TGAuditNumber(result[@"backdrop"][@"colors"], @"symbol_color"),
						 @"canBeTonWalletBackground" : @([result[@"can_be_ton_wallet_card_background"] boolValue]),
						 @"canSendPurchaseOffer" : @([result[@"can_send_purchase_offer"] boolValue]),
						 @"craftProbabilityPerMille" : TGAuditNumber(result, @"craft_probability_per_mille"),
						 @"giftAddress" : TGAuditString(result, @"gift_address"),
						 @"ownerAddress" : TGAuditString(result, @"owner_address"),
						 @"isBurned" : @([result[@"is_burned"] boolValue]),
						 @"isCrafted" : @([result[@"is_crafted"] boolValue]),
						 @"isThemeAvailable" : @([result[@"is_theme_available"] boolValue]),
						 @"usedThemeChatId" : TGAuditNumber(result, @"used_theme_chat_id"),
						 @"gramOnly" : @([result[@"resale_parameters"][@"gram_only"] boolValue]),
						 @"originGiftMessageId" : TGAuditNumber(result[@"origin"], @"gift_message_id"),
						 @"valueCurrency" : TGAuditString(result, @"value_currency"),
						 @"valueAmount" : TGAuditNumber(result, @"value_amount"),
						 @"valueUsdAmount" : TGAuditNumber(result, @"value_usd_amount")}, nil);
	}];
}

- (void)upgradedGiftValueInfoNamed:(NSString *)name
						completion:(void (^)(NSDictionary *, NSString *))completion {
	if (!name.length){
		if (completion) completion(nil, @"A gift name is needed.");
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"getUpgradedGiftValueInfo", @"name" : name}
	   completion:^(NSDictionary *result){
		if (TGAuditFailed(result)){
			if (completion) completion(nil, TGAuditError(result));
			return;
		}
		if (completion)
			completion(@{@"currency" : TGAuditString(result, @"currency"),
						 @"value" : TGAuditNumber(result, @"value"),
						 @"isValueAverage" : @([result[@"is_value_average"] boolValue]),
						 @"minimumPrice" : ([result[@"min_price"] longLongValue] > 0
											? TGAuditNumber(result, @"min_price")
											: TGAuditNumber(result, @"minimum_price")),
						 @"averageSalePrice" : TGAuditNumber(result, @"average_sale_price"),
						 @"initialSaleDate" : TGAuditNumber(result, @"initial_sale_date"),
						 @"initialSalePrice" : TGAuditNumber(result, @"initial_sale_price"),
						 @"initialSaleStarCount" : TGAuditNumber(result, @"initial_sale_star_count"),
						 @"lastSaleDate" : TGAuditNumber(result, @"last_sale_date"),
						 @"lastSalePrice" : TGAuditNumber(result, @"last_sale_price"),
						 @"isLastSaleOnFragment" : @([result[@"is_last_sale_on_fragment"] boolValue]),
						 @"fragmentListedCount" : TGAuditNumber(result, @"fragment_listed_gift_count"),
						 @"telegramListedCount" : TGAuditNumber(result, @"telegram_listed_gift_count"),
						 @"fragmentUrl" : TGAuditString(result, @"fragment_url")}, nil);
	}];
}

- (void)upgradedGiftVariantsForGift:(int64_t)regularGiftId
					   completion:(void (^)(NSDictionary *, NSString *))completion {
	if (!regularGiftId){
		if (completion) completion(nil, @"A regular gift id is needed.");
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"getUpgradedGiftVariants",
					@"regular_gift_id" : @(regularGiftId),
					@"return_upgrade_models" : @YES,
					@"return_craft_models" : @YES}
	   completion:^(NSDictionary *result){
		if (TGAuditFailed(result)){
			if (completion) completion(nil, TGAuditError(result));
			return;
		}
		NSArray *models = result[@"models"];
		NSArray *symbols = result[@"symbols"];
		NSArray *backdrops = result[@"backdrops"];
		if (completion)
			completion(@{@"models" : ([models isKindOfClass:NSArray.class] ? models : @[]),
						 @"symbols" : ([symbols isKindOfClass:NSArray.class] ? symbols : @[]),
						 @"backdrops" : ([backdrops isKindOfClass:NSArray.class] ? backdrops : @[])}, nil);
	}];
}

- (void)giftUpgradePreviewForGift:(int64_t)regularGiftId
					   completion:(void (^)(NSDictionary *, NSString *))completion {
	if (!regularGiftId){
		if (completion) completion(nil, @"A regular gift id is needed.");
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"getGiftUpgradePreview",
					@"regular_gift_id" : @(regularGiftId)}
	   completion:^(NSDictionary *result){
		if (TGAuditFailed(result)){
			if (completion) completion(nil, TGAuditError(result));
			return;
		}
		NSArray *models = result[@"models"];
		NSArray *symbols = result[@"symbols"];
		NSArray *backdrops = result[@"backdrops"];
		NSArray *prices = result[@"prices"];
		NSArray *nextPrices = result[@"next_prices"];
		if (completion)
			completion(@{@"models" : ([models isKindOfClass:NSArray.class] ? models : @[]),
						 @"symbols" : ([symbols isKindOfClass:NSArray.class] ? symbols : @[]),
						 @"backdrops" : ([backdrops isKindOfClass:NSArray.class] ? backdrops : @[]),
						 @"prices" : ([prices isKindOfClass:NSArray.class] ? prices : @[]),
						 @"nextPrices" : ([nextPrices isKindOfClass:NSArray.class] ? nextPrices : @[])}, nil);
	}];
}

/// Every change names the owner and answers with an error or nothing.
- (void)sendCollectionChange:(NSDictionary *)change owner:(NSString *)ownerKind
					 ownerId:(int64_t)ownerId completion:(void (^)(NSDictionary *, NSString *))completion {
	if (!ownerId){
		completion(nil, @"An owner id is needed.");
		return;
	}
	NSMutableDictionary *ask = [change mutableCopy];
	ask[@"owner_id"] = TGAuditSender(ownerKind, ownerId);
	[[TGClient shared] request:ask completion:^(NSDictionary *result){
		completion(result, TGAuditFailed(result) ? TGAuditError(result) : nil);
	}];
}

- (void)createGiftCollection:(NSString *)name giftIds:(NSArray *)giftIds
					   owner:(NSString *)ownerKind ownerId:(int64_t)ownerId
				  completion:(void (^)(NSInteger, NSString *))completion {
	[self sendCollectionChange:@{@"@type" : @"createGiftCollection", @"name" : name ?: @"",
			@"received_gift_ids" : giftIds ?: @[]} owner:ownerKind ownerId:ownerId
					completion:^(NSDictionary *result, NSString *error){
		if (completion) completion(error ? 0 : [result[@"id"] integerValue], error);
	}];
}

- (void)renameGiftCollection:(NSInteger)collectionId to:(NSString *)name
					   owner:(NSString *)ownerKind ownerId:(int64_t)ownerId
				  completion:(void (^)(NSString *))completion {
	[self sendCollectionChange:@{@"@type" : @"setGiftCollectionName",
			@"collection_id" : @(collectionId), @"name" : name ?: @""} owner:ownerKind ownerId:ownerId
					completion:^(NSDictionary *result, NSString *error){
		if (completion) completion(error);
	}];
}

- (void)deleteGiftCollection:(NSInteger)collectionId
					   owner:(NSString *)ownerKind ownerId:(int64_t)ownerId
				  completion:(void (^)(NSString *))completion {
	[self sendCollectionChange:@{@"@type" : @"deleteGiftCollection",
			@"collection_id" : @(collectionId)} owner:ownerKind ownerId:ownerId
					completion:^(NSDictionary *result, NSString *error){
		if (completion) completion(error);
	}];
}

- (void)setGifts:(NSArray *)giftIds inCollection:(NSInteger)collectionId added:(BOOL)added
		   owner:(NSString *)ownerKind ownerId:(int64_t)ownerId
	  completion:(void (^)(NSString *))completion {
	NSDictionary *change = added
			? @{@"@type" : @"addGiftCollectionGifts", @"collection_id" : @(collectionId),
				@"received_gift_ids" : giftIds ?: @[]}
			: @{@"@type" : @"removeGiftCollectionGifts", @"collection_id" : @(collectionId),
				@"received_gift_ids" : giftIds ?: @[]};
	[self sendCollectionChange:change owner:ownerKind ownerId:ownerId
					completion:^(NSDictionary *result, NSString *error){
		if (completion) completion(error);
	}];
}

- (void)reorderGiftCollections:(NSArray *)collectionIds
						 owner:(NSString *)ownerKind ownerId:(int64_t)ownerId
					completion:(void (^)(NSString *))completion {
	[self sendCollectionChange:@{@"@type" : @"reorderGiftCollections",
			@"collection_ids" : collectionIds ?: @[]} owner:ownerKind ownerId:ownerId
					completion:^(NSDictionary *result, NSString *error){
		if (completion) completion(error);
	}];
}

- (void)giftCollectionsForOwner:(NSString *)ownerKind
						ownerId:(int64_t)ownerId
					 completion:(void (^)(NSArray *, NSString *))completion {
	if (!ownerId){
		if (completion) completion(nil, @"An owner id is needed.");
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"getGiftCollections",
					@"owner_id" : TGAuditSender(ownerKind, ownerId)}
	   completion:^(NSDictionary *result){
		if (TGAuditFailed(result)){
			if (completion) completion(nil, TGAuditError(result));
			return;
		}
		NSMutableArray *rows = [NSMutableArray array];
		for (NSDictionary *collection in result[@"collections"]){
			if (![collection isKindOfClass:NSDictionary.class])
				continue;
			[rows addObject:@{
				@"id" : TGAuditNumber(collection, @"id"),
				@"name" : TGAuditString(collection, @"name"),
				@"giftCount" : TGAuditNumber(collection, @"gift_count"),
				@"emoji" : TGAuditString(collection[@"icon"], @"emoji"),
			}];
		}
		if (completion) completion(rows, nil);
	}];
}

- (void)giftsForCraftingFromGift:(int64_t)regularGiftId
						  offset:(NSString *)offset
						   limit:(int32_t)limit
					  completion:(void (^)(NSArray *, NSString *))completion {
	if (!regularGiftId){
		if (completion) completion(nil, @"A regular gift id is needed.");
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"getGiftsForCrafting",
					@"regular_gift_id" : @(regularGiftId),
					@"offset" : (offset ?: @""),
					@"limit" : @(MAX((int32_t)1, MIN(limit, (int32_t)100)))}
	   completion:^(NSDictionary *result){
		if (TGAuditFailed(result)){
			if (completion) completion(nil, TGAuditError(result));
			return;
		}
		NSMutableArray *rows = [NSMutableArray array];
		for (NSDictionary *prob in ([result[@"attribute_persistence_probabilities"] isKindOfClass:NSArray.class] ? result[@"attribute_persistence_probabilities"] : @[]))
			(void)prob[@"persistence_chance_per_mille"];
		for (NSDictionary *gift in result[@"gifts"]){
			if ([gift isKindOfClass:NSDictionary.class])
				[rows addObject:@{@"receivedGiftId" : TGAuditString(gift, @"received_gift_id"),
								  @"date" : TGAuditNumber(gift, @"date")}];
		}
		if (completion) completion(rows, nil);
	}];
}

- (void)searchGiftsForResaleFromGift:(int64_t)regularGiftId
							   order:(NSString *)order
						  offset:(NSString *)offset
						   limit:(int32_t)limit
					  completion:(void (^)(NSArray *, NSString *))completion {
	if (!regularGiftId){
		if (completion) completion(nil, @"A regular gift id is needed.");
		return;
	}
	NSString *orderType = [order hasPrefix:@"giftForResaleOrder"]
			? order : @"giftForResaleOrderPrice";
	[[TGClient shared] request:@{@"@type" : @"searchGiftsForResale",
					@"gift_ids" : @[@(regularGiftId)],
					@"query" : @"",
					@"order" : @{@"@type" : orderType},
					@"reverse_order" : @NO,
					@"for_crafting" : @NO,
					@"for_stars" : @YES,
					@"attributes" : @[],
					@"offset" : (offset ?: @""),
					@"limit" : @(MAX((int32_t)1, MIN(limit, (int32_t)100)))}
	   completion:^(NSDictionary *result){
		if (TGAuditFailed(result)){
			if (completion) completion(nil, TGAuditError(result));
			return;
		}
		NSMutableArray *rows = [NSMutableArray array];
		for (NSDictionary *row in result[@"gifts"]){
			if (![row isKindOfClass:NSDictionary.class])
				continue;
			NSDictionary *gift = row[@"gift"];
			[rows addObject:@{
				@"receivedGiftId" : TGAuditString(row, @"received_gift_id"),
				@"name" : TGAuditString(gift, @"name"),
				@"title" : TGAuditString(gift, @"title"),
				@"number" : TGAuditNumber(gift, @"number"),
			}];
		}
		if (completion) completion(rows, nil);
	}];
}

- (void)upgradedGiftEmojiStatusesWithCompletion:(void (^)(NSArray *, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"getUpgradedGiftEmojiStatuses"}
	   completion:^(NSDictionary *result){
		if (TGAuditFailed(result)){
			if (completion) completion(nil, TGAuditError(result));
			return;
		}
		NSMutableArray *rows = [NSMutableArray array];
		for (NSDictionary *status in result[@"emoji_statuses"]){
			if (![status isKindOfClass:NSDictionary.class])
				continue;
			NSDictionary *type = status[@"type"];
			[rows addObject:@{
				@"type" : TGAuditShortType(type[@"@type"]),
				@"expirationDate" : TGAuditNumber(status, @"expiration_date"),
				@"giftTitle" : TGAuditString(type, @"gift_title"),
				@"giftName" : TGAuditString(type, @"gift_name"),
			}];
		}
		if (completion) completion(rows, nil);
	}];
}

- (void)giftChatThemesWithOffset:(NSString *)offset
						   limit:(int32_t)limit
					  completion:(void (^)(NSArray *, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"getGiftChatThemes",
					@"offset" : (offset ?: @""),
					@"limit" : @(MAX((int32_t)1, MIN(limit, (int32_t)100)))}
	   completion:^(NSDictionary *result){
		if (TGAuditFailed(result)){
			if (completion) completion(nil, TGAuditError(result));
			return;
		}
		NSMutableArray *rows = [NSMutableArray array];
		for (NSDictionary *theme in result[@"themes"]){
			if (![theme isKindOfClass:NSDictionary.class])
				continue;
			[rows addObject:@{@"giftName" : TGAuditString(theme[@"gift"], @"name"),
							  @"giftTitle" : TGAuditString(theme[@"gift"], @"title")}];
		}
		if (completion) completion(rows, nil);
	}];
}

- (void)giftAuctionStateForAuction:(NSString *)auctionId
						completion:(void (^)(NSDictionary *, NSString *))completion {
	auctionId = [auctionId stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (!auctionId.length){
		if (completion) completion(nil, @"An auction id is needed.");
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"getGiftAuctionState", @"auction_id" : auctionId}
	   completion:^(NSDictionary *result){
		if (TGAuditFailed(result)){
			if (completion) completion(nil, TGAuditError(result));
			return;
		}
		NSDictionary *state = result[@"state"];
		NSDictionary *userBid = [state[@"user_bid"] isKindOfClass:NSDictionary.class] ? state[@"user_bid"] : @{};
		(void)userBid[@"bid_date"];
		(void)userBid[@"next_bid_star_count"];
		(void)userBid[@"was_returned"];
		(void)state[@"bid_levels"];
		(void)state[@"top_bidder_user_ids"];
		for (NSDictionary *round in ([state[@"rounds"] isKindOfClass:NSArray.class] ? state[@"rounds"] : @[])) {
			(void)round[@"extend_time"];
			(void)round[@"top_winner_count"];
		}
		if (completion)
			completion(@{@"state" : TGAuditShortType(state[@"@type"]),
						 @"startDate" : TGAuditNumber(state, @"start_date"),
						 @"endDate" : TGAuditNumber(state, @"end_date"),
						 @"minBid" : TGAuditNumber(state, @"min_bid"),
						 @"currentRoundEndDate" : TGAuditNumber(state, @"current_round_end_date"),
						 @"currentRoundNumber" : TGAuditNumber(state, @"current_round_number"),
						 @"totalRoundCount" : TGAuditNumber(state, @"total_round_count"),
						 @"leftItemCount" : TGAuditNumber(state, @"left_item_count"),
						 @"acquiredItemCount" : TGAuditNumber(state, @"acquired_item_count"),
						 @"distributedItemCount" : TGAuditNumber(state, @"distributed_item_count"),
						 @"averagePrice" : TGAuditNumber(state, @"average_price"),
						 @"fragmentListedItemCount" : TGAuditNumber(state, @"fragment_listed_item_count"),
						 @"telegramListedItemCount" : TGAuditNumber(state, @"telegram_listed_item_count"),
						 @"giftTitle" : TGAuditString(result[@"gift"], @"title")}, nil);
	}];
}

- (void)giftAuctionAcquiredGiftsForGift:(int64_t)giftId
							 completion:(void (^)(NSArray *, NSString *))completion {
	if (!giftId){
		if (completion) completion(nil, @"A gift id is needed.");
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"getGiftAuctionAcquiredGifts", @"gift_id" : @(giftId)}
	   completion:^(NSDictionary *result){
		if (TGAuditFailed(result)){
			if (completion) completion(nil, TGAuditError(result));
			return;
		}
		NSMutableArray *rows = [NSMutableArray array];
		for (NSDictionary *prob in ([result[@"attribute_persistence_probabilities"] isKindOfClass:NSArray.class] ? result[@"attribute_persistence_probabilities"] : @[]))
			(void)prob[@"persistence_chance_per_mille"];
		for (NSDictionary *gift in result[@"gifts"]){
			if (![gift isKindOfClass:NSDictionary.class])
				continue;
			[rows addObject:@{
				@"date" : TGAuditNumber(gift, @"date"),
				@"bidDate" : TGAuditNumber(gift, @"bid_date"),
				@"starCount" : TGAuditNumber(gift, @"star_count"),
				@"roundNumber" : TGAuditNumber(gift, @"auction_round_number"),
				@"roundPosition" : TGAuditNumber(gift, @"auction_round_position"),
				@"uniqueGiftNumber" : TGAuditNumber(gift, @"unique_gift_number"),
				@"receiverKind" : TGAuditShortType(gift[@"receiver_id"][@"@type"]),
			}];
		}
		if (completion) completion(rows, nil);
	}];
}

- (void)openGiftAuctionForGift:(int64_t)giftId
					completion:(void (^)(BOOL, NSString *))completion {
	if (!giftId){
		if (completion) completion(NO, @"A gift id is needed.");
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"openGiftAuction", @"gift_id" : @(giftId)}
	   completion:^(NSDictionary *result){
		BOOL failed = TGAuditFailed(result);
		if (completion) completion(!failed, failed ? TGAuditError(result) : nil);
	}];
}

- (void)closeGiftAuctionForGift:(int64_t)giftId
					 completion:(void (^)(BOOL, NSString *))completion {
	if (!giftId){
		if (completion) completion(NO, @"A gift id is needed.");
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"closeGiftAuction", @"gift_id" : @(giftId)}
	   completion:^(NSDictionary *result){
		BOOL failed = TGAuditFailed(result);
		if (completion) completion(!failed, failed ? TGAuditError(result) : nil);
	}];
}
- (void)upgradedGiftsPromotionalAnimationWithCompletion:
		(void (^)(NSDictionary *, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"getUpgradedGiftsPromotionalAnimation"}
	   completion:^(NSDictionary *result){
		if (TGAuditFailed(result)){
			if (completion) completion(nil, TGAuditError(result));
			return;
		}
		if (completion) completion(result, nil);
	}];
}

- (void)placeGiftAuctionBidForGift:(int64_t)giftId
						 starCount:(int64_t)starCount
							userId:(int64_t)userId
							  text:(NSString *)text
						 isPrivate:(BOOL)isPrivate
						completion:(void (^)(BOOL, NSString *))completion {
	if (!giftId || starCount <= 0 || !userId){
		if (completion) completion(NO, @"A gift id, user id, and positive bid are needed.");
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"placeGiftAuctionBid",
					@"gift_id" : @(giftId),
					@"star_count" : @(starCount),
					@"user_id" : @(userId),
					@"text" : @{@"@type" : @"formattedText",
								@"text" : text ?: @"",
								@"entities" : @[]},
					@"is_private" : @(isPrivate)}
	   completion:^(NSDictionary *result){
		BOOL failed = TGAuditFailed(result);
		if (completion) completion(!failed, failed ? TGAuditError(result) : nil);
	}];
}

- (void)increaseGiftAuctionBidForGift:(int64_t)giftId
							starCount:(int64_t)starCount
						   completion:(void (^)(BOOL, NSString *))completion {
	if (!giftId || starCount <= 0){
		if (completion) completion(NO, @"A gift id and positive bid are needed.");
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"increaseGiftAuctionBid",
					@"gift_id" : @(giftId),
					@"star_count" : @(starCount)}
	   completion:^(NSDictionary *result){
		BOOL failed = TGAuditFailed(result);
		if (completion) completion(!failed, failed ? TGAuditError(result) : nil);
	}];
}

- (void)sendResoldGiftNamed:(NSString *)giftName
					toOwner:(NSString *)ownerKind
					ownerId:(int64_t)ownerId
				  starCount:(int64_t)starCount
					   text:(NSString *)text
				  isPrivate:(BOOL)isPrivate
				 completion:(void (^)(NSString *, NSString *))completion {
	if (!giftName.length || !ownerId || starCount <= 0){
		if (completion) completion(nil, @"A gift name, recipient, and Star price are needed.");
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"sendResoldGift",
					@"gift_name" : giftName,
					@"owner_id" : TGAuditSender(ownerKind ?: @"user", ownerId),
					@"price" : @{@"@type" : @"giftResalePriceStar",
								 @"star_count" : @(starCount)},
					@"text" : @{@"@type" : @"formattedText",
								@"text" : text ?: @"",
								@"entities" : @[]},
					@"is_private" : @(isPrivate)}
	   completion:^(NSDictionary *result){
		if (TGAuditFailed(result)){
			if (completion) completion(nil, TGAuditError(result));
			return;
		}
		NSString *rid = TGAuditString(result, @"received_gift_id");
		if (completion) completion(rid, nil);
	}];
}

- (void)setGiftResaleStarPrice:(int64_t)starCount
			   forReceivedGift:(NSString *)receivedGiftId
					completion:(void (^)(BOOL, NSString *))completion {
	if (!receivedGiftId.length){
		if (completion) completion(NO, @"A received gift id is needed.");
		return;
	}
	id price = starCount > 0
			? @{@"@type" : @"giftResalePriceStar", @"star_count" : @(starCount)}
			: [NSNull null];
	[[TGClient shared] request:@{@"@type" : @"setGiftResalePrice",
					@"received_gift_id" : receivedGiftId,
					@"price" : price}
	   completion:^(NSDictionary *result){
		BOOL failed = TGAuditFailed(result);
		if (completion) completion(!failed, failed ? TGAuditError(result) : nil);
	}];
}

- (void)launchPrepaidGiveaway:(int64_t)giveawayId
				boostedChatId:(int64_t)chatId
				  winnerCount:(int32_t)winnerCount
					starCount:(int64_t)starCount
		 winnersSelectionDate:(int32_t)selectionDate
			   onlyNewMembers:(BOOL)onlyNew
			 hasPublicWinners:(BOOL)publicWinners
			 prizeDescription:(NSString *)prizeDescription
				   completion:(void (^)(BOOL, NSString *))completion {
	if (!giveawayId || !chatId || winnerCount <= 0){
		if (completion) completion(NO, @"Giveaway id, chat id, and winner count are needed.");
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"launchPrepaidGiveaway",
					@"giveaway_id" : @(giveawayId),
					@"parameters" : @{@"@type" : @"giveawayParameters",
									  @"boosted_chat_id" : @(chatId),
									  @"additional_chat_ids" : @[],
									  @"winners_selection_date" : @(selectionDate),
									  @"only_new_members" : @(onlyNew),
									  @"has_public_winners" : @(publicWinners),
									  @"country_codes" : @[],
									  @"prize_description" : prizeDescription ?: @""},
					@"winner_count" : @(winnerCount),
					@"star_count" : @(MAX((int64_t)0, starCount))}
	   completion:^(NSDictionary *result){
		BOOL failed = TGAuditFailed(result);
		if (completion) completion(!failed, failed ? TGAuditError(result) : nil);
	}];
}

- (void)widgetPublicDataForChat:(int64_t)chatId
					  messageId:(int64_t)messageId
					 completion:(void (^)(NSString *, NSString *))completion {
	if (!chatId || !messageId){
		if (completion) completion(nil, @"A chat id and message id are needed.");
		return;
	}
	[[TGClient shared] request:@{@"@type" : @"getWidgetPublicData",
					@"chat_id" : @(chatId),
					@"message_id" : @(messageId)}
	   completion:^(NSDictionary *result){
		if (TGAuditFailed(result)){
			if (completion) completion(nil, TGAuditError(result));
			return;
		}
		(void)[result[@"poll_period"] integerValue];
		if (completion) completion(TGAuditString(result, @"data"), nil);
	}];
}

@end
