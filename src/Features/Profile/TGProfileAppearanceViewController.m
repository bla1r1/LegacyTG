//
// TGProfileAppearanceViewController.m — the account's name colour and profile
// colour, drawn from the updateAccentColors palette as a grid of swatches
// rather than a word list. Two tabs, one live preview of the signed-in user,
// and an Apply step so a colour is never written before the user confirms it.
//
#import "TGProfileAppearanceViewController.h"
#import "TGProfileStore.h"
#import "TGTheme.h"
#import "TGStyle.h"
#import "TGIcons.h"
#import "TGAlertSheet.h"
#import "TGLocalization.h"
#import "TGRows.h"
#import "TGRowCell.h"
#import "TGRowGeometry.h"
#import "TGBarItem.h"
#import "TGSegmentedControl.h"
#import "TGLabel.h"
#import "TGCustomEmojiStore.h"
#import "TGPeerStore.h"
#import "TGPresent.h"
#import "TGProfileHeaderView.h"
#import "TGEmojiStatusViewController.h"
#import <QuartzCore/QuartzCore.h>

/// Telegram's swatch is 44 pt on a phone, per the parity spec; the gap and
/// gutter come from the spacing scale.
static const CGFloat kSwatchSide = 44.0f;
static const CGFloat kSwatchGap = TGMetricPadSmall;
static const CGFloat kSwatchInset = TGMetricPadMedium;
static const NSInteger kSwatchColumns = 5;

/// The width a row's content has. Before iOS 7 a grouped table insets its
/// cells, so laying five swatches out across the table's own width pushed the
/// fifth through the group's right border.
static CGFloat TGAppearanceContentWidth(UITableView *tableView) {
	return TGRowContentWidth(tableView.bounds.size.width,
			tableView.style == UITableViewStyleGrouped,
			NSFoundationVersionNumber <= NSFoundationVersionNumber_iOS_6_1);
}
static const CGFloat kSwatchRow = kSwatchSide + TGMetricPadMedium;

static const NSInteger kTabProfile = 0;
static const NSInteger kTabName = 1;

/// One swatch as official draws it: a disc split on the diagonal between the
/// palette's first two colours (one colour fills it whole). The chosen one
/// shrinks inside a ring of its own colour instead of carrying a tick.
/// ponytail: a third palette colour is not drawn; official adds it as a
/// narrow band, add it if a three-colour palette looks wrong.
static UIImage *TGAppearanceSwatch(NSArray *colours, BOOL selected) {
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(kSwatchSide, kSwatchSide), NO, 0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	CGRect rect = CGRectMake(0, 0, kSwatchSide, kSwatchSide);
	UIColor *first = colours.firstObject ?: [[TGTheme shared] fileTileColour];
	CGRect disc = selected ? CGRectInset(rect, TGMetricPadSmall + TGMetricBorderThick,
			TGMetricPadSmall + TGMetricBorderThick) : rect;
	if (selected){
		UIBezierPath *ring = [UIBezierPath bezierPathWithOvalInRect:
				CGRectInset(rect, TGMetricBorderWidth, TGMetricBorderWidth)];
		ring.lineWidth = TGMetricBorderThick;
		[first setStroke];
		[ring stroke];
	}
	CGContextSaveGState(ctx);
	[[UIBezierPath bezierPathWithOvalInRect:disc] addClip];
	[first setFill];
	UIRectFill(disc);
	if (colours.count > 1){
		UIBezierPath *half = [UIBezierPath bezierPath];
		[half moveToPoint:CGPointMake(CGRectGetMaxX(disc), CGRectGetMinY(disc))];
		[half addLineToPoint:CGPointMake(CGRectGetMaxX(disc), CGRectGetMaxY(disc))];
		[half addLineToPoint:CGPointMake(CGRectGetMinX(disc), CGRectGetMaxY(disc))];
		[half closePath];
		[(UIColor *)colours[1] setFill];
		[half fill];
	}
	CGContextRestoreGState(ctx);
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

#pragma mark - the swatch grid

/// The swatch strip and the live preview are drawn into the shared cell's
/// content view. The screen owns the buttons, the cell family stays the one
/// renderer; tags below its own range keep reuse from doubling the strip.
static const NSInteger kSwatchButtonTag = 8100;

@interface TGAppearanceSwatchButton : UIButton
@property (nonatomic, copy) void (^onTap)(void);
@end

@implementation TGAppearanceSwatchButton
- (void)tapped {
	void (^tap)(void) = self.onTap;
	if (tap)
		tap();
}
@end

#pragma mark - the screen

@interface TGProfileAppearanceViewController ()
@property (nonatomic, assign) NSInteger tab;
@property (nonatomic, assign) NSInteger pendingAccentId;
@property (nonatomic, assign) NSInteger pendingProfileId;
@property (nonatomic, assign) int64_t backgroundEmojiId;
@property (nonatomic, assign) int64_t profileBackgroundEmojiId;
@property (nonatomic, assign) BOOL accentChanged;
@property (nonatomic, assign) BOOL profileChanged;
@property (nonatomic, assign) BOOL loaded;
@property (nonatomic, strong) NSArray *accentIds;
@property (nonatomic, strong) NSArray *profileIds;
@property (nonatomic, strong) NSCache *swatchCache;
@end

@implementation TGProfileAppearanceViewController

- (id)init {
	self = [super initWithStyle:UITableViewStyleGrouped];
	if (self)
		_pendingProfileId = -1;   // none until getMe answers, not the first swatch
	return self;
}

- (instancetype)initWithProfileTab:(BOOL)profileTab {
	self = [self init];
	if (self)
		_tab = profileTab ? kTabProfile : kTabName;
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindForm;
	self.title = TGLocalized(@"Your Color");
	self.swatchCache = [[NSCache alloc] init];

	self.navigationItem.rightBarButtonItem = [TGBarItem itemWithTitle:@"Apply" primary:YES
			target:self action:@selector(applyTapped)];

	UISegmentedControl *tabs = TGContentSegments(@[TGLocalized(@"Profile"), TGLocalized(@"Name")]);
	tabs.selectedSegmentIndex = self.tab;
	[tabs addTarget:self action:@selector(tabChanged:)
   forControlEvents:UIControlEventValueChanged];
	UIView *header = [[UIView alloc] initWithFrame:
			CGRectMake(0, 0, self.tableView.bounds.size.width,
					   TGMetricSegmentedHeight + TGDoubled(TGMetricPadMedium))];
	header.backgroundColor = [UIColor clearColor];
	tabs.frame = CGRectMake(TGMetricGutter, TGMetricPadMedium,
			header.bounds.size.width - TGDoubled(TGMetricGutter),
			TGMetricSegmentedHeight);
	[header addSubview:tabs];
	self.tableView.tableHeaderView = header;

	[self loadColours];
	[self rebuildSections];

	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(loadColours)
			name:TGAccentColorsChangedNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applyTheme)
			name:TGThemeChangedNotification object:nil];
	// The pattern and the icon row draw custom emoji that arrive later.
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(emojiLoaded:)
			name:TGCustomEmojiLoadedNotification object:nil];
}

/// Every screen's emoji arrive here; a rebuild for each one reloaded the
/// table under the finger and the tap on the icon row was lost.
- (void)emojiLoaded:(NSNotification *)note {
	NSSet *ids = note.userInfo[@"ids"] ?: (note.userInfo[@"id"] ? [NSSet setWithObject:note.userInfo[@"id"]] : nil);
	if (ids && ![ids containsObject:@(self.backgroundEmojiId)]
			&& ![ids containsObject:@(self.profileBackgroundEmojiId)])
		return;
	[self rebuildSections];
}

- (void)applyTheme {
	[super applyTheme];
	[[TGTheme shared] styleNavigationBar:self.navigationController.navigationBar];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[[TGTheme shared] styleNavigationBar:self.navigationController.navigationBar];
}

- (void)tabChanged:(UISegmentedControl *)tabs {
	self.tab = tabs.selectedSegmentIndex;
	[self rebuildSections];
}

/// The ids come from updateAccentColors (cached on the client), the two chosen
/// ids and the two background-emoji ids from getMe. The emoji ids are what a
/// colour write has to hand back so picking a colour never erases the pattern.
- (void)loadColours {
	// Swatches drawn before the palette arrived were plain black.
	[self.swatchCache removeAllObjects];
	self.accentIds = [[TGProfileStore shared] availableAccentColorIds];
	self.profileIds = [[TGProfileStore shared] availableProfileAccentColorIds];

	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] myAccentColoursWithCompletion:
			^(NSInteger accent, NSInteger profile, int64_t emoji, int64_t profileEmoji){
		TGProfileAppearanceViewController *me = weakSelf;
		if (!me || me.loaded)
			return;
		me.loaded = YES;
		me.pendingAccentId = accent;
		me.pendingProfileId = profile;
		me.backgroundEmojiId = emoji;
		me.profileBackgroundEmojiId = profileEmoji;
		[me rebuildSections];
	}];
}

/// The one place the page's rows are built. A tab switch, a palette update and
/// a chosen swatch all replace the list here and reload once.
- (void)rebuildSections {
	NSDictionary *preview = self.tab == kTabProfile ? [self profilePreviewRow] : [self namePreviewRow];
	NSArray *ids = self.activeIds;
	NSInteger count = (NSInteger)ids.count;
	NSInteger rowCount = (count + kSwatchColumns - 1) / kSwatchColumns;
	NSMutableArray *swatchRows = [NSMutableArray array];
	for (NSInteger row = 0; row < rowCount; row++){
		NSInteger start = row * kSwatchColumns;
		NSInteger end = MIN(start + kSwatchColumns, count);
		NSMutableArray *images = [NSMutableArray array];
		NSInteger active = [self activeId];
		for (NSInteger i = start; i < end; i++){
			NSInteger colourId = [ids[(NSUInteger)i] integerValue];
			[images addObject:[self swatchImageForId:colourId
					selected:(colourId == active)]];
		}
		NSMutableDictionary *row = [TGRow(TGKindSwatchStrip, @"") mutableCopy];
		row[TGRowSwatches] = images;
		NSArray *colourIds = [ids subarrayWithRange:
				NSMakeRange((NSUInteger)start, (NSUInteger)(end - start))];
		__weak typeof(self) weakSelf = self;
		row[TGRowSwatchTap] = ^(NSInteger index){
			if (index < 0 || index >= (NSInteger)colourIds.count)
				return;
			[weakSelf chooseColourId:[colourIds[(NSUInteger)index] integerValue]];
		};
		[swatchRows addObject:row];
	}

	NSMutableArray *sections = [NSMutableArray array];
	[sections addObject:TGSection(nil, nil, @[preview])];
	// D21: "Profile" and "Name" are the tab titles, not section headers.
	// Official puts the colours under the preview with its sentence as the
	// footer (ProfileColorSetup, NameColor).
	[sections addObject:TGSection(nil, self.tab == kTabProfile
			? @"Choose a color for your profile"
			: @"Your name and replies to your messages will be shown in the selected color.",
			swatchRows)];
	// Official's icon row under the colours: the pattern on the profile cover,
	// or the one behind replies; it opens the same icon grid for both.
	__weak typeof(self) weakSelf = self;
	BOOL profile = self.tab == kTabProfile;
	int64_t icon = profile ? self.profileBackgroundEmojiId : self.backgroundEmojiId;
	NSMutableDictionary *icons = [TGOpenRow(icon ? TGLocalized(@"Replace Icons")
			: TGLocalized(profile ? @"Add Icons to Profile" : @"Add Icons to Replies"), nil, ^{
		[weakSelf pickIconsForProfile:profile];
	}) mutableCopy];
	UIImage *iconImage = icon ? [[TGCustomEmojiStore shared] imageForId:icon side:TGMetricRowIconSide] : nil;
	if (iconImage)
		icons[TGRowTrailingImage] = iconImage;
	NSMutableArray *iconRows = [NSMutableArray arrayWithObject:icons];
	if (profile && (self.pendingProfileId >= 0 || self.profileBackgroundEmojiId))
		[iconRows addObject:TGCentredDestructiveRow(TGLocalized(@"Reset Profile Color"), ^{
			weakSelf.pendingProfileId = -1;
			weakSelf.profileBackgroundEmojiId = 0;
			weakSelf.profileChanged = YES;
			[weakSelf rebuildSections];
		})];
	[sections addObject:TGSection(nil, nil, iconRows)];
	self.sections = sections;
	[self reloadRows];
}

/// The profile header the colour lands on: the same view the profile draws,
/// with the cover, the pattern and our own picture, so what is chosen here is
/// what the profile shows.
- (NSDictionary *)profilePreviewRow {
	NSDictionary *me = [TGProfileStore shared].me;
	NSString *name = [self myName];
	NSMutableDictionary *record = [NSMutableDictionary dictionary];
	if (self.pendingProfileId >= 0)
		record[@"profile_accent_color_id"] = @(self.pendingProfileId);
	record[@"profile_background_custom_emoji_id"] = @(self.profileBackgroundEmojiId);
	NSDictionary *cover = [[TGProfileStore shared] profileCoverForRecord:record
			dark:[[TGTheme shared] isDark]];
	NSMutableDictionary *model = [@{
		TGProfileHeaderName : name,
		TGProfileHeaderInitials : [TGIcons initialsForTitle:name],
		TGProfileHeaderColourId : me[@"id"] ?: @0,
		TGProfileHeaderStatus : TGLocalized(@"online"),
		TGProfileHeaderActions : @[],
	} mutableCopy];
	for (NSString *key in @[@"topColour", @"bottomColour", @"symbolColour"]){
		NSString *modelKey = [key isEqualToString:@"topColour"] ? TGProfileHeaderCoverTopColour
				: [key isEqualToString:@"bottomColour"] ? TGProfileHeaderCoverBottomColour
				: TGProfileHeaderCoverSymbolColour;
		if (cover[key])
			model[modelKey] = cover[key];
	}
	UIImage *pattern = self.profileBackgroundEmojiId ? [[TGCustomEmojiStore shared]
			imageForId:self.profileBackgroundEmojiId side:TGMetricEmojiCell] : nil;
	if (pattern)
		model[TGProfileHeaderCoverEmoji] = pattern;
	UIImage *avatar = [[TGPeerStore shared] cachedAvatarForPeer:[me[@"id"] longLongValue]
			side:TGMetricProfileAvatar];
	if (avatar)
		model[TGProfileHeaderAvatar] = avatar;
	CGFloat width = TGAppearanceContentWidth(self.tableView);
	CGFloat height = [TGProfileHeaderView heightForWidth:width model:model];
	TGProfileHeaderView *header = [[TGProfileHeaderView alloc]
			initWithFrame:CGRectMake(0, 0, width, height)];
	[header configureWithModel:model];
	header.statusColour = [[TGTheme shared] accentColour];
	header.userInteractionEnabled = NO;
	header.clipsToBounds = YES;   // the cover reaches up for overscroll; here it sat under the tabs
	NSMutableDictionary *row = TGRow(TGKindHost, @"");
	row[TGRowView] = header;
	row[TGRowHeight] = @(height);
	return row;
}

/// A message of ours as a chat shows it: the name in the colour, and a reply
/// to it quoting under a bar of the same colour, as official's preview has.
- (NSDictionary *)namePreviewRow {
	NSString *name = [self myName];
	UIColor *colour = [[TGProfileStore shared] accentColourForId:self.pendingAccentId profile:NO]
			?: [[TGTheme shared] accentColour];
	TGTheme *theme = [TGTheme shared];
	CGFloat width = TGAppearanceContentWidth(self.tableView);
	CGFloat inner = width - TGDoubled(TGMetricGutter);
	UIView *card = [[UIView alloc] initWithFrame:CGRectZero];
	card.backgroundColor = [UIColor clearColor];
	card.userInteractionEnabled = NO;
	CGFloat y = TGMetricPadMedium;

	UILabel *title = TGLabelWith(TGLabelRowStrong, CGRectMake(TGMetricGutter, y, inner, TGMetricLineBody), name);
	title.textColor = colour;
	[card addSubview:title];
	y += TGMetricLineBody + TGMetricPadSmall;

	CGFloat quoteHeight = TGDoubled(TGMetricLineCaption) + TGMetricPad;
	UIView *quote = [[UIView alloc] initWithFrame:CGRectMake(TGMetricGutter, y, inner, quoteHeight)];
	quote.backgroundColor = [colour colorWithAlphaComponent:TGAlphaTagFill];
	quote.layer.cornerRadius = TGMetricCornerSmall;
	quote.clipsToBounds = YES;
	UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, TGMetricBorderThick, quoteHeight)];
	bar.backgroundColor = colour;
	[quote addSubview:bar];
	UILabel *quoteName = TGLabelWith(TGLabelCaptionStrong, CGRectMake(TGMetricPad, TGMetricPadSmall,
			inner - TGDoubled(TGMetricPad), TGMetricLineCaption), name);
	quoteName.textColor = colour;
	[quote addSubview:quoteName];
	UILabel *quoteText = TGLabelWith(TGLabelCaption, CGRectMake(TGMetricPad,
			TGMetricPadSmall + TGMetricLineCaption, inner - TGDoubled(TGMetricPad), TGMetricLineCaption),
			TGLocalized(@"Reply to your message"));
	quoteText.textColor = [theme primaryTextColour];
	[quote addSubview:quoteText];
	[card addSubview:quote];
	y += quoteHeight + TGMetricPadSmall;

	UILabel *text = TGLabelWith(TGLabelBody, CGRectMake(TGMetricGutter, y, inner, TGMetricLineBody),
			TGLocalized(@"Your name and replies to your messages will be shown in the selected color."));
	text.numberOfLines = 0;
	CGSize fit = [text sizeThatFits:CGSizeMake(inner, CGFLOAT_MAX)];
	text.frame = CGRectMake(TGMetricGutter, y, inner, ceilf(fit.height));
	[card addSubview:text];
	y += ceilf(fit.height) + TGMetricPadMedium;

	card.frame = CGRectMake(0, 0, width, y);
	NSMutableDictionary *row = TGRow(TGKindHost, @"");
	row[TGRowView] = card;
	row[TGRowHeight] = @(y);
	return row;
}

- (NSString *)myName {
	NSDictionary *me = [TGProfileStore shared].me;
	NSString *name = [me[@"first_name"] length] ? me[@"first_name"] : TGLocalized(@"Name");
	if ([me[@"last_name"] length])
		name = [NSString stringWithFormat:@"%@ %@", name, me[@"last_name"]];
	return name;
}

- (void)pickIconsForProfile:(BOOL)profile {
	TGEmojiStatusViewController *picker = [[TGEmojiStatusViewController alloc] init];
	picker.subjectTitle = profile ? TGLocalized(@"Add Icons to Profile") : TGLocalized(@"Add Icons to Replies");
	__weak typeof(self) weakSelf = self;
	picker.onPickBackground = ^(int64_t emojiId){
		TGProfileAppearanceViewController *me = weakSelf;
		if (profile){
			me.profileBackgroundEmojiId = emojiId;
			me.profileChanged = YES;
		} else {
			me.backgroundEmojiId = emojiId;
			me.accentChanged = YES;
		}
		[me rebuildSections];
	};
	[TGPresent openController:picker from:self];
}

- (NSInteger)activeId {
	return self.tab == kTabProfile ? self.pendingProfileId : self.pendingAccentId;
}

- (NSArray *)activeIds {
	return self.tab == kTabProfile ? self.profileIds : self.accentIds;
}

/// Baked once per id per selection state; a palette is at most a few dozen
/// entries, so the cache stays tiny against the 16 MB ceiling.
- (UIImage *)swatchImageForId:(NSInteger)colourId selected:(BOOL)selected {
	NSString *key = [NSString stringWithFormat:@"%ld-%d-%ld", (long)colourId,
			selected, (long)self.tab];
	UIImage *cached = [self.swatchCache objectForKey:key];
	if (cached)
		return cached;
	UIImage *image = TGAppearanceSwatch([[TGProfileStore shared] accentColoursForId:colourId
			profile:(self.tab == kTabProfile)], selected);
	[self.swatchCache setObject:image forKey:key];
	return image;
}

#pragma mark - table

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)path {
	NSDictionary *row = [self rowAtPath:path];
	if ([row[TGRowKind] isEqualToString:TGKindSwatchStrip])
		return kSwatchRow;
	return [super tableView:tableView heightForRowAtIndexPath:path];
}

- (NSDictionary *)rowAtPath:(NSIndexPath *)path {
	if (path.section < 0 || path.section >= (NSInteger)self.sections.count)
		return nil;
	NSArray *rows = self.sections[(NSUInteger)path.section][@"rows"];
	if (path.row < 0 || path.row >= (NSInteger)rows.count)
		return nil;
	return rows[(NSUInteger)path.row];
}

- (UITableViewCell *)tableView:(UITableView *)tableView
		 cellForRowAtIndexPath:(NSIndexPath *)path {
	NSDictionary *row = [self rowAtPath:path];
	NSString *kind = row[TGRowKind];
	if ([kind isEqualToString:TGKindSwatchStrip]){
		NSArray *rows = self.sections[(NSUInteger)path.section][@"rows"];
		TGRowCell *cell = [TGRowCell cellForTableView:tableView row:row
											 rowIndex:path.row totalRows:rows.count];
		[self decorateSwatchCell:cell row:row tableView:tableView];
		return cell;
	}
	UITableViewCell *cell = [super tableView:tableView
					   cellForRowAtIndexPath:path];
	if ([cell isKindOfClass:TGRowCell.class])
		[(TGRowCell *)cell applyAppendedOptions:row];
	return cell;
}

/// The swatch strip: five discs to a row, each a button that reports its slot
/// in `TGRowSwatchTap`. The images were baked once per id by the screen.
- (void)decorateSwatchCell:(TGRowCell *)cell
					   row:(NSDictionary *)row
				 tableView:(UITableView *)tableView {
	for (UIView *view in [cell.contentView.subviews copy])
		if (view.tag >= kSwatchButtonTag && view.tag < kSwatchButtonTag + kSwatchColumns)
			[view removeFromSuperview];

	NSArray *images = row[TGRowSwatches] ?: @[];
	void (^tap)(NSInteger) = row[TGRowSwatchTap];
	CGFloat width = TGAppearanceContentWidth(tableView);
	for (NSUInteger i = 0; i < images.count && i < (NSUInteger)kSwatchColumns; i++){
		TGAppearanceSwatchButton *tile = [TGAppearanceSwatchButton
				buttonWithType:UIButtonTypeCustom];
		tile.tag = kSwatchButtonTag + (NSInteger)i;
		tile.frame = TGRowStripCellFrame(i, width, kSwatchColumns, kSwatchInset,
				kSwatchGap, kSwatchRow, kSwatchSide);
		[tile setImage:images[i] forState:UIControlStateNormal];
		NSInteger index = (NSInteger)i;
		tile.onTap = ^{ if (tap) tap(index); };
		[tile addTarget:self action:@selector(swatchTapped:)
	   forControlEvents:UIControlEventTouchUpInside];
		[cell.contentView addSubview:tile];
	}
}

- (void)swatchTapped:(TGAppearanceSwatchButton *)button {
	[button tapped];
}

#pragma mark - choosing and applying

- (void)chooseColourId:(NSInteger)colourId {
	if (self.tab == kTabProfile){
		self.pendingProfileId = colourId;
		self.profileChanged = YES;
	} else {
		self.pendingAccentId = colourId;
		self.accentChanged = YES;
	}
	[self rebuildSections];
}

- (void)applyTapped {
	if (!self.loaded)
		return;

	__weak typeof(self) weakSelf = self;
	__block NSInteger pending = 0;
	__block BOOL failed = NO;
	if (self.profileChanged) pending++;
	if (self.accentChanged) pending++;

	if (!pending)
		return;

	void (^finish)(BOOL, NSString *) = ^(BOOL ok, NSString *error){
		TGProfileAppearanceViewController *me = weakSelf;
		if (!me)
			return;
		if (!ok){
			if (!failed){
				failed = YES;
				[TGAlertSheet showMessage:(error ?: @"An error occurred.")
									title:@"Your Color" inView:me.view];
			}
			return;
		}
		if (--pending == 0 && !failed)
			[me.navigationController popViewControllerAnimated:YES];
	};

	// The background emoji ids stay with the account; a colour write that
	// drops them would erase the pattern Telegram already stores. The client
	// reads them again at write time rather than trusting this screen's copy.
	// The icons are chosen on this page now, so its own ids are written; they
	// were read from getMe when the page opened.
	if (self.profileChanged)
		[[TGProfileStore shared] setAccountProfileAccentColor:self.pendingProfileId
											backgroundEmojiId:self.profileBackgroundEmojiId
												   completion:finish];
	if (self.accentChanged)
		[[TGProfileStore shared] setAccountAccentColor:self.pendingAccentId
									 backgroundEmojiId:self.backgroundEmojiId
											completion:finish];
}

@end
