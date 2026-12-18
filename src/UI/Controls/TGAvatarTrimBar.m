#import "TGAvatarTrimBar.h"
#import "TGStyle.h"
#import "TGTheme.h"

static const NSInteger kFrames = 8;
static const CGFloat kHandle = 12.0f;

@interface TGAvatarTrimBar ()
@property (nonatomic, strong) AVAsset *asset;
@property (nonatomic, strong) AVAssetImageGenerator *generator;
@property (nonatomic, strong) UIView *strip;
@property (nonatomic, strong) UIView *before;
@property (nonatomic, strong) UIView *after;
@property (nonatomic, strong) UIView *frameView;
@property (nonatomic, strong) UIView *left;
@property (nonatomic, strong) UIView *right;
@property (nonatomic, strong) UIView *cover;
@property (nonatomic, assign) NSTimeInterval duration;
@property (nonatomic, assign) NSTimeInterval longest;
@property (nonatomic, assign) TGTrimPart part;
@end

@implementation TGAvatarTrimBar

+ (CGFloat)height {
	return TGMetricRow;
}

- (UIView *)plainView:(UIColor *)colour {
	UIView *view = [[UIView alloc] initWithFrame:CGRectZero];
	view.backgroundColor = colour;
	view.userInteractionEnabled = NO;
	[self addSubview:view];
	return view;
}

- (instancetype)initWithAsset:(AVAsset *)asset longest:(NSTimeInterval)longest {
	if (!(self = [super initWithFrame:CGRectZero]))
		return nil;
	TGTheme *theme = [TGTheme shared];
	_asset = asset;
	_longest = longest;
	_duration = CMTimeGetSeconds(asset.duration);
	_trim = TGTrimWhole(_duration, longest);
	_strip = [self plainView:[theme mediaOverlayColour]];
	_strip.clipsToBounds = YES;
	for (NSInteger i = 0; i < kFrames; i++){
		UIImageView *frame = [[UIImageView alloc] initWithFrame:CGRectZero];
		frame.contentMode = UIViewContentModeScaleAspectFill;
		frame.clipsToBounds = YES;
		[_strip addSubview:frame];
	}
	_before = [self plainView:[theme holdDimColour]];
	_after = [self plainView:[theme holdDimColour]];
	_frameView = [self plainView:[UIColor clearColor]];
	_frameView.layer.borderWidth = TGMetricBorderThick;
	_frameView.layer.borderColor = [theme accentColour].CGColor;
	_left = [self plainView:[theme accentColour]];
	_right = [self plainView:[theme accentColour]];
	for (UIView *handle in @[_left, _right]){
		handle.layer.cornerRadius = TGMetricCornerSmall;
		UIView *grip = [[UIView alloc] initWithFrame:CGRectMake(TGCenteredOrigin(kHandle, TGMetricBorderThick),
				TGCenteredOrigin(self.class.height, TGMetricPadLarge), TGMetricBorderThick, TGMetricPadLarge)];
		grip.backgroundColor = [theme onAccentColour];
		[handle addSubview:grip];
	}
	_cover = [self plainView:[theme onMediaColour]];
	_cover.layer.cornerRadius = TGCornerCapsule(TGMetricPadSmall);
	UILongPressGestureRecognizer *drag = [[UILongPressGestureRecognizer alloc]
			initWithTarget:self action:@selector(drag:)];
	drag.minimumPressDuration = 0;   // a tap puts the cover there too
	[self addGestureRecognizer:drag];
	[self loadFrames];
	return self;
}

- (void)dealloc {
	[_generator cancelAllCGImageGeneration];
}

- (void)loadFrames {
	self.generator = [AVAssetImageGenerator assetImageGeneratorWithAsset:self.asset];
	self.generator.appliesPreferredTrackTransform = YES;
	CGFloat side = self.class.height * [UIScreen mainScreen].scale;
	self.generator.maximumSize = CGSizeMake(TGDoubled(side), TGDoubled(side));
	NSMutableArray *times = [NSMutableArray array];
	for (NSInteger i = 0; i < kFrames; i++)
		[times addObject:[NSValue valueWithCMTime:CMTimeMakeWithSeconds(
				self.duration * (i + 0.5) / kFrames, 600)]];
	NSArray *views = self.strip.subviews;
	__block NSUInteger next = 0;   // the handler is called in the times' order
	[self.generator generateCGImagesAsynchronouslyForTimes:times completionHandler:
			^(CMTime asked, CGImageRef image, CMTime actual, AVAssetImageGeneratorResult result, NSError *error){
		NSUInteger index = next++;
		UIImage *picture = image ? [UIImage imageWithCGImage:image] : nil;
		if (picture && index < views.count)
			dispatch_async(dispatch_get_main_queue(), ^{ [views[index] setImage:picture]; });
	}];
}

/// The handles stand outside the frames they cut at.
- (CGFloat)track {
	return MAX(1, self.bounds.size.width - TGDoubled(kHandle));
}

- (CGFloat)xAt:(NSTimeInterval)time {
	return kHandle + (self.duration > 0 ? (CGFloat)(time / self.duration) : 0) * [self track];
}

- (void)layoutSubviews {
	[super layoutSubviews];
	CGFloat height = self.bounds.size.height, width = self.bounds.size.width;
	self.strip.frame = CGRectMake(kHandle, 0, [self track], height);
	CGFloat step = [self track] / kFrames;
	[self.strip.subviews enumerateObjectsUsingBlock:^(UIView *frame, NSUInteger i, BOOL *stop){
		frame.frame = CGRectMake(step * i, 0, ceilf(step), height);
	}];
	CGFloat from = [self xAt:self.trim.start], to = [self xAt:self.trim.end];
	self.before.frame = CGRectMake(kHandle, 0, MAX(0, from - kHandle), height);
	self.after.frame = CGRectMake(to, 0, MAX(0, width - kHandle - to), height);
	self.frameView.frame = CGRectMake(from - kHandle, 0, to - from + TGDoubled(kHandle), height);
	self.left.frame = CGRectMake(from - kHandle, 0, kHandle, height);
	self.right.frame = CGRectMake(to, 0, kHandle, height);
	CGFloat cover = MAX(from, MIN([self xAt:self.trim.cover] - TGHalf(TGMetricPadSmall), to - TGMetricPadSmall));
	self.cover.frame = CGRectMake(cover, 0, TGMetricPadSmall, height);
}

- (void)drag:(UIGestureRecognizer *)drag {
	CGFloat x = [drag locationInView:self].x;
	if (drag.state == UIGestureRecognizerStateBegan){
		CGFloat reach = TGHalf(TGMetricRow);
		CGFloat toLeft = fabs(x - CGRectGetMidX(self.left.frame));
		CGFloat toRight = fabs(x - CGRectGetMidX(self.right.frame));
		self.part = MIN(toLeft, toRight) > reach ? TGTrimCover : toLeft < toRight ? TGTrimStart : TGTrimEnd;
	}
	NSTimeInterval time = (x - kHandle) / [self track] * self.duration;
	_trim = TGTrimDragged(_trim, self.part, time, self.duration, self.longest);
	[self setNeedsLayout];
	if (self.dragged)
		self.dragged(self.part, self.part == TGTrimStart ? _trim.start
				: self.part == TGTrimEnd ? _trim.end : _trim.cover,
				drag.state >= UIGestureRecognizerStateEnded);
}

@end
