#import "TGRichComposer.h"

static NSDictionary *TGRichPlain(NSString *s) {
	return @{@"@type" : @"richTextPlain", @"text" : s ?: @""};
}

NSDictionary *TGRichTextFromMarkup(NSString *line) {
	static NSArray *order;
	static NSDictionary *types;
	if (!order){
		order = @[@"**", @"__", @"~~", @"||", @"`"];
		types = @{@"**" : @"richTextBold", @"__" : @"richTextItalic", @"~~" : @"richTextStrikethrough",
				  @"||" : @"richTextSpoiler", @"`" : @"richTextFixed"};
	}
	line = line ?: @"";
	NSMutableArray *parts = [NSMutableArray array];
	NSMutableString *plain = [NSMutableString string];
	NSUInteger i = 0, n = line.length;
	void (^flush)(void) = ^{
		if (plain.length){
			[parts addObject:TGRichPlain([plain copy])];
			[plain setString:@""];
		}
	};
	while (i < n){
		unichar c = [line characterAtIndex:i];
		if (c == '$' || c == '['){
			// $formula$ and [text](url), the editor's inline formula and Link.
			NSRange end = c == '$'
				? [line rangeOfString:@"$" options:0 range:NSMakeRange(i + 1, n - i - 1)]
				: [line rangeOfString:@"](" options:0 range:NSMakeRange(i + 1, n - i - 1)];
			NSRange close = end.location == NSNotFound || c == '$' ? end
				: [line rangeOfString:@")" options:0 range:NSMakeRange(NSMaxRange(end), n - NSMaxRange(end))];
			if (end.location != NSNotFound && close.location != NSNotFound && end.location > i + 1){
				flush();
				NSString *inner = [line substringWithRange:NSMakeRange(i + 1, end.location - i - 1)];
				if (c == '$'){
					[parts addObject:@{@"@type" : @"richTextMathematicalExpression", @"expression" : inner}];
					i = NSMaxRange(end);
				} else {
					NSString *url = [line substringWithRange:NSMakeRange(NSMaxRange(end), close.location - NSMaxRange(end))];
					[parts addObject:@{@"@type" : @"richTextUrl", @"text" : TGRichPlain(inner), @"url" : url, @"is_cached" : @NO}];
					i = NSMaxRange(close);
				}
				continue;
			}
		}
		BOOL styled = NO;
		for (NSString *marker in order){
			NSUInteger open = i + marker.length;
			if (open > n || ![[line substringWithRange:NSMakeRange(i, marker.length)] isEqualToString:marker])
				continue;
			NSRange close = [line rangeOfString:marker options:0 range:NSMakeRange(open, n - open)];
			if (close.location == NSNotFound || close.location == open)
				break;   // an unpaired marker is just text
			flush();
			// ponytail: one level; nested markers stay as typed inside.
			[parts addObject:@{@"@type" : types[marker],
							   @"text" : TGRichPlain([line substringWithRange:NSMakeRange(open, close.location - open)])}];
			i = NSMaxRange(close);
			styled = YES;
			break;
		}
		if (styled)
			continue;
		[plain appendString:[line substringWithRange:NSMakeRange(i, 1)]];
		i++;
	}
	if (plain.length)
		[parts addObject:TGRichPlain(plain)];
	if (parts.count == 1)
		return parts[0];
	return parts.count ? @{@"@type" : @"richTexts", @"texts" : parts} : TGRichPlain(@"");
}

static NSDictionary *TGRichParagraph(NSString *line) {
	return @{@"@type" : @"inputPageBlockParagraph", @"text" : TGRichTextFromMarkup(line)};
}

NSDictionary *TGInputRichMessageFromBlocks(NSArray *blocks) {
	NSMutableArray *out = [NSMutableArray array];
	NSCharacterSet *blank = [NSCharacterSet whitespaceAndNewlineCharacterSet];
	for (NSDictionary *block in blocks){
		NSString *kind = block[@"kind"];
		NSString *text = [block[@"text"] isKindOfClass:NSString.class]
				? [block[@"text"] stringByTrimmingCharactersInSet:blank] : @"";
		if ([kind isEqualToString:@"divider"]){
			[out addObject:@{@"@type" : @"inputPageBlockDivider"}];
			continue;
		}
		if ([kind isEqualToString:@"photo"] || [kind isEqualToString:@"video"]){
			NSString *path = [block[@"path"] isKindOfClass:NSString.class] ? block[@"path"] : nil;
			if (!path.length)
				continue;
			NSDictionary *file = @{@"@type" : @"inputFileLocal", @"path" : path};
			NSDictionary *caption = @{@"@type" : @"pageBlockCaption", @"text" : TGRichTextFromMarkup(text),
									  @"credit" : TGRichPlain(@"")};
			NSNumber *w = @([block[@"width"] intValue]), *h = @([block[@"height"] intValue]);
			[out addObject:[kind isEqualToString:@"photo"]
				? @{@"@type" : @"inputPageBlockPhoto", @"caption" : caption, @"has_spoiler" : @NO,
					@"photo" : @{@"@type" : @"inputPhoto", @"photo" : file, @"thumbnail" : [NSNull null],
								 @"video" : [NSNull null], @"added_sticker_file_ids" : @[], @"width" : w, @"height" : h}}
				: @{@"@type" : @"inputPageBlockVideo", @"caption" : caption, @"has_spoiler" : @NO,
					@"video" : @{@"@type" : @"inputVideo", @"video" : file, @"thumbnail" : [NSNull null],
								 @"cover" : [NSNull null], @"start_timestamp" : @0, @"added_sticker_file_ids" : @[],
								 @"duration" : @([block[@"duration"] intValue]), @"width" : w, @"height" : h,
								 @"supports_streaming" : @YES}}];
			continue;
		}
		if (!text.length)
			continue;
		NSMutableArray *lines = [NSMutableArray array];
		for (NSString *line in [text componentsSeparatedByString:@"\n"])
			if ([line stringByTrimmingCharactersInSet:blank].length)
				[lines addObject:line];
		if ([kind isEqualToString:@"heading"]){
			[out addObject:@{@"@type" : @"inputPageBlockSectionHeading",
							 @"text" : TGRichTextFromMarkup(text), @"size" : @([block[@"size"] intValue] ?: 1)}];
		} else if ([kind isEqualToString:@"quote"]){
			NSMutableArray *inner = [NSMutableArray array];
			for (NSString *line in lines)
				[inner addObject:TGRichParagraph(line)];
			[out addObject:@{@"@type" : @"inputPageBlockBlockQuote", @"blocks" : inner, @"credit" : TGRichPlain(@"")}];
		} else if ([kind isEqualToString:@"pullquote"]){
			[out addObject:@{@"@type" : @"inputPageBlockPullQuote",
							 @"text" : TGRichTextFromMarkup(text), @"credit" : TGRichPlain(@"")}];
		} else if ([kind isEqualToString:@"formula"]){
			[out addObject:@{@"@type" : @"inputPageBlockMathematicalExpression", @"expression" : text}];
		} else if ([kind isEqualToString:@"table"]){
			NSMutableArray *rows = [NSMutableArray array];
			for (NSString *line in lines){
				NSMutableArray *cells = [NSMutableArray array];
				for (NSString *cell in [line componentsSeparatedByString:@"|"])
					[cells addObject:@{@"@type" : @"pageBlockTableCell",
						@"text" : TGRichTextFromMarkup([cell stringByTrimmingCharactersInSet:blank]),
						@"is_header" : @(rows.count == 0), @"colspan" : @1, @"rowspan" : @1,
						@"align" : @{@"@type" : @"pageBlockHorizontalAlignmentLeft"},
						@"valign" : @{@"@type" : @"pageBlockVerticalAlignmentTop"}}];
				[rows addObject:cells];
			}
			[out addObject:@{@"@type" : @"inputPageBlockTable", @"caption" : TGRichPlain(@""), @"cells" : rows,
							 @"is_bordered" : @YES, @"is_striped" : @NO, @"is_compact" : @NO}];
		} else if ([kind isEqualToString:@"code"]){
			[out addObject:@{@"@type" : @"inputPageBlockPreformatted", @"text" : TGRichPlain(text), @"language" : @""}];
		} else if ([kind isEqualToString:@"bullet"] || [kind isEqualToString:@"numbered"] ||
				   [kind isEqualToString:@"checklist"]){
			BOOL numbered = [kind isEqualToString:@"numbered"], checks = [kind isEqualToString:@"checklist"];
			NSMutableArray *items = [NSMutableArray array];
			for (NSString *line in lines)
				[items addObject:@{@"@type" : @"inputPageBlockListItem", @"blocks" : @[TGRichParagraph(line)],
								   @"has_checkbox" : @(checks), @"is_checked" : @NO,
								   @"value" : @(numbered ? (int)items.count + 1 : 0),
								   @"type" : numbered ? @"1" : @""}];
			[out addObject:@{@"@type" : @"inputPageBlockList", @"items" : items}];
		} else {
			// A line break Telegram draws is a paragraph break here.
			for (NSString *line in lines)
				[out addObject:TGRichParagraph(line)];
		}
	}
	return @{@"@type" : @"inputRichMessage",
			 @"source" : @{@"@type" : @"richMessageSourceBlocks", @"blocks" : out},
			 @"is_rtl" : @NO, @"detect_automatic_blocks" : @NO};
}

NSArray *TGRichBlocksFromParagraphs(NSArray *paragraphs) {
	static NSSet *joined;
	if (!joined)
		joined = [NSSet setWithArray:@[@"bullet", @"numbered", @"checklist", @"code", @"quote", @"table"]];
	NSMutableArray *blocks = [NSMutableArray array];
	for (NSDictionary *paragraph in paragraphs){
		NSString *kind = paragraph[@"kind"] ?: @"text";
		NSMutableDictionary *last = blocks.lastObject;
		if ([joined containsObject:kind] && [last[@"kind"] isEqualToString:kind]){
			last[@"text"] = [NSString stringWithFormat:@"%@\n%@", last[@"text"], paragraph[@"text"] ?: @""];
			continue;
		}
		NSMutableDictionary *block = [paragraph mutableCopy];
		block[@"kind"] = kind;
		block[@"text"] = paragraph[@"text"] ?: @"";
		[blocks addObject:block];
	}
	return blocks;
}
