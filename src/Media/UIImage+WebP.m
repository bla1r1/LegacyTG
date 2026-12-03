//
// UIImage+WebP - decode WebP images with libwebp.
//
#import "UIImage+WebP.h"
#import "TGStickerImage.h"
#import "TGStyle.h"
#import "WebP.framework/Headers/decode.h"

static const uint64_t kTGWebPMaxDecodedBytes = 16ull * 1024 * 1024;

/// CGDataProvider owns the buffer once created and frees it through this.
static void tgFreePixels(void *info, const void *data, size_t size) {
	free((void *)data);
}

@implementation UIImage (WebP)

+ (UIImage *)tg_decodeWebP:(NSString *)filePath
			  maxPixelSize:(CGFloat)maxPixels
			compressedData:(__autoreleasing NSData **)compressedData
				  hasAlpha:(BOOL *)hasAlphaOut
{
	NSData *data = [NSData dataWithContentsOfFile:filePath options:NSDataReadingMappedIfSafe error:nil];
	if (!data.length || data.length < 12)
		return nil;
	if (compressedData)
		*compressedData = data;

	const uint8_t *bytes = (const uint8_t *)data.bytes;
	if (memcmp(bytes, "RIFF", 4) != 0 || memcmp(bytes + 8, "WEBP", 4) != 0)
		return nil;

	// The RIFF chunk size at offset 4 must not exceed the remaining file length.
	uint32_t riffLen = (uint32_t)bytes[4] | ((uint32_t)bytes[5] << 8) |
			((uint32_t)bytes[6] << 16) | ((uint32_t)bytes[7] << 24);
	if ((uint64_t)riffLen + 8ull > (uint64_t)data.length)
		return nil;

	WebPDecoderConfig config;
	if (!WebPInitDecoderConfig(&config))
		return nil;
	if (WebPGetFeatures(bytes, data.length, &config.input) != VP8_STATUS_OK)
		return nil;

	int width = config.input.width;
	int height = config.input.height;
	if (width <= 0 || height <= 0 || width > 4096 || height > 4096)
		return nil;

	int outW = width;
	int outH = height;
	if (maxPixels > 0 && (width > maxPixels || height > maxPixels)) {
		CGFloat scale = maxPixels / (CGFloat)MAX(width, height);
		outW = MAX(1, (int)floor(width * scale + 0.5));
		outH = MAX(1, (int)floor(height * scale + 0.5));
		config.options.use_scaling = 1;
		config.options.scaled_width = outW;
		config.options.scaled_height = outH;
	}

	// Refuse bitmaps past the 16 MB cache ceiling.
	if ((uint64_t)outW * (uint64_t)outH * 4ull > kTGWebPMaxDecodedBytes)
		return nil;

	BOOL hasAlpha = (config.input.has_alpha != 0);
	if (hasAlphaOut)
		*hasAlphaOut = hasAlpha;

	// Premultiplied BGRA (MODE_bgrA) is native to CoreGraphics and PowerVR SGX535:
	// no channel swizzle or alpha premultiplication on upload.
	size_t stride = (size_t)outW * 4;
	size_t size = stride * (size_t)outH;
	uint8_t *pixels = malloc(size);
	if (!pixels)
		return nil;

	config.output.colorspace = MODE_bgrA;
	config.output.width = outW;
	config.output.height = outH;
	config.output.is_external_memory = 1;
	config.output.u.RGBA.rgba = pixels;
	config.output.u.RGBA.stride = (int)stride;
	config.output.u.RGBA.size = size;

	if (WebPDecode(bytes, data.length, &config) != VP8_STATUS_OK) {
		free(pixels);
		return nil;
	}

	CGDataProviderRef provider =
		CGDataProviderCreateWithData(NULL, pixels, size, tgFreePixels);
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGBitmapInfo bitmapInfo = kCGBitmapByteOrder32Little |
		(hasAlpha ? kCGImageAlphaPremultipliedFirst : kCGImageAlphaNoneSkipFirst);
	CGImageRef cgImage = CGImageCreate(outW, outH, 8, 32, stride, space,
			bitmapInfo, provider, NULL, NO, kCGRenderingIntentDefault);

	UIImage *image = cgImage ? [UIImage imageWithCGImage:cgImage] : nil;

	if (cgImage) CGImageRelease(cgImage);
	CGColorSpaceRelease(space);
	CGDataProviderRelease(provider);

	return image;
}

+ (UIImage *)convertFromWebP:(NSString *)filePath
			  compressedData:(__autoreleasing NSData **)compressedData
					   error:(NSError **)error
{
	(void)error;
	return [self tg_decodeWebP:filePath maxPixelSize:0 compressedData:compressedData hasAlpha:NULL];
}

+ (UIImage *)convertFromWebP:(NSString *)filePath maxPixelSize:(CGFloat)maxPixels hasAlpha:(BOOL *)hasAlphaOut {
	return [self tg_decodeWebP:filePath maxPixelSize:maxPixels compressedData:nil hasAlpha:hasAlphaOut];
}

+ (UIImage *)convertFromGZippedData:(NSString *)filePath size:(CGSize)size {
	// .tgs stickers are gzipped Lottie JSON - vector animation. Rendering that
	// needs a Lottie player, which this app does not have, so the caller falls
	// back to the sticker's emoji.
	return nil;
}

/// Drawing through UIKit first, rather than handing `CGImage` straight to
/// the encoder, applies the EXIF orientation a camera roll picture carries:
/// `CGImage` has no such field, and a sideways sticker is the bug that
/// follows from ignoring it. The bitmap is already the square Telegram
/// wants, so the encoder only has to compress it.
+ (NSData *)webPDataFromImage:(UIImage *)image quality:(CGFloat)quality {
	if (!image)
		return nil;
	CGSize size = image.size;
	if (size.width <= 0 || size.height <= 0 ||
		size.width > 4096 || size.height > 4096 ||
		(uint64_t)size.width * (uint64_t)size.height * 4ull > kTGWebPMaxDecodedBytes)
		return nil;

#if TARGET_OS_IPHONE
	CGFloat side = TGMetricStickerSide;
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), NO, 1.0f);
	if (!UIGraphicsGetCurrentContext())
		return nil;
	CGFloat scale = MIN(side / size.width, side / size.height);
	CGFloat drawWidth = size.width * scale;
	CGFloat drawHeight = size.height * scale;
	[image drawInRect:CGRectMake((side - drawWidth) / 2.0f,
								 (side - drawHeight) / 2.0f,
								 drawWidth, drawHeight)];
	UIImage *padded = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	if (!padded)
		return nil;
	return TGStickerImageWebPData(padded.CGImage, (size_t)side, (float)quality);
#else
	return nil;
#endif
}

@end

// vim:ft=objc
