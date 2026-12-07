//
// TGPaymentReceiptViewController - official's Receipt, opened from a
// "You paid ..." line: the product, what was paid in Stars or money, and for
// a card payment the price parts, Total, Payment Method, Shipping Method and
// the order's name, phone and e-mail.
//
#import "TGRowsViewController.h"

@interface TGPaymentReceiptViewController : TGRowsViewController
- (instancetype)initWithChatId:(int64_t)chatId messageId:(int64_t)messageId;
@end
