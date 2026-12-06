#import "TGTestRunner.h"
#import "TGErrorText.h"

@interface TGErrorTextTests : XCTestCase
@end

@implementation TGErrorTextTests

- (void)testKnownCodesMapToSentences {
	XCTAssertEqualObjects(TGErrorTextFromMessage(@"PHONE_CODE_INVALID"),
			@"Invalid code, please try again.");
	XCTAssertEqualObjects(TGErrorTextFromMessage(@"Bad Request: CHAT_ADMIN_REQUIRED"),
			@"You need administrator rights to do this.");
	XCTAssertEqualObjects(TGErrorTextFromMessage(@"PASSWORD_HASH_INVALID"),
			@"Invalid password");
}

/// The sign-in alert used to carry TDLib's own text ("PHONE_NUMBER_INVALID",
/// "Bad Request: ..."). Official wording only, Login.UnknownError otherwise.
- (void)testLoginErrorsUseOfficialPhrases {
	XCTAssertEqualObjects(TGLoginErrorTextFromMessage(@"PHONE_NUMBER_INVALID"),
			@"Invalid phone number, please try again.");
	XCTAssertEqualObjects(TGLoginErrorTextFromMessage(@"Bad Request: PHONE_CODE_EXPIRED"),
			@"Code expired, please start over.");
	XCTAssertEqualObjects(TGLoginErrorTextFromMessage(@"FLOOD_WAIT_300"),
			@"Too many attempts, please try again later.");
	XCTAssertEqualObjects(TGLoginErrorTextFromMessage(@"Too Many Requests: retry after 15"),
			@"Too many attempts, please try again later.");
	XCTAssertEqualObjects(TGLoginErrorTextFromMessage(@"Some English sentence from TDLib"),
			@"An error occurred, please try again later.");
	XCTAssertEqualObjects(TGLoginErrorTextFromMessage(nil),
			@"An error occurred, please try again later.");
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
