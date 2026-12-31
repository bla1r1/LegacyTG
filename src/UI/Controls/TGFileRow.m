#import "TGFileRow.h"
#import "TGStyle.h"
#import "TGTheme.h"
#import "TGUIFormat.h"
#import "TGMessageLayout.h"
#import <QuartzCore/QuartzCore.h>

static const CGFloat kRingWidth = 2.0f;
static const CGFloat kRingMinimum = 0.04f;

@implementation TGFileRow {
	BOOL _hasPreview;
	UIColor *_accent;
	UIImageView *_disc;
	UILabel *_detail;
	CAShapeLayer *_ring;
}

- (instancetype)initWithFrame:(CGRect)frame name:(NSString *)name hasPreview:(BOOL)hasPreview
					   accent:(UIColor *)accent detail:(UIColor *)detail plate:(UIColor *)plate {
	if (!(self = [super initWithFrame:frame]))
		return nil;
	_hasPreview = hasPreview;
	_accent = accent;

	CGFloat side = TGFileRowHeight(hasPreview);
	if (hasPreview){
		_previewView = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, side, side)];
		_previewView.backgroundColor = plate;
		_previewView.contentMode = UIViewContentModeScaleAspectFill;
		_previewView.layer.cornerRadius = TGMetricCornerSmall;
		_previewView.clipsToBounds = YES;
		[self addSubview:_previewView];
	}
	_disc = [[UIImageView alloc] initWithFrame:CGRectMake(
			TGCenteredOrigin(side, TGMetricFileDisc), TGCenteredOrigin(side, TGMetricFileDisc),
			TGMetricFileDisc, TGMetricFileDisc)];
	[self addSubview:_disc];

	CGFloat x = TGFileRowTextX(hasPreview), width = frame.size.width - x;
	UIFont *font = TGFontBodyStrong();
	CGFloat nameH = TGMetricLineBody;
	BOOL twoLines = hasPreview &&
			[TGBoxUndrawable(name) sizeWithFont:font].width > width;
	if (twoLines)
		nameH += TGMetricLineBody;
	// Under a preview the clock has the last line of the bubble.
	CGFloat room = side - (hasPreview ? TGMetricStampHeight : TGMetricZero);
	CGFloat y = MAX(TGMetricZero, TGCenteredOrigin(room, nameH + TGMetricLineSubhead));

	UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(x, y, width, nameH)];
	// Clear, or iOS 6 paints the label's default white box.
	title.backgroundColor = [UIColor clearColor];
	title.font = font;
	title.textColor = accent;
	title.numberOfLines = twoLines ? 2 : 1;
	title.lineBreakMode = NSLineBreakByTruncatingMiddle;
	title.text = name;
	[self addSubview:title];

	_detail = [[UILabel alloc] initWithFrame:CGRectMake(x, y + nameH, width, TGMetricLineSubhead)];
	_detail.backgroundColor = [UIColor clearColor];
	_detail.font = TGFontCaption();
	_detail.textColor = detail;
	[self addSubview:_detail];

	self.isAccessibilityElement = YES;
	self.accessibilityLabel = name;
	self.accessibilityTraits = UIAccessibilityTraitButton;
	return self;
}

- (void)showState:(TGFileDiscState)state progress:(float)progress {
	_detail.text = TGFileSizeText(self.bytes, state == TGFileDiscLoading, progress);
	self.accessibilityValue = _detail.text;
	// A picture that is here is shown bare; before that the disc says what a
	// tap does.
	_disc.hidden = _hasPreview && state == TGFileDiscReady;
	_disc.image = [TGIcons fileDiscOfSide:TGMetricFileDisc colour:_accent state:state];

	if (state != TGFileDiscLoading){
		[_ring removeFromSuperlayer];
		_ring = nil;
		return;
	}
	if (!_ring){
		_ring = [CAShapeLayer layer];
		_ring.frame = _disc.bounds;
		_ring.fillColor = [UIColor clearColor].CGColor;
		_ring.strokeColor = [[TGTheme shared] onMediaColour].CGColor;
		_ring.lineWidth = kRingWidth;
		_ring.lineCap = kCALineCapRound;
		_ring.path = [UIBezierPath bezierPathWithArcCenter:
				CGPointMake(TGHalf(TGMetricFileDisc), TGHalf(TGMetricFileDisc))
				radius:TGHalf(TGMetricFileDisc) - kRingWidth * 2
				startAngle:(CGFloat)-M_PI_2 endAngle:(CGFloat)(M_PI + M_PI_2) clockwise:YES].CGPath;
		[_disc.layer addSublayer:_ring];
	}
	_ring.strokeEnd = MAX(progress, kRingMinimum);
}

@end
