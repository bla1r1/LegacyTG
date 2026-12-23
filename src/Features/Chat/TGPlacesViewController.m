#import "TGPlacesViewController.h"
#import "TGRows.h"
#import "TGLocalization.h"
#import "TGOneShotLocation.h"
#import "TGSendStore.h"

@interface TGPlacesViewController ()
@property (nonatomic, strong) CLLocation *here;
@property (nonatomic, strong) NSArray *venues;
@property (nonatomic, copy) NSString *query;
@property (nonatomic, copy) NSString *problem;
@end

@implementation TGPlacesViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindPicker;
	self.title = TGLocalized(@"Location");
	[self rebuildSections];
	__weak typeof(self) weakSelf = self;
	[TGOneShotLocation locate:^(CLLocation *location, NSString *error){
		TGPlacesViewController *me = weakSelf;
		me.here = location;
		me.problem = location ? nil : TGLocalized(@"Failed to locate");
		if (location)
			[me search];
		[me rebuildSections];
	}];
}

- (void)search {
	if (!self.here)
		return;
	NSString *asked = self.query ?: @"";
	__weak typeof(self) weakSelf = self;
	[[TGSendStore shared] placesNearLatitude:self.here.coordinate.latitude longitude:self.here.coordinate.longitude
			query:asked inChat:self.chatId completion:^(NSArray *venues){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGPlacesViewController *me = weakSelf;
			if (![asked isEqualToString:me.query ?: @""])
				return;
			me.venues = venues ?: @[];
			me.problem = venues ? nil : TGLocalized(@"An error occurred. Please try again.");
			[me rebuildSections];
		});
	}];
}

- (void)rebuildSections {
	__weak typeof(self) weakSelf = self;
	NSMutableArray *rows = [NSMutableArray array];
	if (self.problem || !self.venues)
		[rows addObject:TGRow(TGKindPlain, self.problem ?: (self.here ? TGLocalized(@"Loading...") : TGLocalized(@"Locating...")))];
	else if (!self.venues.count)
		[rows addObject:TGRow(TGKindPlain, TGLocalized(@"No Results"))];
	for (NSDictionary *venue in self.venues){
		NSMutableDictionary *row = [TGSubtitleRow(venue[@"title"], venue[@"address"], ^{
			TGPlacesViewController *me = weakSelf;
			[[TGSendStore shared] sendVenue:venue toChat:me.chatId thread:me.threadId];
			[me.navigationController popViewControllerAnimated:YES];
		}) mutableCopy];
		row[TGRowRawTitle] = @YES;
		row[TGRowRawDetail] = @YES;
		[rows addObject:row];
	}
	self.sections = @[
		TGSection(nil, nil, @[TGFieldRow(TGLocalized(@"Search places nearby"), self.query, ^(NSString *text){
			TGPlacesViewController *me = weakSelf;
			me.query = text;
			// One question to the bot per pause in typing.
			[NSObject cancelPreviousPerformRequestsWithTarget:me selector:@selector(search) object:nil];
			[me performSelector:@selector(search) withObject:nil afterDelay:0.5];
		})]),
		TGSection(TGLocalized(@"Or choose a place"), nil, rows),
	];
}

@end
