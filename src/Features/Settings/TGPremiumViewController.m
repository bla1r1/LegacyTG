//
// TGPremiumViewController.m
//
// A plan is bought the way official builds outside the App Store buy it: its
// payment link starts Telegram's Premium bot, and the bot's invoice does the
// rest in the chat.
//
#import "TGPremiumViewController.h"
#import "TGPremiumOptions.h"
#import "TGStarsStore.h"
#import "TGMessageStore.h"
#import "TGProfileStore.h"
#import "TGChatViewController.h"
#import "TGAlertSheet.h"
#import "TGRows.h"
#import "TGLocalization.h"

@interface TGPremiumViewController ()
@property (nonatomic, copy) NSString *stateText;
@property (nonatomic, strong) NSArray *plans;
@property (nonatomic, strong) NSArray *features;
@end

@implementation TGPremiumViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindSettings;
	self.title = TGLocalized(@"Telegram Premium");
	[self rebuildSections];
	__weak typeof(self) weakSelf = self;
	[[TGStarsStore shared] premiumStateWithCompletion:^(NSDictionary *state, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGPremiumViewController *me = weakSelf;
			if (!me)
				return;
			NSDictionary *text = [state[@"state"] isKindOfClass:NSDictionary.class] ? state[@"state"] : nil;
			me.stateText = [text[@"text"] isKindOfClass:NSString.class] ? text[@"text"] : error;
			me.plans = TGPremiumPlans(state);
			[me rebuildSections];
		});
	}];
	[[TGStarsStore shared] premiumFeaturesFromSource:nil completion:^(NSDictionary *info, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			NSMutableArray *titles = [NSMutableArray array];
			for (NSString *feature in info[@"features"]){
				NSString *title = TGPremiumFeatureTitle(feature);
				if (title)
					[titles addObject:title];
			}
			weakSelf.features = titles;
			[weakSelf rebuildSections];
		});
	}];
}

- (void)rebuildSections {
	__weak typeof(self) weakSelf = self;
	BOOL premium = [[TGProfileStore shared].me[@"is_premium"] boolValue];
	NSMutableArray *sections = [NSMutableArray array];
	NSMutableDictionary *header = TGPageHeaderRow(nil,
			premium ? TGLocalized(@"You are all set!") : TGLocalized(@"Telegram Premium"),
			self.stateText ?: @"");
	header[TGRowRawDetail] = @YES;
	[sections addObject:TGSection(nil, nil, @[header])];

	NSMutableArray *planRows = [NSMutableArray array];
	for (NSDictionary *plan in self.plans){
		// Official: the plan's name with its discount, the whole price under
		// it, the monthly price on the right. A rows cell has two places, so
		// the monthly price is left out.
		NSInteger discount = [plan[@"discount"] integerValue];
		NSString *title = discount > 0
				? [NSString stringWithFormat:@"%@ -%ld%%", plan[@"title"], (long)discount] : plan[@"title"];
		NSString *detail = [plan[@"current"] boolValue] ? TGLocalized(@"your current plan")
				: ([plan[@"isUpgrade"] boolValue]
					? [NSString stringWithFormat:@"%@ · %@", TGLocalized(@"Upgrade"), plan[@"price"]]
					: plan[@"price"]);
		NSMutableDictionary *row = [TGTapRow(title, detail, ^{ [weakSelf buyPlan:plan]; }) mutableCopy];
		row[TGRowRawTitle] = @YES;
		row[TGRowRawDetail] = @YES;
		[planRows addObject:row];
	}
	if (planRows.count)
		[sections addObject:TGSection(nil, nil, planRows)];

	NSMutableArray *featureRows = [NSMutableArray array];
	for (NSString *title in self.features)
		[featureRows addObject:TGTapRow(title, nil, nil)];
	if (featureRows.count)
		[sections addObject:TGSection(TGLocalized(@"WHAT'S INCLUDED"), nil, featureRows)];
	self.sections = sections;
	[self reloadRows];
}

- (void)buyPlan:(NSDictionary *)plan {
	NSString *bot = plan[@"botUsername"];
	NSString *notice = TGLocalized(@"Telegram Premium cannot be paid for in this client. Please complete the purchase on your primary device.");
	if (!bot.length){
		[TGAlertSheet showMessage:notice
							title:TGLocalized(@"Telegram Premium") inView:self.view];
		return;
	}
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:notice
						title:TGLocalized(@"Telegram Premium")
					   action:[NSString stringWithFormat:@"@%@", bot]
				  destructive:NO
					   inView:self.view
					onConfirm:^{
		[[TGMessageStore shared] chatWithUsername:bot completion:^(int64_t chatId, NSString *title){
			if (!chatId)
				return;
			// A bot's private chat has the bot's user id.
			[[TGMessageStore shared] openBot:chatId startParameter:plan[@"startParameter"]
					completion:^(int64_t openedChatId){ dispatch_async(dispatch_get_main_queue(), ^{
				TGPremiumViewController *me = weakSelf;
				if (!me || !openedChatId)
					return;
				TGChatViewController *chat = [[TGChatViewController alloc] init];
				chat.chatId = openedChatId;
				chat.chatTitle = title ?: bot;
				chat.hidesBottomBarWhenPushed = YES;
				[me.navigationController pushViewController:chat animated:YES];
			}); }];
		}];
	}];
}

@end
