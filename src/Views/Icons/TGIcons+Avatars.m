#import "UIImage+WebP.h"
#import "TGTextDraw.h"
#import "TGSVGPath.h"
#import "TGIconsInternal.h"
#import "TGStyle.h"
#import "TGDevice.h"
#import <ImageIO/ImageIO.h>
#import <objc/runtime.h>

#pragma mark - avatars

static char kTGAvatarPathKey;
static NSCache *sTGAvatarCache = nil;

void TGIconsClearAvatarCaches(void) {
	[sTGAvatarCache removeAllObjects];
}

static UIImage *TGGlyphAvatar(CGFloat side, CGFloat r, CGFloat g, CGFloat b,
		void (^draw)(CGContextRef ctx, CGFloat s)) {
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), NO, 0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();

	CGContextSetRGBFillColor(ctx, r, g, b, 1.0f);
	CGContextFillEllipseInRect(ctx, CGRectMake(0, 0, side, side));

	CGContextSetRGBFillColor(ctx, 1, 1, 1, 1);
	CGContextSetRGBStrokeColor(ctx, 1, 1, 1, 1);
	draw(ctx, side);

	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

@implementation TGIcons (Avatars)

+ (UIColor *)nameColourForId:(int64_t)colourId dark:(BOOL)dark {
	return TGColourPeerName(colourId, dark);
}

+ (UIImage *)archiveAvatarOfSide:(CGFloat)side {
	NSString *key = [NSString stringWithFormat:@"archiveAvatar_%.0f", side];
	UIImage *cached = TGIconsGetCached(key);
	if (cached) return cached;

	// Official Archived Chats disc: neutral slate grey (#A6AFB8).
	UIImage *img = TGGlyphAvatar(side, 0xA6 / 255.0f, 0xAF / 255.0f, 0xB8 / 255.0f, ^(CGContextRef ctx, CGFloat s){
		if (TGIconAddPath(ctx, "archiveAvatar", CGRectInset(CGRectMake(0, 0, s, s), s * 0.22f, s * 0.22f)))
			CGContextFillPath(ctx);
	});
	TGIconsSetCached(key, img);
	return img;
}

+ (UIImage *)savedMessagesAvatarOfSide:(CGFloat)side {
	NSString *key = [NSString stringWithFormat:@"savedAvatar_%.0f", side];
	UIImage *cached = TGIconsGetCached(key);
	if (cached) return cached;

	// Official Saved Messages disc: Telegram blue (#2AABEE).
	UIImage *img = TGGlyphAvatar(side, 0x2A / 255.0f, 0xAB / 255.0f, 0xEE / 255.0f, ^(CGContextRef ctx, CGFloat s){
		if (TGIconAddPath(ctx, "savedMessagesAvatar", CGRectInset(CGRectMake(0, 0, s, s), s * 0.22f, s * 0.22f)))
			CGContextFillPath(ctx);
	});
	TGIconsSetCached(key, img);
	return img;
}

+ (NSString *)initialsForTitle:(NSString *)title {
	if (!title.length) return @"?";
	NSString *trimmed = [title stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (!trimmed.length) return @"?";

	// Find the first alphanumeric letter, skipping emojis and leading symbols
	NSString *firstLetter = nil;
	for (NSUInteger i = 0; i < trimmed.length; ) {
		NSRange r = [trimmed rangeOfComposedCharacterSequenceAtIndex:i];
		NSString *glyph = [trimmed substringWithRange:r];
		if (r.length == 1) {
			unichar c = [glyph characterAtIndex:0];
			if ([[NSCharacterSet alphanumericCharacterSet] characterIsMember:c]) {
				firstLetter = glyph.uppercaseString;
				break;
			}
		}
		i += r.length;
	}

	if (!firstLetter) {
		// Fallback to first composed sequence safely without splitting surrogate pairs
		NSRange r = [trimmed rangeOfComposedCharacterSequenceAtIndex:0];
		return [trimmed substringWithRange:r];
	}

	// Try to find a second word's initial
	NSArray *words = [trimmed componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
	if (words.count > 1) {
		for (NSUInteger w = 1; w < words.count; w++) {
			NSString *wStr = words[w];
			for (NSUInteger j = 0; j < wStr.length; ) {
				NSRange wr = [wStr rangeOfComposedCharacterSequenceAtIndex:j];
				NSString *wGlyph = [wStr substringWithRange:wr];
				if (wr.length == 1 && [[NSCharacterSet alphanumericCharacterSet] characterIsMember:[wGlyph characterAtIndex:0]]) {
					return [NSString stringWithFormat:@"%@%@", firstLetter, wGlyph.uppercaseString];
				}
				j += wr.length;
			}
		}
	}
	return firstLetter;
}

+ (UIImage *)avatarWithInitials:(NSString *)initials
                           size:(CGFloat)size
                       colourId:(int64_t)colourId
{
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		sTGAvatarCache = [[NSCache alloc] init];
		TGDeviceTier tier = [TGDevice tier];
		sTGAvatarCache.countLimit = (tier == TGDeviceTierVintage) ? 30 : ((tier == TGDeviceTierLegacy) ? 60 : 150);
		[[NSNotificationCenter defaultCenter] addObserverForName:@"UIApplicationDidReceiveMemoryWarningNotification"
		                                                  object:nil
		                                                   queue:[NSOperationQueue mainQueue]
		                                              usingBlock:^(NSNotification *note) {
			[sTGAvatarCache removeAllObjects];
		}];
	});

	NSString *cacheKey = [NSString stringWithFormat:@"%@_%.1f_%lld", initials ?: @"?", size, colourId];
	UIImage *cached = [sTGAvatarCache objectForKey:cacheKey];
	if (cached) return cached;

	// Official Telegram 7-colour avatar gradient palette (top -> bottom).
	// Strip TDLib's -100 supergroup/channel prefix so channels match
	// official's bare peer-id colour mapping.
	static const CGFloat kTop[7][3] = {
		{1.000f, 0.533f, 0.369f}, // 0: red-coral (#FF885E)
		{1.000f, 0.804f, 0.416f}, // 1: orange    (#FFCD6A)
		{0.714f, 0.537f, 0.961f}, // 2: violet    (#B689F5)
		{0.627f, 0.871f, 0.494f}, // 3: green     (#A0DE7E)
		{0.325f, 0.929f, 0.839f}, // 4: cyan      (#53EDD6)
		{0.447f, 0.835f, 0.992f}, // 5: blue      (#72D5FD)
		{0.878f, 0.635f, 0.953f}, // 6: pink      (#E0A2F3)
	};
	static const CGFloat kBot[7][3] = {
		{1.000f, 0.318f, 0.416f}, // 0: red       (#FF516A)
		{1.000f, 0.659f, 0.361f}, // 1: orange    (#FFA85C)
		{0.549f, 0.322f, 0.898f}, // 2: violet    (#8C52E5)
		{0.329f, 0.796f, 0.408f}, // 3: green     (#54CB68)
		{0.157f, 0.788f, 0.718f}, // 4: cyan      (#28C9B7)
		{0.165f, 0.620f, 0.945f}, // 5: blue      (#2A9EF1)
		{0.839f, 0.412f, 0.929f}, // 6: pink      (#D669ED)
	};
	int64_t bareId = colourId;
	if (bareId <= -1000000000000LL)
		bareId = -(bareId + 1000000000000LL);
	NSUInteger slot = (NSUInteger)(llabs(bareId) % 7);

	UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, TGMainScreenScale());
	CGContextRef ctx = UIGraphicsGetCurrentContext();

	CGContextSaveGState(ctx);
	CGContextAddEllipseInRect(ctx, CGRectMake(0, 0, size, size));
	CGContextClip(ctx);
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGFloat comps[8] = {
		kTop[slot][0], kTop[slot][1], kTop[slot][2], 1.0f,
		kBot[slot][0], kBot[slot][1], kBot[slot][2], 1.0f,
	};
	CGGradientRef grad = CGGradientCreateWithColorComponents(space, comps, NULL, 2);
	CGContextDrawLinearGradient(ctx, grad, CGPointZero, CGPointMake(0, size), 0);
	CGGradientRelease(grad);
	CGColorSpaceRelease(space);
	CGContextRestoreGState(ctx);

	NSString *text = initials.length ? initials : @"?";
	UIFont *font = TGFontMediumAtSize(text.length > 1 ? size * 0.35f : size * 0.42f);
	CGSize textSize = TGLineTextSize(text, font);
	CGRect textRect = CGRectMake((size - textSize.width) / 2.0f,
								 (size - textSize.height) / 2.0f,
								 textSize.width, textSize.height);
	TGDrawText(text, textRect, font, [UIColor whiteColor], NSTextAlignmentCenter, nil);

	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	
	if (image) [sTGAvatarCache setObject:image forKey:cacheKey];
	return image;
}

static CGFloat TGDecodeMaxPixel(void) {
	TGDeviceTier tier = [TGDevice tier];
	if (tier == TGDeviceTierVintage)
		return 640.0f;
	if (tier == TGDeviceTierLegacy)
		return 800.0f;
	return 1024.0f;
}

+ (UIImage *)decodedImage:(UIImage *)image
			  fittingSize:(CGSize)target
					 fill:(BOOL)fill
					scale:(CGFloat)scale
{
	if (!image)
		return nil;
	CGSize size = image.size;
	if (size.width < 1 || size.height < 1)
		return image;

	CGFloat effectiveScale = (scale > 0.0f) ? scale : TGMainScreenScale();

	// Try ImageIO DCT downsampling via provider if available
	CGImageRef cgImage = image.CGImage;
	if (cgImage) {
		CGDataProviderRef provider = CGImageGetDataProvider(cgImage);
		if (provider) {
			CGImageSourceRef source = CGImageSourceCreateWithDataProvider(provider, NULL);
			if (source) {
				if (CGImageSourceGetCount(source) > 0 && CGImageSourceGetStatus(source) == kCGImageStatusComplete) {
					CGFloat maxPixelSize = 0.0f;
					if (target.width > 0 && target.height > 0) {
						if (fill) {
							CGFloat grow = MAX(target.width / size.width, target.height / size.height);
							if (grow >= 1.0f)
								maxPixelSize = MAX(size.width, size.height) * effectiveScale;
							else
								maxPixelSize = ceilf(MAX(size.width * grow, size.height * grow) * effectiveScale);
						} else {
							CGFloat shrink = MIN(target.width / size.width, target.height / size.height);
							if (shrink < 1.0f)
								maxPixelSize = ceilf(MAX(target.width, target.height) * effectiveScale);
							else
								maxPixelSize = MAX(size.width, size.height) * effectiveScale;
						}
					} else {
						maxPixelSize = MAX(size.width, size.height) * effectiveScale;
					}

					if (maxPixelSize < 1.0f) maxPixelSize = 1.0f;
					// Same device cap as the from-file decode.
					CGFloat maxCap = TGDecodeMaxPixel();
					if (maxPixelSize > maxCap) maxPixelSize = maxCap;

					NSDictionary *options = @{
						(id)kCGImageSourceCreateThumbnailFromImageAlways : @YES,
						(id)kCGImageSourceThumbnailMaxPixelSize          : @((int)maxPixelSize),
						(id)kCGImageSourceCreateThumbnailWithTransform   : @YES,
						(id)kCGImageSourceShouldCacheImmediately        : @YES
					};

					CGImageRef thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
					CFRelease(source);

					if (thumb) {
						if (fill && target.width > 0 && target.height > 0) {
							size_t tw = CGImageGetWidth(thumb);
							size_t th = CGImageGetHeight(thumb);
							CGFloat reqW = target.width * effectiveScale;
							CGFloat reqH = target.height * effectiveScale;
							if (tw > reqW + 1 || th > reqH + 1) {
								CGFloat cropW = MIN((CGFloat)tw, reqW);
								CGFloat cropH = MIN((CGFloat)th, reqH);
								CGFloat cropX = TGHalf((CGFloat)tw - cropW);
								CGFloat cropY = TGHalf((CGFloat)th - cropH);
								CGImageRef cropped = CGImageCreateWithImageInRect(thumb, CGRectMake(cropX, cropY, cropW, cropH));
								CGImageRelease(thumb);
								thumb = cropped;
							}
						}

						UIImage *decodedThumb = [UIImage imageWithCGImage:thumb scale:effectiveScale orientation:UIImageOrientationUp];
						CGImageRelease(thumb);
						return decodedThumb;
					}
				} else {
					CFRelease(source);
				}
			}
		}
	}

	// Fallback to offscreen context drawing
	if (fill && target.width > 0 && target.height > 0){
		CGFloat grow = MAX(target.width / size.width, target.height / size.height);
		CGSize drawn = CGSizeMake(size.width * grow, size.height * grow);
		UIGraphicsBeginImageContextWithOptions(target, NO, effectiveScale);
		[image drawInRect:CGRectMake((target.width - drawn.width) / 2,
									 (target.height - drawn.height) / 2,
									 drawn.width, drawn.height)];
		UIImage *cropped = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
		return cropped ?: image;
	}

	if (target.width > 0 && target.height > 0){
		// Only ever shrink - upscaling here would cost memory and buy nothing.
		CGFloat shrink = MIN(target.width / size.width, target.height / size.height);
		if (shrink < 1.0f)
			size = CGSizeMake(MAX(1.0f, floorf(size.width * shrink)),
							  MAX(1.0f, floorf(size.height * shrink)));
	}

	UIGraphicsBeginImageContextWithOptions(size, NO, effectiveScale);
	[image drawInRect:CGRectMake(0, 0, size.width, size.height)];
	UIImage *decoded = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return decoded ?: image;
}

+ (UIImage *)decodedImageAtPath:(NSString *)path
					fittingSize:(CGSize)target
						   fill:(BOOL)fill
						  scale:(CGFloat)scale
{
	if (!path.length)
		return nil;

	// Read the bytes first and decode through the data provider. The direct
	// CGImageSource-from-URL branch that used to sit here died on the 4S:
	// CopyPropertiesAtIndex/CreateThumbnail on a low-priority thread with a
	// real profile photo crashed SIGSEGV 0x0 inside the image library (the
	// crash that killed entering a profile, B15's second act). The data-backed
	// path is the one that survived 117 chats of avatars on the same device.
	UIImage *loaded = nil;
	if ([path.pathExtension.lowercaseString isEqualToString:@"webp"]) {
		loaded = [UIImage convertFromWebP:path compressedData:nil error:nil];
	} else {
		loaded = [UIImage imageWithContentsOfFile:path];
		if (!loaded)
			loaded = [UIImage convertFromWebP:path compressedData:nil error:nil];
	}
	if (!loaded)
		return nil;
	return [self decodedImage:loaded fittingSize:target fill:fill scale:scale];
}

/// The decode semaphore: two decodes at a time, shared by every caller
/// (chat list owns its own copy of the same idea; this one backs the
/// profile, settings and edit-profile avatar loads).
dispatch_semaphore_t TGIconsDecodeGate(void) {
	static dispatch_semaphore_t gate = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ gate = dispatch_semaphore_create(2); });
	return gate;
}

+ (void)loadImageAtPath:(NSString *)path into:(UIImageView *)view {
	if (!path.length || !view)
		return;
	objc_setAssociatedObject(view, &kTGAvatarPathKey, path, OBJC_ASSOCIATION_COPY_NONATOMIC);
	__weak UIImageView *weakView = view;
	CGSize target = view.bounds.size;
	CGFloat screenScale = [UIScreen mainScreen].scale;   // UIScreen is main-thread only
	NSString *targetPath = [path copy];
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
		dispatch_semaphore_wait(TGIconsDecodeGate(), DISPATCH_TIME_FOREVER);
		@autoreleasepool {
			UIImage *decoded = [TGIcons decodedImageAtPath:targetPath fittingSize:target fill:YES scale:screenScale];
			dispatch_semaphore_signal(TGIconsDecodeGate());
			if (!decoded)
				return;
			dispatch_async(dispatch_get_main_queue(), ^{
				UIImageView *v = weakView;
				if (!v)
					return;
				NSString *current = objc_getAssociatedObject(v, &kTGAvatarPathKey);
				if ([current isEqualToString:targetPath])
					v.image = decoded;
			});
		}
	});
}

+ (UIImage *)mapPinBadge {
	NSString *key = @"mapPinBadge";
	UIImage *cached = TGIconsGetCached(key);
	if (cached) return cached;
	CGFloat w = 28.0f, h = 36.0f;
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(w, h), NO, 0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	CGContextSetRGBFillColor(ctx, 0.95f, 0.26f, 0.21f, 1.0f);
	// Fitted by height: the marker is only 14 of its 24 units wide.
	if (TGIconAddPath(ctx, "mapPinBadge", CGRectMake((w - h) / 2, 0, h, h)))
		CGContextFillPath(ctx);

	UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	TGIconsSetCached(key, img);
	return img;
}

+ (UIImage *)mapPlaceholderSize:(CGSize)size {
	NSString *key = [NSString stringWithFormat:@"mapPlaceholder-%.0f-%.0f", size.width, size.height];
	UIImage *cached = TGIconsGetCached(key);
	if (cached) return cached;
	UIGraphicsBeginImageContextWithOptions(size, YES, 0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	// Background: soft map land color
	CGContextSetRGBFillColor(ctx, 0.93f, 0.92f, 0.88f, 1.0f);
	CGContextFillRect(ctx, CGRectMake(0, 0, size.width, size.height));
	// Green park area
	CGContextSetRGBFillColor(ctx, 0.82f, 0.88f, 0.82f, 1.0f);
	CGContextFillRect(ctx, CGRectMake(0, size.height * 0.45f, size.width * 0.42f, size.height * 0.55f));
	// White secondary streets
	CGContextSetRGBStrokeColor(ctx, 1.0f, 1.0f, 1.0f, 1.0f);
	CGContextSetLineWidth(ctx, 5.0f);
	CGContextMoveToPoint(ctx, 0, size.height * 0.5f);
	CGContextAddLineToPoint(ctx, size.width, size.height * 0.4f);
	CGContextStrokePath(ctx);
	CGContextSetLineWidth(ctx, 3.5f);
	CGContextMoveToPoint(ctx, size.width * 0.35f, 0);
	CGContextAddLineToPoint(ctx, size.width * 0.45f, size.height);
	CGContextStrokePath(ctx);
	CGContextMoveToPoint(ctx, size.width * 0.75f, 0);
	CGContextAddLineToPoint(ctx, size.width * 0.65f, size.height);
	CGContextStrokePath(ctx);
	// Orange primary road
	CGContextSetRGBStrokeColor(ctx, 0.98f, 0.80f, 0.55f, 1.0f);
	CGContextSetLineWidth(ctx, 2.5f);
	CGContextMoveToPoint(ctx, 0, size.height * 0.5f);
	CGContextAddLineToPoint(ctx, size.width, size.height * 0.4f);
	CGContextStrokePath(ctx);
	UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	TGIconsSetCached(key, img);
	return img;
}

+ (UIImage *)thumbsUpSticker {
	NSString *key = @"sticker_thumbs_up";
	UIImage *cached = TGIconsGetCached(key);
	if (cached) return cached;

	CGFloat side = 130.0f;
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), NO, 0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();

	CGFloat bX = 15.0f, bY = 15.0f, bW = 100.0f, bH = 100.0f;
	UIBezierPath *badge = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(bX, bY, bW, bH)
													 cornerRadius:26.0f];

	CGContextSaveGState(ctx);
	CGContextSetShadowWithColor(ctx, CGSizeMake(0.0f, 4.0f), 8.0f, [UIColor blackColor].CGColor);
	CGContextSetRGBFillColor(ctx, 0.05f, 0.45f, 0.85f, 1.0f);
	[badge fill];
	CGContextRestoreGState(ctx);

	CGContextSaveGState(ctx);
	[badge addClip];

	CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
	const CGFloat compBadge[] = {
		0.18f, 0.72f, 0.98f, 1.0f,
		0.02f, 0.42f, 0.86f, 1.0f
	};
	CGGradientRef gradBadge = CGGradientCreateWithColorComponents(cs, compBadge, NULL, 2);
	CGContextDrawLinearGradient(ctx, gradBadge, CGPointMake(bX, bY), CGPointMake(bX, bY + bH), 0);
	CGGradientRelease(gradBadge);

	UIBezierPath *gloss = [UIBezierPath bezierPath];
	[gloss moveToPoint:CGPointMake(bX, bY)];
	[gloss addLineToPoint:CGPointMake(bX + bW, bY)];
	[gloss addLineToPoint:CGPointMake(bX + bW, bY + TGHalf(bH))];
	[gloss addCurveToPoint:CGPointMake(bX, bY + TGHalf(bH) + 10.0f)
			 controlPoint1:CGPointMake(bX + bW * 0.75f, bY + TGHalf(bH) - 10.0f)
			 controlPoint2:CGPointMake(bX + bW * 0.25f, bY + TGHalf(bH) + 12.0f)];
	[gloss closePath];
	const CGFloat compGloss[] = {
		1.0f, 1.0f, 1.0f, 0.48f,
		1.0f, 1.0f, 1.0f, 0.06f
	};
	CGGradientRef gradGloss = CGGradientCreateWithColorComponents(cs, compGloss, NULL, 2);
	CGContextSaveGState(ctx);
	[gloss addClip];
	CGContextDrawLinearGradient(ctx, gradGloss, CGPointMake(bX, bY), CGPointMake(bX, bY + TGHalf(bH) + 10.0f), 0);
	CGGradientRelease(gradGloss);
	CGContextRestoreGState(ctx);

	CGContextRestoreGState(ctx);

	CGContextSetRGBStrokeColor(ctx, 1.0f, 1.0f, 1.0f, 0.92f);
	badge.lineWidth = 3.5f;
	[badge stroke];

	CGContextSaveGState(ctx);
	CGContextSetShadowWithColor(ctx, CGSizeMake(0.0f, 2.0f), 3.0f, [UIColor blackColor].CGColor);
	CGContextSetRGBFillColor(ctx, 1.0f, 1.0f, 1.0f, 1.0f);

	UIBezierPath *palm = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(46.0f, 52.0f, 40.0f, 36.0f)
													cornerRadius:7.0f];
	[palm fill];

	UIBezierPath *thumb = [UIBezierPath bezierPath];
	[thumb moveToPoint:CGPointMake(46.0f, 62.0f)];
	[thumb addLineToPoint:CGPointMake(46.0f, 38.0f)];
	[thumb addArcWithCenter:CGPointMake(53.0f, 38.0f) radius:7.0f startAngle:(CGFloat)M_PI endAngle:0 clockwise:YES];
	[thumb addLineToPoint:CGPointMake(60.0f, 55.0f)];
	[thumb closePath];
	[thumb fill];

	CGContextSetRGBStrokeColor(ctx, 0.05f, 0.40f, 0.80f, 0.55f);
	CGContextSetLineWidth(ctx, 1.5f);
	for (int f = 1; f <= 3; f++) {
		CGFloat fY = 52.0f + f * 9.0f;
		CGContextMoveToPoint(ctx, 70.0f, fY);
		CGContextAddLineToPoint(ctx, 84.0f, fY);
		CGContextStrokePath(ctx);
	}

	UIBezierPath *cuff = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(40.0f, 76.0f, 12.0f, 20.0f)
													cornerRadius:3.0f];
	CGContextSetRGBFillColor(ctx, 0.90f, 0.95f, 1.0f, 0.95f);
	[cuff fill];

	CGContextRestoreGState(ctx);
	CGColorSpaceRelease(cs);

	UIImage *res = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	TGIconsSetCached(key, res);
	return res;
}

+ (UIImage *)goldStarSticker {
	NSString *key = @"sticker_gold_star";
	UIImage *cached = TGIconsGetCached(key);
	if (cached) return cached;

	CGFloat side = 130.0f;
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), NO, 0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();

	CGPoint center = CGPointMake(TGHalf(side), TGHalf(side));
	CGFloat rOuter = 52.0f;
	CGFloat rInner = 22.0f;

	CGPoint tips[5];
	CGPoint inners[5];
	for (int i = 0; i < 5; i++) {
		CGFloat aOuter = (CGFloat)(-M_PI_2 + i * 2.0 * M_PI / 5.0);
		CGFloat aInner = (CGFloat)(aOuter + M_PI / 5.0);
		tips[i] = CGPointMake(center.x + rOuter * cosf(aOuter), center.y + rOuter * sinf(aOuter));
		inners[i] = CGPointMake(center.x + rInner * cosf(aInner), center.y + rInner * sinf(aInner));
	}

	UIBezierPath *starOutline = [UIBezierPath bezierPath];
	[starOutline moveToPoint:tips[0]];
	for (int i = 0; i < 5; i++) {
		[starOutline addLineToPoint:inners[i]];
		[starOutline addLineToPoint:tips[(i + 1) % 5]];
	}
	[starOutline closePath];

	CGContextSaveGState(ctx);
	CGContextSetShadowWithColor(ctx, CGSizeMake(0.0f, 4.0f), 7.0f, [UIColor blackColor].CGColor);
	CGContextSetRGBFillColor(ctx, 0.60f, 0.35f, 0.0f, 1.0f);
	[starOutline fill];
	CGContextRestoreGState(ctx);

	for (int i = 0; i < 5; i++) {
		int prevInner = (i + 4) % 5;
		UIBezierPath *leftFacet = [UIBezierPath bezierPath];
		[leftFacet moveToPoint:center];
		[leftFacet addLineToPoint:inners[prevInner]];
		[leftFacet addLineToPoint:tips[i]];
		[leftFacet closePath];

		UIBezierPath *rightFacet = [UIBezierPath bezierPath];
		[rightFacet moveToPoint:center];
		[rightFacet addLineToPoint:tips[i]];
		[rightFacet addLineToPoint:inners[i]];
		[rightFacet closePath];

		CGFloat lBri = 0.85f + (i == 0 || i == 4 ? 0.12f : 0.0f);
		CGContextSetRGBFillColor(ctx, 1.0f * lBri, 0.82f * lBri, 0.15f * lBri, 1.0f);
		[leftFacet fill];

		CGFloat rBri = 0.65f - (i == 1 || i == 2 ? 0.12f : 0.0f);
		CGContextSetRGBFillColor(ctx, 0.95f * rBri, 0.68f * rBri, 0.05f * rBri, 1.0f);
		[rightFacet fill];
	}

	CGContextSetRGBStrokeColor(ctx, 1.0f, 0.98f, 0.70f, 0.85f);
	starOutline.lineWidth = 1.5f;
	[starOutline stroke];

	for (int i = 0; i < 5; i++) {
		if (i == 0 || i == 1 || i == 4) {
			CGPoint p = tips[i];
			CGContextSaveGState(ctx);
			CGContextSetRGBFillColor(ctx, 1.0f, 1.0f, 1.0f, 0.95f);
			UIBezierPath *glint = [UIBezierPath bezierPath];
			[glint moveToPoint:CGPointMake(p.x, p.y - 5.0f)];
			[glint addLineToPoint:CGPointMake(p.x + 1.8f, p.y)];
			[glint addLineToPoint:CGPointMake(p.x, p.y + 5.0f)];
			[glint addLineToPoint:CGPointMake(p.x - 1.8f, p.y)];
			[glint closePath];
			[glint fill];

			UIBezierPath *glintH = [UIBezierPath bezierPath];
			[glintH moveToPoint:CGPointMake(p.x - 5.0f, p.y)];
			[glintH addLineToPoint:CGPointMake(p.x, p.y + 1.8f)];
			[glintH addLineToPoint:CGPointMake(p.x + 5.0f, p.y)];
			[glintH addLineToPoint:CGPointMake(p.x - 1.8f, p.y)];
			[glintH closePath];
			[glintH fill];
			CGContextRestoreGState(ctx);
		}
	}

	UIImage *res = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	TGIconsSetCached(key, res);
	return res;
}

+ (UIImage *)cinemaSticker {
	NSString *key = @"sticker_cinema";
	UIImage *cached = TGIconsGetCached(key);
	if (cached) return cached;

	CGFloat side = 130.0f;
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), NO, 0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();

	CGRect bodyRect = CGRectMake(20.0f, 48.0f, 90.0f, 62.0f);
	UIBezierPath *body = [UIBezierPath bezierPathWithRoundedRect:bodyRect cornerRadius:10.0f];

	CGContextSaveGState(ctx);
	CGContextSetShadowWithColor(ctx, CGSizeMake(0.0f, 4.0f), 7.0f, [UIColor blackColor].CGColor);
	CGContextSetRGBFillColor(ctx, 0.12f, 0.14f, 0.18f, 1.0f);
	[body fill];
	CGContextRestoreGState(ctx);

	CGContextSaveGState(ctx);
	[body addClip];
	CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
	const CGFloat compSlate[] = {
		0.24f, 0.28f, 0.34f, 1.0f,
		0.10f, 0.12f, 0.15f, 1.0f
	};
	CGGradientRef gradSlate = CGGradientCreateWithColorComponents(cs, compSlate, NULL, 2);
	CGContextDrawLinearGradient(ctx, gradSlate, CGPointMake(20.0f, 48.0f), CGPointMake(20.0f, 110.0f), 0);
	CGGradientRelease(gradSlate);

	UIBezierPath *play = [UIBezierPath bezierPath];
	[play moveToPoint:CGPointMake(58.0f, 66.0f)];
	[play addLineToPoint:CGPointMake(78.0f, 79.0f)];
	[play addLineToPoint:CGPointMake(58.0f, 92.0f)];
	[play closePath];
	CGContextSetRGBFillColor(ctx, 0.10f, 0.85f, 0.95f, 0.95f);
	[play fill];

	CGContextRestoreGState(ctx);

	CGContextSaveGState(ctx);
	CGContextTranslateCTM(ctx, 22.0f, 46.0f);
	CGContextRotateCTM(ctx, (CGFloat)(-12.0 * M_PI / 180.0));
	CGRect armRect = CGRectMake(0.0f, -20.0f, 90.0f, 20.0f);
	UIBezierPath *arm = [UIBezierPath bezierPathWithRoundedRect:armRect cornerRadius:4.0f];

	CGContextSetShadowWithColor(ctx, CGSizeMake(0.0f, 2.0f), 4.0f, [UIColor blackColor].CGColor);
	CGContextSetRGBFillColor(ctx, 0.15f, 0.16f, 0.18f, 1.0f);
	[arm fill];

	CGContextSaveGState(ctx);
	[arm addClip];
	CGContextSetRGBFillColor(ctx, 0.95f, 0.96f, 0.98f, 0.95f);
	for (CGFloat sX = -10.0f; sX < 110.0f; sX += 24.0f) {
		UIBezierPath *stripe = [UIBezierPath bezierPath];
		[stripe moveToPoint:CGPointMake(sX, 0.0f)];
		[stripe addLineToPoint:CGPointMake(sX + 12.0f, 0.0f)];
		[stripe addLineToPoint:CGPointMake(sX + 2.0f, -20.0f)];
		[stripe addLineToPoint:CGPointMake(sX - 10.0f, -20.0f)];
		[stripe closePath];
		[stripe fill];
	}
	CGContextRestoreGState(ctx);

	CGContextSetRGBFillColor(ctx, 0.85f, 0.88f, 0.92f, 1.0f);
	UIBezierPath *hinge = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(4.0f, -14.0f, 8.0f, 8.0f)];
	[hinge fill];

	CGContextRestoreGState(ctx);
	CGColorSpaceRelease(cs);

	UIImage *res = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	TGIconsSetCached(key, res);
	return res;
}

+ (UIImage *)synthwaveTrackArtwork {
	NSString *key = @"artwork_midnight_city";
	UIImage *cached = TGIconsGetCached(key);
	if (cached) return cached;

	CGFloat side = 180.0f;
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), YES, 0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();

	CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();

	const CGFloat compSky[] = {
		0.05f, 0.01f, 0.13f, 1.0f,
		0.16f, 0.03f, 0.28f, 1.0f,
		0.52f, 0.04f, 0.62f, 1.0f,
		0.95f, 0.12f, 0.48f, 1.0f
	};
	const CGFloat locsSky[] = { 0.0f, 0.35f, 0.68f, 1.0f };
	CGGradientRef gradSky = CGGradientCreateWithColorComponents(cs, compSky, locsSky, 4);
	CGFloat horizonY = 106.0f;
	CGContextDrawLinearGradient(ctx, gradSky, CGPointMake(TGHalf(side), 0.0f), CGPointMake(TGHalf(side), horizonY), 0);
	CGGradientRelease(gradSky);

	CGPoint sunCenter = CGPointMake(TGHalf(side), horizonY - 4.0f);
	CGFloat sunRadius = 38.0f;
	CGContextSaveGState(ctx);
	UIBezierPath *sunClip = [UIBezierPath bezierPathWithArcCenter:sunCenter
														   radius:sunRadius
													   startAngle:0
														 endAngle:(CGFloat)(2.0 * M_PI)
														clockwise:YES];
	[sunClip addClip];

	const CGFloat compSun[] = {
		1.0f, 0.92f, 0.25f, 1.0f,
		1.0f, 0.40f, 0.10f, 1.0f,
		0.95f, 0.05f, 0.50f, 1.0f
	};
	const CGFloat locsSun[] = { 0.0f, 0.5f, 1.0f };
	CGGradientRef gradSun = CGGradientCreateWithColorComponents(cs, compSun, locsSun, 3);
	CGContextDrawLinearGradient(ctx, gradSun, CGPointMake(sunCenter.x, sunCenter.y - sunRadius),
								CGPointMake(sunCenter.x, sunCenter.y + sunRadius), 0);
	CGGradientRelease(gradSun);

	CGContextSetRGBFillColor(ctx, 0.05f, 0.01f, 0.13f, 1.0f);
	CGFloat stripeY = sunCenter.y + 2.0f;
	CGFloat stripeH = 1.8f;
	while (stripeY < sunCenter.y + sunRadius) {
		CGContextFillRect(ctx, CGRectMake(sunCenter.x - sunRadius, stripeY, sunRadius * 2.0f, stripeH));
		stripeY += stripeH + 3.2f;
		stripeH += 0.8f;
	}
	CGContextRestoreGState(ctx);

	UIBezierPath *mountains = [UIBezierPath bezierPath];
	[mountains moveToPoint:CGPointMake(0.0f, horizonY)];
	[mountains addLineToPoint:CGPointMake(30.0f, horizonY - 14.0f)];
	[mountains addLineToPoint:CGPointMake(58.0f, horizonY - 6.0f)];
	[mountains addLineToPoint:CGPointMake(90.0f, horizonY - 22.0f)];
	[mountains addLineToPoint:CGPointMake(124.0f, horizonY - 8.0f)];
	[mountains addLineToPoint:CGPointMake(150.0f, horizonY - 18.0f)];
	[mountains addLineToPoint:CGPointMake(side, horizonY)];
	[mountains closePath];
	CGContextSetRGBFillColor(ctx, 0.08f, 0.02f, 0.16f, 0.92f);
	[mountains fill];

	CGRect floorRect = CGRectMake(0.0f, horizonY, side, side - horizonY);
	CGContextSaveGState(ctx);
	UIRectClip(floorRect);

	const CGFloat compFloor[] = {
		0.09f, 0.01f, 0.18f, 1.0f,
		0.02f, 0.00f, 0.06f, 1.0f
	};
	CGGradientRef gradFloor = CGGradientCreateWithColorComponents(cs, compFloor, NULL, 2);
	CGContextDrawLinearGradient(ctx, gradFloor, CGPointMake(TGHalf(side), horizonY), CGPointMake(TGHalf(side), side), 0);
	CGGradientRelease(gradFloor);

	CGContextSetRGBStrokeColor(ctx, 0.20f, 0.95f, 1.0f, 1.0f);
	CGContextSetLineWidth(ctx, 2.0f);
	CGContextMoveToPoint(ctx, 0.0f, horizonY);
	CGContextAddLineToPoint(ctx, side, horizonY);
	CGContextStrokePath(ctx);

	CGPoint vp = CGPointMake(TGHalf(side), horizonY);
	CGContextSetRGBStrokeColor(ctx, 0.20f, 0.85f, 0.98f, 0.70f);
	CGContextSetLineWidth(ctx, 1.0f);
	for (CGFloat x = -40.0f; x <= side + 40.0f; x += 18.0f) {
		CGContextMoveToPoint(ctx, vp.x, vp.y);
		CGContextAddLineToPoint(ctx, x, side);
		CGContextStrokePath(ctx);
	}

	CGFloat hY = horizonY + 3.0f;
	CGFloat step = 2.5f;
	while (hY < side) {
		CGFloat alpha = 0.35f + (hY - horizonY) / (side - horizonY) * 0.50f;
		CGContextSetRGBStrokeColor(ctx, 0.90f, 0.15f, 0.65f, alpha);
		CGContextMoveToPoint(ctx, 0.0f, hY);
		CGContextAddLineToPoint(ctx, side, hY);
		CGContextStrokePath(ctx);
		hY += step;
		step += 2.2f;
	}
	CGContextRestoreGState(ctx);

	UIFont *artistFont = TGFontSubheadStrong();
	UIFont *titleFont = TGFontMicro();

	NSString *artist = @"M 8 3";
	NSString *trackTitle = @"MIDNIGHT CITY";

	TGDrawText(artist, CGRectMake(0.0f, 14.0f, side, 22.0f), artistFont,
			[UIColor whiteColor], NSTextAlignmentCenter, nil);
	TGDrawText(trackTitle, CGRectMake(0.0f, 36.0f, side, 16.0f), titleFont,
			[UIColor whiteColor], NSTextAlignmentCenter, nil);

	UIBezierPath *gloss = [UIBezierPath bezierPath];
	[gloss moveToPoint:CGPointMake(0.0f, 0.0f)];
	[gloss addLineToPoint:CGPointMake(side, 0.0f)];
	[gloss addLineToPoint:CGPointMake(side, 45.0f)];
	[gloss addCurveToPoint:CGPointMake(0.0f, 65.0f)
			 controlPoint1:CGPointMake(side * 0.7f, 35.0f)
			 controlPoint2:CGPointMake(side * 0.3f, 75.0f)];
	[gloss closePath];

	const CGFloat compGloss[] = {
		1.0f, 1.0f, 1.0f, 0.38f,
		1.0f, 1.0f, 1.0f, 0.03f
	};
	CGGradientRef gradGloss = CGGradientCreateWithColorComponents(cs, compGloss, NULL, 2);
	CGContextSaveGState(ctx);
	[gloss addClip];
	CGContextDrawLinearGradient(ctx, gradGloss, CGPointMake(0.0f, 0.0f), CGPointMake(0.0f, 65.0f), 0);
	CGGradientRelease(gradGloss);
	CGContextRestoreGState(ctx);

	CGContextSetRGBStrokeColor(ctx, 1.0f, 1.0f, 1.0f, 0.25f);
	CGContextSetLineWidth(ctx, 1.0f);
	CGContextStrokeRect(ctx, CGRectMake(0.5f, 0.5f, side - 1.0f, side - 1.0f));

	CGColorSpaceRelease(cs);

	UIImage *res = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	TGIconsSetCached(key, res);
	return res;
}

/// Official topicIconColors: the six colours TDLib hands out, top and
/// bottom of the fill and of the 1 pt rim; anything else is the blue.
static void TGTopicIconColours(int32_t colour, uint32_t fill[2], uint32_t rim[2]) {
	static const uint32_t kTable[6][5] = {
		{0x6FB9F0, 0x6FB9F0, 0x0261E4, 0x026CB5, 0x064BB7},
		{0xFFD67E, 0xFFD67E, 0xFC8601, 0xDA9400, 0xFA5F00},
		{0xCB86DB, 0xCB86DB, 0x9338AF, 0x812E98, 0x6F2B87},
		{0x8EEE98, 0x8EEE98, 0x02B504, 0x02A01B, 0x009716},
		{0xFF93B2, 0xFF93B2, 0xE23264, 0xFC447A, 0xC80C46},
		{0xFB6F5F, 0xFB6F5F, 0xD72615, 0xDC1908, 0xB61506},
	};
	NSUInteger row = 0;
	for (NSUInteger i = 0; i < 6; i++)
		if (kTable[i][0] == (uint32_t)colour)
			row = i;
	fill[0] = kTable[row][1]; fill[1] = kTable[row][2];
	rim[0] = kTable[row][3]; rim[1] = kTable[row][4];
}

static void TGTopicGradient(CGContextRef ctx, const uint32_t c[2], CGFloat height) {
	CGFloat comps[8] = {
		((c[0] >> 16) & 0xFF) / 255.0f, ((c[0] >> 8) & 0xFF) / 255.0f, (c[0] & 0xFF) / 255.0f, 1,
		((c[1] >> 16) & 0xFF) / 255.0f, ((c[1] >> 8) & 0xFF) / 255.0f, (c[1] & 0xFF) / 255.0f, 1,
	};
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGGradientRef grad = CGGradientCreateWithColorComponents(space, comps, NULL, 2);
	CGContextDrawLinearGradient(ctx, grad, CGPointZero, CGPointMake(0, height), 0);
	CGGradientRelease(grad);
	CGColorSpaceRelease(space);
}

+ (UIImage *)topicIconWithTitle:(NSString *)title colour:(int32_t)colour side:(CGFloat)side {
	NSString *letter = title.length
			? [title substringWithRange:[title rangeOfComposedCharacterSequenceAtIndex:0]] : @"#";
	NSString *key = [NSString stringWithFormat:@"topic_%@_%d_%.1f", letter, colour, side];
	UIImage *cached = TGIconsGetCached(key);
	if (cached)
		return cached;
	// generateTopicIcon draws in a 32 pt box, the bubble 28 pt of it.
	static const char *kBubble = "M24.1835,4.71703 C21.7304,2.42169 18.2984,0.995605 14.5,0.995605 "
			"C7.04416,0.995605 1.0,6.49029 1.0,13.2683 C1.0,17.1341 2.80572,20.3028 5.87839,22.5523 "
			"C6.27132,22.84 6.63324,24.4385 5.75738,25.7811 C5.39922,26.3301 5.00492,26.7573 4.70138,27.0861 "
			"C4.26262,27.5614 4.01347,27.8313 4.33716,27.967 C4.67478,28.1086 6.66968,28.1787 8.10952,27.3712 "
			"C9.23649,26.7392 9.91903,26.1087 10.3787,25.6842 C10.7588,25.3331 10.9864,25.1228 11.187,25.1688 "
			"C11.9059,25.3337 12.6478,25.4461 13.4075,25.5015 C13.7888,25.5284 14.1428,25.5411 14.5,25.5411 "
			"C21.9558,25.5411 28.0,20.0464 28.0,13.2683 C28.0,9.94336 26.5455,6.92722 24.1835,4.71703 Z";
	uint32_t fill[2], rim[2];
	TGTopicIconColours(colour, fill, rim);
	CGFloat inset = side / 32.0f * 2.0f;
	CGPathRef bubble = TGSVGPathCreate(kBubble, 29, 29, CGRectInset(CGRectMake(0, 0, side, side), inset, inset));
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), NO, TGMainScreenScale());
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	if (bubble) {
		CGContextSaveGState(ctx);
		CGContextAddPath(ctx, bubble);
		CGContextClip(ctx);
		TGTopicGradient(ctx, fill, side);
		CGContextRestoreGState(ctx);
		CGContextSaveGState(ctx);
		CGContextAddPath(ctx, bubble);
		CGContextSetLineWidth(ctx, side / 32.0f);
		CGContextReplacePathWithStrokedPath(ctx);
		CGContextClip(ctx);
		TGTopicGradient(ctx, rim, side);
		CGContextRestoreGState(ctx);
		CGPathRelease(bubble);
	}
	UIFont *font = TGFontBoldAtSize(roundf(15.0f * side / 32.0f));
	CGSize textSize = TGLineTextSize(letter, font);
	// Official lifts the letter by 5% into the bubble's body, off its tail.
	CGRect textRect = CGRectMake((side - textSize.width) / 2.0f,
			(side - textSize.height) / 2.0f - side * 0.05f, textSize.width, textSize.height);
	TGDrawText(letter, textRect, font, [UIColor whiteColor], NSTextAlignmentCenter, nil);
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	TGIconsSetCached(key, image);
	return image;
}

@end
