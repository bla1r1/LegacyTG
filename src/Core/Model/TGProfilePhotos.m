#import "TGProfilePhotos.h"

static NSDictionary *TGPhotoDict(id value) {
	return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

NSDictionary *TGProfilePhotoFrom(NSDictionary *photo) {
	photo = TGPhotoDict(photo);
	// A chatPhoto, not a profilePhoto: its pictures are in sizes and its date
	// is added_date. Read as small/date, every gallery said "No Photos".
	int64_t photoId = [photo[@"id"] longLongValue];
	NSDictionary *smallest = nil, *largest = nil;
	NSArray *sizes = [photo[@"sizes"] isKindOfClass:NSArray.class] ? photo[@"sizes"] : @[];
	for (NSDictionary *size in sizes){
		if (![size[@"photo"][@"id"] isKindOfClass:NSNumber.class])
			continue;
		NSInteger width = [size[@"width"] integerValue];
		if (!smallest || width < [smallest[@"width"] integerValue])
			smallest = size;
		if (!largest || width > [largest[@"width"] integerValue])
			largest = size;
	}
	if (!photoId || !smallest)
		return nil;
	return @{@"photoId" : @(photoId),
			 @"fileId" : smallest[@"photo"][@"id"],
			 @"bigFileId" : largest[@"photo"][@"id"],
			 @"date" : photo[@"added_date"] ?: @0};
}

static NSString *const kStickerPhoto = @"stickerphoto";

NSString *TGAvatarMovieName(NSString *unique, double cover) {
	return [NSString stringWithFormat:@"avatar-%@@%ld.mp4", unique, (long)lround(MAX(0, cover) * 1000)];
}

NSString *TGStickerPhoto(NSDictionary *pick, NSArray *colours) {
	NSMutableArray *parts = [NSMutableArray arrayWithObjects:kStickerPhoto,
			[NSString stringWithFormat:@"%lld", [pick[@"emojiId"] longLongValue]],
			[NSString stringWithFormat:@"%lld", [pick[@"setId"] longLongValue]],
			[NSString stringWithFormat:@"%lld", [pick[@"stickerId"] longLongValue]], nil];
	for (NSNumber *colour in colours)
		[parts addObject:[NSString stringWithFormat:@"%ld", (long)[colour integerValue]]];
	return [parts componentsJoinedByString:@":"];
}

BOOL TGIsStickerPhoto(NSString *path) {
	return [path hasPrefix:[kStickerPhoto stringByAppendingString:@":"]];
}

static NSDictionary *TGInputStickerPhoto(NSString *text) {
	NSArray *parts = [text componentsSeparatedByString:@":"];
	if (parts.count < 5)
		return nil;
	NSMutableArray *colours = [NSMutableArray array];
	for (NSUInteger i = 4; i < parts.count; i++)
		[colours addObject:@([parts[i] integerValue])];
	NSDictionary *fill = colours.count == 1
			? @{@"@type" : @"backgroundFillSolid", @"color" : colours[0]}
			: colours.count == 2
			? @{@"@type" : @"backgroundFillGradient", @"top_color" : colours[0],
				@"bottom_color" : colours[1], @"rotation_angle" : @0}
			: @{@"@type" : @"backgroundFillFreeformGradient", @"colors" : colours};
	long long emojiId = [parts[1] longLongValue];
	NSDictionary *type = emojiId
			? @{@"@type" : @"chatPhotoStickerTypeCustomEmoji", @"custom_emoji_id" : @(emojiId)}
			: @{@"@type" : @"chatPhotoStickerTypeRegularOrMask",
				@"sticker_set_id" : @([parts[2] longLongValue]), @"sticker_id" : @([parts[3] longLongValue])};
	return @{@"@type" : @"inputChatPhotoSticker",
			 @"sticker" : @{@"@type" : @"chatPhotoSticker", @"type" : type, @"background_fill" : fill}};
}

NSArray *TGAvatarStickers(NSDictionary *answer) {
	NSMutableArray *out = [NSMutableArray array];
	NSArray *stickers = [answer[@"stickers"] isKindOfClass:NSArray.class] ? answer[@"stickers"] : @[];
	for (NSDictionary *sticker in stickers){
		if (!TGPhotoDict(sticker))
			continue;
		long long emojiId = [sticker[@"full_type"][@"custom_emoji_id"] longLongValue];
		long long setId = [sticker[@"set_id"] longLongValue], stickerId = [sticker[@"id"] longLongValue];
		if (!emojiId && (!setId || !stickerId))
			continue;
		// A still sticker is its own picture; a moving one is drawn by its
		// thumbnail.
		BOOL still = [sticker[@"format"][@"@type"] isEqualToString:@"stickerFormatWebp"];
		[out addObject:@{@"emojiId" : @(emojiId), @"setId" : @(setId), @"stickerId" : @(stickerId),
						 @"emoji" : sticker[@"emoji"] ?: @"",
						 @"thumbId" : (still ? sticker[@"sticker"][@"id"]
								 : TGPhotoDict(sticker[@"thumbnail"])[@"file"][@"id"]) ?: @0}];
	}
	return out;
}

NSDictionary *TGInputChatPhoto(NSString *path) {
	if (TGIsStickerPhoto(path))
		return TGInputStickerPhoto(path) ?: @{};
	NSDictionary *file = @{@"@type" : @"inputFileLocal", @"path" : path ?: @""};
	if ([path.pathExtension.lowercaseString isEqualToString:@"mp4"]){
		NSString *name = path.lastPathComponent.stringByDeletingPathExtension;
		NSRange at = [name rangeOfString:@"@" options:NSBackwardsSearch];
		double cover = at.length ? [[name substringFromIndex:NSMaxRange(at)] doubleValue] / 1000.0 : 0;
		return @{@"@type" : @"inputChatPhotoAnimation", @"animation" : file,
				 @"main_frame_timestamp" : @(cover)};
	}
	return @{@"@type" : @"inputChatPhotoStatic", @"photo" : file};
}

NSArray *TGProfilePhotoHistory(NSDictionary *full, NSArray *history) {
	full = TGPhotoDict(full);
	NSMutableArray *records = [NSMutableArray array];
	if (TGPhotoDict(full[@"personal_photo"]))
		[records addObject:full[@"personal_photo"]];
	if (TGPhotoDict(full[@"photo"]))
		[records addObject:full[@"photo"]];
	if ([history isKindOfClass:NSArray.class])
		[records addObjectsFromArray:history];
	if (TGPhotoDict(full[@"public_photo"]))
		[records addObject:full[@"public_photo"]];

	NSMutableArray *out = [NSMutableArray array];
	NSMutableSet *seen = [NSMutableSet set];
	for (NSDictionary *record in records){
		NSDictionary *photo = TGProfilePhotoFrom(record);
		if (!photo || [seen containsObject:photo[@"photoId"]])
			continue;
		[seen addObject:photo[@"photoId"]];
		[out addObject:photo];
	}
	return out;
}

NSArray *TGProfilePhotosInMessages(NSArray *messages) {
	NSMutableArray *out = [NSMutableArray array];
	if (![messages isKindOfClass:NSArray.class])
		return out;
	for (NSDictionary *message in messages){
		NSDictionary *content = TGPhotoDict(TGPhotoDict(message)[@"content"]);
		if ([content[@"@type"] isEqualToString:@"messageChatChangePhoto"] &&
				TGPhotoDict(content[@"photo"]))
			[out addObject:content[@"photo"]];
	}
	return out;
}
