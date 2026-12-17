//
// TGStickerGalleryViewController.m - a preview grid of a sticker list.
//
#import "TGStickerGalleryViewController.h"
#import "TGBarItem.h"
#import "TGAlertSheet.h"
#import "TGStickerStore.h"
#import "TGStyle.h"
#import "TGTheme.h"
#import "TGIcons.h"
#import "UIImage+WebP.h"
#import "TGPresent.h"
#import <QuartzCore/QuartzCore.h>

@interface TGStickerGalleryViewController () <UIScrollViewDelegate>
@property (nonatomic, strong) UIScrollView *grid;
@property (nonatomic, strong) NSMutableDictionary *visibleTiles;   // @(index) -> UIButton
@property (nonatomic, strong) NSMutableArray *tilePool;
@property (nonatomic, strong) NSMutableDictionary *images;         // fileId -> UIImage
@property (nonatomic, strong) NSMutableSet *requested;
@property (nonatomic, strong) UILabel *emptyLabel;
@end

@implementation TGStickerGalleryViewController

- (void)viewDidLoad {
	[super viewDidLoad];


	if (!self.title.length)
		self.title = @"Stickers";
	if (self.actionTitle.length && self.onAction)
		self.navigationItem.rightBarButtonItem = [TGBarItem itemWithTitle:self.actionTitle
				primary:YES target:self action:@selector(actionTapped)];
	self.images = [NSMutableDictionary dictionary];
	self.requested = [NSMutableSet set];
	self.visibleTiles = [NSMutableDictionary dictionary];
	self.tilePool = [NSMutableArray array];

	[self applyTheme];
	self.grid = [[UIScrollView alloc] initWithFrame:self.view.bounds];
	self.grid.autoresizingMask = UIViewAutoresizingFlexibleWidth |
			UIViewAutoresizingFlexibleHeight;
	self.grid.alwaysBounceVertical = YES;
	self.grid.showsVerticalScrollIndicator = NO;
	self.grid.delegate = self;
	[self.view addSubview:self.grid];

	[[NSNotificationCenter defaultCenter] addObserver:self
			selector:@selector(applyTheme)
				name:TGThemeChangedNotification object:nil];
	[self rebuildGrid];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self applyTheme];
	[self rebuildGrid];
}

- (void)applyTheme {
	TGTheme *theme = [TGTheme shared];
	self.view.backgroundColor = [theme listBackgroundColour];
	self.grid.backgroundColor = [theme listBackgroundColour];
	[theme styleNavigationBar:self.navigationController.navigationBar];
}

- (void)viewWillLayoutSubviews {
	[super viewWillLayoutSubviews];
	self.grid.frame = self.view.bounds;
	[self layoutGrid];
}

#pragma mark - grid

- (NSInteger)columns {
	CGFloat usable = self.grid.bounds.size.width - TGDoubled(TGMetricPadLarge);
	CGFloat step = TGMetricStickerPreviewCell + TGMetricStickerPreviewGap;
	return MAX(3, (NSInteger)((usable + TGMetricStickerPreviewGap) / step));
}

- (void)rebuildGrid {
	for (UIButton *tile in self.visibleTiles.allValues) {
		[tile removeFromSuperview];
		[self.tilePool addObject:tile];
	}
	[self.visibleTiles removeAllObjects];
	[self.emptyLabel removeFromSuperview];
	self.emptyLabel = nil;

	if (!self.stickers.count){
		self.emptyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
		self.emptyLabel.text = self.emptyText ?: @"No Results";
		self.emptyLabel.font = TGFontBody();
		self.emptyLabel.textAlignment = NSTextAlignmentCenter;
		self.emptyLabel.numberOfLines = 2;
		self.emptyLabel.textColor = [[TGTheme shared] secondaryTextColour];
		self.emptyLabel.backgroundColor = [UIColor clearColor];
		[self.grid addSubview:self.emptyLabel];
		[self layoutGrid];
		return;
	}

	[self layoutGrid];
}

/// The emoji label inside a tile. Negative: the tile's own tag is its
/// index, and viewWithTag: checks the view itself first, so tag 3 handed the
/// fourth tile back as its own label and -setTextColor: hit a UIButton.
static const NSInteger TGStickerEmojiTag = -3;

- (UIButton *)dequeueTileForIndex:(NSInteger)i {
	NSDictionary *sticker = self.stickers[(NSUInteger)i];
	UIButton *tile = [self.tilePool lastObject];
	if (tile) {
		[self.tilePool removeLastObject];
	} else {
		tile = [UIButton buttonWithType:UIButtonTypeCustom];
		tile.layer.cornerRadius = TGMetricCornerSmall;
		tile.layer.borderWidth = TGMetricHairline;
		tile.clipsToBounds = YES;
		tile.imageView.contentMode = UIViewContentModeScaleAspectFit;
		tile.adjustsImageWhenHighlighted = NO;
		[tile addTarget:self action:@selector(stickerTapped:)
			  forControlEvents:UIControlEventTouchUpInside];

		UILabel *emoji = [[UILabel alloc] initWithFrame:CGRectZero];
		emoji.tag = TGStickerEmojiTag;
		emoji.font = TGFontEmojiMeta();
		emoji.textAlignment = NSTextAlignmentCenter;
		[tile addSubview:emoji];
	}
	tile.tag = i;
	tile.backgroundColor = [[TGTheme shared] cardBackgroundColour];
	tile.layer.borderColor = [[TGTheme shared] separatorColour].CGColor;
	[tile setImage:nil forState:UIControlStateNormal];

	UILabel *emoji = (UILabel *)[tile viewWithTag:TGStickerEmojiTag];
	emoji.backgroundColor = [[TGTheme shared] mediaOverlayColour];
	emoji.textColor = [[TGTheme shared] onMediaColour];
	emoji.text = sticker[@"emoji"] ?: @"";
	return tile;
}

- (void)layoutGrid {
	CGFloat width = self.grid.bounds.size.width;
	NSInteger columns = [self columns];
	CGFloat step = TGMetricStickerPreviewCell + TGMetricStickerPreviewGap;
	CGFloat used = columns * TGMetricStickerPreviewCell +
			(columns - 1) * TGMetricStickerPreviewGap;
	CGFloat left = MAX(TGMetricPadLarge, TGHalf(width - used));

	NSInteger count = (NSInteger)self.stickers.count;
	NSInteger rows = (count + columns - 1) / MAX(1, columns);
	self.grid.contentSize = CGSizeMake(width, TGMetricPadLarge +
			rows * step + TGMetricPadLarge);

	if (self.emptyLabel)
		self.emptyLabel.frame = CGRectMake(TGMetricPadLarge,
				MAX(0, TGHalf(self.grid.bounds.size.height) - TGMetricLineBody),
				width - TGDoubled(TGMetricPadLarge),
				TGMetricLineBody + TGMetricLineBody);

	if (count == 0 || step <= 0)
		return;

	CGFloat minY = self.grid.contentOffset.y - step;
	CGFloat maxY = self.grid.contentOffset.y + self.grid.bounds.size.height + step;
	NSInteger firstRow = MAX(0, (NSInteger)floor((minY - TGMetricPadLarge) / step));
	NSInteger lastRow = MIN(rows - 1, (NSInteger)floor((maxY - TGMetricPadLarge) / step));
	NSInteger firstIdx = firstRow * columns;
	NSInteger lastIdx = MIN(count - 1, (lastRow + 1) * columns - 1);

	for (NSNumber *key in [self.visibleTiles.allKeys copy]) {
		NSInteger idx = key.integerValue;
		if (idx < firstIdx || idx > lastIdx) {
			UIButton *tile = self.visibleTiles[key];
			[tile removeFromSuperview];
			[self.tilePool addObject:tile];
			[self.visibleTiles removeObjectForKey:key];
		}
	}

	for (NSInteger i = firstIdx; i <= lastIdx; i++) {
		NSInteger column = i % columns;
		NSInteger row = i / columns;
		CGRect frame = CGRectMake(left + column * step,
				TGMetricPadLarge + row * step,
				TGMetricStickerPreviewCell, TGMetricStickerPreviewCell);
		UIButton *tile = self.visibleTiles[@(i)];
		if (!tile) {
			tile = [self dequeueTileForIndex:i];
			self.visibleTiles[@(i)] = tile;
			[self.grid addSubview:tile];
			[self loadImageForSticker:self.stickers[(NSUInteger)i] into:tile];
		}
		tile.frame = frame;
		UIView *emoji = [tile viewWithTag:TGStickerEmojiTag];
		emoji.frame = CGRectMake(0, TGMetricStickerPreviewCell - TGMetricLineCaption,
				TGMetricStickerPreviewCell, TGMetricLineCaption);
	}
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
	(void)scrollView;
	[self layoutGrid];
}

- (void)loadImageForSticker:(NSDictionary *)sticker into:(UIButton *)tile {
	NSNumber *fileId = sticker[@"fileId"];
	if (![fileId isKindOfClass:NSNumber.class] || fileId.integerValue <= 0)
		return;
	UIImage *cached = self.images[fileId];
	if (cached){
		[tile setImage:cached forState:UIControlStateNormal];
		return;
	}
	if ([self.requested containsObject:fileId])
		return;
	[self.requested addObject:fileId];

	__weak typeof(self) weakSelf = self;
	__weak UIButton *weakTile = tile;
	NSInteger expected = tile.tag;
	[[TGStickerStore shared] downloadFile:fileId.integerValue
							  priority:TGDownloadPriorityOnScreen
							completion:^(NSString *path){
		if (!path.length)
			return;
		dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
			UIImage *image = nil;
			if ([path.pathExtension.lowercaseString isEqualToString:@"webp"]) {
				image = [UIImage convertFromWebP:path
									maxPixelSize:TGMetricStickerPreviewCell * [UIScreen mainScreen].scale
										hasAlpha:NULL];
			} else {
				image = [UIImage imageWithContentsOfFile:path];
				if (image) {
					image = [TGIcons decodedImage:image
							fittingSize:CGSizeMake(TGMetricStickerPreviewCell,
												   TGMetricStickerPreviewCell)
									 fill:NO scale:[UIScreen mainScreen].scale];
				}
			}
			if (!image)
				return;
			dispatch_async(dispatch_get_main_queue(), ^{
				TGStickerGalleryViewController *me = weakSelf;
				if (!me || !weakTile || weakTile.tag != expected)
					return;
				me.images[fileId] = image;
				[weakTile setImage:image forState:UIControlStateNormal];
			});
		});
	}];
}

#pragma mark - actions

- (void)stickerTapped:(UIButton *)tile {
	NSInteger index = tile.tag;
	if (index < 0 || index >= (NSInteger)self.stickers.count)
		return;
	NSDictionary *sticker = self.stickers[(NSUInteger)index];
	NSString *emoji = [sticker[@"emoji"] length] ? sticker[@"emoji"] : @"Sticker";
	NSArray *choices = @[@"Add to Favorites", @"Remove from Favorites", @"Done"];
	__weak typeof(self) weakSelf = self;
	[TGPresent showMenuTitles:choices destructiveIndex:-1
			fromView:tile onController:self onChoice:^(NSInteger choice){
		TGStickerGalleryViewController *me = weakSelf;
		if (!me)
			return;
		NSNumber *fileId = sticker[@"fileId"];
		if (choice == 0 && [fileId isKindOfClass:NSNumber.class]){
			[[TGStickerStore shared] setSticker:fileId.integerValue favourite:YES];
			[TGAlertSheet showMessage:@"Sticker added to Favorites."
								  title:@"Sticker" inView:me.view];
		} else if (choice == 1 && [fileId isKindOfClass:NSNumber.class]){
			[[TGStickerStore shared] setSticker:fileId.integerValue favourite:NO];
			[TGAlertSheet showMessage:@"Sticker was removed from Favorites."
								  title:@"Sticker" inView:me.view];
		}
	}];
}

- (void)actionTapped {
	void (^action)(void) = self.onAction;
	[self.navigationController popViewControllerAnimated:YES];
	if (action)
		action();
}

- (void)dealloc {
	_grid.delegate = nil;
}

@end

// vim:ft=objc
