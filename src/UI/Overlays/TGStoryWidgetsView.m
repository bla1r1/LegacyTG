#import "TGStoryWidgetsView.h"
#import <QuartzCore/QuartzCore.h>
#import "TGStoryAreas.h"
#import "TGStyle.h"
#import "TGStyle+Corners.h"
#import "TGStylePalette.h"
#import "TGTheme.h"

// Shares of the widget's own side, official's (StoryItemOverlaysView).
static const CGFloat kGlyphShare = 0.65f;
static const CGFloat kWeatherTextShare = 0.6f;
static const CGFloat kCountShare = 0.2f;
static const CGFloat kLightBackground = 0.705f;

@implementation TGStoryWidgetsView

- (instancetype)initWithFrame:(CGRect)frame {
	if ((self = [super initWithFrame:frame])) {
		self.userInteractionEnabled = NO;
		self.backgroundColor = [UIColor clearColor];
	}
	return self;
}

- (UILabel *)labelIn:(UIView *)widget frame:(CGRect)frame text:(NSString *)text size:(CGFloat)size {
	UILabel *label = [[UILabel alloc] initWithFrame:frame];
	label.text = text;
	label.font = TGFontBoldAtSize(size);
	label.textAlignment = NSTextAlignmentCenter;
	label.adjustsFontSizeToFitWidth = YES;
	label.backgroundColor = [UIColor clearColor];
	[widget addSubview:label];
	return label;
}

- (void)showAreas:(NSArray *)areas {
	for (UIView *old in self.subviews)
		[old removeFromSuperview];
	CGSize page = self.bounds.size;
	for (NSDictionary *area in areas) {
		BOOL weather = [area[@"kind"] isEqual:@"weather"];
		if (!weather && ![area[@"kind"] isEqual:@"reaction"])
			continue;
		CGFloat w = [area[@"w"] doubleValue] * page.width, h = [area[@"h"] doubleValue] * page.height;
		UIView *widget = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, h)];
		widget.center = CGPointMake([area[@"x"] doubleValue] * page.width, [area[@"y"] doubleValue] * page.height);
		CGFloat side = MIN(w, h);
		widget.layer.cornerRadius = TGCornerCapsule(side);
		if (weather) {
			uint32_t argb = (uint32_t)[area[@"colour"] longLongValue];
			widget.backgroundColor = [TGColourFromRGB(argb & 0xffffff)
					colorWithAlphaComponent:((argb >> 24) & 0xff) / 255.0f];
			BOOL metric = [[[NSLocale currentLocale] objectForKey:NSLocaleUsesMetricSystem] boolValue];
			UILabel *label = [self labelIn:widget frame:widget.bounds text:[NSString stringWithFormat:@"%@ %@",
					area[@"emoji"], TGStoryTemperature([area[@"temperature"] doubleValue], metric)] size:h * kWeatherTextShare];
			CGFloat light = (((argb >> 16) & 0xff) * 0.299f + ((argb >> 8) & 0xff) * 0.587f + (argb & 0xff) * 0.114f) / 255.0f;
			label.textColor = light > kLightBackground ? [UIColor blackColor] : [[TGTheme shared] onMediaColour];
		} else {
			BOOL dark = [area[@"isDark"] boolValue];
			widget.backgroundColor = dark ? [[TGTheme shared] scrimColour] : [[TGTheme shared] onMediaColour];
			NSInteger count = [area[@"count"] integerValue];
			CGFloat glyph = side * kGlyphShare;
			CGFloat top = count > 0 ? 0 : TGCenteredOrigin(h, glyph);
			[self labelIn:widget frame:CGRectMake(0, top, w, glyph) text:area[@"emoji"] size:TGHalf(side)];
			if (count > 0)
				[self labelIn:widget frame:CGRectMake(0, glyph, w, side * kCountShare)
						 text:[NSString stringWithFormat:@"%ld", (long)count] size:side * kCountShare].textColor =
						dark ? [[TGTheme shared] onMediaColour] : [UIColor blackColor];
		}
		widget.transform = CGAffineTransformMakeRotation([area[@"rotation"] doubleValue] * M_PI / 180.0);
		[self addSubview:widget];
	}
}

@end
