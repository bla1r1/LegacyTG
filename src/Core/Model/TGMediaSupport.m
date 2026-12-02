//
// TGMediaSupport.m - the pure file-record helpers shared by the media stores.
//
#import "TGMediaSupport.h"
#import "TGMimeTable.h"

static NSString *TGLastPathComponentAnySlash(NSString *name) {
	if (![name isKindOfClass:NSString.class] || !name.length)
		return @"";
	NSCharacterSet *seps = [NSCharacterSet characterSetWithCharactersInString:@"/\\"];
	NSRange r = [name rangeOfCharacterFromSet:seps options:NSBackwardsSearch];
	if (r.location == NSNotFound)
		return name;
	return [name substringFromIndex:r.location + 1];
}

static NSString *TGCleanFileNamePart(NSString *part, NSUInteger maxLen) {
	if (!part.length)
		return @"";
	NSMutableString *out = [NSMutableString stringWithCapacity:MIN(part.length, maxLen)];
	NSUInteger count = 0;
	for (NSUInteger i = 0; i < part.length && count < maxLen; ) {
		NSRange seq = [part rangeOfComposedCharacterSequenceAtIndex:i];
		NSString *ch = [part substringWithRange:seq];
		i += seq.length;
		if (seq.length == 1) {
			unichar c = [ch characterAtIndex:0];
			if (c < 32)
				continue;
			BOOL forbidden = NO;
			switch (c) {
				case '<': case '>': case ':': case '"':
				case '/': case '\\': case '|': case '?':
				case '*': case '&': case '`': case '\'':
					forbidden = YES;
					break;
				default:
					break;
			}
			if (forbidden)
				ch = @" ";
		}
		if (out.length == 0 && ([ch isEqualToString:@" "] || [ch isEqualToString:@"."]))
			continue;
		[out appendString:ch];
		count++;
	}
	while (out.length > 0) {
		unichar last = [out characterAtIndex:out.length - 1];
		if (last != ' ' && last != '.')
			break;
		[out deleteCharactersInRange:NSMakeRange(out.length - 1, 1)];
	}
	return out;
}

NSString *TGCleanFileName(NSString *name) {
	NSString *leaf = TGLastPathComponentAnySlash(name);
	if (!leaf.length)
		return @"";
	NSRange dot = [leaf rangeOfString:@"." options:NSBackwardsSearch];
	NSString *stem = (dot.location == NSNotFound) ? leaf : [leaf substringToIndex:dot.location];
	NSString *ext = (dot.location == NSNotFound) ? @"" : [leaf substringFromIndex:dot.location + 1];
	NSString *cleanStem = TGCleanFileNamePart(stem, 64);
	NSString *cleanExt = TGCleanFileNamePart(ext, 16);
	if (!cleanExt.length)
		return cleanStem;
	if (!cleanStem.length)
		return cleanExt;
	return [NSString stringWithFormat:@"%@.%@", cleanStem, cleanExt];
}

NSString *TGFileMimeTypeForName(NSString *name) {
	NSString *leaf = TGLastPathComponentAnySlash(name);
	NSRange dot = [leaf rangeOfString:@"." options:NSBackwardsSearch];
	if (dot.location == NSNotFound || dot.location + 1 >= leaf.length)
		return @"";
	NSString *ext = [[leaf substringFromIndex:dot.location + 1] lowercaseString];
	const char *mime = TGMimeTypeForExtension(ext.UTF8String);
	return mime ? [NSString stringWithUTF8String:mime] : @"";
}

NSString *TGFileExtensionForMimeType(NSString *mimeType) {
	if (![mimeType isKindOfClass:NSString.class] || !mimeType.length)
		return @"";
	NSString *lower = [[mimeType componentsSeparatedByString:@";"].firstObject
			stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].lowercaseString;
	const char *ext = TGExtensionForMimeType(lower.UTF8String);
	return ext ? [NSString stringWithUTF8String:ext] : @"";
}

NSDictionary *TGFileNameInfo(NSString *name) {
	NSString *value = [name isKindOfClass:NSString.class] ? name : @"";
	NSString *mime = TGFileMimeTypeForName(value);
	NSString *extension = TGFileExtensionForMimeType(mime);
	NSString *cleanName = TGCleanFileName(value);
	return @{
		@"mime"      : mime ?: @"",
		@"extension" : extension ?: @"",
		@"cleanName" : cleanName ?: @"",
	};
}

NSString *TGFileTextAnswer(NSDictionary *result) {
	if (![result isKindOfClass:NSDictionary.class])
		return @"";
	if ([result[@"@type"] isEqualToString:@"error"])
		return @"";
	return [result[@"text"] isKindOfClass:NSString.class] ? result[@"text"] : @"";
}

NSDictionary *TGFlattenFileRecord(NSDictionary *file) {
	NSDictionary *local = file[@"local"];
	NSDictionary *remote = file[@"remote"];
	if (![local isKindOfClass:NSDictionary.class]) local = @{};
	if (![remote isKindOfClass:NSDictionary.class]) remote = @{};
	return @{
		@"fileId"           : file[@"id"] ?: @(0),
		@"size"             : file[@"size"] ?: @(0),
		@"expectedSize"     : file[@"expected_size"] ?: @(0),
		@"downloadedSize"   : local[@"downloaded_size"] ?: @(0),
		@"localPath"        : local[@"path"] ?: @"",
		@"downloading"      : local[@"is_downloading_active"] ?: @NO,
		@"completed"        : local[@"is_downloading_completed"] ?: @NO,
		@"remoteId"         : remote[@"id"] ?: @"",
		@"remoteUniqueId"   : remote[@"unique_id"] ?: @"",
		@"remoteUploading"  : remote[@"is_uploading_active"] ?: @NO,
		@"remoteUploadedSize" : remote[@"uploaded_size"] ?: @(0),
	};
}
