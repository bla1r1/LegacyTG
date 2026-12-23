#import "TGGiftFormViewControllers.h"
#import "TGAlertSheet.h"
#import "TGGiftActions.h"
#import "TGGiftFlatten.h"
#import "TGGiftShopParts.h"
#import "TGLocalization.h"
#import "TGMessageStore.h"
#import "TGOptions.h"
#import "TGRows.h"
#import "TGSnackbar.h"
#import "TGStarsCheckout.h"
#import "TGStarsStore.h"

@interface TGGiftUpgradeViewController ()
@property (nonatomic, assign) BOOL keepsDetails;
@property (nonatomic, assign) BOOL busy;
@property (nonatomic, strong) NSNumber *cost;
@end

@implementation TGGiftUpgradeViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = TGLocalized(@"Upgrade Gift");
	__weak typeof(self) weakSelf = self;
	[[TGStarsStore shared] giftUpgradePreviewForGift:[self.gift[@"giftId"] longLongValue]
			completion:^(NSDictionary *preview, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGGiftUpgradeViewController *me = weakSelf;
			me.cost = @(TGGiftUpgradeCost(me.gift, preview[@"nextPrices"], [[NSDate date] timeIntervalSince1970]));
			[me rebuildSections];
		});
	}];
	[self rebuildSections];
}

- (void)rebuildSections {
	__weak typeof(self) weakSelf = self;
	int64_t cost = self.cost.longLongValue;
	NSString *keep = TGGiftIsChannels(self.gift) ? TGLocalized(@"Add channel name to the gift")
			: [self.gift[@"note"] length] ? TGLocalized(@"Add sender's name and comment") : TGLocalized(@"Add sender's name");
	NSMutableArray *sections = [NSMutableArray arrayWithObjects:
		TGSection(nil, nil, @[TGPageHeaderRow(nil, TGLocalized(@"Upgrade Gift"),
				TGLocalized(@"Turn your gift into a unique collectible that you can transfer or auction."))]),
		TGSection(nil, nil, @[
			TGSubtitleRow(TGLocalized(@"Unique"), TGLocalized(@"Get a unique number, model, backdrop, and symbol for your gift."), nil),
			TGSubtitleRow(TGLocalized(@"Tradable"), TGLocalized(@"Sell or auction your gift on third-party NFT marketplaces."), nil),
			TGSubtitleRow(TGLocalized(@"Wearable"), TGLocalized(@"Display gifts on your page and set them as profile covers or statuses."), nil),
		]),
		TGSection(nil, nil, @[TGSwitchRow(keep, self.keepsDetails, ^(BOOL on){ weakSelf.keepsDetails = on; })]), nil];
	if (self.cost)
		[sections addObject:TGSection(nil, nil, @[TGActionRow(cost > 0
				? TGLocalizedFormat(@"Upgrade for %@", TGGiftStars(cost)) : TGLocalized(@"Upgrade for Free"),
				^{ [weakSelf upgrade]; })])];
	self.sections = sections;
	[self reloadRows];
}

- (void)upgrade {
	int64_t cost = self.cost.longLongValue;
	if (self.busy || [TGStarsCheckout askToBuyStarsFor:cost from:self
			because:TGLocalized(@"Buy Stars to upgrade your gift into a unique collectible.")])
		return;
	self.busy = YES;
	__weak typeof(self) weakSelf = self;
	[[TGStarsStore shared] upgradeGift:self.gift[@"receivedGiftId"] connection:@"" keepDetails:self.keepsDetails
			starCount:cost completion:^(NSDictionary *result, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGGiftUpgradeViewController *me = weakSelf;
			me.busy = NO;
			if (!me)
				return;
			if (error) {
				[TGAlertSheet showMessage:error title:nil inView:me.view];
				return;
			}
			NSMutableDictionary *received = [result mutableCopy];
			received[@"gift"] = @{@"@type" : @"sentGiftUpgraded", @"gift" : result[@"gift"] ?: @{}};
			received[@"date"] = me.gift[@"date"] ?: @0;
			if (me.onUpgraded)
				me.onUpgraded(TGFlattenReceivedGift(received));
		});
	}];
}

@end

@interface TGGiftOfferViewController ()
@property (nonatomic, copy) NSString *price;
@property (nonatomic, assign) NSInteger hours;
@property (nonatomic, assign) BOOL busy;
@end

@implementation TGGiftOfferViewController

static NSString *TGOfferHours(NSInteger hours) {
	return TGLocalizedPluralValue(@"%@ Hour", @"%@ Hours", [NSString stringWithFormat:@"%ld", (long)hours], hours);
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = TGLocalized(@"Offer to Buy");
	self.hours = 24;
	[self rebuildSections];
}

- (int64_t)ownerId {
	return [self.gift[@"ownerUserId"] longLongValue] ?: [self.gift[@"ownerChatId"] longLongValue];
}

- (NSString *)ownerName {
	int64_t user = [self.gift[@"ownerUserId"] longLongValue];
	return (user ? [[TGMessageStore shared] nameForUserId:user] : [[TGMessageStore shared] titleForChat:[self ownerId]]) ?: @"";
}

- (void)rebuildSections {
	__weak typeof(self) weakSelf = self;
	NSString *title = [NSString stringWithFormat:@"%@ #%@", self.gift[@"title"] ?: @"", self.gift[@"number"] ?: @0];
	NSMutableDictionary *field = TGFieldRow(TGLocalized(@"Price"), self.price ?: @"", ^(NSString *text){ weakSelf.price = text; });
	field[TGRowFieldKeyboard] = @(UIKeyboardTypeNumberPad);
	self.sections = @[
		TGSection(TGLocalized(@"STARS TO OFFER"),
				TGGiftPlain(TGLocalizedFormat(@"Enter the number of Stars you'd like to offer for **%@**.", title)), @[field]),
		TGSection(nil, TGGiftPlain(TGLocalizedFormat(
				@"Choose how long **%@** can accept your offer. When the time expires, your Stars will be automatically refunded.",
				[self ownerName])),
				@[TGOpenRow(TGLocalized(@"Offer Duration"), TGOfferHours(self.hours), ^{ [weakSelf chooseHours]; })]),
		TGSection(nil, nil, @[TGActionRow(TGLocalized(@"Offer"), ^{ [weakSelf offer]; })]),
	];
	[self reloadRows];
}

- (void)chooseHours {
	NSArray *hours = @[@6, @12, @24, @36, @48, @72];
	NSMutableArray *titles = [NSMutableArray array];
	for (NSNumber *count in hours)
		[titles addObject:TGOfferHours(count.integerValue)];
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:titles title:TGLocalized(@"Offer Duration") destructiveIndex:-1 inView:self.view
					 onChoice:^(NSInteger index){
		weakSelf.hours = [hours[(NSUInteger)index] integerValue];
		[weakSelf rebuildSections];
	}];
}

- (void)offer {
	int64_t stars = self.price.longLongValue;
	if (self.busy || stars <= 0 || [TGStarsCheckout askToBuyStarsFor:stars from:self
			because:TGLocalized(@"Buy Stars to make a gift buy offer.")])
		return;
	self.busy = YES;
	NSString *kind = [self.gift[@"ownerUserId"] longLongValue] ? @"user" : @"chat";
	__weak typeof(self) weakSelf = self;
	[[TGStarsStore shared] sendGiftPurchaseOfferForOwner:kind ownerId:[self ownerId] giftName:self.gift[@"giftName"]
			starPrice:stars duration:(int32_t)(self.hours * 3600) paidMessageStarCount:0 completion:^(BOOL ok, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGGiftOfferViewController *me = weakSelf;
			me.busy = NO;
			if (!me)
				return;
			if (!ok) {
				[TGAlertSheet showMessage:error title:nil inView:me.view];
				return;
			}
			UIView *host = me.navigationController.view;
			NSString *text = TGLocalizedFormat(@"You offered **%1$@** **%2$@** for their gift **%3$@**.", [me ownerName],
					TGGiftStars(stars), [NSString stringWithFormat:@"%@ #%@", me.gift[@"title"], me.gift[@"number"]]);
			[me.navigationController popViewControllerAnimated:YES];
			[TGSnackbar showInView:host text:TGGiftPlain(text) seconds:3 onCommit:nil];
		});
	}];
}

@end
