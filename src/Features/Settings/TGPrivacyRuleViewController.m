//
// TGPrivacyRuleViewController.m - detail screen for a privacy rule with exception lists.
//
#import "TGPrivacyRuleViewController.h"
#import "TGUserPickerViewController.h"
#import "TGLocalization.h"
#import "TGAlertSheet.h"
#import "TGRows.h"
#import "TGSettingsStore.h"
#import "TGSettingsFormatting.h"
#import "TGSettingsPageModels.h"
#import "TGProfileStore.h"
#import "TGIcons.h"
#import "TGStyle.h"
#import "TGAvatarPicker.h"


@interface TGPrivacyRuleViewController ()
@property (nonatomic, copy) NSString *setting;
@property (nonatomic, copy) NSString *ruleTitle;
@property (nonatomic, copy) NSString *ruleType; // "everybody", "contacts", "nobody"
@property (nonatomic, strong) NSMutableArray *allowUserIds;
@property (nonatomic, strong) NSMutableArray *restrictUserIds;
@property (nonatomic, assign) BOOL allowsCategory;
@property (nonatomic, assign) BOOL loaded;
@property (nonatomic, assign) int64_t publicPhotoId;
@property (nonatomic, copy) NSString *p2pRuleType;
@property (nonatomic, assign) BOOL showReadDate;
@property (nonatomic, assign) BOOL readDateLoaded;
@property (nonatomic, assign) BOOL showGiftButton;
@property (nonatomic, strong) NSMutableDictionary *acceptedGiftTypes;
@end

@implementation TGPrivacyRuleViewController

- (instancetype)initWithSetting:(NSString *)setting title:(NSString *)title {
	self = [super init];
	if (self) {
		_setting = [setting copy];
		_ruleTitle = [title copy] ?: TGLocalized(@"Privacy");
		_ruleType = @"everybody";
		_allowUserIds = [NSMutableArray array];
		_restrictUserIds = [NSMutableArray array];
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindSettings;
	self.title = self.ruleTitle;
	self.acceptedGiftTypes = [@{
		@"unlimitedGifts" : @YES,
		@"limitedGifts" : @YES,
		@"upgradedGifts" : @YES,
		@"premiumSubscription" : @YES,
		@"giftsFromChannels" : @YES,
	} mutableCopy];
	[self loadDetails];
	[self loadPublicPhoto];
	[self loadExtraRuleSettings];
}

- (void)loadExtraRuleSettings {
	__weak typeof(self) weakSelf = self;
	if ([self.setting isEqualToString:@"AllowCalls"]){
		[[TGSettingsStore shared] privacyRule:@"AllowPeerToPeerCalls" completion:^(NSString *value){
			weakSelf.p2pRuleType = value;
			if (weakSelf.loaded)
				[weakSelf rebuildSections];
		}];
	} else if ([self.setting isEqualToString:@"ShowStatus"]){
		[[TGProfileStore shared] readDatePrivacySettingsWithCompletion:^(BOOL shown){
			weakSelf.showReadDate = shown;
			weakSelf.readDateLoaded = YES;
			if (weakSelf.loaded)
				[weakSelf rebuildSections];
		}];
	}
}

- (void)saveGiftSettings {
	__weak typeof(self) weakSelf = self;
	[[TGSettingsStore shared] setGiftSettingsShowGiftButton:self.showGiftButton
											  acceptedTypes:self.acceptedGiftTypes
												 completion:^(BOOL ok, NSString *error){
		if (!ok && error.length)
			[TGAlertSheet showMessage:error title:weakSelf.ruleTitle inView:weakSelf.view];
	}];
}

- (void)loadDetails {
	__weak typeof(self) weakSelf = self;
	[[TGSettingsStore shared] privacyRuleDetails:self.setting
							   completion:^(NSString *ruleType, NSArray *allowUserIds, NSArray *restrictUserIds, NSArray *categories){
		dispatch_async(dispatch_get_main_queue(), ^{
			weakSelf.ruleType = ruleType.length ? ruleType : @"everybody";
			weakSelf.allowUserIds = [NSMutableArray arrayWithArray:allowUserIds ?: @[]];
			weakSelf.restrictUserIds = [NSMutableArray arrayWithArray:restrictUserIds ?: @[]];
			weakSelf.allowsCategory = [categories containsObject:TGPrivacyExceptionCategory(weakSelf.setting) ?: @""];
			weakSelf.loaded = YES;
			[weakSelf rebuildSections];
		});
	}];
}

- (void)saveRule {
	__weak typeof(self) weakSelf = self;
	[[TGSettingsStore shared] setPrivacyRule:self.setting
								 type:self.ruleType
						 allowUserIds:self.allowUserIds
					  restrictUserIds:self.restrictUserIds
							 category:TGPrivacyExceptionCategory(self.setting)
							  allowed:self.allowsCategory
						   completion:^(BOOL ok, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			if (!ok) {
				[TGAlertSheet showMessage:(error ?: @"Failed to save privacy rule")
									title:weakSelf.ruleTitle inView:weakSelf.view];
			} else {
				if (weakSelf.onChanged) {
					weakSelf.onChanged(weakSelf.setting, weakSelf.ruleType);
				}
				[[NSNotificationCenter defaultCenter]
						postNotificationName:TGPrivacyRulesChangedNotification object:nil];
			}
		});
	}];
}

- (void)rebuildSections {
	__weak typeof(self) weakSelf = self;
	NSArray *keys = TGPrivacyRuleOptionKeys();
	NSArray *titles = TGPrivacyRuleOptionTitles();
	NSMutableArray *choiceRows = [NSMutableArray array];
	for (NSUInteger i = 0; i < keys.count; i++){
		NSString *key = keys[i];
		BOOL selected = [self.ruleType isEqualToString:key];
		[choiceRows addObject:TGCheckRow(titles[i], nil, selected, ^{
			[weakSelf chooseRuleType:key];
		})];
	}

	NSString *header = [NSString stringWithFormat:@"WHO CAN SEE MY %@",
			[self.ruleTitle uppercaseString]];
	NSMutableArray *exceptionRows = [NSMutableArray array];
	[exceptionRows addObject:TGOpenRow(TGLocalized(@"Always Allow"),
			TGPrivacyExceptionDetail(self.allowUserIds.count,
					self.allowsCategory ? TGPrivacyExceptionCategoryTitle(self.setting) : nil),
			^{ [weakSelf openExceptionsAllowing:YES]; })];
	[exceptionRows addObject:TGOpenRow(TGLocalized(@"Never Allow"),
			TGPrivacyExceptionDetail(self.restrictUserIds.count, nil),
			^{ [weakSelf openExceptionsAllowing:NO]; })];

	NSMutableArray *sections = [@[
		TGSection(header, TGPrivacyRuleFooterText(self.setting), choiceRows),
		TGSection(@"ADD EXCEPTIONS", nil, exceptionRows),
	] mutableCopy];
	// The photo page, once someone cannot see the real picture, offers the
	// public one for them (official's Set / Update / Remove Public Photo).
	if (TGPrivacyOffersPublicPhoto(self.setting, self.ruleType, self.restrictUserIds.count)){
		NSMutableArray *photoRows = [NSMutableArray array];
		[photoRows addObject:TGOpenRow(self.publicPhotoId ? TGLocalized(@"Update Public Photo")
				: TGLocalized(@"Set Public Photo"), nil, ^{ [weakSelf pickPublicPhoto]; })];
		if (self.publicPhotoId){
			NSMutableDictionary *remove = [TGOpenRow(TGLocalized(@"Remove Public Photo"), nil,
					^{ [weakSelf removePublicPhoto]; }) mutableCopy];
			remove[TGRowDestructive] = @YES;
			[photoRows addObject:remove];
		}
		[sections addObject:TGSection(nil, TGLocalized(@"You can upload a public photo for those who are restricted from viewing your real profile photo."), photoRows)];
	}
	if ([self.setting isEqualToString:@"AllowCalls"]){
		[sections addObject:TGSection(TGLocalized(@"PEER-TO-PEER"),
				TGLocalized(@"Peer-to-peer calls improve audio and video quality but reveal your IP address to the caller."),
				@[TGOpenRow(TGLocalized(@"Peer-to-Peer"), TGPrivacyLabel(self.p2pRuleType), ^{
					TGPrivacyRuleViewController *p2p = [[TGPrivacyRuleViewController alloc]
							initWithSetting:@"AllowPeerToPeerCalls" title:TGLocalized(@"Peer-to-Peer")];
					p2p.onChanged = ^(NSString *s, NSString *newType){
						(void)s;
						weakSelf.p2pRuleType = newType;
						[weakSelf rebuildSections];
					};
					p2p.hidesBottomBarWhenPushed = YES;
					[weakSelf.navigationController pushViewController:p2p animated:YES];
				})])];
	}
	if ([self.setting isEqualToString:@"ShowStatus"] && self.readDateLoaded){
		[sections addObject:TGSection(nil,
				TGLocalized(@"Hide the time when you read messages in private chats. You will also not see other users' read times unless you have Telegram Premium."),
				@[TGSwitchRow(TGLocalized(@"Hide Read Time"), !self.showReadDate, ^(BOOL hide){
					weakSelf.showReadDate = !hide;
					[[TGProfileStore shared] setReadDateShown:!hide completion:^(BOOL ok, NSString *err){
						if (!ok){
							weakSelf.showReadDate = hide;
							if (err.length)
								[TGAlertSheet showMessage:err title:weakSelf.ruleTitle inView:weakSelf.view];
							[weakSelf rebuildSections];
						}
					}];
				})])];
	}
	if ([self.setting isEqualToString:@"AutosaveGifts"]){
		[sections addObject:TGSection(nil,
				TGLocalized(@"Show a gift icon in the message input field so others can easily send you a gift."),
				@[TGSwitchRow(TGLocalized(@"Show Gift Button"), self.showGiftButton, ^(BOOL on){
					weakSelf.showGiftButton = on;
					[weakSelf saveGiftSettings];
				})])];
		NSArray *giftDefs = @[
			@[@"unlimitedGifts", @"Unlimited Gifts"],
			@[@"limitedGifts", @"Limited Gifts"],
			@[@"upgradedGifts", @"Upgraded Gifts"],
			@[@"premiumSubscription", @"Telegram Premium"],
			@[@"giftsFromChannels", @"Gifts from Channels"],
		];
		NSMutableArray *giftRows = [NSMutableArray array];
		for (NSArray *pair in giftDefs){
			NSString *key = pair[0];
			BOOL on = [self.acceptedGiftTypes[key] boolValue];
			[giftRows addObject:TGSwitchRow(TGLocalized(pair[1]), on, ^(BOOL val){
				weakSelf.acceptedGiftTypes[key] = @(val);
				[weakSelf saveGiftSettings];
			})];
		}
		[sections addObject:TGSection(TGLocalized(@"ACCEPTED GIFT TYPES"), nil, giftRows)];
	}
	self.sections = sections;
	[self reloadRows];
}

#pragma mark - actions

- (void)loadPublicPhoto {
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] publicPhotoIdWithCompletion:^(int64_t photoId){
		weakSelf.publicPhotoId = photoId;
		if (weakSelf.loaded)
			[weakSelf rebuildSections];
	}];
}

- (void)pickPublicPhoto {
	__weak typeof(self) weakSelf = self;
	[TGAvatarPicker pickFrom:self sourceView:nil onRemove:nil
					  onPick:^(NSString *path, UIImage *still){ [weakSelf setPublicPhoto:path]; }];
}

- (void)setPublicPhoto:(NSString *)path {
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] setPublicPhotoAtPath:path completion:^(BOOL ok){
		TGPrivacyRuleViewController *me = weakSelf;
		if (!me)
			return;
		[TGAlertSheet showMessage:ok ? TGLocalized(@"This photo will be shown to those who are restricted from viewing your main photo.")
								  : TGLocalized(@"An error occurred.")
							title:nil inView:me.view];
		[me loadPublicPhoto];
	}];
}

- (void)removePublicPhoto {
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] removePublicPhoto:self.publicPhotoId completion:^(BOOL ok){
		if (ok)
			[weakSelf loadPublicPhoto];
	}];
}

- (void)chooseRuleType:(NSString *)key {
	self.ruleType = key;
	[self rebuildSections];
	[self saveRule];
}

- (void)openExceptionsAllowing:(BOOL)allowing {
	NSArray *current = allowing ? self.allowUserIds : self.restrictUserIds;
	NSSet *currentSet = [NSSet setWithArray:current];
	TGUserPickerViewController *picker =
			[[TGUserPickerViewController alloc] initWithSelectedUserIds:currentSet
																  title:allowing
																		  ? TGLocalized(@"Always Allow")
																		  : TGLocalized(@"Never Allow")];
	__weak typeof(self) weakSelf = self;
	__weak TGUserPickerViewController *weakPicker = picker;
	if (allowing && TGPrivacyExceptionCategory(self.setting)){
		picker.categoryTitle = TGPrivacyExceptionCategoryTitle(self.setting);
		picker.categorySelected = self.allowsCategory;
	}
	picker.offersGroups = YES;
	picker.onDone = ^(NSSet *chosenIds){
		if (weakPicker.categoryTitle)
			weakSelf.allowsCategory = weakPicker.categorySelected;
		NSMutableArray *ids = [NSMutableArray arrayWithArray:chosenIds.allObjects];
		if (allowing)
			weakSelf.allowUserIds = ids;
		else
			weakSelf.restrictUserIds = ids;
		[weakSelf rebuildSections];
		[weakSelf saveRule];
	};
	picker.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:picker animated:YES];
}

@end
