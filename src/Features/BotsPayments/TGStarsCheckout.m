//
// TGStarsCheckout.m - a card (regular) invoice needs the provider's web form,
// which TLS on iOS 6-8 cannot load, so it is refused with a sentence instead
// of a dead button. Stars need no provider.
//
#import "TGStarsCheckout.h"
#import "TGSettingsStore.h"
#import "TGAccountStore.h"
#import "TGMessageStore.h"
#import "TGAlertSheet.h"
#import "TGSnackbar.h"
#import "TGLocalization.h"
#import "TGStarsViewController.h"
#import "TGBrowserViewController.h"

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
		NSString *providerUrl = [form[@"providerUrl"] isKindOfClass:NSString.class] ? form[@"providerUrl"] : @"";
		NSURL *webUrl = providerUrl.length ? [NSURL URLWithString:providerUrl] : nil;
		if (webUrl && ([webUrl.scheme.lowercaseString isEqualToString:@"https"] ||
		               [webUrl.scheme.lowercaseString isEqualToString:@"http"])){
			NSString *formTitle = [form[@"title"] isKindOfClass:NSString.class] ? form[@"title"] : nil;
			[TGBrowserViewController openURLInApp:webUrl title:formTitle from:host];
			if (done) done(@"opened");
			return;
		}
		[TGAlertSheet showMessage:TGLocalized(@"This payment method is not supported on this device.")
							title:nil inView:host.view];
		if (done) done(@"failed");
		return;
	}
	__weak UIViewController *weakHost = host;
	NSString *seller = [[TGMessageStore shared] nameForUserId:[form[@"sellerBotUserId"] longLongValue]];
	if (!place.length)
		place = seller ?: @"";
	int64_t owned = [TGAccountStore shared].ownedStarCount;
	if (owned < stars){
		if (done) done(@"cancelled");
		[TGAlertSheet showConfirm:media ? TGLocalized(@"Buy Stars to unlock media and use them on miniapps.")
										: TGLocalizedFormat(@"Buy Stars to use them on %@ and other miniapps.", place)
							title:TGLocalizedPlural(@"%d Star Needed", @"%d Stars Needed", (NSInteger)(stars - owned))
						   action:TGLocalized(@"Get Stars")
					  destructive:NO inView:host.view onConfirm:^{
			TGStarsViewController *vc = [[TGStarsViewController alloc] initWithStyle:UITableViewStyleGrouped];
			vc.hidesBottomBarWhenPushed = YES;
			[weakHost.navigationController pushViewController:vc animated:YES];
		}];
		return;
	}
	NSString *title = [form[@"title"] isKindOfClass:NSString.class] ? form[@"title"] : @"";
	NSString *text = media
		? TGLocalizedFormat(@"Do you want to unlock %1$@ in %2$@ for %3$@?", media, place, TGStarsText(stars))
		: TGLocalizedFormat(@"Do you want to buy %1$@ in %2$@ for %3$@?", title, place, TGStarsText(stars));
	// ponytail: TGAlertSheet runs nothing on Cancel, so a Mini App hears
	// "cancelled" only when it asks again; official answers at once.
	[TGAlertSheet showConfirm:text title:TGLocalized(@"Confirm Your Purchase")
					   action:TGLocalized(@"Confirm and Pay") destructive:NO inView:host.view onConfirm:^{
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
				else
					[TGAlertSheet showMessage:TGLocalizedFormat(@"You acquired %1$@ in %2$@ for %3$@.",
							title, place, TGStarsText(stars))
										title:TGLocalized(@"Purchase Completed") inView:from.view];
			});
		}];
	}];
}

@end
