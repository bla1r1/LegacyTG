//
// TGChatViewController+RichMessages.m - the two ways a message's text is
// shown other than as sent: a rich message that carries a part ends in
// "Show more", which loads the page into the same bubble as official does,
// and Summarize puts official's AI Summary in place of the text until a
// tap on the bubble brings the original back.
//
#import "TGChatViewControllerInternal.h"
#import "TGMessageFlatten.h"
#import "TGMessageStore.h"
#import "TGWebAppViewController.h"
#import "TGPresent.h"
#import "TGBase64.h"
#import "TGAlertSheet.h"
#import "TGLocalization.h"

@implementation TGChatViewController (RichMessages)

- (BOOL)showMoreOfRichMessage:(NSDictionary *)m {
	NSNumber *messageId = m[@"id"];
	if (![m[@"richShowMore"] boolValue] || ![messageId isKindOfClass:NSNumber.class])
		return NO;
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] getFullRichMessage:messageId.longLongValue inChat:self.chatId
									 completion:^(NSString *text, NSDictionary *message, NSString *error){
		TGChatViewController *me = weakSelf;
		if (!me)
			return;
		if (![message[@"blocks"] isKindOfClass:NSArray.class]){
			if (error.length)
				[TGAlertSheet showMessage:error title:nil inView:me.view];
			return;
		}
		if (!me.richFullMessages)
			me.richFullMessages = [NSMutableDictionary dictionary];
		me.richFullMessages[messageId] = message;
		[me.layoutCache removeLayoutForMessageId:messageId.longLongValue];
		[me regroupForTranslation];
	}];
	return YES;
}

- (void)summarizeMessageRow:(NSDictionary *)m {
	NSNumber *messageId = m[@"id"];
	NSString *language = [m[@"summaryLanguageCode"] isKindOfClass:NSString.class] ? m[@"summaryLanguageCode"] : @"";
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] summarizeMessage:messageId.longLongValue inChat:self.chatId translateTo:language tone:@""
								   completion:^(NSString *summary, NSString *error){
		TGChatViewController *me = weakSelf;
		if (!me)
			return;
		if (!summary.length){
			[TGAlertSheet showMessage:error.length ? error : TGLocalized(@"Summary unavailable") title:nil inView:me.view];
			return;
		}
		if (!me.chatSummaries)
			me.chatSummaries = [NSMutableDictionary dictionary];
		me.chatSummaries[messageId] = summary;
		[me regroupForTranslation];
	}];
}

/// A widget is a bot's HTML page in the message. A web view per bubble is
/// more than an A4 scrolls, so the card keeps its place and Open shows the
/// page on the Mini App screen; its queries to the bot are not answered.
- (void)openWidgetOfMessage:(NSDictionary *)m {
	NSString *html = [m[@"widgetHtml"] isKindOfClass:NSString.class] ? m[@"widgetHtml"] : @"";
	if (!html.length)
		return;
	NSString *url = [@"data:text/html;charset=utf-8;base64,"
			stringByAppendingString:TGBase64Encode([html dataUsingEncoding:NSUTF8StringEncoding])];
	TGWebAppViewController *page = [[TGWebAppViewController alloc] initWithTitle:self.chatTitle URL:url];
	[TGPresent presentModal:page kind:TGModalInfo from:self];
}

- (BOOL)showOriginalOfSummary:(NSDictionary *)m {
	NSNumber *messageId = m[@"id"];
	if (![messageId isKindOfClass:NSNumber.class] || !self.chatSummaries[messageId])
		return NO;
	[self.chatSummaries removeObjectForKey:messageId];
	[self.layoutCache removeLayoutForMessageId:messageId.longLongValue];
	[self regroupForTranslation];
	return YES;
}

- (NSArray *)decoratedMessages:(NSArray *)grouped {
	NSMutableArray *out = [NSMutableArray arrayWithCapacity:grouped.count];
	for (NSDictionary *m in grouped){
		id messageId = [m[@"id"] isKindOfClass:NSNumber.class] ? m[@"id"] : nil;
		NSString *summary = messageId ? self.chatSummaries[messageId] : nil;
		[out addObject:summary ? TGSummarizedRow(m, summary)
				: TGRichShownRow(m, messageId ? self.richFullMessages[messageId] : nil)];
	}
	return out;
}

@end
