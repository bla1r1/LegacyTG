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
	self.sections = @[TGSection(nil, nil, [TGAccountsViewController accountRowsWithActive:YES
			host:self done:^{ [weakSelf.navigationController popViewControllerAnimated:YES]; }])];
	[self reloadRows];
}

+ (NSArray *)accountRowsWithActive:(BOOL)withActive host:(UIViewController *)host
							  done:(void (^)(void))done {
	__weak UIViewController *weakHost = host;
	NSArray *slots = [TGAccountStore accountSlots];
	NSInteger active = [TGAccountStore activeAccountSlot];
	NSMutableArray *rows = [NSMutableArray array];
	for (NSDictionary *slot in slots){
		NSInteger index = [slot[@"slot"] integerValue];
		BOOL isActive = index == active;
		if (isActive && !withActive)
			continue;
		NSMutableDictionary *row = TGPeerRow(slot[@"userId"], TGAccountSlotTitle(slot),
				[slot[@"phone"] length] ? slot[@"phone"] : nil, ^{
			if (index != [TGAccountStore activeAccountSlot])
				[[TGAccountStore shared] switchToAccountSlot:index];
			if (done)
				done();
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
		row[TGRowSwipeTitle] = @"Log Out";
		row[TGRowSwipe] = ^{
			UIViewController *screen = weakHost;
			// The same question Settings' own Log out asks.
			[TGAlertSheet showConfirm:@"Are you sure you want to log out from this device?"
								title:@"Log out?"
							   action:TGLocalized(@"Log Out")
						  destructive:YES
							   inView:screen.view
							onConfirm:^{
				[[TGAccountStore shared] logOutAccountSlot:index];
				if (done)
					done();
			}];
		};
		[rows addObject:row];
	}
	if ((NSInteger)slots.count < [TGAccountStore accountSlotLimit])
		[rows addObject:TGAddRow(@"Add Account", ^{
			// A new slot is switched to at once, so it lands on the login screen.
			NSInteger slot = [TGAccountStore addAccount];
			if (slot >= 0)
				[[TGAccountStore shared] switchToAccountSlot:slot];
			if (done)
				done();
		})];
	return rows;
}

@end
