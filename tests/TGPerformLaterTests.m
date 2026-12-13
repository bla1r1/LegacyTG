//
// TGPerformLaterTests.m - a debounce on a closed screen. The forum topic list
// crashed on iOS 6 when an update arrived after it was popped: the pending
// perform held the last retain, the cancel dropped it, and the next line
// messaged the freed screen.
#import "TGTestRunner.h"
#import "TGPerformLater.h"

static BOOL gDebounceDead;

@interface TGDebounceTarget : NSObject
@property (nonatomic) BOOL deadMidCall;
- (void)changed;
@end

@implementation TGDebounceTarget
- (void)dealloc { gDebounceDead = YES; }
- (void)reload {}
- (void)changed {
	TGPerformLater(self, @selector(reload), 30, nil);
	// The screen must still be alive here: the old code freed it in the cancel.
	if (gDebounceDead)
		NSLog(@"freed mid-call");
	self.deadMidCall = gDebounceDead;
}
@end

@interface TGPerformLaterTests : XCTestCase @end

@implementation TGPerformLaterTests

- (void)testCancelOnAClosedScreen_KeepsItAliveUntilTheNewRequest {
	gDebounceDead = NO;
	__unsafe_unretained TGDebounceTarget *weakOne;
	@autoreleasepool {
		TGDebounceTarget *t = [TGDebounceTarget new];
		weakOne = t;
		[t performSelector:@selector(reload) withObject:nil afterDelay:30];
	}
	// The screen is popped: only the pending request holds it now.
	XCTAssertFalse(gDebounceDead);
	[weakOne changed];
	XCTAssertFalse(gDebounceDead, @"debounce freed its own target mid-call");
	XCTAssertFalse(weakOne.deadMidCall);
	[NSObject cancelPreviousPerformRequestsWithTarget:weakOne];
	XCTAssertTrue(gDebounceDead);
}

@end
