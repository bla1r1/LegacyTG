//
// TGPerformLaterTests.m - a debounce on a closed screen. The forum topic list
// crashed on iOS 6 when an update arrived after it was popped: the pending
// perform held the last retain, the cancel dropped it, and the next line
// messaged the freed screen.
#import "TGTestRunner.h"
#import "TGPerformLater.h"
#import "TGPerf.h"
#include <unistd.h>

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

@interface TGSoonTarget : NSObject
@property (nonatomic) NSUInteger rebuilds;
- (void)rebuild;
@end

@implementation TGSoonTarget
- (void)rebuild { self.rebuilds++; }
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

/// Thirty covers of a sticker list came one by one, and each rebuilt the list.
- (void)testPicturesArrivingOneByOne_AreOneRebuildPerDelay {
	TGSoonTarget *t = [TGSoonTarget new];
	for (int i = 0; i < 30; i++)
		TGPerformSoon(t, @selector(rebuild), 0.02);
	XCTAssertEqual(t.rebuilds, 0u);
	[[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
	XCTAssertEqual(t.rebuilds, 1u);
	TGPerformSoon(t, @selector(rebuild), 0.02);
	[[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
	XCTAssertEqual(t.rebuilds, 2u, @"the next picture after the wait asks again");
}

/// NSLog waited for syslogd, 639 ms once. The line that took its place is in
/// stderr when the call returns, written as the bench scripts read it.
- (void)testLogLine_IsInStderrWhenTheCallReturns {
	int ends[2], terminal = dup(STDERR_FILENO);
	XCTAssertEqual(pipe(ends), 0);
	dup2(ends[1], STDERR_FILENO);
	TGLog(@"opened %d %@", 3, @"\u0447\u0430\u0442\u0430");
	dup2(terminal, STDERR_FILENO);
	close(terminal);
	close(ends[1]);
	char line[256] = {0};
	read(ends[0], line, sizeof(line) - 1);
	close(ends[0]);
	NSRange found = [@(line) rangeOfString:@"^\\d{4}-\\d\\d-\\d\\d \\d\\d:\\d\\d:\\d\\d\\.\\d{3} \\S+\\[\\d+:[0-9a-f]+\\] "
			@"opened 3 \u0447\u0430\u0442\u0430\n$" options:NSRegularExpressionSearch];
	XCTAssertEqual(found.location, (NSUInteger)0, @"%s", line);
}

@end
