//
// TGNotificationCategoryViewController.m
//
// The official per-category notifications page (NotificationsPeerCategory-
// Controller.swift): one switch for the scope, the display options that TDLib
// keeps on the scope record, and the exceptions list with Add an Exception,
// a page per exception, swipe to delete and Delete All Exceptions.
//
#import "TGNotificationCategoryViewController.h"
#import "TGLocalization.h"
#import "TGRows.h"
#import "TGSettingsFormatting.h"
#import "TGSettingsStore.h"
#import "TGPresent.h"
#import "TGAlertSheet.h"
#import "TGChatListStore.h"
#import "TGNotificationExceptionViewController.h"


@interface TGNotificationCategoryViewController ()
@property (nonatomic, copy) NSString *scope;
@property (nonatomic, copy) NSString *categoryTitle;
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) BOOL preview;
@property (nonatomic, assign) int64_t soundId;
@property (nonatomic, strong) NSArray *savedSounds;
@property (nonatomic, strong) NSArray *exceptions;
@end

@implementation TGNotificationCategoryViewController

- (instancetype)initWithScope:(NSString *)scope title:(NSString *)title {
	self = [super init];
	if (self){
		_scope = [scope copy];
		_categoryTitle = [title copy];
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindSettings;
	self.title = self.categoryTitle;
	[self rebuildSections];
	[self load];
	[[NSNotificationCenter defaultCenter] addObserver:self
			selector:@selector(notificationSettingsChanged)
				name:TGNotificationSettingsChangedNotification object:nil];
}

- (void)dealloc {
	[NSObject cancelPreviousPerformRequestsWithTarget:self];
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self applyTheme];
}

- (void)notificationSettingsChanged {
	[NSObject cancelPreviousPerformRequestsWithTarget:self
			selector:@selector(load) object:nil];
	[self performSelector:@selector(load) withObject:nil afterDelay:0.3];
}

- (void)load {
	__weak typeof(self) weakSelf = self;
	[[TGSettingsStore shared] notificationsMutedForScope:self.scope
									   completion:^(BOOL muted){
		TGNotificationCategoryViewController *me = weakSelf;
		if (!me)
			return;
		me.enabled = !muted;
		[me rebuildSections];
	}];
	[[TGSettingsStore shared] notificationPreviewForScope:self.scope
										completion:^(BOOL show){
		TGNotificationCategoryViewController *me = weakSelf;
		if (!me)
			return;
		me.preview = show;
		[me rebuildSections];
	}];
	[[TGSettingsStore shared] notificationSoundIdForScope:self.scope
										completion:^(int64_t soundId){
		TGNotificationCategoryViewController *me = weakSelf;
		if (!me) return;
		me.soundId = soundId;
		[me rebuildSections];
	}];
	[[TGSettingsStore shared] savedNotificationSoundsWithCompletion:^(NSArray *sounds){
		TGNotificationCategoryViewController *me = weakSelf;
		if (!me) return;
		me.savedSounds = sounds ?: @[];
		[me rebuildSections];
	}];
	[[TGSettingsStore shared] notificationExceptionsWithCompletion:^(NSArray *chats){
		TGNotificationCategoryViewController *me = weakSelf;
		if (!me)
			return;
		// The client asks once for every scope; this page keeps the chats
		// that belong to its own category.
		me.exceptions = TGNotificationExceptionsForScope(chats, me.scope);
		[me rebuildSections];
	}];
}

#pragma mark - sections

- (void)rebuildSections {
	__weak typeof(self) weakSelf = self;
	NSMutableArray *sections = [NSMutableArray array];
	[sections addObject:TGSection(nil, nil, @[
		TGSwitchRow(TGLocalized(@"Notifications"), self.enabled, ^(BOOL on){
			weakSelf.enabled = on;
			[[TGSettingsStore shared] setScope:weakSelf.scope muted:!on];
			[weakSelf rebuildSections];
		}),
	])];

	if (self.enabled || self.exceptions.count){
		[sections addObject:TGSection(TGLocalized(@"Options"), nil, @[
			TGSwitchRow(TGLocalized(@"Message Preview"), self.preview, ^(BOOL on){
				weakSelf.preview = on;
				[[TGSettingsStore shared] setScope:weakSelf.scope showPreview:on];
				[weakSelf rebuildSections];
			}),
			TGTapRow(TGLocalized(@"Sound"), TGNotificationSoundTitle(self.soundId, self.savedSounds), ^{
				[weakSelf pickSound];
			}),
		])];
	}

	NSMutableArray *exceptionRows = [NSMutableArray arrayWithObject:
			TGAddRow(@"Add an Exception", ^{ [weakSelf addException]; })];
	for (NSDictionary *chat in self.exceptions){
		NSMutableDictionary *row = TGPeerRow(chat[@"id"], chat[@"title"] ?: TGLocalized(@"Chat"),
				TGNotificationExceptionDetail(chat), ^{
			[weakSelf openException:chat isNew:NO];
		});
		row[TGRowRawTitle] = @YES;
		row[TGRowAvatarUser] = @YES;
		[exceptionRows addObject:row];
	}
	[sections addObject:TGSection(TGLocalized(@"EXCEPTIONS"), nil, exceptionRows)];
	if (self.exceptions.count)
		[sections addObject:TGSection(nil, nil, @[
			TGRedRow(@"Delete All Exceptions", ^{ [weakSelf deleteAllExceptions]; }),
		])];
	self.sections = sections;
	[self reloadRows];
}

- (void)pickSound {
	// TDLib: -1 is the app's default sound, 0 is none.
	NSMutableArray *ids = [NSMutableArray arrayWithObjects:@(-1), @0, nil];
	for (NSDictionary *s in self.savedSounds ?: @[])
		if (s[@"id"])
			[ids addObject:s[@"id"]];
	NSMutableArray *titles = [NSMutableArray array];
	for (NSNumber *soundId in ids)
		[titles addObject:TGNotificationSoundTitle(soundId.longLongValue, self.savedSounds)];
	__weak typeof(self) weakSelf = self;
	[TGPresent showList:titles title:TGLocalized(@"Sound") destructiveIndex:-1
			   from:self onPick:^(NSInteger idx){
		if (idx < 0 || idx >= (NSInteger)ids.count) return;
		int64_t picked = [ids[(NSUInteger)idx] longLongValue];
		weakSelf.soundId = picked;
		[[TGSettingsStore shared] setScope:weakSelf.scope soundId:picked];
		[weakSelf rebuildSections];
	}];
}

#pragma mark - exceptions

- (void)openException:(NSDictionary *)chat isNew:(BOOL)isNew {
	TGNotificationExceptionViewController *page = [[TGNotificationExceptionViewController alloc]
			initWithChat:chat isNew:isNew savedSounds:self.savedSounds];
	__weak typeof(self) weakSelf = self;
	page.onChanged = ^{ [weakSelf notificationSettingsChanged]; };
	[TGPresent presentModal:page kind:TGModalForm from:self];
}

/// Official opens a chat picker limited to the category; a chat already on the
/// list is left out, it has its own page.
- (void)addException {
	NSMutableSet *listed = [NSMutableSet set];
	for (NSDictionary *chat in self.exceptions)
		if (chat[@"id"]) [listed addObject:chat[@"id"]];
	TGRowsViewController *picker = [[TGRowsViewController alloc] initWithPageKind:TGPageKindPicker];
	__weak TGRowsViewController *weakPicker = picker;
	__weak typeof(self) weakSelf = self;
	NSMutableArray *rows = [NSMutableArray array];
	for (NSDictionary *chat in TGNotificationExceptionsForScope([TGChatListStore shared].chats, self.scope)){
		if ([listed containsObject:chat[@"id"] ?: @0])
			continue;
		NSMutableDictionary *row = TGPeerRow(chat[@"id"], chat[@"title"] ?: TGLocalized(@"Chat"), nil, ^{
			[weakPicker.navigationController popViewControllerAnimated:YES];
			[weakSelf openException:chat isNew:YES];
		});
		row[TGRowRawTitle] = @YES;
		row[TGRowAvatarUser] = @YES;
		[rows addObject:row];
	}
	picker.title = TGLocalized(@"Add Exception");
	picker.hidesBottomBarWhenPushed = YES;
	picker.sections = @[TGSection(nil, nil, rows)];
	[self.navigationController pushViewController:picker animated:YES];
}

- (void)deleteAllExceptions {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:@"Are you sure you want to delete all exceptions?"
						title:nil
					   action:@"Delete All"
				  destructive:YES
					   inView:self.view
					onConfirm:^{
		for (NSDictionary *chat in weakSelf.exceptions)
			[[TGSettingsStore shared] removeChatFromNotificationExceptions:[chat[@"id"] longLongValue]];
		weakSelf.exceptions = @[];
		[weakSelf rebuildSections];
	}];
}

/// The exception rows follow Add an Exception in the EXCEPTIONS section.
- (NSDictionary *)exceptionAtIndexPath:(NSIndexPath *)indexPath {
	if ((NSUInteger)indexPath.section >= self.sections.count)
		return nil;
	NSDictionary *section = self.sections[(NSUInteger)indexPath.section];
	if (![section[@"header"] isEqual:TGLocalized(@"EXCEPTIONS")] || indexPath.row < 1)
		return nil;
	NSUInteger index = (NSUInteger)indexPath.row - 1;
	return index < self.exceptions.count ? self.exceptions[index] : nil;
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
	return [self exceptionAtIndexPath:indexPath] != nil;
}

- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView
		   editingStyleForRowAtIndexPath:(NSIndexPath *)indexPath {
	return [self exceptionAtIndexPath:indexPath]
			? UITableViewCellEditingStyleDelete : UITableViewCellEditingStyleNone;
}

- (void)tableView:(UITableView *)tableView
		commitEditingStyle:(UITableViewCellEditingStyle)editingStyle
		 forRowAtIndexPath:(NSIndexPath *)indexPath {
	NSDictionary *chat = [self exceptionAtIndexPath:indexPath];
	if (editingStyle != UITableViewCellEditingStyleDelete || !chat)
		return;
	[[TGSettingsStore shared] removeChatFromNotificationExceptions:[chat[@"id"] longLongValue]];
	NSMutableArray *left = [self.exceptions mutableCopy];
	[left removeObject:chat];
	self.exceptions = left;
	[self rebuildSections];
}

@end
