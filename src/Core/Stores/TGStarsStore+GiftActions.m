//
// TGStarsStore+GiftActions.m - gift, star subscription, paid reaction, boost, and business star actions.
//
#import "TGStarsStore.h"
#import "TGClient.h"

static BOOL TGGiftActOK(NSDictionary *r) {
	return [r isKindOfClass:NSDictionary.class] && ![r[@"@type"] isEqualToString:@"error"];
}

static NSString *TGGiftActErr(NSDictionary *r) {
	NSString *m = r[@"message"];
	return ([m isKindOfClass:NSString.class] && m.length) ? m : @"An error occurred.";
}

static NSDictionary *TGGiftSender(NSString *kind, int64_t ident) {
	if ([kind isEqualToString:@"chat"])
		return @{@"@type" : @"messageSenderChat", @"chat_id" : @(ident)};
	return @{@"@type" : @"messageSenderUser", @"user_id" : @(ident)};
}

@implementation TGStarsStore (GiftActions)

- (void)toggleGiftIsSaved:(NSString *)receivedGiftId saved:(BOOL)saved
			   completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"toggleGiftIsSaved",
								 @"received_gift_id" : (receivedGiftId ?: @""),
								 @"is_saved" : @(saved)}
	   completion:^(NSDictionary *r){
		BOOL ok = TGGiftActOK(r);
		if (completion) completion(ok, ok ? nil : TGGiftActErr(r));
	}];
}

- (void)setPinnedGifts:(NSArray *)receivedGiftIds ownerKind:(NSString *)ownerKind
			   ownerId:(int64_t)ownerId completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"setPinnedGifts",
								 @"owner_id" : TGGiftSender(ownerKind, ownerId),
								 @"received_gift_ids" : (receivedGiftIds ?: @[])}
	   completion:^(NSDictionary *r){
		BOOL ok = TGGiftActOK(r);
		if (completion) completion(ok, ok ? nil : TGGiftActErr(r));
	}];
}

- (void)toggleChatGiftNotificationsForChat:(int64_t)chatId enabled:(BOOL)enabled
								completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"toggleChatGiftNotifications",
								 @"chat_id" : @(chatId),
								 @"are_enabled" : @(enabled)}
	   completion:^(NSDictionary *r){
		BOOL ok = TGGiftActOK(r);
		if (completion) completion(ok, ok ? nil : TGGiftActErr(r));
	}];
}

- (void)setUpgradedGiftColorsId:(int64_t)colorsId completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"setUpgradedGiftColors",
								 @"upgraded_gift_colors_id" : @(colorsId)}
	   completion:^(NSDictionary *r){
		BOOL ok = TGGiftActOK(r);
		if (completion) completion(ok, ok ? nil : TGGiftActErr(r));
	}];
}

- (void)sellGift:(NSString *)receivedGiftId connection:(NSString *)connectionId
	  completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"sellGift",
								 @"business_connection_id" : (connectionId ?: @""),
								 @"received_gift_id" : (receivedGiftId ?: @"")}
	   completion:^(NSDictionary *r){
		BOOL ok = TGGiftActOK(r);
		if (completion) completion(ok, ok ? nil : TGGiftActErr(r));
	}];
}

- (void)deleteGift:(NSString *)receivedGiftId connection:(NSString *)connectionId
		completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"deleteGift",
								 @"business_connection_id" : (connectionId ?: @""),
								 @"received_gift_id" : (receivedGiftId ?: @"")}
	   completion:^(NSDictionary *r){
		BOOL ok = TGGiftActOK(r);
		if (completion) completion(ok, ok ? nil : TGGiftActErr(r));
	}];
}

- (void)upgradeGift:(NSString *)receivedGiftId connection:(NSString *)connectionId
		keepDetails:(BOOL)keepDetails starCount:(int64_t)starCount
		 completion:(void (^)(NSDictionary *, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"upgradeGift",
								 @"business_connection_id" : (connectionId ?: @""),
								 @"received_gift_id" : (receivedGiftId ?: @""),
								 @"keep_original_details" : @(keepDetails),
								 @"star_count" : @(MAX((int64_t)0, starCount))}
	   completion:^(NSDictionary *r){
		if (!TGGiftActOK(r)){ if (completion) completion(nil, TGGiftActErr(r)); return; }
		if (completion) completion(r, nil);
	}];
}

- (void)buyGiftUpgradeForOwner:(NSString *)ownerKind ownerId:(int64_t)ownerId
						  hash:(NSString *)prepaidHash starCount:(int64_t)starCount
					completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"buyGiftUpgrade",
								 @"owner_id" : TGGiftSender(ownerKind, ownerId),
								 @"prepaid_upgrade_hash" : (prepaidHash ?: @""),
								 @"star_count" : @(MAX((int64_t)0, starCount))}
	   completion:^(NSDictionary *r){
		BOOL ok = TGGiftActOK(r);
		if (completion) completion(ok, ok ? nil : TGGiftActErr(r));
	}];
}

- (void)craftGiftWithReceivedIds:(NSArray *)receivedGiftIds
					  completion:(void (^)(NSDictionary *, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"craftGift",
								 @"received_gift_ids" : (receivedGiftIds ?: @[])}
	   completion:^(NSDictionary *r){
		if (!TGGiftActOK(r)){ if (completion) completion(nil, TGGiftActErr(r)); return; }
		if (completion) completion(r, nil);
	}];
}

- (void)transferGift:(NSString *)receivedGiftId connection:(NSString *)connectionId
		newOwnerKind:(NSString *)ownerKind newOwnerId:(int64_t)ownerId
		   starCount:(int64_t)starCount completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"transferGift",
								 @"business_connection_id" : (connectionId ?: @""),
								 @"received_gift_id" : (receivedGiftId ?: @""),
								 @"new_owner_id" : TGGiftSender(ownerKind, ownerId),
								 @"star_count" : @(MAX((int64_t)0, starCount))}
	   completion:^(NSDictionary *r){
		BOOL ok = TGGiftActOK(r);
		if (completion) completion(ok, ok ? nil : TGGiftActErr(r));
	}];
}

- (void)wearGift:(NSDictionary *)gift completion:(void (^)(BOOL, NSString *))completion {
	id status = !gift ? [NSNull null] : @{@"@type" : @"emojiStatus", @"expiration_date" : @0,
			@"type" : @{@"@type" : @"emojiStatusTypeUpgradedGift", @"upgraded_gift_id" : gift[@"uniqueGiftId"] ?: @0}};
	[[TGClient shared] request:@{@"@type" : @"setEmojiStatus", @"emoji_status" : status}
	   completion:^(NSDictionary *r){
		BOOL ok = TGGiftActOK(r);
		if (completion) completion(ok, ok ? nil : TGGiftActErr(r));
	}];
}

- (void)setGiftTheme:(NSString *)giftName forChat:(int64_t)chatId
		  completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"setChatTheme", @"chat_id" : @(chatId),
								 @"theme" : @{@"@type" : @"inputChatThemeGift", @"name" : giftName ?: @""}}
	   completion:^(NSDictionary *r){
		BOOL ok = TGGiftActOK(r);
		if (completion) completion(ok, ok ? nil : TGGiftActErr(r));
	}];
}

- (void)dropGiftOriginalDetails:(NSString *)receivedGiftId starCount:(int64_t)starCount
					 completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"dropGiftOriginalDetails",
								 @"received_gift_id" : (receivedGiftId ?: @""),
								 @"star_count" : @(MAX((int64_t)0, starCount))}
	   completion:^(NSDictionary *r){
		BOOL ok = TGGiftActOK(r);
		if (completion) completion(ok, ok ? nil : TGGiftActErr(r));
	}];
}

- (void)sendGiftPurchaseOfferForOwner:(NSString *)ownerKind ownerId:(int64_t)ownerId
							 giftName:(NSString *)giftName starPrice:(int64_t)starCount
							 duration:(int32_t)duration paidMessageStarCount:(int64_t)paidMessageStarCount
						   completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"sendGiftPurchaseOffer",
								 @"owner_id" : TGGiftSender(ownerKind, ownerId),
								 @"gift_name" : (giftName ?: @""),
								 @"price" : @{@"@type" : @"giftResalePriceStar", @"star_count" : @(MAX((int64_t)1, starCount))},
								 @"duration" : @(MAX((int32_t)3600, duration)),
								 @"paid_message_star_count" : @(MAX((int64_t)0, paidMessageStarCount))}
	   completion:^(NSDictionary *r){
		BOOL ok = TGGiftActOK(r);
		if (completion) completion(ok, ok ? nil : TGGiftActErr(r));
	}];
}

- (void)processGiftPurchaseOfferMessage:(int64_t)messageId accept:(BOOL)accept
							 completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"processGiftPurchaseOffer",
								 @"message_id" : @(messageId),
								 @"accept" : @(accept)}
	   completion:^(NSDictionary *r){
		BOOL ok = TGGiftActOK(r);
		if (completion) completion(ok, ok ? nil : TGGiftActErr(r));
	}];
}

- (void)giftMintingUrlForReceivedId:(NSString *)receivedGiftId
						 completion:(void (^)(NSString *, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"getGiftMintingUrl",
								 @"received_gift_id" : (receivedGiftId ?: @"")}
	   completion:^(NSDictionary *r){
		if (!TGGiftActOK(r)){ if (completion) completion(nil, TGGiftActErr(r)); return; }
		if (completion) completion(r[@"url"] ?: @"", nil);
	}];
}

- (void)mintGift:(NSString *)receivedGiftId keepOnProfile:(BOOL)keepOnProfile
	  completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"mintGift",
								 @"received_gift_id" : (receivedGiftId ?: @""),
								 @"keep_on_profile" : @(keepOnProfile)}
	   completion:^(NSDictionary *r){
		BOOL ok = TGGiftActOK(r);
		if (completion) completion(ok, ok ? nil : TGGiftActErr(r));
	}];
}

- (void)upgradedGiftDepositInfoForOwner:(NSString *)ownerKind ownerId:(int64_t)ownerId
								   name:(NSString *)name hideSender:(BOOL)hideSender
							 completion:(void (^)(NSDictionary *, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"getUpgradedGiftDepositInfo",
								 @"owner_id" : TGGiftSender(ownerKind, ownerId),
								 @"name" : (name ?: @""),
								 @"hide_sender" : @(hideSender)}
	   completion:^(NSDictionary *r){
		if (!TGGiftActOK(r)){ if (completion) completion(nil, TGGiftActErr(r)); return; }
		if (completion) completion(r, nil);
	}];
}

- (void)displayUpgradedGiftForOwner:(NSString *)ownerKind ownerId:(int64_t)ownerId
							   name:(NSString *)name completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"displayUpgradedGift",
								 @"owner_id" : TGGiftSender(ownerKind, ownerId),
								 @"name" : (name ?: @"")}
	   completion:^(NSDictionary *r){
		BOOL ok = TGGiftActOK(r);
		if (completion) completion(ok, ok ? nil : TGGiftActErr(r));
	}];
}

- (void)reorderGiftCollection:(int32_t)collectionId ownerKind:(NSString *)ownerKind
					  ownerId:(int64_t)ownerId receivedGiftIds:(NSArray *)receivedGiftIds
				   completion:(void (^)(NSDictionary *, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"reorderGiftCollectionGifts",
								 @"owner_id" : TGGiftSender(ownerKind, ownerId),
								 @"collection_id" : @(collectionId),
								 @"received_gift_ids" : (receivedGiftIds ?: @[])}
	   completion:^(NSDictionary *r){
		if (!TGGiftActOK(r)){ if (completion) completion(nil, TGGiftActErr(r)); return; }
		if (completion) completion(r, nil);
	}];
}

- (void)giftOnChainListingTransactionForName:(NSString *)giftName gramAmount:(int64_t)gramAmount
								  completion:(void (^)(NSDictionary *, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"getGiftOnChainListingTransaction",
								 @"gift_name" : (giftName ?: @""),
								 @"gram_amount" : @(MAX((int64_t)0, gramAmount))}
	   completion:^(NSDictionary *r){
		if (!TGGiftActOK(r)){ if (completion) completion(nil, TGGiftActErr(r)); return; }
		if (completion) completion(r, nil);
	}];
}

- (void)giftOnChainDelistingTransactionForName:(NSString *)giftName
									completion:(void (^)(NSDictionary *, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"getGiftOnChainDelistingTransaction",
								 @"gift_name" : (giftName ?: @"")}
	   completion:^(NSDictionary *r){
		if (!TGGiftActOK(r)){ if (completion) completion(nil, TGGiftActErr(r)); return; }
		if (completion) completion(r, nil);
	}];
}

- (void)editUserStarSubscriptionForUser:(int64_t)userId chargeId:(NSString *)chargeId
							   canceled:(BOOL)canceled completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"editUserStarSubscription",
								 @"user_id" : @(userId),
								 @"telegram_payment_charge_id" : (chargeId ?: @""),
								 @"is_canceled" : @(canceled)}
	   completion:^(NSDictionary *r){
		BOOL ok = TGGiftActOK(r);
		if (completion) completion(ok, ok ? nil : TGGiftActErr(r));
	}];
}

- (void)userChatBoostsInChat:(int64_t)chatId userId:(int64_t)userId
				  completion:(void (^)(NSArray *, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"getUserChatBoosts",
								 @"chat_id" : @(chatId),
								 @"user_id" : @(userId)}
	   completion:^(NSDictionary *r){
		if (!TGGiftActOK(r)){ if (completion) completion(nil, TGGiftActErr(r)); return; }
		NSArray *list = [r[@"boosts"] isKindOfClass:NSArray.class] ? r[@"boosts"] : @[];
		if (completion) completion(list, nil);
	}];
}

- (void)removePendingPaidMessageReactionsInChat:(int64_t)chatId messageId:(int64_t)messageId
									 completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"removePendingPaidMessageReactions",
								 @"chat_id" : @(chatId),
								 @"message_id" : @(messageId)}
	   completion:^(NSDictionary *r){
		BOOL ok = TGGiftActOK(r);
		if (completion) completion(ok, ok ? nil : TGGiftActErr(r));
	}];
}

- (void)setPaidMessageReactionType:(NSString *)reactionType inChat:(int64_t)chatId
						   messageId:(int64_t)messageId completion:(void (^)(BOOL, NSString *))completion {
	NSString *t = ([reactionType hasPrefix:@"paidReactionType"] ? reactionType : @"paidReactionTypeRegular");
	[[TGClient shared] request:@{@"@type" : @"setPaidMessageReactionType",
								 @"chat_id" : @(chatId),
								 @"message_id" : @(messageId),
								 @"type" : @{@"@type" : t}}
	   completion:^(NSDictionary *r){
		BOOL ok = TGGiftActOK(r);
		if (completion) completion(ok, ok ? nil : TGGiftActErr(r));
	}];
}

- (void)businessAccountStarAmountForConnection:(NSString *)connectionId
									completion:(void (^)(NSDictionary *, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"getBusinessAccountStarAmount",
								 @"business_connection_id" : (connectionId ?: @"")}
	   completion:^(NSDictionary *r){
		if (!TGGiftActOK(r)){ if (completion) completion(nil, TGGiftActErr(r)); return; }
		if (completion) completion(r, nil);
	}];
}

- (void)transferBusinessAccountStarsForConnection:(NSString *)connectionId starCount:(int64_t)starCount
									   completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"transferBusinessAccountStars",
								 @"business_connection_id" : (connectionId ?: @""),
								 @"star_count" : @(MAX((int64_t)1, starCount))}
	   completion:^(NSDictionary *r){
		BOOL ok = TGGiftActOK(r);
		if (completion) completion(ok, ok ? nil : TGGiftActErr(r));
	}];
}

- (void)setBusinessAccountGiftSettingsForConnection:(NSString *)connectionId showGiftButton:(BOOL)showGiftButton
										 completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"setBusinessAccountGiftSettings",
								 @"business_connection_id" : (connectionId ?: @""),
								 @"settings" : @{@"@type" : @"giftSettings",
												 @"show_gift_button" : @(showGiftButton),
												 @"accepted_gift_types" : @{@"@type" : @"acceptedGiftTypes",
																			@"unlimited_gifts" : @YES,
																			@"limited_gifts" : @YES,
																			@"upgraded_gifts" : @YES,
																			@"premium_subscription" : @YES}}}
	   completion:^(NSDictionary *r){
		BOOL ok = TGGiftActOK(r);
		if (completion) completion(ok, ok ? nil : TGGiftActErr(r));
	}];
}

@end
