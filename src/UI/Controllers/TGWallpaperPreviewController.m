//
// TGWallpaperPreviewController.m
//
// The blur is the chat's own (TGWallpaperWithEffects), worked out off the main
// thread each time an option changes, so what the preview shows is what the
// chat will draw. Motion is UIKit's parallax and exists from iOS 7; on iOS 6
// the option is still offered, because Telegram stores it for the other
// devices of the account.
//
#import "TGWallpaperPreviewController.h"
#import "TGBarItem.h"
#import "TGButton.h"
#import "TGChatThemeStore.h"
#import "TGControls.h"
#import "TGLocalization.h"
#import "TGPresent.h"
#import "TGSlider.h"
#import "TGStyle.h"
#import "TGTheme.h"

static const CGFloat kMotionReach = TGMetricWallpaperMotion;
static const CGFloat kBubbleWidthShare = 0.72f;

@interface TGWallpaperPreviewController () <UIScrollViewDelegate>
@property (nonatomic, strong) UIScrollView *cropScroll;
@property (nonatomic, strong) UIImageView *picture;
@property (nonatomic, strong) UIView *topBubble;
@property (nonatomic, strong) UIView *bottomBubble;
@property (nonatomic, strong) UIButton *blurPill;
@property (nonatomic, strong) UIButton *motionPill;
@property (nonatomic, strong) TGSlider *slider;
@property (nonatomic, strong) NSMutableArray *buttons;
@property (nonatomic, assign) NSUInteger generation;
@end

@implementation TGWallpaperPreviewController

- (instancetype)initWithImage:(UIImage *)image {
	if ((self = [super init])){
		_image = image;
		_offersBlur = YES;
		_offersMotion = YES;
		_actionTitles = @[TGLocalized(@"Set")];
		_topText = TGLocalized(@"Press Set to apply the background");
		_bottomText = TGLocalized(@"Enjoy the view");
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = TGLocalized(@"Background Preview");
	self.view.backgroundColor = [[TGTheme shared] chatBackgroundColour];
	self.view.clipsToBounds = YES;
	self.navigationItem.leftBarButtonItem = [TGBarItem itemWithRole:TGBarRoleCancel
			target:self action:@selector(cancel)];

	self.cropScroll = [[UIScrollView alloc] initWithFrame:CGRectInset(self.view.bounds, -kMotionReach, -kMotionReach)];
	self.cropScroll.delegate = self;
	self.cropScroll.minimumZoomScale = 1.0f;
	self.cropScroll.maximumZoomScale = 3.0f;
	self.cropScroll.showsHorizontalScrollIndicator = NO;
	self.cropScroll.showsVerticalScrollIndicator = NO;
	self.cropScroll.bouncesZoom = YES;
	self.cropScroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	[self.view addSubview:self.cropScroll];

	self.picture = [[UIImageView alloc] initWithFrame:self.cropScroll.bounds];
	self.picture.contentMode = UIViewContentModeScaleAspectFill;
	self.picture.clipsToBounds = YES;
	self.picture.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	[self.cropScroll addSubview:self.picture];

	self.topBubble = [self bubbleWithText:self.topText mine:NO];
	self.bottomBubble = [self bubbleWithText:self.bottomText mine:YES];
	[self.view addSubview:self.topBubble];
	[self.view addSubview:self.bottomBubble];

	UIFont *font = TGFontCaptionStrong();
	if (self.offersBlur){
		self.blurPill = TGPillButton(TGLocalized(@"Blurred"), font, CGRectZero, self.blurred,
				self, @selector(toggleBlur));
		[self.view addSubview:self.blurPill];
	}
	if (self.offersMotion){
		self.motionPill = TGPillButton(TGLocalized(@"Motion"), font, CGRectZero, self.moving,
				self, @selector(toggleMotion));
		[self.view addSubview:self.motionPill];
	}

	if (self.showsDimming){
		self.slider = [[TGSlider alloc] initWithFrame:CGRectZero];
		self.slider.minimumValue = 0;
		self.slider.maximumValue = 100;
		self.slider.value = (float)self.dimming;
		[self.slider addTarget:self action:@selector(dimmingChanged) forControlEvents:UIControlEventValueChanged];
		[self.view addSubview:self.slider];
	}

	self.buttons = [NSMutableArray array];
	for (NSUInteger i = 0; i < self.actionTitles.count; i++){
		TGButton *button = [TGButton buttonWithTitle:self.actionTitles[i]
				variant:(i == 0 ? TGButtonVariantPrimary : TGButtonVariantSecondary) size:TGButtonSizeLarge];
		button.tag = (NSInteger)i;
		[button addTarget:self action:@selector(actionTapped:) forControlEvents:UIControlEventTouchUpInside];
		[self.view addSubview:button];
		[self.buttons addObject:button];
	}
	[self applyMotion];
	[self redraw];
}

- (UIView *)bubbleWithText:(NSString *)text mine:(BOOL)mine {
	TGTheme *theme = [TGTheme shared];
	UIView *bubble = [[UIView alloc] initWithFrame:CGRectZero];
	bubble.backgroundColor = mine ? [theme bubbleMineColour] : [theme bubbleTheirsColour];
	bubble.layer.cornerRadius = TGMetricCornerBubbleSkeuo;
	bubble.layer.borderWidth = TGMetricHairline;
	bubble.layer.borderColor = [theme bubbleBorderColour].CGColor;
	UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
	label.text = text;
	label.font = TGFontBody();
	label.numberOfLines = 0;
	label.backgroundColor = [UIColor clearColor];
	label.textColor = mine ? [theme bubbleMineTextColour] : [theme bubbleTheirsTextColour];
	label.tag = 1;
	[bubble addSubview:label];
	return bubble;
}

- (void)layoutBubble:(UIView *)bubble top:(CGFloat)top mine:(BOOL)mine {
	CGFloat width = self.view.bounds.size.width;
	UILabel *label = (UILabel *)[bubble viewWithTag:1];
	CGFloat maxText = floorf(width * kBubbleWidthShare) - TGDoubled(TGMetricBubblePadH);
	CGSize text = [label sizeThatFits:CGSizeMake(maxText, CGFLOAT_MAX)];
	CGSize size = CGSizeMake(ceilf(text.width) + TGDoubled(TGMetricBubblePadH),
			ceilf(text.height) + TGDoubled(TGMetricBubblePadV));
	CGFloat x = mine ? width - TGMetricPad - size.width : TGMetricPad;
	bubble.frame = CGRectMake(x, top, size.width, size.height);
	label.frame = CGRectMake(TGMetricBubblePadH, TGMetricBubblePadV, ceilf(text.width), ceilf(text.height));
}

- (void)viewWillLayoutSubviews {
	[super viewWillLayoutSubviews];
	CGSize size = self.view.bounds.size;
	[self layoutBubble:self.topBubble top:TGMetricPadLarge mine:NO];
	[self layoutBubble:self.bottomBubble top:CGRectGetMaxY(self.topBubble.frame) + TGMetricPad mine:YES];

	CGFloat y = size.height - TGMetricPadLarge;
	CGFloat buttonWidth = size.width - TGDoubled(TGMetricPadLarge);
	for (NSInteger i = (NSInteger)self.buttons.count - 1; i >= 0; i--){
		y -= TGMetricButtonLargeH;
		[self.buttons[(NSUInteger)i] setFrame:CGRectMake(TGMetricPadLarge, y, buttonWidth, TGMetricButtonLargeH)];
		y -= TGMetricPad;
	}
	// The pills sit side by side, centred, above the buttons.
	NSMutableArray *pills = [NSMutableArray array];
	if (self.blurPill) [pills addObject:self.blurPill];
	if (self.motionPill) [pills addObject:self.motionPill];
	CGFloat pillHeight = TGMetricButtonSmallH;
	if (pills.count)
		y -= pillHeight + TGMetricPad;
	CGFloat total = 0;
	for (UIButton *pill in pills)
		total += [pill sizeThatFits:CGSizeMake(size.width, pillHeight)].width + TGDoubled(TGMetricPadLarge);
	total += TGMetricPad * (CGFloat)(pills.count - 1);
	CGFloat x = TGCenteredOrigin(size.width, total);
	for (UIButton *pill in pills){
		CGFloat w = [pill sizeThatFits:CGSizeMake(size.width, pillHeight)].width + TGDoubled(TGMetricPadLarge);
		pill.frame = CGRectMake(x, y, w, pillHeight);
		x += w + TGMetricPad;
	}
	if (self.slider){
		y -= TGMetricRow;
		self.slider.frame = CGRectMake(TGMetricPadLarge, y, buttonWidth, TGMetricRow);
	}
}

#pragma mark - options

- (void)toggleBlur {
	self.blurred = !self.blurred;
	TGPillPaint(self.blurPill, self.blurred);
	[self redraw];
}

- (void)toggleMotion {
	self.moving = !self.moving;
	TGPillPaint(self.motionPill, self.moving);
	[self applyMotion];
}

- (void)dimmingChanged {
	NSInteger value = (NSInteger)lroundf(self.slider.value);
	if (value == self.dimming)
		return;
	self.dimming = value;
	[self redraw];
}

- (void)setImage:(UIImage *)image {
	_image = image;
	if (self.isViewLoaded)
		[self redraw];
}

/// The picture with the chosen blur and dimming, worked out on a queue: the
/// box blur takes ~50 ms on an A4, too long for a slider drag on the main
/// thread. Only the newest answer is drawn.
- (void)redraw {
	UIImage *source = self.image;
	BOOL blurred = self.offersBlur && self.blurred;
	NSInteger dim = self.showsDimming ? self.dimming : 0;
	NSUInteger generation = ++self.generation;
	if (!source || (!blurred && dim <= 0)){
		self.picture.image = source;
		return;
	}
	__weak typeof(self) weakSelf = self;
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		UIImage *drawn = TGWallpaperWithEffects(source, blurred, dim);
		dispatch_async(dispatch_get_main_queue(), ^{
			if (weakSelf.generation == generation)
				weakSelf.picture.image = drawn;
		});
	});
}

- (void)applyMotion {
	Class effectClass = NSClassFromString(@"UIInterpolatingMotionEffect");
	if (!effectClass || ![self.picture respondsToSelector:@selector(addMotionEffect:)])
		return;
	for (id effect in [self.picture.motionEffects copy])
		[self.picture removeMotionEffect:effect];
	if (!self.moving)
		return;
	UIInterpolatingMotionEffect *horizontal = [[effectClass alloc] initWithKeyPath:@"center.x"
			type:UIInterpolatingMotionEffectTypeTiltAlongHorizontalAxis];
	horizontal.minimumRelativeValue = @(-kMotionReach);
	horizontal.maximumRelativeValue = @(kMotionReach);
	UIInterpolatingMotionEffect *vertical = [[effectClass alloc] initWithKeyPath:@"center.y"
			type:UIInterpolatingMotionEffectTypeTiltAlongVerticalAxis];
	vertical.minimumRelativeValue = @(-kMotionReach);
	vertical.maximumRelativeValue = @(kMotionReach);
	[self.picture addMotionEffect:horizontal];
	[self.picture addMotionEffect:vertical];
}

#pragma mark - actions

- (void)setBusy:(BOOL)busy {
	for (TGButton *button in self.buttons)
		button.enabled = !busy;
}

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView {
	(void)scrollView;
	return self.picture;
}

- (UIImage *)croppedImageIfZoomed {
	if (!self.image || !self.cropScroll)
		return self.image;
	BOOL zoomed = self.cropScroll.zoomScale > 1.01f ||
			fabs(self.cropScroll.contentOffset.x) > 1.0f ||
			fabs(self.cropScroll.contentOffset.y) > 1.0f;
	if (!zoomed)
		return self.image;
	CGSize size = self.cropScroll.bounds.size;
	if (size.width <= 0 || size.height <= 0)
		return self.image;
	UIGraphicsBeginImageContextWithOptions(size, YES, 0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	CGContextTranslateCTM(ctx, -self.cropScroll.contentOffset.x, -self.cropScroll.contentOffset.y);
	[self.cropScroll.layer renderInContext:ctx];
	UIImage *cropped = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return cropped ?: self.image;
}

- (void)actionTapped:(UIButton *)button {
	UIImage *cropped = [self croppedImageIfZoomed];
	if (cropped && cropped != self.image)
		self.image = cropped;
	if (self.onAction)
		self.onAction(self, button.tag);
}

- (void)cancel {
	[TGPresent dismissModal:self];
}

- (void)dealloc {
	_cropScroll.delegate = nil;
}

@end
