//
// TGTLottie.m - see TGTLottie.h.
//
#import "TGTLottie.h"
#import "TGLottieSupport.h"
#import "TGCrashGuard.h"
#include "tlottie.h"
#include <pthread.h>

FOUNDATION_EXPORT NSData *TGLottieGunzip(NSData *data);

struct TGTLottie {
	TLottieInstance *instance;
	uint32_t width, height;
	char name[256];
};

static pthread_mutex_t sLock = PTHREAD_MUTEX_INITIALIZER;
static NSMutableSet *sRefused;   // file names tlottie crashed on; under sLock

void TGTLottieUseCrashLog(NSString *directory) {
	if (!directory.length)
		return;
	NSString *marker = [directory stringByAppendingPathComponent:@"tlottie.crashed"];
	NSString *refusedPath = [directory stringByAppendingPathComponent:@"tlottie.refused"];
	[[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES
			attributes:nil error:NULL];

	NSString *known = [NSString stringWithContentsOfFile:refusedPath encoding:NSUTF8StringEncoding error:NULL] ?: @"";
	NSMutableSet *refused = [NSMutableSet set];
	for (NSString *line in [known componentsSeparatedByString:@"\n"])
		if (line.length)
			[refused addObject:line];
	NSString *crashed = [[NSString stringWithContentsOfFile:marker encoding:NSUTF8StringEncoding error:NULL]
			stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (crashed.length && ![refused containsObject:crashed]) {
		[refused addObject:crashed];
		NSString *list = [[refused.allObjects componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"];
		[list writeToFile:refusedPath atomically:YES encoding:NSUTF8StringEncoding error:NULL];
		NSLog(@"TGLottie: tlottie crashed on %@ last run; TGLottieRender draws it from now on", crashed);
	}
	[[NSFileManager defaultManager] removeItemAtPath:marker error:NULL];

	pthread_mutex_lock(&sLock);
	sRefused = refused;
	TGCrashGuardInstall(marker.fileSystemRepresentation);
	pthread_mutex_unlock(&sLock);
}

static const uint64_t kTGLottieMaxDecodedBytes = 16ull * 1024 * 1024;
static const uint32_t kTGLottieMaxSide = 4096;

TGTLottie *TGTLottieCreate(NSData *json, NSString *name) {
	if (!json.length)
		return NULL;

	// Decompress gzipped .tgs files and refuse JSON past 4 MB.
	const uint8_t *rawBytes = (const uint8_t *)json.bytes;
	if (json.length >= 2 && ((rawBytes[0] == 0x1f && rawBytes[1] == 0x8b) || rawBytes[0] == 0x78)) {
		json = TGLottieGunzip(json);
		if (!json.length)
			return NULL;
	} else if (json.length > 4 * 1024 * 1024) {
		return NULL;
	}

	const char *cname = name.UTF8String ?: "";
	pthread_mutex_lock(&sLock);
	if ([sRefused containsObject:name ?: @""]) {
		pthread_mutex_unlock(&sLock);
		return NULL;
	}
	TGCrashGuardEnter(cname);
	TLottieInstance *instance = tlottie_new_with_options(
			(const uint8_t *)json.bytes, json.length,
			TLOTTIE_FITZ_NONE, NULL, 0, NULL, 0, TLOTTIE_CHANNEL_BGRA);
	TGCrashGuardLeave();
	uint32_t width = instance ? tlottie_width(instance) : 0;
	uint32_t height = instance ? tlottie_height(instance) : 0;
	uint32_t frames = instance ? tlottie_frame_count(instance) : 0;
	pthread_mutex_unlock(&sLock);

	if (width > kTGLottieMaxSide || height > kTGLottieMaxSide ||
		(uint64_t)width * (uint64_t)height * 4ull > kTGLottieMaxDecodedBytes) {
		if (instance)
			tlottie_drop(instance);
		return NULL;
	}

	TGTLottie *animation = (instance && width && height && frames) ? calloc(1, sizeof(TGTLottie)) : NULL;
	if (!animation) {
		if (instance)
			tlottie_drop(instance);
		return NULL;
	}
	animation->instance = instance;
	animation->width = width;
	animation->height = height;
	strlcpy(animation->name, cname, sizeof(animation->name));
	return animation;
}

void TGTLottieFree(TGTLottie *animation) {
	if (!animation)
		return;
	tlottie_drop(animation->instance);
	free(animation);
}

NSUInteger TGTLottieFrameCount(const TGTLottie *animation) {
	return animation ? tlottie_frame_count(animation->instance) : 0;
}

double TGTLottieFrameRate(const TGTLottie *animation) {
	return animation ? tlottie_frame_rate(animation->instance) : 0;
}

static void TGTLottieReleasePixels(void *info, const void *data, size_t size) {
	free((void *)data);
}

CGSize TGTLottieFittedSize(const TGTLottie *animation, CGSize pixelSize) {
	if (!animation || pixelSize.width < 1 || pixelSize.height < 1 ||
		pixelSize.width > kTGLottieMaxSide || pixelSize.height > kTGLottieMaxSide ||
		(uint64_t)pixelSize.width * (uint64_t)pixelSize.height * 4ull > kTGLottieMaxDecodedBytes)
		return CGSizeZero;
	if (animation->width == 0 || animation->height == 0)
		return CGSizeZero;

	double scale = MIN(pixelSize.width / animation->width, pixelSize.height / animation->height);
	if (isnan(scale) || scale <= 0.0)
		return CGSizeZero;

	size_t w = (size_t)MAX(1.0, floor(animation->width * scale));
	size_t h = (size_t)MAX(1.0, floor(animation->height * scale));
	if (w > kTGLottieMaxSide || h > kTGLottieMaxSide ||
		(uint64_t)w * (uint64_t)h * 4ull > kTGLottieMaxDecodedBytes)
		return CGSizeZero;
	return CGSizeMake((CGFloat)w, (CGFloat)h);
}

BOOL TGTLottieRenderInto(TGTLottie *animation, double frame,
		size_t width, size_t height, uint32_t *pixels, float curveTolerance,
		BOOL *outNonBlank) {
	if (!animation || !pixels || width == 0 || height == 0 ||
		width > kTGLottieMaxSide || height > kTGLottieMaxSide ||
		(uint64_t)width * (uint64_t)height * 4ull > kTGLottieMaxDecodedBytes)
		return NO;
	if (width > SIZE_MAX / height || (width * height) > SIZE_MAX / sizeof(uint32_t))
		return NO;

	float tol = (curveTolerance > 0.0f) ? curveTolerance : 0.125f;
	pthread_mutex_lock(&sLock);
	TGCrashGuardEnter(animation->name);
	int32_t status = tlottie_render_with_options(animation->instance, (float)frame,
			(uint32_t)width, (uint32_t)height, pixels, width * height, 1, tol, 1);
	TGCrashGuardLeave();
	pthread_mutex_unlock(&sLock);
	if (status != TLOTTIE_OK)
		return NO;

	if (outNonBlank) {
		size_t count = width * height;
		BOOL lit = NO;
		for (size_t i = 0; i < count; i++) {
			if (pixels[i] != 0) {
				lit = YES;
				break;
			}
		}
		*outNonBlank = lit;
	}
	return YES;
}

CGImageRef TGTLottieRender(TGTLottie *animation, double frame, CGSize pixelSize) {
	CGSize fitted = TGTLottieFittedSize(animation, pixelSize);
	size_t w = (size_t)fitted.width;
	size_t h = (size_t)fitted.height;
	if (w == 0 || h == 0)
		return NULL;
	if (w > SIZE_MAX / h || (w * h) > SIZE_MAX / sizeof(uint32_t))
		return NULL;

	uint32_t *pixels = malloc(w * h * sizeof(uint32_t));
	if (!pixels)
		return NULL;
	if (!TGTLottieRenderInto(animation, frame, w, h, pixels, 0.125f, NULL)) {
		free(pixels);
		return NULL;
	}
	// TLOTTIE_CHANNEL_BGRA: 0xAARRGGBB words = [B, G, R, A] premultiplied bytes,
	// CoreAnimation's native pixel order with zero copy-time swizzle.
	CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, pixels, w * h * sizeof(uint32_t),
			TGTLottieReleasePixels);
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGImageRef image = CGImageCreate(w, h, 8, 32, w * 4, space,
			(CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little,
			provider, NULL, false, kCGRenderingIntentDefault);
	CGColorSpaceRelease(space);
	CGDataProviderRelease(provider);
	return image;
}
