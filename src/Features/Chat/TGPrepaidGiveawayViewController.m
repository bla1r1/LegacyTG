#import "TGPrepaidGiveawayViewController.h"
#import "TGRows.h"
#import "TGLocalization.h"
#import "TGStatChart.h"
#import "TGStarsStore.h"
#import "TGAlertSheet.h"
#import "TGSheet.h"
#import "TGUIFormat.h"
#import "TGOptions.h"

@interface TGPrepaidGiveawayViewController ()
@property (nonatomic, assign) BOOL onlyNew;
@property (nonatomic, assign) BOOL showsWinners;
@property (nonatomic, assign) BOOL hasExtraPrize;
@property (nonatomic, copy) NSString *extraPrize;
@property (nonatomic, strong) NSDate *ends;
@end

@implementation TGPrepaidGiveawayViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindForm;
	self.title = TGLocalized(@"Giveaway");
	self.showsWinners = YES;
	self.ends = [NSDate dateWithTimeIntervalSince1970:TGOptionNow() + 3 * 86400];
	[self rebuildSections];
}

- (void)rebuildSections {
	__weak typeof(self) weakSelf = self;
	NSDictionary *line = TGPrepaidGiveawayRow(self.giveaway);
	NSInteger winners = [self.giveaway[@"winner_count"] integerValue];
	NSString *many = [NSString stringWithFormat:@"%ld", (long)winners];
	void (^limit)(BOOL) = ^(BOOL onlyNew){
		weakSelf.onlyNew = onlyNew;
		[weakSelf rebuildSections];
	};
	NSMutableArray *extra = [NSMutableArray arrayWithObject:TGSwitchRow(TGLocalized(@"Additional Prizes"), self.hasExtraPrize, ^(BOOL on){
		weakSelf.hasExtraPrize = on;
		[weakSelf rebuildSections];
	})];
	if (self.hasExtraPrize)
		[extra addObject:TGFieldRow(TGLocalized(@"Enter Your Prize"), self.extraPrize, ^(NSString *text){
			weakSelf.extraPrize = text;
		})];
	self.sections = @[
		TGSection(TGLocalized(@"PREPAID GIVEAWAY"), nil, @[TGSubtitleRow(line[@"title"], line[@"detail"], nil)]),
		TGSection(TGLocalized(@"USERS ELIGIBLE FOR THE GIVEAWAY"), nil, @[
			TGCheckRow(self.channel ? TGLocalized(@"All subscribers") : TGLocalized(@"All members"), nil, !self.onlyNew, ^{ limit(NO); }),
			TGCheckRow(self.channel ? TGLocalized(@"Only new subscribers") : TGLocalized(@"Only new members"), nil, self.onlyNew, ^{ limit(YES); }),
		]),
		TGSection(nil, nil, extra),
		TGSection(nil, nil, @[TGSwitchRow(TGLocalized(@"Show Winners"), self.showsWinners, ^(BOOL on){ weakSelf.showsWinners = on; })]),
		TGSection(TGLocalized(@"DATE WHEN GIVEAWAY ENDS"), self.channel ? TGLocalizedFormat(
				@"Choose when %1$@ of your channel will be randomly selected to receive Telegram Premium.",
				TGLocalizedPluralValue(@"%@ subscriber", @"%@ subscribers", many, winners)) : nil, @[
			TGOpenRow(TGLocalized(@"Ends"), TGAppDate(self.ends.timeIntervalSince1970,
					NSDateFormatterMediumStyle, NSDateFormatterShortStyle), ^{ [weakSelf pickEnd]; }),
		]),
		TGSection(nil, nil, @[TGActionRow(TGLocalized(@"Start Giveaway"), ^{ [weakSelf start]; })]),
	];
}

- (void)pickEnd {
	__weak typeof(self) weakSelf = self;
	long long now = TGOptionNow();
	[TGSheet showDatePickerInView:self.view minimum:[NSDate dateWithTimeIntervalSince1970:now + 60]
						  maximum:[NSDate dateWithTimeIntervalSince1970:now + TGOptionInteger("giveaway_duration_max", 7 * 86400)]
							 date:self.ends doneTitle:TGLocalized(@"Done") onDone:^(NSDate *date){
		weakSelf.ends = date;
		[weakSelf rebuildSections];
	}];
}

- (void)start {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:TGLocalized(@"Are you sure you want to start giveaway now?")
						title:TGLocalized(@"Start Giveaway") action:TGLocalized(@"Start")
				  destructive:NO inView:self.view onConfirm:^{
		TGPrepaidGiveawayViewController *me = weakSelf;
		if (!me)
			return;
		[[TGStarsStore shared] launchPrepaidGiveaway:[me.giveaway[@"id"] longLongValue] boostedChatId:me.chatId
				winnerCount:[me.giveaway[@"winner_count"] intValue]
				starCount:[me.giveaway[@"prize"][@"star_count"] longLongValue]
				winnersSelectionDate:(int32_t)me.ends.timeIntervalSince1970 onlyNewMembers:me.onlyNew
				hasPublicWinners:me.showsWinners prizeDescription:me.hasExtraPrize ? me.extraPrize : nil
				completion:^(BOOL ok, NSString *error){
			dispatch_async(dispatch_get_main_queue(), ^{
				TGPrepaidGiveawayViewController *page = weakSelf;
				if (!page)
					return;
				if (!ok){
					[TGAlertSheet showMessage:error title:nil inView:page.view];
					return;
				}
				if (page.onStarted)
					page.onStarted();
				[page.navigationController popViewControllerAnimated:YES];
			});
		}];
	}];
}

@end
