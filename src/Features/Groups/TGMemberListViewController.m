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
#import "TGPeerStore.h"

@interface TGMemberListViewController ()
@property (nonatomic, assign) BOOL loadingMore;
@property (nonatomic, assign) BOOL ended;
@property (nonatomic, copy) NSString *query;
@property (nonatomic, strong) NSArray *found;
- (void)loadMembers;
- (void)rebuildSections;
- (void)openAddMember;
- (void)openProfileForMember:(NSDictionary *)member;
@end

@implementation TGMemberListViewController

- (instancetype)init {
	TGPageTemplate *page = [TGPageTemplate templateWithKind:TGPageKindList];
	page.search = TGPageSearchInList;
	page.searchPlaceholder = TGLocalized(@"Search");
	self = [super initWithTemplate:page];
	if (self) {
		__weak typeof(self) weakSelf = self;
		self.onSearch = ^(NSString *query){ [weakSelf search:query]; };
	}
	return self;
}

/// Official ChannelMembersSearchController asks the server: a group of a
/// few thousand is not in memory.
- (void)search:(NSString *)query {
	NSString *trimmed = [query stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
	self.query = trimmed;
	if (!trimmed.length) {
		self.found = nil;
		[self rebuildSections];
		[self reloadRows];
		return;
	}
	__weak typeof(self) weakSelf = self;
	[[TGGroupStore shared] searchMembersInChat:self.chatId query:trimmed completion:^(NSArray *members){
		TGMemberListViewController *me = weakSelf;
		if (!me || ![me.query isEqualToString:trimmed])
			return;
		me.found = members ?: @[];
		[me rebuildSections];
		[me reloadRows];
	}];
}

- (void)viewDidLoad {
	[super viewDidLoad];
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

/// One person: presence under the name (official's "online" in the accent
/// colour), the member's tag at the trailing edge, a swipe to remove.
- (NSMutableDictionary *)rowForMember:(NSDictionary *)member {
	__weak typeof(self) weakSelf = self;
	int64_t userId = [member[@"id"] longLongValue];
	TGPeer *peer = [[TGPeerStore shared] peerForId:userId];
	NSMutableDictionary *row = TGPeerRow(@(userId), [self nameForMember:member],
			peer.online ? TGLocalized(@"online") : peer.lastSeenText, nil);
	row[TGRowAvatarUser] = @YES;
	row[TGRowOnline] = @(peer.online);
	int64_t statusEmojiId = [[TGMessageStore shared] emojiStatusIdForUser:userId];
	if (statusEmojiId > 0)
		row[TGRowStatusEmojiId] = @(statusEmojiId);
	TGApplyMemberTag(row, member);
	NSDictionary *captured = member;
	row[TGRowTap] = ^{ [weakSelf openProfileForMember:captured]; };
	NSString *role = [member[@"status"] isKindOfClass:NSString.class] ? member[@"status"] : @"";
	if (self.canRemoveMembers && ![role isEqualToString:@"owner"] && ![role isEqualToString:@"admin"]) {
		row[TGRowSwipeTitle] = TGLocalized(@"Remove");
		row[TGRowSwipe] = ^{ [weakSelf removeMember:captured]; };
	}
	return row;
}

- (void)rebuildSections {
	__weak typeof(self) weakSelf = self;
	if (self.found) {
		NSMutableArray *rows = [NSMutableArray array];
		for (NSDictionary *member in self.found)
			[rows addObject:[self rowForMember:member]];
		self.sections = rows.count ? @[TGSection(TGLocalized(@"Group Members"), nil, rows)] : @[];
		return;
	}
	NSMutableArray *sections = [NSMutableArray array];
	if (self.canAddMembers)
		[sections addObject:TGSection(nil, nil, @[TGAddRow(TGLocalized(@"Add Members"), ^{
			[weakSelf openAddMember];
		})])];
	// Official splits the people you know from the rest once there are both.
	NSMutableArray *contacts = [NSMutableArray array], *others = [NSMutableArray array];
	for (NSDictionary *member in self.members) {
		BOOL known = !self.administratorsOnly && [[TGPeerStore shared] peerForId:[member[@"id"] longLongValue]].isContact;
		[(known ? contacts : others) addObject:[self rowForMember:member]];
	}
	if (contacts.count && others.count) {
		[sections addObject:TGSection(TGLocalized(@"CONTACTS IN THIS GROUP"), nil, contacts)];
		[sections addObject:TGSection(TGLocalized(@"OTHERS MEMBERS"), nil, others)];
	} else if (contacts.count || others.count) {
		[sections addObject:TGSection(nil, nil, contacts.count ? contacts : others)];
	}
	if (self.onHideMembers)
		[sections addObject:TGSection(nil, self.hideMembersOn
				? TGLocalized(@"Switch this off to show the list of members in this group.")
				: TGLocalized(@"Switch this on to hide the list of members in this group. Admins will remain visible."), @[
			TGSwitchRow(TGLocalized(@"Hide Members"), self.hideMembersOn, ^(BOOL on){
				TGMemberListViewController *me = weakSelf;
				me.hideMembersOn = on;
				if (me.onHideMembers)
					me.onHideMembers(on);
				[me rebuildSections];
				[me reloadRows];
			}),
		])];
	self.sections = sections;
}

- (void)removeMember:(NSDictionary *)member {
	int64_t userId = [member[@"id"] longLongValue];
	__weak typeof(self) weakSelf = self;
	[[TGGroupStore shared] setMember:userId inChat:self.chatId status:@"left" completion:^(BOOL ok){
		TGMemberListViewController *me = weakSelf;
		if (!me || !ok)
			return;
		NSMutableArray *left = [me.members mutableCopy];
		[left removeObject:member];
		me.members = left;
		[me rebuildSections];
		[me reloadRows];
	}];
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
