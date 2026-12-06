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
#import "TGLocalization.h"

/// One page of transactions; the list asks for the next when its end shows.
static const int32_t kStarsPage = 30;

@interface TGStarsViewController ()
@property (nonatomic, strong) NSArray *transactions;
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
			for (NSDictionary *transaction in page[@"transactions"]){
				NSMutableDictionary *withDate = [transaction mutableCopy];
				withDate[@"dateText"] = TGAppDate([transaction[@"date"] doubleValue],
						NSDateFormatterMediumStyle, NSDateFormatterShortStyle) ?: @"";
				[rows addObject:TGStarsTransactionRow(withDate)];
			}
			controller.transactions = rows;
			[controller rebuildSections];
		});
	}];
}

- (void)rebuildSections {
	TGTheme *theme = [TGTheme shared];
	NSMutableDictionary *balance = TGPageHeaderRow(nil,
			TGLocalizedFormat(@"%@ Stars", @(self.balance)), TGLocalized(@"your balance"));
	NSMutableArray *rows = [NSMutableArray array];
	for (NSDictionary *model in TGStarsLedgerRowModels(self.transactions)){
		NSMutableDictionary *row = [TGSubtitleRow(model[@"title"], model[@"subtitle"], nil) mutableCopy];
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
