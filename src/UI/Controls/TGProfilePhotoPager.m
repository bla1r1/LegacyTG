#import "TGProfilePhotoPager.h"
#import "TGTheme.h"
#import "TGStyle.h"

static const CGFloat kPagerMaxHeight = 414.0f;   // an iPhone 6 Plus across
static const CGFloat kPagerEdge = 0.2f;          // the fifth that turns a page
static const CGFloat kPagerShade = 0.55f;

/// Dark to clear, 1 pt wide and stretched: the name and the bars stay readable
/// over any photo without a live gradient layer.
static UIImage *TGPagerShade(CGFloat height, BOOL darkAtTop) {
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(1, height), NO, 0);
	CGContextRef context = UIGraphicsGetCurrentContext();
	UIColor *black = [UIColor blackColor];
	NSArray *colours = @[(id)[black colorWithAlphaComponent:(darkAtTop ? kPagerShade : 0)].CGColor,
			(id)[black colorWithAlphaComponent:(darkAtTop ? 0 : kPagerShade)].CGColor];
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colours, NULL);
	CGContextDrawLinearGradient(context, gradient, CGPointZero, CGPointMake(0, height), 0);
	CGGradientRelease(gradient);
	CGColorSpaceRelease(space);
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

@interface TGProfilePhotoPager () <UIScrollViewDelegate>
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UIImageView *topShade;
@property (nonatomic, strong) UIImageView *bottomShade;
@property (nonatomic, strong) NSMutableDictionary *pictures;   // page -> UIImageView
@property (nonatomic, strong) NSArray *bars;
@property (nonatomic, assign, readwrite) NSInteger page;
@end

@implementation TGProfilePhotoPager

+ (CGFloat)heightForWidth:(CGFloat)width {
	return MIN(width, kPagerMaxHeight);
}

+ (void)animate:(void (^)(void))changes {
	[UIView animateWithDuration:TGAnimationDurationNormal animations:changes];
}

- (instancetype)initWithFrame:(CGRect)frame {
	if (!(self = [super initWithFrame:frame]))
		return nil;
	_count = 1;
	_pictures = [NSMutableDictionary dictionary];
	self.clipsToBounds = YES;
	self.backgroundColor = [[TGTheme shared] secondaryTextColour];
	_scroll = [[UIScrollView alloc] initWithFrame:self.bounds];
	_scroll.pagingEnabled = YES;
	_scroll.showsHorizontalScrollIndicator = NO;
	_scroll.scrollsToTop = NO;
	_scroll.delegate = self;
	[_scroll addGestureRecognizer:[[UITapGestureRecognizer alloc]
			initWithTarget:self action:@selector(tapped:)]];
	[self addSubview:_scroll];
	_topShade = [[UIImageView alloc] initWithImage:TGPagerShade(TGMetricRow, YES)];
	_bottomShade = [[UIImageView alloc] initWithImage:TGPagerShade(TGMetricProfileAvatar, NO)];
	[self addSubview:_topShade];
	[self addSubview:_bottomShade];
	return self;
}

- (void)setCount:(NSInteger)count {
	_count = MAX(count, 1);
	_page = MIN(_page, _count - 1);
	for (UIView *bar in self.bars)
		[bar removeFromSuperview];
	NSMutableArray *bars = [NSMutableArray array];
	for (NSInteger i = 0; _count > 1 && i < _count; i++){
		UIView *bar = [[UIView alloc] initWithFrame:CGRectZero];
		bar.backgroundColor = [[TGTheme shared] onMediaColour];
		bar.userInteractionEnabled = NO;
		[self addSubview:bar];
		[bars addObject:bar];
	}
	self.bars = bars;
	[self setNeedsLayout];
}

- (void)reload {
	for (UIView *picture in self.pictures.allValues)
		[picture removeFromSuperview];
	[self.pictures removeAllObjects];
	[self setNeedsLayout];
}

- (void)layoutSubviews {
	[super layoutSubviews];
	CGSize size = self.bounds.size;
	if (size.width <= 0)
		return;
	BOOL resized = !CGSizeEqualToSize(self.scroll.bounds.size, size);
	NSInteger page = self.page;
	self.scroll.frame = self.bounds;
	self.scroll.contentSize = CGSizeMake(size.width * self.count, size.height);
	if (resized)
		self.scroll.contentOffset = CGPointMake(size.width * page, 0);
	self.topShade.frame = CGRectMake(0, 0, size.width, TGMetricRow);
	self.bottomShade.frame = CGRectMake(0, size.height - TGMetricProfileAvatar,
			size.width, TGMetricProfileAvatar);
	CGFloat gap = self.bars.count > 20 ? TGMetricHairline : TGMetricPadTiny;
	CGFloat room = size.width - TGDoubled(TGMetricPad) - gap * (self.bars.count - 1.0f);
	CGFloat barWidth = self.bars.count ? room / self.bars.count : 0;
	for (NSUInteger i = 0; i < self.bars.count; i++)
		[self.bars[i] setFrame:CGRectMake(TGMetricPad + i * (barWidth + gap), TGMetricPad,
				barWidth, TGMetricBorderThick)];
	[self showPages];
}

/// The visible page and its neighbours carry pictures, nothing else does.
- (void)showPages {
	for (NSUInteger i = 0; i < self.bars.count; i++)
		[self.bars[i] setAlpha:((NSInteger)i == self.page ? 1.0f : TGAlphaDisabled)];
	for (NSNumber *key in self.pictures.allKeys)
		if (ABS(key.integerValue - self.page) > 1){
			[self.pictures[key] removeFromSuperview];
			[self.pictures removeObjectForKey:key];
		}
	CGSize size = self.bounds.size;
	for (NSInteger i = MAX(0, self.page - 1); i <= MIN(self.count - 1, self.page + 1); i++){
		UIImageView *picture = self.pictures[@(i)];
		if (!picture){
			picture = [[UIImageView alloc] initWithFrame:CGRectZero];
			picture.contentMode = UIViewContentModeScaleAspectFill;
			picture.clipsToBounds = YES;
			picture.image = i == 0 ? self.placeholder : nil;
			self.pictures[@(i)] = picture;
			[self.scroll addSubview:picture];
			__weak UIImageView *weakPicture = picture;
			if (self.loadImage)
				self.loadImage(i, ^(UIImage *image){
					if (image)
						weakPicture.image = image;
				});
		}
		picture.frame = CGRectMake(i * size.width, 0, size.width, size.height);
	}
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
	CGFloat width = scrollView.bounds.size.width;
	if (width <= 0 || (!scrollView.dragging && !scrollView.decelerating))
		return;
	[self movedToPage:(NSInteger)floorf(scrollView.contentOffset.x / width + 0.5f)];
}

- (void)movedToPage:(NSInteger)page {
	page = MAX(0, MIN(page, self.count - 1));
	if (page == self.page)
		return;
	self.page = page;
	[self showPages];
}

- (void)tapped:(UITapGestureRecognizer *)tap {
	CGFloat width = self.bounds.size.width;
	CGFloat x = [tap locationInView:self].x;
	NSInteger step = self.count < 2 ? 0 : x < width * kPagerEdge ? -1
			: x > width * (1.0f - kPagerEdge) ? 1 : 0;
	if (!step){
		if (self.onOpen)
			self.onOpen(self.page);
		return;
	}
	// Past the last photo is the first one again, as official turns them.
	[self movedToPage:(self.page + step + self.count) % self.count];
	[self.scroll setContentOffset:CGPointMake(width * self.page, 0) animated:NO];
}

- (void)dealloc {
	_scroll.delegate = nil;
}

@end
