//
// TGPollComposeViewController.m
//
// Rows follow official ComposePollScreen: QUESTION (question, description),
// OPTIONS with the count footer, then SETTINGS. Quiz Mode keeps the switch
// in Settings; the right answer is a row of checks under the options rather
// than official's circle inside each option field, which our field row has
// no room for, and the explanation is its own card at the end.
//
#import <UIKit/UIKit.h>
#import "TGPollComposeViewController.h"
#import "TGSendStore.h"
#import "TGAlertSheet.h"
#import "TGBarItem.h"
#import "TGLocalization.h"
#import "TGPresent.h"
#import "TGRows.h"
#import "TGSheet.h"
#import "TGStylePalette.h"
#import "TGAccountStore.h"
#import "TGStyle.h"
#import "TGOneShotLocation.h"
#import <AVFoundation/AVFoundation.h>
#import <MobileCoreServices/MobileCoreServices.h>
#import "TGCountryPickerViewController.h"

// ponytail: Telegram's poll_answer_count_max today; TDLib's option is not
// cached anywhere yet. A lower server limit answers the send with an error.
static const NSUInteger kPollMaxOptions = 12;
static const NSUInteger kPollOptionLength = 100;
static NSString *TGPollMediaName(NSDictionary *media);

@interface TGPollComposeViewController () <UIDocumentPickerDelegate>
@property (nonatomic, assign) int64_t chatId;
@property (nonatomic, assign) BOOL isChannel;
@property (nonatomic, copy) NSString *question;
@property (nonatomic, copy) NSString *pollDescription;
@property (nonatomic, copy) NSString *explanation;
@property (nonatomic, strong) NSMutableArray *options;
@property (nonatomic, strong) NSMutableIndexSet *correct;
@property (nonatomic, assign) BOOL anonymous;
@property (nonatomic, assign) BOOL multiple;
@property (nonatomic, assign) BOOL addingOptions;
@property (nonatomic, assign) BOOL revoting;
@property (nonatomic, assign) BOOL shuffle;
@property (nonatomic, assign) BOOL quiz;
@property (nonatomic, assign) BOOL limitDuration;
/// Official's TimeLimit: a duration from a preset, or a deadline once Custom
/// is picked; the other one is 0.
@property (nonatomic, assign) int32_t openPeriod;
@property (nonatomic, assign) int32_t closeDate;
@property (nonatomic, assign) BOOL hideResults;
/// The poll's media and each option's by its index: {kind, path, width,
/// height, duration} or {kind: location, latitude, longitude}.
@property (nonatomic, copy) NSDictionary *media;
@property (nonatomic, strong) NSMutableDictionary *optionMedia;
/// Which one a picker that is open fills: -1 the poll, else an option.
@property (nonatomic, assign) NSInteger mediaTarget;
/// Channels only, as official: members_only and country_codes.
@property (nonatomic, assign) BOOL membersOnly;
@property (nonatomic, assign) BOOL limitCountry;
@property (nonatomic, strong) NSMutableArray *countries;   // TGAccountStore entries
@property (nonatomic, assign) BOOL sending;
@end

@implementation TGPollComposeViewController

- (instancetype)initWithChatId:(int64_t)chatId isChannel:(BOOL)isChannel {
	self = [super init];
	if (!self)
		return nil;
	_chatId = chatId;
	_isChannel = isChannel;
	_options = [NSMutableArray arrayWithObject:@""];
	_correct = [NSMutableIndexSet indexSet];
	// Official's starting switches: a group sees who voted and may add
	// options; a channel is anonymous and shuffled.
	_multiple = YES;
	_revoting = YES;
	_anonymous = isChannel;
	_addingOptions = !isChannel;
	_shuffle = isChannel;
	_openPeriod = 24 * 60 * 60;
	return self;
}

- (instancetype)init {
	return [self initWithChatId:0 isChannel:NO];
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindForm;
	self.navigationItem.leftBarButtonItem = [TGBarItem itemWithRole:TGBarRoleCancel
			target:self action:@selector(cancelTapped)];
	self.navigationItem.rightBarButtonItem = [TGBarItem itemWithTitle:TGLocalizedKey(@"CreatePoll.Create", @"Send") primary:YES
			target:self action:@selector(sendTapped)];
	[self rebuild];
	[self focusFieldWithIdentifier:@"question"];
}

- (NSUInteger)filledCount {
	NSUInteger filled = 0;
	for (NSString *option in self.options)
		if (option.length)
			filled++;
	return filled;
}

- (void)rebuild {
	self.title = TGLocalized(self.quiz ? @"New Quiz" : @"New Poll");
	__weak typeof(self) weakSelf = self;

	NSMutableDictionary *question = TGFieldRow(TGLocalizedKey(@"CreatePoll.TextPlaceholder", @"Ask a question"), self.question,
			^(NSString *text){ weakSelf.question = text; });
	question[TGRowFieldIdentifier] = @"question";
	NSMutableDictionary *description = TGFieldRow(TGLocalized(@"Add Description (optional)"),
			self.pollDescription, ^(NSString *text){ weakSelf.pollDescription = text; });
	description[TGRowFieldIdentifier] = @"description";

	NSMutableArray *optionRows = [NSMutableArray array];
	for (NSUInteger i = 0; i < self.options.count; i++){
		BOOL last = i + 1 == self.options.count;
		NSMutableDictionary *row = TGFieldRow(TGLocalized(last ? @"Add an Option" : @"Option"),
				self.options[i], ^(NSString *text){ [weakSelf option:i changed:text]; });
		row[TGRowFieldIdentifier] = [NSString stringWithFormat:@"option%lu", (unsigned long)i];
		row[TGRowFieldMaxLength] = @(kPollOptionLength);
		[optionRows addObject:row];
	}
	NSUInteger filled = [self filledCount];
	NSString *optionsFooter = filled >= kPollMaxOptions
			? TGLocalized(@"You have added the maximum number of options.")
			: TGLocalizedPluralValue(@"You can add 1 more option.", @"You can add %@ more options.",
					[NSString stringWithFormat:@"%lu", (unsigned long)(kPollMaxOptions - filled)],
					(NSInteger)(kPollMaxOptions - filled));

	NSDictionary *media = TGTapRow(TGLocalized(@"Add Media"), TGPollMediaName(self.media),
			^{ [weakSelf mediaTappedFor:-1]; });
	// Official's attach button sits in each option field; here the options
	// with media are listed under the fields, and Add Media asks which one.
	for (NSUInteger i = 0; i < self.options.count; i++){
		NSDictionary *attached = self.optionMedia[@(i)];
		if (attached && [self.options[i] length])
			[optionRows addObject:TGTapRow(self.options[i], TGPollMediaName(attached),
					^{ [weakSelf mediaTappedFor:(NSInteger)i]; })];
	}
	if ([self filledCount])
		[optionRows addObject:TGTapRow(TGLocalized(@"Add Media"), nil, ^{ [weakSelf pickOptionForMedia]; })];
	NSMutableArray *sections = [NSMutableArray arrayWithObjects:
			TGSection(TGLocalized(@"QUESTION"), nil, @[question, description, media]),
			TGSection(TGLocalized(@"OPTIONS"), optionsFooter, optionRows), nil];

	if (self.quiz){
		NSMutableArray *answers = [NSMutableArray array];
		for (NSUInteger i = 0; i < self.options.count; i++){
			if (![self.options[i] length])
				continue;
			[answers addObject:TGCheckRow(self.options[i], nil, [self.correct containsIndex:i], ^{
				[weakSelf toggleCorrect:i];
			})];
		}
		if (answers.count)
			[sections addObject:TGSection(nil, TGLocalized(@"Tap to choose the correct answer"), answers)];
	}

	NSMutableArray *settings = [NSMutableArray array];
	if (!self.isChannel)
		[settings addObject:TGSwitchInfoRow(TGLocalized(@"Show Who Voted"),
				TGLocalized(@"Display voter names on each option"), @"eye", TGIconTileAzure(), !self.anonymous, ^(BOOL on){
			weakSelf.anonymous = !on;
			if (!on)
				weakSelf.addingOptions = NO;
			[weakSelf rebuild];
		})];
	[settings addObject:TGSwitchInfoRow(TGLocalized(@"Allow Multiple Answers"),
			TGLocalized(@"Voters can select more than one option"), @"checkboxSelected", TGIconTileGreen(), self.multiple, ^(BOOL on){
		weakSelf.multiple = on;
		[weakSelf keepOneCorrectUnlessMultiple];
		[weakSelf rebuild];
	})];
	// Official locks this one off in a quiz; a switch that cannot move is
	// left out here instead.
	if (!self.isChannel && !self.quiz)
		[settings addObject:TGSwitchInfoRow(TGLocalized(@"Allow Adding Options"),
				TGLocalized(@"Participants can suggest new options"), @"plus", TGIconTileAmber(), self.addingOptions, ^(BOOL on){
			weakSelf.addingOptions = on;
			if (on)
				weakSelf.anonymous = NO;
			[weakSelf rebuild];
		})];
	[settings addObject:TGSwitchInfoRow(TGLocalized(@"Allow Revoting"),
			TGLocalized(@"Voters can change their vote"), @"undo", TGIconTileViolet(), self.revoting, ^(BOOL on){
		weakSelf.revoting = on;
	})];
	[settings addObject:TGSwitchInfoRow(TGLocalized(@"Shuffle Options"),
			TGLocalized(@"Answers appear in random order for each voter"), @"flip", TGIconTileCoral(), self.shuffle, ^(BOOL on){
		weakSelf.shuffle = on;
	})];
	if (!self.forceQuiz && !self.forceRegular){
		[settings addObject:TGSwitchInfoRow(TGLocalized(@"Set Correct Answer"),
				TGLocalized(self.multiple ? @"Mark one or more options as the right answer"
										  : @"Mark one option as the right answer"), @"poll", TGIconTileGold(), self.quiz, ^(BOOL on){
			weakSelf.quiz = on;
			if (on){
				weakSelf.addingOptions = NO;
				weakSelf.revoting = NO;
			}
			[weakSelf rebuild];
		})];
	}
	[settings addObject:TGSwitchInfoRow(TGLocalized(@"Limit Duration"),
			TGLocalized(@"Automatically close the poll at set time"), @"timer", TGIconTileSky(),
			self.limitDuration, ^(BOOL on){
		weakSelf.limitDuration = on;
		[weakSelf rebuild];
	})];
	NSString *settingsFooter = nil;
	if (self.limitDuration){
		[settings addObject:TGTapRow(TGLocalized(self.closeDate ? @"Poll Ends" : @"Duration"),
				[self timeLimitText], ^{ [weakSelf pickTimeLimit]; })];
		[settings addObject:TGSwitchRow(TGLocalized(@"Hide Results"), self.hideResults, ^(BOOL on){
			weakSelf.hideResults = on;
		})];
		settingsFooter = TGLocalized(@"If you switch this on, results will be visible only after the poll closes.");
	}
	if (self.isChannel){
		[settings addObject:TGSwitchInfoRow(TGLocalized(@"Restrict to Subscribers"),
				TGLocalized(@"Only subscribers who joined 24+ hours ago can vote"), @"contacts", TGIconTileAzure(),
				self.membersOnly, ^(BOOL on){ weakSelf.membersOnly = on; })];
		[settings addObject:TGSwitchInfoRow(TGLocalized(@"Limit by Country"),
				TGLocalized(@"Only users from selected countries can vote"), @"language", TGIconTileAmber(),
				self.limitCountry, ^(BOOL on){
			weakSelf.limitCountry = on;
			if (on && !weakSelf.countries.count)
				[weakSelf addCountry];
			[weakSelf rebuild];
		})];
		if (self.limitCountry)
			[settings addObject:TGTapRow(TGLocalized(@"Allowed Countries"), [self countriesText],
					^{ [weakSelf editCountries]; })];
	}
	[sections addObject:TGSection(TGLocalized(@"SETTINGS"), settingsFooter, settings)];

	if (self.quiz){
		NSMutableDictionary *explanation = TGFieldRow(TGLocalized(@"Add a Comment (Optional)"),
				self.explanation, ^(NSString *text){ weakSelf.explanation = text; });
		explanation[TGRowFieldIdentifier] = @"explanation";
		[sections addObject:TGSection(TGLocalized(@"EXPLANATION"),
				TGLocalized(@"Users will see this comment after choosing a wrong answer, good for educational purposes."),
				@[explanation])];
	}
	self.sections = sections;
	[self reloadRows];
}

/// Official grows the list as you type: the last field filled brings a new
/// empty one, two empty fields at the end fold back into one. The page is
/// rebuilt only when that or the count footer changes, so typing stays cheap.
- (void)option:(NSUInteger)index changed:(NSString *)text {
	if (index >= self.options.count)
		return;
	BOOL wasFilled = [self.options[index] length] > 0;
	self.options[index] = text ?: @"";
	BOOL isFilled = text.length > 0;
	if (wasFilled == isFilled)
		return;
	if (!isFilled){
		[self.correct removeIndex:index];
		[self.optionMedia removeObjectForKey:@(index)];
	}
	NSUInteger count = self.options.count;
	if (isFilled && index + 1 == count && count < kPollMaxOptions)
		[self.options addObject:@""];
	else if (!isFilled && count > 1 && index + 2 == count && ![self.options.lastObject length])
		[self.options removeLastObject];
	[self rebuild];
}

- (void)setForceQuiz:(BOOL)forceQuiz {
	_forceQuiz = forceQuiz;
	if (forceQuiz){
		_quiz = YES;
		_addingOptions = NO;
		_revoting = NO;
	}
}

- (void)setForceRegular:(BOOL)forceRegular {
	_forceRegular = forceRegular;
	if (forceRegular)
		_quiz = NO;
}

- (void)toggleCorrect:(NSUInteger)index {
	if ([self.correct containsIndex:index])
		[self.correct removeIndex:index];
	else {
		if (!self.multiple)
			[self.correct removeAllIndexes];
		[self.correct addIndex:index];
	}
	[self rebuild];
}

- (void)keepOneCorrectUnlessMultiple {
	if (self.multiple || self.correct.count < 2)
		return;
	NSUInteger first = self.correct.firstIndex;
	[self.correct removeAllIndexes];
	[self.correct addIndex:first];
}

#pragma mark - time limit

/// Official's presets, in seconds.
static const int32_t kPollPeriods[] = {1 * 3600, 3 * 3600, 8 * 3600, 24 * 3600, 72 * 3600};

static NSString *TGPollPeriodText(int32_t seconds) {
	if (seconds % 86400 == 0)
		return TGLocalizedPlural(@"%d day", @"%d days", seconds / 86400);
	return TGLocalizedPlural(@"%d hour", @"%d hours", seconds / 3600);
}

- (NSString *)timeLimitText {
	if (!self.closeDate)
		return TGPollPeriodText(self.openPeriod);
	NSDateFormatter *format = [[NSDateFormatter alloc] init];
	format.dateStyle = NSDateFormatterMediumStyle;
	format.timeStyle = NSDateFormatterShortStyle;
	return [format stringFromDate:[NSDate dateWithTimeIntervalSince1970:self.closeDate]];
}

- (void)pickTimeLimit {
	[self.view endEditing:YES];
	NSMutableArray *titles = [NSMutableArray array];
	for (size_t i = 0; i < sizeof(kPollPeriods) / sizeof(kPollPeriods[0]); i++)
		[titles addObject:TGPollPeriodText(kPollPeriods[i])];
	[titles addObject:TGLocalized(@"Custom")];
	__weak typeof(self) weakSelf = self;
	UIView *host = self.navigationController.view ?: self.view;
	[TGAlertSheet showChoices:titles title:nil destructiveIndex:-1 inView:host onChoice:^(NSInteger index){
		if (index < (NSInteger)(titles.count - 1)){
			weakSelf.openPeriod = kPollPeriods[index];
			weakSelf.closeDate = 0;
			[weakSelf rebuild];
			return;
		}
		// TDLib takes a close_date up to poll_open_period_max ahead; official's
		// schedule screen allows a year, and a longer one answers with an error.
		NSDate *now = [NSDate date];
		NSDate *current = weakSelf.closeDate ? [NSDate dateWithTimeIntervalSince1970:weakSelf.closeDate]
				: [now dateByAddingTimeInterval:weakSelf.openPeriod];
		[TGSheet showDatePickerInView:host minimum:[now dateByAddingTimeInterval:60]
							  maximum:[now dateByAddingTimeInterval:365 * 86400] date:current
							doneTitle:TGLocalized(@"Set Deadline") onDone:^(NSDate *date){
			weakSelf.closeDate = (int32_t)date.timeIntervalSince1970;
			weakSelf.openPeriod = 0;
			[weakSelf rebuild];
		}];
	}];
}

#pragma mark - bar buttons

#pragma mark - media and countries

/// Official's attach button: media to add, or Replace and Delete once there
/// is some.
- (void)mediaTappedFor:(NSInteger)target {
	NSDictionary *current = target < 0 ? self.media : self.optionMedia[@(target)];
	if (!current){
		[self chooseMediaFor:target];
		return;
	}
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:@[TGLocalized(@"Replace"), TGLocalized(@"Delete")] title:nil destructiveIndex:1
					   inView:self.view onChoice:^(NSInteger index){
		if (index == 0)
			[weakSelf chooseMediaFor:target];
		else
			[weakSelf setMedia:nil forTarget:target];
	}];
}

- (void)pickOptionForMedia {
	NSMutableArray *titles = [NSMutableArray array], *indexes = [NSMutableArray array];
	for (NSUInteger i = 0; i < self.options.count; i++)
		if ([self.options[i] length] && !self.optionMedia[@(i)]){
			[titles addObject:self.options[i]];
			[indexes addObject:@(i)];
		}
	if (!titles.count)
		return;
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:titles title:nil destructiveIndex:-1 inView:self.view onChoice:^(NSInteger index){
		if (index >= 0 && index < (NSInteger)indexes.count)
			[weakSelf chooseMediaFor:[indexes[(NSUInteger)index] integerValue]];
	}];
}

- (void)chooseMediaFor:(NSInteger)target {
	self.mediaTarget = target;
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:@[TGLocalized(@"Gallery"), TGLocalized(@"File"), TGLocalized(@"Location")] title:nil
			 destructiveIndex:-1 inView:self.view onChoice:^(NSInteger index){
		if (index == 0) [weakSelf pickGallery];
		else if (index == 1) [weakSelf pickFile];
		else if (index == 2) [weakSelf pickLocation];
	}];
}

- (void)setMedia:(NSDictionary *)media forTarget:(NSInteger)target {
	if (target < 0)
		self.media = media;
	else {
		if (!self.optionMedia)
			self.optionMedia = [NSMutableDictionary dictionary];
		if (media) self.optionMedia[@(target)] = media;
		else [self.optionMedia removeObjectForKey:@(target)];
	}
	[self rebuild];
}

/// A file TDLib uploads when the poll is sent, so each pick gets its own name.
static NSString *TGPollMediaFile(NSString *extension) {
	return [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"poll-%@.%@",
			[[NSProcessInfo processInfo] globallyUniqueString], extension.length ? extension : @"dat"]];
}

static NSString *TGPollMediaName(NSDictionary *media) {
	NSDictionary *names = @{@"photo" : @"Photo", @"video" : @"Video", @"document" : @"File", @"location" : @"Location"};
	return media ? TGLocalized(names[media[@"kind"]] ?: @"Photo") : nil;
}

- (void)pickGallery {
	NSInteger target = self.mediaTarget;
	__weak typeof(self) weakSelf = self;
	[TGPresent pickMediaFrom:self source:TGMediaSourceLibrary videos:YES sourceView:nil onPick:^(NSDictionary *info){
		NSURL *movie = info[UIImagePickerControllerMediaURL];
		if (movie){
			NSString *path = TGPollMediaFile(movie.pathExtension);
			if (![[NSFileManager defaultManager] copyItemAtPath:movie.path toPath:path error:nil])
				return;
			AVURLAsset *asset = [AVURLAsset URLAssetWithURL:movie options:nil];
			AVAssetTrack *track = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
			CGSize size = CGSizeApplyAffineTransform(track.naturalSize, track.preferredTransform);
			[weakSelf setMedia:@{@"kind" : @"video", @"path" : path,
								 @"duration" : @((int)lround(CMTimeGetSeconds(asset.duration))),
								 @"width" : @((int)fabs(size.width)), @"height" : @((int)fabs(size.height))}
					 forTarget:target];
			return;
		}
		UIImage *image = info[UIImagePickerControllerOriginalImage];
		NSString *path = TGPollMediaFile(@"jpg");
		if (!image || ![UIImageJPEGRepresentation(image, TGCompressionQualityHigh) writeToFile:path atomically:YES])
			return;
		[weakSelf setMedia:@{@"kind" : @"photo", @"path" : path,
							 @"width" : @((int)(image.size.width * image.scale)),
							 @"height" : @((int)(image.size.height * image.scale))} forTarget:target];
	}];
}

/// The document picker came with iOS 8; earlier the row says so, as the
/// chat's own File does.
- (void)pickFile {
	Class pickerClass = NSClassFromString(@"UIDocumentPickerViewController");
	if (!pickerClass){
		[TGAlertSheet showMessage:TGLocalized(@"Sending files needs iOS 8 or later.")
							title:TGLocalized(@"File") inView:self.view];
		return;
	}
	id picker = [[pickerClass alloc] initWithDocumentTypes:@[(NSString *)kUTTypeData]
													inMode:1 /* UIDocumentPickerModeImport */];
	[picker setDelegate:self];
	[TGPresent presentSystem:picker from:self sourceView:nil];
}

- (void)attachFileAtURL:(NSURL *)url {
	NSString *path = TGPollMediaFile(url.pathExtension);
	if (url && [[NSFileManager defaultManager] copyItemAtPath:url.path toPath:path error:nil])
		[self setMedia:@{@"kind" : @"document", @"path" : path} forTarget:self.mediaTarget];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentAtURL:(NSURL *)url {
	[TGPresent dismissSystem:controller];
	[self attachFileAtURL:url];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray *)urls {
	[TGPresent dismissSystem:controller];
	[self attachFileAtURL:urls.firstObject];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
	[TGPresent dismissSystem:controller];
}

/// Official sends a point the user picks on a map; here it is where the
/// device is now.
- (void)pickLocation {
	NSInteger target = self.mediaTarget;
	__weak typeof(self) weakSelf = self;
	[TGOneShotLocation locate:^(CLLocation *location, NSString *error){
		TGPollComposeViewController *me = weakSelf;
		if (!me)
			return;
		if (!location){
			[TGAlertSheet showMessage:error title:nil inView:me.view];
			return;
		}
		[me setMedia:@{@"kind" : @"location", @"latitude" : @(location.coordinate.latitude),
					   @"longitude" : @(location.coordinate.longitude)} forTarget:target];
	}];
}

- (NSString *)countriesText {
	if (self.countries.count == 1)
		return self.countries[0][@"name"];
	return TGLocalizedPlural(@"%d country", @"%d countries", (NSInteger)self.countries.count);
}

- (void)addCountry {
	__weak typeof(self) weakSelf = self;
	[[TGAccountStore shared] countriesWithCompletion:^(NSArray *all){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGPollComposeViewController *me = weakSelf;
			if (!me)
				return;
			TGCountryPickerViewController *picker = [[TGCountryPickerViewController alloc] initWithCountries:all
					picked:^(NSDictionary *country){
				if (!weakSelf.countries)
					weakSelf.countries = [NSMutableArray array];
				if (country[@"code"] && ![[weakSelf.countries valueForKey:@"code"] containsObject:country[@"code"]])
					[weakSelf.countries addObject:country];
				[weakSelf rebuild];
			}];
			[me.navigationController pushViewController:picker animated:YES];
		});
	}];
}

/// Official opens a multi-select list; here the chosen ones are listed to
/// drop, with Add Country first.
- (void)editCountries {
	NSMutableArray *titles = [NSMutableArray arrayWithObject:TGLocalized(@"Add Country")];
	for (NSDictionary *country in self.countries)
		[titles addObject:country[@"name"] ?: @""];
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:titles title:TGLocalized(@"Allowed Countries") destructiveIndex:-1
					   inView:self.view onChoice:^(NSInteger index){
		if (index == 0){
			[weakSelf addCountry];
		} else if (index - 1 < (NSInteger)weakSelf.countries.count){
			[weakSelf.countries removeObjectAtIndex:(NSUInteger)(index - 1)];
			if (!weakSelf.countries.count)
				weakSelf.limitCountry = NO;
			[weakSelf rebuild];
		}
	}];
}

- (BOOL)hasAnyData {
	return self.question.length || self.pollDescription.length || [self filledCount] ||
			self.explanation.length || self.media;
}

- (void)cancelTapped {
	if (![self hasAnyData]){
		[TGPresent dismissModal:self];
		return;
	}
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showAlertActions:@[TGLocalized(@"No"), TGLocalized(@"Yes")] title:nil
			message:TGLocalized(@"Discard Poll?") inView:self.navigationController.view ?: self.view
			onAction:^(NSInteger index){
		if (index == 1)
			[TGPresent dismissModal:weakSelf];
	}];
}

/// Official's checks, in its order, each a short note at the bottom.
- (NSString *)missing {
	if (![[self.question stringByTrimmingCharactersInSet:
			NSCharacterSet.whitespaceAndNewlineCharacterSet] length])
		return @"Enter a question";
	if ([self filledCount] < (self.quiz ? 2 : 1))
		return self.quiz ? @"Add at least two options" : @"Add at least one option";
	if (self.quiz && !self.correct.count)
		return self.multiple ? @"Select at least one correct option" : @"Select a correct option";
	return nil;
}

- (void)sendTapped {
	if (self.sending)
		return;
	[self.view endEditing:YES];
	NSString *missing = [self missing];
	if (missing){
		[self toast:TGLocalized(missing)];
		return;
	}
	// TDLib counts the correct answers among the options it is sent, and the
	// empty trailing field is not sent.
	NSMutableArray *options = [NSMutableArray array];
	NSMutableArray *correct = [NSMutableArray array];
	for (NSUInteger i = 0; i < self.options.count; i++){
		if (![self.options[i] length])
			continue;
		if ([self.correct containsIndex:i])
			[correct addObject:@(options.count)];
		NSDictionary *attached = self.optionMedia[@(i)];
		[options addObject:attached ? @{@"text" : self.options[i], @"media" : attached} : self.options[i]];
	}
	NSDictionary *draft = @{
		@"question" : self.question ?: @"", @"description" : self.pollDescription ?: @"",
		@"options" : options, @"anonymous" : @(self.anonymous), @"multiple" : @(self.multiple),
		@"addingOptions" : @(self.addingOptions), @"revoting" : @(self.revoting),
		@"shuffle" : @(self.shuffle), @"quiz" : @(self.quiz), @"correct" : correct,
		@"explanation" : self.explanation ?: @"",
		@"openPeriod" : @(self.limitDuration ? self.openPeriod : 0),
		@"closeDate" : @(self.limitDuration ? self.closeDate : 0),
		@"hideResults" : @(self.limitDuration && self.hideResults),
		@"media" : self.media ?: @{},
		@"membersOnly" : @(self.isChannel && self.membersOnly),
		@"countryCodes" : self.isChannel && self.limitCountry ? [self.countries valueForKey:@"code"] : @[],
	};
	self.sending = YES;
	__weak typeof(self) weakSelf = self;
	[[TGSendStore shared] sendPoll:draft toChat:self.chatId completion:^(BOOL ok, NSString *error){
		weakSelf.sending = NO;
		if (!ok){
			[weakSelf toast:error ?: TGLocalized(@"An error occurred.")];
			return;
		}
		[TGPresent dismissModal:weakSelf];
	}];
}

@end
