#import "TGCommunitiesViewController.h"
#import "TGCommunityViewController.h"
#import "TGProfileStore.h"
#import "TGGroupStore.h"
#import "TGGroupLogic.h"
#import "TGAlertSheet.h"
#import "TGLocalization.h"
#import "TGPresent.h"
#import "TGRows.h"

@implementation TGCommunitiesViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindList;
	self.title = TGLocalized(@"Community");
	// A selector observer: the block form kept self alive for good, and
	// removeObserver:self in dealloc does not remove a block observer.
	[[NSNotificationCenter defaultCenter] addObserver:self
			selector:@selector(rebuildFromNotification:) name:TGCommunitiesChangedNotification object:nil];
	__weak typeof(self) weakSelf = self;
	[[TGGroupStore shared] joinedCommunitiesWithCompletion:^(NSArray *ids){
		for (NSNumber *ident in ids)
			[[TGProfileStore shared] communityFullInfo:ident.longLongValue completion:^(NSDictionary *info, NSString *error){
				(void)info; (void)error;
				[weakSelf rebuild];
			}];
		[weakSelf rebuild];
	}];
	[self rebuild];
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)rebuildFromNotification:(NSNotification *)note {
	[self rebuild];
}

- (NSString *)intro {
	if ([self.chatKind isEqualToString:@"channel"])
		return TGLocalized(@"Make your channel a part of community with multiple related chats.");
	if ([self.chatKind isEqualToString:@"bot"])
		return TGLocalized(@"Make your bot a part of community with multiple related chats.");
	return TGLocalized(@"Make your group a part of community with multiple related chats.");
}

- (void)rebuild {
	__weak typeof(self) weakSelf = self;
	NSMutableArray *rows = [NSMutableArray array];
	for (NSDictionary *community in [TGProfileStore shared].communities) {
		// Adding a chat takes the owner, or an admin who may edit the list.
		if (self.chatId && !TGCommunityCanAddChat(community))
			continue;
		int64_t communityId = [community[@"id"] longLongValue];
		NSDictionary *info = [[TGProfileStore shared] cachedCommunityFullInfo:communityId];
		NSArray *chats = [info[@"chats"] isKindOfClass:NSArray.class] ? info[@"chats"] : nil;
		NSString *count = chats ? TGLocalizedPlural(@"%d chat", @"%d chats", (NSInteger)chats.count) : nil;
		NSDictionary *captured = community;
		NSMutableDictionary *row = TGPeerRow(@(communityId), community[@"name"] ?: TGLocalized(@"Community"),
				count, ^{ [weakSelf picked:captured]; });
		row[TGRowAccessory] = TGRowAccessoryDisclosure;
		[rows addObject:row];
	}
	NSMutableArray *sections = [NSMutableArray array];
	// Creating needs the chat to start it with; the dev hub's plain list has none.
	if (self.chatId)
		[sections addObject:TGSection(nil, [self intro], @[
			TGAddRow(TGLocalized(@"Create Community"), ^{ [weakSelf createCommunity]; }),
		])];
	if (rows.count)
		[sections addObject:TGSection(self.chatId ? TGLocalized(@"ADD TO AN EXISTING COMMUNITY") : nil, nil, rows)];
	self.sections = sections;
	[self reloadRows];
}

- (void)picked:(NSDictionary *)community {
	int64_t communityId = [community[@"id"] longLongValue];
	if (!self.chatId) {
		TGCommunityViewController *screen = [[TGCommunityViewController alloc] initWithCommunity:community];
		screen.hidesBottomBarWhenPushed = YES;
		[TGPresent openController:screen from:self];
		return;
	}
	__weak typeof(self) weakSelf = self;
	[[TGGroupStore shared] addChat:self.chatId toCommunity:communityId hidden:NO completion:^(BOOL ok, NSString *error){
		TGCommunitiesViewController *me = weakSelf;
		if (!me)
			return;
		if (!ok) {
			[TGAlertSheet showMessage:error.length ? error : TGLocalized(@"An error occurred.")
					title:TGLocalized(@"Community") inView:me.view];
			return;
		}
		if (me.onAdded)
			me.onAdded(communityId);
		[me.navigationController popViewControllerAnimated:YES];
	}];
}

/// Official CommunityEditScreen asks the name; the chat this screen was
/// opened for becomes the first one (from the dev hub there is none to pick
/// for, so it asks which group).
- (void)createCommunity {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showInput:TGLocalized(@"Create Community") message:nil placeholder:TGLocalized(@"Community Name")
			text:nil action:TGLocalized(@"Create") inView:self.view onSubmit:^(NSString *name){
		TGCommunitiesViewController *me = weakSelf;
		if (!me.chatId || !name.length)
			return;
		[[TGGroupStore shared] createCommunity:name chatId:me.chatId hidden:NO
				completion:^(int64_t communityId, NSString *error){
			TGCommunitiesViewController *again = weakSelf;
			if (!communityId) {
				[TGAlertSheet showMessage:error.length ? error : TGLocalized(@"An error occurred.")
						title:TGLocalized(@"Community") inView:again.view];
				return;
			}
			if (again.onAdded)
				again.onAdded(communityId);
			[again.navigationController popViewControllerAnimated:YES];
		}];
	}];
}

@end
