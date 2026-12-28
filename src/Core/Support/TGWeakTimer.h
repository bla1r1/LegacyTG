#import <Foundation/Foundation.h>

/// A repeating timer in the default run loop mode that does not keep `target`
/// alive. NSTimer does: a screen closed with its timer running never reached
/// the `invalidate` in its own dealloc and ticked for the rest of the launch.
/// `selector` takes no argument. The timer ends itself once target is gone.
FOUNDATION_EXPORT NSTimer *TGWeakTimer(NSTimeInterval interval, id target, SEL selector);
