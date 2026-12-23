#import "TGGiftShopViewController.h"
#import "TGAlertSheet.h"
#import "TGBarItem.h"
#import "TGGiftAuctionViewController.h"
#import "TGGiftShopLogic.h"
#import "TGGiftShopParts.h"
#import "TGGiftViewController.h"
#import "TGLocalization.h"
#import "TGOptions.h"
#import "TGProfileLogic.h"
#import "TGProfileStore.h"
#import "TGRows.h"
#import "TGSnackbar.h"
#import "TGStarsCheckout.h"
#import "TGStarsStore.h"
#import "TGStickerStills.h"
#import "TGStyle.h"
#import "TGStylePalette.h"

static const NSInteger kColumns = 3;

NSString *TGGiftStars(int64_t count) {
	return TGLocalizedPluralValue(@"%@ Star", @"%@ Stars",
			[NSString stringWithFormat:@"%lld", (long long)count], (NSInteger)count);
}

NSString *TGGiftPlain(NSString *marked) {
	return [marked stringByReplacingOccurrencesOfString:@"**" withString:@""];
}

/// A gift given: back to the page the gift was sent from, which says so.
static void TGGiftDone(UIViewController *page, UIViewController *shop, NSString *name, int64_t stars) {
	NSArray *stack = page.navigationController.viewControllers;
	NSUInteger at = shop ? [stack indexOfObject:shop] : NSNotFound;
	UIViewController *back = at != NSNotFound && at > 0 ? stack[at - 1] : nil;
	if (back)
		[page.navigationController popToViewController:back animated:YES];
	[TGSnackbar showInView:back.view ?: page.view
					  text:TGGiftPlain(TGLocalizedFormat(@"You sent a gift to **%1$@** for **%2$@**.", name, TGGiftStars(stars)))
				   seconds:3 onCommit:nil];
}

#pragma mark - the form

@interface TGGiftSendViewController ()
@property (nonatomic, copy) NSString *message;
@property (nonatomic, assign) BOOL hidesName;
@property (nonatomic, assign) BOOL upgrades;
@property (nonatomic, assign) BOOL sending;
@property (nonatomic, strong) UIImage *picture;
@end

@implementation TGGiftSendViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindForm;
	self.title = TGLocalized(@"Send a Gift");
	__weak typeof(self) weakSelf = self;
	self.picture = [TGStickerStills stillOfFile:[self.gift[@"fileId"] integerValue] side:TGMetricGridStickerSide
			done:^(UIImage *image){
		weakSelf.picture = image;
		[weakSelf rebuildSections];
	}];
	[self rebuildSections];
}

- (int64_t)price {
	return [self.gift[@"starCount"] longLongValue] +
			(self.upgrades ? [self.gift[@"upgradeStarCount"] longLongValue] : 0);
}

- (void)rebuildSections {
	TGGiftShopViewController *shop = self.shop;
	NSString *name = shop.ownerName ?: @"";
	BOOL user = [shop.ownerKind isEqualToString:@"user"];
	__weak typeof(self) weakSelf = self;
	NSMutableDictionary *field = TGMultilineFieldRow(TGLocalized(@"Enter Message (Optional)"), self.message ?: @"",
			^(NSString *text){ weakSelf.message = text; });
	field[TGRowFieldMaxLength] = @(TGOptionInteger("gift_text_length_max", 128));
	NSMutableArray *sections = [NSMutableArray arrayWithObjects:
		TGSection(nil, nil, @[TGPageHeaderRow(self.picture, self.gift[@"title"],
				self.onBid ? nil : TGGiftStars([self.gift[@"starCount"] longLongValue]))]),
		TGSection(TGLocalized(@"CUSTOMIZE YOUR GIFT"), nil, @[field]), nil];
	int64_t upgrade = [self.gift[@"upgradeStarCount"] longLongValue];
	if (upgrade > 0 && !self.onBid)
		[sections addObject:TGSection(nil, TGGiftPlain(user
				? TGLocalizedFormat(@"Enable this to let %1$@ turn your gift into a unique collectible.", name)
				: TGLocalizedFormat(@"Enable this to let the admins of %@ turn your gift into a unique collectible.", name)), @[
			TGSwitchRow(TGLocalizedFormat(@"Make Unique for %@", TGGiftStars(upgrade)), self.upgrades, ^(BOOL on){
				weakSelf.upgrades = on;
				[weakSelf rebuildSections];
			}),
		])];
	[sections addObject:TGSection(nil, user
			? TGLocalizedFormat(@"Hide my name and message from visitors to %1$@'s profile. %2$@ will still see your name and message.", name, name)
			: TGLocalized(@"Hide my name and message from visitors of this channel. The channel admins will still see them."), @[
		TGSwitchRow(TGLocalized(@"Hide My Name"), self.hidesName, ^(BOOL on){ weakSelf.hidesName = on; }),
	])];
	[sections addObject:TGSection(nil, nil, @[TGActionRow(self.onBid ? TGLocalized(@"Place a Bid")
			: [NSString stringWithFormat:@"%@ %@", TGLocalized(@"Send a Gift for"), TGGiftStars([self price])], ^{
		TGGiftSendViewController *me = weakSelf;
		if (me.onBid)
			me.onBid(me, me.message, me.hidesName);
		else
			[me send];
	})])];
	self.sections = sections;
	[self reloadRows];
}

- (void)send {
	TGGiftShopViewController *shop = self.shop;
	int64_t price = [self price];
	if (self.sending || !shop || [TGStarsCheckout askToBuyStarsFor:price from:self
			because:TGGiftPlain(TGLocalizedFormat(@"Buy Stars to send **%@** gifts that can be kept on the profile or converted to Stars.", shop.ownerName ?: @""))])
		return;
	self.sending = YES;
	__weak typeof(self) weakSelf = self;
	[[TGStarsStore shared] sendGift:[self.gift[@"id"] longLongValue] toOwner:shop.ownerKind ownerId:shop.ownerId
			text:self.message isPrivate:self.hidesName payForUpgrade:self.upgrades completion:^(BOOL ok, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGGiftSendViewController *me = weakSelf;
			if (!me)
				return;
			me.sending = NO;
			if (ok)
				TGGiftDone(me, me.shop, me.shop.ownerName ?: @"", price);
			else
				[TGAlertSheet showMessage:error.length ? error : TGLocalized(@"An error occurred. Please try again.")
									title:nil inView:me.view];
		});
	}];
}

@end

#pragma mark - the store

@interface TGGiftStoreViewController ()
@property (nonatomic, copy) NSString *order;
@property (nonatomic, strong) NSArray *gifts;      // nil while the first page loads
@property (nonatomic, copy) NSString *nextOffset;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, assign) BOOL buying;
@end

@implementation TGGiftStoreViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindGallery;
	self.title = self.gift[@"title"];
	self.emptySubtitle = @"No Matching Gifts";
	self.order = @"giftForResaleOrderPrice";
	[self showLoading];
	[self loadFrom:@""];
}

- (void)loadFrom:(NSString *)offset {
	if (self.loading)
		return;
	self.loading = YES;
	NSString *order = self.order;
	__weak typeof(self) weakSelf = self;
	[[TGStarsStore shared] resaleOfGift:[self.gift[@"id"] longLongValue] order:order offset:offset
			completion:^(NSArray *gifts, NSString *next, NSInteger total, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGGiftStoreViewController *me = weakSelf;
			if (!me)
				return;
			me.loading = NO;
			if (![order isEqualToString:me.order]){
				[me loadFrom:@""];
				return;
			}
			[me hideEmpty];
			me.gifts = [(offset.length ? me.gifts : nil) ?: @[] arrayByAddingObjectsFromArray:gifts ?: @[]];
			me.nextOffset = next;
			if (error)
				[TGAlertSheet showMessage:error title:nil inView:me.view];
			else
				me.navigationItem.titleView = [TGBarItem titleViewWithTitle:me.gift[@"title"]
						subtitle:TGLocalizedPluralValue(@"%@ for resale", @"%@ for resale",
								[NSString stringWithFormat:@"%ld", (long)total], total) target:nil action:NULL];
			[me rebuildSections];
		});
	}];
}

- (void)rebuildSections {
	__weak typeof(self) weakSelf = self;
	NSMutableArray *rows = [NSMutableArray arrayWithObject:TGTabStripRow(@[
		@{@"title" : TGLocalized(@"Price"), @"kind" : @"giftForResaleOrderPrice"},
		@{@"title" : TGLocalized(@"Date"), @"kind" : @"giftForResaleOrderPriceChangeDate"},
		@{@"title" : TGLocalized(@"Number"), @"kind" : @"giftForResaleOrderNumber"},
	], self.order, ^(NSString *order){
		TGGiftStoreViewController *me = weakSelf;
		if (!me || [order isEqualToString:me.order])
			return;
		me.order = order;
		me.nextOffset = nil;
		[me rebuildSections];
		[me loadFrom:@""];
	})];
	[rows addObjectsFromArray:TGProfileGridRowModels(self.gifts, kColumns, ^NSDictionary *(NSInteger index){
		NSDictionary *gift = weakSelf.gifts[(NSUInteger)index];
		NSMutableDictionary *tile = [NSMutableDictionary dictionary];
		[tile setValue:gift[@"modelThumbFileId"] ?: gift[@"modelStickerFileId"] forKey:TGGridItemStickerFileId];
		if (gift[@"backdropCenterColor"])
			tile[TGGridItemColour] = TGColourFromRGB((uint32_t)[gift[@"backdropCenterColor"] intValue]);
		tile[TGGridItemCaption] = [NSString stringWithFormat:@"\u2605 %@ #%@", gift[@"resaleStarCount"], gift[@"number"]];
		return tile;
	}, ^(NSInteger index){ [weakSelf openGift:weakSelf.gifts[(NSUInteger)index]]; })];
	self.sections = @[TGSection(nil, nil, rows)];
	[self reloadRows];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
	if (self.nextOffset.length && scrollView.contentSize.height - scrollView.contentOffset.y
			< 2 * scrollView.bounds.size.height)
		[self loadFrom:self.nextOffset];
}

- (void)openGift:(NSDictionary *)gift {
	__weak typeof(self) weakSelf = self;
	int64_t price = [gift[@"resaleStarCount"] longLongValue];
	TGGiftViewController *page = [[TGGiftViewController alloc] initWithGift:gift];
	page.buyTitle = TGLocalizedPluralValue(@"Buy for %@ Star", @"Buy for %@ Stars",
			[NSString stringWithFormat:@"%lld", (long long)price], (NSInteger)price);
	page.onBuy = ^(TGGiftViewController *from){ [weakSelf askToBuy:gift from:from]; };
	[self.navigationController pushViewController:page animated:YES];
}

- (void)askToBuy:(NSDictionary *)gift from:(UIViewController *)page {
	int64_t price = [gift[@"resaleStarCount"] longLongValue];
	if (!self.shop || self.buying ||
			[TGStarsCheckout askToBuyStarsFor:price from:page because:TGLocalized(@"Buy Stars to acquire a unique collectible.")])
		return;
	NSString *title = [NSString stringWithFormat:@"%@ #%@", gift[@"title"], gift[@"number"]];
	int64_t myId = [[TGProfileStore shared].me[@"id"] longLongValue];
	NSString *text = self.shop.ownerId == myId
			? TGLocalizedFormat(@"Do you really want to buy **%1$@** for %2$@?", title, TGGiftStars(price))
			: TGLocalizedFormat(@"Do you really want to buy **%1$@** for %2$@ and gift it to **%3$@**?", title,
					TGGiftStars(price), self.shop.ownerName ?: @"");
	__weak typeof(self) weakSelf = self;
	__weak UIViewController *weakPage = page;
	[TGAlertSheet showConfirm:TGGiftPlain(text) title:TGLocalized(@"Confirm Payment")
					   action:TGLocalizedPluralValue(@"Buy for %@ Star", @"Buy for %@ Stars",
							   [NSString stringWithFormat:@"%lld", (long long)price], (NSInteger)price)
				  destructive:NO inView:page.view onConfirm:^{ [weakSelf buy:gift price:price from:weakPage]; }];
}

- (void)buy:(NSDictionary *)gift price:(int64_t)price from:(UIViewController *)page {
	TGGiftShopViewController *shop = self.shop;
	if (self.buying || !shop || !page)
		return;
	self.buying = YES;
	__weak typeof(self) weakSelf = self;
	__weak UIViewController *weakPage = page;
	[[TGStarsStore shared] sendResoldGiftNamed:gift[@"name"] toOwner:shop.ownerKind ownerId:shop.ownerId
			starCount:price text:@"" isPrivate:NO completion:^(NSString *receivedId, int64_t newPrice, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGGiftStoreViewController *me = weakSelf;
			UIViewController *from = weakPage;
			me.buying = NO;
			if (!me || !from)
				return;
			if (newPrice > 0)
				[TGAlertSheet showConfirm:error title:TGLocalized(@"Warning") action:TGLocalized(@"Buy") destructive:NO
								   inView:from.view onConfirm:^{ [weakSelf buy:gift price:newPrice from:weakPage]; }];
			else if (error)
				[TGAlertSheet showMessage:error title:nil inView:from.view];
			else
				TGGiftDone(from, me.shop, me.shop.ownerName ?: @"", price);
		});
	}];
}

@end

#pragma mark - every gift

@interface TGGiftShopViewController ()
@property (nonatomic, strong) NSArray *gifts;
@property (nonatomic, assign) BOOL collectibles;
@end

@implementation TGGiftShopViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindGallery;
	self.title = TGLocalized(@"Send a Gift");
	self.emptySubtitle = @"No Matching Gifts";
	[self showLoading];
	__weak typeof(self) weakSelf = self;
	[[TGStarsStore shared] availableGiftsWithCompletion:^(NSArray *gifts, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGGiftShopViewController *me = weakSelf;
			if (!me)
				return;
			[me hideEmpty];
			me.gifts = gifts;
			[me rebuildSections];
			if (!gifts.count)
				[TGAlertSheet showMessage:error.length ? error : TGLocalized(@"An error occurred.")
									title:TGLocalized(@"Send a Gift") inView:me.view];
		});
	}];
}

- (void)rebuildSections {
	if (!self.gifts.count)
		return;
	__weak typeof(self) weakSelf = self;
	BOOL channel = ![self.ownerKind isEqualToString:@"user"];
	NSArray *shown = TGGiftShopRows(self.gifts, self.collectibles, self.acceptedTypes);
	// An auctioned gift can only go to a person.
	if (channel)
		shown = [shown filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"isAuction = NO OR resaleCount > 0"]];
	NSMutableArray *rows = [NSMutableArray array];
	if (TGGiftShopRows(self.gifts, YES, self.acceptedTypes).count)
		[rows addObject:TGTabStripRow(@[
			@{@"title" : TGLocalized(@"All Gifts"), @"kind" : @"all"},
			@{@"title" : TGLocalized(@"Collectibles"), @"kind" : @"resale"},
		], self.collectibles ? @"resale" : @"all", ^(NSString *kind){
			weakSelf.collectibles = [kind isEqualToString:@"resale"];
			[weakSelf rebuildSections];
		})];
	[rows addObjectsFromArray:TGProfileGridRowModels(shown, kColumns, ^NSDictionary *(NSInteger index){
		NSDictionary *gift = shown[(NSUInteger)index];
		NSMutableDictionary *tile = [NSMutableDictionary dictionary];
		[tile setValue:gift[@"fileId"] forKey:TGGridItemStickerFileId];
		[tile setValue:gift[@"emoji"] forKey:TGGridItemEmoji];
		TGGiftTap tap = TGGiftTapFor(gift, channel);
		tile[TGGridItemCaption] = tap == TGGiftTapSoldOut ? TGLocalized(@"sold out")
				: tap == TGGiftTapAuction ? TGLocalized(@"auction")
				: tap == TGGiftTapStore ? [NSString stringWithFormat:@"\u2605 %@+", gift[@"minResaleStarCount"]]
				: [NSString stringWithFormat:@"\u2605 %@", gift[@"starCount"]];
		return tile;
	}, ^(NSInteger index){ [weakSelf openGift:shown[(NSUInteger)index]]; })];
	self.sections = @[TGSection(nil, nil, rows)];
	[self reloadRows];
}

- (void)openGift:(NSDictionary *)gift {
	switch (TGGiftTapFor(gift, ![self.ownerKind isEqualToString:@"user"])){
		case TGGiftTapSend: {
			TGGiftSendViewController *form = [[TGGiftSendViewController alloc] initWithStyle:UITableViewStyleGrouped];
			form.shop = self;
			form.gift = gift;
			[self.navigationController pushViewController:form animated:YES];
			break;
		}
		case TGGiftTapStore: {
			TGGiftStoreViewController *store = [[TGGiftStoreViewController alloc] initWithStyle:UITableViewStyleGrouped];
			store.shop = self;
			store.gift = gift;
			[self.navigationController pushViewController:store animated:YES];
			break;
		}
		case TGGiftTapLimit:
			[TGSnackbar showInView:self.view text:TGLocalizedPluralValue(@"You've already sent %@ of these gifts, and it's the limit.",
					@"You've already sent %@ of these gifts, and it's the limit.",
					[NSString stringWithFormat:@"%@", gift[@"userLimit"]], [gift[@"userLimit"] integerValue])
						   seconds:3 onCommit:nil];
			break;
		case TGGiftTapSoldOut:
			[TGSnackbar showInView:self.view text:TGLocalized(@"Sorry, this gift is sold out. Please choose another gift.")
						   seconds:3 onCommit:nil];
			break;
		case TGGiftTapAuction:
			[self.navigationController pushViewController:[[TGGiftAuctionViewController alloc]
					initWithAuctionId:gift[@"auctionId"] shop:self] animated:YES];
			break;
	}
}

@end
