#import "TGStickerStills.h"
#import <UIKit/UIKit.h>
#import "TGDownloadStore.h"
#import "TGIcons.h"
#import "TGImageLruCache.h"
#import "TGLottieSupport.h"
#import "TGMediaStore.h"
#import "TGTLottie.h"
#import "TGWebMDecoder.h"

/// Three screens of a three-column grid, ~160 KB each at 100 pt @2x.
static const NSUInteger kHeld = 36;

@implementation TGStickerStills

+ (id)stillAtPath:(NSString *)path side:(CGFloat)side {
	CGFloat scale = [UIScreen mainScreen].scale;
	UIImage *image = [TGIcons decodedImageAtPath:path fittingSize:CGSizeMake(side, side) fill:YES scale:scale];
	if (image)
		return image;
	if ([path.pathExtension.lowercaseString isEqualToString:@"webm"])
		return [TGWebMDecoder firstFrameFromFile:path];
	NSData *raw = [NSData dataWithContentsOfFile:path];
	const uint8_t *bytes = (const uint8_t *)raw.bytes;
	if (raw.length < 2 || bytes[0] != 0x1f || bytes[1] != 0x8b)
		return nil;
	NSData *json = TGLottieGunzip(raw);
	TGTLottie *anim = json ? TGTLottieCreate(json, path.lastPathComponent) : NULL;
	if (!anim)
		return nil;
	CGImageRef frame = TGTLottieRender(anim, 0, CGSizeMake(side * scale, side * scale));
	if (frame) {
		image = [UIImage imageWithCGImage:frame scale:scale orientation:UIImageOrientationUp];
		CGImageRelease(frame);
	}
	TGTLottieFree(anim);
	return image;
}

+ (id)stillOfFile:(NSInteger)fileId side:(CGFloat)side done:(void (^)(id))done {
	static TGImageLruCache *held;
	static dispatch_queue_t queue;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		held = [[TGImageLruCache alloc] initWithCapacity:kHeld];
		// One at a time: a TGS frame costs the A4 tens of milliseconds.
		queue = dispatch_queue_create("tg.sticker.stills", DISPATCH_QUEUE_SERIAL);
	});
	if (fileId <= 0)
		return nil;
	NSString *key = [NSString stringWithFormat:@"%ld:%.0f", (long)fileId, side];
	id image = held[key];
	if (image)
		return image;
	[[TGMediaStore shared] downloadFile:fileId priority:TGDownloadPriorityOnScreen completion:^(NSString *path){
		if (!path.length)
			return;
		dispatch_async(queue, ^{
			@autoreleasepool {
				id still = [self stillAtPath:path side:side];
				if (still)
					dispatch_async(dispatch_get_main_queue(), ^{
						held[key] = still;
						if (done) done(still);
					});
			}
		});
	}];
	return nil;
}

@end
