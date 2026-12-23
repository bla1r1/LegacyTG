//
// TGChatViewController+RichMessages.m - the two ways a message's text is
// shown other than as sent: a rich message that carries a part ends in
// "Show more", which loads the page into the same bubble as official does,
// and Summarize puts official's AI Summary in place of the text until a
// tap on the bubble brings the original back.
//
#import "TGChatViewControllerInternal.h"
#import "TGWebAppLauncher.h"
#import "TGMessageFlatten.h"
#import "TGMessageStore.h"
#import "TGStarsStore.h"
#import "TGWebAppViewController.h"
#import "TGPresent.h"
#import "TGBase64.h"
#import "TGAlertSheet.h"
#import "TGSnackbar.h"
#import "TGChatParityModel.h"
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
	int64_t messageId = [m[@"id"] longLongValue];
	__weak typeof(self) weakSelf = self;
	void (^presentHtml)(NSString *) = ^(NSString *doc){
		TGChatViewController *me = weakSelf;
		if (!me)
			return;
		NSString *url = [@"data:text/html;charset=utf-8;base64,"
				stringByAppendingString:TGBase64Encode([doc dataUsingEncoding:NSUTF8StringEncoding])];
		TGWebAppViewController *page = [[TGWebAppViewController alloc] initWithTitle:me.chatTitle URL:url];
		[TGPresent presentModal:page kind:TGModalInfo from:me];
	};
	if (messageId > 0 && self.chatId){
		[[TGStarsStore shared] widgetPublicDataForChat:self.chatId messageId:messageId
											completion:^(NSString *publicData, NSString *error){
			dispatch_async(dispatch_get_main_queue(), ^{
				if (publicData.length){
					NSString *escaped = [[publicData stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"]
							stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""];
					NSString *inject = [NSString stringWithFormat:@"<script>window.__tgWidgetPublicData=\"%@\";</script>", escaped];
					presentHtml([inject stringByAppendingString:html]);
				} else {
					presentHtml(html);
				}
			});
		}];
		return;
	}
	presentHtml(html);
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

- (void)openGiveawayOfMessage:(int64_t)messageId giveawayId:(int64_t)giveawayId {
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] giveawayInfoForChat:self.chatId message:giveawayId
								completion:^(NSDictionary *info, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGChatViewController *me = weakSelf;
			if (!me)
				return;
			BOOL ended = [info[@"isEnded"] boolValue] || [info[@"isWinner"] boolValue];
			NSDictionary *winners = nil;
			for (NSDictionary *row in me.messages)
				if ([row[@"id"] longLongValue] == messageId &&
						[row[@"giveawayWinners"] isKindOfClass:NSDictionary.class])
					winners = row[@"giveawayWinners"];
			NSMutableDictionary *full = [info mutableCopy] ?: [NSMutableDictionary dictionary];
			if (winners) {
				full[@"selectionDate"] = winners[@"actualWinnersSelectionDate"] ?: @0;
				full[@"winnerCount"] = winners[@"winnerCount"] ?: @0;
				full[@"additionalChatCount"] = winners[@"additionalChatCount"] ?: @0;
				full[@"isGroup"] = @(me.isGroup);
			}
			NSString *body = TGGiveawayInfoText(full, me.chatTitle);
			NSString *title = ended ? TGLocalized(@"Giveaway Ended") : TGLocalized(@"About This Giveaway");
			NSString *status = [info[@"status"] isKindOfClass:NSString.class] ? info[@"status"] : @"";
			if (!ended && [status isEqualToString:@"eligible"]){
				[TGAlertSheet showConfirm:body
									title:title
								   action:TGLocalized(@"Join Channel")
							  destructive:NO
								   inView:me.view
								onConfirm:^{
					[[TGMessageStore shared] joinChat:me.chatId guard:^(int64_t botId, NSString *url){
						[TGWebAppLauncher openGuardURL:url title:[[TGMessageStore shared] nameForUserId:botId]
												ofBot:botId from:weakSelf];
					} completion:^(BOOL ok, BOOL requestSent){
						dispatch_async(dispatch_get_main_queue(), ^{
							TGChatViewController *s = weakSelf;
							if (!s)
								return;
							[TGSnackbar showInView:s.view
											  text:(ok ? TGLocalized(@"Joined channel.")
													   : (requestSent ? TGLocalized(@"Join request sent.")
																	  : TGLocalized(@"An error occurred.")))
										   seconds:2 onCommit:nil];
						});
					}];
				}];
			} else {
				[TGAlertSheet showMessage:body title:title inView:me.view];
			}
		});
	}];
}

@end
