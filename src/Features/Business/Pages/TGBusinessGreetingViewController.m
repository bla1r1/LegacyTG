#import "TGLocalization.h"
#import "TGPresent.h"
#import "TGUserPickerViewController.h"
#import "TGBusinessViewController.h"
#import "TGBusinessMessagesViewController.h"
#import "TGTheme.h"
#import "TGStyle.h"
#import "TGAlertSheet.h"
#import "TGIcons.h"
#import "TGBusinessGreetingViewController.h"
#import "TGBusinessBaseViewController.h"
#import "TGBusinessViewController.h"
#import "TGBusinessProfileViewController.h"
#import "TGBusinessChatLinksViewController.h"
#import "TGBusinessAwayViewController.h"
#import "TGBusinessHoursViewController.h"
#import "TGBusinessLocationViewController.h"
#import "TGBusinessIntroViewController.h"
#import "TGBusinessStore.h"
#import "TGProfileStore.h"

@interface TGBusinessGreetingViewController ()
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) NSInteger shortcutId;
@property (nonatomic, assign) NSInteger inactivityDays;
@property (nonatomic, assign) BOOL existing;
@property (nonatomic, assign) BOOL newChats;
@property (nonatomic, assign) BOOL contacts;
@property (nonatomic, assign) BOOL nonContacts;
@property (nonatomic, assign) BOOL excludeSelected;
/// The people chosen one by one: left out, or the only ones answered.
@property (nonatomic, strong) NSArray *chosenIds;
@property (nonatomic, assign) BOOL loaded;
@end

//
// TGBusinessViewController.m - Telegram Business settings, the profile
// fields, the automated messages, the location/hours/intro and links to
// chat.
//
// The account-level settings are real subscriber features. The profile
// checksum through setBusinessAccount* carries a business connection id and
// is declared bot-only; when a user account tries it, Telegram answers with
// its refusal and the alert shows that sentence. The row stays visible
// because hiding it would leave a Business subscriber with a page that
// silently does less than the official client.
//




/// businessRecipients, as the switches on the greeting and away pages hold
/// it. The defaults are Telegram's "all 1-to-1 chats".
static NSDictionary *TGBusinessRecipients(BOOL existing, BOOL newChats,
										  BOOL contacts, BOOL nonContacts,
										  BOOL excludeSelected, NSArray *chosenIds) {
	return @{
		@"chatIds" : chosenIds ?: @[],
		@"existing" : @(existing),
		@"new" : @(newChats),
		@"contacts" : @(contacts),
		@"nonContacts" : @(nonContacts),
		@"excludeSelected" : @(excludeSelected),
	};
}

#pragma mark - the shared list screen


@implementation TGBusinessGreetingViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindForm;
	self.title = @"Greeting Messages";
	self.existing = YES;
	self.newChats = YES;
	self.contacts = YES;
	self.nonContacts = YES;
	self.inactivityDays = 7;
	[self load];
}

- (void)load {
	__weak typeof(self) weakSelf = self;
	[[TGBusinessStore shared] businessInfoWithCompletion:^(NSDictionary *info, NSString *error){
		TGBusinessGreetingViewController *page = weakSelf;
		if (!page)
			return;
		NSDictionary *settings = info[@"greeting_message_settings"];
		if ([settings isKindOfClass:NSDictionary.class]){
			page.enabled = YES;
			page.shortcutId = [settings[@"shortcut_id"] integerValue];
			page.inactivityDays = [settings[@"inactivity_days"] integerValue];
			page.existing = [settings[@"recipients"][@"select_existing_chats"] boolValue];
			page.newChats = [settings[@"recipients"][@"select_new_chats"] boolValue];
			page.contacts = [settings[@"recipients"][@"select_contacts"] boolValue];
			page.nonContacts = [settings[@"recipients"][@"select_non_contacts"] boolValue];
			page.excludeSelected = [settings[@"recipients"][@"exclude_selected"] boolValue];
			page.chosenIds = [settings[@"recipients"][@"chat_ids"] isKindOfClass:NSArray.class]
					? settings[@"recipients"][@"chat_ids"] : nil;
		}
		page.loaded = YES;
		[page rebuildSections];
	}];
	[self rebuildSections];
}

- (void)rebuildSections {
	self.sections = @[
		TGBSection(@"GREETING MESSAGE", nil, @[
			TGBSwitch(@"Send Greeting Message", nil, @"enabled", self.enabled, YES),
			TGBAction(@"Shortcut",
					[NSString stringWithFormat:@"%ld", (long)self.shortcutId],
					@"shortcut"),
			TGBAction(@"If Inactive For",
					[NSString stringWithFormat:@"%ld", (long)self.inactivityDays],
					@"days"),
		]),
		TGBSection(@"RECIPIENTS", nil, @[
			TGBSwitch(@"Existing Chats", nil, @"existing", self.existing, self.enabled),
			TGBSwitch(@"New Chats", nil, @"new", self.newChats, self.enabled),
			TGBSwitch(@"Contacts", nil, @"contacts", self.contacts, self.enabled),
			TGBSwitch(@"Non-Contacts", nil, @"nonContacts", self.nonContacts, self.enabled),
			TGBSwitch(@"All 1-to-1 Chats Except...", nil, @"exclude", self.excludeSelected, self.enabled),
			TGBOpenAction(self.excludeSelected ? @"Excluded Chats" : @"Included Chats",
					self.chosenIds.count ? [NSString stringWithFormat:@"%lu", (unsigned long)self.chosenIds.count] : TGLocalized(@"Add"),
					@"people"),
		]),
	];
	[self rebuild];
}

- (NSDictionary *)recipients {
	return TGBusinessRecipients(self.existing, self.newChats, self.contacts,
								self.nonContacts, self.excludeSelected, self.chosenIds);
}

- (void)save {
	__weak typeof(self) weakSelf = self;
	[[TGBusinessStore shared] setBusinessGreetingMessageEnabled:self.enabled
											 shortcutId:self.shortcutId
										 inactivityDays:self.inactivityDays
											 recipients:[self recipients]
											 completion:^(BOOL ok, NSString *error){
		TGBusinessGreetingViewController *page = weakSelf;
		if (!page)
			return;
		if (!ok){
			[page showResult:NO error:error title:@"Greeting Messages"];
			[page load];
			return;
		}
		[page rebuildSections];
	}];
}

- (void)didChooseAction:(NSString *)action row:(NSDictionary *)row {
	__weak typeof(self) weakSelf = self;
	if ([action isEqualToString:@"people"]){
		TGUserPickerViewController *picker = [[TGUserPickerViewController alloc]
				initWithSelectedUserIds:[NSSet setWithArray:self.chosenIds ?: @[]]
								  title:self.excludeSelected ? @"Excluded Chats" : @"Included Chats"];
		// A private chat's id is the person's.
		picker.onDone = ^(NSSet *chosen){
			weakSelf.chosenIds = chosen.allObjects;
			[weakSelf save];
		};
		[TGPresent openController:picker from:self];
	} else if ([action isEqualToString:@"shortcut"]){
		[self askText:@"Shortcut"
			  message:nil
		  placeholder:@"1" text:[NSString stringWithFormat:@"%ld", (long)self.shortcutId]
			   action:@"Save" completion:^(NSString *text){
			weakSelf.shortcutId = [text integerValue];
			[weakSelf save];
		}];
	} else if ([action isEqualToString:@"days"]){
		[self askText:@"If Inactive For"
			  message:nil
		  placeholder:@"7" text:[NSString stringWithFormat:@"%ld", (long)self.inactivityDays]
			   action:@"Save" completion:^(NSString *text){
			weakSelf.inactivityDays = MAX(0, [text integerValue]);
			[weakSelf save];
		}];
	}
}

- (void)toggleKey:(NSString *)key on:(BOOL)on sender:(UISwitch *)sender {
	if ([key isEqualToString:@"enabled"]) self.enabled = on;
	else if ([key isEqualToString:@"existing"]) self.existing = on;
	else if ([key isEqualToString:@"new"]) self.newChats = on;
	else if ([key isEqualToString:@"contacts"]) self.contacts = on;
	else if ([key isEqualToString:@"nonContacts"]) self.nonContacts = on;
	else if ([key isEqualToString:@"exclude"]) self.excludeSelected = on;
	[self save];
}

@end
