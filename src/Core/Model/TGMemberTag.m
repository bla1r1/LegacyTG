#import "TGMemberTag.h"

NSString *TGMemberTagText(NSString *role, id tag, NSString *ownerWord, NSString *adminWord) {
	NSString *text = [tag isKindOfClass:NSString.class]
			? [tag stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";
	if (text.length)
		return text;
	if ([role isEqualToString:@"owner"])
		return ownerWord;
	return [role isEqualToString:@"admin"] ? adminWord : nil;
}

NSDictionary *TGMessageSenderRank(NSDictionary *message, NSDictionary *ranks) {
	NSDictionary *rank = ranks[@([message[@"senderId"] longLongValue])];
	if (rank)
		return rank;
	NSString *tag = TGMemberTagText(nil, message[@"senderTag"], nil, nil);
	return tag ? @{@"role" : @"member", @"tag" : tag} : nil;
}
