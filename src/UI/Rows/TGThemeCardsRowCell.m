//
// TGThemeCardsRowCell.m - the horizontal theme carousel.
//
#import "TGThemeCardsRowCell.h"
#import "TGRows.h"
#import "TGTheme.h"
#import "TGThemeFile.h"
#import "TGThemeList.h"
#import "TGChatThemeStore.h"
#import "TGStyle.h"
#import <objc/runtime.h>

static NSCache *TGThemeCardCache;

/// 32-bit devices have a 16 MB internal cache ceiling. The preview and card
/// caches take 3 MB each; the chat theme store owns the other 10 MB.
static NSUInteger TGAppearanceImageCacheLimit(void) {
	return sizeof(void *) == 4 ? 3 * 1024 * 1024 : 32 * 1024 * 1024;
}

/// Defined in TGChatPreviewRowCell.m.
FOUNDATION_EXPORT UIImage *TGAppearancePatternImage(void);

static void TGDrawImageFillingRect(UIImage *image, CGRect rect,
								   CGBlendMode blendMode) {
	if (!image || image.size.width <= 0 || image.size.height <= 0)
		return;
	CGFloat scale = MAX(rect.size.width / image.size.width,
			rect.size.height / image.size.height);
	CGSize drawn = CGSizeMake(image.size.width * scale, image.size.height * scale);
	CGRect frame = CGRectMake(CGRectGetMinX(rect) + TGCenteredOrigin(rect.size.width, drawn.width),
			CGRectGetMinY(rect) + TGCenteredOrigin(rect.size.height, drawn.height),
			drawn.width, drawn.height);
	[image drawInRect:frame blendMode:blendMode alpha:TGAlphaOpaque];
}

static void TGDrawImageFillingRectAlpha(UIImage *image, CGRect rect,
										CGBlendMode blendMode, CGFloat alpha) {
	if (!image || image.size.width <= 0 || image.size.height <= 0)
		return;
	CGFloat scale = MAX(rect.size.width / image.size.width,
			rect.size.height / image.size.height);
	CGSize drawn = CGSizeMake(image.size.width * scale, image.size.height * scale);
	CGRect frame = CGRectMake(CGRectGetMinX(rect) + TGCenteredOrigin(rect.size.width, drawn.width),
			CGRectGetMinY(rect) + TGCenteredOrigin(rect.size.height, drawn.height),
			drawn.width, drawn.height);
	[image drawInRect:frame blendMode:blendMode alpha:alpha];
}

/// The wallpaper behind a base theme's card: Telegram's own doodle pattern over
/// the chat paper. A dark theme has none, white doodles would light the card.
static void TGDrawAppearanceWallpaper(UIImage *pattern, UIColor *paperColour,
									  CGRect rect) {
	[paperColour setFill];
	UIRectFill(rect);
	TGDrawImageFillingRect(pattern, rect, kCGBlendModeNormal);
}

/// A theme background fill: a solid colour, a two-stop gradient, or the
/// freeform run Telegram sends for emoji themes. All of them are baked here.
static void TGDrawAppearanceFill(NSDictionary *fill, UIColor *fallback,
								 CGRect rect) {
	NSArray *colours = fill[@"colors"];
	if (![colours isKindOfClass:NSArray.class] || !colours.count){
		[fallback setFill];
		UIRectFill(rect);
		return;
	}
	if (colours.count == 1){
		[(UIColor *)colours.firstObject setFill];
		UIRectFill(rect);
		return;
	}
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	NSMutableArray *cgColours = [NSMutableArray arrayWithCapacity:colours.count];
	for (UIColor *colour in colours)
		[cgColours addObject:(__bridge id)colour.CGColor];
	CGGradientRef gradient = CGGradientCreateWithColors(space,
			(__bridge CFArrayRef)cgColours, NULL);
	CGContextDrawLinearGradient(ctx, gradient,
			CGPointMake(CGRectGetMinX(rect), CGRectGetMinY(rect)),
			CGPointMake(CGRectGetMaxX(rect), CGRectGetMaxY(rect)), 0);
	CGGradientRelease(gradient);
	CGColorSpaceRelease(space);
}

/// Any thread: everything it needs from the stores comes in.
static UIImage *TGDrawThemeCard(NSDictionary *entry, NSDictionary *palette,
								UIImage *pattern, BOOL emojiTheme, BOOL dark,
								BOOL selected, CGSize size, NSString *name) {
	UIGraphicsBeginImageContextWithOptions(size, NO, 0);
	CGRect rect = CGRectMake(0, 0, size.width, size.height);
	UIBezierPath *card = [UIBezierPath bezierPathWithRoundedRect:rect
			cornerRadius:TGMetricCornerCard];
	[card addClip];
	if (emojiTheme){
		UIImage *background = [TGChatThemeStore cardWallpaperForPalette:palette
				pattern:pattern size:size];
		if (background)
			[background drawInRect:rect];
		else {
			TGDrawAppearanceFill(palette[@"wallpaperFill"], palette[@"wallpaper"], rect);
			if (pattern && pattern.size.width > 0 && pattern.size.height > 0){
				CGFloat intensity = [palette[@"patternIntensity"] doubleValue] / 100.0f;
				intensity = MAX(0.0f, MIN(1.0f, intensity));
				TGDrawImageFillingRectAlpha(pattern, rect, kCGBlendModeNormal, intensity);
			}
		}
	} else {
		TGDrawAppearanceWallpaper(pattern, palette[@"wallpaper"], rect);
	}

	CGFloat bubbleX = TGMetricPadMedium;
	CGFloat bubbleY = TGMetricPadMedium;
	CGRect mine = CGRectMake(bubbleX, bubbleY, TGMetricThemeCardBubbleW,
			TGMetricThemeCardBubbleH);
	UIBezierPath *minePath = [UIBezierPath bezierPathWithRoundedRect:mine
			cornerRadius:TGMetricCornerSmall];
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	NSArray *mineStops = palette[@"bubbleMineGradient"];
	if (mineStops.count < 2)
		mineStops = @[palette[@"bubbleMine"], palette[@"bubbleMine"]];
	CGContextSaveGState(ctx);
	[minePath addClip];
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	NSMutableArray *mineCGColours = [NSMutableArray array];
	for (UIColor *colour in mineStops)
		[mineCGColours addObject:(__bridge id)colour.CGColor];
	CGGradientRef gradient = CGGradientCreateWithColors(space,
			(__bridge CFArrayRef)mineCGColours, NULL);
	CGContextDrawLinearGradient(ctx, gradient,
			CGPointMake(0, CGRectGetMinY(mine)),
			CGPointMake(0, CGRectGetMaxY(mine)), 0);
	CGGradientRelease(gradient);
	CGColorSpaceRelease(space);
	CGContextRestoreGState(ctx);

	CGRect theirs = CGRectMake(bubbleX, CGRectGetMaxY(mine) + TGMetricThemeCardBubbleGap,
			TGMetricThemeCardBubbleW - TGMetricPadSmall,
			TGMetricThemeCardBubbleH - TGMetricPadSmall);
	UIBezierPath *theirsPath = [UIBezierPath bezierPathWithRoundedRect:theirs
			cornerRadius:TGMetricCornerSmall];
	[palette[@"bubbleTheirs"] setFill];
	[theirsPath fill];

	NSString *emoji = emojiTheme ? entry[@"name"]
			: (dark ? @"🌙" : ([entry[@"id"] isEqualToString:@"classic"]
					? @"🏠" : @"🎨"));
	CGRect emojiRect = CGRectMake(0, CGRectGetMaxY(theirs) + TGMetricPadSmall,
			CGRectGetWidth(rect), TGMetricThemeCardEmojiH);
	[emoji drawInRect:emojiRect withFont:TGFontRow()
		lineBreakMode:NSLineBreakByClipping alignment:NSTextAlignmentCenter];

	// A base theme's name is a label under the card; an emoji theme's name is
	// the glyph itself, so it is never drawn twice.
	if (name){
		[palette[@"text"] setFill];
		[name drawInRect:CGRectMake(bubbleX, CGRectGetHeight(rect) -
				TGMetricThemeCardNameH - TGMetricPadSmall, CGRectGetWidth(rect) -
				TGDoubled(bubbleX), TGMetricThemeCardNameH)
			   withFont:TGFontMicro()
		  lineBreakMode:NSLineBreakByTruncatingTail
			  alignment:NSTextAlignmentCenter];
	}

	if (selected){
		CGRect ringRect = CGRectInset(rect, TGMetricBorderThick,
				TGMetricBorderThick);
		UIBezierPath *ring = [UIBezierPath bezierPathWithRoundedRect:ringRect
				cornerRadius:TGMetricCornerCard];
		ring.lineWidth = TGMetricBorderThick;
		[palette[@"accent"] setStroke];
		[ring stroke];
	}

	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

dispatch_queue_t TGAppearanceDrawQueue(void) {
	static dispatch_queue_t queue;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		queue = dispatch_queue_create("org.legacy.itg.appearance", DISPATCH_QUEUE_SERIAL);
		dispatch_set_target_queue(queue, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0));
	});
	return queue;
}

void TGAppearanceShowThemeCard(UIButton *button, NSDictionary *entry, BOOL selected,
							   CGSize size, BOOL showsName) {
	static char kCardKey;
	BOOL emojiTheme = [entry[@"emoji"] boolValue] ||
			TGChatThemeIdIsEmoji(entry[@"id"]);
	BOOL dark = emojiTheme ? [[TGTheme shared] isNightModeEnabled]
			: [entry[@"dark"] boolValue];
	TGChatThemeStore *store = [TGChatThemeStore shared];
	NSDictionary *palette = emojiTheme ? [store paletteForEntry:entry dark:dark]
			: [TGTheme cardPaletteForThemeEntry:entry];
	if (!palette)
		return;
	UIImage *pattern = emojiTheme ? [store patternImageForThemeNamed:entry[@"name"] dark:dark]
			: (dark ? nil : TGAppearancePatternImage());
	// Whether there is a pattern, not which UIImage it came as: a pattern read
	// back into the cache after an eviction drew every card again.
	NSString *(^keyFor)(BOOL) = ^(BOOL ringed){
		return [NSString stringWithFormat:@"%@|%d|%.0f|%.0f|%d|%d|%d", entry[@"id"], ringed,
				size.width, size.height, showsName, dark, pattern != nil];
	};
	NSString *key = keyFor(selected);
	objc_setAssociatedObject(button, &kCardKey, key, OBJC_ASSOCIATION_COPY_NONATOMIC);
	UIImage *ready = [TGThemeCardCache objectForKey:key];
	UIImage *shown = ready ?: [TGThemeCardCache objectForKey:keyFor(!selected)];
	if (shown)
		[button setImage:shown forState:UIControlStateNormal];
	if (ready)
		return;

	NSString *name = showsName && !emojiTheme ? TGSettingsThemeDisplayName(entry) : nil;
	__weak UIButton *weakButton = button;
	dispatch_async(TGAppearanceDrawQueue(), ^{
		if (!weakButton)
			return;   // scrolled or rebuilt away before its turn
		UIImage *card;
		@autoreleasepool {
			card = TGDrawThemeCard(entry, palette, pattern, emojiTheme, dark, selected, size, name);
		}
		dispatch_async(dispatch_get_main_queue(), ^{
			if (!card)
				return;
			if (!TGThemeCardCache){
				TGThemeCardCache = [[NSCache alloc] init];
				TGThemeCardCache.totalCostLimit = TGAppearanceImageCacheLimit();
			}
			[TGThemeCardCache setObject:card forKey:key
					cost:(NSUInteger)(size.width * size.height * card.scale * card.scale * 4)];
			UIButton *asked = weakButton;
			if ([objc_getAssociatedObject(asked, &kCardKey) isEqualToString:key])
				[asked setImage:card forState:UIControlStateNormal];
		});
	});
}

/// The carousel and grid rows are ordinary grouped cells: their plate is the
/// theme's card role, not the table's black background. It has to be repainted
/// here as well as in the cell factory because the cell is reused after a
/// theme change.
static void TGStyleThemeCardsCell(UITableViewCell *cell) {
	if (!cell)
		return;
	UIColor *background = [[TGTheme shared] cardBackgroundColour];
	cell.backgroundColor = background;
	cell.contentView.backgroundColor = background;
	if (cell.backgroundView)
		cell.backgroundView.backgroundColor = background;
}

@interface TGThemeCardsRowCell ()
@property (nonatomic, strong) NSDictionary *row;
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) NSArray *themes;
@property (nonatomic, strong) NSArray *buttons;
@property (nonatomic, strong) NSArray *labels;
@property (nonatomic, copy) NSString *currentId;
@property (nonatomic, assign) BOOL showsNames;
@property (nonatomic, copy) void (^selectBlock)(NSString *themeId);
@end

@implementation TGThemeCardsRowCell

+ (CGFloat)heightForRow:(NSDictionary *)row inTableView:(UITableView *)tableView {
	(void)row;
	(void)tableView;
	return TGMetricThemeCardRow;
}

+ (instancetype)cellForTableView:(UITableView *)tableView
							 row:(NSDictionary *)row {
	static NSString *reuse = @"TGThemeCardsRowCell";
	TGThemeCardsRowCell *cell = [tableView dequeueReusableCellWithIdentifier:reuse];
	if (!cell)
		cell = [[TGThemeCardsRowCell alloc]
				initWithStyle:UITableViewCellStyleDefault reuseIdentifier:reuse];
	[cell configureWithRow:row];
	return cell;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style
			   reuseIdentifier:(NSString *)reuseIdentifier {
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (!self)
		return nil;
	self.selectionStyle = UITableViewCellSelectionStyleNone;
	_scroll = [[UIScrollView alloc] init];
	_scroll.showsHorizontalScrollIndicator = NO;
	_scroll.showsVerticalScrollIndicator = NO;
	_scroll.alwaysBounceHorizontal = YES;
	[self.contentView addSubview:_scroll];
	TGStyleThemeCardsCell(self);
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(showCards)
			name:TGThemePicturesChangedNotification object:nil];
	return self;
}

- (void)prepareForReuse {
	[super prepareForReuse];
	self.row = nil;
	self.themes = nil;
	self.buttons = nil;
	self.labels = nil;
	self.currentId = nil;
	self.selectBlock = nil;
	for (UIView *view in [self.scroll.subviews copy])
		[view removeFromSuperview];
}

- (void)configureWithRow:(NSDictionary *)row {
	self.row = row;
	self.selectBlock = row[TGRowThemeTap];
	[self applyTheme];
}

- (void)setThemes:(NSArray *)themes currentThemeId:(NSString *)currentId {
	TGStyleThemeCardsCell(self);
	self.themes = [themes copy] ?: @[];
	self.currentId = [currentId copy];
	for (UIView *view in [self.scroll.subviews copy])
		[view removeFromSuperview];
	NSMutableArray *labels = [NSMutableArray array];
	NSMutableArray *buttons = [NSMutableArray array];
	for (NSUInteger i = 0; i < self.themes.count; i++){
		NSDictionary *entry = self.themes[i];
		BOOL selected = [entry[@"id"] isEqualToString:self.currentId];
		UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
		button.tag = (NSInteger)i;
		// The carousel never writes a name inside a card: official
		// ThemeCarouselItem marks each card with its glyph alone, and Classic
		// was the one captioned card. Named rows put labels under every card.
		[button addTarget:self action:@selector(cardTapped:)
		 forControlEvents:UIControlEventTouchUpInside];
		[self.scroll addSubview:button];
		[buttons addObject:button];
		if (self.showsNames){
			UILabel *label = [[UILabel alloc] init];
			label.text = TGSettingsThemeDisplayName(entry);
			label.font = TGFontMicro();
			label.textAlignment = NSTextAlignmentCenter;
			label.textColor = selected ? [[TGTheme shared] accentColour]
					: [[TGTheme shared] primaryTextColour];
			label.backgroundColor = [UIColor clearColor];
			[self.scroll addSubview:label];
			[labels addObject:label];
		}
	}
	self.buttons = buttons;
	self.labels = labels;
	[self showCards];
	[self setNeedsLayout];
}

- (void)showCards {
	[self.buttons enumerateObjectsUsingBlock:^(UIButton *button, NSUInteger i, BOOL *stop){
		NSDictionary *entry = self.themes[i];
		TGAppearanceShowThemeCard(button, entry, [entry[@"id"] isEqualToString:self.currentId],
				CGSizeMake(TGMetricThemeCardW, TGMetricThemeCardH), NO);
	}];
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)cardTapped:(UIButton *)button {
	if (button.tag < 0 || button.tag >= (NSInteger)self.themes.count)
		return;
	NSDictionary *entry = self.themes[(NSUInteger)button.tag];
	if (self.selectBlock)
		self.selectBlock(entry[@"id"]);
}

- (void)applyTheme {
	if (!self.row)
		return;
	self.showsNames = [self.row[TGRowThemeNames] boolValue];
	[self setThemes:self.row[TGRowThemes]
		currentThemeId:self.row[TGRowCurrentTheme]];
	TGStyleThemeCardsCell(self);
}

- (void)layoutSubviews {
	[super layoutSubviews];
	self.scroll.frame = self.contentView.bounds;
	CGFloat x = TGMetricPadMedium;
	CGFloat cardY = self.showsNames ? TGMetricPad
			: TGCenteredOrigin(CGRectGetHeight(self.contentView.bounds),
					TGMetricThemeCardH);
	for (NSUInteger i = 0; i < self.buttons.count; i++){
		UIView *view = self.buttons[i];
		view.frame = CGRectMake(x, cardY, TGMetricThemeCardW, TGMetricThemeCardH);
		if (self.showsNames && i < self.labels.count){
			UILabel *label = self.labels[i];
			label.frame = CGRectMake(x, CGRectGetMaxY(view.frame) + TGMetricPadTiny,
					TGMetricThemeCardW, TGMetricThemeCardNameH);
		}
		x += TGMetricThemeCardW + TGMetricPad;
	}
	self.scroll.contentSize = CGSizeMake(x, CGRectGetHeight(self.contentView.bounds));
}

@end

// vim:ft=objc
