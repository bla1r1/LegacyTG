#import "TGTestRunner.h"
#import "TGErrorText.h"

@interface TGErrorTextTests : XCTestCase
@end

@implementation TGErrorTextTests

- (void)testKnownCodesMapToSentences {
	XCTAssertEqualObjects(TGErrorTextFromMessage(@"PHONE_CODE_INVALID"),
			@"The code you entered is invalid.");
	XCTAssertEqualObjects(TGErrorTextFromMessage(@"Bad Request: CHAT_ADMIN_REQUIRED"),
			@"You need administrator rights to do this.");
	XCTAssertEqualObjects(TGErrorTextFromMessage(@"PASSWORD_HASH_INVALID"),
			@"The password is incorrect.");
}

- (void)testFloodWaitFormatsSeconds {
	XCTAssertEqualObjects(TGErrorTextFromMessage(@"FLOOD_WAIT_42"),
			@"Too many requests. Please wait 42 seconds.");
	XCTAssertEqualObjects(TGErrorTextFromMessage(@"Too Many Requests: retry after 15"),
			@"Too many requests. Please wait 15 seconds.");
}

- (void)testUnknownRawCodeFallsBackToDefault {
	XCTAssertEqualObjects(TGErrorTextFromMessage(@"SOME_UNKNOWN_TDLIB_CODE"),
			@"Telegram refused that.");
	XCTAssertEqualObjects(TGErrorTextFromMessage(@"Bad Request: INTERNAL_WEIRD_ERROR"),
			@"Telegram refused that.");
	XCTAssertEqualObjects(TGErrorTextFromTDError(nil),
			@"Telegram refused that.");
	XCTAssertEqualObjects(TGErrorTextFromTDError(@{@"@type": @"error", @"code": @400}),
			@"Telegram refused that.");
}

- (void)testHumanReadableSentencePassesThrough {
	XCTAssertEqualObjects(TGErrorTextFromMessage(@"Can't send messages to this chat"),
			@"Can't send messages to this chat");
}

@end
