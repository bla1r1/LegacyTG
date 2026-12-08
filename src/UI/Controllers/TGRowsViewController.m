//
// TGRowsViewController.m
//
#import "TGRowsViewController.h"
#import "TGRows.h"
#import "TGRowsDataSource.h"
#import "TGLocalization.h"
#import "TGRowCell.h"
#import "TGPeerRowCell.h"
#import "TGChatRowCell.h"
#import "TGMessageResultRowCell.h"
#import "TGPictureRowCell.h"
#import "TGTabStripRowCell.h"
#import "TGGridRowCell.h"
#import "TGFieldRowCell.h"
#import "TGProfileHeaderRowCell.h"
#import "TGChatPreviewRowCell.h"
#import "TGThemeCardsRowCell.h"
#import "TGThemeGridRowCell.h"
#import "TGSnackbar.h"
#import "TGStyle.h"
#import "TGPageHeaderRowCell.h"
#import "TGEmptyView.h"
#import "TGTheme.h"
#import "TGClientNotifications.h"

@interface TGRowsViewController () <TGFieldRowCellDelegate>
@property (nonatomic, strong) NSMutableDictionary *storedFieldText;
@property (nonatomic, weak) TGFieldRowCell *activeFieldCell;
@property (nonatomic, assign) BOOL reloadingFieldRows;
/// The shown empty state is the one tg_updateEmptyState put up; a screen
/// that shows its own (with a picture or a button) keeps it.
@property (nonatomic, weak) UIView *ownEmptyView;
@end

@interface TGFooterTap : UITapGestureRecognizer
@end

@implementation TGFooterTap
@end

@implementation TGRowsViewController

@synthesize sections = _sections;

- (id)init {
	return [self initWithPageKind:TGPageKindSettings];
}

- (instancetype)initWithPageKind:(TGPageKind)kind {
	BOOL grouped = TGPageChromeFor([TGPageTemplate templateWithKind:kind], NO).grouped;
	self = [super initWithStyle:grouped ? UITableViewStyleGrouped
										: UITableViewStylePlain];
	if (self){
		_pageKind = kind;
		_checksSectionIcons = YES;
		_whiteRowsOnPage = !grouped;
	}
	return self;
}

- (BOOL)tg_whiteRowsOnPage {
	return self.whiteRowsOnPage && self.tableView.style == UITableViewStylePlain;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	[[NSNotificationCenter defaultCenter] addObserver:self
			selector:@selector(keyboardWillChange:)
				name:UIKeyboardWillShowNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
			selector:@selector(keyboardWillChange:)
				name:UIKeyboardWillChangeFrameNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
			selector:@selector(keyboardWillHide:)
				name:UIKeyboardWillHideNotification object:nil];
	[self tg_updateCopyButton];
	[self applyTheme];
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)applyTheme {
	[super applyTheme];
	if ([self tg_whiteRowsOnPage]){
		UIColor *pageColour = [[TGTheme shared] groupedBackgroundColour];
		self.view.backgroundColor = pageColour;
		self.tableView.backgroundColor = pageColour;
	}
	[self reloadRows];
}

- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell
		forRowAtIndexPath:(NSIndexPath *)indexPath {
	[super tableView:tableView willDisplayCell:cell forRowAtIndexPath:indexPath];
	if ([self tg_whiteRowsOnPage])
		cell.backgroundColor = [[TGTheme shared] cardBackgroundColour];
	else if (tableView.style == UITableViewStyleGrouped &&
			 ![cell isKindOfClass:TGProfileHeaderRowCell.class]){
		NSInteger total = [tableView numberOfRowsInSection:indexPath.section];
		[[TGTheme shared] styleGroupedCardBackground:cell forRow:indexPath.row totalRows:total];
	}
}

- (void)setSections:(NSArray *)sections {
	_sections = TGRowsApplyingFieldTexts(sections, self.storedFieldText);
	if (self.isViewLoaded)
		[self tg_updateEmptyState];
#ifdef DEBUG
	if (self.checksSectionIcons){
		for (NSDictionary *section in sections){
			if (![section isKindOfClass:NSDictionary.class])
				continue;
			NSArray *rows = section[@"rows"];
			NSAssert(TGRowsSectionIconsConsistent(rows),
					@"a section mixes rows with and without an icon: %@", rows);
		}
	}
#endif
}

- (void)reloadRows {
	if (!self.sections.count && self.listRows)
		[self rebuildListSections];
	TGFieldRowCell *active = self.activeFieldCell;
	NSString *activeKey = active.fieldIdentifier;
	if (activeKey.length)
		self.storedFieldText[activeKey] = [active text] ?: @"";
	self.reloadingFieldRows = YES;
	[self.tableView reloadData];
	self.reloadingFieldRows = NO;
	[self tg_updateEmptyState];
	if (activeKey.length)
		[self focusFieldWithIdentifier:activeKey];
}

#pragma mark - photo upload

- (void)setUploadingPhoto:(NSString *)path {
	_uploadingPhoto = [path copy];
	NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
	[center removeObserver:self name:TGFileUploadProgressNotification object:nil];
	if (path.length)
		[center addObserver:self selector:@selector(photoUploaded:)
					   name:TGFileUploadProgressNotification object:nil];
}

- (void)photoUploaded:(NSNotification *)note {
	if (![note.userInfo[@"name"] isEqualToString:self.uploadingPhoto.lastPathComponent])
		return;
	for (UITableViewCell *cell in self.tableView.visibleCells)
		if ([cell isKindOfClass:TGPhotoRowCell.class])
			[(TGPhotoRowCell *)cell setProgress:[note.userInfo[@"fraction"] floatValue]];
}

#pragma mark - empty state

/// What the empty page says, or nil when it should not show. emptyText
/// keeps its old meaning (said whenever there are no rows); a flat list
/// without one says "None" once its rows have arrived.
- (NSArray *)tg_emptyWords {
	if (self.emptyTitle.length || self.emptySubtitle.length)
		return @[self.emptyTitle ?: @"", self.emptySubtitle ?: @""];
	if (self.emptyText.length)
		return @[@"", self.emptyText];
	if (self.listRows)
		return @[@"", @"None"];
	return nil;
}

- (void)tg_updateEmptyState {
	NSArray *words = [self tg_emptyWords];
	UIView *background = self.tableView.backgroundView;
	BOOL ours = background && background == self.ownEmptyView;
	if (words && !TGRowsSectionsHaveRows(self.sections)){
		if ([background isKindOfClass:TGEmptyView.class])
			return;
		NSString *title = [words[0] length] ? TGLocalized(words[0]) : nil;
		NSString *subtitle = [words[1] length] ? TGLocalized(words[1]) : nil;
		[self showEmptyWithImage:nil title:title subtitle:subtitle];
		self.ownEmptyView = self.tableView.backgroundView;
	} else if (ours){
		[self hideEmpty];
	}
}

- (void)setEmptyTitle:(NSString *)emptyTitle {
	_emptyTitle = [emptyTitle copy];
	[self tg_refreshEmptyWords];
}

- (void)setEmptySubtitle:(NSString *)emptySubtitle {
	_emptySubtitle = [emptySubtitle copy];
	[self tg_refreshEmptyWords];
}

/// New words replace a shown empty state rather than wait for the next one.
- (void)tg_refreshEmptyWords {
	if (!self.isViewLoaded)
		return;
	UIView *background = self.tableView.backgroundView;
	if (background && background == self.ownEmptyView)
		[self hideEmpty];
	[self tg_updateEmptyState];
}

- (void)clearStoredFieldText {
	[self.storedFieldText removeAllObjects];
	self.activeFieldCell = nil;
}

- (void)focusFieldWithIdentifier:(NSString *)identifier {
	if (!identifier.length)
		return;
	NSIndexPath *path = [self indexPathForFieldIdentifier:identifier];
	if (!path)
		return;
	[self.tableView scrollToRowAtIndexPath:path
			atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
	[self.tableView layoutIfNeeded];
	UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:path];
	if ([cell isKindOfClass:TGFieldRowCell.class])
		[(TGFieldRowCell *)cell focus];
}

- (NSIndexPath *)indexPathForFieldIdentifier:(NSString *)identifier {
	for (NSUInteger section = 0; section < self.sections.count; section++){
		NSArray *rows = self.sections[section][@"rows"];
		for (NSUInteger row = 0; row < rows.count; row++){
			if ([TGRowFieldKey(rows[row]) isEqualToString:identifier])
				return [NSIndexPath indexPathForRow:(NSInteger)row
										 inSection:(NSInteger)section];
		}
	}
	return nil;
}

- (void)toast:(NSString *)text {
	UIView *host = self.navigationController.view ?: self.view;
	[TGSnackbar showInView:host text:text seconds:2 onCommit:nil];
}

- (NSMutableDictionary *)storedFieldText {
	if (!_storedFieldText)
		_storedFieldText = [NSMutableDictionary dictionary];
	return _storedFieldText;
}

#pragma mark - pinned bar

- (void)setPinnedTopView:(UIView *)view {
	CGFloat before = CGRectGetHeight(_pinnedTopView.frame);
	[_pinnedTopView removeFromSuperview];
	_pinnedTopView = view;
	UIEdgeInsets inset = self.tableView.contentInset;
	inset.top += CGRectGetHeight(view.frame) - before;
	self.tableView.contentInset = inset;
	self.tableView.scrollIndicatorInsets = inset;
	if (view){
		view.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self.tableView addSubview:view];
	}
	self.tableView.contentOffset = CGPointMake(0, -inset.top);
	[self scrollViewDidScroll:self.tableView];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
	UIView *bar = self.pinnedTopView;
	if (!bar || scrollView != self.tableView)
		return;
	CGFloat height = CGRectGetHeight(bar.frame);
	bar.frame = CGRectMake(0, scrollView.contentOffset.y + scrollView.contentInset.top - height,
			CGRectGetWidth(scrollView.bounds), height);
	[scrollView bringSubviewToFront:bar];
}

- (void)scrollToSection:(NSInteger)section {
	UITableView *table = self.tableView;
	if (section < 0 || section >= table.numberOfSections)
		return;
	CGFloat top = table.contentInset.top;
	CGFloat y = [table rectForSection:section].origin.y - top;
	CGFloat bottom = table.contentSize.height + table.contentInset.bottom - CGRectGetHeight(table.bounds);
	[table setContentOffset:CGPointMake(0, MAX(-top, MIN(y, bottom))) animated:NO];
}

- (NSInteger)topVisibleSection {
	UITableView *table = self.tableView;
	CGFloat y = table.contentOffset.y + table.contentInset.top + 1;
	for (NSInteger section = table.numberOfSections - 1; section >= 0; section--)
		if ([table rectForSection:section].origin.y <= y)
			return section;
	return 0;
}

#pragma mark - keyboard

- (void)keyboardWillChange:(NSNotification *)note {
	NSDictionary *info = note.userInfo;
	CGRect frame = [info[UIKeyboardFrameEndUserInfoKey] CGRectValue];
	frame = [self.view convertRect:frame fromView:nil];
	CGFloat overlap = CGRectGetMaxY(self.view.bounds) - CGRectGetMinY(frame);
	if (overlap < 0)
		overlap = 0;
	UIEdgeInsets inset = self.tableView.contentInset;
	inset.bottom = overlap;
	self.tableView.contentInset = inset;
	self.tableView.scrollIndicatorInsets = inset;
	if (self.activeFieldCell){
		NSIndexPath *path = [self.tableView indexPathForCell:self.activeFieldCell];
		if (path)
			[self.tableView scrollToRowAtIndexPath:path
					atScrollPosition:UITableViewScrollPositionMiddle animated:YES];
	}
}

- (void)keyboardWillHide:(NSNotification *)note {
	(void)note;
	UIEdgeInsets inset = self.tableView.contentInset;
	inset.bottom = 0;
	self.tableView.contentInset = inset;
	self.tableView.scrollIndicatorInsets = inset;
}

#pragma mark - field text

- (void)fieldRowCell:(TGFieldRowCell *)cell didChangeText:(NSString *)text {
	NSString *key = cell.fieldIdentifier;
	if (key.length)
		self.storedFieldText[key] = text ?: @"";
}

- (void)fieldRowCellDidBeginEditing:(TGFieldRowCell *)cell {
	self.activeFieldCell = cell;
}

- (void)fieldRowCellDidEndEditing:(TGFieldRowCell *)cell {
	if (self.activeFieldCell == cell)
		self.activeFieldCell = nil;
	if (self.reloadingFieldRows)
		return;
	NSString *key = cell.fieldIdentifier;
	if (key.length)
		[self.storedFieldText removeObjectForKey:key];
}

#pragma mark - table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
	(void)tableView;
	return (NSInteger)self.sections.count;
}

- (NSInteger)tableView:(UITableView *)tableView
 numberOfRowsInSection:(NSInteger)section {
	(void)tableView;
	return (NSInteger)[self.sections[(NSUInteger)section][@"rows"] count];
}

- (NSString *)tableView:(UITableView *)tableView
titleForHeaderInSection:(NSInteger)section {
	(void)tableView;
	return TGLocalizedOrNil(self.sections[(NSUInteger)section][@"header"]);
}

- (NSString *)tableView:(UITableView *)tableView
titleForFooterInSection:(NSInteger)section {
	(void)tableView;
	return TGLocalizedOrNil(self.sections[(NSUInteger)section][@"footer"]);
}

- (void)tableView:(UITableView *)tableView willDisplayFooterView:(UIView *)view
	   forSection:(NSInteger)section {
	[super tableView:tableView willDisplayFooterView:view forSection:section];
	NSDictionary *data = section < (NSInteger)self.sections.count
			? self.sections[(NSUInteger)section] : nil;
	// Footer views are reused: the tap belongs to the view, what it runs to the
	// section the view shows now.
	BOOL wired = NO;
	for (UIGestureRecognizer *tap in view.gestureRecognizers)
		wired = wired || [tap isKindOfClass:TGFooterTap.class];
	if (data[@"footerTap"] && !wired)
		[view addGestureRecognizer:[[TGFooterTap alloc] initWithTarget:self
				action:@selector(footerTapped:)]];
	view.tag = section;
	if (!data[@"footerLink"] || ![view respondsToSelector:@selector(textLabel)])
		return;
	UILabel *label = [(id)view textLabel];
	NSString *text = data[@"footer"];
	NSMutableAttributedString *line = [[NSMutableAttributedString alloc] initWithString:text
			attributes:@{NSForegroundColorAttributeName : label.textColor, NSFontAttributeName : label.font}];
	[line addAttribute:NSForegroundColorAttributeName value:[[TGTheme shared] accentColour]
				 range:[text rangeOfString:data[@"footerLink"]]];
	label.attributedText = line;
}

- (void)footerTapped:(UITapGestureRecognizer *)tap {
	NSInteger section = tap.view.tag;
	void (^action)(void) = section < (NSInteger)self.sections.count
			? self.sections[(NSUInteger)section][@"footerTap"] : nil;
	if (action)
		action();
}

- (CGFloat)tableView:(UITableView *)tableView
heightForRowAtIndexPath:(NSIndexPath *)indexPath {
	NSDictionary *row = self.sections[(NSUInteger)indexPath.section]
			[@"rows"][(NSUInteger)indexPath.row];
	NSString *kind = row[TGRowKind];
	if ([kind isEqualToString:TGKindPeerRow])
		return [TGPeerRowCell heightForRow:row inTableView:tableView];
	if ([kind isEqualToString:TGKindChatRow])
		return TGMetricChatRow;
	if ([kind isEqualToString:TGKindMessageResult])
		return [TGMessageResultRowCell heightForRow:row inTableView:tableView];
	if ([kind isEqualToString:TGKindProfileHeader] ||
			[kind isEqualToString:TGKindProfile])
		return [TGProfileHeaderRowCell heightForRow:row inTableView:tableView];
	if ([kind isEqualToString:TGKindPageHeader])
		return [TGPageHeaderRowCell heightForRow:row inTableView:tableView];
	if ([kind isEqualToString:TGKindChatPreview] ||
			[kind isEqualToString:TGKindPreview])
		return [TGChatPreviewRowCell heightForRow:row inTableView:tableView];
	if ([kind isEqualToString:TGKindThemeCards])
		return [TGThemeCardsRowCell heightForRow:row inTableView:tableView];
	if ([kind isEqualToString:TGKindThemeGrid])
		return [TGThemeGridRowCell heightForRow:row inTableView:tableView];
	if ([kind isEqualToString:TGKindField] ||
			[kind isEqualToString:TGKindMultilineField])
		return [TGFieldRowCell heightForRow:row inTableView:tableView];
	if ([kind isEqualToString:TGKindNote])
		return [TGNoteRowCell heightForRow:row inTableView:tableView];
	if ([kind isEqualToString:TGKindPhoto])
		return [TGPhotoRowCell heightForRow:row inTableView:tableView];
	if ([kind isEqualToString:TGKindImageCheck])
		return [TGImageCheckRowCell heightForRow:row inTableView:tableView];
	if ([kind isEqualToString:TGKindPicture])
		return [TGPictureRowCell heightForRow:row inTableView:tableView];
	if ([kind isEqualToString:TGKindTabStrip])
		return [TGTabStripRowCell heightForRow:row inTableView:tableView];
	return [TGRowCell heightForRow:row inTableView:tableView];
}

- (UITableViewCell *)tableView:(UITableView *)tableView
		 cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	NSArray *rows = self.sections[(NSUInteger)indexPath.section][@"rows"];
	NSDictionary *row = rows[(NSUInteger)indexPath.row];
	NSString *kind = row[TGRowKind];
	if ([kind isEqualToString:TGKindPeerRow])
		return [TGPeerRowCell cellForTableView:tableView row:row];
	if ([kind isEqualToString:TGKindChatRow])
		return [TGChatRowCell cellForTableView:tableView row:row];
	if ([kind isEqualToString:TGKindMessageResult])
		return [TGMessageResultRowCell cellForTableView:tableView row:row];
	if ([kind isEqualToString:TGKindProfileHeader] ||
			[kind isEqualToString:TGKindProfile])
		return [TGProfileHeaderRowCell cellForTableView:tableView row:row];
	if ([kind isEqualToString:TGKindPageHeader])
		return [TGPageHeaderRowCell cellForTableView:tableView row:row];
	if ([kind isEqualToString:TGKindChatPreview] ||
			[kind isEqualToString:TGKindPreview])
		return [TGChatPreviewRowCell cellForTableView:tableView row:row];
	if ([kind isEqualToString:TGKindThemeCards])
		return [TGThemeCardsRowCell cellForTableView:tableView row:row];
	if ([kind isEqualToString:TGKindThemeGrid])
		return [TGThemeGridRowCell cellForTableView:tableView row:row];
	if ([kind isEqualToString:TGKindField] ||
			[kind isEqualToString:TGKindMultilineField]){
		TGFieldRowCell *cell = [TGFieldRowCell cellForTableView:tableView row:row
				rowIndex:indexPath.row totalRows:rows.count];
		cell.fieldDelegate = self;
		return cell;
	}
	if ([kind isEqualToString:TGKindNote])
		return [TGNoteRowCell cellForTableView:tableView row:row];
	if ([kind isEqualToString:TGKindPhoto])
		return [TGPhotoRowCell cellForTableView:tableView row:row];
	if ([kind isEqualToString:TGKindImageCheck])
		return [TGImageCheckRowCell cellForTableView:tableView row:row];
	if ([kind isEqualToString:TGKindPicture])
		return [TGPictureRowCell cellForTableView:tableView row:row];
	if ([kind isEqualToString:TGKindTabStrip])
		return [TGTabStripRowCell cellForTableView:tableView row:row];
	if ([kind isEqualToString:TGKindChart])
		return TGChartRowCellFor(tableView, row);
	if ([kind isEqualToString:TGKindHost])
		return TGHostRowCellFor(tableView, row);
	return [TGRowCell cellForTableView:tableView row:row
							 rowIndex:indexPath.row totalRows:rows.count];
}

- (void)tableView:(UITableView *)tableView
didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	NSDictionary *row = self.sections[(NSUInteger)indexPath.section]
			[@"rows"][(NSUInteger)indexPath.row];
	NSString *kind = row[TGRowKind];
	if ([kind isEqualToString:TGKindField] ||
			[kind isEqualToString:TGKindMultilineField]){
		UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
		if ([cell isKindOfClass:TGFieldRowCell.class])
			[(TGFieldRowCell *)cell focus];
		return;
	}
	void (^tap)(void) = row[TGRowTap];
	if (!tap)
		return;
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	tap();
}

- (NSDictionary *)swipeRowAtIndexPath:(NSIndexPath *)indexPath {
	if (indexPath.section >= (NSInteger)self.sections.count)
		return nil;
	NSArray *rows = self.sections[(NSUInteger)indexPath.section][@"rows"];
	NSDictionary *row = indexPath.row < (NSInteger)rows.count ? rows[(NSUInteger)indexPath.row] : nil;
	return row[TGRowSwipe] ? row : nil;
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
	// UIKit draws no drag handle on a row it may not edit.
	return [self swipeRowAtIndexPath:indexPath] != nil ||
			[self tableView:tableView canMoveRowAtIndexPath:indexPath];
}

- (NSString *)tableView:(UITableView *)tableView
		titleForDeleteConfirmationButtonForRowAtIndexPath:(NSIndexPath *)indexPath {
	NSString *title = [self swipeRowAtIndexPath:indexPath][TGRowSwipeTitle];
	return title.length ? TGLocalized(title) : TGLocalized(@"Delete");
}

- (void)tableView:(UITableView *)tableView
		commitEditingStyle:(UITableViewCellEditingStyle)editingStyle
		 forRowAtIndexPath:(NSIndexPath *)indexPath {
	void (^swipe)(void) = [self swipeRowAtIndexPath:indexPath][TGRowSwipe];
	[tableView setEditing:NO animated:YES];
	if (editingStyle == UITableViewCellEditingStyleDelete && swipe)
		swipe();
}

- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView
		   editingStyleForRowAtIndexPath:(NSIndexPath *)indexPath {
	// A row that only moves has no red circle and no swipe.
	return [self tableView:tableView canMoveRowAtIndexPath:indexPath]
			? UITableViewCellEditingStyleNone : UITableViewCellEditingStyleDelete;
}

- (BOOL)tableView:(UITableView *)tableView
		shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)indexPath {
	return NO;
}

/// The rows of one section are one list; a drag past its end stays in it.
- (NSIndexPath *)tableView:(UITableView *)tableView
		targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)from
							 toProposedIndexPath:(NSIndexPath *)to {
	return to.section == from.section && [self tableView:tableView canMoveRowAtIndexPath:to] ? to : from;
}

- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)indexPath {
	NSDictionary *row = self.sections[(NSUInteger)indexPath.section]
			[@"rows"][(NSUInteger)indexPath.row];
	return [row[TGRowCanMove] boolValue];
}

- (void)tableView:(UITableView *)tableView moveRowAtIndexPath:(NSIndexPath *)from
	  toIndexPath:(NSIndexPath *)to {
	NSDictionary *row = self.sections[(NSUInteger)from.section]
			[@"rows"][(NSUInteger)from.row];
	void (^move)(NSInteger, NSInteger) = row[TGRowMove];
	if (move)
		move(from.row, to.row);
}

#pragma mark - flat list compatibility

- (void)setListRows:(NSArray *)rows {
	_listRows = [rows copy] ?: @[];
	[self rebuildListSections];
	if (self.isViewLoaded)
		[self reloadRows];
}

- (void)setEmptyText:(NSString *)emptyText {
	_emptyText = [emptyText copy];
	[self tg_refreshEmptyWords];
}

- (void)setListFooter:(NSString *)listFooter {
	_listFooter = [listFooter copy];
	[self rebuildListSections];
	if (self.isViewLoaded)
		[self reloadRows];
}

- (void)setOffersCopy:(BOOL)offersCopy {
	_offersCopy = offersCopy;
	if (self.isViewLoaded)
		[self tg_updateCopyButton];
}

- (void)tg_updateCopyButton {
	if (!self.offersCopy)
		return;
	if (self.navigationItem.rightBarButtonItem)
		return;
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
			initWithTitle:TGLocalized(@"Copy") style:UIBarButtonItemStylePlain
				   target:self action:@selector(copyAllRows)];
}

- (void)copyAllRows {
	NSMutableArray *lines = [NSMutableArray array];
	if (self.listFooter.length)
		[lines addObject:TGLocalized(self.listFooter)];
	for (NSDictionary *row in self.listRows){
		NSString *title = row[TGRowTitle] ?: @"";
		NSString *detail = row[TGRowDetail] ?: @"";
		[lines addObject:detail.length
				? [NSString stringWithFormat:@"%@: %@", title, detail]
				: title];
	}
	[UIPasteboard generalPasteboard].string =
			[lines componentsJoinedByString:@"\n"];
	[self toast:TGLocalized(@"Copied to clipboard.")];
}

/// The flat entry list becomes one section; an empty list has none, and
/// the empty state says emptyText in the middle of the page (R8).
- (void)rebuildListSections {
	self.sections = TGRowsListSections(self.listRows, self.listFooter);
}

@end

#pragma mark - grid rows

@implementation TGGridRowsViewController

- (CGFloat)tableView:(UITableView *)tableView
heightForRowAtIndexPath:(NSIndexPath *)indexPath {
	NSDictionary *row = self.sections[(NSUInteger)indexPath.section]
			[@"rows"][(NSUInteger)indexPath.row];
	if ([row[TGRowKind] isEqualToString:TGKindGrid])
		return [TGGridRowCell heightForRow:row inTableView:tableView];
	return [super tableView:tableView heightForRowAtIndexPath:indexPath];
}

- (UITableViewCell *)tableView:(UITableView *)tableView
		 cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	NSDictionary *row = self.sections[(NSUInteger)indexPath.section]
			[@"rows"][(NSUInteger)indexPath.row];
	if ([row[TGRowKind] isEqualToString:TGKindGrid])
		return [TGGridRowCell cellForTableView:tableView row:row];
	return [super tableView:tableView cellForRowAtIndexPath:indexPath];
}

@end
