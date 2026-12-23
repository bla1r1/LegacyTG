//
// TGStarsCheckout - official's Stars transfer sheet: getPaymentForm, the
// "Confirm Your Purchase" alert, sendPaymentForm. Opened from a chat (invoice
// card, paid media, a Buy button) and from a Mini App's openInvoice.
//
#import <UIKit/UIKit.h>

/// paid, cancelled or failed: the words a Mini App's invoice_closed uses.
typedef void (^TGStarsCheckoutDone)(NSString *status);

@interface TGStarsCheckout : NSObject

/// `invoice` is TGMessageInvoice or TGNamedInvoice. `media` names what an
/// unlock buys ("2 photos"); nil for a product, whose title the form gives.
/// `place` is the chat or bot the purchase happens in.
+ (void)payInvoice:(NSDictionary *)invoice media:(NSString *)media place:(NSString *)place
			  from:(UIViewController *)host done:(TGStarsCheckoutDone)done;

/// A channel link paid for in Stars every month: asks, pays, then hands over
/// the channel to open. `card` is TGGroupStore -checkInviteLink:'s answer.
+ (void)subscribeByLink:(NSString *)link card:(NSDictionary *)card from:(UIViewController *)host
				 joined:(void (^)(int64_t chatId, NSString *title))joined;
/// YES when the balance does not cover `stars`: says so and offers to buy them.
+ (BOOL)askToBuyStarsFor:(int64_t)stars from:(UIViewController *)host because:(NSString *)reason;
@end
