#import "TGGiftCollectionPages.h"
#import "TGBarItem.h"
#import "TGPresent.h"
#import "TGProfileLogic.h"
#import "TGProfileStore.h"
#import "TGRows.h"

@interface TGGiftPickerViewController ()
@property (nonatomic, strong) NSMutableArray *gifts;
@property (nonatomic, strong) NSMutableArray *picked;   // in the order they were ticked
@property (nonatomic, copy) NSString *nextOffset;
@property (nonatomic, assign) BOOL loading;
@end

@implementation TGGiftPickerViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindPicker;
	self.title = @"Add Gifts";
	self.emptySubtitle = @"No Matching Gifts";
	self.gifts = [NSMutableArray array];
	self.picked = [NSMutableArray array];
	self.navigationItem.rightBarButtonItem = [TGBarItem itemWithRole:TGBarRoleDone
			target:self action:@selector(done)];
	self.navigationItem.rightBarButtonItem.enabled = NO;
	[self showLoading];
	[self loadFrom:@""];
}

- (void)loadFrom:(NSString *)offset {
	if (self.loading)
		return;
	self.loading = YES;
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] giftsForOwner:self.owner offset:offset
			completion:^(NSArray *gifts, NSString *nextOffset, NSInteger total){
		TGGiftPickerViewController *me = weakSelf;
		me.loading = NO;
		me.nextOffset = nextOffset;
		[me.gifts addObjectsFromArray:TGGiftsOutsideCollection(gifts, me.collectionId)];
		// A page of gifts that are all in already shows nothing to scroll.
		if (me.gifts.count < 12 && nextOffset.length)
			[me loadFrom:nextOffset];
		else
			[me hideEmpty];
		[me rebuildSections];
	}];
}

- (void)rebuildSections {
	__weak typeof(self) weakSelf = self;
	NSArray *rows = TGProfileGridRowModels(self.gifts, 3, ^NSDictionary *(NSInteger index){
		TGGiftPickerViewController *me = weakSelf;
		NSDictionary *gift = me.gifts[(NSUInteger)index];
		NSMutableDictionary *tile = me.tileForGift(gift);
		[tile removeObjectForKey:TGGridItemHold];
		tile[TGGridItemChecked] = @([me.picked containsObject:gift[@"receivedGiftId"] ?: @""]);
		return tile;
	}, ^(NSInteger index){
		TGGiftPickerViewController *me = weakSelf;
		NSString *giftId = me.gifts[(NSUInteger)index][@"receivedGiftId"];
		if (!giftId.length)
			return;
		if ([me.picked containsObject:giftId])
			[me.picked removeObject:giftId];
		else
			[me.picked addObject:giftId];
		me.navigationItem.rightBarButtonItem.enabled = me.picked.count > 0;
		[me rebuildSections];
	});
	self.sections = rows.count ? @[TGSection(nil, nil, rows)] : @[];
	[self reloadRows];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
	if (self.nextOffset.length && scrollView.contentSize.height - scrollView.contentOffset.y
			< 2 * scrollView.bounds.size.height)
		[self loadFrom:self.nextOffset];
}

- (void)done {
	void (^onDone)(NSArray *) = self.onDone;
	NSArray *picked = [self.picked copy];
	[TGPresent dismissModal:self];
	if (onDone)
		onDone(picked);
}

@end

@implementation TGGiftCollectionOrderViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindList;
	self.title = @"Reorder";
	[self rebuildSections];
	[self.tableView setEditing:YES animated:NO];
}

- (void)rebuildSections {
	__weak typeof(self) weakSelf = self;
	NSMutableArray *rows = [NSMutableArray array];
	for (NSDictionary *collection in self.collections){
		NSMutableDictionary *row = TGRow(TGKindPlain, collection[@"name"]);
		row[TGRowRawTitle] = @YES;
		row[TGRowCanMove] = @YES;
		row[TGRowMove] = ^(NSInteger from, NSInteger to){
			TGGiftCollectionOrderViewController *me = weakSelf;
			me.collections = TGProfileArrayMoving(me.collections, from, to);
			[me rebuildSections];
			if (me.onMove)
				me.onMove(me.collections);
		};
		[rows addObject:row];
	}
	self.sections = @[TGSection(nil, nil, rows)];
	[self reloadRows];
}

@end
