#import "TGAvatarFill.h"
#import "TGStyle.h"
#import "TGTheme.h"

UIImage *TGAvatarFillImage(CGFloat side, NSArray *colours) {
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), NO, 0);
	CGContextRef context = UIGraphicsGetCurrentContext();
	CGContextAddEllipseInRect(context, CGRectMake(0, 0, side, side));
	CGContextClip(context);
	NSMutableArray *cg = [NSMutableArray array];
	for (NSNumber *value in colours)
		[cg addObject:(__bridge id)TGColourFromRGB((uint32_t)[value unsignedIntValue]).CGColor];
	if (cg.count == 1) {
		CGContextSetFillColorWithColor(context, (__bridge CGColorRef)cg[0]);
		CGContextFillRect(context, CGRectMake(0, 0, side, side));
	} else if (cg.count > 1) {
		CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
		CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)cg, NULL);
		CGContextDrawLinearGradient(context, gradient, CGPointZero, CGPointMake(0, side), 0);
		CGGradientRelease(gradient);
		CGColorSpaceRelease(space);
	}
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

UIImage *TGColourDiscsImage(NSArray *colours) {
	if (!colours.count)
		return nil;
	CGFloat side = TGMetricBadgeH, step = side - TGMetricPadSmall;
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side + step * (colours.count - 1), side), NO, 0);
	CGContextRef context = UIGraphicsGetCurrentContext();
	for (NSUInteger i = 0; i < colours.count; i++){
		CGRect disc = CGRectMake(step * i, 0, side, side);
		// The gap that parts two discs is cut out, so it is whatever is under it.
		CGContextSetBlendMode(context, kCGBlendModeClear);
		CGContextFillEllipseInRect(context, disc);
		CGContextSetBlendMode(context, kCGBlendModeNormal);
		[colours[i] setFill];
		CGContextFillEllipseInRect(context, CGRectInset(disc, TGMetricBorderThick, TGMetricBorderThick));
	}
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

NSArray *TGAvatarBackgrounds(void) {
	return @[
		@[@0x5A7FFF, @0x2CA0F2, @0x4DFF89, @0x6BFCEB],
		@[@0xFF011D, @0xFF530D, @0xFE64DC, @0xFFDC61],
		@[@0xFE64DC, @0xFF6847, @0xFFDD02, @0xFFAE10],
		@[@0x84EC00, @0x00B7C2, @0x00C217, @0xFFE600],
		@[@0x86B0FF, @0x35FFCF, @0x69FFFF, @0x76DEFF],
		@[@0xFAE100, @0xFF54EE, @0xFC2B78, @0xFF52D9],
		@[@0x73A4FF, @0x5F55FF, @0xFF49F8, @0xEC76FF],
	];
}
