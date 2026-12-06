#import "TGMediaCalendarViewController.h"
#import "TGProfileStore.h"
#import "TGProfileTabs.h"
#import "TGLocalization.h"
#import "TGUIFormat.h"
#import "TGRows.h"

@interface TGMediaCalendarViewController ()
@property (nonatomic, assign) int64_t chatId;
@property (nonatomic, copy) NSString *filter;
@property (nonatomic, strong) NSArray *days;
@property (nonatomic, assign) BOOL ended;
@property (nonatomic, assign) BOOL loading;
@end

@implementation TGMediaCalendarViewController

- (instancetype)initWithChatId:(int64_t)chatId filter:(NSString *)filter {
	if ((self = [super initWithPageKind:TGPageKindList])){
		_chatId = chatId;
		_filter = [filter copy];
		_days = @[];
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = TGLocalized(@"Calendar");
	self.emptyTitle = TGLocalized(@"No Results");
	[self showLoading];
	[self loadMore];
}

/// TDLib answers a stretch of days per call; Earlier asks for the next one
/// from the oldest day shown.
- (void)loadMore {
	if (self.loading || self.ended)
		return;
	self.loading = YES;
	int64_t from = [[self.days.lastObject objectForKey:@"messageId"] longLongValue];
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] mediaCalendarInChat:self.chatId filter:self.filter
			fromMessageId:from completion:^(NSArray *days){
		TGMediaCalendarViewController *me = weakSelf;
		if (!me)
			return;
		me.loading = NO;
		NSMutableArray *all = [me.days mutableCopy];
		for (NSDictionary *day in days)
			if ([day[@"messageId"] longLongValue] != from)
				[all addObject:day];
		me.ended = all.count == me.days.count;
		me.days = all;
		[me rebuildSections];
	}];
}

- (void)rebuildSections {
	__weak typeof(self) weakSelf = self;
	NSMutableArray *sections = [NSMutableArray array];
	for (NSDictionary *month in TGProfileGroupItemsByMonth(self.days)){
		NSMutableArray *rows = [NSMutableArray array];
		for (NSDictionary *day in month[@"items"]){
			int64_t messageId = [day[@"messageId"] longLongValue];
			NSString *title = TGAppDate([day[@"date"] doubleValue],
					NSDateFormatterLongStyle, NSDateFormatterNoStyle);
			NSMutableDictionary *row = [TGTapRow(title,
					[NSString stringWithFormat:@"%@", day[@"count"]], ^{
				[weakSelf pick:messageId];
			}) mutableCopy];
			row[TGRowRawTitle] = @YES;
			row[TGRowRawDetail] = @YES;
			[rows addObject:row];
		}
		[sections addObject:TGSection(month[@"title"], nil, rows)];
	}
	if (self.days.count && !self.ended)
		[sections addObject:TGSection(nil, nil, @[TGActionRow(TGLocalized(@"Show More"),
				^{ [weakSelf loadMore]; })])];
	self.sections = sections;
	[self reloadRows];
}

- (void)pick:(int64_t)messageId {
	void (^pick)(int64_t) = self.onPickMessage;
	[self.navigationController popViewControllerAnimated:YES];
	if (pick)
		pick(messageId);
}

@end
