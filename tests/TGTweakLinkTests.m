//
// TGTweakLinkTests.m - the app's end of the SpringBoard tweak, with the test
// playing SpringBoard over the same Darwin notifications.
//
#import "TGTestRunner.h"
#import "TGTweakLink.h"
#import "TGTweakProtocol.h"
#include <notify.h>
#include <unistd.h>

@interface TGTweakLinkTests : XCTestCase
@end

@implementation TGTweakLinkTests

static void spin(NSTimeInterval seconds) {
	[[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static void say(const char *note, uint64_t state) {
	int token;
	notify_register_check(note, &token);
	notify_set_state(token, state);
	notify_post(note);
	spin(0.2);
	notify_cancel(token);
}

static NSDictionary *callFile(void) {
	NSString *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES)[0];
	return [NSDictionary dictionaryWithContentsOfFile:[caches stringByAppendingPathComponent:@TG_TWEAK_CALL_FILE]];
}

/// The state outlives the process it was set for: a hold on the last launch's
/// pid read as ours would leave TDLib open in an app about to be suspended.
- (void)testHoldCountsOnlyForThisProcess {
	TGTweakLink *link = [[TGTweakLink alloc] init];
	__block int changes = 0;
	link.onHoldChanged = ^{ changes++; };
	say(TG_TWEAK_NOTE_STATUS, 0);
	XCTAssertFalse(link.installed);
	say(TG_TWEAK_NOTE_STATUS, TGTweakPack(getpid() + 1, TGTweakLoaded | TGTweakHolding));
	XCTAssertTrue(link.installed);
	XCTAssertFalse(link.holdsApp);
	XCTAssertEqual(changes, 0);
	say(TG_TWEAK_NOTE_STATUS, TGTweakPack(getpid(), TGTweakLoaded | TGTweakHolding));
	XCTAssertTrue(link.holdsApp);
	XCTAssertEqual(changes, 1);
	say(TG_TWEAK_NOTE_STATUS, 0);
	XCTAssertFalse(link.holdsApp);
	XCTAssertEqual(changes, 2);
}

/// Any app on the phone can post "answer"; only the tweak has read the key.
- (void)testButtonNeedsTheKeyOfTheCall {
	TGTweakLink *link = [[TGTweakLink alloc] init];
	__block int answers = 0, hangUps = 0;
	link.onAnswer = ^{ answers++; };
	link.onHangUp = ^{ hangUps++; };
	say(TG_TWEAK_NOTE_ANSWER, 0);
	XCTAssertEqual(answers, 0);
	[link showCall:@{@"name" : @"Anna"} refused:nil];
	uint64_t key = [callFile()[@"key"] unsignedLongLongValue];
	XCTAssertEqualObjects(callFile()[@"name"], @"Anna");
	XCTAssertTrue(key != 0);
	say(TG_TWEAK_NOTE_ANSWER, key ^ 1);
	XCTAssertEqual(answers, 0);
	say(TG_TWEAK_NOTE_ANSWER, key);
	XCTAssertEqual(answers, 1);
	say(TG_TWEAK_NOTE_HANGUP, key);
	XCTAssertEqual(hangUps, 1);
	[link endCall];
	XCTAssertNil(callFile());
	say(TG_TWEAK_NOTE_ANSWER, key);
	XCTAssertEqual(answers, 1);
}

/// A tweak that cannot draw must not swallow the call: the notification rings.
- (void)testCallFallsBackWhenTheScreenDoesNotCome {
	TGTweakLink *link = [[TGTweakLink alloc] init];
	__block int refused = 0;
	say(TG_TWEAK_NOTE_STATUS, TGTweakPack(getpid(), TGTweakLoaded));
	[link showCall:@{} refused:^{ refused++; }];
	spin(1.8);
	XCTAssertEqual(refused, 1);
	XCTAssertFalse(link.callShown);
	[link showCall:@{} refused:^{ refused++; }];
	say(TG_TWEAK_NOTE_STATUS, TGTweakPack(getpid(), TGTweakLoaded | TGTweakShowing));
	spin(1.8);
	XCTAssertEqual(refused, 1);
	[link endCall];
	say(TG_TWEAK_NOTE_STATUS, 0);
}

/// An app that dies at launch is not started in a loop.
- (void)testRelaunchBacksOff {
	double delay = 0;
	for (int i = 0; i < 12; i++)
		delay = TGTweakRelaunchDelay(3, delay);
	XCTAssertEqual(delay, 900.0);
	XCTAssertEqual(TGTweakRelaunchDelay(3, 5), 10.0);
	XCTAssertEqual(TGTweakRelaunchDelay(3600, 900), 5.0);
}

@end
