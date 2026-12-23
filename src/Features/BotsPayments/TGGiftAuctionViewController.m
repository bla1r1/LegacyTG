#import "TGGiftAuctionViewController.h"
#import "TGBrowserViewController.h"
#import "TGAlertSheet.h"
#import "TGClientNotifications.h"
#import "TGUIFormat.h"
#import "TGGiftAuction.h"
#import "TGGiftShopParts.h"
#import "TGLocalization.h"
#import "TGMessageStore.h"
#import "TGObservers.h"
#import "TGProfileStore.h"
#import "TGRows.h"
#import "TGSnackbar.h"
#import "TGStarsCheckout.h"
#import "TGStarsStore.h"
#import "TGStickerStills.h"
#import "TGStyle.h"

static NSString *TGStarred(id count) {
	return [NSString stringWithFormat:@"\u2605 %lld", [count longLongValue]];
}

static NSTimeInterval TGNow(void) {
	return [[NSDate date] timeIntervalSince1970];
}

#pragma mark - items bought

@interface TGAuctionItemsViewController : TGRowsViewController
@property (nonatomic, copy) NSDictionary *auction;
@end

@implementation TGAuctionItemsViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindDetail;
	NSInteger count = [self.auction[@"acquired"] integerValue];
	self.title = TGLocalizedPluralValue(@"%@ Item Bought", @"%@ Items Bought", [@(count) description], count);
	[self showLoading];
	__weak typeof(self) weakSelf = self;
	[[TGStarsStore shared] giftAuctionAcquiredGiftsForGift:[self.auction[@"giftId"] longLongValue]
			completion:^(NSArray *gifts, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGAuctionItemsViewController *me = weakSelf;
			if (!me)
				return;
			[me hideEmpty];
			if (error)
				[TGAlertSheet showMessage:error title:nil inView:me.view];
			NSMutableArray *sections = [NSMutableArray array];
			for (NSDictionary *gift in gifts){
				int64_t to = [gift[@"receiverId"] longLongValue];
				NSString *name = to > 0 ? [[TGMessageStore shared] nameForUserId:to] : [[TGMessageStore shared] titleForChat:to];
				NSMutableArray *rows = [@[
					TGTapRow(TGLocalized(@"Recipient"), name ?: @"", nil),
					TGTapRow(TGLocalized(@"Date"), TGAppDate([gift[@"date"] doubleValue], NSDateFormatterMediumStyle,
							NSDateFormatterShortStyle), nil),
					TGTapRow(TGLocalized(@"Accepted Bid"), [NSString stringWithFormat:@"%@ (%@)", TGStarred(gift[@"starCount"]),
							TGLocalizedFormat(@"TOP %@", gift[@"roundPosition"])], nil),
				] mutableCopy];
				if ([gift[@"text"] length]){
					NSMutableDictionary *text = [TGTapRow(gift[@"text"], nil, nil) mutableCopy];
					text[TGRowTitleLines] = @0;
					text[TGRowRawTitle] = @YES;
					[rows addObject:text];
				}
				[sections addObject:TGSection(TGLocalizedFormat(@"Round #%@", gift[@"roundNumber"]), nil, rows)];
			}
			me.sections = sections;
			[me reloadRows];
		});
	}];
}

@end

#pragma mark - several auctions

@interface TGAuctionListViewController : TGRowsViewController
@end

@implementation TGAuctionListViewController

- (instancetype)initWithAuctions:(NSArray *)auctions {
	self = [super initWithStyle:UITableViewStyleGrouped];
	if (self){
		self.pageKind = TGPageKindList;
		self.title = TGLocalizedPluralValue(@"%@ Active Auction", @"%@ Active Auctions", [@(auctions.count) description],
				(NSInteger)auctions.count);
		NSMutableArray *rows = [NSMutableArray array];
		__weak typeof(self) weakSelf = self;
		for (NSDictionary *auction in auctions){
			TGGiftBidState state = TGGiftAuctionBidState(auction, TGNow());
			NSString *text = state == TGGiftBidEarly ? TGLocalized(@"You've placed an early bid")
					: state == TGGiftBidOutbid ? TGLocalizedFormat(@"Your bid **%@** is outbid", TGStarred(auction[@"bid"]))
					: TGLocalizedFormat(@"Your bid **%@** is ranked **#%@**", TGStarred(auction[@"bid"]),
							@(TGGiftAuctionPlace(auction[@"bids"], [auction[@"bid"] longLongValue], [auction[@"bidDate"] doubleValue], NULL)));
			[rows addObject:TGSubtitleOpenRow(auction[@"giftTitle"] ?: @"", TGGiftPlain(text), ^{
				[weakSelf.navigationController pushViewController:[TGGiftAuctionViewController screenForAuctions:@[auction]] animated:YES];
			})];
		}
		self.sections = @[TGSection(nil, nil, rows)];
	}
	return self;
}

@end

#pragma mark - one auction

@interface TGGiftAuctionViewController ()
@property (nonatomic, copy) NSString *auctionId;
@property (nonatomic, strong) TGGiftShopViewController *shop;
@property (nonatomic, copy) NSDictionary *auction;
@property (nonatomic, strong) UIImage *picture;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, copy) NSString *timerText;
@property (nonatomic, assign) BOOL bidding;
@property (nonatomic, assign) BOOL opened;
@end

@implementation TGGiftAuctionViewController

+ (UIViewController *)screenForAuctions:(NSArray *)auctions {
	if (auctions.count > 1)
		return [[TGAuctionListViewController alloc] initWithAuctions:auctions];
	NSDictionary *auction = auctions.firstObject;
	TGGiftAuctionViewController *page = [[self alloc] initWithAuctionId:auction[@"auctionId"] shop:nil];
	page.auction = auction;
	return page;
}

- (instancetype)initWithAuctionId:(NSString *)auctionId shop:(TGGiftShopViewController *)shop {
	self = [super initWithStyle:UITableViewStyleGrouped];
	if (self){
		_auctionId = [auctionId copy];
		_shop = shop;
		if (!shop){
			_shop = [[TGGiftShopViewController alloc] initWithStyle:UITableViewStyleGrouped];
			_shop.ownerKind = @"user";
			_shop.ownerId = [[TGProfileStore shared].me[@"id"] longLongValue];
			_shop.ownerName = [[TGMessageStore shared] nameForUserId:_shop.ownerId];
		}
		self.hidesBottomBarWhenPushed = YES;
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindDetail;
	self.title = TGLocalized(@"Gift Auction");
	__weak typeof(self) weakSelf = self;
	[TGObservers observe:TGGiftAuctionChangedNotification owner:self usingBlock:^(NSNotification *note){
		if ([note.object[@"giftId"] isEqual:weakSelf.auction[@"giftId"]])
			[weakSelf show:note.object];
	}];
	if (self.auction)
		[self show:self.auction];
	else
		[self showLoading];
	[self load];
}

- (void)load {
	__weak typeof(self) weakSelf = self;
	[[TGStarsStore shared] auctionById:self.auctionId completion:^(NSDictionary *auction, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGGiftAuctionViewController *me = weakSelf;
			[me hideEmpty];
			if (auction)
				[me show:auction];
			else if (me)
				[TGAlertSheet showMessage:error title:nil inView:me.view];
		});
	}];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	self.timer = [NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(tick) userInfo:nil repeats:YES];
	[self openForUpdates];
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	[self.timer invalidate];
	self.timer = nil;
	if (self.opened)
		[[TGStarsStore shared] closeGiftAuctionForGift:[self.auction[@"giftId"] longLongValue] completion:nil];
	self.opened = NO;
}

/// TDLib sends the changes of an auction only while it is told it is open.
- (void)openForUpdates {
	int64_t giftId = [self.auction[@"giftId"] longLongValue];
	if (self.opened || !self.timer || !giftId)
		return;
	self.opened = YES;
	[[TGStarsStore shared] openGiftAuctionForGift:giftId completion:nil];
}

- (void)tick {
	// The table only moves when the text does: once a minute until the last hour.
	NSString *text = [self clockText];
	if (self.auction && !(text == self.timerText || [text isEqualToString:self.timerText]))
		[self rebuildSections];
}

/// The auction's time left, and the round's while there is a bid to defend.
- (NSString *)clockText {
	NSTimeInterval now = TGNow();
	NSString *text = TGGiftAuctionTimer(self.auction, now);
	NSInteger round = (NSInteger)([self.auction[@"roundEnd"] doubleValue] - now);
	if (!text || !self.auction[@"bid"] || round <= 0 || now < [self.auction[@"startDate"] doubleValue])
		return text;
	BOOL last = [self.auction[@"round"] integerValue] >= [self.auction[@"totalRounds"] integerValue];
	NSString *clock = round >= 3600
			? [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)round / 3600, (long)round / 60 % 60, (long)round % 60]
			: [NSString stringWithFormat:@"%02ld:%02ld", (long)round / 60, (long)round % 60];
	return [NSString stringWithFormat:@"%@ %@", clock, last ? TGLocalized(@"until the end") : TGLocalized(@"until next round")];
}

- (void)show:(NSDictionary *)auction {
	self.auction = auction;
	__weak typeof(self) weakSelf = self;
	if (!self.picture)
		self.picture = [TGStickerStills stillOfFile:[auction[@"fileId"] integerValue] side:TGMetricGridStickerSide done:^(UIImage *image){
			weakSelf.picture = image;
			[weakSelf rebuildSections];
		}];
	[self openForUpdates];
	[self rebuildSections];
}

- (void)rebuildSections {
	NSDictionary *a = self.auction;
	NSTimeInterval now = TGNow();
	BOOL ended = TGGiftAuctionEnded(a, now), upcoming = now < [a[@"startDate"] doubleValue];
	__weak typeof(self) weakSelf = self;
	NSString *about = ended ? TGLocalized(@"Auction ended") : TGGiftPlain(TGLocalizedFormat(@"%@ are dropped to the top %@ by bid amount. [Learn more >]()",
			TGLocalizedPluralValue(@"%@ gift", @"%@ gifts", [a[@"giftsPerRound"] description] ?: @"", [a[@"giftsPerRound"] integerValue]),
			TGLocalizedPluralValue(@"%@ bidder", @"%@ bidders", [a[@"giftsPerRound"] description] ?: @"", [a[@"giftsPerRound"] integerValue])));
	NSRange link = [about rangeOfString:@"["];
	if (link.location != NSNotFound)
		about = [[about substringToIndex:link.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
	self.title = upcoming && !ended ? TGLocalized(@"Upcoming Auction") : TGLocalized(@"Gift Auction");
	NSMutableArray *sections = [NSMutableArray arrayWithObject:
			TGSection(nil, nil, @[TGPageHeaderRow(self.picture, a[@"giftTitle"], about)])];

	NSMutableArray *rows = [NSMutableArray array];
	for (NSArray *pair in TGGiftAuctionTable(a, now)){
		id value = pair[1];
		if ([value isKindOfClass:NSNumber.class])
			value = TGAppDate([value doubleValue], NSDateFormatterMediumStyle, NSDateFormatterShortStyle);
		NSMutableDictionary *row = [TGTapRow(pair[0], value, nil) mutableCopy];
		row[TGRowDetailLines] = @3;
		[rows addObject:row];
	}
	[sections addObject:TGSection(nil, nil, rows)];

	TGGiftBidState state = TGGiftAuctionBidState(a, now);
	if (state != TGGiftBidNone && !ended){
		BOOL rough = NO;
		NSInteger place = TGGiftAuctionPlace(a[@"bids"], [a[@"bid"] longLongValue], [a[@"bidDate"] doubleValue], &rough);
		NSString *title = state == TGGiftBidEarly ? TGLocalized(@"You've placed an early bid")
				: state == TGGiftBidOutbid ? TGLocalized(@"You've been outbid") : TGLocalized(@"You're winning");
		[sections addObject:TGSection(title, nil, @[TGTapRow(TGLocalized(@"your bid"),
				[NSString stringWithFormat:@"%@  #%ld%@", TGStarred(a[@"bid"]), (long)place, rough ? @"+" : @""], nil)])];
	}
	NSArray *top = a[@"topBidders"];
	if (top.count && !ended){
		NSMutableArray *leaders = [NSMutableArray array];
		for (NSUInteger i = 0; i < top.count; i++){
			NSDictionary *level = nil;
			for (NSDictionary *bid in a[@"bids"])
				if ([bid[@"place"] integerValue] == (NSInteger)i + 1)
					level = bid;
			NSMutableDictionary *row = TGPeerRow(top[i], [[TGMessageStore shared] nameForUserId:[top[i] longLongValue]] ?: @"",
					level ? TGStarred(level[@"stars"]) : nil, nil);
			row[TGRowAvatarUser] = top[i];
			[leaders addObject:row];
		}
		[sections addObject:TGSection(TGLocalizedFormat(@"Top 3 of %@ Winners", a[@"giftsPerRound"]), nil, leaders)];
	}

	NSMutableArray *more = [NSMutableArray array];
	NSInteger bought = [a[@"acquired"] integerValue];
	if (bought > 0)
		[more addObject:TGOpenRow([NSString stringWithFormat:@"%ld %@", (long)bought,
				TGLocalizedPluralValue(@"item bought", @"items bought", @"", bought)], nil, ^{
			TGAuctionItemsViewController *items = [[TGAuctionItemsViewController alloc] initWithStyle:UITableViewStyleGrouped];
			items.auction = weakSelf.auction;
			[weakSelf.navigationController pushViewController:items animated:YES];
		})];
	if ([a[@"onTelegram"] integerValue] > 0)
		[more addObject:TGOpenRow([NSString stringWithFormat:@"%@ %@", a[@"onTelegram"], TGLocalized(@"for sale on Telegram")], nil, ^{
			TGGiftStoreViewController *store = [[TGGiftStoreViewController alloc] initWithStyle:UITableViewStyleGrouped];
			store.shop = weakSelf.shop;
			store.gift = @{@"id" : weakSelf.auction[@"giftId"], @"title" : weakSelf.auction[@"giftTitle"] ?: @""};
			[weakSelf.navigationController pushViewController:store animated:YES];
		})];
	if ([a[@"onFragment"] integerValue] > 0 && [a[@"fragmentUrl"] length])
		[more addObject:TGOpenRow([NSString stringWithFormat:@"%@ %@", a[@"onFragment"], TGLocalized(@"for sale on Fragment")], nil, ^{
			[TGBrowserViewController openURL:[NSURL URLWithString:weakSelf.auction[@"fragmentUrl"]] from:weakSelf];
		})];
	if (more.count)
		[sections addObject:TGSection(nil, nil, more)];

	self.timerText = [self clockText];
	if (!ended)
		[sections addObject:TGSection(nil, self.timerText, @[TGActionRow(state != TGGiftBidNone ? TGLocalized(@"Raise Bid")
				: upcoming ? TGLocalized(@"Place an Early Bid") : TGLocalized(@"Join Auction"), ^{ [weakSelf join]; })])];
	self.sections = sections;
	[self reloadRows];
}

#pragma mark - bidding

- (void)join {
	__weak typeof(self) weakSelf = self;
	int64_t to = [self.auction[@"bidOwnerId"] longLongValue], shopTo = self.shop.ownerId;
	if (!self.auction[@"bid"]){
		[self openForm];
		return;
	}
	if (to == shopTo || !to){
		[self askAmountWithText:nil hidesName:NO isNew:NO from:self];
		return;
	}
	int64_t myId = [[TGProfileStore shared].me[@"id"] longLongValue];
	NSString *old = [[TGMessageStore shared] nameForUserId:to] ?: @"", *new = self.shop.ownerName ?: @"";
	NSString *text = to == myId ? TGLocalizedFormat(@"The current recipient of this gift is you. Change to **%@**?", new)
			: shopTo == myId ? TGLocalizedFormat(@"The current recipient of this gift is **%@**. Change to yourself?", old)
			: TGLocalizedFormat(@"The current recipient of this gift is **%@**. Change to **%@**?", old, new);
	[TGAlertSheet showConfirm:TGGiftPlain(text) title:TGLocalized(@"Change Recipient") action:TGLocalized(@"Change")
				  destructive:NO inView:self.view onConfirm:^{ [weakSelf openForm]; }];
}

- (void)openForm {
	__weak typeof(self) weakSelf = self;
	TGGiftSendViewController *form = [[TGGiftSendViewController alloc] initWithStyle:UITableViewStyleGrouped];
	form.shop = self.shop;
	form.gift = @{@"id" : self.auction[@"giftId"], @"title" : self.auction[@"giftTitle"] ?: @"", @"fileId" : self.auction[@"fileId"] ?: @0};
	form.onBid = ^(TGGiftSendViewController *page, NSString *text, BOOL hidesName){
		[weakSelf askAmountWithText:text hidesName:hidesName isNew:YES from:page];
	};
	[self.navigationController pushViewController:form animated:YES];
}

- (void)askAmountWithText:(NSString *)text hidesName:(BOOL)hidesName isNew:(BOOL)isNew from:(UIViewController *)page {
	NSDictionary *a = self.auction;
	int64_t least = a[@"bid"] ? [a[@"nextBid"] longLongValue] : [a[@"minBid"] longLongValue];
	__weak typeof(self) weakSelf = self;
	__weak UIViewController *weakPage = page;
	NSString *message = [NSString stringWithFormat:@"%@: %@\n\n%@", TGLocalized(@"minimum bid"), TGStarred(@(least)),
			TGLocalizedFormat(@"If you fall below the top %@, your bid will roll over to the next drop.", a[@"giftsPerRound"])];
	[TGAlertSheet showInput:TGLocalized(@"Place a Custom Bid") message:message placeholder:TGLocalized(@"Amount")
					   text:[NSString stringWithFormat:@"%lld", (long long)least] action:TGLocalized(@"Place a Bid")
					 inView:page.view onSubmit:^(NSString *value){
		TGGiftAuctionViewController *me = weakSelf;
		UIViewController *from = weakPage;
		int64_t stars = [value longLongValue];
		if (!me || !from || me.bidding)
			return;
		if (stars < least){
			NSString *amount = TGLocalizedPluralValue(@"%@ Star", @"%@ Stars", [NSString stringWithFormat:@"%lld", (long long)least], (NSInteger)least);
			[TGSnackbar showInView:from.view text:a[@"bid"]
					? TGLocalizedFormat(@"Add at least %@ to increase your bid.", TGGiftStars(least - [a[@"bid"] longLongValue]))
					: [NSString stringWithFormat:@"%@: %@", TGLocalized(@"minimum bid"), amount] seconds:3 onCommit:nil];
			return;
		}
		// A returned bid gave its Stars back.
		int64_t held = [a[@"bidReturned"] boolValue] ? 0 : [a[@"bid"] longLongValue];
		if ([TGStarsCheckout askToBuyStarsFor:stars - held from:from
				because:TGGiftPlain(TGLocalizedFormat(@"Buy Stars to send **%@** gifts that can be kept on the profile or converted to Stars.", me.shop.ownerName ?: @""))])
			return;
		[me bid:stars text:text hidesName:hidesName isNew:isNew from:from];
	}];
}

- (void)bid:(int64_t)stars text:(NSString *)text hidesName:(BOOL)hidesName isNew:(BOOL)isNew from:(UIViewController *)page {
	self.bidding = YES;
	int64_t giftId = [self.auction[@"giftId"] longLongValue];
	__weak typeof(self) weakSelf = self;
	__weak UIViewController *weakPage = page;
	void (^done)(BOOL, NSString *) = ^(BOOL ok, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGGiftAuctionViewController *me = weakSelf;
			UIViewController *from = weakPage;
			me.bidding = NO;
			if (!me || !from)
				return;
			if (!ok){
				[TGAlertSheet showMessage:error.length ? error : TGLocalized(@"An error occurred. Please try again.") title:nil inView:from.view];
				return;
			}
			if (from != me)
				[me.navigationController popToViewController:me animated:YES];
			[me load];
			[TGSnackbar showInView:me.view text:isNew ? TGLocalized(@"Your bid has been placed") : TGLocalized(@"Your bid has been increased")
						   seconds:3 onCommit:nil];
		});
	};
	if (isNew)
		[[TGStarsStore shared] placeGiftAuctionBidForGift:giftId starCount:stars userId:self.shop.ownerId text:text
												isPrivate:hidesName completion:done];
	else
		[[TGStarsStore shared] increaseGiftAuctionBidForGift:giftId starCount:stars completion:done];
}

@end
