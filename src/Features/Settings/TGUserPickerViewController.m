//
// TGUserPickerViewController.m - contact picker for privacy exception lists.
//
#import "TGUserPickerViewController.h"
#import "TGLocalization.h"
#import "TGRows.h"
#import "TGAccountStore.h"
#import "TGMessageStore.h"
#import "TGBarItem.h"
#import "TGAlertSheet.h"


@interface TGUserPickerViewController ()
@property (nonatomic, strong) NSMutableSet *selectedIds;
@property (nonatomic, strong) NSArray *contacts;
@property (nonatomic, copy) NSString *pickerTitle;
- (void)rebuildSections;
- (void)toggleContact:(NSDictionary *)contact;
@end

@implementation TGUserPickerViewController

- (instancetype)initWithSelectedUserIds:(NSSet *)userIds title:(NSString *)title {
	self = [super init];
	if (self) {
		_selectedIds = [NSMutableSet setWithSet:userIds ?: [NSSet set]];
		_pickerTitle = [title copy] ?: TGLocalized(@"Add Users");
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindPicker;
	self.title = self.pickerTitle;
	self.navigationItem.rightBarButtonItem =
			[TGBarItem itemWithRole:TGBarRoleDone
					target:self action:@selector(doneTapped)];
	[self rebuildSections];
	[self loadContacts];
}

- (void)loadContacts {
	__weak typeof(self) weakSelf = self;
	[[TGAccountStore shared] contactsWithCompletion:^(NSArray *contacts){
		dispatch_async(dispatch_get_main_queue(), ^{
			weakSelf.contacts = contacts ?: @[];
			[weakSelf rebuildSections];
			[weakSelf.tableView reloadData];
		});
	}];
}

- (void)doneTapped {
	if (self.onDone) {
		self.onDone([self.selectedIds copy]);
	}
	[self.navigationController popViewControllerAnimated:YES];
}

- (NSString *)nameForContact:(NSDictionary *)contact {
	NSString *first = contact[@"first_name"] ?: @"";
	NSString *last = contact[@"last_name"] ?: @"";
	NSString *name = [[NSString stringWithFormat:@"%@ %@", first, last]
			stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
	if (!name.length)
		name = contact[@"username"] ?: TGLocalized(@"User");
	return name;
}

- (void)rebuildSections {
	NSMutableArray *rows = [NSMutableArray arrayWithCapacity:self.contacts.count];
	__weak typeof(self) weakSelf = self;
	for (NSDictionary *contact in self.contacts){
		NSNumber *uid = contact[@"id"] ?: @([contact[@"user_id"] longLongValue]);
		NSString *username = contact[@"username"];
		NSString *detail = username.length
				? [@"@" stringByAppendingString:username]
				: (contact[@"phone"] ?: @"");
		NSMutableDictionary *row = TGPeerRow(uid, [self nameForContact:contact],
				detail, nil);
		row[TGRowAvatarUser] = @YES;
		row[TGRowAccessory] = TGRowAccessoryCheck;
		row[TGRowChecked] = @([self.selectedIds containsObject:uid]);
		row[TGRowTap] = ^{ [weakSelf toggleContact:contact]; };
		[rows addObject:row];
	}
	NSMutableArray *sections = [NSMutableArray array];
	if (self.categoryTitle)
		[sections addObject:TGSection(TGLocalized(@"USER TYPES"), nil, @[
			TGCheckRow(self.categoryTitle, nil, self.categorySelected, ^{
				weakSelf.categorySelected = !weakSelf.categorySelected;
				[weakSelf rebuildSections];
				[weakSelf.tableView reloadData];
			}),
		])];
	NSMutableArray *groups = [NSMutableArray array];
	if (self.offersGroups)
		for (NSDictionary *chat in [TGMessageStore shared].chats){
			if (![chat[@"isGroup"] boolValue] || [chat[@"isChannel"] boolValue] || !chat[@"id"])
				continue;
			NSMutableDictionary *row = TGPeerRow(chat[@"id"], chat[@"title"], nil, nil);
			row[TGRowAccessory] = TGRowAccessoryCheck;
			row[TGRowChecked] = @([self.selectedIds containsObject:chat[@"id"]]);
			row[TGRowTap] = ^{ [weakSelf toggleContact:chat]; };
			[groups addObject:row];
		}
	[sections addObject:TGSection(groups.count ? TGLocalized(@"CONTACTS") : nil, nil, rows)];
	if (groups.count)
		[sections addObject:TGSection(TGLocalized(@"GROUPS"), nil, groups)];
	self.sections = sections;
}

- (void)toggleContact:(NSDictionary *)contact {
	NSNumber *uid = contact[@"id"] ?: @([contact[@"user_id"] longLongValue]);
	if (!uid)
		return;
	if ([self.selectedIds containsObject:uid])
		[self.selectedIds removeObject:uid];
	else if (self.maxCount == 1)
		// One person: the tick moves.
		[self.selectedIds setSet:[NSSet setWithObject:uid]];
	else if (self.maxCount && self.selectedIds.count >= self.maxCount){
		[TGAlertSheet showMessage:self.maxCountText title:nil inView:self.view];
		return;
	} else
		[self.selectedIds addObject:uid];
	[self rebuildSections];
	[self.tableView reloadData];
}

@end
