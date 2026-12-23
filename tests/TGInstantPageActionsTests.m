// TGInstantPageActionsTests.m - what a tap in the Instant View reader does
// (official InstantPageUI: inline buttons, alignment, the feedback row).
#import "TGTestRunner.h"
#import "TGInstantPageActions.h"
#import "TGInstantTable.h"

@interface TGInstantPageActionsTests : XCTestCase @end

@implementation TGInstantPageActionsTests

- (void)testButtonAction_UrlAndCopy {
	XCTAssertEqualObjects(TGInstantButtonAction(@{ @"type" : @{ @"@type" : @"inlineKeyboardButtonTypeUrl",
			@"url" : @"https://example.com" } }), @"url:https://example.com");
	XCTAssertEqualObjects(TGInstantButtonAction(@{ @"type" : @{ @"@type" : @"inlineKeyboardButtonTypeCopyText",
			@"text" : @"PROMO" } }), @"copy:PROMO");
	XCTAssertNil(TGInstantButtonAction(@{ @"type" : @{ @"@type" : @"inlineKeyboardButtonTypeUser", @"user_id" : @1 } }));
}

/// A table was lines of words with bars between: spans, columns and stripes
/// were lost.
- (void)testTable_SpansWidthsAndStripes {
	NSDictionary *(^cell)(NSInteger, NSInteger, NSInteger) = ^(NSInteger w, NSInteger across, NSInteger down){
		return @{@"w" : @(w), @"colspan" : @(across), @"rowspan" : @(down)}; };
	CGSize (^measure)(NSDictionary *, CGFloat) = ^(NSDictionary *c, CGFloat width){
		return CGSizeMake([c[@"w"] floatValue], 10); };
	CGSize total;
	NSArray *cells = TGInstantTableCells(@[@[cell(20, 1, 2), cell(20, 1, 1)], @[cell(20, 1, 1)], @[cell(30, 2, 1)]],
			YES, 200, CGSizeMake(5, 5), measure, &total);
	XCTAssertEqual(cells.count, (NSUInteger)4);
	XCTAssertEqual(total.width, 200.0f);
	XCTAssertEqual(total.height, 60.0f);
	// The cell under the tall one starts in the second column.
	XCTAssertEqual([cells[2][@"column"] integerValue], (NSInteger)1);
	XCTAssertEqual([cells[2][@"x"] floatValue], 100.0f);
	XCTAssertEqual([cells[0][@"h"] floatValue], 40.0f);
	XCTAssertEqual([cells[3][@"w"] floatValue], 200.0f);
	XCTAssertTrue([cells[0][@"filled"] boolValue] && ![cells[2][@"filled"] boolValue] && [cells[3][@"filled"] boolValue]);
	// Words too wide for the page keep their width, and the table scrolls.
	TGInstantTableCells(@[@[cell(150, 1, 1), cell(150, 1, 1)]], NO, 200, CGSizeMake(5, 5), measure, &total);
	XCTAssertEqual(total.width, 320.0f);
	// Spans the server made up must not hang or crash.
	XCTAssertEqual(TGInstantTableCells(@[@[cell(1, 2000000000, 2000000000)]], NO, 200, CGSizeZero, measure, &total).count, (NSUInteger)1);
	XCTAssertEqual(TGInstantTableCells(@[], NO, 200, CGSizeZero, measure, &total).count, (NSUInteger)0);
}

- (void)testAlignment {
	XCTAssertEqual(TGInstantAlignment(@{ @"@type" : @"pageBlockHorizontalAlignmentLeft" }), 0);
	XCTAssertEqual(TGInstantAlignment(@{ @"@type" : @"pageBlockHorizontalAlignmentRight" }), 2);
	XCTAssertEqual(TGInstantAlignment(nil), 1);
}

- (void)testFeedbackURL {
	XCTAssertEqualObjects(TGInstantFeedbackURL(@{ @"@type" : @"internalLinkTypeBotStart",
			@"bot_username" : @"previews", @"start_parameter" : @"webpage42", @"autostart" : @NO }),
			@"https://t.me/previews?start=webpage42");
	XCTAssertNil(TGInstantFeedbackURL(@{ @"@type" : @"internalLinkTypePublicChat" }));
}

@end
