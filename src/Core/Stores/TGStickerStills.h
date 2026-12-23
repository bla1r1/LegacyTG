//
// TGStickerStills - the first frame of any sticker file (WebP, TGS, WebM) for
// a grid that shows many: loaded when asked for, few kept.
//
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

@interface TGStickerStills : NSObject
/// The picture if it is held; otherwise nil, and `done` with it later, on the
/// main thread. Nothing is called for a file that cannot be drawn.
+ (id)stillOfFile:(NSInteger)fileId side:(CGFloat)side done:(void (^)(id image))done;
/// The same for a file on disk; any thread.
+ (id)stillAtPath:(NSString *)path side:(CGFloat)side;
@end
