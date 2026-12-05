//
// TGAvatarTrimBar.h - the strip of frames under a video avatar's crop: two
// handles for the part that is kept, and between them the frame it shows
// while it stands still.
//
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import "TGUIFormat.h"

@interface TGAvatarTrimBar : UIView

- (instancetype)initWithAsset:(AVAsset *)asset longest:(NSTimeInterval)longest;

@property (nonatomic, readonly) TGTrim trim;
/// A part is being dragged to `time`; `done` once, when the finger lifts.
@property (nonatomic, copy) void (^dragged)(TGTrimPart part, NSTimeInterval time, BOOL done);

+ (CGFloat)height;

@end
