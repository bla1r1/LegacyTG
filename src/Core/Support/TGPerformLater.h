#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>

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

/// The wait for TGPerformSoon when what arrives is a row's picture.
static const NSTimeInterval kTGPictureBatch = 0.15;

/// The first call starts the wait and the calls before it ends add nothing:
/// pictures arriving one by one are a rebuild per delay, not a rebuild each,
/// and a steady stream of them cannot put it off as TGPerformLater's would.
static inline void TGPerformSoon(id target, SEL selector, NSTimeInterval delay) {
	if (objc_getAssociatedObject(target, selector))
		return;
	objc_setAssociatedObject(target, selector, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	__weak id weakTarget = target;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
			dispatch_get_main_queue(), ^{
		id me = weakTarget;
		if (!me)
			return;
		objc_setAssociatedObject(me, selector, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
		((void (*)(id, SEL))objc_msgSend)(me, selector);
	});
}
