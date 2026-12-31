#import "TGObservers.h"
#import "TGPerformLater.h"
#import <AddressBook/AddressBook.h>
#import "TGContactsViewController.h"
#import "TGAccountStore.h"
#import "TGLocalization.h"
#import "TGNewContactViewController.h"
#import "TGChatViewController.h"
#import "TGContactsStore.h"
#import "TGGroupStore.h"
#import "TGGroupLogic.h"
#import "TGSendStore.h"
#import "TGMessageStore.h"
#import "TGProfileStore.h"
#import "TGSearchStore.h"
#import "TGCustomEmojiStore.h"
#import "TGIcons.h"
#import "TGTheme.h"
#import "TGStyle.h"
#import "TGAlertSheet.h"
#import "TGEmptyView.h"
#import "TGStatusText.h"
#import "TGContactSort.h"
#import "TGPeerRowCell.h"
#import "TGRows.h"
#import "TGBarItem.h"
#import "TGPresent.h"
#import "TGPageViewController.h"
#import "TGLabel.h"

@interface TGContactsViewController () <UISearchBarDelegate>
@property (nonatomic, strong) TGEmptyView *emptyView;
@property (nonatomic, strong) NSArray *users;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) NSArray *filteredUsers;
@property (nonatomic, strong) NSArray *serverSearchUsers;
@property (nonatomic, assign) NSInteger searchGeneration;
@property (nonatomic, assign) BOOL isSearching;
/// Who is ticked, while this screen is picking rather than opening.
@property (nonatomic, strong) NSMutableSet *picked;
/// How many contacts this account has uploaded from a phone's address book.
/// The footer is where it stays visible after an import.
@property (nonatomic, assign) NSInteger importedCount;
@property (nonatomic, assign) BOOL sortByLastSeen;
@property (nonatomic, assign) BOOL importedAddressBook;
- (void)updateSearchEmptyViewForQuery:(NSString *)query;
@end

static NSString *TGContactName(NSDictionary *u);

static NSString *const kTGBookAccessKey = @"TGAddressBookAccess";

/// What iOS said about the address book the last time it was asked. The
/// question goes to another process, and the first one held an iPod touch 4
/// for 0.5 s with Contacts half open.
static ABAuthorizationStatus TGBookAccess(void) {
	return (ABAuthorizationStatus)[[NSUserDefaults standardUserDefaults] integerForKey:kTGBookAccessKey];
}

/// Contacts grouped in the order the list already sorted them. The "#"
/// bucket always comes last, so it does not push A down the screen.
static NSArray *TGContactSections(NSArray *users) {
	NSMutableArray *sections = [NSMutableArray array];
	NSMutableDictionary *byTitle = [NSMutableDictionary dictionary];
	for (NSDictionary *user in users){
		NSString *title = TGContactSectionTitle(TGContactName(user));
		NSMutableArray *bucket = byTitle[title];
		if (!bucket){
			bucket = [NSMutableArray array];
			byTitle[title] = bucket;
			[sections addObject:@{@"title" : title, @"users" : bucket}];
		}
		[bucket addObject:user];
	}
	// "#" is appended last; then the letters are already in sorted-name order.
	NSArray *sorted = [sections sortedArrayUsingComparator:^NSComparisonResult(id a, id b){
		NSString *ta = a[@"title"], *tb = b[@"title"];
		if ([ta isEqualToString:@"#"]) return NSOrderedDescending;
		if ([tb isEqualToString:@"#"]) return NSOrderedAscending;
		return [ta localizedCaseInsensitiveCompare:tb];
	}];
	return sorted;
}

@implementation TGContactsViewController

- (instancetype)init {
	return [super initWithStyle:UITableViewStylePlain];
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindList;

	if ([self respondsToSelector:@selector(setEdgesForExtendedLayout:)])
		self.edgesForExtendedLayout = UIRectEdgeNone;

	if ([[NSUserDefaults standardUserDefaults] objectForKey:@"TGContactsSortByLastSeen"]) {
		self.sortByLastSeen = [[NSUserDefaults standardUserDefaults] boolForKey:@"TGContactsSortByLastSeen"];
	} else {
		self.sortByLastSeen = YES;
		[[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"TGContactsSortByLastSeen"];
	}

	self.picked = [NSMutableSet set];
	// A caller may already have named the screen (the New Message picker);
	// keep that title and treat it as a picker with no Sort/add controls.
	BOOL newMessagePicker = [self.title isEqualToString:@"New Message"];
	if (!self.title.length)
		self.title = [self isPicking]
				? (self.addingToChatId ? @"Add Members" : @"New Group")
				: @"Contacts";
	if ([self isPicking]){
		self.navigationItem.rightBarButtonItem = [TGBarItem
				itemWithTitle:(self.addingToChatId ? @"Add" : @"Create") primary:YES
					   target:self action:@selector(commitPicking)];
		self.navigationItem.rightBarButtonItem.enabled = NO;
	} else if (!newMessagePicker && !self.onSelectUser) {
		self.navigationItem.leftBarButtonItem = [TGBarItem itemWithTitle:@"Sort" primary:NO
				target:self action:@selector(sortTapped)];
		self.navigationItem.rightBarButtonItem = [TGBarItem itemWithRole:TGBarRoleAdd
				target:self action:@selector(addContactTapped)];
	}
	[[TGTheme shared] styleNavigationBar:self.navigationController.navigationBar];
	self.users = @[];
	self.sections = @[];
	self.tableView.rowHeight = TGMetricPersonRow;
	self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(TGMetricZero, TGMetricZero, self.view.bounds.size.width, TGMetricRow)];
	[[TGTheme shared] styleSearchBar:self.searchBar];
	self.searchBar.delegate = self;
	self.searchBar.placeholder = @"Search Contacts";
	self.searchBar.autocorrectionType = UITextAutocorrectionTypeNo;
	self.searchBar.autocapitalizationType = UITextAutocapitalizationTypeNone;
	// Keep the navigation title; the search field lives in the table header
	// (and scrolls with it), so "Contacts" and "New Message" stay visible.
	self.tableView.tableHeaderView = self.searchBar;
	// No separators drawn under the last contact, across the empty screen.
	self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
	self.view.backgroundColor = [[TGTheme shared] listBackgroundColour];
	[[TGTheme shared] stylePlainTable:self.tableView];

	__weak typeof(self) weakContacts = self;
	[TGObservers observe:TGThemeChangedNotification owner:self usingBlock:^(NSNotification *note){
		TGContactsViewController *me = weakContacts;
		[TGIcons flush];
		me.view.backgroundColor = [[TGTheme shared] listBackgroundColour];
		[[TGTheme shared] stylePlainTable:me.tableView];
		[[TGTheme shared] styleNavigationBar:me.navigationController.navigationBar];
		[[TGTheme shared] styleSearchBar:me.searchBar];
		[me.tableView reloadData];
	}];

	[TGObservers observe:TGCustomEmojiLoadedNotification owner:self usingBlock:^(NSNotification *note){
		TGContactsViewController *me = weakContacts;
		if (!me) return;
		[NSObject cancelPreviousPerformRequestsWithTarget:me selector:@selector(reloadVisibleRows) object:nil];
		[me performSelector:@selector(reloadVisibleRows) withObject:nil afterDelay:0.3];
	}];

	[self loadContacts];
	if (!self.isPicking && !self.onNewChannel && !self.onSelectUser)
		[self checkAndImportAddressBook];
}

- (void)reloadVisibleRows {
	// Off screen (a chat pushed over the tabs) every presence update still
	// rebuilt these rows: ~1% of the main thread in a chat scroll on the iPod
	// touch 4. viewWillAppear loads the contacts again anyway.
	if (!self.isViewLoaded || !self.view.window)
		return;
	NSArray *visible = [self.tableView indexPathsForVisibleRows];
	if (visible.count) {
		[self.tableView reloadRowsAtIndexPaths:visible withRowAnimation:UITableViewRowAnimationNone];
	}
}

- (void)sortTapped {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:@[(self.sortByLastSeen
								? [@"✓ " stringByAppendingString:TGLocalized(@"by Last Seen")]
								: @"by Last Seen"),
								(self.sortByLastSeen
								? @"by Name"
								: [@"✓ " stringByAppendingString:TGLocalized(@"by Name")])]
						title:@"Sort"
			 destructiveIndex:-1
					   inView:self.view
					 onChoice:^(NSInteger index){
		TGContactsViewController *me = weakSelf;
		if (!me) return;
		BOOL sortLastSeen = (index == 0);
		if (me.sortByLastSeen != sortLastSeen) {
			me.sortByLastSeen = sortLastSeen;
			[[NSUserDefaults standardUserDefaults] setBool:sortLastSeen forKey:@"TGContactsSortByLastSeen"];
			[me sortAndGroupContacts];
			[me.tableView reloadData];
		}
	}];
}

- (void)sortAndGroupContacts {
	if (self.sortByLastSeen) {
		self.users = TGContactsSortedByLastSeen(self.users);
	} else {
		self.users = TGContactsSortedByName(self.users);
	}
	[self rebuildSections];
}

- (NSArray *)sectionGroups {
	NSArray *users = self.isSearching ? self.filteredUsers : self.users;
	if (self.isSearching || self.sortByLastSeen)
		return @[@{@"title" : @"", @"users" : users ?: @[]}];
	return TGContactSections(users ?: @[]);
}

- (void)rebuildSections {
	NSMutableArray *sections = [NSMutableArray array];
	if (self.onNewChannel && !self.isSearching){
		__weak typeof(self) weakSelf = self;
		// Official's compose rows (D7): a line glyph and accent words, left
		// aligned over the contacts, as ContactListActionItem draws them.
		NSDictionary *group = TGAddGlyphRow(TGLocalized(@"New Group"), @"contacts", ^{
			TGContactsViewController *me = weakSelf;
			TGContactsViewController *members = [[TGContactsViewController alloc] init];
			members.picksGroupMembers = YES;
			[me.navigationController pushViewController:members animated:YES];
		});
		NSDictionary *secret = TGAddGlyphRow(TGLocalized(@"New Secret Chat"), @"lock", ^{
			TGContactsViewController *me = weakSelf;
			if (!me) return;
			TGContactsViewController *picker = [[TGContactsViewController alloc] init];
			picker.title = TGLocalized(@"New Secret Chat");
			picker.hidesBottomBarWhenPushed = YES;
			__weak typeof(picker) weakPicker = picker;
			picker.onSelectUser = ^(NSDictionary *user){
				int64_t uid = [user[@"id"] longLongValue];
				if (!uid) return;
				NSString *title = TGContactName(user);
				[[TGProfileStore shared] createSecretChatWithUser:uid completion:^(int64_t chatId){
					TGContactsViewController *p = weakPicker;
					if (!p || !chatId) return;
					TGChatViewController *chat = [[TGChatViewController alloc] init];
					chat.chatId = chatId;
					chat.chatTitle = title;
					chat.hidesBottomBarWhenPushed = YES;
					[p.navigationController pushViewController:chat animated:YES];
				}];
			};
			[me.navigationController pushViewController:picker animated:YES];
		});
		NSDictionary *channel = TGAddGlyphRow(TGLocalized(@"New Channel"), @"chats", ^{
			void (^run)(void) = weakSelf.onNewChannel;
			if (run)
				run();
		});
		[sections addObject:TGSection(nil, nil, @[group, secret, channel])];
	} else if (![self isPicking] && !self.onNewChannel && !self.onSelectUser && !self.isSearching) {
		__weak typeof(self) weakSelf = self;
		NSMutableArray *topRows = [NSMutableArray array];
		[topRows addObject:TGAddGlyphRow(TGLocalized(@"Invite Friends"), @"share", ^{
			[weakSelf inviteFriendsTapped];
		})];
		ABAuthorizationStatus auth = TGBookAccess();
		if (auth != kABAuthorizationStatusAuthorized) {
			NSString *syncTitle = (auth == kABAuthorizationStatusDenied || auth == kABAuthorizationStatusRestricted)
					? TGLocalized(@"Contacts Access Denied")
					: TGLocalized(@"Sync Contacts");
			[topRows addObject:TGAddGlyphRow(syncTitle, @"contacts", ^{
				[weakSelf syncContactsTapped];
			})];
		}
		[sections addObject:TGSection(nil, nil, topRows)];
	}
	for (NSDictionary *group in [self sectionGroups]){
		NSArray *users = group[@"users"];
		NSMutableArray *rows = [NSMutableArray arrayWithCapacity:users.count];
		for (NSDictionary *user in users)
			[rows addObject:[self rowForUser:user]];
		NSString *header = [group[@"title"] length] ? group[@"title"] : nil;
		[sections addObject:TGSection(header, nil, rows)];
	}
	if (self.isSearching && ![self isPicking] && !self.onSelectUser){
		__weak typeof(self) weakSelf = self;
		NSDictionary *addRow = TGAddGlyphRow(TGLocalized(@"Add Contact"), @"add", ^{
			[weakSelf addContactTapped];
		});
		[sections addObject:TGSection(nil, nil, @[addRow])];
	}
	self.sections = sections;
}

- (NSMutableDictionary *)rowForUser:(NSDictionary *)u {
	NSString *name = TGContactName(u);
	NSNumber *userId = u[@"id"];
	int64_t uid = [userId longLongValue];
	int64_t statusEmojiId = [[TGProfileStore shared] emojiStatusIdForUser:uid];

	NSString *subtitle = @"";
	BOOL online = NO;
	NSString *presence = TGStatusTextFromTDStatus(u[@"status"]);
	if (presence.length) {
		subtitle = presence;
		online = [u[@"status"][@"@type"] isEqualToString:@"userStatusOnline"];
	} else if ([u[@"username"] length]) {
		subtitle = [@"@" stringByAppendingString:u[@"username"]];
		online = YES;
	} else if ([u[@"phone"] length]) {
		subtitle = [NSString stringWithFormat:@"+%@", u[@"phone"]];
	}

	if ([u[@"is_scam"] boolValue])
		subtitle = subtitle.length ? [NSString stringWithFormat:@"%@ · %@", TGLocalized(@"SCAM"), subtitle] : TGLocalized(@"SCAM");
	else if ([u[@"is_fake"] boolValue])
		subtitle = subtitle.length ? [NSString stringWithFormat:@"%@ · %@", TGLocalized(@"FAKE"), subtitle] : TGLocalized(@"FAKE");

	__weak typeof(self) weakSelf = self;
	NSMutableDictionary *row = TGPeerRow(userId, name, subtitle, ^{
		[weakSelf selectUser:u];
	});
	row[TGRowAvatarUser] = @YES;
	row[TGRowOnline] = @(online);
	if ([u[@"is_verified"] boolValue])
		row[TGRowVerified] = @YES;
	if ([u[@"is_premium"] boolValue])
		row[TGRowPremium] = @YES;
	if (statusEmojiId > 0)
		row[TGRowStatusEmojiId] = @(statusEmojiId);
	if ([self isPicking]){
		row[TGRowAccessory] = TGRowAccessoryCheck;
		row[TGRowChecked] = @([self.picked containsObject:userId]);
	}
	return row;
}

- (void)addContactTapped {
	TGNewContactViewController *vc = [[TGNewContactViewController alloc] init];
	[TGPresent presentModal:vc kind:TGModalForm from:self];
}

#pragma mark - invite & phone book import

- (void)inviteFriendsTapped {
	__weak typeof(self) weakSelf = self;
	[[TGAccountStore shared] accountUsernamesWithCompletion:^(NSDictionary *usernames) {
		TGContactsViewController *me = weakSelf;
		if (!me) return;
		NSString *link = TGAccountInviteLinkFromUsernames(usernames);
		NSString *text = [NSString stringWithFormat:@"%@ %@",
				TGLocalized(@"Hey, I'm using Telegram to chat. Join me! Download it here:"), link];
		[TGPresent shareItems:@[text, [NSURL URLWithString:link]] from:me sourceView:me.view];
	}];
}

- (void)checkAndImportAddressBook {
	__weak typeof(self) weakSelf = self;
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		ABAuthorizationStatus access = ABAddressBookGetAuthorizationStatus();
		dispatch_async(dispatch_get_main_queue(), ^{
			TGContactsViewController *me = weakSelf;
			if (access != TGBookAccess()) {
				[[NSUserDefaults standardUserDefaults] setInteger:access forKey:kTGBookAccessKey];
				[me rebuildSections];
				[me.tableView reloadData];
			}
			if (access == kABAuthorizationStatusAuthorized && !me.importedAddressBook)
				[me importAddressBookContacts];
		});
	});
}

- (void)syncContactsTapped {
	ABAuthorizationStatus auth = ABAddressBookGetAuthorizationStatus();
	if (auth == kABAuthorizationStatusDenied || auth == kABAuthorizationStatusRestricted) {
		[TGAlertSheet showMessage:TGLocalized(@"Allow Telegram to access your contacts in iOS Settings.")
							title:TGLocalized(@"Contacts")
						   inView:self.view];
		return;
	}
	if (auth == kABAuthorizationStatusAuthorized) {
		[self importAddressBookContacts];
		return;
	}
	[self requestAddressBookPermissionAndImport:YES];
}

- (void)requestAddressBookPermissionAndImport:(BOOL)showFeedback {
	CFErrorRef err = NULL;
	ABAddressBookRef book = ABAddressBookCreateWithOptions(NULL, &err);
	if (!book) {
		if (err) CFRelease(err);
		return;
	}
	__weak typeof(self) weakSelf = self;
	ABAddressBookRequestAccessWithCompletion(book, ^(bool granted, CFErrorRef error) {
		(void)error;
		CFRelease(book);
		dispatch_async(dispatch_get_main_queue(), ^{
			TGContactsViewController *me = weakSelf;
			if (!me) return;
			[me checkAndImportAddressBook];
			if (!granted && showFeedback) {
				[TGAlertSheet showMessage:TGLocalized(@"Allow Telegram to access your contacts in iOS Settings.")
									title:TGLocalized(@"Contacts")
								   inView:me.view];
			}
		});
	});
}

- (void)importAddressBookContacts {
	self.importedAddressBook = YES;
	__weak typeof(self) weakSelf = self;
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		CFErrorRef err = NULL;
		ABAddressBookRef book = ABAddressBookCreateWithOptions(NULL, &err);
		if (!book) {
			if (err) CFRelease(err);
			return;
		}
		CFArrayRef people = ABAddressBookCopyArrayOfAllPeople(book);
		NSMutableArray *raw = [NSMutableArray array];
		if (people) {
			CFIndex count = CFArrayGetCount(people);
			for (CFIndex i = 0; i < count; i++) {
				ABRecordRef person = CFArrayGetValueAtIndex(people, i);
				NSString *first = (__bridge_transfer NSString *)ABRecordCopyValue(person, kABPersonFirstNameProperty) ?: @"";
				NSString *last = (__bridge_transfer NSString *)ABRecordCopyValue(person, kABPersonLastNameProperty) ?: @"";
				ABMultiValueRef phones = ABRecordCopyValue(person, kABPersonPhoneProperty);
				if (phones) {
					CFIndex pcount = ABMultiValueGetCount(phones);
					for (CFIndex j = 0; j < pcount; j++) {
						NSString *num = (__bridge_transfer NSString *)ABMultiValueCopyValueAtIndex(phones, j);
						if (num.length) {
							[raw addObject:@{
								@"firstName" : first,
								@"lastName"  : last,
								@"phone"     : num,
							}];
						}
					}
					CFRelease(phones);
				}
			}
			CFRelease(people);
		}
		CFRelease(book);
		dispatch_async(dispatch_get_main_queue(), ^{
			[[TGContactsStore shared] importPhoneBookContacts:raw completion:^(NSInteger importedCount) {
				TGContactsViewController *me = weakSelf;
				if (!me) return;
				me.importedCount = importedCount;
				[me updateImportedFooter];
				[me loadContacts];
			}];
		});
	});
}

/// The count is the account's, not the list's: TDLib answers it separately,
/// and after an import it is the only place the result is visible.
- (void)updateImportedFooter {
	UILabel *footer = TGLabelWith(TGLabelCaption, CGRectMake(0, 0, self.view.bounds.size.width, TGMetricLineRow), nil);
	footer.text = self.importedCount
			? TGLocalizedPluralValue(@"%@ contact", @"%@ contacts",
					[NSString stringWithFormat:@"%ld", (long)self.importedCount],
					self.importedCount)
			: @"Contacts";
	footer.textAlignment = NSTextAlignmentCenter;
	self.tableView.tableFooterView = footer;
}

- (void)loadContacts {
	__weak typeof(self) weakSelf = self;
	[[TGContactsStore shared] importedContactCountWithCompletion:^(NSInteger count){
		TGContactsViewController *me = weakSelf;
		if (!me)
			return;
		me.importedCount = count;
		[me updateImportedFooter];
	}];
	[[TGContactsStore shared] contactsWithCompletion:^(NSArray *users){
		TGContactsViewController *me = weakSelf;
		if (!me)
			return;
		me.users = users ?: @[];
		[me sortAndGroupContacts];
		[me.tableView reloadData];

		if (me.users.count == 0) {
			if (!me.emptyView) {
				me.emptyView = [TGEmptyView emptyViewWithFrame:me.view.bounds
				                                         image:[TGIcons emptyContactsIllustration]
				                                         title:@"Contacts"
				                                      subtitle:nil
				                                   buttonTitle:@"Add Contact"
				                                        target:me
				                                        action:@selector(addContactTapped)];
				[me.view addSubview:me.emptyView];
			}
			me.emptyView.hidden = NO;
		} else if (me.emptyView) {
			me.emptyView.hidden = YES;
		}
	}];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[[TGTheme shared] styleNavigationBar:self.navigationController.navigationBar];
	if (!self.users.count)
		[self loadContacts];
	if (!self.isPicking && !self.onNewChannel && !self.onSelectUser)
		[self checkAndImportAddressBook];
}

- (void)reloadTableDebounced {
	TGPerformLater(self, @selector(reloadTableWhenStill), 0.05, nil);
}

- (void)reloadTableWhenStill {
	if (self.tableView.isDragging || self.tableView.isDecelerating) {
		[self performSelector:@selector(reloadTableWhenStill) withObject:nil afterDelay:0.25];
		return;
	}
	[self.tableView reloadData];
}

static NSString *TGContactName(NSDictionary *u) {
	return TGContactDisplayName(u);
}

#pragma mark - search bar

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
	NSString *trimmed = [searchText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (!trimmed.length) {
		self.searchGeneration++;
		self.isSearching = NO;
		self.filteredUsers = @[];
		self.serverSearchUsers = @[];
		[self updateSearchEmptyViewForQuery:nil];
		[self rebuildSections];
		[self.tableView reloadData];
		return;
	}
	self.isSearching = YES;
	NSString *query = [trimmed lowercaseString];
	NSMutableArray *matches = [NSMutableArray array];
	for (NSDictionary *user in self.users) {
		NSString *first = [user[@"first_name"] lowercaseString] ?: @"";
		NSString *last = [user[@"last_name"] lowercaseString] ?: @"";
		NSString *full = [NSString stringWithFormat:@"%@ %@", first, last];
		NSString *uname = [user[@"username"] lowercaseString] ?: @"";
		NSString *phone = user[@"phone"] ?: @"";
		if ([first rangeOfString:query].location != NSNotFound ||
			[last rangeOfString:query].location != NSNotFound ||
			[full rangeOfString:query].location != NSNotFound ||
			[uname rangeOfString:query].location != NSNotFound ||
			[phone rangeOfString:query].location != NSNotFound) {
			[matches addObject:user];
		}
	}
	self.filteredUsers = matches;
	[self updateSearchEmptyViewForQuery:trimmed];
	[self rebuildSections];
	[self.tableView reloadData];

	NSInteger gen = ++self.searchGeneration;
	__weak typeof(self) weakSelf = self;
	[[TGSearchStore shared] searchContactsForQuery:trimmed completion:^(NSArray *users){
		TGContactsViewController *me = weakSelf;
		if (!me || me.searchGeneration != gen || !me.isSearching)
			return;
		me.serverSearchUsers = users ?: @[];
		me.filteredUsers = TGContactsMergeSearchResults(matches, me.serverSearchUsers);
		[me updateSearchEmptyViewForQuery:trimmed];
		[me rebuildSections];
		[me.tableView reloadData];
	}];
}

- (void)updateSearchEmptyViewForQuery:(NSString *)query {
	if (self.isSearching && self.filteredUsers.count == 0 && query.length){
		[self showEmptyWithImage:nil title:TGLocalized(@"No matching\ncontacts found")
				subtitle:nil];
	} else if (self.tableView.backgroundView){
		[self hideEmpty];
	}
}

- (void)searchBarTextDidBeginEditing:(UISearchBar *)searchBar {
	[searchBar setShowsCancelButton:YES animated:YES];
}

- (void)searchBarCancelButtonClicked:(UISearchBar *)searchBar {
	searchBar.text = @"";
	[searchBar setShowsCancelButton:NO animated:YES];
	[searchBar resignFirstResponder];
	self.isSearching = NO;
	self.filteredUsers = @[];
	[self updateSearchEmptyViewForQuery:nil];
	[self rebuildSections];
	[self.tableView reloadData];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
	[searchBar resignFirstResponder];
}

- (NSArray *)sectionIndexTitlesForTableView:(UITableView *)tableView {
	(void)tableView;
	if (self.isSearching || self.sortByLastSeen)
		return nil;
	// A short list reads worse with a rail down the side; Telegram keeps it
	// for an address book that is actually long.
	if (self.sections.count < 8)
		return nil;
	NSMutableArray *titles = [NSMutableArray array];
	for (NSDictionary *section in self.sections){
		NSString *title = section[@"header"];
		[titles addObject:title.length ? title : @""];
	}
	return titles;
}

- (NSInteger)tableView:(UITableView *)tableView
 sectionForSectionIndexTitle:(NSString *)title atIndex:(NSInteger)index {
	(void)tableView;
	(void)title;
	return index;
}

- (void)selectUser:(NSDictionary *)u {
	if (self.onSelectUser) {
		self.onSelectUser(u);
		return;
	}
	if ([self isPicking]){
		[self togglePickedUser:u];
		return;
	}
	NSString *name = TGContactName(u);
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] privateChatWithUser:[u[@"id"] longLongValue]
								completion:^(int64_t chatId){
		TGContactsViewController *me = weakSelf;
		if (!me || chatId == 0)
			return;
		TGChatViewController *vc = [[TGChatViewController alloc] init];
		vc.chatId = chatId;
		vc.chatTitle = name;
		vc.hidesBottomBarWhenPushed = YES;
		[me.navigationController pushViewController:vc animated:YES];
	}];
}

- (void)togglePickedUser:(NSDictionary *)u {
	NSNumber *userId = u[@"id"];
	if ([self.picked containsObject:userId])
		[self.picked removeObject:userId];
	else
		[self.picked addObject:userId];
	self.navigationItem.rightBarButtonItem.enabled = self.picked.count > 0;
	[self rebuildSections];
	[self.tableView reloadData];
}

/// Either mode ticks rows; the difference is what the button at the top does
/// with them.
- (BOOL)isPicking {
	return self.picksGroupMembers || self.addingToChatId != 0;
}

/// A group needs a name and at least one other person - TDLib refuses an
/// empty one - so the name is asked for once the picking is done.
- (void)commitPicking {
	NSArray *userIds = self.picked.allObjects;
	if (!userIds.count)
		return;

	__weak typeof(self) weakSelf = self;
	if (self.addingToChatId){
		int64_t chatId = self.addingToChatId;
		// One person is addChatMember, the request their own client sends
		// when a profile's "Add to Group" names a single user; the batch
		// form is for the picker's many. Same answer either way.
		if (userIds.count == 1){
			NSNumber *only = userIds.firstObject;
			[[TGContactsStore shared] addUser:only.longLongValue
								toChat:chatId
							completion:^(BOOL ok, NSArray *refused, NSString *why){
				TGContactsViewController *me = weakSelf;
				if (why)
					[me offerInviteLinkTo:refused chat:chatId why:why over:me.navigationController.view];
				else if (!ok)
					[TGAlertSheet showMessage:@"An error occurred."
										  title:@"Add Members" inView:me.view];
				[me.navigationController popViewControllerAnimated:YES];
			}];
			return;
		}
		// One request for the whole pick: the N-request loop this replaced
		// answered the server once per contact and could strand half of the
		// batch on a slow connection.
		[[TGContactsStore shared] addUsers:userIds toChat:chatId completion:^(BOOL ok, NSArray *refused, NSString *why){
			TGContactsViewController *me = weakSelf;
			if (why)
				[me offerInviteLinkTo:refused chat:chatId why:why over:me.navigationController.view];
			else if (!ok)
				[TGAlertSheet showMessage:@"An error occurred."
									title:@"Add Members" inView:me.view];
			[me.navigationController popViewControllerAnimated:YES];
		}];
		return;
	}

	[self openNewGroupFormWithUsers:userIds];
}

/// People who cannot be added get the group's link in a private message, once
/// asked (official SendInviteLinkScreen).
- (void)offerInviteLinkTo:(NSArray *)userIds chat:(int64_t)chatId why:(NSString *)why over:(UIView *)host {
	__weak UIView *weakHost = host;
	userIds = [userIds filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSNumber *userId, NSDictionary *b){
		return TGRefusedMemberTakesLink(userId);
	}]];
	if (!userIds.count){
		[TGAlertSheet showMessage:why title:nil inView:host];
		return;
	}
	[[TGGroupStore shared] inviteLinksForChat:chatId completion:^(NSArray *links){
		NSString *link = TGInviteLinkPreferred(links)[@"link"];
		UIView *view = weakHost;
		if (!view)
			return;
		if (!link.length){
			// No link to offer: the admins keep it to themselves.
			NSString *text = userIds.count == 1
					? TGLocalizedFormat(@"%@ can only be invited via an invite link.\nHowever the admin of this group restricts you from sharing invite links.",
							[[TGMessageStore shared] nameForUserId:[userIds[0] longLongValue]] ?: @"")
					: TGLocalizedPlural(@"%d user can only be invited via an invite link.\nHowever the admin of this group restricts you from sharing invite links.",
							@"%d users can only be invited via an invite link.\nHowever the admin of this group restricts you from sharing invite links.", (NSInteger)userIds.count);
			[TGAlertSheet showMessage:text title:TGLocalized(@"You can't create a link") inView:view];
			return;
		}
		[TGAlertSheet showConfirm:why title:TGLocalized(@"Invite via Link")
						   action:TGLocalized(@"Send Invite Link") destructive:NO inView:view onConfirm:^{
			for (NSNumber *userId in userIds)
				[[TGMessageStore shared] privateChatWithUser:userId.longLongValue completion:^(int64_t privateId){
					if (privateId)
						[[TGSendStore shared] sendText:link toChat:privateId thread:0];
				}];
		}];
	}];
}

/// Official CreateGroupController: the name, then the people picked, and
/// Create in the bar. ponytail: no photo at creation; Set Group Photo is one
/// tap away on the new group's edit page.
- (void)openNewGroupFormWithUsers:(NSArray *)userIds {
	__weak typeof(self) weakSelf = self;
	__block NSString *name = @"";
	TGPageTemplate *template = [TGPageTemplate templateWithKind:TGPageKindForm];
	template.title = TGLocalized(@"New Group");
	template.barActionTitle = TGLocalized(@"Create");
	TGPageViewController *form = [[TGPageViewController alloc] initWithTemplate:template];
	form.hidesBottomBarWhenPushed = YES;
	__weak TGPageViewController *weakForm = form;
	NSMutableArray *people = [NSMutableArray array];
	for (NSNumber *userId in userIds) {
		NSMutableDictionary *row = TGPeerRow(userId, [[TGMessageStore shared] nameForUserId:userId.longLongValue], nil, nil);
		row[TGRowAvatarUser] = @YES;
		[people addObject:row];
	}
	NSMutableDictionary *field = TGFieldRow(TGLocalized(@"Group Name"), @"", ^(NSString *text){
		name = text ?: @"";
	});
	form.sections = @[
		TGSection(nil, nil, @[field]),
		TGSection(TGLocalizedPlural(@"%d member", @"%d members", (NSInteger)userIds.count), nil, people),
	];
	form.onBarAction = ^{
		NSString *title = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
		if (!title.length)
			return;
		[[TGContactsStore shared] createGroupNamed:title withUsers:userIds
				completion:^(int64_t chatId, NSArray *failed, NSString *why){
			TGContactsViewController *me = weakSelf;
			TGPageViewController *shown = weakForm;
			if (!chatId){
				[TGAlertSheet showMessage:TGLocalized(@"An error occurred.") title:TGLocalized(@"New Group")
						inView:shown.view ?: me.view];
				return;
			}
			TGChatViewController *chat = [[TGChatViewController alloc] init];
			chat.chatId = chatId;
			chat.chatTitle = title;
			chat.hidesBottomBarWhenPushed = YES;
			// The new group replaces the picker and the form: going back from
			// it belongs in the chat list.
			NSMutableArray *stack = [me.navigationController.viewControllers mutableCopy];
			[stack removeObject:shown];
			[stack removeObject:me];
			[stack addObject:chat];
			[me.navigationController setViewControllers:stack animated:YES];
			if (why)
				[me offerInviteLinkTo:failed chat:chatId why:why over:chat.view];
		}];
	};
	[TGPresent openController:form from:self];
}

- (void)dealloc {
	_searchBar.delegate = nil;
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

/// The system's caption is grey on grey over a dark list, which is what
/// this screen had: every other list styles its own.

@end

// vim:ft=objc
