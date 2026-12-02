//
// TGMessageEntityTools.m - local text quote search and Markdown v1 entity parsing.
//
#import "TGMessageEntityTools.h"

static BOOL TGIsSurrogateHigh(unichar c) {
	return c >= 0xD800 && c <= 0xDBFF;
}

static BOOL TGIsSurrogateLow(unichar c) {
	return c >= 0xDC00 && c <= 0xDFFF;
}

static BOOL TGQuoteMatchesAt(NSString *text, NSString *quote,
							 NSUInteger pos, NSUInteger qlen, NSUInteger totalLen) {
	if (pos + qlen > totalLen)
		return NO;
	if (TGIsSurrogateLow([text characterAtIndex:pos]))
		return NO;
	if (pos + qlen < totalLen &&
		TGIsSurrogateLow([text characterAtIndex:pos + qlen]) &&
		TGIsSurrogateHigh([text characterAtIndex:pos + qlen - 1]))
		return NO;
	return [text compare:quote options:NSLiteralSearch
				   range:NSMakeRange(pos, qlen)] == NSOrderedSame;
}

NSInteger TGSearchQuotePosition(NSString *quote, NSString *text, NSInteger position) {
	if (![quote isKindOfClass:[NSString class]] || ![text isKindOfClass:[NSString class]])
		return -1;
	NSUInteger length = text.length;
	NSUInteger qlen = quote.length;
	if (qlen == 0 || qlen > length)
		return -1;

	NSInteger pos = position;
	if (pos < 0)
		pos = 0;
	if (pos >= (NSInteger)length)
		pos = (NSInteger)length - 1;

	NSInteger maxStart = (NSInteger)(length - qlen);
	for (NSInteger i = 0; pos - i >= 0 || pos + i + 1 <= maxStart; i++) {
		NSInteger left = pos - i;
		if (left >= 0 && left <= maxStart &&
			TGQuoteMatchesAt(text, quote, (NSUInteger)left, qlen, length))
			return left;
		NSInteger right = pos + i + 1;
		if (right >= 0 && right <= maxStart &&
			TGQuoteMatchesAt(text, quote, (NSUInteger)right, qlen, length))
			return right;
	}
	return -1;
}

static BOOL TGIsMarkdownSpace(unichar c) {
	return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\v' || c == '\f';
}

static BOOL TGIsMarkdownEscapable(unichar c) {
	return c == '_' || c == '*' || c == '`' || c == '[';
}

static int64_t TGMarkdownLinkUserId(NSString *url) {
	if (!url.length)
		return 0;
	NSString *lower = url.lowercaseString;
	if (![lower hasPrefix:@"tg:"])
		return 0;
	NSString *rest = [lower substringFromIndex:3];
	if ([rest hasPrefix:@"//"])
		rest = [rest substringFromIndex:2];
	if (![rest hasPrefix:@"user"])
		return 0;
	rest = [rest substringFromIndex:4];
	if ([rest hasPrefix:@"/"])
		rest = [rest substringFromIndex:1];
	if (![rest hasPrefix:@"?"])
		return 0;
	rest = [rest substringFromIndex:1];
	NSRange hash = [rest rangeOfString:@"#"];
	if (hash.location != NSNotFound)
		rest = [rest substringToIndex:hash.location];
	for (NSString *param in [rest componentsSeparatedByString:@"&"]) {
		NSRange eq = [param rangeOfString:@"="];
		if (eq.location == NSNotFound)
			continue;
		if ([[param substringToIndex:eq.location] isEqualToString:@"id"]) {
			NSString *val = [param substringFromIndex:eq.location + 1];
			if (!val.length)
				return 0;
			NSScanner *scanner = [NSScanner scannerWithString:val];
			long long uid = 0;
			if ([scanner scanLongLong:&uid] && scanner.atEnd && uid > 0)
				return (int64_t)uid;
		}
	}
	return 0;
}

static NSString *TGCheckedMarkdownURL(NSString *raw) {
	NSString *trimmed = [raw stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (!trimmed.length)
		return nil;
	for (NSUInteger i = 0; i < trimmed.length; i++) {
		unichar c = [trimmed characterAtIndex:i];
		if (c <= 0x20)
			return nil;
	}
	NSString *lower = trimmed.lowercaseString;
	if ([lower hasPrefix:@"tg://"] || [lower hasPrefix:@"tg:"]) {
		NSString *rest = [lower hasPrefix:@"tg://"]
				? [trimmed substringFromIndex:5]
				: [trimmed substringFromIndex:3];
		return rest.length ? ([@"tg://" stringByAppendingString:rest]) : nil;
	}
	if ([lower hasPrefix:@"http://"] || [lower hasPrefix:@"https://"]) {
		NSURL *parsed = [NSURL URLWithString:trimmed];
		if (!parsed || !parsed.host.length)
			return nil;
		if ([parsed.host rangeOfString:@"."].location == NSNotFound &&
			[parsed.host rangeOfString:@":"].location == NSNotFound)
			return nil;
		return parsed.absoluteString;
	}
	// Bare domain such as "telegram.org" or "t.me/durov": TDLib checks for a dot.
	NSRange slash = [trimmed rangeOfCharacterFromSet:
			[NSCharacterSet characterSetWithCharactersInString:@"/?#"]];
	NSString *host = slash.location == NSNotFound
			? trimmed : [trimmed substringToIndex:slash.location];
	if ([host rangeOfString:@"."].location == NSNotFound)
		return nil;
	NSString *withScheme = [@"http://" stringByAppendingString:trimmed];
	NSURL *parsed = [NSURL URLWithString:withScheme];
	return (parsed && parsed.host.length) ? parsed.absoluteString : nil;
}

static NSDictionary *TGMakeEntity(NSUInteger offset, NSUInteger length, NSDictionary *type) {
	return @{
		@"@type"  : @"textEntity",
		@"offset" : @(offset),
		@"length" : @(length),
		@"type"   : type,
	};
}

NSDictionary *TGParseMarkdownV1(NSString *text) {
	NSString *safe = [text isKindOfClass:[NSString class]] ? text : @"";
	NSDictionary *plain = @{
		@"@type"    : @"formattedText",
		@"text"     : safe,
		@"entities" : @[],
	};
	if (!safe.length)
		return plain;

	NSCharacterSet *markers = [NSCharacterSet characterSetWithCharactersInString:@"\\_*`["];
	if ([safe rangeOfCharacterFromSet:markers].location == NSNotFound)
		return plain;

	NSUInteger size = safe.length;
	NSMutableString *out = [NSMutableString stringWithCapacity:size];
	NSMutableArray *entities = [NSMutableArray array];

	for (NSUInteger i = 0; i < size; i++) {
		unichar c = [safe characterAtIndex:i];
		if (c == '\\' && i + 1 < size && TGIsMarkdownEscapable([safe characterAtIndex:i + 1])) {
			i++;
			unichar escaped = [safe characterAtIndex:i];
			[out appendFormat:@"%C", escaped];
			continue;
		}
		if (!TGIsMarkdownEscapable(c)) {
			[out appendFormat:@"%C", c];
			continue;
		}

		NSUInteger beginPos = i;
		unichar endChar = (c == '[') ? ']' : c;
		BOOL isPre = NO;
		i++;

		NSString *language = nil;
		if (c == '`' && i + 1 < size &&
			[safe characterAtIndex:i] == '`' &&
			[safe characterAtIndex:i + 1] == '`') {
			i += 2;
			isPre = YES;
			NSUInteger langStart = i;
			NSUInteger langEnd = i;
			while (langEnd < size &&
				   !TGIsMarkdownSpace([safe characterAtIndex:langEnd]) &&
				   [safe characterAtIndex:langEnd] != '`') {
				langEnd++;
			}
			if (langStart != langEnd && langEnd < size && [safe characterAtIndex:langEnd] != '`') {
				language = [safe substringWithRange:NSMakeRange(langStart, langEnd - langStart)];
				i = langEnd;
			}
			if (i < size) {
				unichar nl = [safe characterAtIndex:i];
				if (nl == '\n' || nl == '\r') {
					if (i + 1 < size &&
						([safe characterAtIndex:i + 1] == '\n' || [safe characterAtIndex:i + 1] == '\r') &&
						[safe characterAtIndex:i + 1] != nl) {
						i += 2;
					} else {
						i++;
					}
				}
			}
		}

		NSUInteger entityOffset = out.length;
		while (i < size) {
			unichar cur = [safe characterAtIndex:i];
			if (cur == endChar) {
				if (!isPre)
					break;
				if (i + 2 < size &&
					[safe characterAtIndex:i + 1] == '`' &&
					[safe characterAtIndex:i + 2] == '`')
					break;
			}
			[out appendFormat:@"%C", cur];
			i++;
		}
		if (i >= size)
			return plain;

		NSUInteger entityLen = out.length - entityOffset;
		if (c == '[') {
			NSString *url = nil;
			if (i + 1 >= size || [safe characterAtIndex:i + 1] != '(') {
				url = [safe substringWithRange:NSMakeRange(beginPos + 1, i - beginPos - 1)];
			} else {
				i += 2;
				NSUInteger urlStart = i;
				while (i < size && [safe characterAtIndex:i] != ')')
					i++;
				url = [safe substringWithRange:NSMakeRange(urlStart, i - urlStart)];
			}
			if (entityLen > 0) {
				int64_t userId = TGMarkdownLinkUserId(url);
				if (userId > 0) {
					[entities addObject:TGMakeEntity(entityOffset, entityLen, @{
						@"@type"   : @"textEntityTypeMentionName",
						@"user_id" : @(userId),
					})];
				} else {
					NSString *checked = TGCheckedMarkdownURL(url);
					if (checked.length) {
						[entities addObject:TGMakeEntity(entityOffset, entityLen, @{
							@"@type" : @"textEntityTypeTextUrl",
							@"url"   : checked,
						})];
					}
				}
			}
		} else if (entityLen > 0) {
			if (c == '_') {
				[entities addObject:TGMakeEntity(entityOffset, entityLen, @{@"@type" : @"textEntityTypeItalic"})];
			} else if (c == '*') {
				[entities addObject:TGMakeEntity(entityOffset, entityLen, @{@"@type" : @"textEntityTypeBold"})];
			} else if (c == '`') {
				if (isPre) {
					NSDictionary *type = language.length
							? @{@"@type" : @"textEntityTypePreCode", @"language" : language}
							: @{@"@type" : @"textEntityTypePre"};
					[entities addObject:TGMakeEntity(entityOffset, entityLen, type)];
				} else {
					[entities addObject:TGMakeEntity(entityOffset, entityLen, @{@"@type" : @"textEntityTypeCode"})];
				}
			}
		}

		if (isPre)
			i += 2;
	}

	return @{
		@"@type"    : @"formattedText",
		@"text"     : [out copy],
		@"entities" : [entities copy],
	};
}
