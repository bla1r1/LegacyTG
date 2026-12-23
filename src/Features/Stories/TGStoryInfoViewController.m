#import "TGReportViewController.h"
#import "TGStoryInfoViewController.h"
#import "TGTheme.h"
#import "TGStyle.h"
#import "TGAlertSheet.h"
#import "TGIcons.h"
#import "TGLocalization.h"
#import "TGStoryText.h"
#import "TGRows.h"
#import "TGStoryStore.h"
#import "TGMessageStore.h"
#import "TGControls.h"

/// The mappings live in TGStoryText.h so the host tests exercise the same
/// function the screen calls.

@interface TGStoryInfoViewController ()
/// What was changed from this sheet, by user id.
@property (nonatomic, strong) NSDictionary *storiesHidden;
@property (nonatomic, assign) int64_t chatId;
@property (nonatomic, assign) int32_t storyId;
@property (nonatomic, strong) NSDictionary *story;
@property (nonatomic, strong) NSMutableArray *rows;
/// The sheet has no navigation bar, so closing is this control over the table.
@property (nonatomic, strong) UIButton *closeButton;
@end

@implementation TGStoryInfoViewController

- (instancetype)initWithChatId:(int64_t)chatId
					   storyId:(int32_t)storyId
						 story:(NSDictionary *)story {
	self = [super initWithStyle:UITableViewStyleGrouped];
	if (self){
		_chatId = chatId;
		_storyId = storyId;
		_story = [story copy] ?: @{};
		_rows = [NSMutableArray array];
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindDetail;
	self.title = @"Story";
	[[TGTheme shared] styleGroupedTable:self.tableView];

	self.closeButton = TGGlyphButton([TGIcons glyphNamed:@"close"
			colour:[[TGTheme shared] primaryTextColour]
			side:TGMetricStoryCloseSide - TGMetricPadSmall], CGRectZero,
			self, @selector(doneTapped));
	[self.view addSubview:self.closeButton];
	[self buildRows];
}

/// The one place the sheet's sections are built. Rows are shared-model rows;
/// interactions, forwards and statistics append to `rows` and call this again,
/// so a reload never reads a half-built list.
- (void)publishRows {
	self.sections = @[TGSection(
			TGLocalized(@"Story"),
			nil, self.rows)];
	[self reloadRows];
}

- (void)buildRows {
	NSMutableArray *rows = [TGStoryInfoRowsModel(self.story) mutableCopy];
	__weak typeof(self) weakSelf = self;
	NSInteger firstAction = rows.count - 4;
	if (firstAction >= 0){
		rows[(NSUInteger)firstAction][TGRowTap] =
				^{ [weakSelf loadInteractions]; };
		rows[(NSUInteger)firstAction + 1][TGRowTap] =
				^{ [weakSelf loadPublicForwards]; };
		rows[(NSUInteger)firstAction + 2][TGRowTap] =
				^{ [weakSelf loadStatistics]; };
		rows[(NSUInteger)firstAction + 3][TGRowTap] =
				^{ [TGStoryInfoViewController reportStory:weakSelf.storyId
						ofChat:weakSelf.chatId from:weakSelf]; };
	}
	self.rows = rows;
	[self publishRows];
}

- (void)loadInteractions {
	int64_t ownChat = [[TGMessageStore shared]savedMessagesChatId];
	__weak typeof(self) weakSelf = self;
	void (^done)(NSDictionary *, NSString *) = ^(NSDictionary *page, NSString *error){
		TGStoryInfoViewController *me = weakSelf;
		if (!me)
			return;
		if (!page){
			[TGAlertSheet showMessage:error ?: @"An error occurred."
								title:@"Interactions" inView:me.view];
			return;
		}
		[me appendPage:page];
	};
	if (self.chatId == ownChat)
		[[TGStoryStore shared]storyInteractionsForStory:self.storyId
											   query:@""
										onlyContacts:NO
									   preferForwards:NO
								   preferWithReaction:NO
											   offset:@""
												limit:20
										  completion:done];
	else
		[[TGStoryStore shared]chatStoryInteractionsForStory:self.storyId
												fromChat:self.chatId
										   reactionEmoji:nil
										  preferForwards:NO
												  offset:@""
												   limit:20
											  completion:done];
}

- (void)appendPage:(NSDictionary *)page {
	NSArray *interactions = page[@"interactions"];
	NSMutableArray *added = [NSMutableArray array];
	[added addObject:TGStoryInfoRowModel(TGLocalized(@"Interactions"),
			[NSString stringWithFormat:@"%@ total, %@ forwards, %@ reactions",
					page[@"totalCount"] ?: @(0),
					page[@"totalForwardCount"] ?: @(0),
					page[@"totalReactionCount"] ?: @(0)], nil)];
	for (NSDictionary *row in interactions){
		NSString *kind = TGStoryInteractionNoun(row[@"kind"]);
		NSString *reaction = row[@"reaction"] ?: @"";
		NSString *detail = [NSString stringWithFormat:@"%@ · %@%@",
				TGStoryDateText(row[@"date"]), kind,
				reaction.length ? [@" · " stringByAppendingString:reaction] : @""];
		NSMutableDictionary *line = [TGStoryInfoRowModel(row[@"name"] ?: TGLocalized(@"Someone"),
				detail, nil) mutableCopy];
		__weak typeof(self) weakSelf = self;
		if (self.chatId == [[TGMessageStore shared] savedMessagesChatId] && [row[@"actorKind"] isEqual:@"user"])
			line[TGRowTap] = ^{ [weakSelf askAboutViewer:row]; };
		[added addObject:line];
	}
	if (!interactions.count)
		[added addObject:[self.story[@"hasExpiredViewers"] boolValue]
				? [self wrappedRow:TGLocalized(@"List of viewers becomes unavailable **24 hours** after the story expires.")]
				: TGStoryInfoRowModel(TGLocalized(@"No views"), nil, nil)];
	[self.rows addObjectsFromArray:added];
	[self publishRows];
}

- (NSDictionary *)wrappedRow:(NSString *)text {
	NSMutableDictionary *row = [TGStoryInfoRowModel(TGLocalized(@"No views"),
			[text stringByReplacingOccurrencesOfString:@"**" withString:@""], nil) mutableCopy];
	row[TGRowDetailLines] = @3;
	return row;
}

/// Official's menu on a viewer of your story: whether they go on seeing them.
- (void)askAboutViewer:(NSDictionary *)viewer {
	BOOL hidden = [self.storiesHidden[viewer[@"actorId"]] ?: viewer[@"storiesHidden"] boolValue];
	__weak typeof(self) weakSelf = self;
	NSString *title = hidden ? TGLocalizedFormat(@"Show My Stories To %@", viewer[@"name"])
			: TGLocalizedFormat(@"Hide My Stories From %@", viewer[@"name"]);
	[TGAlertSheet showChoices:@[title] title:nil destructiveIndex:-1 inView:self.view onChoice:^(NSInteger index){
		if (index != 0)
			return;
		[[TGStoryStore shared] hideMyStories:!hidden fromUser:[viewer[@"actorId"] longLongValue] completion:^(BOOL ok){
			TGStoryInfoViewController *me = weakSelf;
			if (ok){
				NSMutableDictionary *known = [me.storiesHidden mutableCopy] ?: [NSMutableDictionary dictionary];
				known[viewer[@"actorId"]] = @(!hidden);
				me.storiesHidden = known;
			} else if (me)
				[TGAlertSheet showMessage:TGLocalized(@"An error occurred.") title:nil inView:me.view];
		}];
	}];
}

- (void)loadPublicForwards {
	__weak typeof(self) weakSelf = self;
	[[TGStoryStore shared]storyPublicForwards:self.storyId
								  fromChat:self.chatId
									offset:@""
									 limit:20
								completion:^(NSDictionary *page, NSString *error){
		TGStoryInfoViewController *me = weakSelf;
		if (!me)
			return;
		if (!page){
			[TGAlertSheet showMessage:error ?: @"An error occurred."
								title:@"Forwarded Messages" inView:me.view];
			return;
		}
		NSMutableArray *added = [NSMutableArray array];
		[added addObject:TGStoryInfoRowModel(TGLocalized(@"Forwarded Messages"),
				[NSString stringWithFormat:@"%@ total",
						page[@"totalCount"] ?: @(0)], nil)];
		for (NSDictionary *row in page[@"forwards"]){
			NSString *title = row[@"title"];
			if (!title.length)
				title = [row[@"kind"] isEqualToString:@"story"]
						? TGLocalized(@"Story") : TGLocalized(@"Forwarded Messages");
			NSString *detail = row[@"text"];
			if (!detail.length)
				detail = TGStoryDateText(row[@"date"]);
			[added addObject:TGStoryInfoRowModel(title, detail, nil)];
		}
		[me.rows addObjectsFromArray:added];
		[me publishRows];
	}];
}

- (void)loadStatistics {
	__weak typeof(self) weakSelf = self;
	CGFloat white = 0;
	[[[TGTheme shared] listBackgroundColour] getWhite:&white alpha:NULL];
	[[TGStoryStore shared]storyStatistics:self.storyId
							  fromChat:self.chatId
								isDark:white < 0.5
							completion:^(NSDictionary *statistics, NSString *error){
		TGStoryInfoViewController *me = weakSelf;
		if (!me)
			return;
		if (!statistics){
			[TGAlertSheet showMessage:error ?: @"An error occurred."
								title:@"Story Statistics" inView:me.view];
			return;
		}
		NSMutableArray *added = [NSMutableArray array];
		NSDictionary *interaction = statistics[@"interaction"] ?: @{};
		NSDictionary *reaction = statistics[@"reaction"] ?: @{};
		[added addObject:TGStoryInfoRowModel(TGLocalized(@"Interactions"),
				interaction[@"kind"] ?: TGLocalized(@"none"), nil)];
		for (NSString *line in interaction[@"lines"] ?: @[])
			[added addObject:TGStoryInfoRowModel(line, nil, nil)];
		[added addObject:TGStoryInfoRowModel(TGLocalized(@"Reactions"),
				reaction[@"kind"] ?: TGLocalized(@"none"), nil)];
		for (NSString *line in reaction[@"lines"] ?: @[])
			[added addObject:TGStoryInfoRowModel(line, nil, nil)];
		[me.rows addObjectsFromArray:added];
		[me publishRows];
	}];
}

#pragma mark - reporting

+ (void)reportStory:(int32_t)storyId ofChat:(int64_t)chatId from:(UIViewController *)host {
	[TGReportViewController reportWithTitle:TGLocalized(@"Report Story") optionId:nil
			send:^(NSString *optionId, NSString *text, void (^answer)(NSDictionary *, NSString *)){
		[[TGStoryStore shared] reportStory:storyId fromChat:chatId optionId:optionId
									  text:text completion:answer];
	} selectMessages:nil from:host];
}

#pragma mark - table

- (void)viewDidLayoutSubviews {
	[super viewDidLayoutSubviews];
	CGFloat side = TGMetricStoryCloseSide;
	self.closeButton.frame = CGRectMake(self.view.bounds.size.width - side - TGMetricPadMedium,
			TGMetricPadMedium, side, side);
}

- (void)doneTapped {
	// Added as the viewer's overlay panel: take it off, leave the story.
	if (self.overlayPanel && self.parentViewController){
		[self willMoveToParentViewController:nil];
		[self.view removeFromSuperview];
		[self removeFromParentViewController];
		return;
	}
	if (self.presentingViewController)
		[self dismissViewControllerAnimated:YES completion:nil];
	else
		[self.navigationController popViewControllerAnimated:YES];
}

@end
