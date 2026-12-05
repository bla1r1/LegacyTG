#import "TGWebAppAccess.h"

NSString *const TGWebAppAccessLocation = @"location";
NSString *const TGWebAppAccessBiometry = @"biometry";

static NSString *TGWebAppAccessKey(NSInteger account, NSString *kind) {
	return [NSString stringWithFormat:@"TGWebAppAccess.%@.%ld", kind, (long)account];
}

NSNumber *TGWebAppAccess(NSInteger account, int64_t botId, NSString *kind) {
	id access = [[NSUserDefaults standardUserDefaults] dictionaryForKey:TGWebAppAccessKey(account, kind)]
			[[NSString stringWithFormat:@"%lld", botId]];
	return [access isKindOfClass:NSNumber.class] ? access : nil;
}

void TGSetWebAppAccess(NSInteger account, int64_t botId, NSString *kind, BOOL allowed) {
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	NSString *key = TGWebAppAccessKey(account, kind);
	NSMutableDictionary *all = [([defaults dictionaryForKey:key] ?: @{}) mutableCopy];
	all[[NSString stringWithFormat:@"%lld", botId]] = @(allowed);
	[defaults setObject:all forKey:key];
}

NSDictionary *TGWebAppAccessState(NSNumber *access, BOOL available) {
	if (!available)
		return @{@"available" : @NO};
	return @{@"available" : @YES, @"access_requested" : @(access != nil),
			@"access_granted" : @([access boolValue])};
}
