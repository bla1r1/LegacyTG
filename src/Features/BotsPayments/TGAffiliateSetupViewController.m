//
// TGAffiliateSetupViewController.m
//
// Telegram only lets a running program grow, so the setup page offers no
// stop below the active one; ending it is the one way down.
//
#import "TGAffiliateSetupViewController.h"
#import "TGBrowserViewController.h"
#import "TGAlertSheet.h"
#import "TGChatViewController.h"
#import "TGLocalization.h"
#import "TGMessageStore.h"
#import "TGPresent.h"
#import "TGProfileLogic.h"
#import "TGRows.h"
#import "TGStarsStore.h"

static NSString *TGAffiliateTerms(NSString *text) {
	return [text stringByReplacingOccurrencesOfString:@"(https://telegram.org/terms)" withString:@"()"];
}

static NSString *TGAffiliateSummary(NSInteger permille, NSInteger months) {
	return [NSString stringWithFormat:@"%@%% · %@", TGProfilePermilleText(permille), TGAffiliateDurationText(months)];
}

@interface TGAffiliateSetupViewController ()
@property (nonatomic, assign) NSInteger permille;
@property (nonatomic, assign) NSInteger months;
@property (nonatomic, assign) BOOL busy;
@end

@implementation TGAffiliateSetupViewController

- (BOOL)running {
	NSDictionary *program = self.program;
	return [program isKindOfClass:NSDictionary.class] && [program[@"end_date"] longLongValue] == 0
			&& [program[@"parameters"] isKindOfClass:NSDictionary.class];
}

- (NSInteger)activePermille {
	return self.running ? [self.program[@"parameters"][@"commission_per_mille"] integerValue] : 0;
}

- (NSInteger)activeMonths {
	return self.running ? [self.program[@"parameters"][@"month_count"] integerValue] : 0;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindSettings;
	self.title = TGLocalized(@"Affiliate Program");
	self.permille = self.running ? self.activePermille : 100;
	self.months = self.running ? self.activeMonths : 1;
	[self rebuild];
}

- (void)rebuild {
	__weak typeof(self) weakSelf = self;
	NSMutableArray *commission = [NSMutableArray array];
	for (NSNumber *stop in TGAffiliateCommissionChoices(self.activePermille)){
		NSInteger value = stop.integerValue;
		[commission addObject:TGCheckRow([TGProfilePermilleText(value) stringByAppendingString:@"%"], nil,
				value == self.permille, ^{ weakSelf.permille = value; [weakSelf rebuild]; })];
	}
	NSMutableArray *duration = [NSMutableArray array];
	for (NSNumber *stop in TGAffiliateDurationChoices(self.activeMonths, self.running)){
		NSInteger value = stop.integerValue;
		[duration addObject:TGCheckRow(TGAffiliateDurationText(value), nil,
				value == self.months, ^{ weakSelf.months = value; [weakSelf rebuild]; })];
	}
	NSMutableArray *sections = [NSMutableArray arrayWithArray:@[
		TGSection(TGLocalized(@"COMMISSION"),
				TGLocalized(@"Define the percentage of star revenue your affiliates earn for referring users to your bot."), commission),
		TGSection(TGLocalized(@"DURATION"),
				TGLocalized(@"Set the duration for which affiliates will earn commissions from referred users."), duration),
		TGSection(nil, TGLocalized(@"Explore what other mini apps offer."), @[
			TGOpenRow(TGLocalized(@"View Existing Programs"), nil, ^{ [weakSelf viewExisting]; }),
		]),
		TGSectionWithFooterLink(nil, TGAffiliateTerms(TGLocalized(@"By creating an affiliate program, you afree to the [terms and conditions](https://telegram.org/terms) of Affiliate Programs.")), @[
			TGActionRow(TGLocalized(self.running ? @"Update Affiliate Program" : @"Start Affiliate Program"), ^{ [weakSelf apply]; }),
		], ^{ [TGBrowserViewController openURL:[NSURL URLWithString:@"https://telegram.org/terms"] from:weakSelf]; }),
	]];
	if (self.running)
		[sections addObject:TGSection(nil, nil, @[
			TGCentredDestructiveRow(TGLocalized(@"End Affiliate Program"), ^{ [weakSelf end]; }),
		])];
	self.sections = sections;
	[self reloadRows];
}

- (void)viewExisting {
	TGAffiliateJoinViewController *join = [[TGAffiliateJoinViewController alloc] init];
	join.kind = @"bot";
	join.botUserId = self.botUserId;
	[TGPresent openController:join from:self];
}

- (void)send:(NSInteger)permille months:(NSInteger)months {
	if (self.busy)
		return;
	self.busy = YES;
	__weak typeof(self) weakSelf = self;
	[[TGStarsStore shared] setChatAffiliateProgram:self.botUserId commissionPerMille:(int32_t)permille
			monthCount:(int32_t)months completion:^(BOOL ok, NSString *error){
		weakSelf.busy = NO;
		if (!ok){
			[TGAlertSheet showMessage:error ?: TGLocalized(@"An error occurred.") title:nil inView:weakSelf.view];
			return;
		}
		// The edit page re-reads the bot's full info when it comes back.
		[weakSelf.navigationController popViewControllerAnimated:YES];
	}];
}

- (void)apply {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:TGLocalized(@"Once you start the affiliate program, you won't be able to decrease its commission or duration. You can only increase these parameters or end the program, whuch will disable all previously distributed referral links.")
			title:TGLocalized(@"Warning") action:TGLocalized(@"Start") destructive:NO inView:self.view
			onConfirm:^{ [weakSelf send:weakSelf.permille months:weakSelf.months]; }];
}

- (void)end {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:TGLocalized(@"If you end your affiliate program:\n\n• Any referral links already shared will be disabled in 24 hours.\n\n• All participating affiliates will be notified.\n\n• You will be able to start a new affiliate program only in 24 hours.")
			title:TGLocalized(@"Warning") action:TGLocalized(@"End Anyway") destructive:YES inView:self.view
			onConfirm:^{ [weakSelf send:0 months:0]; }];
}

@end

@interface TGAffiliateJoinViewController ()
@property (nonatomic, strong) NSArray *connected;
@property (nonatomic, strong) NSArray *suggested;
@end

@implementation TGAffiliateJoinViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindList;
	self.title = TGLocalized(@"Affiliate Programs");
	if (!self.kind.length)
		self.kind = @"user";
	[self rebuild];
	[self reload];
}

- (void)reload {
	__weak typeof(self) weakSelf = self;
	TGStarsStore *store = [TGStarsStore shared];
	[store connectedAffiliateProgramsForKind:self.kind botUserId:self.botUserId chatId:self.chatId offset:nil
			limit:100 completion:^(NSDictionary *page, NSString *error){
		weakSelf.connected = page[@"programs"] ?: @[];
		[weakSelf rebuild];
	}];
	[store searchAffiliateProgramsForKind:self.kind botUserId:self.botUserId chatId:self.chatId
			sortOrder:@"profitability" offset:nil limit:100 completion:^(NSDictionary *page, NSString *error){
		weakSelf.suggested = page[@"programs"] ?: @[];
		[weakSelf rebuild];
	}];
}

- (NSString *)botName:(int64_t)botId {
	NSString *name = [[TGMessageStore shared] nameForUserId:botId];
	return name.length ? name : TGLocalized(@"Bot");
}

- (void)rebuild {
	__weak typeof(self) weakSelf = self;
	NSMutableArray *mine = [NSMutableArray array];
	NSMutableSet *joined = [NSMutableSet set];
	for (NSDictionary *program in self.connected ?: @[]){
		if ([program[@"disconnected"] boolValue])
			continue;
		[joined addObject:program[@"botUserId"] ?: @0];
		NSDictionary *captured = program;
		[mine addObject:TGSubtitleRow([self botName:[program[@"botUserId"] longLongValue]],
				TGAffiliateSummary([program[@"commissionPerMille"] integerValue], [program[@"monthCount"] integerValue]),
				^{ [weakSelf openConnected:captured]; })];
	}
	NSMutableArray *offers = [NSMutableArray array];
	for (NSDictionary *program in self.suggested ?: @[]){
		if ([joined containsObject:program[@"botUserId"] ?: @0])
			continue;
		NSDictionary *info = program[@"info"];
		NSDictionary *captured = program;
		[offers addObject:TGSubtitleRow([self botName:[program[@"botUserId"] longLongValue]],
				TGAffiliateSummary([info[@"commissionPerMille"] integerValue], [info[@"monthCount"] integerValue]),
				^{ [weakSelf join:captured]; })];
	}
	NSString *intro = [TGLocalized(@"Earn a commission each time a user who first accessed a mini app through your referral link spends **Stars** within it.")
			stringByReplacingOccurrencesOfString:@"**" withString:@""];
	NSMutableArray *sections = [NSMutableArray arrayWithObject:TGSection(nil, intro, @[])];
	if (mine.count)
		[sections addObject:TGSection(TGLocalized(@"MY PROGRAMS"), nil, mine)];
	[sections addObject:TGSection(TGLocalized(@"PROGRAMS"), offers.count || !self.suggested ? nil
			: TGLocalized(@"No available programs yet.\nPlease check the page later."), offers)];
	self.sections = sections;
	[self reloadRows];
}

- (void)openConnected:(NSDictionary *)program {
	__weak typeof(self) weakSelf = self;
	NSArray *titles = @[TGLocalized(@"Open Bot"), TGLocalized(@"Copy Link"), TGLocalized(@"Leave")];
	[TGPresent showMenuTitles:titles destructiveIndex:2 fromView:nil onController:self onChoice:^(NSInteger index){
		int64_t botId = [program[@"botUserId"] longLongValue];
		if (index == 0){
			TGChatViewController *chat = [[TGChatViewController alloc] init];
			chat.chatId = botId;
			chat.chatTitle = [weakSelf botName:botId];
			[TGPresent openController:chat from:weakSelf];
		} else if (index == 1){
			[UIPasteboard generalPasteboard].string = program[@"url"] ?: @"";
			[weakSelf toast:TGLocalized(@"Link copied to clipboard")];
		} else if (index == 2){
			[[TGStarsStore shared] disconnectAffiliateProgramForKind:weakSelf.kind botUserId:weakSelf.botUserId
					chatId:weakSelf.chatId url:program[@"url"] completion:^(NSDictionary *result, NSString *error){
				if (error.length)
					[TGAlertSheet showMessage:error title:nil inView:weakSelf.view];
				[weakSelf reload];
			}];
		}
	}];
}

- (void)join:(NSDictionary *)program {
	__weak typeof(self) weakSelf = self;
	int64_t botId = [program[@"botUserId"] longLongValue];
	NSDictionary *info = program[@"info"];
	NSString *text = [NSString stringWithFormat:@"%@\n\n%@", TGAffiliateSummary([info[@"commissionPerMille"] integerValue],
			[info[@"monthCount"] integerValue]), TGAffiliateTerms(TGLocalized(@"By joining this program, you afree to the [terms and conditions](https://telegram.org/terms) of Affiliate Programs."))];
	text = [[text stringByReplacingOccurrencesOfString:@"[" withString:@""] stringByReplacingOccurrencesOfString:@"]()" withString:@""];
	[TGAlertSheet showConfirm:text title:[self botName:botId] action:TGLocalized(@"Join Program") destructive:NO
			inView:self.view onConfirm:^{
		[[TGStarsStore shared] connectAffiliateProgramForKind:weakSelf.kind botUserId:weakSelf.botUserId
				chatId:weakSelf.chatId programBotUserId:botId completion:^(NSDictionary *result, NSString *error){
			if (error.length)
				[TGAlertSheet showMessage:error title:nil inView:weakSelf.view];
			else
				[weakSelf toast:TGLocalized(@"Program joined")];
			[weakSelf reload];
		}];
	}];
}

@end
