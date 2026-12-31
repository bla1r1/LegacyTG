//
// TGEmojiPictures.m
//
#import "TGEmojiPictures.h"

static NSString *sFontPath, *sMapPath;
static NSData *sFont;                     // the face, mapped
static NSData *sMap;                      // "1F1FA-1F1E6 123[ t]" lines, sorted, mapped
static NSData *sLines;                    // where each line starts, uint32_t
static NSUInteger sLongest;               // most code points in one sequence
static NSIndexSet *sFirsts;               // every sequence's first code point
static const uint8_t *sStrike;            // the sbix strike's start
static uint32_t sGlyphCount;
static NSLock *sLoadLock;

static uint32_t TGPicU32(const uint8_t *p) { return (uint32_t)p[0] << 24 | p[1] << 16 | p[2] << 8 | p[3]; }
static uint16_t TGPicU16(const uint8_t *p) { return (uint16_t)(p[0] << 8 | p[1]); }

void TGEmojiPicturesUseFiles(NSString *fontPath, NSString *mapPath) {
	sFontPath = [fontPath copy];
	sMapPath = [mapPath copy];
	sFont = nil;
	sLines = nil;
}

static BOOL (*sTextFaceHas)(UTF32Char) = NULL;

void TGEmojiPicturesSetTextFaces(BOOL (*has)(UTF32Char)) {
	sTextFaceHas = has;
}

BOOL TGEmojiPicturesActive(void) {
#if TARGET_OS_IPHONE
	return NSFoundationVersionNumber > NSFoundationVersionNumber_iOS_6_1 &&
			NSFoundationVersionNumber < NSFoundationVersionNumber_iOS_8_0;
#else
	return NO;
#endif
}

BOOL TGEmojiPicturesReplaceFace(void) {
#if TARGET_OS_IPHONE
	return NSFoundationVersionNumber < NSFoundationVersionNumber_iOS_8_0;
#else
	return NO;
#endif
}

/// Reads the table and finds the strike once. Any thread: the text is laid
/// out off the main thread too.
static BOOL TGEmojiPicturesLoad(void) {
	static dispatch_once_t once;
	dispatch_once(&once, ^{ sLoadLock = [[NSLock alloc] init]; });
	[sLoadLock lock];
	if (!sLines){
		NSString *fontPath = sFontPath ?: [[NSBundle mainBundle]
				pathForResource:@"AppleColorEmojiCompat" ofType:@"ttf"];
		NSString *mapPath = sMapPath ?: [[NSBundle mainBundle]
				pathForResource:@"AppleColorEmojiCompat" ofType:@"map"];
		NSData *font = fontPath ? [NSData dataWithContentsOfFile:fontPath
				options:NSDataReadingMappedIfSafe error:NULL] : nil;
		NSData *map = mapPath ? [NSData dataWithContentsOfFile:mapPath
				options:NSDataReadingMappedIfSafe error:NULL] : nil;
		const uint8_t *b = font.bytes;
		uint32_t sbix = 0, maxp = 0;
		if (font.length > 12)
			for (uint16_t i = 0; i < TGPicU16(b + 4) && 12 + 16 * (i + 1) <= font.length; i++){
				const uint8_t *record = b + 12 + 16 * i;
				if (!memcmp(record, "sbix", 4)) sbix = TGPicU32(record + 8);
				if (!memcmp(record, "maxp", 4)) maxp = TGPicU32(record + 8);
			}
		if (sbix && maxp && sbix + 12 < font.length && maxp + 6 < font.length && map.length){
			sGlyphCount = TGPicU16(b + maxp + 4);
			sStrike = b + sbix + TGPicU32(b + sbix + 8);
			// Bytes, not strings: a dictionary of the 3782 lines took 1.9 s on an
			// iPod touch 4, inside the first message with an emoji in it.
			const char *text = map.bytes;
			NSUInteger length = map.length, longest = 1;
			NSMutableData *lines = [NSMutableData dataWithCapacity:4096 * sizeof(uint32_t)];
			NSMutableIndexSet *firsts = [NSMutableIndexSet indexSet];
			for (NSUInteger at = 0; at < length; at++){
				uint32_t start = (uint32_t)at, first = 0;
				NSUInteger scalars = 1;
				for (; at < length && text[at] != ' ' && text[at] != '\n'; at++){
					if (text[at] == '-')
						scalars++;
					else if (scalars == 1)
						first = first * 16 + (uint32_t)(text[at] <= '9' ? text[at] - '0' : text[at] - 'A' + 10);
				}
				if (at > start && at < length && text[at] == ' '){
					[lines appendBytes:&start length:sizeof(start)];
					[firsts addIndex:first];
					longest = MAX(longest, scalars);
				}
				while (at < length && text[at] != '\n')
					at++;
			}
			sFont = font;
			sMap = map;
			sFirsts = firsts;
			sLongest = longest;
			sLines = lines;
		}
	}
	BOOL ready = sLines != nil;
	[sLoadLock unlock];
	return ready;
}

static NSString *TGEmojiKey(const UTF32Char *scalars, NSUInteger count) {
	NSMutableString *key = [NSMutableString string];
	for (NSUInteger i = 0; i < count; i++){
		if (scalars[i] == 0xFE0F)
			continue;
		[key appendFormat:key.length ? @"-%X" : @"%X", (unsigned)scalars[i]];
	}
	return key;
}

/// The glyph of a sequence, -1 when the face has none; `textDefault` is set for
/// a character that is an emoji only with FE0F after it.
static int32_t TGEmojiGlyph(NSString *key, BOOL *textDefault) {
	const char *wanted = key.UTF8String, *text = sMap.bytes;
	const uint32_t *lines = sLines.bytes;
	size_t size = strlen(wanted), end = sMap.length;
	NSUInteger low = 0, high = size ? sLines.length / sizeof(uint32_t) : 0;
	while (low < high){
		NSUInteger middle = (low + high) / 2;
		size_t at = lines[middle];
		int order = strncmp(wanted, text + at, MIN(size, end - at));
		// Equal so far: the line's key ends here, or it is a longer one.
		if (!order && (at + size >= end || text[at + size] != ' '))
			order = -1;
		if (order < 0)
			high = middle;
		else if (order > 0)
			low = middle + 1;
		else {
			int32_t glyph = 0;
			for (at += size + 1; at < end && text[at] >= '0' && text[at] <= '9'; at++)
				glyph = glyph * 10 + (text[at] - '0');
			if (textDefault)
				*textDefault = at < end && text[at] == ' ';
			return glyph;
		}
	}
	return -1;
}

/// The PNG where it lies in the mapped face; NULL when it has none.
static const uint8_t *TGEmojiPNGForKey(NSString *key, NSUInteger *length) {
	if (!TGEmojiPicturesLoad())
		return NULL;
	int32_t glyph = TGEmojiGlyph(key, NULL);
	uint32_t g = (uint32_t)glyph;
	if (glyph < 0 || g >= sGlyphCount)
		return NULL;
	const uint8_t *end = (const uint8_t *)sFont.bytes + sFont.length;
	if (sStrike + 8 + 4 * (g + 1) + 4 > end)
		return NULL;
	uint32_t from = TGPicU32(sStrike + 4 + 4 * g), to = TGPicU32(sStrike + 8 + 4 * g);
	if (to <= from + 8 || sStrike + to > end)
		return NULL;
	const uint8_t *data = sStrike + from;
	if (memcmp(data + 4, "png ", 4))
		return NULL;
	*length = to - from - 8;
	return data + 8;
}

/// The scalars of `text` and where each starts in UTF-16.
static NSUInteger TGEmojiScalars(NSString *text, UTF32Char *scalars, NSUInteger *starts, NSUInteger capacity) {
	NSUInteger n = 0, length = text.length;
	for (NSUInteger i = 0; i < length && n < capacity; ){
		unichar u = [text characterAtIndex:i];
		UTF32Char c = u;
		NSUInteger width = 1;
		if (CFStringIsSurrogateHighCharacter(u) && i + 1 < length){
			unichar low = [text characterAtIndex:i + 1];
			if (CFStringIsSurrogateLowCharacter(low)){
				c = CFStringGetLongCharacterForSurrogatePair(u, low);
				width = 2;
			}
		}
		scalars[n] = c;
		starts[n] = i;
		n++;
		i += width;
	}
	starts[n] = MIN(length, n ? starts[n - 1] + (scalars[n - 1] > 0xFFFF ? 2 : 1) : 0);
	return n;
}

static const uint8_t *TGEmojiPNGBytes(NSString *sequence, NSUInteger *length) {
	if (!sequence.length)
		return NULL;
	UTF32Char scalars[32];
	NSUInteger starts[33];
	NSUInteger n = TGEmojiScalars(sequence, scalars, starts, 32);
	return TGEmojiPNGForKey(TGEmojiKey(scalars, n), length);
}

NSData *TGEmojiPicturePNG(NSString *sequence) {
	NSUInteger length = 0;
	const uint8_t *png = TGEmojiPNGBytes(sequence, &length);
	// A copy: the picture must not point into the mapped face.
	return png ? [NSData dataWithBytes:png length:length] : nil;
}

BOOL TGEmojiPictureExists(NSString *sequence) {
	NSUInteger length = 0;
	return TGEmojiPNGBytes(sequence, &length) != NULL;
}

#if TARGET_OS_IPHONE
static NSCache *TGEmojiPictureCache(void) {
	static NSCache *cache;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		cache = [[NSCache alloc] init];
		// ponytail: 4 MB of drawn pictures, ~250 at body size on a 2x screen.
		cache.totalCostLimit = 4 * 1024 * 1024;
	});
	return cache;
}

UIImage *TGEmojiPicture(NSString *sequence, CGFloat side) {
	if (!sequence.length || side <= 0)
		return nil;
	CGFloat quantised = ceilf(side);
	NSString *cacheKey = [NSString stringWithFormat:@"%@|%.0f", sequence, quantised];
	UIImage *hit = [TGEmojiPictureCache() objectForKey:cacheKey];
	if (hit)
		return hit;
	NSData *png = TGEmojiPicturePNG(sequence);
	UIImage *source = png ? [UIImage imageWithData:png] : nil;
	if (!source)
		return nil;
	// Drawn once at the size it is shown: a 32 px strike scaled on every
	// frame would be the same work CoreText did, again and again.
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(quantised, quantised), NO, 0);
	[source drawInRect:CGRectMake(0, 0, quantised, quantised)];
	UIImage *picture = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	if (picture)
		[TGEmojiPictureCache() setObject:picture forKey:cacheKey
				cost:(NSUInteger)(quantised * quantised * picture.scale * picture.scale * 4)];
	return picture;
}

#else
// The host suite checks the face and the matching; it has nothing to draw with.
UIImage *TGEmojiPicture(NSString *sequence, CGFloat side) { return nil; }
#endif

/// How many scalars a sequence that starts here can have: it goes on only
/// through a joiner, a selector, a skin tone, a tag, a keycap or the second
/// letter of a flag. Trying every length up to the table's longest wrote up to
/// 13 keys for each emoji: 1.5 s of the freezes in 4 minutes on an iPod touch 4.
static NSUInteger TGEmojiReach(const UTF32Char *s, NSUInteger count) {
	NSUInteger len = 1, keyed = 1;   // a selector is in no key
	UTF32Char last = s[0];
	for (; len < count; len++){
		UTF32Char c = s[len];
		if (c == 0xFE0F)
			continue;
		BOOL flag = keyed == 1 && last >= 0x1F1E6 && last <= 0x1F1FF && c >= 0x1F1E6 && c <= 0x1F1FF;
		if (!flag && last != 0x200D && c != 0x200D && c != 0x20E3 && !(c >= 0x1F3FB && c <= 0x1F3FF) &&
				!(c >= 0xE0020 && c <= 0xE007F))
			break;
		last = c;
		keyed++;
	}
	return len;
}

NSArray *TGEmojiPictureRanges(NSString *text) {
	if (!text.length || !TGEmojiPicturesLoad())
		return @[];
	NSUInteger capacity = text.length;
	UTF32Char *scalars = malloc(sizeof(UTF32Char) * capacity);
	NSUInteger *starts = malloc(sizeof(NSUInteger) * (capacity + 1));
	NSUInteger n = TGEmojiScalars(text, scalars, starts, capacity);
	NSMutableArray *ranges = nil;
	for (NSUInteger i = 0; i < n; ){
		// Most of a message is letters no sequence starts with; a digit, # or
		// * starts one only as a keycap, with U+20E3 (and maybe FE0F) after.
		UTF32Char c = scalars[i];
		BOOL couldStart = [sFirsts containsIndex:c] && (c >= 0xA9 ||
				(i + 1 < n && (scalars[i + 1] == 0x20E3 || scalars[i + 1] == 0xFE0F)));
		NSUInteger matched = 0;
		if (couldStart)
			for (NSUInteger len = TGEmojiReach(scalars + i, MIN(sLongest + 4, n - i)); len >= 1 && !matched; len--){
				NSString *key = TGEmojiKey(scalars + i, len);
				BOOL textDefault = NO;
				if (!key.length || TGEmojiGlyph(key, &textDefault) < 0)
					continue;
				BOOL followedBySelector = i + len < n && scalars[i + len] == 0xFE0F;
				BOOL hasSelector = followedBySelector;
				for (NSUInteger k = i; k < i + len; k++)
					if (scalars[k] == 0xFE0F) hasSelector = YES;
				// With no text face for it there is no text form to keep: handed to
				// the system font instead, one bare U+1F6CD or U+23F8, as sticker sets
				// name them, sent iOS 6 through every font on disk for 3.4 s of an
				// iPod touch 4.
				if (textDefault && !hasSelector && (sTextFaceHas ? sTextFaceHas(scalars[i]) : scalars[i] <= 0xFFFF))
					continue;
				matched = len;
				while (i + matched < n && scalars[i + matched] == 0xFE0F)
					matched++;
			}
		if (matched){
			if (!ranges)
				ranges = [NSMutableArray array];
			[ranges addObject:[NSValue valueWithRange:NSMakeRange(starts[i],
					starts[i + matched] - starts[i])]];
			i += matched;
		} else {
			i++;
		}
	}
	free(scalars);
	free(starts);
	return ranges ?: @[];
}

#if TARGET_OS_IPHONE
NSAttributedString *TGEmojiPictureText(NSAttributedString *text, UIFont *font) {
	// Inline pictures are iOS 7 TextKit: iOS 6 has a private NSTextAttachment
	// without bounds and no attachment string. TGEmojiPicturesActive() keeps
	// iOS 6 out already; this keeps the function safe on its own.
	Class attachmentClass = NSClassFromString(@"NSTextAttachment");
	if (!text.length || !font || !attachmentClass ||
			![attachmentClass instancesRespondToSelector:@selector(setBounds:)] ||
			![NSAttributedString respondsToSelector:@selector(attributedStringWithAttachment:)])
		return nil;
	NSArray *ranges = TGEmojiPictureRanges(text.string);
	if (!ranges.count)
		return nil;
	// One line high, sitting on the descender like the custom emoji do.
	CGFloat side = MAX(ceilf(font.ascender - font.descender), ceilf(font.pointSize * 1.2f));
	NSMutableAttributedString *out = [text mutableCopy];
	for (NSValue *value in ranges.reverseObjectEnumerator){
		NSRange range = value.rangeValue;
		// A spoiler hides its text by painting the letters the plate's
		// colour; a picture would show through it, so the emoji stays text.
		NSDictionary *around = [text attributesAtIndex:range.location effectiveRange:NULL];
		UIColor *ink = around[NSForegroundColorAttributeName];
		if (ink && [ink isEqual:around[NSBackgroundColorAttributeName]])
			continue;
		UIImage *picture = TGEmojiPicture([text.string substringWithRange:range], side);
		if (!picture)
			continue;
		// ios7-guarded: the respondsToSelector: checks at the top of this function.
		NSTextAttachment *attachment = [[attachmentClass alloc] init];
		attachment.image = picture;
		attachment.bounds = CGRectMake(0, font.descender, side, side);
		NSMutableAttributedString *glyph = [[NSAttributedString
				attributedStringWithAttachment:attachment] mutableCopy];
		// The text around it keeps its colour and links for copying and taps.
		[glyph addAttributes:around range:NSMakeRange(0, glyph.length)];
		[glyph addAttribute:@"TGEmojiPictureText" value:[text.string substringWithRange:range]
				range:NSMakeRange(0, glyph.length)];
		[out replaceCharactersInRange:range withAttributedString:glyph];
	}
	return out;
}
#else
NSAttributedString *TGEmojiPictureText(NSAttributedString *text, UIFont *font) { return nil; }
#endif
