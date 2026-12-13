#import <Foundation/Foundation.h>

/// Restarts a delayed call on target (a debounce). Cancelling drops the run
/// loop's retain on target, and once the screen is closed that retain is the
/// last one: ARC does not retain self inside a method, so the perform right
/// after the cancel messaged a freed object (topicsChanged: on iOS 6,
/// 13 Dec 2026). The precise-lifetime local holds target until the new
/// request has retained it. modes nil = the default run loop mode.
static inline void TGPerformLater(id target, SEL selector, NSTimeInterval delay,
		NSArray *modes) {
	__attribute__((objc_precise_lifetime)) id keep = target;
	[NSObject cancelPreviousPerformRequestsWithTarget:keep selector:selector object:nil];
	if (modes)
		[keep performSelector:selector withObject:nil afterDelay:delay inModes:modes];
	else
		[keep performSelector:selector withObject:nil afterDelay:delay];
}
