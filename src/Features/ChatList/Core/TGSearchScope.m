#import "TGSearchScope.h"
#import "TGLocalization.h"

NSArray *TGSearchScopeTitles(void) {
	return @[@"All", @"Chats", @"Channels", @"Apps", @"Posts", @"Messages",
			 @"Media", @"Links", @"Files", @"Music", @"Voice", @"Downloads"];
}

NSArray *TGSearchScopedChats(NSArray *chats, TGSearchScope scope) {
	if (scope == TGSearchScopeAll || scope == TGSearchScopeChats)
		return chats ?: @[];
	NSMutableArray *out = [NSMutableArray array];
	for (NSDictionary *chat in chats ?: @[]) {
		if (![chat isKindOfClass:NSDictionary.class]) continue;
		if (scope == TGSearchScopeChannels) {
			if ([chat[@"isChannel"] boolValue])
				[out addObject:chat];
		} else if (scope == TGSearchScopeApps) {
			if ([chat[@"isBot"] boolValue])
				[out addObject:chat];
		}
	}
	return out;
}

NSString *TGPublicPostText(NSDictionary *message) {
	NSDictionary *content = [message[@"content"] isKindOfClass:NSDictionary.class]
			? message[@"content"] : nil;
	NSDictionary *text = [content[@"text"] isKindOfClass:NSDictionary.class]
			? content[@"text"] : nil;
	if (![text[@"text"] isKindOfClass:NSString.class])
		text = [content[@"caption"] isKindOfClass:NSDictionary.class]
				? content[@"caption"] : nil;
	if ([text[@"text"] isKindOfClass:NSString.class])
		return [text[@"text"] stringByTrimmingCharactersInSet:
				[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	NSString *kind = [content[@"@type"] isKindOfClass:NSString.class]
			? content[@"@type"] : nil;
	if ([kind hasPrefix:@"message"])
		return [kind substringFromIndex:7];
	return @"";
}

static BOOL TGSearchKindIsMedia(NSString *kind) {
	return [kind isEqualToString:@"messagePhoto"] ||
		   [kind isEqualToString:@"messageVideo"] ||
		   [kind isEqualToString:@"messageAnimation"] ||
		   [kind isEqualToString:@"messageVideoNote"];
}

static BOOL TGSearchKindIsFile(NSString *kind) {
	return [kind isEqualToString:@"messageDocument"];
}

static BOOL TGSearchKindIsMusic(NSString *kind) {
	return [kind isEqualToString:@"messageAudio"];
}

static BOOL TGSearchKindIsVoice(NSString *kind) {
	return [kind isEqualToString:@"messageVoiceNote"];
}

static BOOL TGSearchMessageHasLink(NSDictionary *message) {
	NSString *text = [message[@"text"] isKindOfClass:NSString.class]
			? message[@"text"] : @"";
	if (!text.length)
		return NO;
	NSString *lower = text.lowercaseString;
	return [lower rangeOfString:@"http://"].location != NSNotFound ||
		   [lower rangeOfString:@"https://"].location != NSNotFound ||
		   [lower rangeOfString:@"www."].location != NSNotFound ||
		   [lower rangeOfString:@"t.me/"].location != NSNotFound ||
		   [lower rangeOfString:@"tg://"].location != NSNotFound;
}

BOOL TGSearchMessageMatchesScope(NSDictionary *message, TGSearchScope scope) {
	NSString *kind = [message[@"kind"] isKindOfClass:NSString.class]
			? message[@"kind"] : @"";
	switch (scope){
		case TGSearchScopeMedia: return TGSearchKindIsMedia(kind);
		case TGSearchScopeLinks: return TGSearchMessageHasLink(message);
		case TGSearchScopeFiles: return TGSearchKindIsFile(kind);
		case TGSearchScopeMusic: return TGSearchKindIsMusic(kind);
		case TGSearchScopeVoice: return TGSearchKindIsVoice(kind);
		default: return YES;
	}
}

NSArray *TGSearchScopedMessages(NSArray *messages, TGSearchScope scope) {
	if (scope == TGSearchScopeAll || scope == TGSearchScopeMessages)
		return messages;
	NSMutableArray *out = [NSMutableArray array];
	for (NSDictionary *message in messages)
		if (TGSearchMessageMatchesScope(message, scope))
			[out addObject:message];
	return out;
}

BOOL TGSearchScopeShowsChats(TGSearchScope scope) {
	return scope == TGSearchScopeAll || scope == TGSearchScopeChats ||
		   scope == TGSearchScopeChannels || scope == TGSearchScopeApps;
}

BOOL TGSearchScopeShowsMessages(TGSearchScope scope) {
	return scope == TGSearchScopeAll || scope >= TGSearchScopeMessages;
}

BOOL TGSearchScopeShowsPublic(TGSearchScope scope) {
	return scope == TGSearchScopeAll || scope == TGSearchScopePosts;
}

NSString *TGSearchPublicFooter(TGSearchScope scope, BOOL limitExceeded,
		NSInteger nextFreeIn, NSInteger remainingFree) {
	if (scope != TGSearchScopeAll && scope != TGSearchScopePosts)
		return nil;
	if (limitExceeded){
		if (nextFreeIn <= 0)
			return nil;
		NSInteger minutes = MAX(1, (nextFreeIn + 59) / 60);
		// The pack's own sentence already contains "in"; appending the
		// "in %@ minutes" phrase produced "in in 15 minutes".
		NSString *duration = TGLocalizedFormat(@"%@ minutes", @(minutes));
		return TGLocalizedFormat(@"free search unlocks in %@", duration);
	}
	return remainingFree > 0
			? TGLocalizedFormat(@"%@ free searches remaining today.", @(remainingFree))
			: nil;
}
