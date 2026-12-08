//
// TGNewContactViewController - the three fields a new contact is made of:
// a name for you to read and a number for Telegram to match on. The import
// makes the user when Telegram has never met the number, and the contact is
// what adds them.
//
#import <UIKit/UIKit.h>
#import <AddressBook/AddressBook.h>
#import "TGNewContactViewController.h"

#import "TGContactsStore.h"
#import "TGContactSort.h"
#import "TGAccountStore.h"
#import "TGSettingsStore.h"
#import "TGQRViewController.h"
#import "TGTheme.h"
#import "TGStyle.h"
#import "TGAlertSheet.h"
#import "TGLocalization.h"
#import "TGIcons.h"
#import "TGRows.h"
#import "TGBarItem.h"
#import "TGPresent.h"

@interface TGNewContactViewController ()
@property (nonatomic, copy) NSString *firstText;
@property (nonatomic, copy) NSString *lastText;
@property (nonatomic, copy) NSString *phoneText;
@property (nonatomic, copy) NSString *noteText;
@property (nonatomic, assign) BOOL saveToPhone;
@property (nonatomic, strong) UIBarButtonItem *doneItem;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, assign) BOOL saving;
@property (nonatomic, assign) BOOL sharePhone;
@property (nonatomic, copy) NSString *countryName;
@property (nonatomic, copy) NSString *callingCode;
@property (nonatomic, strong) NSMutableDictionary *countryRow;
@property (nonatomic, strong) NSMutableDictionary *phoneRow;
@property (nonatomic, strong) NSMutableDictionary *resolveRow;
@property (nonatomic, assign) NSInteger resolveGeneration;
@end

@implementation TGNewContactViewController

- (instancetype)init {
	return [super init];
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindForm;
	// A caller that names the screen (Edit, or a form opened from a profile)
	// keeps that title; only an unnamed form is a New Contact.
	if (!self.title.length)
		self.title = @"New Contact";

	self.firstText = self.first ?: @"";
	self.lastText = self.last ?: @"";
	self.callingCode = @"+1";
	self.countryName = @"United States";
	if (self.phone.length) {
		self.phoneText = TGFormatPhoneNumber(self.phone);
	} else {
		self.phoneText = [self.callingCode stringByAppendingString:@" "];
	}

	self.doneItem = [TGBarItem itemWithRole:TGBarRoleDone
			target:self action:@selector(save)];
	self.navigationItem.rightBarButtonItem = self.doneItem;
	// The form is modal, as official presents it: Cancel on the left (its ✕),
	// Done on the right (its ✓), and no back chevron from a stack.
	if (self.navigationController.viewControllers.firstObject == self){
		self.navigationItem.leftBarButtonItem = [TGBarItem itemWithRole:TGBarRoleCancel
				target:self action:@selector(closeTapped)];
	}

	__weak typeof(self) weakSelf = self;
	NSMutableDictionary *first = TGFieldRow(TGLocalized(@"First Name"),
			self.firstText, ^(NSString *text){
		weakSelf.firstText = text;
		[weakSelf updateDoneState];
	});
	first[TGRowFieldIdentifier] = @"first";
	first[TGRowFieldClear] = @YES;
	first[TGRowFieldReturnKey] = @(UIReturnKeyNext);
	first[TGRowFieldReturn] = ^{
		[weakSelf focusFieldWithIdentifier:@"last"];
	};

	NSMutableDictionary *last = TGFieldRow(TGLocalized(@"Last Name"),
			self.lastText, ^(NSString *text){
		weakSelf.lastText = text;
		[weakSelf updateDoneState];
	});
	last[TGRowFieldIdentifier] = @"last";
	last[TGRowFieldClear] = @YES;
	last[TGRowFieldReturnKey] = @(UIReturnKeyNext);
	last[TGRowFieldReturn] = ^{
		[weakSelf focusFieldWithIdentifier:@"phone"];
	};

	NSMutableDictionary *country = [TGOpenRow(TGLocalized(@"Country"),
			self.countryName, ^{
		[weakSelf pickCountry];
	}) mutableCopy];
	country[TGRowRawDetail] = @YES;
	self.countryRow = country;

	NSMutableDictionary *phone = TGFieldRow(TGLocalized(@"Phone number"),
			self.phoneText, ^(NSString *text){
		NSString *formatted = [text hasPrefix:@"+"] ? TGFormatPhoneNumber(text) : text;
		weakSelf.phoneText = formatted;
		[weakSelf updateDoneState];
		[weakSelf schedulePhoneResolve];
	});
	phone[TGRowFieldIdentifier] = @"phone";
	phone[TGRowFieldKeyboard] = @(UIKeyboardTypePhonePad);
	phone[TGRowFieldClear] = @YES;
	phone[TGRowFieldReturn] = ^{
		[weakSelf.view endEditing:YES];
	};
	self.phoneRow = phone;

	NSMutableDictionary *resolve = [TGRow(TGKindPlain, @"") mutableCopy];
	resolve[TGRowRawTitle] = @YES;
	resolve[TGRowTitleColour] = [[TGTheme shared] secondaryTextColour];
	self.resolveRow = resolve;

	// Somebody Telegram already knows is added by id; their number is theirs.
	NSMutableArray *sections = [@[TGSection(nil, nil, @[first, last])] mutableCopy];
	if (!self.userId)
		[sections addObject:TGSection(nil, nil, @[country, phone, resolve])];
	if (!self.userId) {
		NSDictionary *qrRow = TGTapRow(TGLocalized(@"Scan QR Code"), nil, ^{
			TGQRViewController *qr = [[TGQRViewController alloc] init];
			[weakSelf.navigationController pushViewController:qr animated:YES];
		});
		[sections addObject:TGSection(nil, nil, @[qrRow])];
	}
	NSMutableDictionary *noteRow = TGFieldRow(TGLocalized(@"Notes"),
			self.noteText ?: @"", ^(NSString *text){
		weakSelf.noteText = text;
	});
	noteRow[TGRowFieldIdentifier] = @"note";
	noteRow[TGRowFieldClear] = @YES;
	[sections addObject:TGSection(nil, TGLocalized(@"Only visible to you."), @[noteRow])];

	if (!self.userId){
		NSDictionary *syncRow = TGSwitchRow(TGLocalized(@"Save to Phone"), self.saveToPhone, ^(BOOL on){
			weakSelf.saveToPhone = on;
		});
		[sections addObject:TGSection(nil, nil, @[syncRow])];
	}
	if (self.offersPhoneShare){
		self.sharePhone = YES;
		NSDictionary *share = TGSwitchRow(TGLocalized(@"Share My Phone Number"), YES, ^(BOOL on){
			weakSelf.sharePhone = on;
		});
		[sections addObject:TGSection(nil,
				TGLocalizedFormat(@"You can make your phone visible to %@.", self.shareName ?: @""),
				@[share])];
	}
	self.sections = sections;
	// The form's two cards keep the old 10 pt breath above them.
	self.tableView.sectionHeaderHeight = TGMetricPadMedium;
	[self updateDoneState];
	[self.tableView reloadData];

	[self focusFieldWithIdentifier:(self.firstText.length && !self.userId) ? @"phone" : @"first"];
}

- (void)closeTapped {
	[TGPresent dismissModal:self];
}

- (NSString *)phoneDigits {
	NSString *phone = TGStripPhoneFormatting(self.userId ? (self.phone ?: @"") : (self.phoneText ?: @""));
	return [phone stringByReplacingOccurrencesOfString:@"\\D" withString:@""
			options:NSRegularExpressionSearch
			range:NSMakeRange(0, phone.length)];
}

/// Telegram keeps Done inactive until there is a name and a number it could
/// dial; a disabled button says that without nagging in a sheet.
- (void)updateDoneState {
	BOOL ready = self.firstText.length > 0 && (self.userId || [self phoneDigits].length >= 5);
	self.doneItem.enabled = ready && !self.saving;
}

#pragma mark - country & live phone resolution

- (void)pickCountry {
	__weak typeof(self) weakSelf = self;
	[[TGAccountStore shared] countriesWithCompletion:^(NSArray *countries) {
		TGNewContactViewController *me = weakSelf;
		if (!me || !countries.count) return;
		NSUInteger cap = MIN(countries.count, (NSUInteger)30);
		NSMutableArray *choices = [NSMutableArray arrayWithCapacity:cap];
		NSMutableArray *picked = [NSMutableArray arrayWithCapacity:cap];
		for (NSUInteger i = 0; i < cap; i++) {
			NSDictionary *c = countries[i];
			NSString *name = c[@"name"] ?: c[@"code"] ?: @"";
			NSArray *codes = c[@"calling_codes"];
			NSString *cc = codes.count ? codes[0] : (c[@"callingCode"] ?: @"");
			if (!name.length || !cc.length) continue;
			[choices addObject:[NSString stringWithFormat:@"%@ (+%@)", name, cc]];
			[picked addObject:@{@"name" : name, @"code" : [@"+" stringByAppendingString:cc]}];
		}
		if (!choices.count) return;
		[TGAlertSheet showChoices:choices title:TGLocalized(@"Country") destructiveIndex:-1 inView:me.view onChoice:^(NSInteger index) {
			if (index < 0 || index >= (NSInteger)picked.count) return;
			NSDictionary *sel = picked[(NSUInteger)index];
			me.countryName = sel[@"name"];
			me.callingCode = sel[@"code"];
			me.countryRow[TGRowDetail] = me.countryName;
			me.phoneText = [me.callingCode stringByAppendingString:@" "];
			me.phoneRow[TGRowFieldText] = me.phoneText;
			[me updateDoneState];
			[me.tableView reloadData];
		}];
	}];
}

- (void)schedulePhoneResolve {
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(resolvePhoneNumber) object:nil];
	NSString *digits = [self phoneDigits];
	if (digits.length < 7) {
		self.resolveGeneration++;
		[self updateResolveStatus:@""];
		return;
	}
	[self performSelector:@selector(resolvePhoneNumber) withObject:nil afterDelay:0.4];
}

- (void)resolvePhoneNumber {
	NSString *digits = [self phoneDigits];
	if (digits.length < 7) return;
	NSInteger gen = ++self.resolveGeneration;
	[self updateResolveStatus:TGLocalized(@"Searching...")];
	__weak typeof(self) weakSelf = self;
	[[TGAccountStore shared] userForPhone:digits completion:^(NSDictionary *user) {
		TGNewContactViewController *me = weakSelf;
		if (!me || me.resolveGeneration != gen) return;
		if (user && [user[@"id"] longLongValue] > 0) {
			NSString *first = user[@"first_name"] ?: @"";
			NSString *last = user[@"last_name"] ?: @"";
			NSString *name = last.length ? [NSString stringWithFormat:@"%@ %@", first, last] : first;
			NSString *uname = user[@"username"];
			NSString *label = uname.length
					? [NSString stringWithFormat:@"Telegram: %@ (@%@)", name, uname]
					: [NSString stringWithFormat:@"Telegram: %@", name];
			[me updateResolveStatus:label];
		} else {
			[me updateResolveStatus:TGLocalized(@"Not on Telegram yet")];
		}
	}];
}

- (void)updateResolveStatus:(NSString *)status {
	self.resolveRow[TGRowTitle] = status ?: @"";
	if (self.sections.count > 1) {
		NSIndexPath *ip = [NSIndexPath indexPathForRow:2 inSection:1];
		if ([self.tableView numberOfSections] > 1 && [self.tableView numberOfRowsInSection:1] > 2) {
			[self.tableView reloadRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationNone];
		}
	}
}

#pragma mark - saving

- (void)beginSaving {
	self.saving = YES;
	[self.view endEditing:YES];
	UIBarButtonItem *activity = [TGBarItem activityItem];
	self.spinner = (UIActivityIndicatorView *)activity.customView;
	self.navigationItem.rightBarButtonItem = activity;
	[self updateDoneState];
}

- (void)endSaving {
	self.saving = NO;
	[self.spinner stopAnimating];
	self.spinner = nil;
	self.navigationItem.rightBarButtonItem = self.doneItem;
	[self updateDoneState];
}

/// The import makes the user when Telegram has never met the number; the
/// contact is what adds them, and it answers on the phone number either way.
- (void)save {
	NSString *first = [self.firstText stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	NSString *last  = [self.lastText stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	NSString *phone = TGStripPhoneFormatting(self.userId ? (self.phone ?: @"") : (self.phoneText ?: @""));

	if (!first.length || (!self.userId && [self phoneDigits].length < 5)){
		[TGAlertSheet showMessage:@"An error occurred."
							title:@"New Contact" inView:self.view];
		return;
	}

	[self beginSaving];
	__weak typeof(self) weakSelf = self;
	NSString *screenTitle = self.title.length ? self.title : @"New Contact";
	void (^finish)(BOOL, int64_t) = ^(BOOL ok, int64_t userId){
		TGNewContactViewController *me = weakSelf;
		if (!me)
			return;
		[me endSaving];
		if (!ok){
			[TGAlertSheet showMessage:@"An error occurred."
								title:screenTitle inView:me.view];
			return;
		}
		[TGAlertSheet showMessage:@"Done" title:screenTitle inView:me.view];
		// The form is presented modally from the contacts list and from a
		// profile; a pop on that navigation root does nothing. A pushed form
		// still goes back the way it came.
		if (me.presentingViewController &&
				me.navigationController.viewControllers.firstObject == me)
			[me dismissViewControllerAnimated:YES completion:nil];
		else
			[me.navigationController popViewControllerAnimated:YES];
	};

	// Importing by phone would need a number, and could make a second contact.
	NSDictionary *formattedNote = TGContactFormattedNote(self.noteText);
	if (self.saveToPhone && phone.length)
		[self saveContactToAddressBookFirst:first last:last phone:phone];

	if (self.userId){
		[[TGContactsStore shared] addContactWithUserId:self.userId
									  firstName:first
									   lastName:last
										  phone:phone
									 note:formattedNote
									 sharePhone:self.sharePhone
									 completion:^(BOOL ok){
			finish(ok, self.userId);
		}];
		return;
	}

	[[TGContactsStore shared] importContactNamed:first lastName:last phone:phone
							   completion:^(int64_t userId){
		TGNewContactViewController *me = weakSelf;
		if (!me)
			return;
		// A zero id means the import answered nothing: addContact would be
		// sent with user_id 0 and Telegram would refuse a contact that has no
		// person behind it.
		if (userId == 0) {
			[me endSaving];
			[TGAlertSheet showMessage:@"An error occurred."
								title:screenTitle inView:me.view];
			return;
		}
		[[TGContactsStore shared] addContactWithUserId:userId
									  firstName:first
									   lastName:last
										  phone:phone
									 note:formattedNote
									 sharePhone:me.sharePhone
									 completion:^(BOOL ok){
			finish(ok, userId);
		}];
	}];
}

- (void)saveContactToAddressBookFirst:(NSString *)first last:(NSString *)last phone:(NSString *)phone {
	if (ABAddressBookGetAuthorizationStatus() != kABAuthorizationStatusAuthorized)
		return;
	CFErrorRef err = NULL;
	ABAddressBookRef book = ABAddressBookCreateWithOptions(NULL, &err);
	if (!book){
		if (err) CFRelease(err);
		return;
	}
	ABRecordRef person = ABPersonCreate();
	if (first.length)
		ABRecordSetValue(person, kABPersonFirstNameProperty, (__bridge CFStringRef)first, NULL);
	if (last.length)
		ABRecordSetValue(person, kABPersonLastNameProperty, (__bridge CFStringRef)last, NULL);
	ABMutableMultiValueRef phones = ABMultiValueCreateMutable(kABMultiStringPropertyType);
	ABMultiValueAddValueAndLabel(phones, (__bridge CFStringRef)phone, kABPersonPhoneMobileLabel, NULL);
	ABRecordSetValue(person, kABPersonPhoneProperty, phones, NULL);
	CFRelease(phones);
	ABAddressBookAddRecord(book, person, NULL);
	ABAddressBookSave(book, NULL);
	CFRelease(person);
	CFRelease(book);
}

@end

// vim:ft=objc
