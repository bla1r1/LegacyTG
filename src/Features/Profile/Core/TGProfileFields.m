//
// TGProfileFields.m - the profile card's fields that fetch or open something
// of their own: the phone menu, the secret chat's key, the business map, the
// balance, live stories and the gift worn as a status.
//
#import "TGWebAppAccess.h"
#import "TGBrowserViewController.h"
#import "TGChatListStore.h"
#import "TGWebAppLauncher.h"
#import "TGProfileViewControllerInternal.h"
#import "TGProfileStore.h"
#import "TGMessageStore.h"
#import "TGStarsStore.h"
#import "TGStoryStore.h"
#import "TGDevStore.h"
#import "TGProfileLogic.h"
#import "TGProfileHeaderView.h"
#import "TGContactsStore.h"
#import "TGUserPickerViewController.h"
#import "TGChatParityModel.h"
#import "TGGroupLogic.h"
#import "TGCapabilities.h"
#import "TGCallViewController.h"
#import "TGGiftViewController.h"
#import "TGMemberListViewController.h"
#import "TGGroupSettingsViewController.h"
#import "TGGroupSettingsViewControllerInternal.h"
#import "TGStoryViewerViewController.h"
#import "TGRows.h"
#import "TGStyle.h"
#import "TGIcons.h"
#import "TGAlertSheet.h"
#import "TGProfileViewController+Tier2.h"
#import "TGPresent.h"
#import "TGLocalization.h"

@implementation TGProfileViewController (TGProfileFields)

- (void)rebuildDetails {
	self.details = self.userId
			? [self fullDetailsRowsWithBio:self.bioText birthday:self.birthdayText]
			: [self groupDetailsRows];
	[self reloadTableDebounced];
}

#pragma mark - phone

/// PeerInfoScreenOpenPhone.swift: the ways to call, then copying. A +888
/// number has no line to dial; its tap opens the number on Fragment.
- (void)phoneTapped {
	NSString *phone = [@"+" stringByAppendingString:[TGStripPhoneFormatting(self.phoneNumber)
			stringByReplacingOccurrencesOfString:@"+" withString:@""]];
	NSString *shown = TGFormatPhoneNumber(phone);
	if (TGProfilePhoneIsAnonymous(phone)){
		[[TGStarsStore shared] collectibleItemInfoForKind:@"phoneNumber" value:phone
				completion:^(NSDictionary *info, NSString *error){
			NSString *url = [info[@"url"] length] ? info[@"url"] : @"https://fragment.com/numbers";
			dispatch_async(dispatch_get_main_queue(), ^{
				[TGBrowserViewController openURL:[NSURL URLWithString:url] from:self];
			});
		}];
		return;
	}
	NSMutableArray *titles = [NSMutableArray array];
	if (!self.isOwnProfile){
		if (self.canCall || self.hasPrivateCalls)
			[titles addObject:@"Telegram Call"];
		if (self.canCall && self.canVideoCall && [TGCapabilities canEncodeVideoCall])
			[titles addObject:@"Telegram Video Call"];
		[titles addObject:@"Phone Call"];
	}
	[titles addObject:@"Copy Number"];
	__weak typeof(self) weakSelf = self;
	[TGPresent showMenuTitles:titles destructiveIndex:-1 fromView:nil onController:self
					 onChoice:^(NSInteger index){
		TGProfileViewController *me = weakSelf;
		if (!me || index < 0 || index >= (NSInteger)titles.count)
			return;
		NSString *picked = titles[(NSUInteger)index];
		if ([picked isEqualToString:@"Copy Number"])
			[me copyDetailValue:shown];
		else if ([picked isEqualToString:@"Phone Call"])
			[[UIApplication sharedApplication] openURL:
					[NSURL URLWithString:[@"tel:" stringByAppendingString:phone]]];
		else
			[TGCallViewController presentForUserId:me.userId name:me.name outgoing:YES
					video:[picked isEqualToString:@"Telegram Video Call"]];
	}];
}

#pragma mark - Mini App

/// There is no Mini App host on these systems: the app's page opens in the
/// browser, as every other Mini App link does. The address carries this
/// account's signed identity, so the terms are asked first.
- (void)openMainWebApp {
	[TGWebAppLauncher openMainAppOfBot:self.userId name:self.name chat:self.chatId
						startParameter:nil mode:@"fullSize" from:self];
}

#pragma mark - bot

- (void)setBotAccess:(NSString *)kind on:(BOOL)on {
	TGSetWebAppAccess([TGChatListStore activeAccountSlot], self.userId, kind, on);
	[self rebuildDetails];
}

- (void)setBotEmojiStatusAccessOn:(BOOL)on {
	__weak typeof(self) weakSelf = self;
	[[TGDevStore shared] setBotCanManageEmojiStatus:on forBot:self.userId completion:^(BOOL ok, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGProfileViewController *me = weakSelf;
			if (!me)
				return;
			me.botEmojiStatusAccess = @(ok ? on : !on);
			[me rebuildDetails];
			if (!ok)
				[TGAlertSheet showMessage:error.length ? error : TGLocalized(@"An error occurred.")
									title:nil inView:me.view];
		});
	}];
}

/// BotInvite.SelectUsers: the owner ticks up to ten contacts and the bot may
/// write to them.
- (void)inviteToBotTapped {
	TGUserPickerViewController *picker = [[TGUserPickerViewController alloc]
			initWithSelectedUserIds:nil title:TGLocalized(@"Invite to Bot")];
	picker.maxCount = 10;
	picker.maxCountText = TGLocalized(@"You can invite up to 10 users at a time.");
	picker.hidesBottomBarWhenPushed = YES;
	__weak typeof(self) weakSelf = self;
	picker.onDone = ^(NSSet *userIds){
		TGProfileViewController *profile = weakSelf;
		if (!profile || !userIds.count)
			return;
		[[TGContactsStore shared] inviteUsers:userIds.allObjects toBot:profile.userId
				completion:^(NSString *error){
			TGProfileViewController *me = weakSelf;
			if (!me)
				return;
			NSInteger count = (NSInteger)userIds.count;
			[TGAlertSheet showMessage:error ?: TGLocalizedPluralValue(@"The invitation has been sent.",
					@"%@ invitations have been sent.", [NSString stringWithFormat:@"%ld", (long)count], count)
								title:nil inView:me.view];
		}];
	};
	[self.navigationController pushViewController:picker animated:YES];
}

- (void)openManagerBot {
	if (!self.managerBotId)
		return;
	TGProfileViewController *bot = [[TGProfileViewController alloc] initWithChatId:self.managerBotId
			userId:self.managerBotId title:self.managerBotName];
	bot.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:bot animated:YES];
}

#pragma mark - channel administration

- (TGMemberListViewController *)memberListTitled:(NSString *)title {
	TGMemberListViewController *list = [[TGMemberListViewController alloc] init];
	list.chatId = self.chatId;
	list.listTitle = TGLocalized(title);
	list.hidesBottomBarWhenPushed = YES;
	return list;
}

- (void)openAdministrators {
	TGMemberListViewController *list = [self memberListTitled:@"Administrators"];
	list.administratorsOnly = YES;
	[TGPresent openController:list from:self];
}

- (void)openSubscribers {
	TGMemberListViewController *list = [self memberListTitled:@"Subscribers"];
	list.pagesMembers = YES;
	[TGPresent openController:list from:self];
}

- (void)openJoinRequests {
	TGGroupSettingsViewController *settings = [[TGGroupSettingsViewController alloc] init];
	settings.chatId = self.chatId;
	settings.chatTitle = self.name;
	settings.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:settings animated:YES];
	// The requests are a sheet over the settings, which has to be on screen.
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)),
			dispatch_get_main_queue(), ^{ [settings showJoinRequests]; });
}

#pragma mark - the reaction this profile was opened from

- (NSDictionary *)reactionSender {
	return @{@"@type" : @"messageSenderUser", @"user_id" : @(self.userId)};
}

- (void)deleteSourceReaction {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:nil title:nil action:@"Delete Reaction" destructive:YES
					   inView:self.view onConfirm:^{
		TGProfileViewController *me = weakSelf;
		[[TGMessageStore shared] deleteReactionsOfSender:[me reactionSender]
				ofMessage:[me.sourceReaction[@"messageId"] longLongValue]
				   inChat:[me.sourceReaction[@"chatId"] longLongValue]];
		[me.navigationController popViewControllerAnimated:YES];
	}];
}

- (void)reportSourceReaction {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:@[TGLocalizedKey(@"ReportPeer.ReportReaction.BanAndReport", @"Ban and Report"),
								TGLocalizedKey(@"ReportPeer.ReportReaction.Report", @"Report Reaction")]
						title:nil
					  message:TGLocalizedKey(@"ReportPeer.ReportReaction.Text", @"Are you sure you want to report reactions from this user?")
			 destructiveIndex:0 inView:self.view onChoice:^(NSInteger index){
		TGProfileViewController *me = weakSelf;
		if (!me || index < 0)
			return;
		if (index == 0)
			[[TGProfileStore shared] setUser:me.userId blocked:YES completion:^(BOOL ok){
				weakSelf.blocked = ok;
			}];
		[[TGMessageStore shared] reportReactionBySender:[me reactionSender]
				ofMessage:[me.sourceReaction[@"messageId"] longLongValue]
				   inChat:[me.sourceReaction[@"chatId"] longLongValue] completion:^(BOOL ok){
			TGProfileViewController *again = weakSelf;
			if (again)
				[TGAlertSheet showMessage:ok
						? TGLocalizedKey(@"Report.Succeed", @"Telegram moderators will study your report. Thank you!")
						: TGLocalized(@"An error occurred.") title:nil inView:again.view];
		}];
	}];
}

#pragma mark - secret chat key

- (UIImage *)encryptionKeyPictureWithSide:(CGFloat)side {
	static const NSUInteger kKeyGrid = 12;
	CGFloat cell = side / kKeyGrid;
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), YES, 0);
	NSArray *cells = TGSecretKeyCells(self.encryptionKeyHash);
	for (NSUInteger i = 0; i < cells.count; i++){
		[TGColourSecretKey([cells[i] integerValue]) setFill];
		UIRectFill(CGRectMake((i % kKeyGrid) * cell, (i / kKeyGrid) * cell, ceilf(cell), ceilf(cell)));
	}
	UIImage *picture = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return picture;
}

/// Only a secret chat's id differs from its person's.
- (void)loadEncryptionKey {
	if (self.encryptionKeyHash || !self.userId || !self.chatId || self.chatId == self.userId)
		return;
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] secretChatIdForChat:self.chatId completion:^(NSInteger secretChatId, int64_t userId){
		if (!secretChatId)
			return;
		[[TGMessageStore shared] secretChatKeyHash:secretChatId completion:^(NSData *keyHash){
			dispatch_async(dispatch_get_main_queue(), ^{
				TGProfileViewController *me = weakSelf;
				if (!me || !keyHash.length)
					return;
				me.encryptionKeyHash = keyHash;
				[me rebuildDetails];
			});
		}];
	}];
}

- (void)openEncryptionKey {
	if (!self.encryptionKeyHash)
		return;
	NSString *who = self.name ?: @"";
	NSString *text = [NSString stringWithFormat:@"%@\n\n%@", TGSecretKeyHex(self.encryptionKeyHash),
			TGLocalizedFormat(@"This image and text were derived from the encryption key for this secret chat with %1$@.\n\n If they look the same on %2$@'s device, end-to-end encryption is guaranteed.\n\nLearn more at telegram.org", who, who)];
	TGRowsViewController *page = [[TGRowsViewController alloc] init];
	page.title = TGLocalized(@"Encryption Key");
	page.sections = @[TGSection(nil, nil, @[TGPageHeaderRow(
			[self encryptionKeyPictureWithSide:TGMetricBotKeyboardHeight], nil, text)])];
	page.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:page animated:YES];
}

#pragma mark - business address

/// Official's 90 x 90 map beside the address (PeerInfoScreenAddressItem).
- (void)loadBusinessMap {
	NSDictionary *where = [self.businessInfo[@"location"] isKindOfClass:NSDictionary.class]
			? self.businessInfo[@"location"] : nil;
	NSDictionary *point = [where[@"location"] isKindOfClass:NSDictionary.class]
			? where[@"location"] : nil;
	if (self.businessMapImage || !point)
		return;
	CGFloat side = TGMetricRow - TGMetricPad;
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] mapThumbnailForLatitude:[point[@"latitude"] doubleValue]
			longitude:[point[@"longitude"] doubleValue] width:90 height:90
			inChat:self.chatId completion:^(NSString *path){
		UIImage *map = path.length ? [TGIcons decodedImageAtPath:path
				fittingSize:CGSizeMake(side, side) fill:YES
				scale:[UIScreen mainScreen].scale] : nil;
		if (!map)
			return;
		dispatch_async(dispatch_get_main_queue(), ^{
			weakSelf.businessMapImage = map;
			[weakSelf reloadTableDebounced];
		});
	}];
}

#pragma mark - balance

- (void)loadBalanceWithTon:(BOOL)ton stars:(BOOL)stars {
	__weak typeof(self) weakSelf = self;
	void (^show)(void) = ^{
		TGProfileViewController *me = weakSelf;
		NSString *text = TGProfileBalanceText(me.tonRevenue, me.starsRevenue);
		if (!me || [text isEqualToString:me.balanceText ?: @""])
			return;
		me.balanceText = text;
		[me rebuildDetails];
	};
	BOOL dark = [[TGTheme shared] isDark];
	if (ton)
		[[TGStarsStore shared] chatRevenueStatisticsForChat:self.chatId dark:dark
				completion:^(NSDictionary *answer, NSString *error){
			dispatch_async(dispatch_get_main_queue(), ^{
				weakSelf.tonRevenue = answer;
				show();
			});
		}];
	if (stars)
		[[TGStarsStore shared] starRevenueStatisticsForOwner:(self.userId ? @"user" : @"chat")
				ownerId:(self.userId ?: self.chatId) dark:dark
				completion:^(NSDictionary *answer, NSString *error){
			dispatch_async(dispatch_get_main_queue(), ^{
				weakSelf.starsRevenue = answer;
				show();
			});
		}];
}

#pragma mark - header

- (void)loadActiveStories {
	int64_t posterId = self.userId ?: self.chatId;
	if (!posterId || [self showsSavedMessages])
		return;
	__weak typeof(self) weakSelf = self;
	[[TGStoryStore shared] activeStoryRowForChat:posterId completion:^(NSDictionary *row){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGProfileViewController *me = weakSelf;
			if (!me || (!row && !me.activeStories))
				return;
			me.activeStories = row;
			[me buildHeader];
		});
	}];
}

- (void)openActiveStories {
	NSMutableArray *ids = [NSMutableArray array];
	for (NSDictionary *info in self.activeStories[@"stories"])
		if ([info[@"storyId"] isKindOfClass:NSNumber.class])
			[ids addObject:info[@"storyId"]];
	if (!ids.count)
		return;
	TGStoryViewerViewController *viewer = [[TGStoryViewerViewController alloc]
			initWithChatId:[self.activeStories[@"chatId"] longLongValue]
					 title:self.name ?: TGLocalized(@"Stories") stories:ids startIndex:0
				 canManage:[self.activeStories[@"isOwn"] boolValue]];
	UINavigationController *nav = [TGPresent presentModal:viewer kind:TGModalBare from:self];
	nav.navigationBar.barStyle = UIBarStyleBlack;
	nav.navigationBar.translucent = YES;
}

- (void)openGift:(NSDictionary *)gift {
	TGGiftViewController *page = [[TGGiftViewController alloc] initWithGift:gift];
	page.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:page animated:YES];
}

/// Ours opens the status picker and a collectible its own page. Any other mark
/// says what it is: official's Premium page starts with the same sentence, and
/// the rest of that page sells Premium, which this app cannot.
- (void)emojiStatusTapped {
	if (self.isOwnProfile){
		[self runTier2Action:@"Emoji Status"];
		return;
	}
	NSString *giftName = TGProfileStatusGiftName(self.coverRecord);
	if (!giftName.length){
		NSString *text = self.emojiStatusId
				? TGLocalizedFormat(@"This is %1$@'s current status.", self.name ?: @"")
				: [TGLocalizedFormat(@"[%@]() is a subscriber\nof Telegram Premium", self.name ?: @"")
						stringByReplacingOccurrencesOfString:@"]()" withString:@""];
		if ([text hasPrefix:@"["])
			text = [text substringFromIndex:1];
		[TGAlertSheet showMessage:text title:nil inView:self.view];
		return;
	}
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] giftNamed:giftName completion:^(NSDictionary *gift){
		dispatch_async(dispatch_get_main_queue(), ^{
			if (gift)
				[weakSelf openGift:gift];
		});
	}];
}

@end
