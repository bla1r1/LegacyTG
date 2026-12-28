//
// TGNewsfeedSettingsViewController.m - News Settings: interests, what Added
// reads, the translation of For You and the channels hidden from it.
//
// Every choice is saved by its own tap, as the official pages do; the account
// keeps it, so another device changes this page while it is open.
//
#import "TGNewsfeedSettingsViewController.h"
#import "TGChatListStore.h"
#import "TGAlertSheet.h"
#import "TGNewsfeed.h"
#import "TGChatActionMenuModel.h"
#import "TGClientNotifications.h"
#import "TGLocalization.h"
#import "TGPresent.h"
#import "TGRows.h"

@interface TGNewsfeedSettingsViewController ()
@property (nonatomic, strong) NSArray *categories;
@property (nonatomic, strong) NSArray *categoryIds;
/// The languages with a row under "Don't translate posts in": one that was
/// switched off keeps its row while the page is open.
@property (nonatomic, strong) NSMutableOrderedSet *languages;
@property (nonatomic, strong) NSMutableArray *hiddenIds;
@property (nonatomic, copy) NSString *hiddenNext;
@end

@implementation TGNewsfeedSettingsViewController

- (instancetype)init {
	return [super initWithPageKind:TGPageKindSettings];
}

- (void)viewDidLoad {
	self.title = TGLocalized(@"News Settings");
	[super viewDidLoad];
	self.languages = [NSMutableOrderedSet orderedSet];
	self.hiddenIds = [NSMutableArray array];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(newsfeedChanged:)
			name:TGNewsfeedChangedNotification object:nil];
	[self rebuild];
	[self loadInterests];
	[self loadHidden];
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)newsfeedChanged:(NSNotification *)note {
	if (note.userInfo[@"settings"])
		[self rebuild];
}

/// An alert, not a toast: these sentences are longer than a toast's one line.
- (void)refused:(NSString *)error {
	[TGAlertSheet showMessage:TGNewsfeedErrorText(error) title:nil inView:self.view];
}

- (void (^)(BOOL, NSString *))answer {
	__weak typeof(self) weakSelf = self;
	return ^(BOOL ok, NSString *error){
		if (!ok)
			[weakSelf refused:error];
	};
}

- (void)rebuild {
	NSMutableArray *sections = [NSMutableArray array];
	if (self.categories.count)
		[sections addObject:[self interestsSection]];
	[sections addObject:[self addedSection]];
	[sections addObjectsFromArray:[self translationSections]];
	if (self.hiddenIds.count)
		[sections addObject:[self hiddenSection]];
	self.sections = sections;
	[self reloadRows];
}

#pragma mark - interests

- (void)loadInterests {
	__weak typeof(self) weakSelf = self;
	[[TGChatListStore shared] newsfeedInterestCategoriesWithCompletion:
			^(NSArray *categories, NSArray *selectedIds, NSString *error){
		if (error)
			return;   // no section, as in the official page before they arrive
		weakSelf.categories = categories;
		weakSelf.categoryIds = selectedIds;
		[weakSelf rebuild];
	}];
}

- (NSDictionary *)interestsSection {
	__weak typeof(self) weakSelf = self;
	NSMutableArray *rows = [NSMutableArray array];
	for (NSDictionary *category in self.categories){
		// newsfeedInterestCategory: the server sends the title in the
		// account's language already.
		NSNumber *categoryId = category[@"id"];
		NSString *title = [category[@"emoji"] length]
				? [NSString stringWithFormat:@"%@ %@", category[@"emoji"], category[@"title"]]
				: category[@"title"];
		NSMutableDictionary *row = [TGCheckRow(title, nil,
				[self.categoryIds containsObject:categoryId], ^{
			[weakSelf toggleCategory:categoryId];
		}) mutableCopy];
		row[TGRowRawTitle] = @YES;
		[rows addObject:row];
	}
	return TGSection(TGLocalized(@"INTERESTS"),
			TGLocalized(@"Posts on these topics appear in For You."), rows);
}

- (void)toggleCategory:(NSNumber *)categoryId {
	NSArray *before = self.categoryIds ?: @[];
	NSMutableArray *now = [before mutableCopy];
	if ([now containsObject:categoryId])
		[now removeObject:categoryId];
	else
		[now addObject:categoryId];
	self.categoryIds = now;
	[self rebuild];
	__weak typeof(self) weakSelf = self;
	[[TGChatListStore shared] setNewsfeedInterestCategoryIds:now
			completion:^(BOOL ok, NSString *error){
		if (ok)
			return;
		weakSelf.categoryIds = before;
		[weakSelf rebuild];
		[weakSelf refused:error];
	}];
}

#pragma mark - what Added reads

- (NSDictionary *)addedSection {
	__weak typeof(self) weakSelf = self;
	TGChatListStore *store = [TGChatListStore shared];
	NSArray *selected = store.newsfeedSettings[@"folderIds"] ?: @[];
	BOOL excluded = [store.newsfeedSettings[@"excludeArchived"] boolValue];

	NSMutableArray *rows = [NSMutableArray arrayWithObject:
			TGSwitchRow(TGLocalized(@"Archived Channels"), !excluded, ^(BOOL on){
		TGChatListStore *now = [TGChatListStore shared];
		[now setNewsfeedFolderIds:now.newsfeedSettings[@"folderIds"] excludeArchived:!on
					   completion:[weakSelf answer]];
	})];
	NSArray *chats = [(store.chats ?: @[]) arrayByAddingObjectsFromArray:store.archivedChats ?: @[]];
	for (NSDictionary *folder in TGNewsfeedSourceFolders(store.folders, chats, selected)){
		NSNumber *folderId = folder[@"id"];
		NSInteger count = [folder[@"count"] integerValue];
		NSString *channels = TGLocalizedPluralValue(@"%@ channel", @"%@ channels",
				[folder[@"count"] stringValue], count);
		NSMutableDictionary *row = [TGSwitchInfoRow(folder[@"title"], channels, nil, nil,
				[selected containsObject:folderId], ^(BOOL on){
			[weakSelf setFolder:folderId on:on];
		}) mutableCopy];
		row[TGRowRawTitle] = @YES;
		row[TGRowRawDetail] = @YES;
		[rows addObject:row];
	}
	return TGSection(TGLocalized(@"SHOW IN ADDED"),
			TGLocalized(@"With no folder on, Added shows posts from all your channels. Channels you added to News always show there."), rows);
}

- (void)setFolder:(NSNumber *)folderId on:(BOOL)on {
	TGChatListStore *store = [TGChatListStore shared];
	// A folder deleted since would stay in the list for good: no row turns it off.
	NSArray *known = [store.folders valueForKey:@"id"];
	NSMutableArray *ids = [NSMutableArray array];
	for (NSNumber *selected in store.newsfeedSettings[@"folderIds"])
		if ([known containsObject:selected] && ![selected isEqual:folderId])
			[ids addObject:selected];
	if (on)
		[ids addObject:folderId];
	[store setNewsfeedFolderIds:ids
				excludeArchived:[store.newsfeedSettings[@"excludeArchived"] boolValue]
					 completion:[self answer]];
}

#pragma mark - translation of For You

- (NSArray *)skippedLanguages {
	NSMutableOrderedSet *codes = [NSMutableOrderedSet orderedSet];
	for (NSString *code in [[TGChatListStore shared] newsfeedSettings][@"doNotTranslate"])
		[codes addObject:TGNewsfeedBaseLanguage(code)];
	return codes.array;
}

- (NSArray *)translationSections {
	__weak typeof(self) weakSelf = self;
	NSDictionary *settings = [[TGChatListStore shared] newsfeedSettings];
	NSString *target = settings[@"translateTo"] ?: @"";
	NSMutableArray *rows = [NSMutableArray arrayWithObject:
			TGSwitchRow(TGLocalized(@"Translate Posts"), target.length > 0, ^(BOOL on){
		[weakSelf setTranslates:on];
	})];
	if (!target.length)
		return @[TGSection(TGLocalized(@"TRANSLATION"), nil, rows)];

	NSMutableDictionary *targetRow = [TGOpenRow(TGLocalized(@"Translate To"),
			TGAiComposeLanguageName(target), ^{ [weakSelf pickTarget]; }) mutableCopy];
	targetRow[TGRowRawDetail] = @YES;
	[rows addObject:targetRow];

	NSArray *skipped = [self skippedLanguages];
	for (NSString *code in [TGDoNotTranslateLanguages() arrayByAddingObjectsFromArray:skipped])
		[self.languages addObject:TGNewsfeedBaseLanguage(code)];
	NSMutableArray *languages = [NSMutableArray array];
	for (NSString *code in self.languages){
		if ([code isEqualToString:TGNewsfeedBaseLanguage(target)])
			continue;
		NSMutableDictionary *row = [TGCheckRow(TGAiComposeLanguageName(code), nil,
				[skipped containsObject:code], ^{ [weakSelf toggleSkipped:code]; }) mutableCopy];
		row[TGRowRawTitle] = @YES;
		[languages addObject:row];
	}
	[languages addObject:TGActionRow(TGLocalized(@"Other ›"), ^{ [weakSelf pickOther]; })];
	return @[TGSection(TGLocalized(@"TRANSLATION"), nil, rows),
			TGSection(TGLocalized(@"Don't translate posts in"), nil, languages)];
}

- (void)translateTo:(NSString *)target skipping:(NSArray *)skipped {
	// The target itself needs no line in the list: it is never translated.
	NSMutableOrderedSet *codes = [NSMutableOrderedSet orderedSet];
	for (NSString *code in skipped)
		[codes addObject:TGNewsfeedBaseLanguage(code)];
	[codes removeObject:TGNewsfeedBaseLanguage(target)];
	[[TGChatListStore shared] setNewsfeedTranslateTo:target doNotTranslate:codes.array
										  completion:[self answer]];
}

- (void)setTranslates:(BOOL)on {
	NSArray *skipped = [self skippedLanguages];
	// The first time the list starts with the languages the user reads.
	if (on && !skipped.count)
		skipped = TGDoNotTranslateLanguages();
	[self translateTo:on ? TGNewsfeedBaseLanguage(TGAppLanguage()) : @"" skipping:skipped];
}

- (void)toggleSkipped:(NSString *)code {
	NSMutableArray *skipped = [[self skippedLanguages] mutableCopy];
	if ([skipped containsObject:code])
		[skipped removeObject:code];
	else
		[skipped addObject:code];
	[self translateTo:[[TGChatListStore shared] newsfeedSettings][@"translateTo"]
			 skipping:skipped];
}

- (void)pickLanguage:(NSString *)title except:(NSSet *)except then:(void (^)(NSString *code))then {
	NSMutableArray *codes = [NSMutableArray array];
	NSMutableArray *names = [NSMutableArray array];
	for (NSString *code in TGAiComposeLanguageChoices()){
		if ([except containsObject:code])
			continue;
		[codes addObject:code];
		[names addObject:TGAiComposeLanguageName(code)];
	}
	[TGPresent showList:names title:title destructiveIndex:-1 from:self onPick:^(NSInteger index){
		if (index >= 0 && index < (NSInteger)codes.count)
			then(codes[(NSUInteger)index]);
	}];
}

- (void)pickTarget {
	__weak typeof(self) weakSelf = self;
	[self pickLanguage:TGLocalized(@"Translate To") except:nil then:^(NSString *code){
		[weakSelf translateTo:code skipping:[weakSelf skippedLanguages]];
	}];
}

- (void)pickOther {
	__weak typeof(self) weakSelf = self;
	NSString *target = [[TGChatListStore shared] newsfeedSettings][@"translateTo"] ?: @"";
	[self pickLanguage:TGLocalized(@"Don't translate posts in")
				except:[self.languages.set setByAddingObject:target] then:^(NSString *code){
		[weakSelf toggleSkipped:code];
	}];
}

#pragma mark - hidden channels

- (void)loadHidden {
	__weak typeof(self) weakSelf = self;
	[[TGChatListStore shared] newsfeedHiddenChatsFromOffset:self.hiddenNext
			completion:^(NSArray *chatIds, NSString *next, NSString *error){
		if (error){
			// The first page shows nothing, as when nothing is hidden.
			if (weakSelf.hiddenIds.count)
				[weakSelf refused:error];
			return;
		}
		for (NSNumber *chatId in chatIds)
			if (![weakSelf.hiddenIds containsObject:chatId])
				[weakSelf.hiddenIds addObject:chatId];
		weakSelf.hiddenNext = next;
		[weakSelf rebuild];
	}];
}

- (NSDictionary *)hiddenSection {
	__weak typeof(self) weakSelf = self;
	NSMutableArray *rows = [NSMutableArray array];
	for (NSNumber *chatId in self.hiddenIds){
		NSString *title = [[TGChatListStore shared] titleForChat:chatId.longLongValue];
		NSMutableDictionary *row = TGPeerRow(chatId, title.length ? title : TGLocalized(@"Channel"),
				nil, nil);
		row[TGRowAccessoryTitle] = TGLocalized(@"Unhide");
		row[TGRowAccessoryTap] = ^{ [weakSelf unhide:chatId]; };
		[rows addObject:row];
	}
	if (self.hiddenNext.length)
		[rows addObject:TGActionRow(TGLocalized(@"Show More"), ^{ [weakSelf loadHidden]; })];
	return TGSection(TGLocalized(@"HIDDEN CHANNELS"),
			TGLocalized(@"Channels you marked as not interesting."), rows);
}

- (void)unhide:(NSNumber *)chatId {
	NSUInteger place = [self.hiddenIds indexOfObject:chatId];
	if (place == NSNotFound)
		return;
	[self.hiddenIds removeObjectAtIndex:place];
	[self rebuild];
	__weak typeof(self) weakSelf = self;
	[[TGChatListStore shared] setNewsfeedChat:chatId.longLongValue hidden:NO
								   completion:^(BOOL ok, NSString *error){
		if (ok && !weakSelf.hiddenIds.count && weakSelf.hiddenNext.length)
			[weakSelf loadHidden];   // the rest is on the next page
		if (ok || !weakSelf)
			return;
		[weakSelf.hiddenIds insertObject:chatId atIndex:MIN(place, weakSelf.hiddenIds.count)];
		[weakSelf rebuild];
		[weakSelf refused:error];
	}];
}

@end
