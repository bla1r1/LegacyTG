#import "TGMemberListViewController.h"
#import "TGLocalization.h"
#import "TGGroupLogic.h"
#import "TGGroupMemberActions.h"
#import "TGContactsViewController.h"
#import "TGRows.h"
#import "TGProfileStore.h"
#import "TGProfileSupport.h"
#import "TGGroupStore.h"
#import "TGStyle.h"
#import "TGMessageStore.h"

@interface TGMemberListViewController ()
@property (nonatomic, assign) BOOL loadingMore;
@property (nonatomic, assign) BOOL ended;
- (void)loadMembers;
- (void)rebuildSections;
- (void)openAddMember;
- (void)openProfileForMember:(NSDictionary *)member;
@end

@implementation TGMemberListViewController

- (instancetype)init {
	return [super init];
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindList;
	if (!self.listTitle.length)
		self.listTitle = TGLocalized(@"Members");
	self.title = self.listTitle;
	[self rebuildSections];

	// Group Settings passes the page it already holds; a direct opener (or a
	// screen that has not loaded yet) asks once rather than showing nothing.
	if (!self.members.count && self.chatId)
		[self loadMembers];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	self.title = self.listTitle.length ? self.listTitle : self.title;
	[self applyTheme];
}

- (void)loadMembers {
	int64_t chatId = self.chatId;
	if (!chatId)
		return;
	__weak typeof(self) weakSelf = self;
	void (^show)(NSArray *) = ^(NSArray *members){
		TGMemberListViewController *me = weakSelf;
		if (!me)
			return;
		me.members = members ?: @[];
		[me rebuildSections];
		[me.tableView reloadData];
	};
	if (self.administratorsOnly)
		[[TGGroupStore shared] administratorsOfChat:chatId completion:show];
	else
		[[TGProfileStore shared] membersOfChat:chatId completion:show];
}

/// The next 50 people as the end of the list comes near.
- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
	NSUInteger held = self.members.count;
	CGFloat below = scrollView.contentSize.height - CGRectGetMaxY(scrollView.bounds);
	if (!self.pagesMembers || self.loadingMore || self.ended || !held || below > TGMetricPersonRow * 6)
		return;
	self.loadingMore = YES;
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] membersOfChat:self.chatId offset:(NSInteger)held limit:50
			completion:^(NSArray *more){
		TGMemberListViewController *me = weakSelf;
		if (!me)
			return;
		me.loadingMore = NO;
		me.members = TGMediaPageAppending(me.members, more);
		me.ended = me.members.count == held;
		if (me.ended)
			return;
		[me rebuildSections];
		[me.tableView reloadData];
	}];
}

- (NSString *)nameForMember:(NSDictionary *)member {
	int64_t userId = [member[@"id"] longLongValue];
	NSString *name = TGMemberRowName(member);
	if (!name.length)
		name = [[TGMessageStore shared] nameForUserId:userId];
	if (!name.length)
		name = TGLocalized(@"Member");
	return name;
}

- (void)rebuildSections {
	NSMutableArray *rows = [NSMutableArray array];
	__weak typeof(self) weakSelf = self;

	if (self.canAddMembers){
		[rows addObject:TGTapRow(TGLocalized(@"Add Member"), nil, ^{
			[weakSelf openAddMember];
		})];
	}

	for (NSDictionary *member in self.members){
		int64_t userId = [member[@"id"] longLongValue];
		NSMutableDictionary *row = TGPeerRow(@(userId),
				[self nameForMember:member], nil, nil);
		row[TGRowAvatarUser] = @YES;
		row[TGRowAccessory] = TGRowAccessoryDisclosure;
		int64_t statusEmojiId = [[TGMessageStore shared] emojiStatusIdForUser:userId];
		if (statusEmojiId > 0)
			row[TGRowStatusEmojiId] = @(statusEmojiId);

		TGApplyMemberTag(row, member);

		NSDictionary *captured = member;
		row[TGRowTap] = ^{ [weakSelf openProfileForMember:captured]; };
		[rows addObject:row];
	}
	self.sections = @[TGSection(nil, nil, rows)];
}

- (void)openAddMember {
	TGContactsViewController *contacts = [[TGContactsViewController alloc] init];
	contacts.addingToChatId = self.chatId;
	contacts.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:contacts animated:YES];
}

- (void)openProfileForMember:(NSDictionary *)member {
	[TGGroupMemberActions openProfileForMember:member from:self];
}

@end
