#import "TGInstantEmbeds.h"
#import "TGIcons.h"
#import "TGInstantTable.h"
#import "TGLabel.h"
#import "TGMediaStore.h"
#import "TGStyle.h"
#import "TGTextRender.h"
#import "TGTheme.h"
#import <QuartzCore/QuartzCore.h>

// Official InstantPageTableItem: 14 pt beside a cell's words, 12 above and
// below; a compact table keeps half.
static const CGFloat kTablePadX = 14.0f;
static const CGFloat kTablePadY = 12.0f;
static const CGFloat kTableTile = 512.0f;
static const CGFloat kNoLimit = 10000.0f;

@implementation TGInstantEmbed
- (NSString *)actionAtPoint:(CGPoint)point { return nil; }
- (void)setNear:(BOOL)near {}
@end

#pragma mark - pictures

/// A file's picture no larger than it is shown, decoded off the main thread.
@interface TGInstantPictureView : TGInstantEmbed
@property (nonatomic, strong) UIImageView *picture;
@property (nonatomic, strong) NSNumber *fileId;
@property (nonatomic, copy) NSString *action;
@property (nonatomic, assign) BOOL near;
@end

@implementation TGInstantPictureView

- (NSString *)actionAtPoint:(CGPoint)point {
	return self.action;
}

- (void)setNear:(BOOL)near {
	if (near == _near || ![self.fileId isKindOfClass:NSNumber.class])
		return;
	_near = near;
	if (!near) {
		self.picture.image = nil;
		return;
	}
	CGSize size = self.picture.bounds.size;
	__weak typeof(self) weakSelf = self;
	[[TGMediaStore shared] downloadFile:self.fileId.integerValue completion:^(NSString *path){
		if (!path.length || !weakSelf.near)
			return;
		dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
			UIImage *image = [UIImage imageWithContentsOfFile:path];
			if (!image)
				return;
			UIGraphicsBeginImageContextWithOptions(size, YES, 0);
			CGFloat scale = MAX(size.width / image.size.width, size.height / image.size.height);
			CGSize drawn = CGSizeApplyAffineTransform(image.size, CGAffineTransformMakeScale(scale, scale));
			[image drawInRect:(CGRect){{TGHalf(size.width - drawn.width), TGHalf(size.height - drawn.height)}, drawn}];
			UIImage *shown = UIGraphicsGetImageFromCurrentImageContext();
			UIGraphicsEndImageContext();
			dispatch_async(dispatch_get_main_queue(), ^{
				if (weakSelf.near)
					weakSelf.picture.image = shown;
			});
		});
	}];
}

@end

static TGInstantPictureView *TGInstantPictureMake(CGRect frame, NSNumber *fileId, CGRect picture) {
	TGInstantPictureView *view = [[TGInstantPictureView alloc] initWithFrame:frame];
	view.fileId = fileId;
	view.picture = [[UIImageView alloc] initWithFrame:picture];
	view.picture.backgroundColor = [[TGTheme shared] cardBackgroundColour];
	view.picture.clipsToBounds = YES;
	[view addSubview:view.picture];
	return view;
}

TGInstantEmbed *TGInstantPicture(NSDictionary *item, CGFloat width, NSString *action) {
	CGFloat w = [item[@"mediaWidth"] floatValue], h = [item[@"mediaHeight"] floatValue];
	// A picture is as wide as the page and never taller than it is wide twice.
	CGFloat height = w > 0 && h > 0 ? MIN(floorf(width * h / w), TGDoubled(width)) : TGHalf(width);
	CGRect frame = {CGPointZero, {width, height}};
	TGInstantPictureView *view = TGInstantPictureMake(frame, item[@"photoId"], frame);
	view.action = action;
	if (![item[@"kind"] isEqualToString:@"messagePhoto"]) {
		UIImageView *play = [[UIImageView alloc] initWithImage:[TGIcons play]];
		play.center = view.picture.center;
		[view addSubview:play];
	}
	return view;
}

TGInstantEmbed *TGInstantAuthor(NSNumber *photoId, NSString *name, NSString *date, CGFloat width) {
	CGFloat side = TGMetricListAvatar, x = photoId ? side + TGMetricPadLarge : 0;
	TGInstantPictureView *view = TGInstantPictureMake((CGRect){CGPointZero, {width, side}}, photoId,
			(CGRect){CGPointZero, {side, side}});
	view.picture.hidden = photoId == nil;
	view.picture.layer.cornerRadius = TGCornerCapsule(side);
	UILabel *title = TGLabelWith(TGLabelRowStrong, CGRectMake(x, 0, width - x, TGHalf(side)), name);
	[view addSubview:title];
	if (date.length)
		[view addSubview:TGLabelWith(TGLabelCaption, CGRectMake(x, TGHalf(side), width - x, TGHalf(side)), date)];
	else
		title.frame = CGRectMake(x, 0, width - x, side);
	return view;
}

#pragma mark - tables

/// Drawn in tiles: a long table is taller than the A4 takes in one texture.
@interface TGInstantTableCanvas : UIView
@property (nonatomic, copy) NSArray *cells;
@property (nonatomic, assign) BOOL bordered;
@property (nonatomic, assign) CGSize padding;
@property (nonatomic, strong) UIColor *fill;
@property (nonatomic, strong) UIColor *line;
@end

static CGRect TGCellFrame(NSDictionary *at) {
	return (CGRect){{[at[@"x"] floatValue], [at[@"y"] floatValue]}, {[at[@"w"] floatValue], [at[@"h"] floatValue]}};
}

/// Where a cell's words stand: the block is moved, its lines stay left.
static CGRect TGCellTextFrame(NSDictionary *at, CGSize padding) {
	CGRect frame = CGRectInset(TGCellFrame(at), padding.width, padding.height);
	CGSize size = [at[@"size"] CGSizeValue];
	NSString *align = at[@"cell"][@"align"][@"@type"], *valign = at[@"cell"][@"valign"][@"@type"];
	CGFloat spareX = MAX(0, frame.size.width - size.width), spareY = MAX(0, frame.size.height - size.height);
	if ([align isEqualToString:@"pageBlockHorizontalAlignmentCenter"])
		frame.origin.x += floorf(TGHalf(spareX));
	else if ([align isEqualToString:@"pageBlockHorizontalAlignmentRight"])
		frame.origin.x += spareX;
	if ([valign isEqualToString:@"pageBlockVerticalAlignmentMiddle"])
		frame.origin.y += floorf(TGHalf(spareY));
	else if ([valign isEqualToString:@"pageBlockVerticalAlignmentBottom"])
		frame.origin.y += spareY;
	frame.size = size;
	return frame;
}

@implementation TGInstantTableCanvas

+ (Class)layerClass {
	return [CATiledLayer class];
}

// Runs on CATiledLayer's own threads; everything it reads is set once.
- (void)drawRect:(CGRect)rect {
	CGContextRef context = UIGraphicsGetCurrentContext();
	for (NSDictionary *at in self.cells) {
		CGRect frame = TGCellFrame(at);
		if (!CGRectIntersectsRect(CGRectInset(frame, -TGMetricBorderThick, -TGMetricBorderThick), rect))
			continue;
		if ([at[@"filled"] boolValue]) {
			CGContextSetFillColorWithColor(context, self.fill.CGColor);
			CGContextFillRect(context, frame);
		}
		if (self.bordered) {
			CGContextSetStrokeColorWithColor(context, self.line.CGColor);
			CGContextStrokeRectWithWidth(context, frame, 1);
		}
		CGRect text = TGCellTextFrame(at, self.padding);
		CGImageRef image = TGTextRenderCreateImage(at[@"text"], text.size, [UIScreen mainScreen].scale);
		if (image) {
			[[UIImage imageWithCGImage:image scale:[UIScreen mainScreen].scale orientation:UIImageOrientationUp]
					drawAtPoint:text.origin];
			CGImageRelease(image);
		}
	}
}

@end

@interface TGInstantTableView : TGInstantEmbed
@property (nonatomic, strong) TGInstantTableCanvas *canvas;
@property (nonatomic, copy) NSString *actionAttribute;
@end

@implementation TGInstantTableView

- (NSString *)actionAtPoint:(CGPoint)point {
	point = [self convertPoint:point toView:self.canvas];
	for (NSDictionary *at in self.canvas.cells) {
		if (!CGRectContainsPoint(TGCellFrame(at), point))
			continue;
		CGRect frame = TGCellTextFrame(at, self.canvas.padding);
		NSUInteger index = TGTextRenderIndexAtPoint(at[@"text"], frame.size,
				CGPointMake(point.x - frame.origin.x, point.y - frame.origin.y));
		return index < [at[@"text"] length]
				? [at[@"text"] attribute:self.actionAttribute atIndex:index effectiveRange:NULL] : nil;
	}
	return nil;
}

@end

static CGSize TGInstantTextSize(NSAttributedString *text, CGFloat width) {
	CGSize size = [text boundingRectWithSize:CGSizeMake(width, kNoLimit)
			options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading context:nil].size;
	return CGSizeMake(ceilf(size.width), ceilf(size.height));
}

TGInstantEmbed *TGInstantTable(NSDictionary *block, CGFloat width,
		NSAttributedString *(^text)(NSDictionary *cell), NSString *actionAttribute) {
	BOOL compact = [block[@"is_compact"] boolValue];
	CGSize padding = CGSizeMake(compact ? TGHalf(kTablePadX) : kTablePadX, compact ? TGHalf(kTablePadY) : kTablePadY);
	CGSize total = CGSizeZero;
	CGSize (^measure)(NSDictionary *, CGFloat) = ^(NSDictionary *cell, CGFloat room){
		NSAttributedString *words = text(cell);
		if (room > 0)
			return words.length ? TGInstantTextSize(words, room) : CGSizeZero;
		CGFloat widest = 0;
		NSUInteger from = 0;
		for (NSString *word in [words.string componentsSeparatedByCharactersInSet:
				[NSCharacterSet whitespaceAndNewlineCharacterSet]]) {
			if (word.length)
				widest = MAX(widest, TGInstantTextSize([words attributedSubstringFromRange:
						NSMakeRange(from, word.length)], kNoLimit).width);
			from += word.length + 1;
		}
		return CGSizeMake(MIN(widest, width), 0);
	};
	NSArray *cells = TGInstantTableCells(block[@"cells"], [block[@"is_striped"] boolValue],
			width - TGMetricBorderThick, padding, measure, &total);
	if (!cells.count)
		return nil;
	for (NSMutableDictionary *at in cells) {
		at[@"text"] = text(at[@"cell"]);
		at[@"size"] = [NSValue valueWithCGSize:measure(at[@"cell"], MAX(1, [at[@"w"] floatValue] - TGDoubled(padding.width)))];
	}
	TGInstantTableView *view = [[TGInstantTableView alloc] initWithFrame:
			(CGRect){CGPointZero, {width, total.height + TGMetricBorderThick}}];
	view.actionAttribute = actionAttribute;
	TGInstantTableCanvas *canvas = [[TGInstantTableCanvas alloc] initWithFrame:
			(CGRect){{1, 1}, {total.width + 1, total.height + 1}}];
	((CATiledLayer *)canvas.layer).tileSize = (CGSize){kTableTile, kTableTile};
	canvas.backgroundColor = [[TGTheme shared] listBackgroundColour];
	canvas.fill = [[TGTheme shared] groupedBackgroundColour];
	canvas.line = [[TGTheme shared] separatorColour];
	canvas.bordered = [block[@"is_bordered"] boolValue];
	canvas.padding = padding;
	canvas.cells = cells;
	view.canvas = canvas;
	// Too wide for the page: it slides sideways, as official's does.
	UIScrollView *slider = [[UIScrollView alloc] initWithFrame:view.bounds];
	slider.contentSize = CGSizeMake(total.width + TGMetricBorderThick, view.bounds.size.height);
	slider.scrollEnabled = total.width > width;
	slider.scrollsToTop = NO;
	[slider addSubview:canvas];
	[view addSubview:slider];
	return view;
}
