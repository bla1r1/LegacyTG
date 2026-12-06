//
// TGMessageFlatten.m - the reader side of a TDLib message.
//
// One TDLib message JSON becomes the dictionary the screens render:
// text with its entities resolved, buttons flattened, reactions
// summarised, waveform decoded. Shared by the client, its categories
// and the message stream store; declared in TGClientInternal.h.
//
#import "TGServiceMessageText.h"
#import "TGMessageModel.h"
#import "TGLinkPreviewAction.h"
#import "TGMessageContentCommerce.h"
#import "TGMessageContentInteractive.h"
#import "TGLiveLocation.h"
#import "TGClientInternal.h"
#import "TGUpdateHandlersSupport.h"
#import "TGBase64.h"
#import "TGCapabilities.h"

/// Decoders are rated by a 16:9 frame: 1080x1080 passes on its long side alone and
/// is still far over 720p.
static BOOL TGVideoFitsLimit(NSDictionary *video, int maxSide, BOOL longSideOnly) {
	int w = [video[@"width"] intValue], h = [video[@"height"] intValue];
	if (maxSide <= 0)
		return NO;
	return MAX(w, h) <= maxSide &&
		   (longSideOnly || MIN(w, h) <= maxSide * 9 / 16);
}

static NSNumber *TGPlayableVideoFileIdLimited(NSDictionary *video, NSArray *alternatives,
											  int maxSide, BOOL longSideOnly,
											  NSNumber **fallback,
											  int *outWidth, int *outHeight) {
	NSNumber *best = nil, *smallest = nil;
	int bestSide = 0, smallestSide = 0;
	int bestWidth = 0, bestHeight = 0;
	if ([alternatives isKindOfClass:NSArray.class])
		for (NSDictionary *copy in alternatives){
			NSNumber *fileId = copy[@"video"][@"id"];
			if (![copy[@"codec"] isEqual:@"h264"] || ![fileId isKindOfClass:NSNumber.class])
				continue;
			if (!TGVideoFitsLimit(copy, maxSide, longSideOnly))
				continue;
			int width = [copy[@"width"] intValue], height = [copy[@"height"] intValue];
			int side = MAX(width, height);
			if (side > bestSide){
				best = fileId;
				bestSide = side;
				bestWidth = width;
				bestHeight = height;
			}
			if (!smallest || side < smallestSide){
				smallest = fileId;
				smallestSide = side;
			}
		}
	BOOL originalFits = TGVideoFitsLimit(video, maxSide, longSideOnly);
	NSNumber *chosen = originalFits || !best ? video[@"video"][@"id"] : best;
	if (outWidth)
		*outWidth = originalFits || !best ? [video[@"width"] intValue] : bestWidth;
	if (outHeight)
		*outHeight = originalFits || !best ? [video[@"height"] intValue] : bestHeight;
	if (fallback)
		*fallback = [smallest isEqual:chosen] ? nil : smallest;
	return chosen;
}

/// Which file of a video to play. The original when it fits the decoder, or the
/// largest H.264 copy Telegram made that does; the smallest copy goes in
/// `fallback`, for an original that fits by size but not by profile.
NSNumber *TGPlayableVideoFileId(NSDictionary *video, NSArray *alternatives, int maxSide,
								NSNumber **fallback) {
	return TGPlayableVideoFileIdLimited(video, alternatives, maxSide, NO, fallback,
										NULL, NULL);
}

/// The A4's software decoder is measured on the long side: 480x480 runs at
/// 106 fps, 1080x1080 at 19-25. Anything over 720 on that side is not worth
/// the download, so a smaller copy is taken even when the original is 16:9.
/// `width`/`height` come back as the chosen file's size, not the original's.
NSNumber *TGPlayableVideoFileIdVintage(NSDictionary *video, NSArray *alternatives,
									   NSNumber **fallback, int *width, int *height) {
	return TGPlayableVideoFileIdLimited(video, alternatives, 720, YES, fallback,
										width, height);
}


/// Reactions as one short line: emoji and count, most used first. Custom
/// emoji have no character to draw, so they are counted but not named.
NSString *TGReactionSummary(NSDictionary *m) {
	NSArray *reactions = m[@"interaction_info"][@"reactions"][@"reactions"];
	if (![reactions isKindOfClass:NSArray.class] || !reactions.count)
		return nil;

	NSMutableArray *parts = [NSMutableArray array];
	for (NSDictionary *r in reactions){
		NSString *emoji = r[@"type"][@"emoji"];
		NSInteger count = [r[@"total_count"] integerValue];
		[parts addObject:[NSString stringWithFormat:@"%@ %ld",
				emoji.length ? emoji : @"\U00002B50", (long)count]];
	}
	return [parts componentsJoinedByString:@"  "];
}

/// The emoji of your own reaction on a message, or nil if you have not
/// reacted. TDLib marks it with is_chosen; a custom emoji has no character to
/// compare, so it does not count as one that can be toggled.
NSString *TGMyReactionEmoji(NSDictionary *m) {
	NSArray *reactions = m[@"interaction_info"][@"reactions"][@"reactions"];
	if (![reactions isKindOfClass:NSArray.class])
		return nil;
	for (NSDictionary *r in reactions){
		if (![r[@"is_chosen"] boolValue])
			continue;
		NSString *emoji = r[@"type"][@"emoji"];
		if (emoji.length)
			return emoji;
	}
	return nil;
}

/// The reaction groups a bubble draws as chips. TDLib only names recent
/// senders (at most three) and only in some chats; a group of exactly one
/// reactor can therefore show the person's avatar instead of a bare count.
/// Both spellings of ReactionType are read: a custom emoji has no glyph, so
/// its id travels instead and the chip falls back to a star.
NSString *TGSavedTagKey(NSDictionary *type) {
	if (![type isKindOfClass:NSDictionary.class])
		return @"";
	if ([type[@"emoji"] isKindOfClass:NSString.class])
		return type[@"emoji"];
	id custom = type[@"custom_emoji_id"];
	return custom ? [NSString stringWithFormat:@"custom:%@", custom] : @"";
}

NSDictionary *TGSavedTagLabels(NSArray *tags) {
	if (![tags isKindOfClass:NSArray.class])
		return @{};
	NSMutableDictionary *labels = [NSMutableDictionary dictionary];
	for (NSDictionary *tag in tags) {
		if (![tag isKindOfClass:NSDictionary.class])
			continue;
		NSString *label = [tag[@"label"] isKindOfClass:NSString.class] ? tag[@"label"] : @"";
		NSString *key = TGSavedTagKey(tag[@"tag"]);
		if (label.length && key.length)
			labels[key] = label;
	}
	return labels;
}

/// The cover a track bubble draws: the sender's own thumbnail, else one of
/// the variants TDLib found outside for a file without a cover (official
/// ChatMessageInteractiveFileNode falls back to the external album art). The
/// smallest variant wide enough for the bubble's square, else the largest.
static NSNumber *TGAudioCoverFileId(NSDictionary *audio) {
	if (![audio isKindOfClass:NSDictionary.class])
		return nil;
	id own = audio[@"album_cover_thumbnail"][@"file"][@"id"];
	if ([own isKindOfClass:NSNumber.class])
		return own;
	NSArray *covers = [audio[@"external_album_covers"] isKindOfClass:NSArray.class]
			? audio[@"external_album_covers"] : nil;
	NSDictionary *best = nil;
	for (NSDictionary *cover in covers) {
		if (![cover isKindOfClass:NSDictionary.class] ||
				![cover[@"file"][@"id"] isKindOfClass:NSNumber.class])
			continue;
		int width = [cover[@"width"] intValue];
		int bestWidth = [best[@"width"] intValue];
		BOOL enough = width >= 90, bestEnough = bestWidth >= 90;
		if (!best || (enough && (!bestEnough || width < bestWidth)) ||
				(!enough && !bestEnough && width > bestWidth))
			best = cover;
	}
	return best[@"file"][@"id"];
}

static NSArray *TGFlattenReactionGroups(NSDictionary *m) {
	NSArray *groups = m[@"interaction_info"][@"reactions"][@"reactions"];
	if (![groups isKindOfClass:NSArray.class] || !groups.count)
		return @[];
	// Saved Messages reactions are tags: no count and no face, the tag's
	// label when it has one (official ReactionButtonComponent isTag).
	BOOL tags = [m[@"interaction_info"][@"reactions"][@"are_tags"] boolValue];
	NSDictionary *labels = tags ? [TGClient shared].savedTagLabels : nil;

	NSMutableArray *out = [NSMutableArray arrayWithCapacity:groups.count];
	for (NSDictionary *r in groups){
		if (![r isKindOfClass:NSDictionary.class])
			continue;
		NSDictionary *type = r[@"type"];
		NSString *emoji = type[@"emoji"];
		NSNumber *customId = type[@"custom_emoji_id"];
		NSInteger count = [r[@"total_count"] integerValue];
		if (count <= 0)
			continue;

		NSDictionary *usedSender = [r[@"used_sender_id"] isKindOfClass:NSDictionary.class]
				? r[@"used_sender_id"] : nil;
		NSMutableDictionary *row = [@{
			@"emoji"        : emoji ?: @"",
			@"customEmojiId": customId ?: @(0),
			@"count"        : @(count),
			@"chosen"       : r[@"is_chosen"] ?: @NO,
			// Filled only for a group with a single named reactor. Zero
			// means the chip has to count instead of showing a face.
			@"userId"       : @(0),
			@"chatId"       : @(0),
			@"name"         : @"",
			@"avatarFileId" : @(0),
			@"usedSenderUserId" : usedSender[@"user_id"] ?: @(0),
			@"usedSenderChatId" : usedSender[@"chat_id"] ?: @(0),
		} mutableCopy];

		if (tags) {
			row[@"tag"] = @YES;
			row[@"tagLabel"] = labels[TGSavedTagKey(type)] ?: @"";
			[out addObject:row];
			continue;
		}

		NSArray *senders = r[@"recent_sender_ids"];
		if (count == 1 && [senders isKindOfClass:NSArray.class] && senders.count == 1){
			NSDictionary *sender = senders.firstObject;
			if ([sender isKindOfClass:NSDictionary.class]){
				int64_t userId = [sender[@"user_id"] longLongValue];
				int64_t chatId = [sender[@"chat_id"] longLongValue];
				if (userId){
					NSString *name = [[TGClient shared] nameForUserId:userId] ?: @"";
					NSNumber *avatar = [[TGClient shared] photoFileIdForUserId:userId];
					row[@"userId"] = @(userId);
					row[@"name"] = name;
					row[@"avatarFileId"] = avatar ?: @(0);
				} else if (chatId){
					row[@"chatId"] = @(chatId);
				}
				if (userId || chatId)
					row[@"sender"] = sender;
			}
		}
		[out addObject:row];
	}
	return out;
}

/// One button as the chat needs it: "text", a "kind" (callback, url, login,
/// switch, copy, user, webApp, or unsupported for what this client cannot do -
/// payments, games, password callbacks) and what that kind needs.
static NSDictionary *TGFlattenInlineButton(NSDictionary *button) {
	NSDictionary *type = button[@"type"];
	NSString *t = type[@"@type"] ?: @"";
	NSMutableDictionary *out = [@{@"text" : button[@"text"] ?: @"", @"kind" : @"unsupported"} mutableCopy];
	if ([t isEqualToString:@"inlineKeyboardButtonTypeCallback"]) {
		out[@"kind"] = @"callback";
		out[@"data"] = type[@"data"] ?: @"";      // base64, as TDLib's JSON spells bytes
	} else if ([t isEqualToString:@"inlineKeyboardButtonTypeUrl"]) {
		out[@"kind"] = @"url";
		out[@"url"] = type[@"url"] ?: @"";
	} else if ([t isEqualToString:@"inlineKeyboardButtonTypeLoginUrl"]) {
		out[@"kind"] = @"login";
		out[@"url"] = type[@"url"] ?: @"";
		out[@"buttonId"] = type[@"id"] ?: @0;
	} else if ([t isEqualToString:@"inlineKeyboardButtonTypeSwitchInline"]) {
		out[@"kind"] = @"switch";
		out[@"query"] = type[@"query"] ?: @"";
		// targetChatChosen: the query goes to a chat the user picks, not
		// into this one.
		NSDictionary *target = [type[@"target_chat"] isKindOfClass:NSDictionary.class] ? type[@"target_chat"] : nil;
		out[@"chooseChat"] = @([target[@"@type"] isEqualToString:@"targetChatChosen"]);
	} else if ([t isEqualToString:@"inlineKeyboardButtonTypeCopyText"]) {
		out[@"kind"] = @"copy";
		out[@"copy"] = type[@"text"] ?: @"";
	} else if ([t isEqualToString:@"inlineKeyboardButtonTypeUser"]) {
		out[@"kind"] = @"user";
		out[@"userId"] = type[@"user_id"] ?: @0;
	} else if ([t isEqualToString:@"inlineKeyboardButtonTypeWebApp"]) {
		out[@"kind"] = @"webApp";
		out[@"url"] = type[@"url"] ?: @"";
	}
	NSDictionary *style = [button[@"style"] isKindOfClass:NSDictionary.class] ? button[@"style"] : nil;
	NSString *styleType = style[@"@type"];
	if ([styleType isKindOfClass:NSString.class] && styleType.length)
		out[@"style"] = styleType;
	if ([button[@"icon_custom_emoji_id"] longLongValue] != 0)
		out[@"iconEmojiId"] = button[@"icon_custom_emoji_id"];
	return out;
}

/// A message's reply_markup as the chat draws it: "inlineRows" (rows of
/// flattened buttons under the bubble), "replyKeyboard" ("rows" of plain
/// button texts, "oneTime", "placeholder") or "removeKeyboard". Nil for none.
NSDictionary *TGFlattenReplyMarkup(NSDictionary *markup) {
	NSString *t = markup[@"@type"];
	if ([t isEqualToString:@"replyMarkupInlineKeyboard"]) {
		NSMutableArray *rows = [NSMutableArray array];
		for (NSArray *row in markup[@"rows"]) {
			if (![row isKindOfClass:NSArray.class] || !row.count)
				continue;
			NSMutableArray *buttons = [NSMutableArray arrayWithCapacity:row.count];
			for (NSDictionary *b in row)
				[buttons addObject:TGFlattenInlineButton(b)];
			[rows addObject:buttons];
		}
		return rows.count ? @{@"inlineRows" : rows} : nil;
	}
	if ([t isEqualToString:@"replyMarkupShowKeyboard"]) {
		NSMutableArray *rows = [NSMutableArray array];
		NSMutableArray *buttonSpecs = [NSMutableArray array];
		for (NSArray *row in markup[@"rows"]) {
			NSMutableArray *texts = [NSMutableArray array];
			NSMutableArray *specs = [NSMutableArray array];
			for (NSDictionary *b in row) {
				NSString *label = b[@"text"];
				if (![label isKindOfClass:NSString.class] || !label.length)
					continue;
				[texts addObject:label];
				NSDictionary *btype = [b[@"type"] isKindOfClass:NSDictionary.class] ? b[@"type"] : @{};
				NSString *bt = btype[@"@type"] ?: @"keyboardButtonTypeText";
				NSMutableDictionary *spec = [NSMutableDictionary dictionaryWithDictionary:@{
					@"text" : label,
					@"type" : bt,
				}];
				if ([bt isEqualToString:@"keyboardButtonTypeRequestPoll"]) {
					spec[@"forceQuiz"] = @([btype[@"force_quiz"] boolValue]);
					spec[@"forceRegular"] = @([btype[@"force_regular"] boolValue]);
				} else if ([bt isEqualToString:@"keyboardButtonTypeRequestChat"]) {
					spec[@"buttonId"] = @([btype[@"id"] intValue]);
					spec[@"chatIsChannel"] = @([btype[@"chat_is_channel"] boolValue]);
					spec[@"restrictChatIsForum"] = @([btype[@"restrict_chat_is_forum"] boolValue]);
					spec[@"chatIsForum"] = @([btype[@"chat_is_forum"] boolValue]);
					spec[@"restrictChatHasUsername"] = @([btype[@"restrict_chat_has_username"] boolValue]);
					spec[@"chatHasUsername"] = @([btype[@"chat_has_username"] boolValue]);
					spec[@"chatIsCreated"] = @([btype[@"chat_is_created"] boolValue]);
					spec[@"botIsMember"] = @([btype[@"bot_is_member"] boolValue]);
					spec[@"requestTitle"] = @([btype[@"request_title"] boolValue]);
					spec[@"requestUsername"] = @([btype[@"request_username"] boolValue]);
					spec[@"requestPhoto"] = @([btype[@"request_photo"] boolValue]);
					if ([btype[@"user_administrator_rights"] isKindOfClass:NSDictionary.class])
						spec[@"userAdministratorRights"] = btype[@"user_administrator_rights"];
					if ([btype[@"bot_administrator_rights"] isKindOfClass:NSDictionary.class])
						spec[@"botAdministratorRights"] = btype[@"bot_administrator_rights"];
				} else if ([bt isEqualToString:@"keyboardButtonTypeRequestUsers"]) {
					spec[@"buttonId"] = @([btype[@"id"] intValue]);
					spec[@"restrictUserIsBot"] = @([btype[@"restrict_user_is_bot"] boolValue]);
					spec[@"userIsBot"] = @([btype[@"user_is_bot"] boolValue]);
					spec[@"restrictUserIsPremium"] = @([btype[@"restrict_user_is_premium"] boolValue]);
					spec[@"userIsPremium"] = @([btype[@"user_is_premium"] boolValue]);
					spec[@"maxQuantity"] = @([btype[@"max_quantity"] integerValue]);
					spec[@"requestName"] = @([btype[@"request_name"] boolValue]);
					spec[@"requestUsername"] = @([btype[@"request_username"] boolValue]);
					spec[@"requestPhoto"] = @([btype[@"request_photo"] boolValue]);
				} else if ([bt isEqualToString:@"keyboardButtonTypeRequestManagedBot"]) {
					spec[@"buttonId"] = @([btype[@"id"] intValue]);
					if ([btype[@"suggested_name"] isKindOfClass:NSString.class])
						spec[@"suggestedName"] = btype[@"suggested_name"];
					if ([btype[@"suggested_username"] isKindOfClass:NSString.class])
						spec[@"suggestedUsername"] = btype[@"suggested_username"];
				} else if ([bt isEqualToString:@"keyboardButtonTypeWebApp"]) {
					spec[@"url"] = [btype[@"url"] isKindOfClass:NSString.class] ? btype[@"url"] : @"";
				}
				[specs addObject:spec];
			}
			if (texts.count) {
				[rows addObject:texts];
				[buttonSpecs addObject:specs];
			}
		}
		if (!rows.count)
			return nil;
		return @{@"replyKeyboard" : @{@"rows" : rows,
									  @"buttonSpecs" : buttonSpecs,
									  @"oneTime" : markup[@"one_time"] ?: @NO,
									  @"resize" : markup[@"resize_keyboard"] ?: @NO,
									  @"persistent" : markup[@"is_persistent"] ?: @NO,
									  @"placeholder" : markup[@"input_field_placeholder"] ?: @""}};
	}
	if ([t isEqualToString:@"replyMarkupRemoveKeyboard"])
		return @{@"removeKeyboard" : @YES};
	return nil;
}

/// Converts camelCase message type name to readable phrase, the first letter
/// capitalized ("messageVideoChatStarted" -> "Video chat started",
/// "somethingElse" -> "Something else").
NSString *TGPhraseFromTypeName(NSString *ctype) {
	NSString *rest = [ctype hasPrefix:@"message"] ? [ctype substringFromIndex:7] : ctype;
	if (!rest.length)
		return @"Message";

	NSMutableString *out = [NSMutableString stringWithCapacity:rest.length + 8];
	for (NSUInteger i = 0; i < rest.length; i++){
		unichar c = [rest characterAtIndex:i];
		if (i == 0 && c >= 'a' && c <= 'z')
			[out appendFormat:@"%C", (unichar)(c - 'a' + 'A')];
		else if (i > 0 && c >= 'A' && c <= 'Z'){
			[out appendString:@" "];
			[out appendFormat:@"%C", (unichar)(c - 'A' + 'a')];
		} else {
			[out appendFormat:@"%C", c];
		}
	}
	return out;
}

static void TGRichTextAppend(id text, NSMutableString *out, NSMutableArray *entities) {
	if (![text isKindOfClass:NSDictionary.class]) {
		if ([text isKindOfClass:NSString.class])
			[out appendString:text];
		return;
	}
	NSString *type = text[@"@type"] ?: @"";
	if ([type isEqualToString:@"richTextPlain"]) {
		NSString *s = text[@"text"];
		if ([s isKindOfClass:NSString.class])
			[out appendString:s];
		return;
	}
	if ([type isEqualToString:@"richTexts"]) {
		for (id item in text[@"texts"])
			TGRichTextAppend(item, out, entities);
		return;
	}
	NSUInteger start = out.length;
	if (text[@"text"])
		TGRichTextAppend(text[@"text"], out, entities);
	NSUInteger len = out.length - start;
	if (len == 0)
		return;
	NSString *entityType = nil;
	NSMutableDictionary *extra = nil;
	if ([type isEqualToString:@"richTextBold"]) entityType = @"textEntityTypeBold";
	else if ([type isEqualToString:@"richTextItalic"]) entityType = @"textEntityTypeItalic";
	else if ([type isEqualToString:@"richTextUnderline"]) entityType = @"textEntityTypeUnderline";
	else if ([type isEqualToString:@"richTextStrikethrough"]) entityType = @"textEntityTypeStrikethrough";
	else if ([type isEqualToString:@"richTextFixed"]) entityType = @"textEntityTypeCode";
	else if ([type isEqualToString:@"richTextSpoiler"]) entityType = @"textEntityTypeSpoiler";
	else if ([type isEqualToString:@"richTextUrl"]) {
		entityType = @"textEntityTypeTextUrl";
		if ([text[@"url"] isKindOfClass:NSString.class])
			extra = [@{@"url": text[@"url"]} mutableCopy];
	} else if ([type isEqualToString:@"richTextEmailAddress"]) {
		entityType = @"textEntityTypeEmailAddress";
	} else if ([type isEqualToString:@"richTextPhoneNumber"]) {
		entityType = @"textEntityTypePhoneNumber";
	} else if ([type isEqualToString:@"richTextMention"]) {
		entityType = @"textEntityTypeMentionName";
		if ([text[@"user_id"] respondsToSelector:@selector(longLongValue)])
			extra = [@{@"user_id": text[@"user_id"]} mutableCopy];
	}
	if (entityType) {
		NSMutableDictionary *ent = [NSMutableDictionary dictionaryWithObjectsAndKeys:
				@(start), @"offset",
				@(len), @"length",
				@{@"@type": entityType}, @"type",
				nil];
		if (extra) {
			NSMutableDictionary *t = [ent[@"type"] mutableCopy];
			[t addEntriesFromDictionary:extra];
			ent[@"type"] = t;
		}
		[entities addObject:ent];
	}
}

static NSString *TGRichTextPlain(id text) {
	NSMutableString *s = [NSMutableString string];
	NSMutableArray *entities = [NSMutableArray array];
	TGRichTextAppend(text, s, entities);
	return s;
}

static void TGAppendRichLine(NSMutableString *out, NSMutableArray *entities, id richText, NSString *prefix, NSString *wrapEntityType) {
	if (out.length > 0)
		[out appendString:@"\n"];
	if (prefix.length)
		[out appendString:prefix];
	NSUInteger start = out.length;
	TGRichTextAppend(richText, out, entities);
	NSUInteger len = out.length - start;
	if (len > 0 && wrapEntityType.length) {
		[entities addObject:@{
			@"offset": @(start),
			@"length": @(len),
			@"type": @{@"@type": wrapEntityType},
		}];
	}
}

static void TGFlattenRichBlocksDetailed(NSArray *blocks, NSMutableString *out, NSMutableArray *entities, NSMutableDictionary *mediaOut, NSMutableArray *buttonsOut) {
	if (![blocks isKindOfClass:NSArray.class])
		return;
	for (NSDictionary *block in blocks){
		if (![block isKindOfClass:NSDictionary.class])
			continue;
		NSString *type = block[@"@type"] ?: @"";
		if ([type isEqualToString:@"pageBlockHeader"] ||
			[type isEqualToString:@"pageBlockSubheader"] ||
			[type isEqualToString:@"pageBlockSectionHeading"]) {
			if (block[@"text"])
				TGAppendRichLine(out, entities, block[@"text"], nil, @"textEntityTypeBold");
		} else if ([type isEqualToString:@"pageBlockPreformatted"]) {
			if (block[@"text"])
				TGAppendRichLine(out, entities, block[@"text"], nil, @"textEntityTypePre");
		} else if ([type isEqualToString:@"pageBlockParagraph"] ||
			[type isEqualToString:@"pageBlockFooter"] ||
			[type isEqualToString:@"pageBlockThinking"] ||
			(!type.length && block[@"text"])){
			if (block[@"text"])
				TGAppendRichLine(out, entities, block[@"text"], nil, nil);
		} else if ([type isEqualToString:@"pageBlockList"]){
			for (NSDictionary *item in block[@"items"]){
				if (![item isKindOfClass:NSDictionary.class]) continue;
				BOOL checked = [item[@"is_checked"] boolValue];
				NSString *marker = [item[@"has_checkbox"] boolValue] ? (checked ? @"☑ " : @"☐ ") : @"• ";
				NSMutableString *sub = [NSMutableString string];
				NSMutableArray *subEnts = [NSMutableArray array];
				TGFlattenRichBlocksDetailed(item[@"blocks"], sub, subEnts, mediaOut, buttonsOut);
				if (sub.length) {
					if (out.length > 0) [out appendString:@"\n"];
					[out appendString:marker];
					NSUInteger base = out.length;
					[out appendString:sub];
					for (NSDictionary *e in subEnts) {
						NSMutableDictionary *copy = [e mutableCopy];
						copy[@"offset"] = @([e[@"offset"] unsignedIntegerValue] + base);
						[entities addObject:copy];
					}
				}
			}
		} else if ([type isEqualToString:@"pageBlockTable"]) {
			NSArray *rows = [block[@"rows"] isKindOfClass:NSArray.class] ? block[@"rows"] : @[];
			for (NSUInteger r = 0; r < rows.count; r++) {
				NSArray *cells = [rows[r] isKindOfClass:NSArray.class] ? rows[r] : @[];
				NSMutableArray *cellTexts = [NSMutableArray array];
				BOOL isHeaderRow = NO;
				for (NSDictionary *cell in cells) {
					if (![cell isKindOfClass:NSDictionary.class]) continue;
					if ([cell[@"is_header"] boolValue]) isHeaderRow = YES;
					NSString *ct = TGRichTextPlain(cell[@"text"]);
					[cellTexts addObject:ct.length ? ct : @" "];
				}
				if (cellTexts.count) {
					if (out.length > 0) [out appendString:@"\n"];
					NSUInteger rowStart = out.length;
					[out appendString:[cellTexts componentsJoinedByString:@" | "]];
					if (isHeaderRow && out.length > rowStart) {
						[entities addObject:@{
							@"offset": @(rowStart),
							@"length": @(out.length - rowStart),
							@"type": @{@"@type": @"textEntityTypeBold"},
						}];
						[out appendString:@"\n———"];
					}
				}
			}
		} else if ([type isEqualToString:@"pageBlockPhoto"] ||
				   [type isEqualToString:@"pageBlockAnimation"] ||
				   [type isEqualToString:@"pageBlockVideo"]) {
			if (!mediaOut[@"photoFileId"]) {
				NSDictionary *photo = [block[@"photo"] isKindOfClass:NSDictionary.class] ? block[@"photo"] : nil;
				NSArray *sizes = [photo[@"sizes"] isKindOfClass:NSArray.class] ? photo[@"sizes"] : nil;
				NSDictionary *chosen = sizes.lastObject;
				NSNumber *fid = chosen[@"photo"][@"id"];
				if (!fid && [block[@"video"] isKindOfClass:NSDictionary.class])
					fid = block[@"video"][@"thumbnail"][@"file"][@"id"];
				if (!fid && [block[@"animation"] isKindOfClass:NSDictionary.class])
					fid = block[@"animation"][@"thumbnail"][@"file"][@"id"];
				if ([fid isKindOfClass:NSNumber.class]) {
					mediaOut[@"photoFileId"] = fid;
					mediaOut[@"mediaWidth"] = @([chosen[@"width"] intValue] ?: 320);
					mediaOut[@"mediaHeight"] = @([chosen[@"height"] intValue] ?: 200);
				}
			}
			NSDictionary *cap = [block[@"caption"] isKindOfClass:NSDictionary.class] ? block[@"caption"] : nil;
			if (cap[@"text"])
				TGAppendRichLine(out, entities, cap[@"text"], nil, nil);
		} else if ([type isEqualToString:@"pageBlockRelatedArticles"]) {
			if (block[@"header"])
				TGAppendRichLine(out, entities, block[@"header"], nil, @"textEntityTypeBold");
			for (NSDictionary *art in block[@"articles"]) {
				if (![art isKindOfClass:NSDictionary.class]) continue;
				NSString *title = [art[@"title"] isKindOfClass:NSString.class] ? art[@"title"] : @"Open";
				NSString *url = [art[@"url"] isKindOfClass:NSString.class] ? art[@"url"] : @"";
				if (url.length)
					[buttonsOut addObject:@[@{@"text": title, @"kind": @"url", @"url": url}]];
			}
		} else if ([type isEqualToString:@"pageBlockDetails"]) {
			if (block[@"header"])
				TGAppendRichLine(out, entities, block[@"header"], nil, @"textEntityTypeBold");
			TGFlattenRichBlocksDetailed(block[@"blocks"], out, entities, mediaOut, buttonsOut);
		} else if ([type isEqualToString:@"pageBlockBlockQuote"] ||
				   [type isEqualToString:@"pageBlockPullQuote"] ||
				   [type isEqualToString:@"pageBlockExpandableBlockQuote"]){
			if (block[@"text"])
				TGAppendRichLine(out, entities, block[@"text"], @"> ", nil);
		} else if ([type isEqualToString:@"pageBlockDivider"]){
			if (out.length > 0) [out appendString:@"\n"];
			[out appendString:@"—"];
		} else if (block[@"blocks"]){
			TGFlattenRichBlocksDetailed(block[@"blocks"], out, entities, mediaOut, buttonsOut);
		}
	}
}

NSDictionary *TGRichMessageFlatten(NSDictionary *content) {
	if (![content isKindOfClass:NSDictionary.class])
		return @{@"text": @"", @"entities": @[]};
	NSMutableString *out = [NSMutableString string];
	NSMutableArray *entities = [NSMutableArray array];
	NSMutableDictionary *mediaOut = [NSMutableDictionary dictionary];
	NSMutableArray *buttonsOut = [NSMutableArray array];
	NSArray *blocks = content[@"blocks"] ?: content[@"rich_message"][@"blocks"];
	if (blocks.count) {
		TGFlattenRichBlocksDetailed(blocks, out, entities, mediaOut, buttonsOut);
	} else if (content[@"text"]) {
		TGRichTextAppend(content[@"text"], out, entities);
	}
	NSMutableDictionary *res = [NSMutableDictionary dictionaryWithObjectsAndKeys:
			out, @"text",
			entities, @"entities",
			nil];
	if (mediaOut[@"photoFileId"]) {
		res[@"photoFileId"] = mediaOut[@"photoFileId"];
		res[@"mediaWidth"] = mediaOut[@"mediaWidth"];
		res[@"mediaHeight"] = mediaOut[@"mediaHeight"];
	}
	if (buttonsOut.count)
		res[@"inlineRows"] = buttonsOut;
	return res;
}

NSString *TGRichMessageText(NSDictionary *content) {
	return TGRichMessageFlatten(content)[@"text"] ?: @"";
}

/// Flatten a TDLib message into what the UI needs.
/// Names for the service sentences, from what the client already holds.
static NSString *(^TGFlattenUserName)(int64_t) = ^NSString *(int64_t userId){
	return [[TGClient shared] nameForUserId:userId];
};
static NSString *(^TGFlattenChatTitle)(int64_t) = ^NSString *(int64_t chatId){
	NSString *title = [TGClient shared].chatsById[@(chatId)][@"title"];
	return [title isKindOfClass:NSString.class] && title.length ? title : nil;
};

NSString *TGFailedSendBlocker(NSDictionary *state) {
	if (![state isKindOfClass:NSDictionary.class] ||
		![state[@"@type"] isEqualToString:@"messageSendingStateFailed"])
		return @"";
	if ([state[@"required_paid_message_star_count"] longLongValue] > 0)
		return @"stars";
	if ([state[@"need_another_sender"] boolValue])
		return @"sender";
	// A vanished reply or a quote that no longer matches does not block:
	// resendMessages drops the one and sends without the other.
	return @"";
}

/// A preview's picture: the largest size of its photo that a bubble can
/// show, 640 on the long side at most. Nil when the preview has none.
/// A BackgroundFill's colours, 0xRRGGBB, top to bottom.
static NSArray *TGLinkFillColours(NSDictionary *fill) {
	if (![fill isKindOfClass:NSDictionary.class])
		return nil;
	NSString *kind = fill[@"@type"];
	if ([kind isEqualToString:@"backgroundFillSolid"])
		return fill[@"color"] ? @[fill[@"color"]] : nil;
	if ([kind isEqualToString:@"backgroundFillGradient"])
		return (fill[@"top_color"] && fill[@"bottom_color"])
				? @[fill[@"top_color"], fill[@"bottom_color"]] : nil;
	if ([kind isEqualToString:@"backgroundFillFreeformGradient"])
		return [fill[@"colors"] isKindOfClass:NSArray.class] ? fill[@"colors"] : nil;
	return nil;
}

static NSDictionary *TGFlattenLinkPreviewMedia(NSDictionary *lp) {
	NSDictionary *type = [lp[@"type"] isKindOfClass:NSDictionary.class] ? lp[@"type"] : nil;
	// A background link pictures the wallpaper (official WallpaperPreviewMedia):
	// a colour or gradient as a swatch of its colours, an image or a pattern
	// as the document's thumbnail.
	// A theme link: its settings' outgoing fill (else its accent) as the
	// swatch, or the theme file's own thumbnail when the settings are unknown
	// (official telegram_theme, WallpaperPreviewMedia .themeSettings / .file).
	if ([type[@"@type"] isEqualToString:@"linkPreviewTypeTheme"]) {
		NSDictionary *settings = [type[@"settings"] isKindOfClass:NSDictionary.class] ? type[@"settings"] : nil;
		if (settings) {
			NSArray *colours = TGLinkFillColours(settings[@"outgoing_message_fill"]);
			if (!colours.count && settings[@"accent_color"])
				colours = @[@([settings[@"accent_color"] unsignedIntValue] & 0xFFFFFF)];
			return colours.count ? @{@"linkPreviewFill" : colours} : nil;
		}
		NSArray *documents = [type[@"documents"] isKindOfClass:NSArray.class] ? type[@"documents"] : @[];
		for (NSDictionary *document in documents) {
			NSDictionary *thumb = [document isKindOfClass:NSDictionary.class] ? document[@"thumbnail"] : nil;
			NSNumber *thumbId = thumb[@"file"][@"id"];
			if ([thumbId isKindOfClass:NSNumber.class])
				return @{@"linkPreviewPhotoId" : thumbId,
						 @"linkPreviewPhotoW" : @([thumb[@"width"] intValue]),
						 @"linkPreviewPhotoH" : @([thumb[@"height"] intValue]),
						 @"linkPreviewLarge" : @NO, @"linkPreviewAbove" : @NO};
		}
		return nil;
	}
	if ([type[@"@type"] isEqualToString:@"linkPreviewTypeBackground"]) {
		NSDictionary *bg = [type[@"background_type"] isKindOfClass:NSDictionary.class] ? type[@"background_type"] : nil;
		if ([bg[@"@type"] isEqualToString:@"backgroundTypeFill"]) {
			NSArray *colours = TGLinkFillColours(bg[@"fill"]);
			return colours.count ? @{@"linkPreviewFill" : colours} : nil;
		}
		NSDictionary *thumb = type[@"document"][@"thumbnail"];
		NSNumber *thumbId = thumb[@"file"][@"id"];
		if (![thumbId isKindOfClass:NSNumber.class])
			return nil;
		return @{@"linkPreviewPhotoId" : thumbId,
				 @"linkPreviewPhotoW" : @([thumb[@"width"] intValue]),
				 @"linkPreviewPhotoH" : @([thumb[@"height"] intValue]),
				 @"linkPreviewLarge" : @NO,
				 @"linkPreviewAbove" : @NO};
	}
	if ([type[@"@type"] isEqualToString:@"linkPreviewTypeGiftAuction"]) {
		(void)[type[@"auction_end_date"] longLongValue];
	}
	// A photo for articles, apps and chats, `thumbnail` for an embedded
	// player, `cover` for a video; else the video, GIF or document thumbnail.
	NSDictionary *photo = nil, *chosen = nil;
	for (NSString *key in @[@"photo", @"thumbnail", @"cover"])
		if (!photo && [type[key] isKindOfClass:NSDictionary.class] && [type[key][@"sizes"] count])
			photo = type[key];
	NSArray *sizes = [photo[@"sizes"] isKindOfClass:NSArray.class] ? photo[@"sizes"] : nil;
	for (NSDictionary *s in sizes){
		int side = MAX([s[@"width"] intValue], [s[@"height"] intValue]);
		if (side > 0 && side <= 640)
			chosen = s;
	}
	chosen = chosen ?: sizes.firstObject;
	NSNumber *fileId = chosen[@"photo"][@"id"];
	for (NSString *key in @[@"video", @"animation", @"document", @"video_note"])
		if (!photo && [type[key] isKindOfClass:NSDictionary.class] && [type[key][@"thumbnail"] isKindOfClass:NSDictionary.class]){
			chosen = type[key][@"thumbnail"];
			fileId = chosen[@"file"][@"id"];
			break;
		}
	if (![fileId isKindOfClass:NSNumber.class])
		return nil;
	// show_large_media only means something where the sender could pick
	// the size; otherwise the server's choice is the small corner picture.
	BOOL large = [lp[@"has_large_media"] boolValue] && [lp[@"show_large_media"] boolValue];
	return @{@"linkPreviewPhotoId" : fileId,
			 @"linkPreviewPhotoW" : @([chosen[@"width"] intValue]),
			 @"linkPreviewPhotoH" : @([chosen[@"height"] intValue]),
			 @"linkPreviewLarge" : @(large),
			 @"linkPreviewAbove" : @([lp[@"show_media_above_description"] boolValue])};
}

/// The fields most messages do not have, so most rows keep their literal
/// dictionary: sender boosts, an import date, commenters, unread marks,
/// why a failed send cannot simply be retried, a preview's picture.
static NSDictionary *TGFlattenMessageExtras(NSDictionary *m, NSDictionary *lp) {
	NSMutableDictionary *out = nil;
#define TG_EXTRA(key, value) do { if (!out) out = [NSMutableDictionary dictionary]; out[key] = value; } while (0)
	// Either timer ends the message; official names whichever is set under
	// Delete in the hold menu. Seconds left are turned into a moment here,
	// as the row outlives the TDLib object it came from.
	double deleteIn = [m[@"self_destruct_in"] doubleValue];
	if (deleteIn <= 0)
		deleteIn = [m[@"auto_delete_in"] doubleValue];
	if (deleteIn > 0)
		TG_EXTRA(@"deleteAt", @([[NSDate date] timeIntervalSince1970] + deleteIn));
	NSDictionary *content = m[@"content"];
	NSDictionary *mini = [content[@"audio"] isKindOfClass:NSDictionary.class]
			? content[@"audio"][@"album_cover_minithumbnail"] : nil;
	if ([mini isKindOfClass:NSDictionary.class] && [mini[@"data"] length])
		TG_EXTRA(@"albumCoverMini", mini);
	if ([content[@"@type"] isEqualToString:@"messagePhoto"] && [content[@"video"] isKindOfClass:NSDictionary.class])
		TG_EXTRA(@"livePhoto", @YES);
	if ([content[@"@type"] isEqualToString:@"messageVideo"] && [content[@"start_timestamp"] intValue] > 0)
		TG_EXTRA(@"startSeconds", content[@"start_timestamp"]);
	NSDictionary *quote = [m[@"reply_to"] isKindOfClass:NSDictionary.class] &&
			[m[@"reply_to"][@"quote"] isKindOfClass:NSDictionary.class] ? m[@"reply_to"][@"quote"] : nil;
	if ([quote[@"is_manual"] boolValue])
		TG_EXTRA(@"replyQuoteManual", @YES);
	NSInteger boosts = [m[@"sender_boost_count"] integerValue];
	if (boosts > 0)
		TG_EXTRA(@"boostCount", @(boosts));
	NSDictionary *imported = [m[@"import_info"] isKindOfClass:NSDictionary.class] ? m[@"import_info"] : nil;
	if ([imported[@"date"] longLongValue] > 0)
		TG_EXTRA(@"importDate", imported[@"date"]);
	// A reply to one task of a checklist quotes that task, not the list
	// (official ChatMessageReplyInfoNode, innerSubject .todoItem).
	NSDictionary *replyTo = [m[@"reply_to"] isKindOfClass:NSDictionary.class] ? m[@"reply_to"] : nil;
	if ([replyTo[@"checklist_task_id"] longLongValue] > 0)
		TG_EXTRA(@"replyTaskId", replyTo[@"checklist_task_id"]);
	// 18+ media stays under official's veil until the viewer agrees
	// (ChatMessageInteractiveMediaNode isSensitiveContent).
	NSDictionary *restriction = [m[@"restriction_info"] isKindOfClass:NSDictionary.class]
			? m[@"restriction_info"] : nil;
	if ([restriction[@"has_sensitive_content"] boolValue])
		TG_EXTRA(@"sensitive", @YES);
	NSArray *unread = [m[@"unread_reactions"] isKindOfClass:NSArray.class] ? m[@"unread_reactions"] : nil;
	if (unread.count)
		TG_EXTRA(@"unreadReactions", @(unread.count));
	if ([m[@"contains_unread_poll_votes"] boolValue])
		TG_EXTRA(@"unreadPollVotes", @YES);
	NSDictionary *reactions = [m[@"interaction_info"] isKindOfClass:NSDictionary.class]
			? m[@"interaction_info"][@"reactions"] : nil;
	if ([reactions isKindOfClass:NSDictionary.class] && ![reactions[@"can_get_added_reactions"] boolValue])
		TG_EXTRA(@"reactorsHidden", @YES);
	NSString *psa = [m[@"forward_info"] isKindOfClass:NSDictionary.class]
			? m[@"forward_info"][@"public_service_announcement_type"] : nil;
	if ([psa isKindOfClass:NSString.class] && psa.length)
		TG_EXTRA(@"forwardPsa", psa);
	if ([m[@"contains_unread_mention"] boolValue])
		TG_EXTRA(@"unreadMention", @YES);
	NSDictionary *replyInfo = m[@"interaction_info"][@"reply_info"];
	NSArray *repliers = [replyInfo isKindOfClass:NSDictionary.class] &&
			[replyInfo[@"recent_replier_ids"] isKindOfClass:NSArray.class]
			? replyInfo[@"recent_replier_ids"] : nil;
	if (repliers.count){
		NSMutableArray *ids = [NSMutableArray arrayWithCapacity:3];
		for (NSDictionary *sender in repliers){
			if (![sender isKindOfClass:NSDictionary.class])
				continue;
			NSNumber *peer = sender[@"user_id"] ?: sender[@"chat_id"];
			if ([peer isKindOfClass:NSNumber.class] && ids.count < 3)
				[ids addObject:peer];
		}
		if (ids.count)
			TG_EXTRA(@"recentRepliers", ids);
	}
	NSDictionary *state = [m[@"sending_state"] isKindOfClass:NSDictionary.class] ? m[@"sending_state"] : nil;
	NSString *blocker = TGFailedSendBlocker(state);
	if (blocker.length){
		TG_EXTRA(@"failBlocker", blocker);
		TG_EXTRA(@"failStars", @([state[@"required_paid_message_star_count"] longLongValue]));
	}
	NSDictionary *media = [lp isKindOfClass:NSDictionary.class] ? TGFlattenLinkPreviewMedia(lp) : nil;
	if (media){
		if (!out) out = [NSMutableDictionary dictionary];
		[out addEntriesFromDictionary:media];
	}
	int64_t fwdCount = [m[@"interaction_info"][@"forward_count"] longLongValue];
	if (fwdCount > 0)
		TG_EXTRA(@"forwardCount", @(fwdCount));
	NSDictionary *fwdSource = [m[@"forward_info"] isKindOfClass:NSDictionary.class]
			? m[@"forward_info"][@"source"] : nil;
	if ([fwdSource isKindOfClass:NSDictionary.class]) {
		int64_t srcChat = [fwdSource[@"chat_id"] longLongValue];
		int64_t srcMsg = [fwdSource[@"message_id"] longLongValue];
		if (srcChat)
			TG_EXTRA(@"forwardSourceChatId", @(srcChat));
		if (srcMsg)
			TG_EXTRA(@"forwardSourceMessageId", @(srcMsg));
	}
#undef TG_EXTRA
	return out;
}

/// A message Telegram restricts on this platform carries the reason, which
/// official draws in place of the content, in italics
/// (ChatMessageRestrictedBubbleContentNode). Nil when it is not restricted.
static NSDictionary *TGRestrictedMessage(NSDictionary *m) {
	NSDictionary *info = [m[@"restriction_info"] isKindOfClass:NSDictionary.class]
			? m[@"restriction_info"] : nil;
	NSString *reason = [info[@"restriction_reason"] isKindOfClass:NSString.class]
			? info[@"restriction_reason"] : @"";
	if (!reason.length)
		return nil;
	NSMutableDictionary *copy = [m mutableCopy];
	copy[@"content"] = @{@"@type" : @"messageText",
		@"text" : @{@"@type" : @"formattedText", @"text" : reason,
			@"entities" : @[@{@"@type" : @"textEntity", @"offset" : @0,
				@"length" : @(reason.length),
				@"type" : @{@"@type" : @"textEntityTypeItalic"}}]}};
	[copy removeObjectForKey:@"restriction_info"];
	return copy;
}

NSDictionary *TGFlattenMessage(NSDictionary *m) {
	NSDictionary *restricted = TGRestrictedMessage(m);
	if (restricted)
		m = restricted;
	NSDictionary *content = m[@"content"];
	NSString *ctype = content[@"@type"];
	NSNumber *photoFileId = nil;   // an image to show in the bubble
	BOOL docReady = NO;            // the document is already on this device
	NSNumber *docFileId   = nil;   // a file to play or offer for download
	NSNumber *docThumbFileId = nil; // the picture on a document's tile
	NSNumber *docSize     = nil;   // its size in bytes, where it matters
	NSString *docName     = nil;
	NSString *transcription = @""; // a voice note's text, once recognized
	BOOL transcriptionPending = NO;
	NSString *extra       = nil;   // text the content itself carries
	// A custom emoji sent alone arrives as an animated emoji whose sticker
	// names it; its still comes from the custom emoji store.
	NSNumber *stickerEmojiId = nil;
	NSNumber *latitude = nil, *longitude = nil;
	NSDictionary *contactDict = nil;
	NSDictionary *venueDict   = nil;
	NSNumber *duration = nil;
	NSData *waveform = nil;
	NSString *audioTitle = nil, *audioPerformer = nil;
	NSString *destType = [m[@"self_destruct_type"] isKindOfClass:NSDictionary.class]
			? m[@"self_destruct_type"][@"@type"] : @"";
	NSNumber *albumCoverId = nil;
	BOOL isService = NO;
	NSString *serviceText = nil;
	NSString *callState = nil;     // "missed" or "answered" on a call message
	BOOL liveEditable = NO;        // a live location with time left to edit
	NSDictionary *pollInfo = @{};  // what the poll of this message still allows

	NSNumber *bigPhotoFileId = nil;
	int mediaWidth = 0, mediaHeight = 0;
	NSArray *slotLayers = nil;
	NSNumber *stickerEffectId = nil;
	NSArray *richInlineRows = nil;
	NSArray *richEntities = nil;
	int docWidth = 0, docHeight = 0;
	NSNumber *videoFallbackId = nil;
	BOOL hasStickers = NO;   // media other stickers were attached to
	BOOL captionAbove = NO;
	BOOL paidPreview = NO;
	int64_t starCount = 0;

	if ([ctype isEqualToString:@"messagePhoto"]){
		hasStickers = [content[@"photo"][@"has_stickers"] boolValue];
		captionAbove = [content[@"show_caption_above_media"] boolValue];
		NSArray *sizes = content[@"photo"][@"sizes"];
		if (sizes.count){
			bigPhotoFileId = [sizes lastObject][@"photo"][@"id"];
			NSDictionary *chosen = sizes[0];
			for (NSDictionary *s in sizes){
				int w = [s[@"width"] intValue];
				int h = [s[@"height"] intValue];
				int maxDim = MAX(w, h);
				if (maxDim >= 200 && maxDim <= 640){
					chosen = s;
					break;
				} else if (maxDim > 0 && maxDim < 640){
					chosen = s;
				}
			}
			photoFileId = chosen[@"photo"][@"id"];
			mediaWidth = [chosen[@"width"] intValue];
			mediaHeight = [chosen[@"height"] intValue];
			if (mediaWidth == 0 && sizes.count > 0){
				mediaWidth = [[sizes lastObject][@"width"] intValue];
				mediaHeight = [[sizes lastObject][@"height"] intValue];
			}
		}
		if ([content[@"video"] isKindOfClass:NSDictionary.class]) {
			docFileId = content[@"video"][@"video"][@"id"];
			docName = content[@"video"][@"file_name"] ?: @"live.mp4";
		}
	} else if ([ctype isEqualToString:@"messageChatChangePhoto"]){
		NSArray *sizes = [content[@"photo"] isKindOfClass:NSDictionary.class]
				? content[@"photo"][@"sizes"] : nil;
		if ([sizes isKindOfClass:NSArray.class] && sizes.count) {
			bigPhotoFileId = [sizes lastObject][@"photo"][@"id"];
			NSDictionary *chosen = sizes[0];
			photoFileId = chosen[@"photo"][@"id"];
			mediaWidth = [chosen[@"width"] intValue];
			mediaHeight = [chosen[@"height"] intValue];
		}
		isService = YES;

	} else if ([ctype isEqualToString:@"messageVideo"]){
		hasStickers = [content[@"video"][@"has_stickers"] boolValue];
		captionAbove = [content[@"show_caption_above_media"] boolValue];
		photoFileId = content[@"video"][@"thumbnail"][@"file"][@"id"];
		// Vintage plays video with the software decoder, whose measured ceiling
		// is 720 on the long side. Other tiers keep the hardware decoder's
		// wider limit.
		docFileId = [TGDevice tier] == TGDeviceTierVintage
				? TGPlayableVideoFileIdVintage(content[@"video"],
						content[@"alternative_videos"], &videoFallbackId,
						&docWidth, &docHeight)
				: TGPlayableVideoFileId(content[@"video"], content[@"alternative_videos"],
						[TGCapabilities maxVideoSide], &videoFallbackId);
		docName     = content[@"video"][@"file_name"];
		mediaWidth  = [content[@"video"][@"width"] intValue];
		mediaHeight = [content[@"video"][@"height"] intValue];
		if (!duration) duration = content[@"video"][@"duration"];

	} else if ([ctype isEqualToString:@"messageVideoNote"]){
		photoFileId = content[@"video_note"][@"thumbnail"][@"file"][@"id"];
		docFileId   = content[@"video_note"][@"video"][@"id"];
		int len     = [content[@"video_note"][@"length"] intValue];
		mediaWidth  = len ?: 240;
		mediaHeight = len ?: 240;
		if (!duration) duration = content[@"video_note"][@"duration"];

	} else if ([ctype isEqualToString:@"messageAnimation"]){
		hasStickers = [content[@"animation"][@"has_stickers"] boolValue];
		captionAbove = [content[@"show_caption_above_media"] boolValue];
		// Telegram GIFs are MP4, so they play like any video.
		photoFileId = content[@"animation"][@"thumbnail"][@"file"][@"id"];
		docFileId   = content[@"animation"][@"animation"][@"id"];
		docSize     = content[@"animation"][@"animation"][@"size"] ?:
					  content[@"animation"][@"animation"][@"expected_size"];
		docName     = content[@"animation"][@"file_name"];
		mediaWidth  = [content[@"animation"][@"width"] intValue];
		mediaHeight = [content[@"animation"][@"height"] intValue];

	} else if ([ctype isEqualToString:@"messageSticker"] ||
			   [ctype isEqualToString:@"messageAnimatedEmoji"]){
		NSDictionary *sticker = [ctype isEqualToString:@"messageSticker"]
			? content[@"sticker"]
			: content[@"animated_emoji"][@"sticker"];
		NSString *format = sticker[@"format"][@"@type"];

		if ([format isEqualToString:@"stickerFormatTgs"]){
			// Lottie vector animation - TGLottieView plays it. The thumbnail
			// is kept as what to show until the file arrives.
			docFileId   = sticker[@"sticker"][@"id"];
			photoFileId = sticker[@"thumbnail"][@"file"][@"id"];
			docName     = @"tgs";
		} else if ([format isEqualToString:@"stickerFormatWebm"]){
			// WebM VP9 video animation - TGLottieView plays it via TGWebMDecoder.
			docFileId   = sticker[@"sticker"][@"id"];
			photoFileId = sticker[@"thumbnail"][@"file"][@"id"];
			docName     = @"webm";
		} else if ([format isEqualToString:@"stickerFormatWebp"]){
			photoFileId = sticker[@"sticker"][@"id"];
		} else {
			// fallback
			photoFileId = sticker[@"thumbnail"][@"file"][@"id"];
		}

		// A big emoji keeps its own proportions (official sizes it from
		// the file's dimensions over 512); TDLib gives the expected size for
		// a sticker it does not know yet, so the row holds its place.
		if ([ctype isEqualToString:@"messageAnimatedEmoji"]) {
			NSDictionary *animated = content[@"animated_emoji"];
			mediaWidth = [sticker[@"width"] intValue] ?: [animated[@"sticker_width"] intValue];
			mediaHeight = [sticker[@"height"] intValue] ?: [animated[@"sticker_height"] intValue];
		}

		extra = content[@"emoji"] ?: sticker[@"emoji"];
		// A premium sticker carries an effect official plays once around it
		// (ChatMessageAnimatedStickerItemNode playPremiumStickerAnimation).
		id effect = sticker[@"full_type"][@"premium_animation"][@"id"];
		if ([sticker[@"full_type"][@"@type"] isEqualToString:@"stickerFullTypeRegular"] &&
				[effect respondsToSelector:@selector(longLongValue)] && [effect longLongValue] > 0)
			stickerEffectId = @([effect longLongValue]);
		id customId = sticker[@"full_type"][@"custom_emoji_id"];
		if (([customId isKindOfClass:NSNumber.class] || [customId isKindOfClass:NSString.class]) &&
				[customId longLongValue] != 0)
			stickerEmojiId = @([customId longLongValue]);

	} else if ([ctype isEqualToString:@"messageDocument"]){
		photoFileId = content[@"document"][@"thumbnail"][@"file"][@"id"];
		id thumbId = content[@"document"][@"thumbnail"][@"file"][@"id"];
		docThumbFileId = ([thumbId isKindOfClass:NSNumber.class] ||
						  [thumbId isKindOfClass:NSString.class])
				? @([thumbId longLongValue]) : @(0);
		docFileId   = content[@"document"][@"document"][@"id"];
		docReady    = [content[@"document"][@"document"][@"local"][@"is_downloading_completed"] boolValue];
		docName     = content[@"document"][@"file_name"];
		NSNumber *size = content[@"document"][@"document"][@"size"];
		docSize     = size ?: content[@"document"][@"document"][@"expected_size"];
		extra = size.longLongValue > 0
			? [NSString stringWithFormat:@"%@\n%.1f KB", docName ?: @"Document",
					size.doubleValue / 1024.0]
			: (docName ?: @"Document");

	} else if ([ctype isEqualToString:@"messageVoiceNote"]){
		docFileId = content[@"voice_note"][@"voice"][@"id"];
		duration  = content[@"voice_note"][@"duration"];
		// Telegram sends the shape of the sound with the message: five bits
		// per sample, which is what the bars in the bubble are drawn from.
		waveform  = TGBase64Decode(content[@"voice_note"][@"waveform"]);
		NSDictionary *speech = [content[@"voice_note"][@"speech_recognition_result"]
				isKindOfClass:NSDictionary.class]
				? content[@"voice_note"][@"speech_recognition_result"] : nil;
		NSString *speechType = [speech[@"@type"] isKindOfClass:NSString.class]
				? speech[@"@type"] : @"";
		if ([speechType isEqualToString:@"speechRecognitionResultPending"]){
			transcriptionPending = YES;
			transcription = [speech[@"partial_text"] isKindOfClass:NSString.class]
					? speech[@"partial_text"] : @"";
		} else if ([speechType isEqualToString:@"speechRecognitionResultText"]){
			transcription = [speech[@"text"] isKindOfClass:NSString.class]
					? speech[@"text"] : @"";
		}
		extra = @"";

	} else if ([ctype isEqualToString:@"messageAudio"]){
		docFileId = content[@"audio"][@"audio"][@"id"];
		docName   = content[@"audio"][@"file_name"];
		// A track has a name and a performer of its own, and a player that has
		// to fall back to the file name has nothing to put on a lock screen.
		audioTitle     = content[@"audio"][@"title"];
		audioPerformer = content[@"audio"][@"performer"];
		duration       = content[@"audio"][@"duration"];
		albumCoverId   = TGAudioCoverFileId(content[@"audio"]);
		extra = [audioTitle length] ? audioTitle : (docName ?: @"Audio");

	} else if ([ctype isEqualToString:@"messageContact"]){
		NSDictionary *c = content[@"contact"];
		NSString *name = [[NSString stringWithFormat:@"%@ %@",
				c[@"first_name"] ?: @"", c[@"last_name"] ?: @""]
				stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
		if (!name.length)
			name = c[@"phone_number"] ?: @"Contact";
		extra = [NSString stringWithFormat:@"%@\n%@", name, c[@"phone_number"] ?: @""];
		contactDict = @{
			@"name"        : name,
			@"firstName"   : c[@"first_name"] ?: @"",
			@"lastName"    : c[@"last_name"] ?: @"",
			@"phoneNumber" : c[@"phone_number"] ?: @"",
			@"userId"      : c[@"user_id"] ?: @(0),
			@"vcard"       : c[@"vcard"] ?: @"",
		};

	} else if ([ctype isEqualToString:@"messageVenue"]){
		NSDictionary *v = content[@"venue"];
		extra = [NSString stringWithFormat:@"%@\n%@",
				v[@"title"] ?: @"", v[@"address"] ?: @""];
		latitude  = v[@"location"][@"latitude"];
		longitude = v[@"location"][@"longitude"];
		venueDict = @{
			@"title"   : v[@"title"] ?: @"",
			@"address" : v[@"address"] ?: @"",
		};

	} else if ((serviceText = TGServiceMessageText(m, TGFlattenUserName, TGFlattenChatTitle))){
		// Every service action - members, pins, topics, boosts, gifts,
		// payments, video chats - says one sentence with its actor in it.
		// TGServiceMessageText owns the wording; nil means not a service.
		extra = serviceText;
		isService = YES;

	} else if ([ctype isEqualToString:@"messageCall"]){
		// A call is a row of its own, not a service line: it says which way it
		// went and whether it was answered, and it can be returned with a tap.
		NSNumber *dur = content[@"duration"];
		NSString *reason = content[@"discard_reason"][@"@type"];
		BOOL missed = [reason isEqualToString:@"callDiscardReasonMissed"] ||
					  [reason isEqualToString:@"callDiscardReasonDeclined"] ||
					  [reason isEqualToString:@"callDiscardReasonEmpty"];
		BOOL disconnected = [reason isEqualToString:@"callDiscardReasonDisconnected"];
		BOOL outgoing = [m[@"is_outgoing"] boolValue];

		// A video call says so, as in their list of calls.
		NSString *noun = [content[@"is_video"] boolValue] ? @"video call" : @"call";
		NSString *prefix = nil;
		if (disconnected)
			prefix = @"Disconnected";
		else if ([reason isEqualToString:@"callDiscardReasonDeclined"])
			prefix = outgoing ? @"Cancelled" : @"Declined";
		else if (missed)
			prefix = outgoing ? @"Cancelled" : @"Missed";
		else
			prefix = outgoing ? @"Outgoing" : @"Incoming";
		extra = [NSString stringWithFormat:@"%@ %@", prefix, noun];
		if (!missed && dur.integerValue > 0)
			extra = [NSString stringWithFormat:@"%@, %ld:%02ld", extra,
					(long)(dur.integerValue / 60), (long)(dur.integerValue % 60)];
		callState = (missed || disconnected) ? @"missed" : @"answered";
		isService = NO;

	} else if ([ctype isEqualToString:@"messageDice"]){
		// The throw itself is a sticker, not text: final_state has the one it
		// landed on, initial_state the rolling frame until it does. A slot
		// machine is its background with the three reels and the lever laid
		// over it in one frame, back to front as official stacks them
		// (SlotMachineAnimationNode).
		NSDictionary *state = [content[@"final_state"] isKindOfClass:NSDictionary.class]
				? content[@"final_state"] : content[@"initial_state"];
		NSDictionary *diceState = [state isKindOfClass:NSDictionary.class] ? state : nil;
		NSString *diceKind = [diceState[@"@type"] isKindOfClass:NSString.class]
				? diceState[@"@type"] : @"";
		NSDictionary *diceSticker = nil;
		if ([diceKind isEqualToString:@"diceStickersRegular"])
			diceSticker = diceState[@"sticker"];
		else if ([diceKind isEqualToString:@"diceStickersSlotMachine"]) {
			diceSticker = diceState[@"background"];
			NSMutableArray *layers = [NSMutableArray array];
			for (NSString *key in @[@"left_reel", @"center_reel", @"right_reel", @"lever"]) {
				NSDictionary *layer = [diceState[key] isKindOfClass:NSDictionary.class] ? diceState[key] : nil;
				id file = layer[@"sticker"][@"id"];
				if ([layer[@"format"][@"@type"] isEqualToString:@"stickerFormatTgs"] &&
						[file respondsToSelector:@selector(longLongValue)] && [file longLongValue] > 0)
					[layers addObject:@([file longLongValue])];
			}
			if (layers.count == 4)
				slotLayers = layers;
		}
		if (![diceSticker isKindOfClass:NSDictionary.class])
			diceSticker = nil;

		id stickerFile = diceSticker[@"sticker"][@"id"];
		NSNumber *stickerId = ([stickerFile isKindOfClass:NSNumber.class] ||
				[stickerFile isKindOfClass:NSString.class]) &&
				[stickerFile longLongValue] != 0
				? @([stickerFile longLongValue]) : nil;
		id thumbFile = diceSticker[@"thumbnail"][@"file"][@"id"];
		NSNumber *thumbId = ([thumbFile isKindOfClass:NSNumber.class] ||
				[thumbFile isKindOfClass:NSString.class]) &&
				[thumbFile longLongValue] != 0
				? @([thumbFile longLongValue]) : nil;
		NSString *diceFormat = [diceSticker[@"format"][@"@type"] isKindOfClass:NSString.class]
				? diceSticker[@"format"][@"@type"] : @"";

		if (stickerId && [diceFormat isEqualToString:@"stickerFormatTgs"]){
			docFileId   = stickerId;
			photoFileId = thumbId;
			docName     = @"tgs";
			extra       = @"";
		} else if (stickerId && [diceFormat isEqualToString:@"stickerFormatWebm"]){
			docFileId   = stickerId;
			photoFileId = thumbId;
			docName     = @"webm";
			extra       = @"";
		} else if (stickerId && [diceFormat isEqualToString:@"stickerFormatWebp"]){
			photoFileId = stickerId;
			extra       = @"";
		} else {
			NSString *emoji = [content[@"emoji"] isKindOfClass:NSString.class]
					? content[@"emoji"] : @"Dice";
			id value = content[@"value"];
			NSString *valueText = ([value isKindOfClass:NSNumber.class] ||
					[value isKindOfClass:NSString.class])
					? [NSString stringWithFormat:@"%@", value] : @"";
			extra = [NSString stringWithFormat:@"%@  %@", emoji, valueText];
		}

	} else if ([ctype isEqualToString:@"messageGame"]){
		extra = [NSString stringWithFormat:@"Game: %@",
				content[@"game"][@"title"] ?: @""];

	} else if ([ctype isEqualToString:@"messagePoll"]){
		// Rendered by the chat as a question with its options and their share
		// of the vote; the flattened form carries them as one block of text.
		NSDictionary *poll = content[@"poll"];
		NSMutableString *lines = [NSMutableString stringWithFormat:@"%@\n",
				poll[@"question"][@"text"] ?: poll[@"question"] ?: @"Poll"];
		NSInteger total = [poll[@"total_voter_count"] integerValue];
		BOOL deletable = NO;
		for (NSDictionary *option in poll[@"options"]){
			[lines appendFormat:@"%@  %@%ld%%\n",
					[option[@"is_chosen"] boolValue] ? @"\u25c9" : @"\u25cb",
					option[@"text"][@"text"] ?: option[@"text"] ?: @"",
					(long)[option[@"vote_percentage"] integerValue]];
			if ([option[@"properties"][@"can_be_deleted"] boolValue])
				deletable = YES;
		}
		[lines appendFormat:@"%ld voted", (long)total];
		extra = lines;
		isService = NO;
		// The menu asks what the poll still allows: voters, an open vote,
		// options deleted after the fact.
		pollInfo = @{
			@"voters"    : poll[@"can_get_voters"] ?: @NO,
			@"open"      : @(![poll[@"is_closed"] boolValue]),
			@"deletable" : @(deletable),
			@"stats"     : poll[@"can_get_poll_vote_statistics"] ?: @NO,
		};

	} else if ([ctype isEqualToString:@"messageLocation"]){
		NSDictionary *loc = content[@"location"];
		extra = @"Location";
		latitude  = loc[@"latitude"];
		longitude = loc[@"longitude"];

	} else if ([ctype isEqualToString:@"messageLiveLocation"]){
		// The same card as a fixed point, said differently: a live location is
		// a place that keeps changing, and the map is still worth drawing.
		NSDictionary *loc = content[@"location"];
		NSInteger heading = [content[@"heading"] integerValue];
		if (heading > 0 && heading <= 360) {
			static NSString *const dirs[] = {@"N", @"NE", @"E", @"SE", @"S", @"SW", @"W", @"NW"};
			NSUInteger idx = (NSUInteger)(((heading + 22) % 360) / 45);
			extra = [NSString stringWithFormat:@"Live location · %ld s left · %@ (%ld°)",
					(long)[content[@"expires_in"] integerValue], dirs[idx], (long)heading];
		} else {
			extra = [NSString stringWithFormat:@"Live location · %ld s left",
					(long)[content[@"expires_in"] integerValue]];
		}
		latitude  = loc[@"location"][@"latitude"];
		longitude = loc[@"location"][@"longitude"];
		liveEditable = [content[@"expires_in"] integerValue] > 0;

	} else if ([ctype isEqualToString:@"messageInvoice"]){
		NSInteger amount = [content[@"total_amount"] integerValue];
		NSString *currency = content[@"currency"] ?: @"";
		extra = amount > 0
			? [NSString stringWithFormat:@"%@\n%.2f %@", content[@"product_info"][@"title"]
					?: content[@"title"] ?: @"Invoice", amount / 100.0, currency]
			: (content[@"product_info"][@"title"] ?: @"Invoice");

	} else if ([ctype isEqualToString:@"messageRichMessage"]){
		NSDictionary *rich = TGRichMessageFlatten(content);
		extra = rich[@"text"];
		if (!extra.length)
			extra = @"Rich message";
		if ([rich[@"entities"] count])
			richEntities = rich[@"entities"];
		if (rich[@"photoFileId"] && !photoFileId) {
			photoFileId = rich[@"photoFileId"];
			bigPhotoFileId = rich[@"photoFileId"];
			mediaWidth = [rich[@"mediaWidth"] intValue];
			mediaHeight = [rich[@"mediaHeight"] intValue];
		}
		if ([rich[@"inlineRows"] count])
			richInlineRows = rich[@"inlineRows"];
		isService = NO;

	} else if ([ctype isEqualToString:@"messageStory"]){
		int64_t posterId = [content[@"story_poster_chat_id"] longLongValue];
		NSString *posterName = [[TGClient shared] nameForUserId:posterId];
		extra = posterName.length ? [NSString stringWithFormat:@"Story by %@", posterName] : @"Story";

	} else if ([ctype isEqualToString:@"messagePaidMedia"]){
		NSDictionary *commerce = TGFlattenCommerceContent(content);
		NSDictionary *paid = commerce[@"paidMedia"];
		if ([paid isKindOfClass:NSDictionary.class]) {
			if ([paid[@"starCount"] respondsToSelector:@selector(longLongValue)])
				starCount = [paid[@"starCount"] longLongValue];
			NSArray *items = paid[@"items"];
			if ([items isKindOfClass:NSArray.class] && items.count > 0 && [items[0] isKindOfClass:NSDictionary.class]) {
				NSDictionary *first = items[0];
				mediaWidth = [first[@"width"] intValue];
				mediaHeight = [first[@"height"] intValue];
				if ([first[@"kind"] isEqualToString:@"preview"]) {
					paidPreview = YES;
				}
			}
		}
		if (starCount == 0 && [content[@"star_count"] respondsToSelector:@selector(longLongValue)]) {
			starCount = [content[@"star_count"] longLongValue];
		}
		NSArray *rawMedia = [content[@"media"] isKindOfClass:NSArray.class] ? content[@"media"] : @[];
		if (mediaWidth == 0 && rawMedia.count > 0 && [rawMedia[0] isKindOfClass:NSDictionary.class]) {
			mediaWidth = [rawMedia[0][@"width"] intValue];
			mediaHeight = [rawMedia[0][@"height"] intValue];
			if (!paidPreview && ![rawMedia[0][@"@type"] isEqualToString:@"paidMediaPhoto"] &&
				![rawMedia[0][@"@type"] isEqualToString:@"paidMediaVideo"]) {
				paidPreview = YES;
			}
		}
		if (!paidPreview) {
			extra = [NSString stringWithFormat:@"Paid media, %lld stars", (long long)starCount];
		}

	} else if ([ctype isEqualToString:@"messageChecklist"]){
		NSDictionary *list = content[@"checklist"];
		NSMutableString *lines = [NSMutableString stringWithFormat:@"%@\n",
				list[@"title"][@"text"] ?: @"Checklist"];
		for (NSDictionary *task in list[@"tasks"])
			[lines appendFormat:@"%@ %@\n",
					task[@"completed_by_user_id"] ? @"☑" : @"☐",
					task[@"text"][@"text"] ?: @""];
		extra = [lines stringByTrimmingCharactersInSet:
				[NSCharacterSet whitespaceAndNewlineCharacterSet]];

	}

	// Ephemeral bot reply in groups (private to the caller)
	BOOL isEphemeral = NO;
	if ([m[@"ephemeral_content"] isKindOfClass:NSDictionary.class]){
		NSDictionary *econtent = m[@"ephemeral_content"];
		NSString *etype = econtent[@"@type"];
		if ([etype isEqualToString:@"messageText"] && [econtent[@"text"][@"text"] length]){
			extra = [NSString stringWithFormat:@"(Only you) %@", econtent[@"text"][@"text"]];
		}
		isEphemeral = YES;
	} else if ([m[@"ephemeral_content"] boolValue]){
		isEphemeral = YES;
	}

	// A caption wins; then whatever the content itself says; and for a plain
	// picture, nothing at all - the image speaks for itself.
	NSString *caption = [content[@"caption"] isKindOfClass:NSDictionary.class]
			? content[@"caption"][@"text"]
			: ([content[@"caption"] isKindOfClass:NSString.class] ? content[@"caption"] : nil);
	NSString *text;
	if (caption.length)      text = caption;
	else if (paidPreview)    text = @"";
	else if (extra.length)   text = extra;
	else if (photoFileId)    text = @"";
	else {
		// The preview knows the common types by name. When it does not,
		// nobody has a branch for this content anywhere - the phrase
		// fallback below speaks instead, and it is a system notice, not a
		// regular message.
		NSString *known = TGKnownMessagePreview(m);
		text        = known ?: TGPhraseFromTypeName(ctype);
		isService  |= known == nil;
	}

	if (isEphemeral && text.length && ![text hasPrefix:@"(Only you)"]) {
		text = [NSString stringWithFormat:@"(Only you) %@", text];
	}

	// A content type with its own branch can still say nothing - an empty
	// text message, say. An empty bubble reads as a bug, so it says what it
	// is as a service line. The unknown types never reach this: the preview
	// above already gave them their phrase, as a service line.
	if ([ctype isEqualToString:@"messageWidget"]) {
		(void)content[@"widget_id"];
		(void)content[@"html"];
		(void)content[@"chat_data"];
		(void)content[@"public_data"];
		(void)[content[@"can_send_queries"] boolValue];
		(void)[content[@"can_send_background_queries"] boolValue];
		(void)[content[@"is_copy"] boolValue];
	}
	if (!text.length && !photoFileId && !docFileId && !latitude && !paidPreview){
		text = TGPhraseFromTypeName(ctype);
		isService = YES;
	}

	// Reply, forward and edit state - three things a chat is unreadable
	// without, because a bare answer loses what it answers.
	NSDictionary *replyTo = m[@"reply_to"];
	NSNumber *replyId = nil;
	NSString *replyText = nil;
	NSArray *quoteEntities = nil;
	if ([replyTo[@"@type"] isEqualToString:@"messageReplyToMessage"]){
		replyId = replyTo[@"message_id"];
		// Newer TDLib carries the quoted text inline; otherwise the chat view
		// fetches the original by id.
		id quoteObj = replyTo[@"quote"];
		if ([quoteObj isKindOfClass:[NSDictionary class]]){
			id quoteTextObj = quoteObj[@"text"];
			if ([quoteTextObj isKindOfClass:[NSDictionary class]]){
				replyText = quoteTextObj[@"text"];
				if ([quoteTextObj[@"entities"] isKindOfClass:[NSArray class]]){
					quoteEntities = quoteTextObj[@"entities"];
				}
			} else if ([quoteTextObj isKindOfClass:[NSString class]]){
				replyText = quoteTextObj;
				if ([quoteObj[@"entities"] isKindOfClass:[NSArray class]]){
					quoteEntities = quoteObj[@"entities"];
				}
			}
		}
	}

	NSString *forwardFrom = nil;
	NSDictionary *origin = m[@"forward_info"][@"origin"];
	NSString *originType = origin[@"@type"];
	if ([originType isEqualToString:@"messageOriginUser"])
		forwardFrom = [[TGClient shared] nameForUserId:
				[origin[@"sender_user_id"] longLongValue]] ?: @"a user";
	else if ([originType isEqualToString:@"messageOriginHiddenUser"])
		forwardFrom = origin[@"sender_name"];
	else if ([originType isEqualToString:@"messageOriginChannel"]){
		int64_t srcChatId = [origin[@"chat_id"] longLongValue]
				?: [m[@"forward_info"][@"source"][@"chat_id"] longLongValue];
		NSString *chatTitle = srcChatId ? [[TGClient shared] titleForChat:srcChatId] : nil;
		NSString *signature = origin[@"author_signature"];
		if (chatTitle.length && signature.length)
			forwardFrom = [NSString stringWithFormat:@"%@ (%@)", chatTitle, signature];
		else
			forwardFrom = chatTitle.length ? chatTitle : (signature.length ? signature : @"a channel");
	}
	else if ([originType isEqualToString:@"messageOriginChat"]) {
		int64_t srcChatId = [origin[@"sender_chat_id"] longLongValue]
				?: [m[@"forward_info"][@"source"][@"chat_id"] longLongValue];
		NSString *chatTitle = srcChatId ? [[TGClient shared] titleForChat:srcChatId] : nil;
		forwardFrom = chatTitle.length ? chatTitle : (origin[@"author_signature"] ?: @"a chat");
	}

	// The one reactor the message menu can name for a report: the latest
	// sender of the first reaction group that hands its senders over, user
	// senders only - a channel campaign is a chat-admin problem, not a
	// per-reaction report.
	NSDictionary *reactionReport = nil;
	NSArray *reactionGroups = m[@"interaction_info"][@"reactions"][@"reactions"];
	NSArray *paidReactors = [m[@"interaction_info"][@"reactions"][@"paid_reactors"] isKindOfClass:NSArray.class]
			? m[@"interaction_info"][@"reactions"][@"paid_reactors"] : nil;
	(void)paidReactors;
	for (NSDictionary *group in reactionGroups){
		if (![group isKindOfClass:NSDictionary.class])
			continue;
		NSArray *senders = group[@"recent_sender_ids"];
		NSDictionary *send = [senders isKindOfClass:NSArray.class]
				? senders.firstObject : nil;
		NSInteger reactionUserId = [send isKindOfClass:NSDictionary.class]
				? [send[@"user_id"] longLongValue] : 0;
		if (!reactionUserId)
			continue;
		NSString *who = [[TGClient shared] nameForUserId:reactionUserId]
				?: @"someone";
		NSString *emoji = group[@"type"][@"emoji"];
		reactionReport = @{
			@"emoji"  : emoji.length ? emoji : @"\U00002B50",
			@"userId" : @(reactionUserId),
			@"sender" : send,
			@"name"   : who,
		};
		break;
	}

	NSDictionary *lp = content[@"link_preview"] ?: content[@"web_page"];
	NSString *lpSite = lp[@"site_name"] ?: @"";
	NSString *lpTitle = lp[@"title"] ?: @"";
	NSString *lpDesc = [lp[@"description"] isKindOfClass:NSDictionary.class]
			? (lp[@"description"][@"text"] ?: @"") : (lp[@"description"] ?: @"");
	NSString *lpUrl = lp[@"url"] ?: @"";
	NSDictionary *lpButton = TGLinkPreviewAction(lp);
	if (lpButton[@"title"])
		lpTitle = lpButton[@"title"];
	if ([lpButton[@"dropsText"] boolValue]) {
		lpSite = @"";
		lpDesc = @"";
	}

	NSString *authorSignature = @"";
	id rawSig = m[@"author_signature"];
	if ([rawSig isKindOfClass:NSString.class]) {
		authorSignature = (NSString *)rawSig;
	}

	int64_t viewCount = 0;
	if ([m[@"interaction_info"] isKindOfClass:NSDictionary.class]) {
		id rawViews = m[@"interaction_info"][@"view_count"];
		if ([rawViews respondsToSelector:@selector(longLongValue)]) {
			viewCount = [rawViews longLongValue];
		}
	}

	NSDictionary *sendingState = [m[@"sending_state"] isKindOfClass:NSDictionary.class]
			? m[@"sending_state"] : nil;
	BOOL failed = [sendingState[@"@type"]
			isEqualToString:@"messageSendingStateFailed"];
	NSString *sendError = @"";
	BOOL canRetrySend = NO;
	if (failed){
		id record = sendingState[@"error"];
		if ([record isKindOfClass:NSDictionary.class])
			sendError = [record[@"message"] isKindOfClass:NSString.class]
					? record[@"message"] : @"";
		if (!sendError.length && [sendingState[@"error_message"] isKindOfClass:NSString.class])
			sendError = sendingState[@"error_message"];
		id retry = sendingState[@"can_retry"];
		canRetrySend = retry ? [retry boolValue] : YES;
	}

	NSDictionary *row = @{
		@"id"        : m[@"id"] ?: @(0),
		@"caption"   : caption    ?: @"",
		@"text"      : text,
		@"replyId"       : replyId    ?: [NSNull null],
		@"replyText"     : replyText  ?: @"",
		@"quoteEntities" : quoteEntities ?: @[],
		@"forward"   : forwardFrom ?: @"",
		@"edited"    : @([m[@"edit_date"] doubleValue] > 0),
		@"kind"      : ctype ?: @"",
		@"date"      : m[@"date"] ?: @(0),
		@"outgoing"  : m[@"is_outgoing"] ?: @NO,
		@"photoId"   : photoFileId ?: [NSNull null],
		@"bigPhotoId": bigPhotoFileId ?: (photoFileId ?: [NSNull null]),
		@"hasStickers" : @(hasStickers),
		@"mediaWidth": @(mediaWidth),
		@"mediaHeight": @(mediaHeight),
		@"paidPreview": @(paidPreview),
		@"starCount" : @(starCount),
		@"linkPreviewSite"  : lpSite ?: @"",
		@"linkPreviewTitle" : lpTitle ?: @"",
		@"linkPreviewDesc"  : lpDesc ?: @"",
		@"linkPreviewUrl"   : lpUrl ?: @"",
		@"linkPreviewAction": lpButton[@"action"] ?: @"",
		@"senderTag"        : m[@"sender_tag"] ?: @"",
		// The inline bot that made it: "Name via @gif" in the sender line.
		// TDLib sends the bot's updateUser before the message, so its
		// username is in the raw user cache by now.
		@"viaBotId"         : m[@"via_bot_user_id"] ?: @0,
		@"viaBot"           : TGUFirstActiveUsername([TGClient shared].rawUsersById[m[@"via_bot_user_id"] ?: @0]) ?: @"",
		// The file behind docId can be a smaller alternative of the original;
		// its own size decides whether the software player may try it.
		@"docWidth"  : @(docWidth),
		@"docHeight" : @(docHeight),
		@"docId"     : docFileId   ?: [NSNull null],
		@"slotLayers": slotLayers  ?: @[],
		@"stickerEffectId": stickerEffectId ?: @0,
		@"videoFallbackId" : videoFallbackId ?: [NSNull null],
		@"docThumbFileId" : docThumbFileId ?: @(0),
		@"docName"   : docName     ?: @"",
		@"stickerEmojiId" : stickerEmojiId ?: @(0),
		@"docSize"   : docSize     ?: @(0),
		@"docReady"  : @(docReady),
		@"transcription" : transcription ?: @"",
		@"transcriptionPending" : @(transcriptionPending),
		@"service"   : @(isService),
		// Several photos sent together share an album id; the chat draws them
		// as one block rather than as unrelated messages. The C-ABI bridge
		// hands media_album_id as an NSNumber, while JSON handed a string.
		@"albumId"   : ([m[@"media_album_id"] isKindOfClass:NSString.class]
				? m[@"media_album_id"]
				: ([m[@"media_album_id"] respondsToSelector:@selector(longLongValue)] &&
				   [m[@"media_album_id"] longLongValue] != 0
				   ? [m[@"media_album_id"] stringValue] : @"")),
		// The effect the sender attached; its id is what getMessageEffect
		// answers for. 0 is most messages.
		@"effectId"  : m[@"effect_id"] ?: @(0),
		// "\U0001F44D 3" per reaction, joined - enough to show under a bubble.
		@"reactions" : TGReactionSummary(m) ?: @"",
		// The same groups in the shape the chips draw: emoji, count, whether
		// it is yours, and - for a sole reactor - who it was and their photo.
		@"reactionGroups" : TGFlattenReactionGroups(m),
		// How many times a channel or group message was seen. Zero where
		// Telegram did not count, which is every private chat.
		@"viewCount" : @(viewCount),
		// The author signature on a channel post or forwarded message, empty string when unsigned.
		@"authorSignature" : authorSignature,
		// A suggested post the channel was paid Stars for: deleting it within
		// a day loses them (official PublishedSuggestedPostMessageAttribute).
		@"paidStarPost" : @([m[@"is_paid_star_suggested_post"] boolValue]),
		// A reply a Business bot sent for the account carries the bot's name
		// by the time (official messageTimestampStatusAuthorTitle,
		// InlineBusinessBotMessageAttribute).
		@"businessBotName" : ([m[@"sender_business_bot_user_id"] longLongValue] != 0
				? ([[TGClient shared] nameForUserId:[m[@"sender_business_bot_user_id"] longLongValue]] ?: @"")
				: @""),
		// Your own reaction, so the menu can offer to take it off.
		@"myReaction" : TGMyReactionEmoji(m) ?: @"",
		// Buttons a bot put under its message, and the keyboard it asked for.
		@"inlineRows" : (TGFlattenReplyMarkup(m[@"reply_markup"])[@"inlineRows"] ?: richInlineRows ?: @[]),
		// A channel post with a discussion group under it: reply_info is set
		// there (count 0 included) and the post can open its comments.
		// Messages inside the discussion group carry reply_info too, and are
		// not posts, so is_channel_post decides.
		@"canComment" : @([m[@"is_channel_post"] boolValue]
				&& [m[@"interaction_info"][@"reply_info"] isKindOfClass:NSDictionary.class]),
		@"replyCount" : m[@"interaction_info"][@"reply_info"][@"reply_count"] ?: @0,
		@"reactionReport" : reactionReport ?: [NSNull null],
		// A message TDLib could not get out. It stays in the history with a
		// sending state that says so, and it is the only kind worth resending.
		// The reason and can_retry ride along: the bubble has room for the
		// mark, the store keeps the sentence for the retry path.
		@"failed"    : @(failed),
		@"errorMessage" : sendError,
		@"canRetry"  : @(canRetrySend),
		// Options of a poll, so tapping one can vote, and the parts the chat
		// draws around them.
		@"pollOptions"  : m[@"content"][@"poll"][@"options"] ?: @[],
		@"pollQuestion" : m[@"content"][@"poll"][@"question"][@"text"] ?: @"",
		@"pollTotal"    : m[@"content"][@"poll"][@"total_voter_count"] ?: @0,
		@"pollClosed"   : m[@"content"][@"poll"][@"is_closed"] ?: @NO,
		@"pollVoters"   : (pollInfo[@"voters"] ?: @NO),
		@"pollStats"    : (pollInfo[@"stats"] ?: @NO),
		@"pollOpen"     : (pollInfo[@"open"] ?: @NO),
		@"pollDeletable": (pollInfo[@"deletable"] ?: @NO),
		@"pollAnonymous": m[@"content"][@"poll"][@"is_anonymous"] ?: @YES,
		// A suggested post is approved or declined from the message menu;
		// the record is read through getMessage when that screen opens.
		@"hasSuggestedPost": @([m[@"suggested_post_info"] isKindOfClass:NSDictionary.class]),
		@"factCheck" : [m[@"fact_check"] isKindOfClass:NSDictionary.class]
				? (m[@"fact_check"][@"text"][@"text"] ?: @"") : @"",
		@"liveEditable": @(liveEditable),
		@"duration"  : duration ?: @0,
		// A voice note nobody has listened to, or a round note nobody has
		// watched. Telegram draws both as not-yet-heard until they are, so
		// the chat has to know which ones they are.
		@"channelPost" : @([m[@"is_channel_post"] boolValue]),
		// TDLib says NO for a protected chat and for self-destructing media:
		// then nothing may leave the chat - no copy, forward or save. A local
		// message TDLib never described is ours to keep.
		@"canBeSaved" : @(m[@"can_be_saved"] ? [m[@"can_be_saved"] boolValue] : YES),
		// Photos, videos and GIFs can have their caption placed above the media.
		@"captionAbove" : @(captionAbove),
		// Photos, videos and GIFs sent as spoilers stay covered until tapped.
		@"hasSpoiler" : @([content[@"has_spoiler"] boolValue]),
		@"unplayed"  : @(([ctype isEqualToString:@"messageVoiceNote"] &&
							![content[@"is_listened"] boolValue]) ||
						 ([ctype isEqualToString:@"messageVideoNote"] &&
							![content[@"is_viewed"] boolValue])),
		// The one-time marks a message can carry. "Immediately" is the "1"
		// button's way of saying the content is gone the moment it is
		// opened; "Timer" ticks after the open, second counts for the chat
		// to show how long it has.
		@"viewOnce" : @([destType isEqualToString:
				@"messageSelfDestructTypeImmediately"]),
		// Secret chat media: blurred, opened alone, once
		// (ChatMessageInteractiveMediaNode.swift, isSecretMedia).
		@"secretMedia" : @([content[@"is_secret"] boolValue]),
		@"destructSeconds" : ([destType isEqualToString:
				@"messageSelfDestructTypeTimer"]
				? m[@"self_destruct_type"][@"self_destruct_time"] ?: @0 : @0),
		@"waveform"  : waveform ?: [NSData data],
		@"audioTitle"     : audioTitle     ?: @"",
		@"audioPerformer" : audioPerformer ?: @"",
		// A bot's ephemeral reply carries the id the edit and delete calls
		// name. A regular message has none, and the key stays zero.
		@"ephemeralMessageId" : m[@"ephemeral_message_id"] ?: @(0),
		@"isEphemeral"        : @(isEphemeral),
		@"summaryLanguageCode": [m[@"summary_language_code"] isKindOfClass:NSString.class]
									? m[@"summary_language_code"] : @"",
		@"guestBotCallerId"   : m[@"guest_bot_caller_id"] ?: @0,
		@"albumCoverId"   : albumCoverId   ?: [NSNull null],
		@"senderId"  : m[@"sender_id"][@"user_id"] ?: @(0),
		@"lat"       : latitude    ?: [NSNull null],
		@"lon"       : longitude   ?: [NSNull null],
		@"callState" : callState   ?: @"",
		@"contact"   : contactDict ?: [NSNull null],
		@"venue"     : venueDict   ?: [NSNull null],
		@"entities"  : ([content[@"caption"] isKindOfClass:[NSDictionary class]] && content[@"caption"][@"entities"])
							? content[@"caption"][@"entities"]
							: (([content[@"text"] isKindOfClass:[NSDictionary class]] && content[@"text"][@"entities"])
								? content[@"text"][@"entities"] : (richEntities ?: @[])),
	};

	// Paid media, invoices, giveaways, gifts, polls, pins, shared chats,
	// calls, checklists, stories, games, dice: the structured fields their
	// bubbles draw from. Nil for every other content.
	NSDictionary *structured = TGFlattenCommerceContent(content)
			?: TGFlattenInteractiveContent(content);
	// A live location also needs its last move, to say how fresh it is.
	NSDictionary *live = TGFlattenLiveLocation(content);
	if (live)
		structured = @{@"live" : live, @"editDate" : @([m[@"edit_date"] longLongValue])};
	BOOL sending = [m[@"sending_state"][@"@type"]
			isEqualToString:@"messageSendingStatePending"];
	BOOL hasCommunity = ([ctype isEqualToString:@"messageChatAddedToCommunity"] ||
			[ctype isEqualToString:@"messageChatJoinFromCommunity"]);

	NSDictionary *extras = TGFlattenMessageExtras(m, lp);

	// Only those rows and a sending row pay for the extra mutable copy:
	// every other row keeps the literal dictionary it has always been.
	if (structured || sending || hasCommunity || extras){
		NSMutableDictionary *richer = [row mutableCopy];
		if (structured)
			[richer addEntriesFromDictionary:structured];
		if (extras)
			[richer addEntriesFromDictionary:extras];
		if (sending)
			richer[@"sending"] = @YES;
		if (hasCommunity) {
			int64_t cid = [content[@"community_id"] respondsToSelector:@selector(longLongValue)]
					? [content[@"community_id"] longLongValue] : 0;
			richer[@"communityId"] = @(cid);
		}
		return [[TGMessageModel alloc] initWithDictionary:richer];
	}
	return [[TGMessageModel alloc] initWithDictionary:row];
}

NSArray *TGMediaPageAppending(NSArray *existing, NSArray *more) {
	if (!more.count)
		return existing ?: @[];
	if (!existing.count)
		return more;
	NSMutableSet *known = [NSMutableSet setWithCapacity:existing.count];
	for (NSDictionary *message in existing){
		NSNumber *messageId = message[@"id"];
		if ([messageId isKindOfClass:NSNumber.class])
			[known addObject:messageId];
	}
	NSMutableArray *out = [existing mutableCopy];
	for (NSDictionary *message in more){
		NSNumber *messageId = message[@"id"];
		if ([messageId isKindOfClass:NSNumber.class] && [known containsObject:messageId])
			continue;
		[out addObject:message];
		if ([messageId isKindOfClass:NSNumber.class])
			[known addObject:messageId];
	}
	return out;
}



NSDictionary *TGActionBarFields(NSDictionary *bar) {
	NSString *kind = [bar isKindOfClass:NSDictionary.class] ? bar[@"@type"] : nil;
	if (![kind isKindOfClass:NSString.class] || !kind.length)
		return @{};
	NSMutableDictionary *out = [NSMutableDictionary dictionaryWithObject:kind forKey:@"actionBarKind"];
	if ([bar[@"can_unarchive"] boolValue])
		out[@"actionBarCanUnarchive"] = @YES;
	if ([kind isEqualToString:@"chatActionBarJoinRequest"]){
		out[@"actionBarText"] = bar[@"title"] ?: @"";
		out[@"actionBarRequestDate"] = bar[@"request_date"] ?: @0;
		out[@"actionBarIsChannel"] = bar[@"is_channel"] ?: @NO;
	}
	NSDictionary *info = [bar[@"account_info"] isKindOfClass:NSDictionary.class] ? bar[@"account_info"] : nil;
	if (info)
		out[@"actionBarAccount"] = @{
			@"registrationMonth" : info[@"registration_month"] ?: @0,
			@"registrationYear"  : info[@"registration_year"] ?: @0,
			@"country"           : info[@"phone_number_country_code"] ?: @"",
			@"nameChanged"       : info[@"last_name_change_date"] ?: @0,
			@"photoChanged"      : info[@"last_photo_change_date"] ?: @0,
		};
	return out;
}

NSDictionary *TGBusinessBotBarFields(NSDictionary *bar) {
	if (![bar isKindOfClass:NSDictionary.class] || [bar[@"bot_user_id"] longLongValue] == 0)
		return @{};
	return @{@"businessBot" : @{@"botId" : bar[@"bot_user_id"],
		@"paused" : bar[@"is_bot_paused"] ?: @NO,
		@"canReply" : bar[@"can_bot_reply"] ?: @NO,
		@"manageUrl" : bar[@"manage_url"] ?: @""}};
}
