//
// TGStarsViewController.m
//
// Buying Stars goes through the App Store in official; this build has no such
// purchase, so the page shows what the account holds and what moved.
//
#import "TGStarsViewController.h"
#define TGROW_MODELS_ONLY
#import "TGStarsGiftsViewController.h"
#import "TGStarsTransactionText.h"
#import "TGStarsStore.h"
#import "TGProfileStore.h"
#import "TGAccountStore.h"
#import "TGUIFormat.h"
#import "TGTheme.h"
#import "TGStyle.h"
#import "TGRows.h"
#import "TGAlertSheet.h"
#import "TGSnackbar.h"
#import "TGLocalization.h"

/// One page of transactions; the list asks for the next when its end shows.
static const int32_t kStarsPage = 30;

@interface TGStarsViewController ()
@property (nonatomic, strong) NSArray *transactions;
@property (nonatomic, strong) NSArray *rawTransactions;
@property (nonatomic, copy) NSString *nextOffset;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, assign) long long balance;
@end

@implementation TGStarsViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindList;
	self.title = TGLocalized(@"Telegram Stars");
	self.transactions = @[];
	self.rawTransactions = @[];
	self.nextOffset = @"";
	self.balance = [TGAccountStore shared].ownedStarCount;
	[self rebuildSections];
	[self loadPage];
}

- (void)loadPage {
	if (self.loading || !self.nextOffset)
		return;
	self.loading = YES;
	__weak typeof(self) weakSelf = self;
	int64_t me = [[TGProfileStore shared].me[@"id"] longLongValue];
	[[TGStarsStore shared] starTransactionsForOwner:@"user" ownerId:me direction:@""
			offset:self.nextOffset limit:kStarsPage completion:^(NSDictionary *page, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGStarsViewController *controller = weakSelf;
			if (!controller)
				return;
			controller.loading = NO;
			NSString *next = page[@"nextOffset"];
			// An empty offset is the end; nil stops further asks.
			controller.nextOffset = (!error && next.length) ? next : nil;
			if ([page[@"starCount"] isKindOfClass:NSNumber.class])
				controller.balance = [page[@"starCount"] longLongValue];
			NSMutableArray *rows = [controller.transactions mutableCopy];
			NSMutableArray *raw = [controller.rawTransactions mutableCopy];
			for (NSDictionary *transaction in page[@"transactions"]){
				NSMutableDictionary *withDate = [transaction mutableCopy];
				withDate[@"dateText"] = TGAppDate([transaction[@"date"] doubleValue],
						NSDateFormatterMediumStyle, NSDateFormatterShortStyle) ?: @"";
				[rows addObject:TGStarsTransactionRow(withDate)];
				[raw addObject:withDate];
			}
			controller.transactions = rows;
			controller.rawTransactions = raw;
			[controller rebuildSections];
		});
	}];
}

- (void)openTransactionAtIndex:(NSUInteger)idx {
	if (idx >= self.rawTransactions.count)
		return;
	NSDictionary *tx = self.rawTransactions[idx];
	NSString *txId = [tx[@"id"] isKindOfClass:NSString.class] ? tx[@"id"] : @"";
	int64_t userId = [tx[@"userId"] longLongValue];
	BOOL isRefund = [tx[@"isRefund"] boolValue];
	NSString *detail = [NSString stringWithFormat:@"%@\n%@",
			tx[@"dateText"] ?: @"", txId.length ? txId : @""];
	if (userId > 0 && txId.length && !isRefund){
		__weak typeof(self) weakSelf = self;
		[TGAlertSheet showConfirm:detail
							title:TGLocalized(@"Refund Star Payment")
						   action:TGLocalized(@"Refund")
					  destructive:YES
						   inView:self.view
						onConfirm:^{
			[[TGStarsStore shared] refundStarPaymentForUser:userId
												   chargeId:txId
												 completion:^(BOOL ok, NSString *error){
				dispatch_async(dispatch_get_main_queue(), ^{
					TGStarsViewController *me = weakSelf;
					if (!me)
						return;
					if (ok){
						[TGSnackbar showInView:me.view text:TGLocalized(@"Payment refunded.") seconds:2 onCommit:nil];
						me.transactions = @[];
						me.rawTransactions = @[];
						me.nextOffset = @"";
						[me loadPage];
					} else {
						[TGAlertSheet showMessage:(error.length ? error : TGLocalized(@"An error occurred."))
											title:TGLocalized(@"Refund Star Payment") inView:me.view];
					}
				});
			}];
		}];
		return;
	}
	[TGAlertSheet showMessage:detail title:TGLocalized(@"Telegram Stars") inView:self.view];
}

- (void)rebuildSections {
	TGTheme *theme = [TGTheme shared];
	__weak typeof(self) weakSelf = self;
	NSMutableDictionary *balance = TGPageHeaderRow(nil,
			TGLocalizedFormat(@"%@ Stars", @(self.balance)), TGLocalized(@"your balance"));
	NSMutableArray *rows = [NSMutableArray array];
	NSArray *models = TGStarsLedgerRowModels(self.transactions);
	for (NSUInteger i = 0; i < models.count; i++){
		NSDictionary *model = models[i];
		NSMutableDictionary *row = [TGSubtitleRow(model[@"title"], model[@"subtitle"], ^{
			[weakSelf openTransactionAtIndex:i];
		}) mutableCopy];
		row[TGRowAccessory] = model[@"amount"];
		row[TGRowAccessoryColour] = [model[@"isOutgoing"] boolValue]
				? [theme secondaryTextColour] : [theme accentColour];
		if ([model[@"isFailed"] boolValue])
			row[TGRowDetailColour] = [theme destructiveColour];
		[rows addObject:row];
	}
	self.sections = @[
		TGSection(nil, nil, @[balance]),
		TGSection(rows.count ? TGLocalized(@"All Transactions") : nil, nil, rows),
	];
	[self reloadRows];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
	CGFloat left = scrollView.contentSize.height -
			(scrollView.contentOffset.y + scrollView.bounds.size.height);
	if (left < TGMetricPersonRow * 3.0f)
		[self loadPage];
}

@end
