//
// TGNewsfeed.m - what the News pages read out of TDLib's newsfeed objects.
//
#import "TGNewsfeed.h"
#import "TGErrorText.h"
#import "TGLocalization.h"
#import "TGOptions.h"

// The limits of translateNewsfeedMessages.
static const NSUInteger kTranslateMessages = 20;
static const NSUInteger kTranslateCharacters = 32000;

BOOL TGNewsfeedIsOffered(void) {
	// Until the server has said that Premium is not needed it counts as needed:
	// the options come one by one, and the tab must not blink between them.
	return TGOptionBoolean("is_newsfeed_available", 0) &&
			(!TGOptionBoolean("need_premium_for_newsfeed", 1) || TGOptionBoolean("is_premium", 0));
}

static NSArray *TGNewsfeedArray(id value) {
	return [value isKindOfClass:NSArray.class] ? value : @[];
}

static NSString *TGNewsfeedString(id value) {
	return [value isKindOfClass:NSString.class] ? value : @"";
}

static BOOL TGNewsfeedIs(id object, NSString *type) {
	return [object isKindOfClass:NSDictionary.class] &&
			[object[@"@type"] isEqual:type];
}

NSDictionary *TGNewsfeedSettingsFromTD(NSDictionary *settings) {
	if (!TGNewsfeedIs(settings, @"newsfeedSettings"))
		return nil;
	return @{
		@"excludeArchived" : @([settings[@"exclude_archived_chats"] boolValue]),
		@"folderIds"       : TGNewsfeedArray(settings[@"chat_folder_ids"]),
		@"forYou"          : @([settings[@"is_recommended_newsfeed_selected"] boolValue]),
		@"expanded"        : @([settings[@"use_expanded_view"] boolValue]),
		@"translateTo"     : TGNewsfeedString(settings[@"recommended_newsfeed_translation_language_code"]),
		@"doNotTranslate"  : TGNewsfeedArray(settings[@"recommended_newsfeed_do_not_translate_language_codes"]),
	};
}

NSArray *TGNewsfeedRecommendedMessages(NSDictionary *recommendations) {
	NSMutableArray *posts = [NSMutableArray array];
	if (!TGNewsfeedIs(recommendations, @"newsfeedRecommendations"))
		return posts;
	for (NSDictionary *item in TGNewsfeedArray(recommendations[@"items"])){
		if (TGNewsfeedIs(item, @"newsfeedItemMessage")){
			if ([item[@"message"] isKindOfClass:NSDictionary.class])
				[posts addObject:item[@"message"]];
		} else if (TGNewsfeedIs(item, @"newsfeedItemMessageAlbum")){
			NSArray *album = TGNewsfeedArray(item[@"messages"]);
			NSDictionary *shown = album.firstObject;
			for (NSDictionary *message in album){
				if (TGNewsfeedMessageText(message).length){
					shown = message;
					break;
				}
			}
			if (shown)
				[posts addObject:shown];
		}
	}
	return posts;
}

NSArray *TGNewsfeedHiddenChatIds(NSDictionary *hidden) {
	NSMutableArray *ids = [NSMutableArray array];
	if (!TGNewsfeedIs(hidden, @"newsfeedHiddenChats"))
		return ids;
	for (NSDictionary *chat in TGNewsfeedArray(hidden[@"chats"]))
		if (TGNewsfeedIs(chat, @"newsfeedHiddenChat") && chat[@"chat_id"])
			[ids addObject:chat[@"chat_id"]];
	return ids;
}

NSString *TGNewsfeedMessageText(NSDictionary *message) {
	NSDictionary *content = [message isKindOfClass:NSDictionary.class] ? message[@"content"] : nil;
	if (![content isKindOfClass:NSDictionary.class])
		return @"";
	for (NSString *key in @[@"text", @"caption"]){
		NSDictionary *formatted = content[key];
		if ([formatted isKindOfClass:NSDictionary.class] &&
				TGNewsfeedString(formatted[@"text"]).length)
			return formatted[@"text"];
	}
	return @"";
}

NSString *TGNewsfeedMessageKey(NSDictionary *message) {
	return [NSString stringWithFormat:@"%lld:%lld",
			[message[@"chat_id"] longLongValue], [message[@"id"] longLongValue]];
}

NSString *TGNewsfeedBaseLanguage(NSString *code) {
	NSString *base = [[TGNewsfeedString(code) lowercaseString]
			componentsSeparatedByCharactersInSet:
			[NSCharacterSet characterSetWithCharactersInString:@"-_"]].firstObject;
	// Hebrew and Norwegian go under two codes each.
	NSDictionary *same = @{@"iw" : @"he", @"nb" : @"no", @"nn" : @"no", @"in" : @"id"};
	return same[base] ?: base;
}

NSString *TGNewsfeedTextLanguage(NSString *text) {
#ifdef __APPLE__
	// NLLanguageRecognizer starts at iOS 12. This call reads the first few
	// hundred characters; more does not make it surer.
	if (!text.length)
		return nil;
	NSString *code = CFBridgingRelease(CFStringTokenizerCopyBestStringLanguage(
			(__bridge CFStringRef)text, CFRangeMake(0, MIN(text.length, (NSUInteger)400))));
	return code.length ? TGNewsfeedBaseLanguage(code) : nil;
#else
	(void)text;
	return nil;
#endif
}

NSArray *TGNewsfeedTranslationBatches(NSArray *messages, NSDictionary *settings, NSSet *done) {
	NSString *target = TGNewsfeedBaseLanguage(settings[@"translateTo"]);
	NSMutableArray *batches = [NSMutableArray array];
	if (!target.length)
		return batches;
	NSMutableSet *leave = [NSMutableSet setWithObject:target];
	for (NSString *code in TGNewsfeedArray(settings[@"doNotTranslate"]))
		[leave addObject:TGNewsfeedBaseLanguage(code)];

	NSMutableArray *batch = nil;
	NSUInteger characters = 0;
	for (NSDictionary *message in messages){
		NSString *text = TGNewsfeedMessageText(message);
		if (!text.length || text.length > kTranslateCharacters ||
				[done containsObject:TGNewsfeedMessageKey(message)])
			continue;
		NSString *language = TGNewsfeedTextLanguage(text);
		if (!language || [leave containsObject:language])
			continue;
		if (!batch || batch.count == kTranslateMessages ||
				characters + text.length > kTranslateCharacters){
			batch = [NSMutableArray array];
			[batches addObject:batch];
			characters = 0;
		}
		[batch addObject:message];
		characters += text.length;
	}
	return batches;
}

NSArray *TGNewsfeedSourceFolders(NSArray *folders, NSArray *chats, NSArray *selectedIds) {
	NSCountedSet *channels = [NSCountedSet set];
	for (NSDictionary *chat in chats)
		if ([chat[@"isChannel"] boolValue])
			for (NSNumber *folderId in TGNewsfeedArray(chat[@"folderIds"]))
				[channels addObject:folderId];
	NSMutableArray *rows = [NSMutableArray array];
	for (NSDictionary *folder in folders){
		NSNumber *folderId = folder[@"id"];
		if (!folderId)
			continue;
		NSUInteger count = [channels countForObject:folderId];
		if (count || [selectedIds containsObject:folderId])
			[rows addObject:@{@"id" : folderId, @"title" : folder[@"title"] ?: @"",
							  @"count" : @(count)}];
	}
	return rows;
}

NSString *TGNewsfeedErrorText(NSString *error) {
	NSString *text = nil;
	if ([error rangeOfString:@"PREMIUM_ACCOUNT_REQUIRED"].location != NSNotFound)
		text = TGLocalized(@"This setting is available only to the subscribers of [Telegram Premium]().");
	else if ([error rangeOfString:@"HIDDEN_CHANNELS_LIMIT"].location != NSNotFound)
		text = TGLocalized(@"You've hidden the maximum number of channels. To hide another, show one of them in News again: hidden channels aren't removed automatically.");
	else
		return TGErrorTextFromMessage(error);
	// The pack marks a link; a toast has none.
	text = [text stringByReplacingOccurrencesOfString:@"]()" withString:@""];
	return [text stringByReplacingOccurrencesOfString:@"[" withString:@""];
}
