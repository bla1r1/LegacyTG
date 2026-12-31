//
// TGJSONCache.m - see TGJSONCache.h.
//
#import "TGJSONCache.h"
#import "TGBase64.h"
#import "TGJson.h"

static id TGJSONSafe(id value) {
	if ([value isKindOfClass:NSData.class])
		return @{ @"$data" : TGBase64Encode(value) ?: @"" };
	if ([value isKindOfClass:NSDictionary.class]) {
		NSMutableDictionary *out = [NSMutableDictionary dictionaryWithCapacity:[value count]];
		[(NSDictionary *)value enumerateKeysAndObjectsUsingBlock:^(id key, id obj, BOOL *stop) {
			out[key] = TGJSONSafe(obj);
		}];
		return out;
	}
	if ([value isKindOfClass:NSArray.class]) {
		NSMutableArray *out = [NSMutableArray arrayWithCapacity:[value count]];
		for (id obj in (NSArray *)value)
			[out addObject:TGJSONSafe(obj)];
		return out;
	}
	return value;
}

NSData *TGJSONCacheEncode(id object) {
	id json = object ? TGJSONSafe(object) : nil;
	return json && [NSJSONSerialization isValidJSONObject:json]
			? [NSJSONSerialization dataWithJSONObject:json options:0 error:NULL] : nil;
}

BOOL TGJSONCacheWrite(id object, NSString *path) {
	NSData *data = path.length ? TGJSONCacheEncode(object) : nil;
	if (!data)
		return NO;
	[[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
			withIntermediateDirectories:YES attributes:nil error:NULL];
	return [data writeToFile:path atomically:YES];
}

id TGJSONCacheRead(NSString *path) {
	return TGJsonParseRecord(path.length ? [NSData dataWithContentsOfFile:path] : nil);
}
