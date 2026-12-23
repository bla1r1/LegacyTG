//
// TGGiftFlatten.m - flatten TDLib receivedGift records down to row and viewer fields.
//
#import "TGGiftFlatten.h"
#import "TGLocalization.h"

NSString *TGGiftRarityText(NSDictionary *rarity) {
	if (![rarity isKindOfClass:NSDictionary.class])
		return @"";
	NSString *type = [rarity[@"@type"] isKindOfClass:NSString.class] ? rarity[@"@type"] : @"";
	if ([type isEqualToString:@"upgradedGiftAttributeRarityPerMille"]) {
		NSInteger perMille = [rarity[@"per_mille"] integerValue];
		if (perMille <= 0)
			return @"<0.1%";
		NSString *number = [NSString stringWithFormat:@"%0.1f", perMille * 0.1];
		if ([number hasSuffix:@".0"])
			number = [number substringToIndex:number.length - 2];
		return [number stringByAppendingString:@"%"];
	}
	NSDictionary *names = @{
		@"upgradedGiftAttributeRarityUncommon"  : @[@"Gift.Attribute.Uncommon", @"uncommon"],
		@"upgradedGiftAttributeRarityRare"      : @[@"Gift.Attribute.Rare", @"rare"],
		@"upgradedGiftAttributeRarityEpic"      : @[@"Gift.Attribute.Epic", @"epic"],
		@"upgradedGiftAttributeRarityLegendary" : @[@"Gift.Attribute.Legendary", @"legendary"],
	};
	NSArray *name = names[type];
	return name ? TGLocalizedKey(name[0], name[1]) : @"";
}

/// A MessageSender as @{userId} or @{chatId}; nil for none.
static void TGGiftPutSender(NSMutableDictionary *out, NSString *prefix, id sender) {
	if (![sender isKindOfClass:NSDictionary.class])
		return;
	int64_t userId = [sender[@"user_id"] longLongValue];
	int64_t chatId = [sender[@"chat_id"] longLongValue];
	if (userId)
		out[[prefix stringByAppendingString:@"UserId"]] = @(userId);
	else if (chatId)
		out[[prefix stringByAppendingString:@"ChatId"]] = @(chatId);
}

/// Resolves still picture file id from a sticker: prefers an explicit still
/// picture thumbnail (webp, jpeg, png), falling back to the sticker's own
/// file id only when the sticker is a still WebP image.
static NSNumber *TGExtractPictureFileId(NSDictionary *sticker) {
	if (![sticker isKindOfClass:[NSDictionary class]])
		return nil;

	NSDictionary *thumbnail = [sticker[@"thumbnail"] isKindOfClass:[NSDictionary class]]
			? sticker[@"thumbnail"] : nil;
	if (thumbnail) {
		id formatObj = thumbnail[@"format"];
		NSString *thumbFormat = [formatObj isKindOfClass:[NSDictionary class]]
				? formatObj[@"@type"]
				: ([formatObj isKindOfClass:[NSString class]] ? formatObj : @"");
		BOOL thumbIsPicture = [thumbFormat isEqualToString:@"thumbnailFormatWebp"] ||
							  [thumbFormat isEqualToString:@"thumbnailFormatJpeg"] ||
							  [thumbFormat isEqualToString:@"thumbnailFormatPng"];
		if (thumbIsPicture) {
			id fileObj = thumbnail[@"file"];
			id fileId = [fileObj isKindOfClass:[NSDictionary class]] ? fileObj[@"id"] : fileObj;
			if ([fileId respondsToSelector:@selector(intValue)] && [fileId intValue] > 0)
				return @([fileId intValue]);
		}
	}

	id formatObj = sticker[@"format"];
	NSString *stickerFormat = [formatObj isKindOfClass:[NSDictionary class]]
			? formatObj[@"@type"]
			: ([formatObj isKindOfClass:[NSString class]] ? formatObj : @"");
	if ([stickerFormat isEqualToString:@"stickerFormatWebp"]) {
		id stickerFile = sticker[@"sticker"];
		id fileId = [stickerFile isKindOfClass:[NSDictionary class]] ? stickerFile[@"id"] : stickerFile;
		if ([fileId respondsToSelector:@selector(intValue)] && [fileId intValue] > 0)
			return @([fileId intValue]);
	}

	return nil;
}

static NSNumber *TGExtractStickerFileId(NSDictionary *sticker) {
	if (![sticker isKindOfClass:[NSDictionary class]])
		return nil;
	id stickerFile = sticker[@"sticker"];
	id fileId = [stickerFile isKindOfClass:[NSDictionary class]] ? stickerFile[@"id"] : stickerFile;
	if ([fileId respondsToSelector:@selector(intValue)] && [fileId intValue] > 0)
		return @([fileId intValue]);
	return nil;
}

static NSString *TGExtractStickerFormat(NSDictionary *sticker) {
	if (![sticker isKindOfClass:[NSDictionary class]])
		return @"";
	id formatObj = sticker[@"format"];
	NSString *rawFormat = [formatObj isKindOfClass:[NSDictionary class]]
			? formatObj[@"@type"]
			: ([formatObj isKindOfClass:[NSString class]] ? formatObj : @"");
	if ([rawFormat isEqualToString:@"stickerFormatTgs"] || [rawFormat isEqualToString:@"tgs"])
		return @"tgs";
	if ([rawFormat isEqualToString:@"stickerFormatWebm"] || [rawFormat isEqualToString:@"webm"])
		return @"webm";
	if ([rawFormat isEqualToString:@"stickerFormatWebp"] || [rawFormat isEqualToString:@"webp"])
		return @"webp";
	return @"";
}

NSDictionary *TGFlattenReceivedGift(NSDictionary *receivedGift) {
	if (![receivedGift isKindOfClass:[NSDictionary class]])
		return nil;

	NSString *receivedGiftId = @"";
	id rawRId = receivedGift[@"received_gift_id"];
	if ([rawRId isKindOfClass:[NSString class]]) {
		receivedGiftId = rawRId;
	} else if ([rawRId respondsToSelector:@selector(stringValue)]) {
		receivedGiftId = [rawRId stringValue];
	}

	int64_t senderUserId = 0;
	int64_t senderChatId = 0;
	id senderId = receivedGift[@"sender_id"];
	if ([senderId isKindOfClass:[NSDictionary class]]) {
		id uid = senderId[@"user_id"];
		if ([uid respondsToSelector:@selector(longLongValue)])
			senderUserId = [uid longLongValue];
		id cid = senderId[@"chat_id"];
		if ([cid respondsToSelector:@selector(longLongValue)])
			senderChatId = [cid longLongValue];
	}
	if (senderUserId == 0 && [receivedGift[@"sender_user_id"] respondsToSelector:@selector(longLongValue)])
		senderUserId = [receivedGift[@"sender_user_id"] longLongValue];
	if (senderChatId == 0 && [receivedGift[@"sender_chat_id"] respondsToSelector:@selector(longLongValue)])
		senderChatId = [receivedGift[@"sender_chat_id"] longLongValue];

	int32_t date = 0;
	id rawDate = receivedGift[@"date"];
	if ([rawDate respondsToSelector:@selector(intValue)])
		date = [rawDate intValue];

	NSString *note = @"";
	id rawText = receivedGift[@"text"];
	if ([rawText isKindOfClass:[NSDictionary class]]) {
		id inner = rawText[@"text"];
		if ([inner isKindOfClass:[NSString class]])
			note = inner;
	} else if ([rawText isKindOfClass:[NSString class]]) {
		note = rawText;
	}
	if (note.length == 0) {
		id rawMsg = receivedGift[@"message"];
		if ([rawMsg isKindOfClass:[NSDictionary class]] && [rawMsg[@"text"] isKindOfClass:[NSString class]])
			note = rawMsg[@"text"];
		else if ([rawMsg isKindOfClass:[NSString class]])
			note = rawMsg;
	}

	BOOL isPrivate = [receivedGift[@"is_private"] respondsToSelector:@selector(boolValue)]
			? [receivedGift[@"is_private"] boolValue] : NO;
	BOOL isSaved = [receivedGift[@"is_saved"] respondsToSelector:@selector(boolValue)]
			? [receivedGift[@"is_saved"] boolValue] : NO;
	BOOL isPinned = [receivedGift[@"is_pinned"] respondsToSelector:@selector(boolValue)]
			? [receivedGift[@"is_pinned"] boolValue] : NO;
	BOOL canBeUpgraded = [receivedGift[@"can_be_upgraded"] respondsToSelector:@selector(boolValue)]
			? [receivedGift[@"can_be_upgraded"] boolValue] : NO;
	BOOL canBeTransferred = [receivedGift[@"can_be_transferred"] respondsToSelector:@selector(boolValue)]
			? [receivedGift[@"can_be_transferred"] boolValue] : NO;
	BOOL wasRefunded = [receivedGift[@"was_refunded"] respondsToSelector:@selector(boolValue)]
			? [receivedGift[@"was_refunded"] boolValue] : NO;

	int64_t sellStarCount = 0;
	id rawSell = receivedGift[@"sell_star_count"];
	if ([rawSell respondsToSelector:@selector(longLongValue)])
		sellStarCount = [rawSell longLongValue];

	BOOL isCollectible = NO;
	NSDictionary *giftObj = nil;
	id rawGift = receivedGift[@"gift"];
	if ([rawGift isKindOfClass:[NSDictionary class]]) {
		NSString *type = rawGift[@"@type"];
		if ([type isEqualToString:@"sentGiftUpgraded"]) {
			isCollectible = YES;
			id inner = rawGift[@"gift"];
			giftObj = [inner isKindOfClass:[NSDictionary class]] ? inner : rawGift;
		} else if ([type isEqualToString:@"sentGiftRegular"]) {
			isCollectible = NO;
			id inner = rawGift[@"gift"];
			giftObj = [inner isKindOfClass:[NSDictionary class]] ? inner : rawGift;
		} else if ([type isEqualToString:@"upgradedGift"]) {
			isCollectible = YES;
			giftObj = rawGift;
		} else if ([type isEqualToString:@"gift"]) {
			isCollectible = NO;
			giftObj = rawGift;
		} else {
			id inner = rawGift[@"gift"];
			if ([inner isKindOfClass:[NSDictionary class]]) {
				NSString *innerType = inner[@"@type"];
				if ([innerType isEqualToString:@"upgradedGift"] || inner[@"model"] != nil)
					isCollectible = YES;
				giftObj = inner;
			} else {
				if (rawGift[@"model"] != nil || rawGift[@"backdrop"] != nil)
					isCollectible = YES;
				giftObj = rawGift;
			}
		}
	}

	NSMutableDictionary *out = [NSMutableDictionary dictionaryWithDictionary:@{
		@"receivedGiftId"  : receivedGiftId,
		@"senderUserId"    : @(senderUserId),
		@"senderChatId"    : @(senderChatId),
		@"date"            : @(date),
		@"note"            : note,
		@"isPrivate"       : @(isPrivate),
		@"isSaved"         : @(isSaved),
		@"isPinned"        : @(isPinned),
		@"canBeUpgraded"   : @(canBeUpgraded),
		@"canBeTransferred": @(canBeTransferred),
		@"wasRefunded"     : @(wasRefunded),
		@"collectionIds"   : ([receivedGift[@"collection_ids"] isKindOfClass:NSArray.class] ? receivedGift[@"collection_ids"] : @[]),
		@"craftDate"       : @([receivedGift[@"craft_date"] longLongValue]),
		@"dropOriginalDetailsStarCount" : @([receivedGift[@"drop_original_details_star_count"] longLongValue]),
		@"exportDate"      : @([receivedGift[@"export_date"] longLongValue]),
		@"mintDate"        : @([receivedGift[@"mint_date"] longLongValue]),
		@"isUpgradeSeparate" : @([receivedGift[@"is_upgrade_separate"] boolValue]),
		@"nextResaleDate"  : @([receivedGift[@"next_resale_date"] longLongValue]),
		@"nextTransferDate": @([receivedGift[@"next_transfer_date"] longLongValue]),
		@"prepaidUpgradeHash" : ([receivedGift[@"prepaid_upgrade_hash"] isKindOfClass:NSString.class] ? receivedGift[@"prepaid_upgrade_hash"] : @""),
		@"prepaidUpgradeStarCount" : @([receivedGift[@"prepaid_upgrade_star_count"] longLongValue]),
		@"transferStarCount" : @([receivedGift[@"transfer_star_count"] longLongValue]),
		@"sellStarCount"   : @(sellStarCount),
		@"canBeDeleted"    : @([receivedGift[@"can_be_deleted"] boolValue]),
		@"wasConverted"    : @([receivedGift[@"was_converted"] boolValue]),
		@"upgradedReceivedGiftId" : ([receivedGift[@"upgraded_received_gift_id"] isKindOfClass:NSString.class] ? receivedGift[@"upgraded_received_gift_id"] : @""),
		@"isCollectible"   : @(isCollectible),
	}];

	if (note.length > 0)
		out[@"message"] = note;

	if (isCollectible) {
		NSString *title = [giftObj[@"title"] isKindOfClass:[NSString class]] ? giftObj[@"title"] : @"";
		out[@"title"] = title;

		int32_t number = 0;
		id rawNum = giftObj[@"number"] ?: receivedGift[@"unique_gift_number"];
		if ([rawNum respondsToSelector:@selector(intValue)])
			number = [rawNum intValue];
		out[@"number"] = @(number);

		NSDictionary *model = [giftObj[@"model"] isKindOfClass:[NSDictionary class]] ? giftObj[@"model"] : nil;
		NSString *modelName = [model[@"name"] isKindOfClass:[NSString class]] ? model[@"name"] : @"";
		out[@"modelName"] = modelName;

		NSDictionary *modelSticker = [model[@"sticker"] isKindOfClass:[NSDictionary class]] ? model[@"sticker"] : nil;
		NSNumber *modelThumbFileId = TGExtractPictureFileId(modelSticker);
		if (modelThumbFileId)
			out[@"modelThumbFileId"] = modelThumbFileId;

		NSNumber *modelStickerFileId = TGExtractStickerFileId(modelSticker);
		if (modelStickerFileId)
			out[@"modelStickerFileId"] = modelStickerFileId;
		NSString *modelStickerFormat = TGExtractStickerFormat(modelSticker);
		if (modelStickerFormat.length)
			out[@"modelStickerFormat"] = modelStickerFormat;

		// What the page's actions need: its link name, the kind it crafts
		// from, and what the server lets the reader do with it.
		out[@"giftName"] = [giftObj[@"name"] isKindOfClass:NSString.class] ? giftObj[@"name"] : @"";
		out[@"uniqueGiftId"] = giftObj[@"id"] ?: @0;
		out[@"giftId"] = @([giftObj[@"regular_gift_id"] longLongValue]);
		out[@"craftPerMille"] = @([giftObj[@"craft_probability_per_mille"] integerValue]);
		out[@"canOffer"] = @([giftObj[@"can_send_purchase_offer"] boolValue]);
		out[@"canBeTheme"] = @([giftObj[@"is_theme_available"] boolValue]);
		out[@"themeChatId"] = @([giftObj[@"used_theme_chat_id"] longLongValue]);
		out[@"onBlockchain"] = @([giftObj[@"gift_address"] isKindOfClass:NSString.class] &&
				[giftObj[@"gift_address"] length] > 0);
		NSDictionary *stickerKind = [modelSticker[@"full_type"] isKindOfClass:NSDictionary.class]
				? modelSticker[@"full_type"] : nil;
		out[@"modelEmojiId"] = @([stickerKind[@"custom_emoji_id"] longLongValue]);

		NSDictionary *symbol = [giftObj[@"symbol"] isKindOfClass:[NSDictionary class]] ? giftObj[@"symbol"] : nil;
		NSString *symbolName = [symbol[@"name"] isKindOfClass:[NSString class]] ? symbol[@"name"] : @"";
		out[@"symbolName"] = symbolName;

		NSDictionary *backdrop = [giftObj[@"backdrop"] isKindOfClass:[NSDictionary class]] ? giftObj[@"backdrop"] : nil;
		NSString *backdropName = [backdrop[@"name"] isKindOfClass:[NSString class]] ? backdrop[@"name"] : @"";
		out[@"backdropName"] = backdropName;

		// What official's unique gift table adds: the rarity beside each
		// attribute, the owner and the chat hosting the gift, how many of
		// the kind exist, and who first gave it (GiftViewScreen.swift).
		out[@"modelRarity"] = TGGiftRarityText(model[@"rarity"]);
		out[@"symbolRarity"] = TGGiftRarityText(symbol[@"rarity"]);
		out[@"backdropRarity"] = TGGiftRarityText(backdrop[@"rarity"]);
		out[@"issuedCount"] = @([giftObj[@"total_upgraded_count"] longLongValue]);
		out[@"issuedTotal"] = @([giftObj[@"max_upgraded_count"] longLongValue]);
		TGGiftPutSender(out, @"owner", giftObj[@"owner_id"]);
		if ([giftObj[@"owner_name"] isKindOfClass:NSString.class])
			out[@"ownerName"] = giftObj[@"owner_name"];
		TGGiftPutSender(out, @"host", giftObj[@"host_id"]);
		if ([giftObj[@"publisher_chat_id"] longLongValue])
			out[@"publisherChatId"] = @([giftObj[@"publisher_chat_id"] longLongValue]);
		NSDictionary *original = [giftObj[@"original_details"] isKindOfClass:NSDictionary.class]
				? giftObj[@"original_details"] : nil;
		if (original) {
			TGGiftPutSender(out, @"originalSender", original[@"sender_id"]);
			TGGiftPutSender(out, @"originalReceiver", original[@"receiver_id"]);
			out[@"originalDate"] = @([original[@"date"] longLongValue]);
			NSDictionary *text = [original[@"text"] isKindOfClass:NSDictionary.class] ? original[@"text"] : nil;
			if ([text[@"text"] isKindOfClass:NSString.class])
				out[@"originalText"] = text[@"text"];
		}

		NSDictionary *colors = [backdrop[@"colors"] isKindOfClass:[NSDictionary class]]
				? backdrop[@"colors"]
				: ([giftObj[@"backdrop_colors"] isKindOfClass:[NSDictionary class]] ? giftObj[@"backdrop_colors"] : nil);
		if (colors) {
			id c = colors[@"center_color"];
			if ([c respondsToSelector:@selector(intValue)])
				out[@"backdropCenterColor"] = @([c intValue]);
			id e = colors[@"edge_color"];
			if ([e respondsToSelector:@selector(intValue)])
				out[@"backdropEdgeColor"] = @([e intValue]);
			id t = colors[@"text_color"];
			if ([t respondsToSelector:@selector(intValue)])
				out[@"backdropTextColor"] = @([t intValue]);
		}
	} else {
		int64_t giftId = 0;
		id rawGId = giftObj[@"id"];
		if ([rawGId respondsToSelector:@selector(longLongValue)])
			giftId = [rawGId longLongValue];
		out[@"giftId"] = @(giftId);

		int64_t starCount = 0;
		id rawStars = giftObj[@"star_count"];
		if ([rawStars respondsToSelector:@selector(longLongValue)])
			starCount = [rawStars longLongValue];
		out[@"starCount"] = @(starCount);
		out[@"upgradeStarCount"] = @([giftObj[@"upgrade_star_count"] longLongValue]);

		NSDictionary *sticker = [giftObj[@"sticker"] isKindOfClass:[NSDictionary class]] ? giftObj[@"sticker"] : nil;
		NSString *emoji = [sticker[@"emoji"] isKindOfClass:[NSString class]] ? sticker[@"emoji"] : @"";
		out[@"emoji"] = emoji;

		NSNumber *thumbFileId = TGExtractPictureFileId(sticker);
		if (thumbFileId)
			out[@"thumbFileId"] = thumbFileId;

		NSNumber *stickerFileId = TGExtractStickerFileId(sticker);
		if (stickerFileId)
			out[@"stickerFileId"] = stickerFileId;

		NSString *stickerFormat = TGExtractStickerFormat(sticker);
		if (stickerFormat.length)
			out[@"stickerFormat"] = stickerFormat;
	}

	return out;
}
