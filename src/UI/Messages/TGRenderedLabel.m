//
// TGRenderedLabel.m - see TGRenderedLabel.h.
//
#import "TGRenderedLabel.h"
#import "TGTextRender.h"
#import "TGMessageLayout.h"
#import "TGLocalization.h"
#import <QuartzCore/QuartzCore.h>

@implementation TGRenderedLabel

+ (BOOL)wanted {
	return !TGCustomEmojiInlineSupported();
}

+ (void)prefetchCentredLine:(NSString *)text font:(UIFont *)font colour:(UIColor *)colour
					   size:(CGSize)size labelKey:(NSString *)key {
	if (size.width <= 0 || size.height <= 0 || TGTextRenderCached(key))
		return;
	NSAttributedString *styled = TGFlagFallbackText(TGLocalizedOrNil(text), font, colour);
	if (!styled)
		return;
	CGFloat scale = [UIScreen mainScreen].scale;
	TGTextRenderPrefetchImage(key, ^CGImageRef{
		UIGraphicsBeginImageContextWithOptions(size, NO, scale);
		// As TGDrawFlagLabelText draws it on the label.
		TGTextRenderDrawLabel(UIGraphicsGetCurrentContext(), styled, (CGRect){ CGPointZero, size }, 1,
				NSTextAlignmentCenter, ceilf(font.lineHeight), font.ascender, scale);
		CGImageRef image = CGImageRetain(UIGraphicsGetImageFromCurrentImageContext().CGImage);
		UIGraphicsEndImageContext();
		return image;
	});
}

- (void)setRenderKey:(NSString *)renderKey {
	if (renderKey == _renderKey || [renderKey isEqualToString:_renderKey])
		return;
	_renderKey = [renderKey copy];
	[self.layer setNeedsDisplay];
}

/// CALayer asks this instead of drawing through drawRect:. A keyed body takes
/// its picture from the cache or draws it now with the same engine; anything
/// else is drawn by UILabel's own drawRect: into an image, as UIKit would.
- (void)displayLayer:(CALayer *)layer {
	CGSize size = self.bounds.size;
	CGFloat scale = [UIScreen mainScreen].scale;
	if (size.width <= 0 || size.height <= 0) {
		layer.contents = nil;
		return;
	}
	NSAttributedString *text = self.renderKey ? self.attributedText : nil;
	if (text && TGTextRenderCan(text)) {
		CGImageRef image = TGTextRenderCached(self.renderKey);
		if (!image && size.height > 60.0f) {
			// Multi-line posts (3+ lines) cost 40-380 ms on an A4: render off
			// main when the cache missed so fast scroll and open stay smooth.
			NSString *key = [self.renderKey copy];
			layer.contents = nil;
			__weak typeof(self) weakSelf = self;
			TGTextRenderAsync(key, text, size, scale, ^(CGImageRef ready) {
				TGRenderedLabel *me = weakSelf;
				if (!me || !ready || ![me.renderKey isEqualToString:key])
					return;
				me.layer.contentsScale = scale;
				me.layer.contents = (__bridge id)ready;
			});
			return;
		}
		if (!image) {
			image = TGTextRenderCreateImage(text, size, scale);
			TGTextRenderStore(self.renderKey, image);
			CGImageRelease(image);
			image = TGTextRenderCached(self.renderKey);
		}
		layer.contentsScale = scale;
		layer.contents = (__bridge id)image;
		return;
	}
	CGImageRef kept = TGTextRenderCached(self.labelKey);
	if (kept) {
		layer.contentsScale = scale;
		layer.contents = (__bridge id)kept;
		return;
	}
	UIGraphicsBeginImageContextWithOptions(size, NO, scale);
	[self drawRect:self.bounds];
	UIImage *drawn = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	TGTextRenderStore(self.labelKey, drawn.CGImage);
	layer.contentsScale = scale;
	layer.contents = (__bridge id)drawn.CGImage;
}

@end
