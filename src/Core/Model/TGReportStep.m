#import "TGReportStep.h"

NSDictionary *TGReportStep(NSDictionary *result) {
	NSString *type = [result[@"@type"] isKindOfClass:NSString.class] ? result[@"@type"] : @"";
	if ([type hasSuffix:@"ResultOk"])
		return @{@"state" : @"ok"};
	if ([type hasSuffix:@"ResultOptionRequired"]){
		NSMutableArray *options = [NSMutableArray array];
		NSArray *raw = [result[@"options"] isKindOfClass:NSArray.class] ? result[@"options"] : @[];
		for (NSDictionary *option in raw)
			if ([option isKindOfClass:NSDictionary.class] && [option[@"text"] length])
				// bytes travel as base64: the id goes back as it arrived.
				[options addObject:@{@"id" : option[@"id"] ?: @"", @"text" : option[@"text"]}];
		return @{@"state" : @"options", @"title" : result[@"title"] ?: @"", @"options" : options};
	}
	if ([type hasSuffix:@"ResultTextRequired"])
		return @{@"state" : @"text", @"optionId" : result[@"option_id"] ?: @"",
				 @"optional" : @([result[@"is_optional"] boolValue])};
	if ([type hasSuffix:@"ResultMessagesRequired"])
		return @{@"state" : @"messages"};
	return nil;
}
