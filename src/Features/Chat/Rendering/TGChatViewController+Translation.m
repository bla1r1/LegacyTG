//
// TGChatViewController+Translation.m - official's translation bar: when
// TDLib marks the chat translatable, "Translate to X" over the history swaps
// every text message for translateMessageText's answer until Show Original.
//
#import "TGChatViewControllerInternal.h"
#import "TGChatActionMenuModel.h"
#import "TGMessageStore.h"
#import "TGSnackbar.h"
#import "TGLocalization.h"

@implementation TGChatViewController (Translation)

- (BOOL)chatTranslationOffered {
	return [[self actionBarRow][@"isTranslatable"] boolValue];
}

/// The reader's own language, as official takes it from the app's.
- (NSString *)chatTranslationLanguage {
	NSString *preferred = [NSLocale preferredLanguages].firstObject ?: @"en";
	return [preferred componentsSeparatedByString:@"-"].firstObject;
}

- (NSString *)chatTranslationBarTitle {
	if (self.chatTranslationOn)
		return TGLocalized(@"Show Original");
	return TGLocalizedFormat(@"Translate to %@", TGAiComposeLanguageName([self chatTranslationLanguage]));
}

- (void)toggleChatTranslation {
	self.chatTranslationOn = !self.chatTranslationOn;
	[self regroupForTranslation];
	[self refreshActionBar];
}

/// Official's Hide: TDLib stops offering the bar for this chat.
- (void)hideChatTranslationBar {
	self.chatTranslationOn = NO;
	[[TGMessageStore shared] toggleTranslatableForChat:self.chatId on:NO];
	[self regroupForTranslation];
	[TGSnackbar showInView:self.view text:TGLocalized(self.isChannel
			? @"Translation bar is now hidden for this channel."
			: (self.isGroup ? @"Translation bar is now hidden for this group."
							: @"Translation bar is now hidden for this chat.")) seconds:2 onCommit:nil];
}

/// Called on every regrouping. Text messages with a translation take it;
/// the rest are asked for once each.
- (NSArray *)translatedMessages:(NSArray *)grouped {
	if (!self.chatTranslationOn)
		return grouped;
	if (!self.chatTranslations)
		self.chatTranslations = [NSMutableDictionary dictionary];
	if (!self.chatTranslationsAsked)
		self.chatTranslationsAsked = [NSMutableSet set];
	NSMutableArray *out = [NSMutableArray arrayWithCapacity:grouped.count];
	NSString *language = [self chatTranslationLanguage];
	for (NSDictionary *m in grouped){
		NSNumber *messageId = m[@"id"];
		BOOL isText = [m[@"kind"] isEqualToString:@"messageText"];
		NSString *caption = [m[@"caption"] isKindOfClass:NSString.class] ? m[@"caption"] : nil;
		NSString *text = isText ? m[@"text"] : caption;
		if (![messageId isKindOfClass:NSNumber.class] ||
			![text isKindOfClass:NSString.class] || !text.length){
			[out addObject:m];
			continue;
		}
		NSString *translated = self.chatTranslations[messageId];
		if (translated.length){
			NSMutableDictionary *copy = [m mutableCopy];
			if (isText) {
				copy[@"text"] = translated;
				copy[@"entities"] = @[];   // translateMessage hands back plain text
			} else {
				copy[@"caption"] = translated;
				copy[@"text"] = translated;
			}
			[out addObject:copy];
			continue;
		}
		[out addObject:m];
		if ([self.chatTranslationsAsked containsObject:messageId])
			continue;
		[self.chatTranslationsAsked addObject:messageId];
		__weak typeof(self) weakSelf = self;
		[[TGMessageStore shared] translateMessage:messageId.longLongValue inChat:self.chatId toCode:language
									   completion:^(NSString *result){
			TGChatViewController *me = weakSelf;
			if (!me || !result.length)
				return;
			me.chatTranslations[messageId] = result;
			// A page of answers lands within a few hundred ms; one regroup.
			[NSObject cancelPreviousPerformRequestsWithTarget:me selector:@selector(regroupForTranslation) object:nil];
			[me performSelector:@selector(regroupForTranslation) withObject:nil afterDelay:0.3];
		}];
	}
	return out;
}

- (void)regroupForTranslation {
	for (NSNumber *messageId in self.chatTranslations)
		[self.layoutCache removeLayoutForMessageId:messageId.longLongValue];
	self.messages = [self groupedMessagesFromMessages:self.rawMessages];
	[self.table reloadData];
}

@end
