//
// TGStarsCheckout.m - a card (regular) invoice needs the provider's web form,
// which TLS on iOS 6-8 cannot load, so it is refused with a sentence instead
// of a dead button. Stars need no provider.
//
#import "TGStarsCheckout.h"
#import "TGSettingsStore.h"
#import "TGAccountStore.h"
#import "TGMessageStore.h"
#import "TGGroupStore.h"
#import "TGAlertSheet.h"
#import "TGSnackbar.h"
#import "TGLocalization.h"
#import "TGStarsViewController.h"

static NSString *TGStarsText(int64_t stars) {
	return TGLocalizedPlural(@"%d Star", @"%d Stars", (NSInteger)stars);
}

@implementation TGStarsCheckout

+ (void)payInvoice:(NSDictionary *)invoice media:(NSString *)media place:(NSString *)place
			  from:(UIViewController *)host done:(TGStarsCheckoutDone)done {
	__weak UIViewController *weakHost = host;
	[[TGSettingsStore shared] paymentFormForInvoice:invoice completion:^(NSDictionary *form, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			UIViewController *from = weakHost;
			if (!from.view.window){
				if (done) done(@"cancelled");
				return;
			}
			if (!form){
				[TGAlertSheet showMessage:error ?: TGLocalized(@"An error occurred.") title:nil inView:from.view];
				if (done) done(@"failed");
				return;
			}
			[self confirmForm:form invoice:invoice media:media place:place from:from done:done];
		});
	}];
}

+ (void)confirmForm:(NSDictionary *)form invoice:(NSDictionary *)invoice media:(NSString *)media
			  place:(NSString *)place from:(UIViewController *)host done:(TGStarsCheckoutDone)done {
	int64_t stars = [form[@"starCount"] longLongValue];
	if (stars <= 0){
		[TGAlertSheet showMessage:TGLocalized(@"Payments are not supported on this device. Please complete this purchase on your primary device.")
							title:nil inView:host.view];
		if (done) done(@"failed");
		return;
	}
	__weak UIViewController *weakHost = host;
	NSString *seller = [[TGMessageStore shared] nameForUserId:[form[@"sellerBotUserId"] longLongValue]];
	if (!place.length)
		place = seller ?: @"";
	BOOL subscription = [form[@"subscription"] boolValue];
	NSString *title = [form[@"title"] isKindOfClass:NSString.class] ? form[@"title"] : @"";
	if ([self askToBuyStarsFor:stars from:host
					   because:media ? TGLocalized(@"Buy Stars to unlock media and use them on miniapps.")
							: subscription ? TGLocalizedFormat(@"Buy Stars to subscribe for %@.", title)
							: TGLocalizedFormat(@"Buy Stars to use them on %@ and other miniapps.", place)]){
		if (done) done(@"cancelled");
		return;
	}
	NSString *text = subscription
		? TGLocalizedFormat(@"Do you want to subscribe to %1$@ in %2$@ for %3$@ per month?", title, place, TGStarsText(stars))
		: media
		? TGLocalizedFormat(@"Do you want to unlock %1$@ in %2$@ for %3$@?", media, place, TGStarsText(stars))
		: TGLocalizedFormat(@"Do you want to buy %1$@ in %2$@ for %3$@?", title, place, TGStarsText(stars));
	// ponytail: TGAlertSheet runs nothing on Cancel, so a Mini App hears
	// "cancelled" only when it asks again; official answers at once.
	[TGAlertSheet showConfirm:text title:subscription ? title : TGLocalized(@"Confirm Your Purchase")
					   action:subscription ? TGLocalized(@"Subscribe") : TGLocalized(@"Confirm and Pay") destructive:NO inView:host.view onConfirm:^{
		[[TGSettingsStore shared] payStarsForm:form[@"formId"] invoice:invoice completion:^(BOOL ok, NSString *error){
			dispatch_async(dispatch_get_main_queue(), ^{
				UIViewController *from = weakHost;
				if (done) done(ok ? @"paid" : @"failed");
				if (!from)
					return;
				if (!ok)
					[TGAlertSheet showMessage:error ?: TGLocalized(@"An error occurred.") title:nil inView:from.view];
				else if (media)
					[TGSnackbar showInView:from.view text:TGLocalizedFormat(@"You unlocked media for %@.", TGStarsText(stars))
								   seconds:2 onCommit:nil];
				else if (subscription)
					[TGAlertSheet showMessage:TGLocalizedFormat(@"%1$@ transferred to %2$@.", TGStarsText(stars), place)
										title:TGLocalized(@"Subscription successful!") inView:from.view];
				else
					[TGAlertSheet showMessage:TGLocalizedFormat(@"You acquired %1$@ in %2$@ for %3$@.",
							title, place, TGStarsText(stars))
										title:TGLocalized(@"Purchase Completed") inView:from.view];
			});
		}];
	}];
}

/// YES when the balance is short and the offer to buy Stars is up instead.
+ (BOOL)askToBuyStarsFor:(int64_t)stars from:(UIViewController *)host because:(NSString *)reason {
	int64_t owned = [TGAccountStore shared].ownedStarCount;
	if (owned >= stars)
		return NO;
	__weak UIViewController *weakHost = host;
	[TGAlertSheet showConfirm:reason
						title:TGLocalizedPlural(@"%d Star Needed", @"%d Stars Needed", (NSInteger)(stars - owned))
					   action:TGLocalized(@"Get Stars")
				  destructive:NO inView:host.view onConfirm:^{
		TGStarsViewController *vc = [[TGStarsViewController alloc] initWithStyle:UITableViewStyleGrouped];
		vc.hidesBottomBarWhenPushed = YES;
		[weakHost.navigationController pushViewController:vc animated:YES];
	}];
	return YES;
}

+ (void)subscribeByLink:(NSString *)link card:(NSDictionary *)card from:(UIViewController *)host
				 joined:(void (^)(int64_t, NSString *))joined {
	int64_t stars = [card[@"starCount"] longLongValue];
	NSString *title = card[@"title"] ?: @"";
	if (!host || stars <= 0 || [self askToBuyStarsFor:stars from:host
			because:TGLocalizedFormat(@"Buy Stars to subscribe for %@.", title)])
		return;
	__weak UIViewController *weakHost = host;
	[TGAlertSheet showConfirm:TGLocalizedFormat(@"Do you want to subscribe to %1$@ for %2$@ per month?", title, TGStarsText(stars))
						title:TGLocalized(@"Subscribe") action:TGLocalized(@"Subscribe")
				  destructive:NO inView:host.view onConfirm:^{
		[[TGSettingsStore shared] payStarsForm:card[@"formId"] invoice:TGJoinInvoice(link) completion:^(BOOL ok, NSString *error){
			if (!ok){
				dispatch_async(dispatch_get_main_queue(), ^{
					UIViewController *from = weakHost;
					if (from)
						[TGAlertSheet showMessage:error ?: TGLocalized(@"An error occurred.") title:nil inView:from.view];
				});
				return;
			}
			// The payment itself joins; the link then names the chat.
			[[TGGroupStore shared] checkInviteLink:link completion:^(NSDictionary *now, NSString *failure){
				dispatch_async(dispatch_get_main_queue(), ^{
					int64_t chatId = [now[@"chatId"] longLongValue];
					if (chatId != 0 && joined)
						joined(chatId, title);
					UIViewController *from = weakHost;
					UIView *over = from.navigationController.view ?: from.view;
					if (over)
						[TGAlertSheet showMessage:TGLocalizedFormat(@"%1$@ transferred to %2$@.", TGStarsText(stars), title)
											title:TGLocalized(@"Subscription successful!") inView:over];
				});
			}];
		}];
	}];
}

@end
