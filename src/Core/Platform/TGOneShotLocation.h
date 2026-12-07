//
// TGOneShotLocation - one fix of where the device is, for a screen that needs
// a point once (a poll's location media) and not a live track.
//
#import <CoreLocation/CoreLocation.h>

@interface TGOneShotLocation : NSObject
/// `done` runs on the main queue with a fix, or nil and the reason.
+ (void)locate:(void (^)(CLLocation *location, NSString *error))done;
@end
