//
// TGCountryPickerViewController.m
//
#import "TGCountryPickerViewController.h"
#import "TGLoginLogic.h"
#import "TGRows.h"
#import "TGRowsDataSource.h"
#import "TGTheme.h"
#import "TGLocalization.h"
#import "TGStyle.h"
#import "TGIcons.h"

@interface TGCountryPickerViewController () <UISearchBarDelegate>
@property (nonatomic, copy) NSArray *countries;
@property (nonatomic, copy) void (^picked)(NSDictionary *country);
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, copy) NSArray *indexTitles;
@property (nonatomic, strong) dispatch_queue_t flagQueue;
@end

static NSString *const kRowFlag = @"flag";

@implementation TGCountryPickerViewController

- (instancetype)initWithCountries:(NSArray *)countries
						   picked:(void (^)(NSDictionary *country))picked {
	self = [super initWithStyle:UITableViewStylePlain];
	if (self){
		_countries = [countries copy];
		_flagQueue = dispatch_queue_create("org.legacy.itg.flags", DISPATCH_QUEUE_SERIAL);
		_picked = [picked copy];
	}
	return self;
}

- (void)applyTheme {
	[super applyTheme];
	self.tableView.backgroundColor = [[TGTheme shared] listBackgroundColour];
	self.tableView.separatorColor = [[TGTheme shared] separatorColour];
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindPicker;
	self.title = TGLocalized(@"Country");
	if ([self respondsToSelector:@selector(setEdgesForExtendedLayout:)])
		self.edgesForExtendedLayout = UIRectEdgeNone;
	[self applyTheme];

	self.searchBar = [[UISearchBar alloc] initWithFrame:
			CGRectMake(0, 0, self.tableView.bounds.size.width, TGMetricSearchBarHeight)];
	self.searchBar.placeholder = TGLocalized(@"Search");
	self.searchBar.delegate = self;
	self.searchBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[[TGTheme shared] styleSearchBar:self.searchBar];
	self.tableView.tableHeaderView = self.searchBar;

	[self rebuildForQuery:@""];
}

- (void)rebuildForQuery:(NSString *)query {
	NSArray *groups = TGCountrySections(self.countries, query);
	NSMutableArray *sections = [NSMutableArray arrayWithCapacity:groups.count];
	NSMutableArray *titles = [NSMutableArray arrayWithCapacity:groups.count];
	__weak typeof(self) weakSelf = self;
	// Holds the flag's place, so the name does not move when it comes.
	UIGraphicsBeginImageContextWithOptions(
			CGSizeMake(TGEmojiGlyphSide(TGMetricRowIconSide), TGEmojiGlyphSide(TGMetricRowIconSide)), NO, 1);
	UIImage *blank = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	for (NSDictionary *group in groups){
		NSMutableArray *rows = [NSMutableArray array];
		for (NSDictionary *country in group[@"countries"]){
			NSMutableDictionary *row = [TGTapRow(TGCountryRowTitle(country),
					country[@"prefix"], ^{ [weakSelf pick:country]; }) mutableCopy];
			if ([country[@"flag"] length]){
				row[kRowFlag] = country[@"flag"];
				row[TGRowAvatarImage] = blank;
			}
			[rows addObject:row];
		}
		NSString *letter = group[@"title"];
		[sections addObject:TGSection(letter.length ? letter : nil, nil, rows)];
		if (letter.length)
			[titles addObject:letter];
	}
	self.indexTitles = titles;
	self.sections = sections;
	[self reloadRows];
}

/// A flag is drawn when its row comes on screen, off the main thread: all of
/// them drawn with the list were 250 pictures before the screen could open.
- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell
		forRowAtIndexPath:(NSIndexPath *)indexPath {
	[super tableView:tableView willDisplayCell:cell forRowAtIndexPath:indexPath];
	NSString *flag = TGRowsDataSourceRow(self.sections, indexPath.section, indexPath.row)[kRowFlag];
	if (!flag)
		return;
	UIImage *ready = [TGIcons drawnEmojiGlyph:flag side:TGMetricRowIconSide];
	if (ready){
		cell.imageView.image = ready;
		return;
	}
	__weak typeof(self) weakSelf = self;
	__weak UITableViewCell *weakCell = cell;
	dispatch_async(self.flagQueue, ^{
		if (!weakCell)
			return;
		UIImage *drawn = [TGIcons emojiGlyph:flag side:TGMetricRowIconSide];
		dispatch_async(dispatch_get_main_queue(), ^{
			TGCountryPickerViewController *me = weakSelf;
			NSIndexPath *now = weakCell ? [me.tableView indexPathForCell:weakCell] : nil;
			if (drawn && now && [TGRowsDataSourceRow(me.sections, now.section, now.row)[kRowFlag] isEqual:flag])
				weakCell.imageView.image = drawn;
		});
	});
}

- (void)pick:(NSDictionary *)country {
	void (^picked)(NSDictionary *) = self.picked;
	[self.searchBar resignFirstResponder];
	[self.navigationController popViewControllerAnimated:YES];
	if (picked)
		picked(country);
}

#pragma mark - index and search

- (NSArray *)sectionIndexTitlesForTableView:(UITableView *)tableView {
	(void)tableView;
	return self.indexTitles.count ? self.indexTitles : nil;
}

- (NSInteger)tableView:(UITableView *)tableView sectionForSectionIndexTitle:(NSString *)title
			   atIndex:(NSInteger)index {
	(void)tableView; (void)title;
	return index;
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
	(void)searchBar;
	[self rebuildForQuery:searchText];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
	[searchBar resignFirstResponder];
}

- (void)dealloc {
	_searchBar.delegate = nil;
}

@end
