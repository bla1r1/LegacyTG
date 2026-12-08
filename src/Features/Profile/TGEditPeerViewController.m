#import "TGEditPeerViewController.h"
#import "TGAffiliateSetupViewController.h"
#import "TGAlertSheet.h"
#import "TGAvatarPicker.h"
#import "TGBarItem.h"
#import "TGChatViewController.h"
#import "TGContactsStore.h"
#import "TGDevStore.h"
#import "TGGroupLogic.h"
#import "TGIcons.h"
#import "TGLocalization.h"
#import "TGMessageStore.h"
#import "TGPresent.h"
#import "TGProfileBirthdaySuggestViewController.h"
#import "TGProfileLogic.h"
#import "TGProfilePhotos.h"
#import "TGProfileStore.h"
#import "TGProfileSupport.h"
#import "TGRows.h"
#import "TGSnackbar.h"
#import "TGStyle.h"
#import "TGTheme.h"
#import "TGUserPickerViewController.h"
#import "TGUsernameSettingsViewController.h"

typedef void (^TGEditAnswer)(BOOL ok, NSString *error);

@interface TGEditPeerViewController ()
@property (nonatomic, assign) int64_t userId;
@property (nonatomic, strong) NSDictionary *user;   // td_api user
@property (nonatomic, strong) NSDictionary *full;   // td_api userFullInfo
/// The fields by identifier: what was typed, and what Telegram has.
@property (nonatomic, strong) NSMutableDictionary *typed;
@property (nonatomic, strong) NSMutableDictionary *known;
@property (nonatomic, assign) NSInteger longest;    // of the note or the bot's description
@property (nonatomic, assign) BOOL charges;         // for messages: nothing can be suggested
@property (nonatomic, strong) UIImage *photoImage;
@property (nonatomic, assign) BOOL uploading;
@property (nonatomic, assign) BOOL saving;
@end

@implementation TGEditPeerViewController

- (instancetype)initWithUserId:(int64_t)userId {
	if ((self = [super init])){
		_userId = userId;
		_typed = [NSMutableDictionary dictionary];
		_known = [NSMutableDictionary dictionary];
	}
	return self;
}

- (BOOL)isBot {
	return [self.user[@"type"][@"@type"] isEqualToString:@"userTypeBot"];
}

- (NSString *)shortName {
	NSString *first = self.user[@"first_name"];
	return first.length ? first : TGProfileUserName(self.user) ?: @"";
}

- (NSDictionary *)part:(NSString *)key of:(NSDictionary *)record {
	return [record[key] isKindOfClass:NSDictionary.class] ? record[key] : nil;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindForm;
	self.title = @"";
	self.navigationItem.leftBarButtonItem = [TGBarItem itemWithRole:TGBarRoleCancel
			target:self action:@selector(cancel)];
	self.navigationItem.rightBarButtonItem = [TGBarItem itemWithRole:TGBarRoleDone
			target:self action:@selector(save)];
	[self applyTheme];
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] paidMessageStarsForUser:self.userId completion:^(int64_t stars){
		weakSelf.charges = stars > 0;
		[weakSelf rebuild];
	}];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self load];
}

- (void)load {
	__weak typeof(self) weakSelf = self;
	TGProfileStore *store = [TGProfileStore shared];
	[store userInfo:self.userId completion:^(NSDictionary *user){
		TGEditPeerViewController *me = weakSelf;
		if (!me || !user)
			return;
		me.user = user;
		if ([me isBot]){
			[me loadBotTexts];
		} else {
			me.known[@"first"] = user[@"first_name"] ?: @"";
			me.known[@"last"] = user[@"last_name"] ?: @"";
		}
		// The bot's description is cut at 255 as in Telegram; bio_length_max
		// (70) is a person's bio and cut longer descriptions short.
		me.longest = [me isBot] ? 255 : 0;
		[me rebuild];
		if ([me isBot])
			return;
		[store request:@{@"@type" : @"getOption", @"name" : @"user_note_text_length_max"} completion:^(NSDictionary *option){
			weakSelf.longest = [option[@"value"] integerValue];
			[weakSelf rebuild];
		}];
	}];
	[store request:@{@"@type" : @"getUserFullInfo", @"user_id" : @(self.userId)}
		completion:^(NSDictionary *full){
		weakSelf.full = full;
		weakSelf.known[@"note"] = [weakSelf part:@"note" of:full][@"text"] ?: @"";
		[weakSelf rebuild];
	}];
}

/// The texts in the bot's own language, not the one this account reads.
- (void)loadBotTexts {
	__weak typeof(self) weakSelf = self;
	[[TGDevStore shared] botNameForBot:self.userId language:@"" completion:^(NSString *name, NSString *error){
		if (name)
			weakSelf.known[@"first"] = name;
		[weakSelf rebuild];
	}];
	[[TGDevStore shared] botShortDescriptionForBot:self.userId language:@"" completion:^(NSString *text, NSString *error){
		if (text)
			weakSelf.known[@"about"] = text;
		[weakSelf rebuild];
	}];
}

#pragma mark - rows

- (NSString *)textOf:(NSString *)field {
	return self.typed[field] ?: self.known[field] ?: @"";
}

- (BOOL)changed:(NSString *)field {
	// What is not read yet cannot be told from what was typed over it.
	return self.typed[field] && self.known[field] && ![self.typed[field] isEqualToString:self.known[field]];
}

- (NSMutableDictionary *)field:(NSString *)identifier placeholder:(NSString *)placeholder lines:(BOOL)lines {
	__weak typeof(self) weakSelf = self;
	void (^changed)(NSString *) = ^(NSString *text){ weakSelf.typed[identifier] = text ?: @""; };
	NSMutableDictionary *row = lines ? TGMultilineFieldRow(placeholder, [self textOf:identifier], changed)
			: TGFieldRow(placeholder, [self textOf:identifier], changed);
	row[TGRowFieldIdentifier] = identifier;
	if (lines && self.longest > 0)
		row[TGRowFieldMaxLength] = @(self.longest);
	return row;
}

- (NSDictionary *)photoRow {
	NSNumber *fileId = [[TGProfileStore shared] photoFileIdForUserId:self.userId];
	NSMutableDictionary *photo = TGRow(TGKindPhoto, @"");
	photo[TGRowImage] = self.photoImage ?: [TGIcons avatarWithInitials:
			[TGIcons initialsForTitle:TGProfileUserName(self.user) ?: @"?"]
			size:TGMetricProfileAvatar colourId:self.userId];
	photo[TGRowBusy] = @(self.uploading);
	if ([self isBot]){
		__weak typeof(self) weakSelf = self;
		photo[TGRowAccessoryTitle] = fileId ? @"Change Photo" : @"Set Photo";
		photo[TGRowAccessoryTap] = ^{ [weakSelf changeBotPhoto]; };
	}
	if (fileId && !self.photoImage){
		NSInteger value = fileId.integerValue;
		photo[TGRowImageLoader] = ^(UIImageView *view){
			[[TGProfileStore shared] downloadFile:value priority:TGDownloadPriorityAvatar
									   completion:^(NSString *path){
				[TGIcons loadImageAtPath:path into:view];
			}];
		};
	}
	return photo;
}

- (void)rebuild {
	if (!self.user)
		return;
	NSMutableArray *sections = [NSMutableArray arrayWithObject:TGSection(nil, nil, @[[self photoRow]])];
	[sections addObjectsFromArray:[self isBot] ? [self botSections] : [self contactSections]];
	self.sections = sections;
	[self reloadRows];
}

- (NSArray *)contactSections {
	__weak typeof(self) weakSelf = self;
	NSString *name = [self shortName];
	NSMutableDictionary *first = [self field:@"first" placeholder:@"First Name" lines:NO];
	first[TGRowFieldReturnKey] = @(UIReturnKeyNext);
	first[TGRowFieldReturn] = ^{ [weakSelf focusFieldWithIdentifier:@"last"]; };
	NSMutableDictionary *last = [self field:@"last" placeholder:@"Last Name" lines:NO];
	last[TGRowFieldReturn] = ^{ [weakSelf.view endEditing:YES]; };
	NSMutableArray *sections = [@[
		TGSection(nil, nil, @[first, last]),
		TGSection(nil, @"Notes are only visible to you.", @[[self field:@"note" placeholder:@"Add Notes" lines:YES]]),
	] mutableCopy];

	NSMutableArray *photo = [NSMutableArray array];
	if (self.full && !self.charges){
		if (![self part:@"birthdate" of:self.full])
			[photo addObject:TGActionRow(@"Suggest Date of Birth", ^{ [weakSelf suggestBirthday]; })];
		[photo addObject:TGActionRow(TGLocalizedFormat(@"Suggest Photo for %@", name),
				^{ [weakSelf pickPhotoToSuggest:YES]; })];
	}
	BOOL own = [self part:@"personal_photo" of:self.full] != nil;
	[photo addObject:TGActionRow(TGLocalizedFormat(own ? @"Change Photo for %@" : @"Set Photo for %@", name),
			^{ [weakSelf pickPhotoToSuggest:NO]; })];
	if (own)
		[photo addObject:TGActionRow([self part:@"animation" of:[self part:@"photo" of:self.full]]
				? @"Reset to Original Video" : @"Reset to Original Photo", ^{ [weakSelf resetPhoto]; })];
	[sections addObject:TGSection(nil, TGLocalizedFormat(
			@"You can replace %@’s photo with another photo that only you will see.", name), photo)];
	if ([self.user[@"is_contact"] boolValue])
		[sections addObject:TGSection(nil, nil, @[TGRedRow(@"Delete Contact", ^{ [weakSelf deleteContact]; })])];
	return sections;
}

/// Official's own Edit for a bot: the name and description, the affiliate
/// program, then the @name and everything else handed to @BotFather.
- (NSArray *)botSections {
	__weak typeof(self) weakSelf = self;
	NSMutableDictionary *username = [TGOpenRow(@"Username",
			[@"@" stringByAppendingString:TGFirstUsername(self.user) ?: @""], ^{
		TGUsernameSettingsViewController *page = [[TGUsernameSettingsViewController alloc] init];
		page.botUserId = weakSelf.userId;
		[TGPresent openController:page from:weakSelf];
	}) mutableCopy];
	username[TGRowRawDetail] = @YES;
	NSString *bot = TGFirstUsername(self.user) ?: @"";
	// Only a verifier bot has verification_parameters; ordinary bots never see it.
	NSDictionary *rules = [self part:@"verification_parameters" of:[self part:@"bot_info" of:self.full]];
	NSArray *verify = rules ? @[TGSection(nil, nil, @[TGActionRow(@"Verify Accounts", ^{ [weakSelf verifyAccount]; })])] : @[];
	NSDictionary *program = [self part:@"affiliate_program" of:[self part:@"bot_info" of:self.full]];
	NSInteger permille = (program && [program[@"end_date"] longLongValue] == 0)
			? [[self part:@"parameters" of:program][@"commission_per_mille"] integerValue] : 0;
	return [@[
		TGSection(nil, nil, @[[self field:@"first" placeholder:@"Bot Name" lines:NO],
							  [self field:@"about" placeholder:@"Description" lines:YES]]),
		TGSection(nil, nil, @[TGOpenRow(TGLocalized(@"Affiliate Program"), permille > 0
				? [TGProfilePermilleText(permille) stringByAppendingString:@"%"] : TGLocalized(@"Off"), ^{
			TGAffiliateSetupViewController *setup = [[TGAffiliateSetupViewController alloc] init];
			setup.botUserId = weakSelf.userId;
			setup.program = program;
			[TGPresent openController:setup from:weakSelf];
		})]),
		TGSectionWithFooterLink(nil, @"Use [@BotFather]() to manage this bot.", @[
			username,
			TGActionRow(@"Edit Intro", ^{ [weakSelf openBotFather:[bot stringByAppendingString:@"-intro"]]; }),
			TGActionRow(@"Edit Commands", ^{ [weakSelf openBotFather:[bot stringByAppendingString:@"-commands"]]; }),
			TGActionRow(@"Change Bot Settings", ^{ [weakSelf openBotFather:bot]; }),
		], ^{ [weakSelf openBotFather:nil]; }),
	] arrayByAddingObjectsFromArray:verify];
}

#pragma mark - saving

- (void)cancel {
	[TGPresent closeInPlace:self];
}

- (NSString *)trimmed:(NSString *)field {
	return [[self textOf:field] stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

- (void)save {
	if (self.saving || !self.user)
		return;
	NSString *first = [self trimmed:@"first"], *last = [self trimmed:@"last"];
	if (!first.length && !last.length){
		[self focusFieldWithIdentifier:@"first"];
		return;
	}
	int64_t userId = self.userId;
	NSMutableArray *requests = [NSMutableArray array];
	if ([self isBot]){
		if ([self changed:@"first"])
			[requests addObject:^(TGEditAnswer done){
				[[TGDevStore shared] setBotName:first forBot:userId language:@"" completion:done];
			}];
		NSString *about = [self textOf:@"about"];
		if ([self changed:@"about"])
			[requests addObject:^(TGEditAnswer done){
				[[TGDevStore shared] setBotShortDescription:about forBot:userId language:@"" completion:done];
			}];
	} else {
		NSString *note = [self textOf:@"note"];
		if ([self changed:@"first"] || [self changed:@"last"]){
			// addContact writes the note too: the one that is there goes back with
			// its formatting, or a new name would wipe it.
			NSDictionary *kept = [self changed:@"note"] ? nil : [self part:@"note" of:self.full];
			if (!self.full)
				return;   // the note is not known yet; Done works a moment later
			NSString *phone = self.user[@"phone_number"];
			[requests addObject:^(TGEditAnswer done){
				[[TGContactsStore shared] addContactWithUserId:userId firstName:first lastName:last
						phone:phone note:(kept ?: @{@"@type" : @"formattedText", @"text" : note})
						sharePhone:NO completion:^(BOOL ok){ done(ok, nil); }];
			}];
		} else if ([self changed:@"note"]){
			[requests addObject:^(TGEditAnswer done){
				[[TGProfileStore shared] setUserNote:note forUser:userId completion:done];
			}];
		}
	}
	if (!requests.count){
		[TGPresent closeInPlace:self];
		return;
	}
	[self.view endEditing:YES];
	self.saving = YES;
	self.navigationItem.rightBarButtonItem.enabled = NO;
	__weak typeof(self) weakSelf = self;
	__block NSUInteger pending = requests.count;
	__block NSString *failure = nil;
	for (void (^request)(TGEditAnswer) in requests)
		request(^(BOOL ok, NSString *error){
			if (!ok)
				failure = error ?: @"An error occurred.";
			if (--pending > 0)
				return;
			weakSelf.saving = NO;
			weakSelf.navigationItem.rightBarButtonItem.enabled = YES;
			if (failure)
				[TGAlertSheet showMessage:failure title:nil inView:weakSelf.view];
			else
				[TGPresent closeInPlace:weakSelf];
		});
}

#pragma mark - a contact

- (void)suggestBirthday {
	TGProfileBirthdaySuggestViewController *page = [[TGProfileBirthdaySuggestViewController alloc] init];
	page.userId = self.userId;
	page.name = [self shortName];
	[TGPresent openController:page from:self];
}

/// A photo for somebody else: suggested to them, or kept for this account only.
/// Official asks once more after the crop, naming what each one does.
- (void)pickPhotoToSuggest:(BOOL)suggest {
	__weak typeof(self) weakSelf = self;
	[TGAvatarPicker pickFrom:self sourceView:nil onRemove:nil onPick:^(NSString *path, UIImage *still){
		TGEditPeerViewController *me = weakSelf;
		if (!me)
			return;
		NSString *name = [me shortName];
		BOOL video = [path.pathExtension isEqualToString:@"mp4"];
		NSString *question = suggest
				? TGLocalizedFormat(video ? @"Do you want to suggest %@ to set this video for their profile?"
						: @"Do you want to suggest %@ to set this photo for their profile?", name)
				: TGLocalizedFormat(video ? @"Do you want to set this video for %@? It will replace any photo %@ sets, but only you will see it."
						: @"Do you want to set this photo for %@? It will replace any photo %@ sets, but only you will see it.", name, name);
		[TGAlertSheet showConfirm:question title:nil action:(suggest ? @"Suggest" : @"Set")
					  destructive:NO inView:me.view onConfirm:^{
			TGEditAnswer answer = ^(BOOL ok, NSString *error){
				[weakSelf uploaded:ok error:error];
				if (ok && !suggest)
					[TGSnackbar showInView:weakSelf.view text:TGStripBoldMarkers(TGLocalizedFormat(
							video ? @"You will now always see this video for **%@**."
									: @"You will now always see this photo for **%@**.", name))
								   seconds:2 onCommit:nil];
			};
			// A suggestion is a message in the chat; the picture here stays theirs.
			[weakSelf uploading:path still:(suggest ? nil : still)];
			if (suggest)
				[[TGProfileStore shared] suggestProfilePhotoAtPath:path forUser:me.userId completion:answer];
			else
				[[TGProfileStore shared] setPersonalProfilePhotoAtPath:path forUser:me.userId completion:answer];
		}];
	}];
}

- (void)uploading:(NSString *)path still:(UIImage *)still {
	self.photoImage = still;
	self.uploadingPhoto = path;
	self.uploading = YES;
	[self rebuild];
}

- (void)uploaded:(BOOL)ok error:(NSString *)error {
	self.uploadingPhoto = nil;
	self.uploading = NO;
	if (!ok){
		self.photoImage = nil;
		[TGAlertSheet showMessage:(error ?: @"An error occurred.") title:nil inView:self.view];
	}
	[self load];
}

- (void)resetPhoto {
	int64_t userId = self.userId;
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:TGLocalizedFormat(@"Are you sure you want to reset to the original photo from %@?",
			[self shortName]) title:nil action:@"Reset" destructive:NO inView:self.view onConfirm:^{
		[[TGProfileStore shared] setPersonalProfilePhotoAtPath:nil forUser:userId completion:^(BOOL ok, NSString *error){
			weakSelf.photoImage = nil;
			[weakSelf uploaded:ok error:error];
		}];
	}];
}

- (void)deleteContact {
	int64_t userId = self.userId;
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:nil title:nil action:@"Delete Contact" destructive:YES
					   inView:self.view onConfirm:^{
		[[TGProfileStore shared] removeContactWithUserId:userId completion:^(BOOL ok){
			if (ok)
				[TGPresent closeInPlace:weakSelf];
			else
				[TGAlertSheet showMessage:@"An error occurred." title:nil inView:weakSelf.view];
		}];
	}];
}

#pragma mark - a bot

- (void)changeBotPhoto {
	if (self.uploading)
		return;
	int64_t userId = self.userId;
	__weak typeof(self) weakSelf = self;
	TGEditAnswer answer = ^(BOOL ok, NSString *error){ [weakSelf uploaded:ok error:error]; };
	void (^remove)(void) = ^{
		[TGAlertSheet showConfirm:nil title:@"Remove Photo?" action:@"Remove" destructive:YES
						   inView:weakSelf.view onConfirm:^{
			weakSelf.photoImage = nil;
			[[TGDevStore shared] removeBotProfilePhoto:userId completion:answer];
		}];
	};
	[TGAvatarPicker pickFrom:self sourceView:nil
					onRemove:([self part:@"photo" of:self.full] ? remove : nil)
					  onPick:^(NSString *path, UIImage *still){
		[weakSelf uploading:path still:still];
		[[TGDevStore shared] setBotProfilePhotoAtPath:path forBot:userId completion:answer];
	}];
}

- (void)openBotFather:(NSString *)parameter {
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] request:@{@"@type" : @"searchPublicChat", @"username" : @"BotFather"}
						  completion:^(NSDictionary *chat){
		int64_t father = [chat[@"id"] longLongValue];
		if (!father){
			[TGAlertSheet showMessage:@"An error occurred." title:nil inView:weakSelf.view];
			return;
		}
		// searchPublicChat already gave the private chat: the page opens now and
		// the start goes out beside it, not after a second round trip.
		TGChatViewController *page = [[TGChatViewController alloc] init];
		page.chatId = father;
		page.chatTitle = @"BotFather";
		[TGPresent openController:page from:weakSelf];
		[[TGMessageStore shared] openBot:father startParameter:parameter completion:nil];
	}];
}

/// Who the bot vouches for: a person, then the words beside its mark.
- (void)verifyAccount {
	NSDictionary *rules = [self part:@"verification_parameters" of:[self part:@"bot_info" of:self.full]];
	int64_t botId = self.userId;
	TGUserPickerViewController *picker = [[TGUserPickerViewController alloc]
			initWithSelectedUserIds:[NSSet set] title:@"Choose Chat to Verify"];
	picker.maxCount = 1;
	__weak typeof(self) weakSelf = self;
	picker.onDone = ^(NSSet *chosen){
		int64_t userId = [chosen.anyObject longLongValue];
		if (!userId)
			return;
		UIView *page = weakSelf.navigationController.view;   // the picker is still on top
		void (^verify)(NSString *) = ^(NSString *text){
			[[TGDevStore shared] setBotVerification:botId verifiedKind:@"user" verifiedId:userId
										description:text completion:^(BOOL ok, NSString *error){
				if (ok)
					[TGSnackbar showInView:weakSelf.view text:TGStripBoldMarkers(TGLocalizedFormat(
							@"**%@** has been notified and will receive your verification mark and description upon accepting.",
							[[TGProfileStore shared] titleForChat:userId] ?: @"")) seconds:3 onCommit:nil];
				else
					[TGAlertSheet showMessage:(error ?: @"An error occurred.") title:nil inView:weakSelf.view];
			}];
		};
		NSString *question = @"Do you want to verify this user with your verification mark and description?";
		NSString *standard = [weakSelf part:@"default_custom_description" of:rules][@"text"] ?: @"";
		if ([rules[@"can_set_custom_description"] boolValue])
			[TGAlertSheet showInput:@"Verify User" message:question placeholder:standard text:nil
							 action:@"Verify" inView:page onSubmit:verify];
		else
			[TGAlertSheet showConfirm:question title:@"Verify User" action:@"Verify" destructive:NO
							   inView:page onConfirm:^{ verify(@""); }];
	};
	[TGPresent openController:picker from:self];
}

@end

// vim:ft=objc
