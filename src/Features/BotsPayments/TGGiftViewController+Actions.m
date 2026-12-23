#import "TGGiftViewController+Actions.h"
#import "TGAlertSheet.h"
#import "TGBarItem.h"
#import "TGGiftActions.h"
#import "TGGiftCraftViewController.h"
#import "TGGiftFormViewControllers.h"
#import "TGGiftShopParts.h"
#import "TGLocalization.h"
#import "TGMessageStore.h"
#import "TGOptions.h"
#import "TGPeerStore.h"
#import "TGPresent.h"
#import "TGProfileStore.h"
#import "TGRows.h"
#import "TGSnackbar.h"
#import "TGStarsCheckout.h"
#import "TGStarsStore.h"
#import "TGUIFormat.h"
#import "TGUserPickerViewController.h"

NSString *const TGGiftsChangedNotification = @"TGGiftsChangedNotification";

void TGGiftsChanged(void) {
	[[NSNotificationCenter defaultCenter] postNotificationName:TGGiftsChangedNotification object:nil];
}

NSString *TGGiftDayText(NSString *text, NSTimeInterval date) {
	return TGGiftPlain([text stringByReplacingOccurrencesOfString:@"%@"
			withString:TGAppDate(date, NSDateFormatterLongStyle, NSDateFormatterShortStyle) ?: @""]);
}

BOOL TGGiftCraftWaits(NSDictionary *gift, UIViewController *page) {
	NSTimeInterval from = [gift[@"craftDate"] doubleValue];
	if (from <= [[NSDate date] timeIntervalSince1970])
		return NO;
	[TGAlertSheet showMessage:TGGiftDayText(TGLocalized(@"This gift will become available for crafting on **%@**."), from)
						title:TGLocalized(@"Crafting Unavailable") inView:page.view];
	return YES;
}

@implementation TGGiftViewController (Actions)

- (int64_t)myId {
	return [[TGProfileStore shared].me[@"id"] longLongValue];
}

- (NSString *)heldId {
	NSString *held = self.gift[@"receivedGiftId"];
	return [held isKindOfClass:NSString.class] && held.length ? held : nil;
}

- (NSString *)giftTitle {
	return [NSString stringWithFormat:@"%@ #%@", self.gift[@"title"] ?: @"", self.gift[@"number"] ?: @0];
}

- (void)say:(NSString *)text {
	[TGSnackbar showInView:self.view text:TGGiftPlain(text) seconds:2 onCommit:nil];
}

/// The end of every request: what went wrong, or `done` on the main queue.
- (void (^)(BOOL, NSString *))answer:(void (^)(TGGiftViewController *page))done {
	__weak typeof(self) weakSelf = self;
	return ^(BOOL ok, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGGiftViewController *me = weakSelf;
			if (!me)
				return;
			if (ok)
				done(me);
			else
				[TGAlertSheet showMessage:error.length ? error : TGLocalized(@"An error occurred.")
									title:nil inView:me.view];
		});
	};
}

/// Opens `page` in place of this one: the gift it showed is no more.
- (void)replaceWith:(UIViewController *)page {
	NSMutableArray *pages = [self.navigationController.viewControllers mutableCopy];
	[pages removeObject:self];
	if (page)
		[pages addObject:page];
	if (pages.count)
		[self.navigationController setViewControllers:pages animated:YES];
}

#pragma mark - on the profile

- (NSString *)visibilityText {
	if (![self heldId] || [self.gift[@"wasConverted"] boolValue])
		return nil;
	BOOL channel = TGGiftIsChannels(self.gift);
	if ([self.gift[@"isSaved"] boolValue])
		return channel ? TGLocalized(@"The item is visible in your channel's Gifts. [Hide >]()")
				: TGLocalized(@"The gift is visible on your Page. [Hide >]()");
	return channel ? TGLocalized(@"This item is hidden from visitors of your channel. [Show >]()")
			: TGLocalized(@"This gift is hidden. Only you can see it. [Show >]()");
}

- (void)toggleVisibility {
	BOOL show = ![self.gift[@"isSaved"] boolValue];
	BOOL channel = TGGiftIsChannels(self.gift);
	[[TGStarsStore shared] toggleGiftIsSaved:[self heldId] saved:show completion:[self answer:^(TGGiftViewController *me){
		[me changeGift:@{@"isSaved" : @(show)}];
		TGGiftsChanged();
		[me say:show ? (channel ? TGLocalized(@"The gift is now shown on the channel's Page.")
						: TGLocalized(@"The gift is now shown on your Page."))
				: (channel ? TGLocalized(@"The gift is removed from the channel's Page.")
						: TGLocalized(@"The gift is removed from your Page."))];
	}]];
}

#pragma mark - buttons

- (BOOL)wearing {
	int64_t emoji = [self.gift[@"modelEmojiId"] longLongValue];
	return emoji && [[TGProfileStore shared] emojiStatusIdForUser:[self myId]] == emoji;
}

- (NSArray *)ownerRows {
	__weak typeof(self) weakSelf = self;
	NSMutableArray *rows = [NSMutableArray array];
	NSString *upgraded = self.gift[@"upgradedReceivedGiftId"];
	if ([upgraded isKindOfClass:NSString.class] && upgraded.length)
		[rows addObject:TGActionRow(TGLocalized(@"View Upgraded Gift"), ^{ [weakSelf openUpgraded:upgraded]; })];
	if (![self heldId] || [self.gift[@"wasConverted"] boolValue] || rows.count)
		return rows;
	if ([self.gift[@"isCollectible"] boolValue]) {
		if ([self.gift[@"ownerUserId"] longLongValue] == [self myId])
			[rows addObject:TGActionRow([self wearing] ? TGLocalizedKey(@"Gift.View.Header.TakeOff", @"take off").capitalizedString
					: TGLocalizedKey(@"PeerInfo.Gifts.Context.Wear", @"Wear"), ^{ [weakSelf toggleWearing]; })];
		return rows;
	}
	if ([self.gift[@"canBeUpgraded"] boolValue])
		[rows addObject:TGActionRow([self.gift[@"prepaidUpgradeStarCount"] longLongValue] > 0
				? TGLocalized(@"Upgrade for Free") : TGLocalized(@"Upgrade"), ^{ [weakSelf openUpgrade]; })];
	int64_t stars = [self.gift[@"sellStarCount"] longLongValue];
	if (stars > 0)
		[rows addObject:TGActionRow(TGLocalizedFormat(@"Convert to %@", TGGiftStars(stars)), ^{ [weakSelf askToConvert]; })];
	return rows;
}

- (void)openUpgraded:(NSString *)receivedId {
	__weak typeof(self) weakSelf = self;
	[[TGStarsStore shared] receivedGift:receivedId completion:^(NSDictionary *gift, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGGiftViewController *me = weakSelf;
			if (gift)
				[me.navigationController pushViewController:[[TGGiftViewController alloc] initWithGift:gift] animated:YES];
			else if (me)
				[TGAlertSheet showMessage:error title:nil inView:me.view];
		});
	}];
}

- (void)toggleWearing {
	if ([self wearing]) {
		[[TGStarsStore shared] wearGift:nil completion:[self answer:^(TGGiftViewController *me){
			[me changeGift:@{}];
			[me say:TGLocalizedFormat(@"You took off %@", [me giftTitle])];
		}]];
		return;
	}
	if (![[TGPeerStore shared] peerForId:[self myId]].isPremium) {
		[self say:[[TGLocalized(@"Subscribe to [Telegram Premium]() to wear collectibles.")
				stringByReplacingOccurrencesOfString:@"]()" withString:@""]
				stringByReplacingOccurrencesOfString:@"[" withString:@""]];
		return;
	}
	[[TGStarsStore shared] wearGift:self.gift completion:[self answer:^(TGGiftViewController *me){
		[me changeGift:@{}];
		[me say:TGLocalizedFormat(@"You put on %@", [me giftTitle])];
	}]];
}

- (void)openUpgrade {
	TGGiftUpgradeViewController *page = [[TGGiftUpgradeViewController alloc] initWithPageKind:TGPageKindForm];
	page.gift = self.gift;
	__weak typeof(self) weakSelf = self;
	page.onUpgraded = ^(NSDictionary *gift){
		TGGiftViewController *me = weakSelf;
		TGGiftViewController *next = [[TGGiftViewController alloc] initWithGift:gift];
		UINavigationController *stack = me.navigationController;
		NSMutableArray *pages = [stack.viewControllers mutableCopy];
		[pages removeLastObject];
		[pages removeObject:me];
		[pages addObject:next];
		[stack setViewControllers:pages animated:YES];
		TGGiftsChanged();
		[TGSnackbar showInView:next.view text:TGLocalized(@"The gift is now collectible") seconds:3 onCommit:nil];
	};
	[self.navigationController pushViewController:page animated:YES];
}

- (void)askToConvert {
	int64_t stars = [self.gift[@"sellStarCount"] longLongValue];
	NSTimeInterval left = [self.gift[@"date"] doubleValue] + TGOptionInteger("gift_sell_period", 90 * 86400)
			- [[NSDate date] timeIntervalSince1970];
	NSInteger days = MAX((NSInteger)ceil(left / 86400), (NSInteger)1);
	int64_t from = [self.gift[@"senderUserId"] longLongValue];
	NSString *name = from ? [[TGMessageStore shared] nameForUserId:from] : nil;
	NSString *text = TGLocalizedFormat(@"Do you want to convert this gift from **%1$@** to **%2$@**?\n\nConversion is available for the next %3$@.\n\nThis will permanently destroy the gift.",
			name.length ? name : TGLocalized(@"Hidden Name"), TGGiftStars(stars),
			TGLocalizedPluralValue(@"%@ day", @"%@ days", [NSString stringWithFormat:@"%ld", (long)days], days));
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:TGGiftPlain(text) title:TGLocalized(@"Convert Gift to Stars") action:TGLocalized(@"Convert")
				  destructive:NO inView:self.view onConfirm:^{
		TGGiftViewController *page = weakSelf;
		[[TGStarsStore shared] sellGift:[page heldId] connection:@"" completion:[page answer:^(TGGiftViewController *me){
			UIView *host = me.navigationController.view;
			TGGiftsChanged();
			NSString *won = TGGiftIsChannels(me.gift)
					? TGLocalizedFormat(@"**%1$@** were sent to channel's balance.", TGGiftStars(stars))
					: TGLocalizedFormat(@"You received **%1$@** instead.", TGGiftStars(stars));
			[me replaceWith:nil];
			[TGSnackbar showInView:host text:TGGiftPlain(won) seconds:3 onCommit:nil];
		}]];
	}];
}

#pragma mark - the menu

- (void)updateMoreButton {
	if (!self.onBuy && TGGiftMenuKeys(self.gift, [self myId]).count)
		self.navigationItem.rightBarButtonItem = [TGBarItem itemWithRole:TGBarRoleMore target:self action:@selector(moreTapped)];
}

- (void)moreTapped {
	NSArray *keys = TGGiftMenuKeys(self.gift, [self myId]);
	NSDictionary *titles = @{
		@"copyLink" : TGLocalized(@"Copy Link"), @"share" : TGLocalized(@"Share"), @"craft" : TGLocalized(@"Craft"),
		@"offer" : TGLocalized(@"Offer to Buy"), @"theme" : TGLocalized(@"Set as Theme in..."),
		@"transfer" : TGLocalized(@"Transfer"), @"delete" : TGLocalized(@"Delete Gift"),
	};
	NSMutableArray *names = [NSMutableArray array];
	for (NSString *key in keys)
		[names addObject:titles[key]];
	NSUInteger red = [keys indexOfObject:@"delete"];
	NSArray *items = TGMenuItems(names, red == NSNotFound ? -1 : (NSInteger)red);
	__weak typeof(self) weakSelf = self;
	[TGPresent showMenu:items fromBarItem:self.navigationItem.rightBarButtonItem side:TGBarSideRight
		   onController:self onChoice:^(NSInteger index, NSString *title){
		if (index >= 0 && (NSUInteger)index < keys.count)
			[weakSelf run:keys[(NSUInteger)index]];
	}];
}

- (void)run:(NSString *)key {
	NSString *link = [@"https://t.me/nft/" stringByAppendingString:self.gift[@"giftName"] ?: @""];
	if ([key isEqualToString:@"copyLink"]) {
		[UIPasteboard generalPasteboard].string = link;
		[self say:TGLocalized(@"Link copied to clipboard.")];
	} else if ([key isEqualToString:@"share"])
		[TGPresent shareItems:@[[NSURL URLWithString:link]] from:self sourceView:self.view];
	else if ([key isEqualToString:@"craft"])
		[self craft];
	else if ([key isEqualToString:@"offer"]) {
		TGGiftOfferViewController *page = [[TGGiftOfferViewController alloc] initWithPageKind:TGPageKindForm];
		page.gift = self.gift;
		[self.navigationController pushViewController:page animated:YES];
	} else if ([key isEqualToString:@"theme"])
		[self pickPerson:^(TGGiftViewController *me, int64_t userId){ [me setThemeFor:userId]; }];
	else if ([key isEqualToString:@"transfer"])
		[self transfer];
	else
		[self askToDelete];
}

/// A gift hosted on Telegram but owned on the blockchain answers to Fragment.
- (BOOL)lockedByHost {
	if (![self.gift[@"hostUserId"] longLongValue] && ![self.gift[@"hostChatId"] longLongValue])
		return NO;
	NSString *link = [@"https://fragment.com/gift/" stringByAppendingString:[self.gift[@"giftName"] ?: @"" lowercaseString]];
	[TGAlertSheet showConfirm:TGLocalized(@"Transfer this gift to your Telegram account on Fragment to unlock this action.")
						title:TGLocalized(@"Action Locked") action:TGLocalized(@"Open Fragment") destructive:NO
					   inView:self.view onConfirm:^{ [[UIApplication sharedApplication] openURL:[NSURL URLWithString:link]]; }];
	return YES;
}

- (void)craft {
	if ([self lockedByHost])
		return;
	if ([self.gift[@"onBlockchain"] boolValue]) {
		[TGAlertSheet showMessage:TGLocalized(@"This gift can't be used as the first one in crafting because it has been recorded on the blockchain.")
							title:TGLocalized(@"Crafting Unavailable") inView:self.view];
		return;
	}
	if (TGGiftCraftWaits(self.gift, self))
		return;
	TGGiftCraftViewController *page = [[TGGiftCraftViewController alloc] initWithPageKind:TGPageKindForm];
	page.gift = self.gift;
	[self replaceWith:page];
}

- (void)pickPerson:(void (^)(TGGiftViewController *page, int64_t userId))picked {
	TGUserPickerViewController *picker = [[TGUserPickerViewController alloc] initWithSelectedUserIds:[NSSet set]
			title:TGLocalized(@"Select Contact")];
	picker.maxCount = 1;
	__weak typeof(self) weakSelf = self;
	picker.onDone = ^(NSSet *ids){
		int64_t userId = [ids.anyObject longLongValue];
		// The picker goes away after this call, and an alert put up under a
		// page still sliding is lost on iOS 6.
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
			TGGiftViewController *me = weakSelf;
			if (me && userId > 0)
				picked(me, userId);
		});
	};
	[self.navigationController pushViewController:picker animated:YES];
}

- (void)transfer {
	if ([self lockedByHost])
		return;
	NSTimeInterval from = [self.gift[@"nextTransferDate"] doubleValue];
	if (from > [[NSDate date] timeIntervalSince1970]) {
		[TGAlertSheet showMessage:TGGiftDayText(TGLocalized(@"You will be able to transfer this gift on %@."), from)
							title:TGLocalized(@"Try Later") inView:self.view];
		return;
	}
	[self pickPerson:^(TGGiftViewController *me, int64_t userId){ [me askToTransferTo:userId]; }];
}

- (void)askToTransferTo:(int64_t)userId {
	int64_t stars = [self.gift[@"transferStarCount"] longLongValue];
	NSString *name = [[TGMessageStore shared] nameForUserId:userId] ?: @"";
	NSString *title = [self giftTitle];
	NSString *text = stars > 0
			? TGLocalizedFormat(@"Dou you want to transfer ownership of **%1$@** to **%2$@** for **%3$@**?", title, name, TGGiftStars(stars))
			: TGLocalizedFormat(@"Dou you want to transfer ownership of **%1$@** to **%2$@**?", title, name);
	NSString *action = stars > 0 ? [NSString stringWithFormat:@"%@ %@", TGLocalized(@"Transfer for"), TGGiftStars(stars)]
			: TGLocalized(@"Transfer");
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:TGGiftPlain(text) title:TGLocalized(@"Confirm Transfer") action:action
				  destructive:NO inView:self.view onConfirm:^{
		TGGiftViewController *page = weakSelf;
		if (!page || [TGStarsCheckout askToBuyStarsFor:stars from:page
				because:TGLocalized(@"Buy Stars to transfer ownership of your unique collectible.")])
			return;
		[[TGStarsStore shared] transferGift:[page heldId] connection:@"" newOwnerKind:@"user" newOwnerId:userId
				starCount:stars completion:[page answer:^(TGGiftViewController *me){
			UIView *host = me.navigationController.view;
			TGGiftsChanged();
			[me replaceWith:nil];
			[TGSnackbar showInView:host text:TGGiftPlain(TGLocalizedFormat(
					@"You have successfully gifted **%1$@** to **%2$@**.", title, name)) seconds:3 onCommit:nil];
		}]];
	}];
}

- (void)setThemeFor:(int64_t)userId {
	int64_t used = [self.gift[@"themeChatId"] longLongValue];
	__weak typeof(self) weakSelf = self;
	void (^apply)(void) = ^{
		TGGiftViewController *page = weakSelf;
		[[TGStarsStore shared] setGiftTheme:page.gift[@"giftName"] forChat:userId completion:[page answer:^(TGGiftViewController *me){
			[me changeGift:@{@"themeChatId" : @(userId)}];
			[me say:TGLocalized(@"Done")];
		}]];
	};
	if (!used || used == userId) {
		apply();
		return;
	}
	NSString *text = TGLocalizedFormat(@"This gift is already your theme in the chat with **%@**. Remove it there and use it here instead?",
			[[TGMessageStore shared] titleForChat:used] ?: @"");
	[TGAlertSheet showConfirm:TGGiftPlain(text) title:nil action:TGLocalized(@"Yes") destructive:NO
					   inView:self.view onConfirm:apply];
}

- (void)askToDelete {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:TGLocalized(@"Do you want to delete this gift?\n\nIt will disappear from your profile and can't be restored.")
						title:TGLocalized(@"Delete Gift") action:TGLocalized(@"Delete") destructive:YES
					   inView:self.view onConfirm:^{
		TGGiftViewController *page = weakSelf;
		[[TGStarsStore shared] deleteGift:[page heldId] connection:@"" completion:[page answer:^(TGGiftViewController *me){
			UIView *host = me.navigationController.view;
			TGGiftsChanged();
			[me replaceWith:nil];
			[TGSnackbar showInView:host text:TGLocalized(@"Gift Deleted") seconds:3 onCommit:nil];
		}]];
	}];
}

@end
