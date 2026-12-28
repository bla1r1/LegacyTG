//
// TGWeakTimerTests.m - a chat closed over a live location, or with music
// playing, and a story whose caption was edited, all stayed in memory: the
// repeating timer held the screen whose dealloc was to stop it.
#import "TGTestRunner.h"
#import "TGWeakTimer.h"

static int gTimerTicks;
static BOOL gTimerScreenDead;

@interface TGTimerScreen : NSObject
@property (nonatomic, strong) NSTimer *timer;
@end

@implementation TGTimerScreen
- (void)tick { gTimerTicks++; }
- (void)dealloc { gTimerScreenDead = YES; }
@end

@interface TGWeakTimerTests : XCTestCase @end

@implementation TGWeakTimerTests

- (void)testClosedScreen_IsFreedWithItsTimerRunning {
	gTimerTicks = 0;
	gTimerScreenDead = NO;
	NSTimer *timer;
	@autoreleasepool {
		TGTimerScreen *screen = [TGTimerScreen new];
		timer = screen.timer = TGWeakTimer(0.01, screen, @selector(tick));
		[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
		XCTAssertGreaterThan(gTimerTicks, 1, @"it repeats");
	}
	XCTAssertTrue(gTimerScreenDead, @"the timer kept its screen");
	int ticked = gTimerTicks;
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
	XCTAssertEqual(gTimerTicks, ticked);
	XCTAssertFalse(timer.isValid, @"and ends itself");
}

@end
