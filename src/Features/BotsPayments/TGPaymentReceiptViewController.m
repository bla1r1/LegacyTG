#import "TGPaymentReceiptViewController.h"
#import "TGStarsStore.h"
#import "TGMessageStore.h"
#import "TGServiceMessageText.h"
#import "TGUIFormat.h"
#import "TGLocalization.h"
#import "TGAlertSheet.h"
#import "TGRows.h"

@interface TGPaymentReceiptViewController ()
@property (nonatomic, assign) int64_t chatId;
@property (nonatomic, assign) int64_t messageId;
@property (nonatomic, strong) NSDictionary *receipt;
@end

@implementation TGPaymentReceiptViewController

- (instancetype)initWithChatId:(int64_t)chatId messageId:(int64_t)messageId {
	if ((self = [super initWithPageKind:TGPageKindDetail])){
		_chatId = chatId;
		_messageId = messageId;
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = TGLocalized(@"Receipt");
	[self showLoading];
	__weak typeof(self) weakSelf = self;
	[[TGStarsStore shared] paymentReceiptForChat:self.chatId message:self.messageId
									  completion:^(NSDictionary *receipt, NSString *error){
		TGPaymentReceiptViewController *me = weakSelf;
		if (!me)
			return;
		[me hideEmpty];
		if (!receipt){
			[TGAlertSheet showMessage:error title:nil inView:me.view];
			return;
		}
		me.receipt = receipt;
		[me rebuild];
	}];
}

static void TGReceiptAdd(NSMutableArray *rows, NSString *title, NSString *value) {
	if (value.length)
		[rows addObject:TGTapRow(TGLocalized(title), value, nil)];
}

- (void)rebuild {
	NSDictionary *r = self.receipt;
	NSMutableArray *sections = [NSMutableArray array];
	[sections addObject:TGSection(nil, r[@"description"], @[TGTapRow(r[@"title"], nil, nil)])];

	NSMutableArray *rows = [NSMutableArray array];
	int64_t stars = [r[@"starCount"] longLongValue];
	NSString *bot = [r[@"sellerBotUserId"] longLongValue]
			? [[TGMessageStore shared] nameForUserId:[r[@"sellerBotUserId"] longLongValue]] : nil;
	NSString *date = TGAppDate([r[@"date"] doubleValue], NSDateFormatterMediumStyle, NSDateFormatterShortStyle);
	if (stars > 0){
		// paymentReceiptTypeStars: official's Stars transaction rows.
		TGReceiptAdd(rows, @"Total Paid", TGLocalizedPlural(@"%d Star", @"%d Stars", (NSInteger)stars));
		TGReceiptAdd(rows, @"To", bot);
		TGReceiptAdd(rows, @"Transaction ID", r[@"transactionId"]);
		TGReceiptAdd(rows, @"Date", date);
		[sections addObject:TGSection(nil, nil, rows)];
	} else {
		NSString *currency = r[@"currency"];
		int64_t total = [r[@"tipAmount"] longLongValue];
		for (NSDictionary *part in r[@"priceParts"]){
			total += [part[@"amount"] longLongValue];
			[rows addObject:TGTapRow(part[@"label"], TGServiceMoney(currency, [part[@"amount"] longLongValue]), nil)];
		}
		if ([r[@"tipAmount"] longLongValue])
			TGReceiptAdd(rows, @"Tip", TGServiceMoney(currency, [r[@"tipAmount"] longLongValue]));
		TGReceiptAdd(rows, @"Total", TGServiceMoney(currency, total));
		[sections addObject:TGSection(nil, nil, rows)];

		NSMutableArray *details = [NSMutableArray array];
		TGReceiptAdd(details, @"Payment Method", r[@"credentialsTitle"]);
		TGReceiptAdd(details, @"Shipping Method", r[@"shippingTitle"]);
		TGReceiptAdd(details, @"Name", r[@"orderName"]);
		TGReceiptAdd(details, @"E-Mail", r[@"orderEmail"]);
		TGReceiptAdd(details, @"Phone", r[@"orderPhone"]);
		TGReceiptAdd(details, @"Date", date);
		if (details.count)
			[sections addObject:TGSection(nil, nil, details)];
	}
	self.sections = sections;
	[self reloadRows];
}

@end
