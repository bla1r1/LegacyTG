#import "TGEmojiAvatarViewController.h"
#import "TGAvatarFill.h"
#import "TGBarItem.h"
#import "TGCustomEmojiStore.h"
#import "TGGridRowCell.h"
#import "TGIcons.h"
#import "TGLocalization.h"
#import "TGPackStrip.h"
#import "TGPresent.h"
#import "TGProfilePhotos.h"
#import "TGProfileStore.h"
#import "TGRows.h"
#import "TGSegmentedControl.h"
#import "TGStyle.h"
#import "TGTheme.h"
#import "UIImage+WebP.h"

static const CGFloat kStickerOfDisc = 0.7f;
static const NSInteger kFirstPackSection = 3;   // preview, background, tabs

/// A sticker has no custom emoji id; its own id stands in, so the emoji
/// store draws it into a tile only while the tile is on screen.
static NSNumber *TGPickKey(NSDictionary *pick) {
	return [pick[@"emojiId"] longLongValue] ? pick[@"emojiId"] : pick[@"stickerId"];
}

@interface TGEmojiAvatarViewController ()
/// @{title, picks} each; the first emoji pack is the default shelf, the first
/// sticker pack the recent ones, then the account's installed sets.
@property (nonatomic, strong) NSMutableArray *emojiPacks;
@property (nonatomic, strong) NSMutableArray *stickerPacks;
@property (nonatomic, strong) TGPackStrip *strip;
@property (nonatomic, strong) NSDictionary *chosen;
@property (nonatomic, assign) NSInteger ground;
@property (nonatomic, assign) NSInteger tab;
@property (nonatomic, strong) UIImageView *preview;
@property (nonatomic, strong) UISegmentedControl *tabs;
@property (nonatomic, assign) BOOL reloadAsked;
@end

@implementation TGEmojiAvatarViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindPicker;
	self.title = TGLocalized(@"Use an Emoji");
	self.emojiPacks = [NSMutableArray arrayWithObject:@{@"title" : @"", @"picks" : @[]}];
	self.stickerPacks = [NSMutableArray arrayWithObject:@{@"title" : TGLocalized(@"Recently Used"), @"picks" : @[]}];
	self.navigationItem.leftBarButtonItem = [TGBarItem itemWithRole:TGBarRoleCancel
			target:self action:@selector(cancel)];
	self.navigationItem.rightBarButtonItem = [TGBarItem itemWithTitle:@"Set" primary:YES
			target:self action:@selector(done)];
	self.navigationItem.rightBarButtonItem.enabled = NO;
	self.preview = [[UIImageView alloc] initWithFrame:CGRectZero];
	self.preview.contentMode = UIViewContentModeCenter;
	self.tabs = TGContentSegments(@[TGLocalized(@"Emoji"), TGLocalized(@"Stickers")]);
	self.tabs.selectedSegmentIndex = 0;
	[self.tabs addTarget:self action:@selector(tabChanged) forControlEvents:UIControlEventValueChanged];
	[self applyTheme];
	[self rebuild];

	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] request:@{@"@type" : @"getDefaultProfilePhotoCustomEmojiStickers"}
						  completion:^(NSDictionary *answer){
		NSArray *picks = [weakSelf known:answer];
		weakSelf.emojiPacks[0] = @{@"title" : @"", @"picks" : picks};
		if (!weakSelf.chosen)
			weakSelf.chosen = [picks firstObject];
		[weakSelf rebuild];
	}];
	[[TGProfileStore shared] request:@{@"@type" : @"getRecentStickers", @"is_attached" : @NO}
						  completion:^(NSDictionary *answer){
		weakSelf.stickerPacks[0] = @{@"title" : TGLocalized(@"Recently Used"), @"picks" : [weakSelf known:answer]};
		[weakSelf rebuild];
	}];
	[self loadInstalled:@"stickerTypeCustomEmoji" into:self.emojiPacks];
	[self loadInstalled:@"stickerTypeRegular" into:self.stickerPacks];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(emojiLoaded:)
			name:TGCustomEmojiLoadedNotification object:nil];
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - pictures

/// Picks from an answer, each handed to the emoji store so a tile can draw it.
- (NSArray *)known:(NSDictionary *)answer {
	NSArray *picks = TGAvatarStickers(answer);
	NSMutableArray *stills = [NSMutableArray array];
	for (NSDictionary *pick in picks)
		if (![pick[@"emojiId"] longLongValue])
			[stills addObject:@{@"customEmojiId" : pick[@"stickerId"], @"thumbId" : pick[@"thumbId"]}];
	TGCustomEmojiStore *store = [TGCustomEmojiStore shared];
	[store receiveStickers:[answer[@"stickers"] isKindOfClass:NSArray.class] ? answer[@"stickers"] : @[] forIds:@[]];
	[store receiveStickers:stills forIds:@[]];
	return picks;
}

/// The account's installed sets of one type, each a pack after the first.
- (void)loadInstalled:(NSString *)type into:(NSMutableArray *)packs {
	__weak typeof(self) weakSelf = self;
	TGProfileStore *store = [TGProfileStore shared];
	[store request:@{@"@type" : @"getInstalledStickerSets", @"sticker_type" : @{@"@type" : type}}
		completion:^(NSDictionary *installed){
		NSArray *sets = [installed[@"sets"] isKindOfClass:NSArray.class] ? installed[@"sets"] : @[];
		NSUInteger first = packs.count;
		for (NSUInteger i = 0; i < sets.count; i++)
			[packs addObject:@{@"title" : sets[i][@"title"] ?: @"", @"picks" : @[]}];
		for (NSUInteger i = 0; i < sets.count; i++)
			[store request:@{@"@type" : @"getStickerSet", @"set_id" : sets[i][@"id"] ?: @0}
				completion:^(NSDictionary *set){
				packs[first + i] = @{@"title" : sets[i][@"title"] ?: @"", @"picks" : [weakSelf known:set] ?: @[]};
				[weakSelf rebuildSoon];
			}];
	}];
}

/// nil while it loads; the store's notice brings it.
- (UIImage *)pictureOf:(NSDictionary *)pick side:(CGFloat)side {
	NSNumber *key = TGPickKey(pick);
	return key.longLongValue ? [[TGCustomEmojiStore shared] imageForId:key.longLongValue side:side] : nil;
}

- (CGFloat)previewSide {
	return TGMetricProfileAvatar;
}

/// The avatar as it will look: round for the preview, square to hand over.
- (UIImage *)avatarOfSide:(CGFloat)side round:(BOOL)round {
	NSArray *colours = TGAvatarBackgrounds()[(NSUInteger)self.ground];
	UIImage *picture = [self pictureOf:self.chosen side:side * kStickerOfDisc];
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), NO, 0);
	// A square is the middle of a disc wide enough to cover it.
	CGFloat fill = round ? side : ceilf(side * (CGFloat)M_SQRT2);
	[TGAvatarFillImage(fill, colours) drawInRect:CGRectMake(TGCenteredOrigin(side, fill),
			TGCenteredOrigin(side, fill), fill, fill)];
	if (picture.size.width > 0 && picture.size.height > 0){
		CGFloat scale = side * kStickerOfDisc / MAX(picture.size.width, picture.size.height);
		CGSize size = CGSizeMake(picture.size.width * scale, picture.size.height * scale);
		[picture drawInRect:CGRectMake(TGCenteredOrigin(side, size.width),
				TGCenteredOrigin(side, size.height), size.width, size.height)];
	}
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

#pragma mark - rows

/// Tiles draw their own pictures; only the preview waits on the chosen one.
- (void)emojiLoaded:(NSNotification *)note {
	NSNumber *key = TGPickKey(self.chosen);
	NSSet *ids = note.userInfo[@"ids"];
	if (key && (ids ? [ids containsObject:key] : [note.userInfo[@"id"] isEqual:key]))
		self.preview.image = [self avatarOfSide:[self previewSide] round:YES];
}

/// Pictures come one after another; the table is rebuilt once for a burst.
- (void)rebuildSoon {
	if (self.reloadAsked)
		return;
	self.reloadAsked = YES;
	__weak typeof(self) weakSelf = self;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		weakSelf.reloadAsked = NO;
		// reloadData under a finger takes the tile out of the window, the touch
		// is cancelled and the tap never lands; pictures keep arriving while
		// the grid fills, so a reload waits until the finger is up.
		UITableView *table = weakSelf.tableView;
		if (table.tracking || table.dragging || table.decelerating){
			[weakSelf rebuildSoon];
			return;
		}
		[weakSelf rebuild];
	});
}

- (NSArray *)gridOf:(NSUInteger)count columns:(NSInteger)columns
			   tile:(NSDictionary *(^)(NSUInteger index))tile tap:(void (^)(NSUInteger index))tap {
	NSMutableArray *rows = [NSMutableArray array];
	for (NSUInteger start = 0; start < count; start += (NSUInteger)columns){
		NSMutableArray *tiles = [NSMutableArray array];
		for (NSUInteger i = start; i < MIN(count, start + (NSUInteger)columns); i++)
			[tiles addObject:tile(i)];
		[rows addObject:TGGridRow(tiles, columns, ^(NSInteger index){
			if (start + (NSUInteger)index < count)
				tap(start + (NSUInteger)index);
		})];
	}
	return rows;
}

- (void)rebuild {
	__weak typeof(self) weakSelf = self;
	self.navigationItem.rightBarButtonItem.enabled = self.chosen != nil;
	self.preview.image = [self avatarOfSide:[self previewSide] round:YES];
	NSMutableDictionary *preview = TGRow(TGKindHost, @"");
	preview[TGRowView] = self.preview;
	preview[TGRowHeight] = @([self previewSide] + TGDoubled(TGMetricGutter));

	NSArray *grounds = TGAvatarBackgrounds();
	CGFloat width = TGGridContentWidthForTable(self.tableView.bounds.size.width);
	CGFloat side = TGGridTileSideForWidth(width, (NSInteger)grounds.count);
	NSArray *swatches = [self gridOf:grounds.count columns:(NSInteger)grounds.count
								tile:^NSDictionary *(NSUInteger index){
		return @{TGGridItemImage : TGAvatarFillImage(side, grounds[index]),
				 TGGridItemColour : [UIColor clearColor],
				 TGGridItemChecked : @((NSInteger)index == weakSelf.ground)};
	} tap:^(NSUInteger index){
		weakSelf.ground = (NSInteger)index;
		[weakSelf rebuild];
	}];

	NSMutableDictionary *tabs = TGRow(TGKindHost, @"");
	tabs[TGRowView] = self.tabs;
	tabs[TGRowHeight] = @(TGMetricRow);

	NSInteger columns = MIN(TGGridColumnsForWidth(width, TGMetricEmojiCell), TGMetricEmojiStatusGridColumns);
	CGFloat tile = TGGridTileSideForWidth(width, columns);
	NSMutableArray *sections = [@[
		TGSection(nil, nil, @[preview]),
		TGSection(@"Background", nil, swatches),
		TGSection(nil, nil, @[tabs]),
	] mutableCopy];
	NSMutableArray *icons = [NSMutableArray array];
	for (NSDictionary *pack in self.tab ? self.stickerPacks : self.emojiPacks){
		NSArray *shown = pack[@"picks"];
		if (!shown.count)
			continue;
		[icons addObject:TGPickKey(shown.firstObject)];
		NSArray *picks = [self gridOf:shown.count columns:columns tile:^NSDictionary *(NSUInteger index){
			NSDictionary *pick = shown[index];
			return @{TGGridItemCustomEmojiId : TGPickKey(pick), TGGridItemCustomEmojiSide : @(tile),
					 TGGridItemEmoji : pick[@"emoji"] ?: @"",
					 TGGridItemChecked : @([pick isEqual:weakSelf.chosen])};
		} tap:^(NSUInteger index){
			weakSelf.chosen = shown[index];
			[weakSelf rebuild];
		}];
		[sections addObject:TGSection([pack[@"title"] length] ? pack[@"title"] : nil, nil, picks)];
	}
	self.sections = sections;
	[self reloadRows];
	[self showStrip:icons];
}

#pragma mark - the strip

- (void)showStrip:(NSArray *)icons {
	if (!self.strip){
		self.strip = [[TGPackStrip alloc] initWithFrame:CGRectMake(0, 0,
				CGRectGetWidth(self.tableView.bounds), TGMetricEmojiStripHeight)];
		__weak typeof(self) weakSelf = self;
		self.strip.onPick = ^(NSInteger index){ [weakSelf scrollToSection:kFirstPackSection + index]; };
		self.pinnedTopView = self.strip;
	}
	if (![self.strip.emojiIds isEqualToArray:icons])
		self.strip.emojiIds = icons;
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
	[super scrollViewDidScroll:scrollView];
	if (self.strip && scrollView.isDragging | scrollView.isDecelerating)
		self.strip.selectedIndex = MAX(0, [self topVisibleSection] - kFirstPackSection);
}

- (void)tabChanged {
	self.tab = self.tabs.selectedSegmentIndex;
	[self rebuild];
}

#pragma mark - the bar

- (void)cancel {
	[TGPresent dismissModal:self];
}

- (void)done {
	NSString *photo = TGStickerPhoto(self.chosen, TGAvatarBackgrounds()[(NSUInteger)self.ground]);
	UIImage *still = [self avatarOfSide:TGMetricProfileAvatar round:NO];
	if (self.onDone)
		self.onDone(photo, still);
	[TGPresent dismissModal:self];
}

@end

// vim:ft=objc
