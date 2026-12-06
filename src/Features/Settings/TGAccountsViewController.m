#import "TGAccountsViewController.h"
#import "TGAccountStore.h"
#import "TGAlertSheet.h"
#import "TGLocalization.h"
#import "TGRows.h"

@implementation TGAccountsViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindList;
	self.title = TGLocalized(@"Switch Account");
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self rebuildSections];
}

- (void)rebuildSections {
	__weak typeof(self) weakSelf = self;
	NSArray *slots = [TGAccountStore accountSlots];
	NSInteger active = [TGAccountStore activeAccountSlot];
	NSMutableArray *rows = [NSMutableArray array];
	for (NSDictionary *slot in slots){
		NSInteger index = [slot[@"slot"] integerValue];
		BOOL isActive = index == active;
		NSMutableDictionary *row = TGPeerRow(slot[@"userId"], TGAccountSlotTitle(slot),
				[slot[@"phone"] length] ? slot[@"phone"] : nil, ^{
			[weakSelf openSlot:index];
		});
		row[TGRowRawTitle] = @YES;
		// Another account's picture lives in its own TDLib directory, which
		// the running client cannot look up: it is read from the stored path.
		// The active one comes through the avatar store as everywhere else.
		UIImage *photo = [slot[@"photo"] length]
				? [UIImage imageWithContentsOfFile:slot[@"photo"]] : nil;
		if (photo)
			row[TGRowAvatarImage] = photo;
		else if (isActive)
			row[TGRowAvatarUser] = @YES;
		if (isActive)
			row[TGRowChecked] = @YES;
		row[TGRowPremium] = slot[@"premium"];
		if ([slot[@"unread"] integerValue] > 0)
			row[TGRowBadge] = slot[@"unread"];
		[rows addObject:row];
	}
	if ((NSInteger)slots.count < [TGAccountStore accountSlotLimit])
		[rows addObject:TGAddRow(@"Add Account", ^{ [weakSelf addAccount]; })];
	self.sections = @[TGSection(nil, nil, rows)];
	[self reloadRows];
}

- (void)openSlot:(NSInteger)slot {
	if (slot != [TGAccountStore activeAccountSlot])
		[[TGAccountStore shared] switchToAccountSlot:slot];
	[self.navigationController popViewControllerAnimated:YES];
}

/// A new slot is switched to at once, so it lands on the login screen.
- (void)addAccount {
	NSInteger slot = [TGAccountStore addAccount];
	if (slot >= 0)
		[[TGAccountStore shared] switchToAccountSlot:slot];
	[self.navigationController popViewControllerAnimated:YES];
}

#pragma mark - swipe to log out

- (NSInteger)slotAtIndexPath:(NSIndexPath *)indexPath {
	NSArray *slots = [TGAccountStore accountSlots];
	if (indexPath.section != 0 || indexPath.row >= (NSInteger)slots.count)
		return -1;
	return [slots[(NSUInteger)indexPath.row][@"slot"] integerValue];
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
	return [self slotAtIndexPath:indexPath] >= 0;
}

- (NSString *)tableView:(UITableView *)tableView
		titleForDeleteConfirmationButtonForRowAtIndexPath:(NSIndexPath *)indexPath {
	return TGLocalized(@"Log Out");
}

- (void)tableView:(UITableView *)tableView
		commitEditingStyle:(UITableViewCellEditingStyle)editingStyle
		 forRowAtIndexPath:(NSIndexPath *)indexPath {
	NSInteger slot = [self slotAtIndexPath:indexPath];
	if (editingStyle != UITableViewCellEditingStyleDelete || slot < 0)
		return;
	__weak typeof(self) weakSelf = self;
	// The same question Settings' own Log out asks.
	[TGAlertSheet showConfirm:@"Are you sure you want to log out from this device?"
						title:@"Log out?"
					   action:TGLocalized(@"Log Out")
				  destructive:YES
					   inView:self.view
					onConfirm:^{
		[[TGAccountStore shared] logOutAccountSlot:slot];
		[weakSelf.navigationController popViewControllerAnimated:YES];
	}];
	[tableView setEditing:NO animated:YES];
}

@end
