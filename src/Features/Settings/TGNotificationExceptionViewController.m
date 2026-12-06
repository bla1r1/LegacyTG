//
// TGNotificationExceptionViewController.m
//
#import "TGNotificationExceptionViewController.h"
#import "TGBarItem.h"
#import "TGLocalization.h"
#import "TGPresent.h"
#import "TGRows.h"
#import "TGSettingsFormatting.h"
#import "TGSettingsStore.h"

@interface TGNotificationExceptionViewController ()
@property (nonatomic, copy) NSDictionary *chat;
@property (nonatomic, assign) BOOL isNew;
@property (nonatomic, copy) NSArray *savedSounds;
@property (nonatomic, assign) NSInteger mode;
@property (nonatomic, assign) NSInteger preview;
@property (nonatomic, assign) NSInteger stories;
@property (nonatomic, strong) NSNumber *soundId;
@end

@implementation TGNotificationExceptionViewController

- (instancetype)initWithChat:(NSDictionary *)chat isNew:(BOOL)isNew
				 savedSounds:(NSArray *)savedSounds {
	self = [super initWithPageKind:TGPageKindForm];
	if (self){
		_chat = [chat copy];
		_isNew = isNew;
		_savedSounds = [savedSounds copy] ?: @[];
		NSDictionary *s = [chat[@"notificationSettings"] isKindOfClass:NSDictionary.class]
				? chat[@"notificationSettings"] : @{};
		// Official starts a new exception from what the chat does today.
		_mode = [s[@"mute_for"] integerValue] > 0 ? 2 : 1;
		if (s[@"use_default_show_preview"] && ![s[@"use_default_show_preview"] boolValue])
			_preview = [s[@"show_preview"] boolValue] ? 1 : 2;
		if (s[@"use_default_mute_stories"] && ![s[@"use_default_mute_stories"] boolValue])
			_stories = [s[@"mute_stories"] boolValue] ? 2 : 1;
		if (s[@"use_default_sound"] && ![s[@"use_default_sound"] boolValue])
			_soundId = s[@"sound_id"];
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = [self.chat[@"title"] isKindOfClass:NSString.class]
			? self.chat[@"title"] : TGLocalized(@"New Exception");
	self.navigationItem.rightBarButtonItem = self.isNew
			? [TGBarItem itemWithTitle:@"Add" primary:YES target:self action:@selector(done)]
			: [TGBarItem itemWithRole:TGBarRoleDone target:self action:@selector(done)];
	[self rebuildSections];
}

- (int64_t)chatId {
	return [self.chat[@"id"] longLongValue];
}

- (void)rebuildSections {
	__weak typeof(self) weakSelf = self;
	NSMutableArray *sections = [NSMutableArray array];
	if (!self.isNew)
		[sections addObject:TGSection(nil, nil, @[
			TGRedRow(@"Remove from Exceptions", ^{ [weakSelf remove]; }),
		])];
	[sections addObject:TGSection(@"NOTIFICATIONS", nil, @[
		TGCheckRow(@"Always On", nil, self.mode == 1, ^{ weakSelf.mode = 1; [weakSelf rebuildSections]; }),
		TGCheckRow(@"Always Off", nil, self.mode == 2, ^{ weakSelf.mode = 2; [weakSelf rebuildSections]; }),
	])];
	if (self.mode != 2)
		[sections addObject:TGSection(@"MESSAGE PREVIEW", nil, @[
			TGCheckRow(@"Always On", nil, self.preview == 1, ^{ weakSelf.preview = 1; [weakSelf rebuildSections]; }),
			TGCheckRow(@"Always Off", nil, self.preview == 2, ^{ weakSelf.preview = 2; [weakSelf rebuildSections]; }),
		])];
	BOOL person = ![self.chat[@"isGroup"] boolValue] && ![self.chat[@"isChannel"] boolValue];
	if (person)
		[sections addObject:TGSection(@"STORY NOTIFICATIONS", nil, @[
			TGCheckRow(@"Always On", nil, self.stories == 1, ^{ weakSelf.stories = 1; [weakSelf rebuildSections]; }),
			TGCheckRow(@"Always Off", nil, self.stories == 2, ^{ weakSelf.stories = 2; [weakSelf rebuildSections]; }),
		])];

	// Official: the account's saved sounds under TELEGRAM TONES, then Default
	// (the category's sound) and None under ALERT TONES.
	NSMutableArray *saved = [NSMutableArray array];
	for (NSDictionary *sound in self.savedSounds){
		NSNumber *soundId = sound[@"id"];
		if (!soundId)
			continue;
		[saved addObject:TGCheckRow(TGNotificationSoundTitle(soundId.longLongValue, self.savedSounds), nil,
				[self.soundId isEqual:soundId], ^{
			weakSelf.soundId = soundId;
			[weakSelf rebuildSections];
		})];
	}
	if (saved.count)
		[sections addObject:TGSection(@"TELEGRAM TONES", nil, saved)];
	[sections addObject:TGSection(@"ALERT TONES", nil, @[
		TGCheckRow(@"Default", nil, self.soundId == nil, ^{
			weakSelf.soundId = nil;
			[weakSelf rebuildSections];
		}),
		TGCheckRow(@"None", nil, [self.soundId isEqual:@0], ^{
			weakSelf.soundId = @0;
			[weakSelf rebuildSections];
		}),
	])];
	self.sections = sections;
	[self reloadRows];
}

- (void)done {
	[[TGSettingsStore shared] updateChat:[self chatId] notificationSettings:
			TGNotificationExceptionChanges(self.mode, self.mode == 2 ? 0 : self.preview,
					self.stories, self.soundId)];
	if (self.onChanged)
		self.onChanged();
	[TGPresent dismissModal:self];
}

- (void)remove {
	[[TGSettingsStore shared] removeChatFromNotificationExceptions:[self chatId]];
	if (self.onChanged)
		self.onChanged();
	[TGPresent dismissModal:self];
}

@end
