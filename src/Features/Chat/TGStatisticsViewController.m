//
// TGStatisticsViewController.m - statistics with their graphs. A graph is
// drawn once into a picture: nothing on the A4 redraws lines while the list
// scrolls. Every kind (line, bar, area, step) is drawn as lines.
//
#import "TGStatisticsViewController.h"
#import "TGSnackbar.h"
#import "TGChatViewController.h"
#import "TGRows.h"
#import "TGTheme.h"
#import "TGThemeFile.h"
#import "TGStyle.h"
#import "TGLocalization.h"
#import "TGMessageStore.h"
#import "TGStatChart.h"
#import "TGPrepaidGiveawayViewController.h"
#import "TGUIFormat.h"
#import "TGStarsStore.h"
#import "TGPresent.h"

static const CGFloat kChartHeight = 150.0f;

@interface TGStatisticsViewController ()
@property (nonatomic, assign) int64_t chatId;
@property (nonatomic, copy) NSArray *statRows;
/// Section title -> chart JSON, or an NSString error, once known.
@property (nonatomic, strong) NSMutableDictionary *charts;
/// The Boosts tab: nil until asked, then the status and the boosters.
@property (nonatomic, strong) NSDictionary *boostStatus;
@property (nonatomic, strong) NSArray *boosters;
@property (nonatomic, copy) NSString *boostError;
@property (nonatomic, assign) BOOL boostsShown;
@end

@implementation TGStatisticsViewController

- (instancetype)initWithChatId:(int64_t)chatId rows:(NSArray *)rows {
	self = [super init];
	if (self){
		_chatId = chatId;
		_statRows = [rows copy];
		_charts = [NSMutableDictionary dictionary];
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindDetail;
	self.title = TGLocalized(self.boostsShown ? @"Boosts" : @"Statistics");
	__weak typeof(self) weakSelf = self;
	for (NSDictionary *row in self.statRows){
		NSDictionary *graph = row[@"graph"];
		NSString *title = row[@"title"];
		NSString *type = graph[@"@type"];
		if ([type isEqualToString:@"statisticalGraphData"])
			self.charts[title] = graph[@"json_data"] ?: @"";
		else if ([type isEqualToString:@"statisticalGraphError"])
			self.charts[title] = @{@"error" : graph[@"error_message"] ?: @""};
		else if ([type isEqualToString:@"statisticalGraphAsync"])
			[[TGMessageStore shared] statisticalGraph:graph[@"token"] inChat:self.chatId
										   completion:^(NSString *json, NSString *error){
				TGStatisticsViewController *me = weakSelf;
				me.charts[title] = json ?: @{@"error" : error ?: @""};
				[me rebuild];
			}];
	}
	[self rebuild];
}

/// The graph as a picture: a light grid, the series as lines, the first and
/// last dates under it and the series names in their colours.
- (UIImage *)pictureForChart:(NSDictionary *)chart width:(CGFloat)width {
	TGTheme *theme = [TGTheme shared];
	CGFloat legendH = TGMetricLineCaption;
	CGFloat plotH = kChartHeight - TGDoubled(legendH);
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(width, kChartHeight), NO, 0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	[[theme separatorColour] setStroke];
	CGContextSetLineWidth(ctx, TGMetricHairline);
	for (int i = 0; i <= 4; i++){
		CGFloat y = roundf(plotH * i / 4.0f) + TGMetricHairline;
		CGContextMoveToPoint(ctx, 0, y);
		CGContextAddLineToPoint(ctx, width, y);
	}
	CGContextStrokePath(ctx);
	double top = TGStatChartMax(chart);
	NSArray *x = chart[@"x"];
	CGContextSetLineWidth(ctx, TGMetricBorderWidth + TGMetricHairline);
	CGContextSetLineJoin(ctx, kCGLineJoinRound);
	for (NSDictionary *series in chart[@"series"]){
		NSArray *values = series[@"values"];
		if (values.count < 2)
			continue;
		[(TGColourFromHexString(series[@"colour"]) ?: [theme accentColour]) setStroke];
		for (NSUInteger i = 0; i < values.count; i++){
			CGFloat px = width * i / (CGFloat)(values.count - 1);
			CGFloat py = plotH - plotH * (CGFloat)([values[i] doubleValue] / top);
			if (i == 0)
				CGContextMoveToPoint(ctx, px, py);
			else
				CGContextAddLineToPoint(ctx, px, py);
		}
		CGContextStrokePath(ctx);
	}
	UIFont *font = TGFontMicro();
	[[theme secondaryTextColour] setFill];
	// Day graphs carry milliseconds; hour and weekday ones small numbers.
	double first = [x.firstObject doubleValue], last = [x.lastObject doubleValue];
	if (first > 1e11){
		NSString *from = TGAppDate(first / 1000, NSDateFormatterShortStyle, NSDateFormatterNoStyle);
		NSString *to = TGAppDate(last / 1000, NSDateFormatterShortStyle, NSDateFormatterNoStyle);
		[from drawInRect:CGRectMake(0, plotH, TGHalf(width), legendH) withFont:font];
		[to drawInRect:CGRectMake(TGHalf(width), plotH, TGHalf(width), legendH) withFont:font
		 lineBreakMode:NSLineBreakByClipping alignment:NSTextAlignmentRight];
	}
	NSString *topText = TGCompactCount((int64_t)top);
	[topText drawAtPoint:CGPointMake(0, TGMetricHairline) withFont:font];
	CGFloat lx = 0;
	for (NSDictionary *series in chart[@"series"]){
		[(TGColourFromHexString(series[@"colour"]) ?: [theme accentColour]) setFill];
		CGSize size = [series[@"name"] sizeWithFont:font];
		if (lx + size.width > width)
			break;
		[series[@"name"] drawAtPoint:CGPointMake(lx, plotH + legendH) withFont:font];
		lx += size.width + TGMetricPad;
	}
	UIImage *picture = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return picture;
}

- (void)showBoostsTab {
	self.boostsShown = YES;
	self.title = TGLocalized(@"Boosts");
	__weak typeof(self) weakSelf = self;
	[[TGStarsStore shared] chatBoostStatusForChat:self.chatId completion:^(NSDictionary *status, NSString *error){
		TGStatisticsViewController *me = weakSelf;
		me.boostStatus = status;
		me.boostError = status ? nil : (error ?: TGLocalized(@"An error occurred."));
		[me rebuild];
	}];
	[[TGStarsStore shared] chatBoostsForChat:self.chatId offset:@"" limit:50
			completion:^(NSDictionary *page, NSString *error){
		(void)error;
		weakSelf.boosters = page[@"boosts"] ?: @[];
		[weakSelf rebuild];
	}];
	if (self.isViewLoaded)
		[self rebuild];
}

/// Opens the Boosts page for this chat. ponytail: official shows it as a
/// second tab; the shared scope strip is not drawn for a light page yet, so
/// it is one row away.
- (void)openBoosts {
	TGStatisticsViewController *boosts = [[TGStatisticsViewController alloc] initWithChatId:self.chatId rows:@[]];
	boosts.channel = self.channel;
	boosts.hidesBottomBarWhenPushed = YES;
	[boosts showBoostsTab];
	[TGPresent openController:boosts from:self];
}

- (void)openChat:(int64_t)chatId message:(int64_t)messageId {
	TGChatViewController *chat = [[TGChatViewController alloc] init];
	chat.chatId = chatId;
	chat.chatTitle = [[TGMessageStore shared] titleForChat:chatId];
	chat.initialMessageId = messageId;
	chat.hidesBottomBarWhenPushed = YES;
	[TGPresent openController:chat from:self];
}

- (void)openChatOfUser:(int64_t)userId {
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] privateChatWithUser:userId completion:^(int64_t chatId){
		dispatch_async(dispatch_get_main_queue(), ^{
			if (chatId)
				[weakSelf openChat:chatId message:0];
		});
	}];
}

/// A booster opens their chat, a gift or a giveaway its code, and a boost
/// still waiting for a winner says so (ChannelStatsController openBoost).
- (void)openBoost:(NSDictionary *)boost {
	int64_t userId = [boost[@"userId"] longLongValue];
	NSString *code = boost[@"giftCode"];
	if (code.length)
		[TGChatViewController openLink:[@"https://t.me/giftcode/" stringByAppendingString:code] from:self];
	else if (userId)
		[self openChatOfUser:userId];
	else if (![boost[@"unclaimed"] boolValue] && [boost[@"starCount"] longLongValue] <= 0)
		[TGSnackbar showInView:self.view text:TGLocalized(@"The recipient will be selected when the giveaway ends.")
					   seconds:3 onCommit:nil];
	else if ([boost[@"giveawayMessageId"] longLongValue])
		[self openChat:self.chatId message:[boost[@"giveawayMessageId"] longLongValue]];
}

/// Official ChannelStatsController's Boosts tab: OVERVIEW, the boosters,
/// LINK FOR BOOSTING. ponytail: no Get Boosts via Gifts; giveaways are
/// paid Premium and stay on official.
- (NSArray *)boostSections {
	if (self.boostError)
		return @[TGSection(nil, nil, @[TGRow(TGKindPlain, self.boostError)])];
	if (!self.boostStatus)
		return @[TGSection(nil, nil, @[TGRow(TGKindPlain, TGLocalized(@"Loading..."))])];
	NSMutableArray *overview = [NSMutableArray array];
	for (NSArray *item in TGBoostOverview(self.boostStatus, self.channel)) {
		NSMutableDictionary *row = TGRow(TGKindPlain, TGLocalized(item[0]));
		row[TGRowDetail] = item[1];
		[overview addObject:row];
	}
	NSMutableArray *people = [NSMutableArray array];
	__weak typeof(self) weakSelf = self;
	for (NSDictionary *boost in self.boosters) {
		int64_t userId = [boost[@"userId"] longLongValue];
		double until = [boost[@"expirationDate"] doubleValue];
		NSDictionary *line = TGBoostRow(boost, userId ? [[TGMessageStore shared] nameForUserId:userId] : nil,
				until > 0 ? TGAppDate(until, NSDateFormatterMediumStyle, NSDateFormatterNoStyle) : nil);
		if (!line)
			continue;
		void (^open)(void) = ^{ [weakSelf openBoost:boost]; };
		NSMutableDictionary *row = userId ? TGPeerRow(@(userId), line[@"title"], line[@"detail"], open)
				: TGSubtitleRow(line[@"title"], line[@"detail"], open);
		if (userId)
			row[TGRowAvatarUser] = @YES;
		[people addObject:row];
	}
	NSMutableArray *sections = [NSMutableArray arrayWithObject:TGSection(TGLocalized(@"OVERVIEW"), nil, overview)];
	NSMutableArray *prepaid = [NSMutableArray array];
	for (NSDictionary *giveaway in self.boostStatus[@"prepaidGiveaways"]) {
		NSDictionary *line = TGPrepaidGiveawayRow(giveaway);
		[prepaid addObject:TGSubtitleRow(line[@"title"], line[@"detail"], ^{
			TGPrepaidGiveawayViewController *setup = [[TGPrepaidGiveawayViewController alloc] init];
			setup.chatId = weakSelf.chatId;
			setup.channel = weakSelf.channel;
			setup.giveaway = giveaway;
			setup.onStarted = ^{ [weakSelf showBoostsTab]; };
			[TGPresent openController:setup from:weakSelf];
		})];
	}
	if (prepaid.count)
		[sections addObject:TGSection(TGLocalized(@"PREPAID GIVEAWAYS"),
				TGLocalized(@"Select a giveaway you already paid for to set it up."), prepaid)];
	NSString *boostersInfo = self.channel ? TGLocalized(@"Your channel is currently boosted by these users.")
			: TGLocalized(@"Your group is currently boosted by these members.");
	if (people.count)
		[sections addObject:TGSection(TGLocalizedPlural(@"%d BOOSTER", @"%d BOOSTERS", (NSInteger)people.count),
				boostersInfo, people)];
	else
		[sections addObject:TGSection(TGLocalized(@"BOOSTERS"), nil, @[TGRow(TGKindPlain, self.channel
				? TGLocalized(@"No users currently boost your channel")
				: TGLocalized(@"No users currently boost your group"))])];
	NSString *url = self.boostStatus[@"boostUrl"];
	if (url.length) {
		__weak typeof(self) weakSelf = self;
		[sections addObject:TGSection(TGLocalized(@"LINK FOR BOOSTING"), self.channel
				? TGLocalized(@"Share this link with your subscribers to get more boosts.")
				: TGLocalized(@"Share this link with your members to get more boosts."), @[
			TGTapRow([url stringByReplacingOccurrencesOfString:@"https://" withString:@""], nil, ^{
				[UIPasteboard generalPasteboard].string = url;
				[weakSelf toast:TGLocalized(@"Link copied to clipboard.")];
			}),
		])];
	}
	return sections;
}

- (void)rebuild {
	if (self.boostsShown) {
		self.sections = [self boostSections];
		[self reloadRows];
		return;
	}
	NSMutableArray *overview = [NSMutableArray array];
	NSString *overviewTitle = TGLocalized(@"OVERVIEW");
	NSMutableArray *sections = [NSMutableArray array];
	CGFloat width = self.view.bounds.size.width - TGDoubled(TGMetricPadLarge + TGMetricPad);
	// TOP MEMBERS, TOP ADMINS, TOP INVITERS and RECENT POSTS come after the
	// graphs, each under its heading, as official lists them.
	NSMutableArray *listTitles = [NSMutableArray array];
	NSMutableDictionary *lists = [NSMutableDictionary dictionary];
	for (NSDictionary *row in self.statRows){
		NSString *heading = row[@"section"];
		if (heading.length){
			if (!lists[heading]){
				lists[heading] = [NSMutableArray array];
				[listTitles addObject:heading];
			}
			NSMutableDictionary *item = TGRow(TGKindPlain, row[@"title"]);
			item[TGRowDetail] = row[@"detail"] ?: @"";
			item[TGRowRawTitle] = @YES;
			[lists[heading] addObject:item];
			continue;
		}
		if (!row[@"graph"]){
			NSMutableDictionary *plain = TGRow(TGKindPlain, row[@"title"]);
			plain[TGRowDetail] = row[@"detail"] ?: @"";
			if ([row[@"to"] longLongValue] > 0)
				overviewTitle = [NSString stringWithFormat:@"%@  %@ \u2013 %@", overviewTitle,
						TGAppDate([row[@"from"] doubleValue], NSDateFormatterShortStyle, NSDateFormatterNoStyle),
						TGAppDate([row[@"to"] doubleValue], NSDateFormatterShortStyle, NSDateFormatterNoStyle)];
			[overview addObject:plain];
			continue;
		}
		NSString *title = row[@"title"];
		id known = self.charts[title];
		NSMutableDictionary *cell;
		NSDictionary *chart = [known isKindOfClass:NSString.class] ? TGStatChartParse(known) : nil;
		if (chart){
			cell = TGRow(TGKindChart, @"");
			cell[TGRowImage] = [self pictureForChart:chart width:width];
			cell[TGRowHeight] = @(kChartHeight + TGDoubled(TGMetricPadMedium));
		} else {
			NSString *error = [known isKindOfClass:NSDictionary.class] ? known[@"error"] : nil;
			cell = TGRow(TGKindPlain, known ? (error.length ? error : TGLocalized(@"No data"))
					: TGLocalized(@"Loading..."));
		}
		[sections addObject:TGSection(TGLocalized(title), nil, @[cell])];
	}
	for (NSString *heading in listTitles)
		[sections addObject:TGSection(TGLocalized(heading), nil, lists[heading])];
	[sections insertObject:TGSection(overviewTitle, nil, overview) atIndex:0];
	__weak typeof(self) weakSelf = self;
	[sections insertObject:TGSection(nil, nil, @[TGOpenRow(TGLocalized(@"Boosts"), nil, ^{
		[weakSelf openBoosts];
	})]) atIndex:0];
	self.sections = sections;
	[self reloadRows];
}

@end
