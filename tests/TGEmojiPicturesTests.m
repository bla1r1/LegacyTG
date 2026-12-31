//
// TGEmojiPicturesTests.m - iOS 7's emoji pictures, read from the repository's
// face and table: the PNG bytes come out of sbix, and the matcher finds whole
// sequences (flags, keycaps, ZWJ families) and leaves text characters alone.
//
#import "TGTestRunner.h"
#import "TGEmojiPictures.h"

@interface TGEmojiPicturesTests : XCTestCase @end

static NSArray *TGPicRanges(NSString *text) {
	TGEmojiPicturesUseFiles(@"resources/fonts/AppleColorEmojiCompat.ttf",
			@"resources/fonts/AppleColorEmojiCompat.map");
	NSMutableArray *found = [NSMutableArray array];
	for (NSValue *range in TGEmojiPictureRanges(text))
		[found addObject:[text substringWithRange:range.rangeValue]];
	return found;
}

@implementation TGEmojiPicturesTests

- (void)testAPictureIsTheFacePNG {
	TGPicRanges(@"");
	NSData *png = TGEmojiPicturePNG(@"\U0001F973");
	XCTAssertTrue(png.length > 100);
	XCTAssertEqual(memcmp(png.bytes, "\x89PNG", 4), 0);
	XCTAssertNil(TGEmojiPicturePNG(@"A"));
}

- (void)testWholeSequencesAreFound {
	NSArray *found = TGPicRanges(@"Hi \U0001F973\U0001F1FA\U0001F1E6 1️⃣ "
			@"\U0001F468‍\U0001F469‍\U0001F467 \U0001F44D\U0001F3FD!");
	NSArray *want = @[@"\U0001F973", @"\U0001F1FA\U0001F1E6", @"1️⃣",
			@"\U0001F468‍\U0001F469‍\U0001F467", @"\U0001F44D\U0001F3FD"];
	XCTAssertEqualObjects(found, want);
}

/// A copyright sign or a plain heart in a sentence is text; with U+FE0F it is
/// the emoji, and the selector goes with it.
- (void)testTextCharactersNeedTheSelector {
	XCTAssertEqualObjects(TGPicRanges(@"© 2026 ❤ 1"), @[]);
	XCTAssertEqualObjects(TGPicRanges(@"❤️"), @[@"❤️"]);
}

static BOOL TGPicTextFaceHas(UTF32Char c) {
	return c == 0x2764 || c == 0x1F170;
}

/// Telegram names a sticker by its emoji without the selector. No text face has
/// U+1F6CD or U+23F8, and left as text one made iOS 6 read every font on disk,
/// 3.4 s.
- (void)testAnEmojiNoTextFaceHasNeedsNoSelector {
	TGEmojiPicturesSetTextFaces(NULL);
	XCTAssertEqualObjects(TGPicRanges(@"a \U0001F6CD \u23F8"), @[@"\U0001F6CD"]);
	TGEmojiPicturesSetTextFaces(TGPicTextFaceHas);
	XCTAssertEqualObjects(TGPicRanges(@"\U0001F6CD\u23F8 \u2764 \U0001F170"), (@[@"\U0001F6CD", @"\u23F8"]));
	XCTAssertEqualObjects(TGPicRanges(@"\u2764\uFE0F"), @[@"\u2764\uFE0F"]);
	TGEmojiPicturesSetTextFaces(NULL);
}

/// The table is searched by halves, so a line out of byte order is never found.
- (void)testEveryLineOfTheTableIsFound {
	TGPicRanges(@"");
	NSString *map = [NSString stringWithContentsOfFile:@"resources/fonts/AppleColorEmojiCompat.map"
			encoding:NSUTF8StringEncoding error:NULL];
	NSUInteger lines = 0, found = 0, whole = 0;
	for (NSString *line in [map componentsSeparatedByString:@"\n"]) {
		if (!line.length)
			continue;
		NSMutableString *emoji = [NSMutableString string];
		for (NSString *hex in [[line componentsSeparatedByString:@" "][0] componentsSeparatedByString:@"-"]) {
			UTF32Char c = (UTF32Char)strtoul(hex.UTF8String, NULL, 16);
			UniChar units[2];
			BOOL pair = CFStringGetSurrogatePairForLongCharacter(c, units);
			if (!pair)
				units[0] = (UniChar)c;
			[emoji appendString:[NSString stringWithCharacters:units length:pair ? 2 : 1]];
		}
		lines++;
		if (TGEmojiPicturePNG(emoji))
			found++;
		// In a text between two others: the search must reach its end and stop.
		NSString *text = [NSString stringWithFormat:@"\U0001F600%@\uFE0F\U0001F600", emoji];
		NSArray *ranges = TGEmojiPictureRanges(text);
		if (ranges.count == 3 && NSEqualRanges([ranges[1] rangeValue], NSMakeRange(2, emoji.length + 1)))
			whole++;
	}
	XCTAssertEqual(whole, lines);
	XCTAssertTrue(lines > 3000);
	// The face holds an empty glyph for 23 (skin-toned water polo and the like).
	XCTAssertEqual(lines - found, (NSUInteger)23);
}

- (void)testPlainTextHasNone {
	XCTAssertEqualObjects(TGPicRanges(@"Привет, как дела? 123 #tag *bold*"), @[]);
}

@end
