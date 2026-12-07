//
// TGRichMessageFlatten.m - a rich message (messageRichMessage) as the bubble
// draws it: one text with entities for the styles, the first picture, and
// the button rows under the bubble. The bubble is a preview; the tap opens
// the raw blocks, kept in "blocks", in the Instant View reader, which draws
// tables, documents, formulas and every other block in full.
//
#import "TGMessageFlatten.h"
#import "TGLocalization.h"

static void TGRichAppend(id text, NSMutableString *out, NSMutableArray *entities, NSMutableArray *buttons);

static void TGRichEntity(NSMutableArray *entities, NSUInteger start, NSUInteger length, NSDictionary *type) {
	if (length)
		[entities addObject:@{@"offset" : @(start), @"length" : @(length), @"type" : type}];
}

/// The RichText kinds that map onto a message entity, with the fields the
/// entity needs from the run.
static NSDictionary *TGRichEntityType(NSDictionary *text) {
	NSString *type = text[@"@type"];
	NSDictionary *simple = @{@"richTextBold" : @"textEntityTypeBold", @"richTextItalic" : @"textEntityTypeItalic",
							 @"richTextUnderline" : @"textEntityTypeUnderline",
							 @"richTextStrikethrough" : @"textEntityTypeStrikethrough",
							 @"richTextFixed" : @"textEntityTypeCode", @"richTextSpoiler" : @"textEntityTypeSpoiler",
							 @"richTextMention" : @"textEntityTypeMention", @"richTextHashtag" : @"textEntityTypeHashtag",
							 @"richTextCashtag" : @"textEntityTypeCashtag", @"richTextBotCommand" : @"textEntityTypeBotCommand",
							 @"richTextEmailAddress" : @"textEntityTypeEmailAddress",
							 @"richTextPhoneNumber" : @"textEntityTypePhoneNumber",
							 @"richTextBankCardNumber" : @"textEntityTypeBankCardNumber"};
	if (simple[type])
		return @{@"@type" : simple[type]};
	if ([type isEqualToString:@"richTextUrl"] || [type isEqualToString:@"richTextReferenceLink"] ||
			[type isEqualToString:@"richTextAnchorLink"])
		return [text[@"url"] length] ? @{@"@type" : @"textEntityTypeTextUrl", @"url" : text[@"url"]} : nil;
	if ([type isEqualToString:@"richTextMentionName"])
		return @{@"@type" : @"textEntityTypeMentionName", @"user_id" : text[@"user_id"] ?: @0};
	if ([type isEqualToString:@"richTextDateTime"])
		return @{@"@type" : @"textEntityTypeDateTime", @"unix_time" : text[@"unix_time"] ?: @0,
				 @"formatting_type" : text[@"formatting_type"] ?: [NSNull null]};
	return nil;
}

static void TGRichAppend(id text, NSMutableString *out, NSMutableArray *entities, NSMutableArray *buttons) {
	if ([text isKindOfClass:NSString.class]) {
		[out appendString:text];
		return;
	}
	if (![text isKindOfClass:NSDictionary.class])
		return;
	NSString *type = text[@"@type"] ?: @"";
	if ([type isEqualToString:@"richTextPlain"]) {
		if ([text[@"text"] isKindOfClass:NSString.class])
			[out appendString:text[@"text"]];
		return;
	}
	if ([type isEqualToString:@"richTexts"]) {
		for (id item in text[@"texts"])
			TGRichAppend(item, out, entities, buttons);
		return;
	}
	NSUInteger start = out.length;
	if ([type isEqualToString:@"richTextMathematicalExpression"]) {
		// The reader typesets the formula; a line of text shows its source.
		[out appendString:[text[@"expression"] isKindOfClass:NSString.class] ? text[@"expression"] : @""];
		TGRichEntity(entities, start, out.length - start, @{@"@type" : @"textEntityTypeCode"});
		return;
	}
	if ([type isEqualToString:@"richTextCustomEmoji"]) {
		[out appendString:[text[@"alternative_text"] length] ? text[@"alternative_text"] : @"?"];
		TGRichEntity(entities, start, out.length - start, @{@"@type" : @"textEntityTypeCustomEmoji",
				@"custom_emoji_id" : text[@"custom_emoji_id"] ?: @0});
		return;
	}
	if ([type isEqualToString:@"richTextButton"]) {
		// A button inside a line joins the rows under the bubble.
		NSDictionary *button = [text[@"button"] isKindOfClass:NSDictionary.class] ? text[@"button"] : nil;
		if (button && buttons)
			[buttons addObject:@[TGFlattenRichButton(button)]];
		return;
	}
	if (text[@"text"])
		TGRichAppend(text[@"text"], out, entities, buttons);
	NSDictionary *entity = TGRichEntityType(text);
	if (entity)
		TGRichEntity(entities, start, out.length - start, entity);
}

NSDictionary *TGFlattenRichButton(NSDictionary *button) {
	NSMutableString *title = [NSMutableString string];
	TGRichAppend(button[@"text"], title, [NSMutableArray array], nil);
	NSMutableDictionary *keyboard = [button mutableCopy];
	keyboard[@"text"] = title;
	return TGFlattenInlineButton(keyboard);
}

/// One block's text on a line of its own, with `wrap` over all of it.
static void TGRichLine(NSMutableString *out, NSMutableArray *entities, NSMutableArray *buttons,
		id text, NSString *prefix, NSString *wrap) {
	if (!text || [text isKindOfClass:NSNull.class])
		return;
	if (out.length)
		[out appendString:@"\n"];
	if (prefix.length)
		[out appendString:prefix];
	NSUInteger start = out.length;
	TGRichAppend(text, out, entities, buttons);
	if (wrap)
		TGRichEntity(entities, start, out.length - start, @{@"@type" : wrap});
}

typedef struct {
	__unsafe_unretained NSMutableString *out;
	__unsafe_unretained NSMutableArray *entities;
	__unsafe_unretained NSMutableArray *buttons;
	__unsafe_unretained NSMutableDictionary *media;
} TGRichSink;

static void TGRichBlocks(NSArray *blocks, TGRichSink sink);

static void TGRichMedia(NSDictionary *block, TGRichSink sink) {
	if (sink.media[@"photoFileId"])
		return;
	NSDictionary *photo = [block[@"photo"] isKindOfClass:NSDictionary.class] ? block[@"photo"] : nil;
	NSDictionary *size = [photo[@"sizes"] isKindOfClass:NSArray.class] ? [photo[@"sizes"] lastObject] : nil;
	id fileId = size[@"photo"][@"id"];
	int width = [size[@"width"] intValue], height = [size[@"height"] intValue];
	for (NSString *key in @[@"video", @"animation"]) {
		NSDictionary *media = [block[key] isKindOfClass:NSDictionary.class] ? block[key] : nil;
		if (fileId || !media)
			continue;
		fileId = media[@"thumbnail"][@"file"][@"id"];
		width = [media[@"width"] intValue];
		height = [media[@"height"] intValue];
	}
	if ([fileId isKindOfClass:NSNumber.class]) {
		sink.media[@"photoFileId"] = fileId;
		sink.media[@"mediaWidth"] = @(width);
		sink.media[@"mediaHeight"] = @(height);
	}
}

static void TGRichCaption(NSDictionary *block, TGRichSink sink) {
	NSDictionary *caption = [block[@"caption"] isKindOfClass:NSDictionary.class] ? block[@"caption"] : nil;
	TGRichLine(sink.out, sink.entities, sink.buttons, caption[@"text"], nil, nil);
}

static void TGRichBlock(NSDictionary *block, TGRichSink sink) {
	NSString *type = block[@"@type"] ?: @"";
	NSMutableString *out = sink.out;
	NSMutableArray *entities = sink.entities, *buttons = sink.buttons;
	NSDictionary *heads = @{@"pageBlockTitle" : @"title", @"pageBlockSubtitle" : @"subtitle",
							@"pageBlockHeader" : @"header", @"pageBlockSubheader" : @"subheader",
							@"pageBlockKicker" : @"kicker", @"pageBlockSectionHeading" : @"text"};
	if (heads[type]) {
		TGRichLine(out, entities, buttons, block[heads[type]], nil, @"textEntityTypeBold");
	} else if ([type isEqualToString:@"pageBlockParagraph"] || [type isEqualToString:@"pageBlockThinking"] ||
			   (!type.length && block[@"text"])) {
		TGRichLine(out, entities, buttons, block[@"text"], nil, nil);
	} else if ([type isEqualToString:@"pageBlockFooter"]) {
		TGRichLine(out, entities, buttons, block[@"footer"], nil, nil);
	} else if ([type isEqualToString:@"pageBlockAuthorDate"]) {
		TGRichLine(out, entities, buttons, block[@"author"], nil, @"textEntityTypeItalic");
	} else if ([type isEqualToString:@"pageBlockPreformatted"]) {
		TGRichLine(out, entities, buttons, block[@"text"], nil, @"textEntityTypePre");
	} else if ([type isEqualToString:@"pageBlockMathematicalExpression"]) {
		TGRichLine(out, entities, buttons, block[@"expression"], nil, @"textEntityTypeCode");
	} else if ([type isEqualToString:@"pageBlockDivider"]) {
		TGRichLine(out, entities, buttons, @"———", nil, nil);
	} else if ([type isEqualToString:@"pageBlockList"]) {
		for (NSDictionary *item in block[@"items"]) {
			if (![item isKindOfClass:NSDictionary.class])
				continue;
			NSString *marker = [item[@"has_checkbox"] boolValue]
					? ([item[@"is_checked"] boolValue] ? @"☑ " : @"☐ ")
					: ([item[@"label"] length] ? [item[@"label"] stringByAppendingString:@" "] : @"• ");
			NSMutableString *sub = [NSMutableString string];
			NSMutableArray *subEntities = [NSMutableArray array];
			TGRichBlocks(item[@"blocks"], (TGRichSink){sub, subEntities, buttons, sink.media});
			if (out.length)
				[out appendString:@"\n"];
			[out appendString:marker];
			NSUInteger base = out.length;
			[out appendString:sub];
			for (NSDictionary *e in subEntities) {
				NSMutableDictionary *moved = [e mutableCopy];
				moved[@"offset"] = @([e[@"offset"] unsignedIntegerValue] + base);
				[entities addObject:moved];
			}
		}
	} else if ([type isEqualToString:@"pageBlockBlockQuote"] ||
			   [type isEqualToString:@"pageBlockExpandableBlockQuote"]) {
		NSUInteger start = out.length + (out.length ? 1 : 0);
		TGRichBlocks(block[@"blocks"], sink);
		TGRichLine(out, entities, buttons, block[@"credit"], @"— ", nil);
		if (out.length > start)
			TGRichEntity(entities, start, out.length - start, @{@"@type" : [type hasPrefix:@"pageBlockExpandable"]
					? @"textEntityTypeExpandableBlockQuote" : @"textEntityTypeBlockQuote"});
	} else if ([type isEqualToString:@"pageBlockPullQuote"]) {
		NSUInteger start = out.length + (out.length ? 1 : 0);
		TGRichLine(out, entities, buttons, block[@"text"], nil, @"textEntityTypeItalic");
		TGRichLine(out, entities, buttons, block[@"credit"], @"— ", nil);
		TGRichEntity(entities, start, out.length - start, @{@"@type" : @"textEntityTypeBlockQuote"});
	} else if ([type isEqualToString:@"pageBlockTable"]) {
		TGRichLine(out, entities, buttons, block[@"caption"], nil, @"textEntityTypeBold");
		for (NSArray *row in block[@"cells"]) {
			if (![row isKindOfClass:NSArray.class] || !row.count)
				continue;
			if (out.length)
				[out appendString:@"\n"];
			NSUInteger start = out.length;
			BOOL header = NO;
			for (NSUInteger c = 0; c < row.count; c++) {
				NSDictionary *cell = [row[c] isKindOfClass:NSDictionary.class] ? row[c] : @{};
				if (c)
					[out appendString:@" | "];
				header |= [cell[@"is_header"] boolValue];
				TGRichAppend(cell[@"text"], out, entities, buttons);
			}
			if (header)
				TGRichEntity(entities, start, out.length - start, @{@"@type" : @"textEntityTypeBold"});
		}
	} else if ([type isEqualToString:@"pageBlockPhoto"] || [type isEqualToString:@"pageBlockVideo"] ||
			   [type isEqualToString:@"pageBlockAnimation"]) {
		TGRichMedia(block, sink);
		TGRichCaption(block, sink);
	} else if ([type isEqualToString:@"pageBlockDocument"] || [type isEqualToString:@"pageBlockAudio"] ||
			   [type isEqualToString:@"pageBlockVoiceNote"]) {
		// The reader draws the file with its download; the preview names it.
		NSDictionary *file = block[@"document"] ?: block[@"audio"] ?: block[@"voice_note"];
		NSString *name = [file isKindOfClass:NSDictionary.class] && [file[@"file_name"] length]
				? file[@"file_name"] : ([type isEqualToString:@"pageBlockDocument"] ? @"File" : @"Audio");
		TGRichLine(out, entities, buttons, name, nil, @"textEntityTypeUnderline");
		TGRichCaption(block, sink);
	} else if ([type isEqualToString:@"pageBlockButtonRow"]) {
		NSMutableArray *row = [NSMutableArray array];
		for (NSDictionary *button in block[@"buttons"])
			if ([button isKindOfClass:NSDictionary.class])
				[row addObject:TGFlattenRichButton(button)];
		if (row.count)
			[buttons addObject:row];
	} else if ([type isEqualToString:@"pageBlockRelatedArticles"]) {
		TGRichLine(out, entities, buttons, block[@"header"], nil, @"textEntityTypeBold");
		for (NSDictionary *article in block[@"articles"])
			if ([article isKindOfClass:NSDictionary.class] && [article[@"url"] length])
				[buttons addObject:@[@{@"text" : [article[@"title"] length] ? article[@"title"] : article[@"url"],
									   @"kind" : @"url", @"url" : article[@"url"]}]];
	} else if ([type isEqualToString:@"pageBlockDetails"]) {
		TGRichLine(out, entities, buttons, block[@"header"], nil, @"textEntityTypeBold");
		TGRichBlocks(block[@"blocks"], sink);
	} else if ([type isEqualToString:@"pageBlockCover"]) {
		if ([block[@"cover"] isKindOfClass:NSDictionary.class])
			TGRichBlock(block[@"cover"], sink);
	} else if ([type isEqualToString:@"pageBlockCollage"] || [type isEqualToString:@"pageBlockSlideshow"]) {
		TGRichBlocks(block[@"blocks"], sink);
		TGRichCaption(block, sink);
	} else if ([block[@"blocks"] isKindOfClass:NSArray.class]) {
		TGRichBlocks(block[@"blocks"], sink);
	}
}

static void TGRichBlocks(NSArray *blocks, TGRichSink sink) {
	if (![blocks isKindOfClass:NSArray.class])
		return;
	for (NSDictionary *block in blocks)
		if ([block isKindOfClass:NSDictionary.class])
			TGRichBlock(block, sink);
}

NSDictionary *TGRichMessageFlatten(NSDictionary *content) {
	if (![content isKindOfClass:NSDictionary.class])
		return @{@"text" : @"", @"entities" : @[]};
	// TDLib: messageRichMessage{message: richMessage{blocks, is_rtl, is_full}}.
	NSDictionary *message = [content[@"message"] isKindOfClass:NSDictionary.class] ? content[@"message"] : content;
	NSArray *blocks = [message[@"blocks"] isKindOfClass:NSArray.class] ? message[@"blocks"] : nil;
	NSMutableString *out = [NSMutableString string];
	NSMutableArray *entities = [NSMutableArray array], *buttons = [NSMutableArray array];
	NSMutableDictionary *media = [NSMutableDictionary dictionary];
	if (blocks.count)
		TGRichBlocks(blocks, (TGRichSink){out, entities, buttons, media});
	else if (content[@"text"])
		TGRichAppend(content[@"text"], out, entities, buttons);
	NSMutableDictionary *result = [@{@"text" : out, @"entities" : entities} mutableCopy];
	[result addEntriesFromDictionary:media];
	if (buttons.count)
		result[@"inlineRows"] = buttons;
	if (blocks.count) {
		result[@"blocks"] = blocks;
		result[@"isFull"] = @(message[@"is_full"] ? [message[@"is_full"] boolValue] : YES);
	}
	return result;
}

NSString *TGRichMessageText(NSDictionary *content) {
	return TGRichMessageFlatten(content)[@"text"] ?: @"";
}

NSDictionary *TGSummarizedRow(NSDictionary *row, NSString *summary) {
	if (!summary.length)
		return row;
	// Official's summary block: "AI Summary" over "Tap to see original text",
	// then the summary where the text was.
	NSString *title = TGLocalized(@"AI Summary"), *hint = TGLocalized(@"Tap to see original text");
	NSMutableDictionary *copy = [row mutableCopy];
	copy[@"text"] = [NSString stringWithFormat:@"%@\n%@\n%@", title, hint, summary];
	copy[@"entities"] = @[@{@"offset" : @0, @"length" : @(title.length), @"type" : @{@"@type" : @"textEntityTypeBold"}},
						  @{@"offset" : @(title.length + 1), @"length" : @(hint.length),
							@"type" : @{@"@type" : @"textEntityTypeItalic"}}];
	copy[@"isSummary"] = @YES;
	return copy;
}

NSDictionary *TGRichShownRow(NSDictionary *row, NSDictionary *fullMessage) {
	if (![row[@"kind"] isEqualToString:@"messageRichMessage"])
		return row;
	NSMutableDictionary *copy = [row mutableCopy];
	if ([fullMessage isKindOfClass:NSDictionary.class]){
		// Official expands the bubble in place with the page
		// getFullRichMessage returns (ChatMessageRichDataBubbleContentNode).
		NSDictionary *flat = TGRichMessageFlatten(@{@"message" : fullMessage});
		if ([flat[@"text"] length]){
			copy[@"text"] = flat[@"text"];
			copy[@"entities"] = flat[@"entities"] ?: @[];
		}
		if ([flat[@"inlineRows"] count] && ![row[@"inlineRows"] count])
			copy[@"inlineRows"] = flat[@"inlineRows"];
		copy[@"richBlocks"] = flat[@"blocks"] ?: @[];
		copy[@"richFull"] = @YES;
		return copy;
	}
	if ([row[@"richFull"] boolValue])
		return row;
	// A part of the page: official ends it with "Show more".
	NSString *text = [row[@"text"] isKindOfClass:NSString.class] ? row[@"text"] : @"";
	NSString *more = TGLocalized(@"Show more");
	NSMutableArray *entities = [[row[@"entities"] isKindOfClass:NSArray.class] ? row[@"entities"] : @[] mutableCopy];
	[entities addObject:@{@"offset" : @(text.length + 1), @"length" : @(more.length),
						  @"type" : @{@"@type" : @"textEntityTypeBold"}}];
	copy[@"text"] = [NSString stringWithFormat:@"%@\n%@", text, more];
	copy[@"entities"] = entities;
	copy[@"richShowMore"] = @YES;
	return copy;
}
