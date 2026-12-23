#import "TGGiftCraftViewController.h"
#import "TGAlertSheet.h"
#import "TGGiftActions.h"
#import "TGGiftShopParts.h"
#import "TGGiftViewController.h"
#import "TGGiftViewController+Actions.h"
#import "TGLocalization.h"
#import "TGProfileLogic.h"
#import "TGRows.h"
#import "TGStarsStore.h"
#import "TGStylePalette.h"
#import "TGUIFormat.h"

static const NSUInteger kCraftGiftsMax = 4;

static NSMutableDictionary *TGCraftTile(NSDictionary *gift) {
	NSMutableDictionary *tile = [NSMutableDictionary dictionary];
	// setValue takes a nil; the subscript raises on one in iOS 6.
	[tile setValue:gift[@"modelThumbFileId"] ?: gift[@"modelStickerFileId"] forKey:TGGridItemStickerFileId];
	if (gift[@"backdropCenterColor"])
		tile[TGGridItemColour] = TGColourFromRGB((uint32_t)[gift[@"backdropCenterColor"] intValue]);
	tile[TGGridItemCaption] = [NSString stringWithFormat:@"#%@ +%ld%%", gift[@"number"],
			(long)TGGiftCraftChance(@[gift])];
	return tile;
}

#pragma mark - choosing

@interface TGCraftSelectViewController : TGGridRowsViewController
@property (nonatomic, copy) NSArray *gifts;
@property (nonatomic, copy) void (^onPick)(NSDictionary *gift);
@end

@implementation TGCraftSelectViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindGallery;
	self.title = TGLocalized(@"Select Gifts");
	if (!self.gifts.count) {
		self.sections = @[TGSection(nil, nil, @[TGEmptyPaneRow([TGLocalized(@"You don't have other gifts\nfrom this collection")
				stringByReplacingOccurrencesOfString:@"\n" withString:@" "])])];
		return;
	}
	__weak typeof(self) weakSelf = self;
	NSArray *gifts = self.gifts;
	NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
	self.sections = @[TGSection(TGLocalized(@"Your Gifts"), nil, TGProfileGridRowModels(gifts, 3, ^NSDictionary *(NSInteger index){
		NSMutableDictionary *tile = TGCraftTile(gifts[(NSUInteger)index]);
		tile[TGGridItemEnabled] = @([gifts[(NSUInteger)index][@"craftDate"] doubleValue] <= now);
		return tile;
	}, ^(NSInteger index){
		NSDictionary *gift = gifts[(NSUInteger)index];
		TGCraftSelectViewController *me = weakSelf;
		if (!me || TGGiftCraftWaits(gift, me))
			return;
		me.onPick(gift);
		[me.navigationController popViewControllerAnimated:YES];
	}))];
}

@end

#pragma mark - the craft

@interface TGGiftCraftViewController ()
@property (nonatomic, strong) NSMutableArray *chosen;
@property (nonatomic, strong) NSArray *available;
@property (nonatomic, strong) NSArray *chances;
@property (nonatomic, assign) BOOL crafting;
@end

@implementation TGGiftCraftViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindForm;
	self.title = TGLocalized(@"Craft Gift");
	self.chosen = [NSMutableArray arrayWithObject:self.gift ?: @{}];
	[self rebuildSections];
	[self load];
}

- (void)load {
	__weak typeof(self) weakSelf = self;
	[[TGStarsStore shared] giftsForCraftingFromGift:[self.gift[@"giftId"] longLongValue] offset:@"" limit:100
			completion:^(NSArray *gifts, NSArray *chances, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGGiftCraftViewController *me = weakSelf;
			if (!me)
				return;
			if (error) {
				[TGAlertSheet showMessage:error title:nil inView:me.view];
				return;
			}
			me.available = gifts;
			me.chances = chances;
			// The page a gift was opened from may not carry its craft chance.
			for (NSUInteger i = 0; i < me.chosen.count; i++)
				for (NSDictionary *gift in gifts)
					if ([gift[@"receivedGiftId"] isEqual:me.chosen[i][@"receivedGiftId"]])
						me.chosen[i] = gift;
			[me rebuildSections];
		});
	}];
}

- (void)rebuildSections {
	__weak typeof(self) weakSelf = self;
	NSArray *chosen = [self.chosen copy];
	NSString *kind = self.gift[@"title"] ?: @"";
	NSString *about = TGGiftPlain([TGLocalizedKey(@"Gift.Craft.Description",
			@"Add up to **4 gifts** to craft new\n**$ %@**.\n\nIf crafting fails, all used gifts\nwill be lost.")
			stringByReplacingOccurrencesOfString:@"$ %@" withString:kind]);
	NSMutableArray *rows = [TGProfileGridRowModels(chosen, (NSInteger)kCraftGiftsMax, ^NSDictionary *(NSInteger index){
		return TGCraftTile(chosen[(NSUInteger)index]);
	}, ^(NSInteger index){
		// The first gift names the kind; the others leave with a tap.
		TGGiftCraftViewController *me = weakSelf;
		if (index == 0 || me.crafting)
			return;
		[me.chosen removeObjectAtIndex:(NSUInteger)index];
		[me rebuildSections];
	}) mutableCopy];
	if (chosen.count < kCraftGiftsMax && self.available)
		[rows addObject:TGAddRow(TGLocalized(@"Select Gifts"), ^{ [weakSelf choose]; })];
	NSString *chance = [TGLocalizedKey(@"Gift.Craft.Crafting.SuccessChance", @"%@% Success Chance")
			stringByReplacingOccurrencesOfString:@"%@"
			withString:[NSString stringWithFormat:@"%ld", (long)TGGiftCraftChance(chosen)]];
	NSString *kept = [TGGiftCraftAttributeLines(chosen, self.chances) componentsJoinedByString:@"\n"];
	NSMutableArray *sections = [NSMutableArray arrayWithObjects:
			TGSection(nil, nil, @[TGPageHeaderRow(nil, nil, about)]),
			TGSection(nil, kept.length ? kept : nil, rows), nil];
	if (self.available)
		[sections addObject:TGSection(nil, chance, @[TGActionRow(TGLocalizedFormat(@"Craft %@", kind),
				^{ [weakSelf craft]; })])];
	self.sections = sections;
	[self reloadRows];
}

- (void)choose {
	NSSet *used = [NSSet setWithArray:[self.chosen valueForKey:@"receivedGiftId"]];
	TGCraftSelectViewController *page = [[TGCraftSelectViewController alloc] init];
	page.gifts = [self.available filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:
			^BOOL(NSDictionary *gift, NSDictionary *bindings){ return ![used containsObject:gift[@"receivedGiftId"]]; }]];
	__weak typeof(self) weakSelf = self;
	page.onPick = ^(NSDictionary *gift){
		[weakSelf.chosen addObject:gift];
		[weakSelf rebuildSections];
	};
	[self.navigationController pushViewController:page animated:YES];
}

- (void)craft {
	if (self.crafting)
		return;
	self.crafting = YES;
	NSInteger used = (NSInteger)self.chosen.count;
	__weak typeof(self) weakSelf = self;
	[[TGStarsStore shared] craftGiftWithReceivedIds:[self.chosen valueForKey:@"receivedGiftId"]
			completion:^(NSDictionary *result, NSString *error){
		NSDictionary *outcome = error ? @{@"text" : error}
				: TGGiftCraftOutcome(result, used, [[NSDate date] timeIntervalSince1970]);
		dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf crafted:outcome]; });
	}];
}

- (void)crafted:(NSDictionary *)outcome {
	self.crafting = NO;
	UINavigationController *stack = self.navigationController;
	if (outcome[@"gift"]) {
		TGGiftsChanged();
		NSMutableArray *pages = [stack.viewControllers mutableCopy];
		[pages removeObject:self];
		[pages addObject:[[TGGiftViewController alloc] initWithGift:outcome[@"gift"]]];
		[stack setViewControllers:pages animated:YES];
		return;
	}
	NSString *text = outcome[@"text"];
	if (outcome[@"until"])
		text = TGGiftDayText(text, [outcome[@"until"] doubleValue]);
	if (![outcome[@"lost"] boolValue]) {
		[TGAlertSheet showMessage:text title:outcome[@"title"] inView:self.view];
		return;
	}
	TGGiftsChanged();
	UIView *host = stack.view;
	[stack popViewControllerAnimated:YES];
	[TGAlertSheet showMessage:text title:outcome[@"title"] inView:host];
}

@end
