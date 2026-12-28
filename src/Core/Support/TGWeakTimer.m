#import "TGWeakTimer.h"

@interface TGWeakTimerTarget : NSObject {
@public
	__weak id _target;
	SEL _selector;
}
@end

@implementation TGWeakTimerTarget

- (void)fire:(NSTimer *)timer {
	id target = _target;
	if (!target){
		[timer invalidate];
		return;
	}
	((void (*)(id, SEL))[target methodForSelector:_selector])(target, _selector);
}

@end

NSTimer *TGWeakTimer(NSTimeInterval interval, id target, SEL selector) {
	TGWeakTimerTarget *middle = [[TGWeakTimerTarget alloc] init];
	middle->_target = target;
	middle->_selector = selector;
	return [NSTimer scheduledTimerWithTimeInterval:interval target:middle
			selector:@selector(fire:) userInfo:nil repeats:YES];
}
