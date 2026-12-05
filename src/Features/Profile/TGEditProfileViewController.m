#import "TGEditProfileViewController.h"
#import "TGProfileLogic.h"
#import "TGProfileStore.h"
#import "TGTheme.h"
#import "TGIcons.h"
#import "TGStyle.h"
#import "TGAlertSheet.h"
#import "TGLocalization.h"
#import "TGUsernameSettingsViewController.h"
#import "TGProfileAppearanceViewController.h"
#import "TGProfilePhotosViewController.h"
#import "TGRows.h"
#import "TGBarItem.h"
#import "TGPresent.h"
#import "TGAvatarPicker.h"
#import "TGPrivacyRuleViewController.h"
#import "TGAccountStore.h"
#import "TGContactsStore.h"
#import "TGAvatarFill.h"
#import "TGBirthdayPicker.h"
#import "TGChangePhoneFlow.h"
#import "TGChatAutomationViewController.h"
#import "TGPersonalChannelViewController.h"
#import "TGProfileSupport.h"
#import "TGSnackbar.h"

// Your own profile turned into its form: photo, names, bio and birthday with who
// sees them, then the account rows.

typedef void (^TGEditRequest)(void (^completion)(BOOL ok, NSString *error));

@interface TGEditProfileViewController ()
@property (nonatomic, copy) NSString *firstText;
@property (nonatomic, copy) NSString *lastText;
@property (nonatomic, copy) NSString *bioText;
@property (nonatomic, assign) NSInteger bioLengthMax;
@property (nonatomic, assign) BOOL bioEdited;
@property (nonatomic, assign) BOOL firstEdited;
@property (nonatomic, assign) BOOL lastEdited;
@property (nonatomic, assign) BOOL userInfoLoaded;
@property (nonatomic, assign) BOOL waitingForProfile;
@property (nonatomic, copy) NSString *originalFirst;
@property (nonatomic, copy) NSString *originalLast;
@property (nonatomic, copy) NSString *originalBio;
@property (nonatomic, strong) UIImage *photoImage;
@property (nonatomic, assign) NSInteger birthDay;
@property (nonatomic, assign) NSInteger birthMonth;
@property (nonatomic, assign) NSInteger birthYear;
@property (nonatomic, assign) BOOL birthdayChanged;
@property (nonatomic, copy) NSString *birthdayPrivacy;
@property (nonatomic, copy) NSString *bioPrivacy;
@property (nonatomic, assign) int64_t photoId;
@property (nonatomic, assign) BOOL uploading;
@property (nonatomic, assign) int64_t channelId;
@property (nonatomic, strong) NSArray *channels;        // the ones a profile can show
@property (nonatomic, strong) UIImage *colourDiscs;
@property (nonatomic, copy) NSString *botName;          // Chat Automation's "@bot"
@property (nonatomic, copy) NSString *username;
@property (nonatomic, copy) NSString *phoneNumber;
@property (nonatomic, strong) TGBirthdayPicker *birthdayPicker;   // while its row is unfolded
@property (nonatomic, assign) BOOL saving;
@end

@implementation TGEditProfileViewController

- (instancetype)init {
	return [super init];
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindForm;
	self.title = @"";
	[self applyTheme];

	self.navigationItem.leftBarButtonItem = [TGBarItem itemWithRole:TGBarRoleCancel
			target:self action:@selector(cancel)];
	self.navigationItem.rightBarButtonItem = [TGBarItem itemWithRole:TGBarRoleDone
			target:self action:@selector(save)];

	NSDictionary *me = [TGProfileStore shared].me;
	self.firstText = me[@"first_name"] ?: @"";
	self.lastText = me[@"last_name"] ?: @"";
	self.firstEdited = NO;
	self.lastEdited = NO;
	self.originalFirst = self.firstText;
	self.originalLast = self.lastText;
	self.originalBio = @"";
	self.bioText = @"";
	self.username = me[@"username"] ?: @"";
	self.phoneNumber = me[@"phone"] ?: @"";
	[self rebuildSections];

	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] request:@{
		@"@type"   : @"getUserFullInfo",
		@"user_id" : me[@"id"] ?: @0,
	} completion:^(NSDictionary *full){
		id raw = full[@"bio"];
		NSString *bio = [raw isKindOfClass:NSDictionary.class] ? raw[@"text"] : raw;
		if (![bio isKindOfClass:NSString.class])
			bio = @"";
		weakSelf.originalBio = bio;
		NSDictionary *photo = [full[@"photo"] isKindOfClass:NSDictionary.class] ? full[@"photo"] : nil;
		weakSelf.photoId = [photo[@"id"] longLongValue];
		weakSelf.channelId = [full[@"personal_chat_id"] longLongValue];
		if (!weakSelf.bioEdited)
			weakSelf.bioText = bio;
		[weakSelf rebuildSections];
		[weakSelf reloadRows];
	}];

	[[TGProfileStore shared] suitablePersonalChatsWithCompletion:^(NSArray *chats){
		weakSelf.channels = chats;
		[weakSelf rebuildSections];
		[weakSelf reloadRows];
	}];

	[[TGProfileStore shared] myBirthdayWithCompletion:^(NSInteger day, NSInteger month,
												 NSInteger year){
		weakSelf.birthDay = day;
		weakSelf.birthMonth = month;
		weakSelf.birthYear = year;
		[weakSelf rebuildSections];
		[weakSelf reloadRows];
	}];

	[[TGProfileStore shared] bioLengthMaxWithCompletion:^(NSInteger max){
		weakSelf.bioLengthMax = max;
		[weakSelf rebuildSections];
		[weakSelf reloadRows];
	}];

	[self loadPrivacy];
}

/// Both rules, again after their page closes: the lines under the fields say
/// what is in force now.
- (void)loadPrivacy {
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] privacyRule:@"ShowBio" completion:^(NSString *value){
		weakSelf.bioPrivacy = value;
		[weakSelf rebuildSections];
		[weakSelf reloadRows];
	}];
	[[TGProfileStore shared] privacyRule:@"ShowBirthdate" completion:^(NSString *value){
		weakSelf.birthdayPrivacy = value;
		[weakSelf rebuildSections];
		[weakSelf reloadRows];
	}];
}

- (void)openPrivacy:(NSString *)setting title:(NSString *)title {
	TGPrivacyRuleViewController *page = [[TGPrivacyRuleViewController alloc]
			initWithSetting:setting title:title];
	__weak typeof(self) weakSelf = self;
	page.onChanged = ^(NSString *changed, NSString *rule){ [weakSelf loadPrivacy]; };
	[TGPresent openController:page from:self];
}

#pragma mark - rows

- (void)rebuildSections {
	NSDictionary *me = [TGProfileStore shared].me;
	__weak typeof(self) weakSelf = self;
	NSMutableArray *sections = [NSMutableArray array];

	// The picture: the initials stand in until the photo download answers.
	NSString *name = [me[@"first_name"] length] ? me[@"first_name"] : @"?";
	NSNumber *fileId = [[TGProfileStore shared] photoFileIdForUserId:
			[me[@"id"] longLongValue]];
	NSMutableDictionary *photo = TGRow(TGKindPhoto, @"");
	photo[TGRowImage] = self.photoImage ?: [TGIcons avatarWithInitials:
			[TGIcons initialsForTitle:name]
			size:TGMetricProfileAvatar
			colourId:[me[@"id"] longLongValue]];
	photo[TGRowAccessoryTitle] = fileId ? @"Change Photo" : @"Set Photo";
	photo[TGRowBusy] = @(self.uploading);
	photo[TGRowAccessoryTap] = ^{
		[weakSelf changePhoto];
	};
	if (fileId && !self.photoImage){
		NSInteger value = fileId.integerValue;
		photo[TGRowImageLoader] = ^(UIImageView *view){
			[[TGProfileStore shared] downloadFile:value
								   priority:TGDownloadPriorityAvatar
								 completion:^(NSString *path){
				[TGIcons loadImageAtPath:path into:view];
			}];
		};
	}
	[sections addObject:TGSection(nil, nil, @[photo])];

	NSMutableDictionary *first = TGFieldRow(@"First Name", self.firstText,
			^(NSString *text){
		weakSelf.firstText = text;
		weakSelf.firstEdited = YES;
	});
	first[TGRowFieldIdentifier] = @"first";
	first[TGRowFieldReturnKey] = @(UIReturnKeyNext);
	first[TGRowFieldReturn] = ^{
		[weakSelf focusFieldWithIdentifier:@"last"];
	};
	NSMutableDictionary *last = TGFieldRow(@"Last Name", self.lastText,
			^(NSString *text){
		weakSelf.lastText = text;
		weakSelf.lastEdited = YES;
	});
	last[TGRowFieldIdentifier] = @"last";
	last[TGRowFieldReturn] = ^{
		[weakSelf.view endEditing:YES];
	};
	// Official SettingsUI: no header over the names, the hint as a footer.
	[sections addObject:TGSection(nil,
			@"Enter your name and add an optional profile photo or video.", @[first, last])];

	NSMutableDictionary *bio = TGMultilineFieldRow(@"Bio", self.bioText,
			^(NSString *text){
		weakSelf.bioText = text;
		weakSelf.bioEdited = YES;
	});
	bio[TGRowFieldIdentifier] = @"bio";
	if (self.bioLengthMax > 0)
		bio[TGRowFieldMaxLength] = @(self.bioLengthMax);
	[sections addObject:TGSectionWithFooterLink(nil,
			TGProfilePrivacyLine(@"bio", self.bioText.length ? self.bioPrivacy : nil), @[bio],
			^{ [weakSelf openPrivacy:@"ShowBio" title:@"Bio"]; })];

	NSMutableDictionary *birthday = [TGTapRow(@"Date of Birth", [self birthdayText] ?: TGLocalized(@"Add"),
			^{ [weakSelf toggleBirthday]; }) mutableCopy];
	NSMutableArray *birthdayRows = [NSMutableArray arrayWithObject:birthday];
	if (self.birthdayPicker){
		birthday[TGRowDetailColour] = [[TGTheme shared] accentColour];
		NSMutableDictionary *wheels = TGRow(TGKindHost, @"");
		wheels[TGRowView] = self.birthdayPicker;
		// The separator is part of the cell, and a picker a point short drops to
		// its next smaller size.
		wheels[TGRowHeight] = @(TGMetricPickerHeight + TGMetricBorderThick);
		[birthdayRows addObject:wheels];
	}
	if (self.birthDay > 0)
		[birthdayRows addObject:TGRedRow(@"Remove Date of Birth", ^{ [weakSelf clearBirthday]; })];
	[sections addObject:TGSectionWithFooterLink(nil,
			TGProfilePrivacyLine(@"birthday", self.birthdayPrivacy), birthdayRows,
			^{ [weakSelf openPrivacy:@"ShowBirthdate" title:@"Birthday"]; })];

	// The order is official's settingsEditingItems; Photo History is ours, the
	// page where an old picture is made the main one again or deleted.
	NSMutableArray *account = [NSMutableArray array];
	if (self.phoneNumber.length){
		// On two lines: side by side neither fits 320 points.
		NSMutableDictionary *phone = [TGSubtitleOpenRow(@"Change Number",
				TGFormatPhoneNumber([@"+" stringByAppendingString:self.phoneNumber]), ^{
			[TGChangePhoneFlow startFrom:weakSelf changed:^{ [weakSelf loadUserInfo]; }];
		}) mutableCopy];
		phone[TGRowRawDetail] = @YES;
		[account addObject:phone];
	}
	[account addObject:TGOpenRow(@"Username",
			self.username.length ? [@"@" stringByAppendingString:self.username] : nil,
			^{ [weakSelf openUsernames]; })];
	NSMutableDictionary *colour = [TGOpenRow(@"Your Color", nil, ^{
		[TGPresent openController:[[TGProfileAppearanceViewController alloc] init] from:weakSelf];
	}) mutableCopy];
	if (self.colourDiscs)
		colour[TGRowTrailingImage] = self.colourDiscs;
	[account addObject:colour];
	// Nothing to show and nothing to choose from: no row.
	if (self.channelId || self.channels.count){
		NSString *title = self.channelId ? [[TGProfileStore shared] titleForChat:self.channelId] : nil;
		NSMutableDictionary *channel = [TGOpenRow(@"Channel", title ?: TGLocalized(@"Add"),
				^{ [weakSelf choosePersonalChannel]; }) mutableCopy];
		channel[TGRowRawDetail] = @YES;
		[account addObject:channel];
	}
	if (fileId)
		[account addObject:TGOpenRow(@"Photo History", nil, ^{
			[TGPresent openController:[[TGProfilePhotosViewController alloc]
					initWithUserId:[me[@"id"] longLongValue] chatId:0] from:weakSelf];
		})];
	[sections addObject:TGSection(nil, nil, account)];

	NSMutableDictionary *bot = [TGOpenRow(@"Chat Automation", self.botName ?: TGLocalized(@"Off"), ^{
		[TGPresent openController:[[TGChatAutomationViewController alloc] init] from:weakSelf];
	}) mutableCopy];
	bot[TGRowRawDetail] = @YES;
	[sections addObject:TGSection(nil, @"Add a bot to reply to messages on your behalf.", @[bot])];

	[sections addObject:TGSection(nil,
			@"You can add up to three accounts with different phone numbers.",
			@[TGTapRow(@"Add Another Account", nil, ^{
		NSInteger slot = [TGAccountStore addAccount];
		if (slot >= 0)
			[[TGAccountStore shared] switchToAccountSlot:slot];
	})])];
	[sections addObject:TGSection(nil, nil, @[TGRedRow(@"Log Out", ^{ [weakSelf confirmLogOut]; })])];

	self.sections = sections;
}

#pragma mark - saving

/// The last name lives on the user record, not in getMe's summary. Read it
/// before comparing fields: otherwise saving a new first name would send an
/// empty last name and erase the real one.
- (void)loadUserInfo {
	NSDictionary *me = [TGProfileStore shared].me;
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] userInfo:[me[@"id"] longLongValue]
					 completion:^(NSDictionary *user){
		TGEditProfileViewController *controller = weakSelf;
		if (!controller)
			return;
		BOOL waiting = controller.waitingForProfile;
		controller.waitingForProfile = NO;
		if (!user){
			if (waiting)
				[TGAlertSheet showMessage:@"An error occurred."
									title:@"Edit Profile" inView:controller.view];
			return;
		}
		NSString *first = user[@"first_name"] ?: @"";
		NSString *last = user[@"last_name"] ?: @"";
		controller.originalFirst = first;
		controller.originalLast = last;
		if (!controller.firstEdited)
			controller.firstText = first;
		if (!controller.lastEdited)
			controller.lastText = last;
		controller.username = TGFirstUsername(user) ?: @"";
		controller.phoneNumber = user[@"phone_number"] ?: @"";
		controller.userInfoLoaded = YES;
		[controller rebuildSections];
		[controller reloadRows];
		if (waiting)
			[controller save];
	}];
}

/// The values other pages change, read again when they close.
- (void)loadLinkedValues {
	__weak typeof(self) weakSelf = self;
	TGProfileStore *store = [TGProfileStore shared];
	[store myAccentColoursWithCompletion:^(NSInteger name, NSInteger profile, int64_t emoji, int64_t profileEmoji){
		NSMutableArray *colours = [NSMutableArray array];
		for (UIColor *colour in @[[store accentColourForId:name profile:NO] ?: [NSNull null],
								  [store accentColourForId:profile profile:YES] ?: [NSNull null]])
			if ([colour isKindOfClass:UIColor.class])
				[colours addObject:colour];
		weakSelf.colourDiscs = TGColourDiscsImage(colours);
		[weakSelf rebuildSections];
		[weakSelf reloadRows];
	}];
	[store request:@{@"@type" : @"getBusinessConnectedBot"} completion:^(NSDictionary *answer){
		id bot = answer[@"bot"];
		int64_t botId = [bot isKindOfClass:NSDictionary.class] ? [bot[@"bot_user_id"] longLongValue] : 0;
		void (^show)(NSString *) = ^(NSString *name){
			weakSelf.botName = name.length ? [@"@" stringByAppendingString:name] : nil;
			[weakSelf rebuildSections];
			[weakSelf reloadRows];
		};
		if (!botId){
			show(nil);
			return;
		}
		[store userInfo:botId completion:^(NSDictionary *user){ show(TGFirstUsername(user)); }];
	}];
}

- (void)updateSavingState:(BOOL)saving {
	self.saving = saving;
	self.navigationItem.rightBarButtonItem.enabled = !saving;
	self.navigationItem.rightBarButtonItem.title = saving ? @"Saving" : @"Done";
}

- (void)cancel {
	[TGPresent closeInPlace:self];
}

- (void)save {
	if (self.saving || self.waitingForProfile)
		return;
	if (!self.userInfoLoaded){
		self.waitingForProfile = YES;
		[self loadUserInfo];
		return;
	}
	NSString *first = [self.firstText
			stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	NSString *last = [self.lastText
			stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (!first.length){
		[TGAlertSheet showMessage:@"Enter a Name"
							title:@"Edit Profile" inView:self.view];
		return;
	}

	NSString *bio = self.bioText ?: @"";
	NSString *originalFirst = self.originalFirst ?: @"";
	NSString *originalLast = self.originalLast ?: @"";
	NSString *originalBio = self.originalBio ?: @"";

	NSMutableArray *operations = [NSMutableArray array];
	if (![first isEqualToString:originalFirst] || ![last isEqualToString:originalLast]){
		[operations addObject:^(void (^done)(BOOL, NSString *)){
			[[TGProfileStore shared] setName:first last:last completion:done];
		}];
	}
	if (![bio isEqualToString:originalBio]){
		[operations addObject:^(void (^done)(BOOL, NSString *)){
			[[TGProfileStore shared] setBio:bio completion:done];
		}];
	}
	if (self.birthdayChanged){
		[operations addObject:^(void (^done)(BOOL, NSString *)){
			[[TGProfileStore shared] setBirthdayDay:self.birthDay
										month:self.birthMonth
										 year:self.birthYear
								   completion:^(BOOL ok, NSString *error){
				// The birthday has a limit of its own, and official says which.
				done(ok, [error hasPrefix:@"Too many requests"]
						? TGLocalized(@"Sorry, you can’t change your birthday so often.") : error);
			}];
		}];
	}

	if (!operations.count){
		[TGPresent closeInPlace:self];
		return;
	}

	[self updateSavingState:YES];
	__weak typeof(self) weakSelf = self;
	__block NSUInteger pending = operations.count;
	__block NSString *failure = nil;
	for (TGEditRequest request in operations){
		request(^(BOOL ok, NSString *error){
			if (!ok && !failure)
				failure = error ?: @"An error occurred.";
			if (--pending > 0)
				return;
			[weakSelf updateSavingState:NO];
			if (failure){
				[TGAlertSheet showMessage:failure title:@"Edit Profile"
									inView:weakSelf.view];
				return;
			}
			[TGPresent closeInPlace:weakSelf];
		});
	}
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self rebuildSections];
	[self applyTheme];
	// `me` is built from getMe and has no last name; the user record does.
	[self loadUserInfo];
	[self loadLinkedValues];
}

#pragma mark - birthday

- (NSString *)birthdayText {
	return TGProfileBirthdayFieldText(self.birthDay, self.birthMonth, self.birthYear);
}

/// The wheels unfold under the row. With no date yet they start at 1 January
/// and no year, which is already a birthday, as in official.
- (void)toggleBirthday {
	[self.view endEditing:YES];
	if (self.birthdayPicker){
		self.birthdayPicker = nil;
	} else {
		if (self.birthDay <= 0)
			[self setBirthday:1 month:1 year:0];
		self.birthdayPicker = [[TGBirthdayPicker alloc] initWithFrame:
				CGRectMake(0, 0, TGMetricScreenWidth, TGMetricPickerHeight)];
		[self.birthdayPicker setDay:self.birthDay month:self.birthMonth year:self.birthYear];
		__weak typeof(self) weakSelf = self;
		self.birthdayPicker.changed = ^(NSInteger day, NSInteger month, NSInteger year){
			[weakSelf setBirthday:day month:month year:year];
			[weakSelf showBirthday];
		};
	}
	[self rebuildSections];
	[self reloadRows];
}

- (void)setBirthday:(NSInteger)day month:(NSInteger)month year:(NSInteger)year {
	self.birthDay = day;
	self.birthMonth = month;
	self.birthYear = year;
	self.birthdayChanged = YES;
}

/// Only the date's own row: a reload would stop the wheel that still turns.
- (void)showBirthday {
	[self rebuildSections];
	for (NSUInteger section = 0; section < self.sections.count; section++)
		if ([self.sections[section][@"rows"][0][TGRowTitle] isEqual:@"Date of Birth"])
			[self.tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:0 inSection:(NSInteger)section]]
								  withRowAnimation:UITableViewRowAnimationNone];
}

- (void)clearBirthday {
	[self setBirthday:0 month:0 year:0];
	self.birthdayPicker = nil;
	[self rebuildSections];
	[self reloadRows];
}

#pragma mark - photo

- (void)changePhoto {
	if (self.uploading)
		return;
	__weak typeof(self) weakSelf = self;
	[TGAvatarPicker pickFrom:self sourceView:nil
					onRemove:(self.photoId ? ^{ [weakSelf removePhoto]; } : nil)
					  onPick:^(NSString *path, UIImage *still){
		weakSelf.photoImage = still;      // shown under the spinner while it uploads
		weakSelf.uploadingPhoto = path;
		[weakSelf showUploading:YES];
		[[TGProfileStore shared] setProfilePhotoAtPath:path completion:^(BOOL ok){
			if (!ok){
				weakSelf.photoImage = nil;
				[TGAlertSheet showMessage:@"An error occurred." title:nil inView:weakSelf.view];
			}
			weakSelf.uploadingPhoto = nil;
			[weakSelf showUploading:NO];
		}];
	}];
}

- (void)showUploading:(BOOL)uploading {
	self.uploading = uploading;
	[self rebuildSections];
	[self reloadRows];
}

- (void)removePhoto {
	int64_t photoId = self.photoId;
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:nil title:@"Remove Photo?" action:@"Remove" destructive:YES
					   inView:self.view onConfirm:^{
		[[TGProfileStore shared] deleteProfilePhoto:photoId completion:^(BOOL ok){
			if (!ok){
				[TGAlertSheet showMessage:@"An error occurred." title:nil inView:weakSelf.view];
				return;
			}
			weakSelf.photoId = 0;
			weakSelf.photoImage = nil;
			[weakSelf showUploading:NO];
		}];
	}];
}

#pragma mark - account actions

- (void)openUsernames {
	TGUsernameSettingsViewController *usernames =
			[[TGUsernameSettingsViewController alloc] init];
	usernames.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:usernames animated:YES];
}

- (void)choosePersonalChannel {
	TGPersonalChannelViewController *page = [[TGPersonalChannelViewController alloc]
			initWithChats:self.channels current:self.channelId];
	int64_t before = self.channelId;
	__weak typeof(self) weakSelf = self;
	page.onChanged = ^(int64_t chatId){
		weakSelf.channelId = chatId;
		[weakSelf rebuildSections];
		[weakSelf reloadRows];
		[TGSnackbar showInView:weakSelf.view text:TGLocalized(!chatId ? @"Personal channel removed."
				: before ? @"Personal channel updated." : @"Personal channel added.") seconds:2 onCommit:nil];
	};
	[TGPresent openController:page from:self];
}

- (void)confirmLogOut {
	[TGAlertSheet showConfirm:[TGLocalizedKey(@"Settings.LogoutConfirmationText",
			@"\nNote that you can seamlessly use Telegram on all your devices at once.\n\nRemember, logging out kills all your Secret Chats.")
			stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
						title:@"Log out?" action:@"Log Out"
				  destructive:YES inView:self.view onConfirm:^{
		[[TGProfileStore shared] logOut];
	}];
}

@end

// vim:ft=objc
