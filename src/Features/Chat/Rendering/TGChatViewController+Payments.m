//
// TGChatViewController+Payments.m - the invoice a message carries (paid
// media, an invoice card, a bot's Buy button) goes to TGStarsCheckout.
// The video chat card's Join sits here too: both are a card's one button.
//
#import "TGChatViewControllerInternal.h"
#import "TGSettingsStore.h"
#import "TGLocalization.h"
#import "TGStarsCheckout.h"
#import "TGGroupCallViewController.h"

/// "2 photos and 1 video", what official names unlocked paid media by.
static NSString *TGPaidMediaText(NSDictionary *m) {
	NSArray *items = [m[@"paidMedia"] isKindOfClass:NSDictionary.class] ? m[@"paidMedia"][@"items"] : nil;
	NSInteger photos = 0, videos = 0;
	for (NSDictionary *item in [items isKindOfClass:NSArray.class] ? items : @[]){
		if (![item isKindOfClass:NSDictionary.class])
			continue;
		if ([item[@"kind"] isEqualToString:@"video"]) videos++; else photos++;
	}
	NSString *p = photos ? TGLocalizedPlural(@"%d photo", @"%d photos", photos) : nil;
	NSString *v = videos ? TGLocalizedPlural(@"%d video", @"%d videos", videos) : nil;
	if (p && v)
		return TGLocalizedFormat(@"%1$@ and %2$@", p, v);
	return p ?: v ?: TGLocalizedPlural(@"%d photo", @"%d photos", 1);
}

@implementation TGChatViewController (Payments)

- (void)payInvoiceOfMessage:(NSDictionary *)m {
	BOOL unlock = [m[@"kind"] isEqualToString:@"messagePaidMedia"] || m[@"paidMedia"] != nil;
	[TGStarsCheckout payInvoice:TGMessageInvoice([m[@"id"] longLongValue], self.chatId)
						  media:unlock ? TGPaidMediaText(m) : nil
						  place:unlock ? self.chatTitle : nil from:self done:nil];
}

- (void)openVideoChat:(int32_t)groupCallId {
	TGGroupCallViewController *vc = [[TGGroupCallViewController alloc] initWithChatId:self.chatId
																		  groupCallId:groupCallId];
	vc.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:vc animated:YES];
}

@end
