//
// TGReactionNotificationsViewController.m
//
#import "TGReactionNotificationsViewController.h"
#import "TGLocalization.h"
#import "TGPresent.h"
#import "TGRows.h"
#import "TGSettingsFormatting.h"
#import "TGSettingsStore.h"

@interface TGReactionNotificationsViewController ()
@property (nonatomic, copy) NSArray *savedSounds;
@end

@implementation TGReactionNotificationsViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindSettings;
	self.title = TGLocalized(@"Reactions");
	[[NSNotificationCenter defaultCenter] addObserver:self
			selector:@selector(rebuildSections)
				name:TGNotificationSettingsChangedNotification object:nil];
	__weak typeof(self) weakSelf = self;
	[[TGSettingsStore shared] savedNotificationSoundsWithCompletion:^(NSArray *sounds){
		weakSelf.savedSounds = sounds;
		[weakSelf rebuildSections];
	}];
	[self rebuildSections];
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (NSDictionary *)sourceRow:(NSString *)title stories:(BOOL)stories
				   settings:(NSDictionary *)settings {
	__weak typeof(self) weakSelf = self;
	NSDictionary *source = settings[stories ? @"story_reaction_source" : @"message_reaction_source"];
	NSString *text = TGReactionSourceText(source ?: @{@"@type" : @"reactionNotificationSourceAll"});
	NSMutableDictionary *row = [TGSwitchRow(title, text != nil, ^(BOOL on){
		[[TGSettingsStore shared] setReactionSource:on ? @"reactionNotificationSourceAll"
				: @"reactionNotificationSourceNone" forStories:stories completion:nil];
	}) mutableCopy];
	if (text){
		row[TGRowDetail] = text;
		row[TGRowSubtitle] = @YES;
	}
	// Official opens a menu on the row itself: who the switch listens to.
	row[TGRowTap] = [^{ [weakSelf pickSourceForStories:stories]; } copy];
	return row;
}

- (void)rebuildSections {
	__weak typeof(self) weakSelf = self;
	NSDictionary *settings = [TGSettingsStore shared].reactionNotificationSettings ?: @{};
	NSDictionary *messages = [self sourceRow:@"Reactions to my Messages" stories:NO settings:settings];
	NSDictionary *stories = [self sourceRow:@"Reactions to my Stories" stories:YES settings:settings];
	NSMutableArray *sections = [NSMutableArray arrayWithObject:
			TGSection(@"NOTIFY ME ABOUT...", nil, @[messages, stories])];
	if ([messages[TGRowOn] boolValue] || [stories[TGRowOn] boolValue]){
		int64_t soundId = settings[@"sound_id"] ? [settings[@"sound_id"] longLongValue] : -1;
		BOOL preview = settings[@"show_preview"] ? [settings[@"show_preview"] boolValue] : YES;
		[sections addObject:TGSection(@"OPTIONS", nil, @[
			TGSwitchRow(@"Show Sender's Name", preview, ^(BOOL on){
				[[TGSettingsStore shared] setReactionShowPreview:on completion:nil];
			}),
			TGTapRow(@"Sound", TGNotificationSoundTitle(soundId, self.savedSounds), ^{
				[weakSelf pickSound];
			}),
		])];
	}
	self.sections = sections;
	[self reloadRows];
}

- (void)pickSourceForStories:(BOOL)stories {
	NSArray *types = @[@"reactionNotificationSourceAll", @"reactionNotificationSourceContacts"];
	[TGPresent showList:@[TGLocalized(@"Everyone"), TGLocalized(@"My Contacts")]
				  title:stories ? TGLocalized(@"Notify about reactions to my stories from")
						: TGLocalized(@"Notify about reactions to my messages from")
	   destructiveIndex:-1 from:self onPick:^(NSInteger index){
		if (index >= 0 && index < (NSInteger)types.count)
			[[TGSettingsStore shared] setReactionSource:types[(NSUInteger)index]
											forStories:stories completion:nil];
	}];
}

- (void)pickSound {
	NSMutableArray *ids = [NSMutableArray arrayWithObjects:@(-1), @0, nil];
	for (NSDictionary *sound in self.savedSounds ?: @[])
		if (sound[@"id"])
			[ids addObject:sound[@"id"]];
	NSMutableArray *titles = [NSMutableArray array];
	for (NSNumber *soundId in ids)
		[titles addObject:TGNotificationSoundTitle(soundId.longLongValue, self.savedSounds)];
	[TGPresent showList:titles title:TGLocalized(@"Sound") destructiveIndex:-1
				   from:self onPick:^(NSInteger index){
		if (index >= 0 && index < (NSInteger)ids.count)
			[[TGSettingsStore shared] setReactionSoundId:[ids[(NSUInteger)index] longLongValue]
											  completion:nil];
	}];
}

@end
