//
// TGProfileGiftCollections.m - making, naming, filling and ordering the gift
// collections of your own profile or a channel you run.
//
#import "TGProfileViewController.h"
#import "TGProfileViewControllerInternal.h"
#import "TGAlertSheet.h"
#import "TGGiftCollectionPages.h"
#import "TGGroupLogic.h"
#import "TGLocalization.h"
#import "TGPresent.h"
#import "TGProfileLogic.h"
#import "TGSnackbar.h"
#import "TGStarsStore.h"

static const NSInteger kCollectionNameLength = 12;
static const NSUInteger kCollectionLimit = 6;

@implementation TGProfileViewController (GiftCollections)

- (BOOL)managesGifts {
	return self.isOwnProfile || (self.isChannel && self.canManage);
}

- (NSString *)giftOwnerKind {
	return self.userId ? @"user" : @"chat";
}

- (int64_t)giftOwnerId {
	return self.userId ?: self.chatId;
}

- (NSDictionary *)giftCollectionWithId:(NSInteger)collectionId {
	for (NSDictionary *collection in self.giftCollections)
		if ([collection[@"id"] integerValue] == collectionId)
			return collection;
	return nil;
}

- (void)loadGiftCollections {
	__weak typeof(self) weakSelf = self;
	[[TGStarsStore shared] giftCollectionsForOwner:[self giftOwnerKind] ownerId:[self giftOwnerId]
			completion:^(NSArray *collections, NSString *error){
		if (error.length)
			return;
		weakSelf.giftCollections = collections;
		[weakSelf rebuildSections];
	}];
}

/// Nil when the change went through; a refusal is Telegram's own sentence.
- (BOOL)giftChangeFailed:(NSString *)error {
	if (!error.length)
		return NO;
	[TGAlertSheet showMessage:error title:nil inView:self.view];
	return YES;
}

- (void)askCollectionName:(NSString *)name then:(void (^)(NSString *name))then {
	[TGAlertSheet showInput:@"Create a New Collection"
					message:(name ? nil : @"Choose a name for your collection and start adding your gifts there.")
				placeholder:@"Title" text:name action:(name ? @"Save" : @"Create")
					 inView:self.view onSubmit:^(NSString *text){
		NSString *title = TGGiftCollectionName(text, kCollectionNameLength);
		if (title.length)
			then(title);
	}];
}

- (void)createGiftCollectionWithGift:(NSDictionary *)gift {
	if (self.giftCollections.count >= kCollectionLimit){
		[TGAlertSheet showMessage:@"Please remove one of the existing collections to add a new one."
							title:@"Limit Reached" inView:self.view];
		return;
	}
	NSString *giftId = gift[@"receivedGiftId"];
	__weak typeof(self) weakSelf = self;
	[self askCollectionName:nil then:^(NSString *name){
		TGProfileViewController *me = weakSelf;
		[[TGStarsStore shared] createGiftCollection:name giftIds:(giftId.length ? @[giftId] : @[])
				owner:[me giftOwnerKind] ownerId:[me giftOwnerId]
				completion:^(NSInteger collectionId, NSString *error){
			if ([weakSelf giftChangeFailed:error])
				return;
			[weakSelf loadGiftCollections];
			if (giftId.length)
				[weakSelf giftsChangedIn:collectionId];
			else
				[weakSelf showGroup:collectionId ofKind:@"gifts"];
		}];
	}];
}

/// The gifts carry the collections they are in, so both lists are read again.
- (void)giftsChangedIn:(NSInteger)collectionId {
	[self.loadedMediaKinds removeObject:@"gifts"];
	[self fetchMediaForKind:@"gifts"];
	if (self.giftCollectionId == collectionId)
		[self showGroup:collectionId ofKind:@"gifts"];
}

- (void)addGiftsToCollection:(NSInteger)collectionId {
	TGGiftPickerViewController *picker = [[TGGiftPickerViewController alloc] init];
	picker.owner = [self giftOwnerSenderId];
	picker.collectionId = collectionId;
	__weak typeof(self) weakSelf = self;
	picker.tileForGift = ^NSMutableDictionary *(NSDictionary *gift){
		return [[weakSelf giftTileForItem:gift] mutableCopy] ?: [NSMutableDictionary dictionary];
	};
	picker.onDone = ^(NSArray *giftIds){
		[weakSelf setGifts:giftIds inCollection:collectionId added:YES toast:nil];
	};
	self.giftPicker = picker;
	[TGPresent presentModal:picker kind:TGModalForm from:self];
}

- (void)setGifts:(NSArray *)giftIds inCollection:(NSInteger)collectionId added:(BOOL)added
		   toast:(NSString *)toast {
	__weak typeof(self) weakSelf = self;
	[[TGStarsStore shared] setGifts:giftIds inCollection:collectionId added:added
			owner:[self giftOwnerKind] ownerId:[self giftOwnerId] completion:^(NSString *error){
		TGProfileViewController *me = weakSelf;
		if (!me || [me giftChangeFailed:error])
			return;
		[me loadGiftCollections];
		[me giftsChangedIn:collectionId];
		if (toast)
			[TGSnackbar showInView:me.view text:toast seconds:2 onCommit:nil];
	}];
}

#pragma mark - menus

- (void)giftCollectionHeld:(NSInteger)collectionId {
	NSDictionary *collection = [self giftCollectionWithId:collectionId];
	if (!collection)
		return;
	NSMutableArray *titles = [NSMutableArray array];
	if ([self managesGifts])
		[titles addObjectsFromArray:@[@"Add Gifts", @"Rename"]];
	if (self.username.length)
		[titles addObject:@"Share"];
	if ([self managesGifts]){
		if (self.giftCollections.count > 1)
			[titles addObject:@"Reorder"];
		[titles addObject:@"Delete Collection"];
	}
	if (!titles.count)
		return;
	__weak typeof(self) weakSelf = self;
	[TGPresent showMenuTitles:titles
			 destructiveIndex:([self managesGifts] ? (NSInteger)titles.count - 1 : -1)
					 fromView:nil onController:self onChoice:^(NSInteger index){
		TGProfileViewController *me = weakSelf;
		NSString *title = titles[(NSUInteger)index];
		if ([title isEqualToString:@"Add Gifts"])
			[me addGiftsToCollection:collectionId];
		else if ([title isEqualToString:@"Rename"])
			[me renameGiftCollection:collection];
		else if ([title isEqualToString:@"Share"])
			[TGPresent shareItems:@[[NSString stringWithFormat:@"https://t.me/%@/c/%ld",
					me.username, (long)collectionId]] from:me sourceView:nil];
		else if ([title isEqualToString:@"Reorder"])
			[me reorderGiftCollections];
		else
			[me deleteGiftCollection:collectionId];
	}];
}

- (void)renameGiftCollection:(NSDictionary *)collection {
	__weak typeof(self) weakSelf = self;
	[self askCollectionName:collection[@"name"] then:^(NSString *name){
		TGProfileViewController *me = weakSelf;
		[[TGStarsStore shared] renameGiftCollection:[collection[@"id"] integerValue] to:name
				owner:[me giftOwnerKind] ownerId:[me giftOwnerId] completion:^(NSString *error){
			if (![weakSelf giftChangeFailed:error])
				[weakSelf loadGiftCollections];
		}];
	}];
}

- (void)reorderGiftCollections {
	TGGiftCollectionOrderViewController *order = [[TGGiftCollectionOrderViewController alloc] init];
	order.collections = self.giftCollections;
	__weak typeof(self) weakSelf = self;
	order.onMove = ^(NSArray *collections){
		TGProfileViewController *me = weakSelf;
		me.giftCollections = collections;
		[me rebuildSections];
		[[TGStarsStore shared] reorderGiftCollections:[collections valueForKey:@"id"]
				owner:[me giftOwnerKind] ownerId:[me giftOwnerId] completion:^(NSString *error){
			if ([weakSelf giftChangeFailed:error])
				[weakSelf loadGiftCollections];
		}];
	};
	[TGPresent presentModal:order kind:TGModalInfo from:self];
}

- (void)deleteGiftCollection:(NSInteger)collectionId {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:@"This will remove the collection." title:nil action:@"Remove"
				  destructive:YES inView:self.view onConfirm:^{
		TGProfileViewController *me = weakSelf;
		[[TGStarsStore shared] deleteGiftCollection:collectionId owner:[me giftOwnerKind]
				ownerId:[me giftOwnerId] completion:^(NSString *error){
			if ([weakSelf giftChangeFailed:error])
				return;
			if (weakSelf.giftCollectionId == collectionId)
				[weakSelf showGroup:0 ofKind:@"gifts"];
			[weakSelf loadGiftCollections];
		}];
	}];
}

- (void)giftHeld:(NSDictionary *)gift {
	if (![self managesGifts] || ![gift[@"receivedGiftId"] length])
		return;
	NSInteger current = self.giftCollectionId;
	NSMutableArray *titles = [NSMutableArray arrayWithObject:@"Add to Collection"];
	if (current)
		[titles addObject:@"Remove from Collection"];
	__weak typeof(self) weakSelf = self;
	[TGPresent showMenuTitles:titles destructiveIndex:-1 fromView:nil onController:self
					 onChoice:^(NSInteger index){
		if (index == 0){
			[weakSelf chooseCollectionForGift:gift];
			return;
		}
		[weakSelf toggleGift:gift inCollection:[weakSelf giftCollectionWithId:current] added:NO];
	}];
}

- (void)chooseCollectionForGift:(NSDictionary *)gift {
	NSMutableArray *titles = [NSMutableArray arrayWithObject:TGLocalized(@"New Collection")];
	NSArray *collections = self.giftCollections ?: @[];
	NSArray *inside = gift[@"collectionIds"] ?: @[];
	for (NSDictionary *collection in collections)
		[titles addObject:([inside containsObject:collection[@"id"]]
				? [@"✓ " stringByAppendingString:collection[@"name"] ?: @""] : collection[@"name"] ?: @"")];
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:titles title:@"Add to Collection" destructiveIndex:-1 inView:self.view
					 onChoice:^(NSInteger index){
		if (index <= 0){
			if (index == 0)
				[weakSelf createGiftCollectionWithGift:gift];
			return;
		}
		NSDictionary *collection = collections[(NSUInteger)index - 1];
		[weakSelf toggleGift:gift inCollection:collection added:![inside containsObject:collection[@"id"]]];
	}];
}

- (void)toggleGift:(NSDictionary *)gift inCollection:(NSDictionary *)collection added:(BOOL)added {
	if (!collection)
		return;
	NSString *toast = TGStripBoldMarkers(TGLocalizedFormat(added
			? @"The gift has been added to **%@**." : @"The gift has been removed from **%@**.",
			collection[@"name"] ?: @""));
	[self setGifts:@[gift[@"receivedGiftId"]] inCollection:[collection[@"id"] integerValue]
			 added:added toast:toast];
}

@end
