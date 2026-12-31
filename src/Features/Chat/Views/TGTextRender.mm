//
// TGTextRender.mm - see TGTextRender.h.
//
#import "TGTextRender.h"
#import <UIKit/UIKit.h>
#import "TGMessageLayout.h"
#import "TGPerf.h"
#import "TGStyle.h"
#import "TGCapabilities.h"
#import "TGEmojiPictures.h"
#import <CoreText/CoreText.h>
#include <list>
#include <pthread.h>
#include <unordered_map>
#include <vector>

// CoreText fills a frame only as far down as its box: a box exactly as tall
// as UIKit measured the text dropped the last line whenever CoreText needed a
// point more. The layout gets this much room below; the bitmap keeps the box.
static const CGFloat kTGTextOverflow = 4096;

// Under these names the decorations travel past CoreText, which would draw
// an underline itself in some versions and never a strikethrough or a plate.
static NSString *const kTGUnderline = @"TGTextUnderline";
static NSString *const kTGStrike = @"TGTextStrike";
static NSString *const kTGEmojiSeq = @"TGEmojiPictureText";
static NSString *const kTGEmojiSide = @"TGEmojiPictureSide";
static NSString *const kTGEmojiDescender = @"TGEmojiPictureDescender";
// Where it stood: without it equal neighbours share their attributes, CoreText
// joins them into one run, and a run draws one picture.
static NSString *const kTGEmojiPlace = @"TGEmojiPicturePlace";

BOOL TGTextRenderCan(NSAttributedString *text) {
	if (!text.length)
		return NO;
	__block BOOL attachment = NO;
	[text enumerateAttribute:@"NSAttachment" inRange:NSMakeRange(0, text.length) options:0
			usingBlock:^(id value, NSRange range, BOOL *stop) {
		if (value) {
			attachment = YES;
			*stop = YES;
		}
	}];
	return !attachment;
}

#if TARGET_OS_IPHONE
/// The system face for a run set in the emoji one: asked for any glyph's
/// size, CoreText copies that face's whole picture table into the heap.
static UIFont *TGFaceWithoutPictures(UIFont *font) {
	return [font.fontName isEqualToString:TGEmojiFaceName()]
			? [UIFont systemFontOfSize:font.pointSize] : font;
}
#endif

NSAttributedString *TGTextRenderWithEmojiSpacers(NSAttributedString *text) {
	text = TGBoxUndrawableText(text);
#if TARGET_OS_IPHONE
	if (!TGEmojiPicturesActive() && text.length) {
		NSArray *ranges = TGEmojiPictureRanges(text.string);
		if (ranges.count) {
			NSMutableAttributedString *replaced = [text mutableCopy];
			// A text has a face or two: each is measured once.
			UIFont *measured = nil, *face = nil;
			CGFloat side = 0, kern = 0;
			for (NSValue *value in ranges.reverseObjectEnumerator) {
				NSRange range = value.rangeValue;
				NSDictionary *around = [replaced attributesAtIndex:range.location effectiveRange:NULL];
				if (around[@"TGCustomEmojiId"])
					continue;
				UIColor *ink = around[NSForegroundColorAttributeName];
				if (ink && [ink isEqual:around[NSBackgroundColorAttributeName]])
					continue;
				NSString *seq = [replaced.string substringWithRange:range];
				// Only whether there is one: unpacking it here made the first
				// measure of a message cost 20 ms an emoji.
				if (!TGEmojiPictureExists(seq))
					continue;
				UIFont *font = [around[NSFontAttributeName] isKindOfClass:UIFont.class]
						? around[NSFontAttributeName] : TGFontBody();
				if (font != measured) {
					measured = font;
					side = MAX(ceilf(font.ascender - font.descender), ceilf(font.pointSize * 1.2f));
					face = TGEmojiPicturesReplaceFace() ? TGFaceWithoutPictures(font) : font;
					kern = MAX(0.0f, side - [@"@" sizeWithFont:face].width);
				}
				// One dictionary: added to the string one by one, the seven were
				// 0.9 s of the freezes in 4 minutes on an iPod touch 4.
				NSMutableDictionary *style = [around mutableCopy];
				style[NSFontAttributeName] = face;
				style[NSForegroundColorAttributeName] = [UIColor clearColor];
				if (kern > 0.0f)
					style[NSKernAttributeName] = @(kern);
				style[kTGEmojiSeq] = seq;
				style[kTGEmojiSide] = @(side);
				style[kTGEmojiDescender] = @(font.descender);
				style[kTGEmojiPlace] = @(range.location);
				[replaced replaceCharactersInRange:range withAttributedString:
						[[NSAttributedString alloc] initWithString:@"@" attributes:style]];
			}
			text = replaced;
		}
		// What is left in the emoji face has no picture: a dash or a bullet,
		// which that face does not draw either.
		if (TGEmojiPicturesReplaceFace()) {
			NSMutableAttributedString *plain = nil;
			NSRange all = NSMakeRange(0, text.length), range;
			for (NSUInteger i = 0; i < text.length; i = NSMaxRange(range)) {
				UIFont *font = [text attribute:NSFontAttributeName atIndex:i longestEffectiveRange:&range inRange:all];
				if (![font isKindOfClass:UIFont.class] || TGFaceWithoutPictures(font) == font)
					continue;
				if (!plain)
					plain = [text mutableCopy];
				[plain addAttribute:NSFontAttributeName value:TGFaceWithoutPictures(font) range:range];
			}
			if (plain)
				return plain;
		}
	}
#endif
	return text;
}

static void TGRenameStyle(NSMutableDictionary *style, NSString *from, NSString *to) {
	id value = style[from];
	if (!value)
		return;
	[style removeObjectForKey:from];
	if ([value integerValue])
		style[to] = value;
}

/// The string CoreText is given: CTFonts (iOS 6 ignores a UIFont), the fill
/// colour taken from the context so each run's own colour applies, and the
/// decorations renamed so only this file draws them.
static NSAttributedString *TGTextPrepared(NSAttributedString *text) {
	text = TGTextRenderWithEmojiSpacers(text);
	NSMutableAttributedString *out = [text mutableCopy];
	NSRange run;
	for (NSUInteger i = 0; i < text.length; i = NSMaxRange(run)) {
		NSMutableDictionary *style = [[text attributesAtIndex:i effectiveRange:&run] mutableCopy];
		id font = TGCoreTextFont(style[NSFontAttributeName]);
		if (font)
			style[(__bridge NSString *)kCTFontAttributeName] = font;
		style[(__bridge NSString *)kCTForegroundColorFromContextAttributeName] = @YES;
		// UILabel's own paragraph style is a UIKit object, not a CTParagraphStyle.
		[style removeObjectForKey:NSParagraphStyleAttributeName];
		TGRenameStyle(style, NSUnderlineStyleAttributeName, kTGUnderline);
		TGRenameStyle(style, NSStrikethroughStyleAttributeName, kTGStrike);
		[out setAttributes:style range:run];
	}
	return out;
}

/// The layout, top of the text at the top of a box `width` wide and
/// `kTGTextOverflow` taller than `height`. +1.
static CTFrameRef TGFrameCreate(CTFramesetterRef setter, CGFloat width, CGFloat height) {
	CGPathRef path = CGPathCreateWithRect(CGRectMake(0, 0, width, height + kTGTextOverflow), NULL);
	CTFrameRef frame = CTFramesetterCreateFrame(setter, CFRangeMake(0, 0), path, NULL);
	CGPathRelease(path);
	return frame;
}

static CTFrameRef TGTextFrameCreate(NSAttributedString *prepared, CGFloat width, CGFloat height) {
	CTFramesetterRef setter = CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)prepared);
	if (!setter)
		return NULL;
	CTFrameRef frame = TGFrameCreate(setter, width, height);
	CFRelease(setter);
	return frame;
}

/// A label's text as it goes to CoreText, and its framesetter. A label is
/// measured, then drawn, and a row laid out again measures the same words, so
/// the last few are kept: for the main thread alone, as CoreText's layout
/// objects are not for sharing, and only once it is known what is boxed. +1.
static CTFramesetterRef TGLabelSetterCreate(NSAttributedString *text, NSAttributedString **prepared) {
	static NSCache *kept;
	BOOL keeps = [NSThread isMainThread] && TGBoxCoverageKnown();
	NSArray *pair = keeps ? [kept objectForKey:text] : nil;
	if (!pair) {
		NSAttributedString *own = TGTextPrepared(text);
		id setter = CFBridgingRelease(CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)own));
		if (!setter)
			return NULL;
		pair = @[ own, setter ];
		if (keeps) {
			if (!kept) {
				kept = [[NSCache alloc] init];
				kept.countLimit = 32;   // the labels of a screen of chat rows
			}
			[kept setObject:pair forKey:[text copy]];
		}
	}
	*prepared = pair[0];
	return (CTFramesetterRef)CFBridgingRetain(pair[1]);
}

static CGColorRef TGTextColour(id value) {
	if (!value)
		return NULL;
	if (CFGetTypeID((__bridge CFTypeRef)value) == CGColorGetTypeID())
		return (__bridge CGColorRef)value;
	if ([value respondsToSelector:@selector(CGColor)])
		return (CGColorRef)[value CGColor];
	return NULL;
}

static CTFontRef TGRunFont(NSDictionary *attributes) {
	id font = attributes[(__bridge NSString *)kCTFontAttributeName];
	if (font && CFGetTypeID((__bridge CFTypeRef)font) == CTFontGetTypeID())
		return (__bridge CTFontRef)font;
	return NULL;
}

/// One laid-out line drawn at `origin` (CoreText coordinates): plates
/// first, then each run in its own colour with its own decorations.
static void TGDrawLine(CGContextRef ctx, CTLineRef line, CGPoint origin, CGFloat ascent, CGFloat descent,
		CGFloat scale, CGFloat maxTop = 0) {
	CFArrayRef runs = CTLineGetGlyphRuns(line);
	CFIndex runCount = runs ? CFArrayGetCount(runs) : 0;
	for (int pass = 0; pass < 2; pass++) {
		for (CFIndex j = 0; j < runCount; j++) {
			CTRunRef run = (CTRunRef)CFArrayGetValueAtIndex(runs, j);
			NSDictionary *attributes = (__bridge NSDictionary *)CTRunGetAttributes(run);
			CFRange range = CTRunGetStringRange(run);
			CGFloat x = CTLineGetOffsetForStringIndex(line, range.location, NULL);
			CGFloat runAscent = 0, runDescent = 0, runLeading = 0;
			CGFloat width = (CGFloat)CTRunGetTypographicBounds(run, CFRangeMake(0, 0),
					&runAscent, &runDescent, &runLeading);
			if (pass == 0) {
				CGColorRef plate = TGTextColour(attributes[NSBackgroundColorAttributeName]);
				if (plate) {
					CGContextSetFillColorWithColor(ctx, plate);
					CGContextFillRect(ctx, CGRectMake(origin.x + x, origin.y - descent, width, ascent + descent));
				}
				continue;
			}
			NSString *emojiSeq = attributes[kTGEmojiSeq];
			if (emojiSeq.length) {
#if TARGET_OS_IPHONE
				CGFloat side = [attributes[kTGEmojiSide] floatValue];
				CGFloat descender = [attributes[kTGEmojiDescender] floatValue];
				CGFloat drawY = origin.y + descender;
				if (maxTop > 0) {
					if (side > maxTop)
						side = maxTop;
					if (drawY + side > maxTop)
						drawY = MAX((CGFloat)0, maxTop - side);
					if (drawY < 0)
						drawY = 0;
				}
				UIImage *pic = TGEmojiPicture(emojiSeq, side);
				if (pic.CGImage)
					CGContextDrawImage(ctx, CGRectMake(origin.x + x, drawY, side, side), pic.CGImage);
#endif
			} else {
				CGColorRef fill = TGTextColour(attributes[NSForegroundColorAttributeName]);
				if (fill)
					CGContextSetFillColorWithColor(ctx, fill);
				else
					CGContextSetGrayFillColor(ctx, 0, 1);
				CGContextSetTextPosition(ctx, origin.x, origin.y);
				CTRunDraw(run, ctx, CFRangeMake(0, 0));
			}
			CTFontRef font = TGRunFont(attributes);
			CGFloat thickness = font ? MAX(CTFontGetUnderlineThickness(font), 1 / scale) : 1 / scale;
			if ([attributes[kTGUnderline] integerValue]) {
				CGFloat y = origin.y + (font ? CTFontGetUnderlinePosition(font) : -1);
				CGContextFillRect(ctx, CGRectMake(origin.x + x, y - thickness / 2, width, thickness));
			}
			if ([attributes[kTGStrike] integerValue]) {
				CGFloat y = origin.y + (font ? CTFontGetXHeight(font) / 2 : runAscent / 3);
				CGContextFillRect(ctx, CGRectMake(origin.x + x, y - thickness / 2, width, thickness));
			}
		}
	}
}

CGImageRef TGTextRenderCreateImage(NSAttributedString *text, CGSize size, CGFloat scale) {
	if (!text.length || size.width <= 0 || size.height <= 0 || scale <= 0)
		return NULL;
	size_t pixelsWide = (size_t)ceil(size.width * scale);
	size_t pixelsHigh = (size_t)ceil(size.height * scale);
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef ctx = CGBitmapContextCreate(NULL, pixelsWide, pixelsHigh, 8, 0, space,
			kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
	CGColorSpaceRelease(space);
	if (!ctx)
		return NULL;
	CGContextScaleCTM(ctx, scale, scale);
	CGContextSetTextMatrix(ctx, CGAffineTransformIdentity);

	CTFrameRef frame = TGTextFrameCreate(TGTextPrepared(text), size.width, size.height);
	CFArrayRef lines = frame ? CTFrameGetLines(frame) : NULL;
	CFIndex count = lines ? CFArrayGetCount(lines) : 0;
	if (count > 0) {
		std::vector<CGPoint> origins((size_t)count);
		CTFrameGetLineOrigins(frame, CFRangeMake(0, count), origins.data());
		// The box CoreText filled is kTGTextOverflow taller than the bitmap:
		// its top goes to the bitmap's top.
		const CGFloat shift = -kTGTextOverflow;
		for (CFIndex i = 0; i < count; i++) {
			CTLineRef line = (CTLineRef)CFArrayGetValueAtIndex(lines, i);
			CGPoint origin = CGPointMake(origins[(size_t)i].x, origins[(size_t)i].y + shift);
			CGFloat ascent = 0, descent = 0, leading = 0;
			CTLineGetTypographicBounds(line, &ascent, &descent, &leading);
			if (origin.y - descent < 0)
				origin.y = descent;
			if (origin.y + ascent < 0)
				break;
			if (origin.y - descent > size.height)
				continue;
			TGDrawLine(ctx, line, origin, ascent, descent, scale);
		}
	}
	if (frame)
		CFRelease(frame);
	CGImageRef image = CGBitmapContextCreateImage(ctx);
	CGContextRelease(ctx);
	return image;
}

CGSize TGTextRenderLabelSize(NSAttributedString *text, CGFloat width, NSInteger maxLines, CGFloat lineHeight) {
	if (!text.length)
		return CGSizeZero;
	if (width <= 0 || width > kTGTextOverflow)
		width = kTGTextOverflow;
	NSAttributedString *prepared = nil;
	CTFramesetterRef setter = TGLabelSetterCreate(text, &prepared);
	CTFrameRef frame = setter ? TGFrameCreate(setter, width, 0) : NULL;
	if (setter)
		CFRelease(setter);
	CFArrayRef lines = frame ? CTFrameGetLines(frame) : NULL;
	CFIndex count = lines ? CFArrayGetCount(lines) : 0;
	CFIndex shown = maxLines > 0 ? MIN(count, (CFIndex)maxLines) : count;
	// Text left over ends in an ellipsis at the label's edge.
	CGFloat widest = shown < count ? width : 0;
	for (CFIndex i = 0; i < shown; i++) {
		CTLineRef line = (CTLineRef)CFArrayGetValueAtIndex(lines, i);
		widest = MAX(widest, ceilf((float)(CTLineGetTypographicBounds(line, NULL, NULL, NULL) -
				CTLineGetTrailingWhitespaceWidth(line))));
	}
	if (frame)
		CFRelease(frame);
	return CGSizeMake(MIN(widest, width), shown * lineHeight);
}

static CTLineRef TGCutLine(CTLineRef line, CGFloat width, NSDictionary *style) {
	NSAttributedString *dots = [[NSAttributedString alloc] initWithString:@"\u2026" attributes:style];
	CTLineRef ellipsis = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)dots);
	CTLineRef cut = ellipsis ? CTLineCreateTruncatedLine(line, width, kCTLineTruncationEnd, ellipsis) : NULL;
	if (ellipsis)
		CFRelease(ellipsis);
	return cut;
}

/// How the letter before the dots of a cut line is written, nil for none. An
/// emoji is a clear letter with a picture over it: the letter before it speaks.
static NSDictionary *TGStyleBeforeDots(NSAttributedString *text, CTLineRef cut) {
	CFArrayRef runs = CTLineGetGlyphRuns(cut);
	for (CFIndex i = (runs ? CFArrayGetCount(runs) : 0) - 2; i >= 0; i--) {
		CFIndex at = CTRunGetStringRange((CTRunRef)CFArrayGetValueAtIndex(runs, i)).location;
		NSDictionary *style = at >= 0 && at < (CFIndex)text.length
				? [text attributesAtIndex:(NSUInteger)at effectiveRange:NULL] : nil;
		if (style && !style[kTGEmojiSeq])
			return style;
	}
	return nil;
}

void TGTextRenderDrawLabel(CGContextRef ctx, NSAttributedString *text, CGRect bounds, NSInteger maxLines,
		NSTextAlignment alignment, CGFloat lineHeight, CGFloat faceAscent, CGFloat scale) {
	if (!ctx || !text.length || bounds.size.width <= 0 || bounds.size.height <= 0)
		return;
	NSAttributedString *prepared = nil;
	CTFramesetterRef setter = TGLabelSetterCreate(text, &prepared);
	CTFrameRef frame = setter ? TGFrameCreate(setter, bounds.size.width, bounds.size.height) : NULL;
	CFArrayRef lines = frame ? CTFrameGetLines(frame) : NULL;
	CFIndex count = lines ? CFArrayGetCount(lines) : 0;
	if (count > 0) {
		CFIndex shown = maxLines > 0 ? MIN(count, (CFIndex)maxLines) : count;
		std::vector<CGPoint> origins((size_t)count);
		CTFrameGetLineOrigins(frame, CFRangeMake(0, count), origins.data());
		std::vector<CTLineRef> drawn((size_t)shown);
		for (CFIndex i = 0; i < shown; i++)
			drawn[(size_t)i] = (CTLineRef)CFRetain(CFArrayGetValueAtIndex(lines, i));
		// Text left over past the last line shown ends it in an ellipsis,
		// as UILabel's own truncation does.
		CTLineRef last = drawn[(size_t)shown - 1];
		CFRange range = CTLineGetStringRange(last);
		if (range.location + range.length < (CFIndex)prepared.length) {
			NSMutableDictionary *style = [[prepared attributesAtIndex:(NSUInteger)range.location
					effectiveRange:NULL] mutableCopy];
			[style removeObjectForKey:kTGEmojiSeq];   // or the dots are drawn as that emoji
			// The rest of the text on one line, of the glyphs already chosen.
			CTLineRef full = CTTypesetterCreateLine(CTFramesetterGetTypesetter(setter),
					CFRangeMake(range.location, (CFIndex)prepared.length - range.location));
			CTLineRef cut = full ? TGCutLine(full, bounds.size.width, style) : NULL;
			// Where it is cut says how the dots are written, as in UILabel.
			NSDictionary *before = cut ? TGStyleBeforeDots(prepared, cut) : nil;
			CTLineRef again = before && ![before isEqual:style] ? TGCutLine(full, bounds.size.width, before) : NULL;
			if (again) {
				CFRelease(cut);
				cut = again;
			}
			if (cut) {
				CFRelease(last);
				drawn[(size_t)shown - 1] = cut;
			}
			if (full)
				CFRelease(full);
		}
		// UILabel centres its text vertically in its bounds.
		CGFloat a0 = 0, d0 = 0, l0 = 0, aN = 0, dN = 0, lN = 0;
		CTLineGetTypographicBounds(drawn[0], &a0, &d0, &l0);
		CTLineGetTypographicBounds(drawn[(size_t)shown - 1], &aN, &dN, &lN);
		CGFloat top = origins[0].y + a0;
		CGFloat textHeight = lineHeight > 0 ? shown * lineHeight : top - (origins[(size_t)shown - 1].y - dN);
		CGFloat inset = MAX((CGFloat)0, TGCenteredOrigin(bounds.size.height, textHeight));
		CGContextSaveGState(ctx);
		// UIKit's context is top-down; CoreText draws bottom-up.
		CGContextTranslateCTM(ctx, bounds.origin.x, bounds.origin.y + bounds.size.height);
		CGContextScaleCTM(ctx, 1, -1);
		CGContextSetTextMatrix(ctx, CGAffineTransformIdentity);
		for (CFIndex i = 0; i < shown; i++) {
			CTLineRef line = drawn[(size_t)i];
			CGFloat ascent = 0, descent = 0, leading = 0;
			double width = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
					- CTLineGetTrailingWhitespaceWidth(line);
			CGFloat x = 0;
			if (alignment == NSTextAlignmentCenter)
				x = TGCenteredOrigin(bounds.size.width, (CGFloat)width);
			else if (alignment == NSTextAlignmentRight)
				x = bounds.size.width - (CGFloat)width;
			// With a pitch the baselines are the label face's, one pitch
			// apart: CoreText put the first under the emoji face's taller
			// ascent and the last line's foot out of the frame.
			CGFloat baselineDown = lineHeight > 0 ? inset + i * lineHeight + faceAscent
					: inset + (top - origins[(size_t)i].y);
			TGDrawLine(ctx, line, CGPointMake(x, bounds.size.height - baselineDown), ascent, descent, scale,
					bounds.size.height);
			CFRelease(line);
		}
		CGContextRestoreGState(ctx);
	}
	if (frame)
		CFRelease(frame);
	if (setter)
		CFRelease(setter);
}

NSUInteger TGTextRenderIndexAtPoint(NSAttributedString *text, CGSize size, CGPoint point) {
	if (!text.length || size.width <= 0 || size.height <= 0)
		return NSNotFound;
	CTFrameRef frame = TGTextFrameCreate(TGTextPrepared(text), size.width, size.height);
	if (!frame)
		return NSNotFound;
	NSUInteger found = NSNotFound;
	CFArrayRef lines = CTFrameGetLines(frame);
	CFIndex count = lines ? CFArrayGetCount(lines) : 0;
	std::vector<CGPoint> origins((size_t)MAX(count, (CFIndex)1));
	if (count > 0)
		CTFrameGetLineOrigins(frame, CFRangeMake(0, count), origins.data());
	// CoreText counts up from the bottom of its (taller) box.
	CGPoint flipped = CGPointMake(point.x, size.height + kTGTextOverflow - point.y);
	for (CFIndex i = 0; i < count; i++) {
		CTLineRef line = (CTLineRef)CFArrayGetValueAtIndex(lines, i);
		CGFloat ascent = 0, descent = 0, leading = 0;
		double width = CTLineGetTypographicBounds(line, &ascent, &descent, &leading);
		CGPoint origin = origins[(size_t)i];
		if (flipped.y > origin.y + ascent || flipped.y < origin.y - descent)
			continue;
		// Past the last glyph is on no character: the run-off after a link
		// must not open it.
		if (flipped.x < origin.x || flipped.x > origin.x + width)
			break;
		CFIndex index = CTLineGetStringIndexForPosition(line, CGPointMake(flipped.x - origin.x, 0));
		// The index is the caret nearest the touch; the character is the
		// one whose box holds it.
		if (index != kCFNotFound && index > 0 &&
				CTLineGetOffsetForStringIndex(line, index, NULL) > flipped.x - origin.x)
			index--;
		if (index != kCFNotFound && index >= 0 && (NSUInteger)index < text.length)
			found = (NSUInteger)index;
		break;
	}
	CFRelease(frame);
	return found;
}

CGFloat TGTextRenderLineMiddle(NSAttributedString *text, CGSize size, NSUInteger index) {
	if (!text.length || size.width <= 0 || size.height <= 0)
		return -1;
	CTFrameRef frame = TGTextFrameCreate(TGTextPrepared(text), size.width, size.height);
	if (!frame)
		return -1;
	CGFloat middle = -1;
	CFArrayRef lines = CTFrameGetLines(frame);
	CFIndex count = lines ? CFArrayGetCount(lines) : 0;
	for (CFIndex i = 0; i < count && middle < 0; i++) {
		CTLineRef line = (CTLineRef)CFArrayGetValueAtIndex(lines, i);
		CFRange range = CTLineGetStringRange(line);
		if ((CFIndex)index < range.location || (CFIndex)index >= range.location + range.length)
			continue;
		CGPoint origin = CGPointZero;
		CTFrameGetLineOrigins(frame, CFRangeMake(i, 1), &origin);
		CGFloat ascent = 0, descent = 0;
		CTLineGetTypographicBounds(line, &ascent, &descent, NULL);
		middle = size.height + kTGTextOverflow - origin.y - (ascent - descent) * 0.5f;
	}
	CFRelease(frame);
	return middle;
}

NSUInteger TGQuotePlace(NSString *text, NSString *quote, NSUInteger position) {
	if (!quote.length)
		return NSNotFound;
	NSUInteger best = NSNotFound, from = 0;
	while (from < text.length) {
		NSRange found = [text rangeOfString:quote options:0 range:NSMakeRange(from, text.length - from)];
		if (found.location == NSNotFound)
			break;
		if (best == NSNotFound || llabs((long long)found.location - (long long)position) <
				llabs((long long)best - (long long)position))
			best = found.location;
		from = found.location + 1;
	}
	return best;
}

#pragma mark - cache

namespace {

struct TGKeyHash {
	size_t operator()(NSString *key) const { return (size_t)key.hash; }
};
struct TGKeyEqual {
	bool operator()(NSString *a, NSString *b) const { return [a isEqualToString:b]; }
};

struct TGTextEntry {
	NSString *key;
	CGImageRef image;
	size_t bytes;
	NSArray *emojiRects;
};

// Main thread only: the render queue hands its pictures back there.
std::list<TGTextEntry> gEntries;
std::unordered_map<NSString *, std::list<TGTextEntry>::iterator, TGKeyHash, TGKeyEqual> gIndex;
size_t gBytes = 0;
NSMutableSet *gInFlight = nil;

/// Room for the pictures of about two screens of long posts at 2x: a body
/// 228 x 400 pt is 730 KB. The 32-bit ceiling for one cache is 16 MB; on a
/// 256 MB device (iPod touch 4, 3GS) the chat grew by 12-17 MB with 8, so
/// there it holds about one screen.
size_t TGTextCacheLimit(void) {
	static size_t limit;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		// 6 MB on 256 MB devices holds ~1.5-2 screens of long posts so a
		// back-and-forth scroll does not evict and re-render on main thread.
		limit = ([TGCapabilities memoryMB] <= 256 ? 6u : 8u) * 1024 * 1024;
	});
	return limit;
}

void TGTextEvict(void) {
	while (gBytes > TGTextCacheLimit() && !gEntries.empty()) {
		TGTextEntry &last = gEntries.back();
		gBytes -= last.bytes;
		gIndex.erase(last.key);
		CGImageRelease(last.image);
		gEntries.pop_back();
	}
}

dispatch_queue_t TGTextRenderQueue(void) {
	static dispatch_queue_t queue;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		// One at a time and below the main thread: the A4 has one core.
		queue = dispatch_queue_create("org.legacy.itg.text-render", DISPATCH_QUEUE_SERIAL);
		dispatch_set_target_queue(queue, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0));
	});
	return queue;
}

/// Tall bodies, never held (TGMetricTextHoldMaxHeight): the main thread
/// would draw one whole when its row came in.
dispatch_queue_t TGTextRenderTallQueue(void) {
	static dispatch_queue_t queue;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		queue = dispatch_queue_create("org.legacy.itg.text-render-tall", DISPATCH_QUEUE_SERIAL);
		dispatch_set_target_queue(queue, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0));
	});
	return queue;
}

}

CGImageRef TGTextRenderCached(NSString *key) {
	if (!key)
		return NULL;
	auto hit = gIndex.find(key);
	if (hit == gIndex.end())
		return NULL;
	gEntries.splice(gEntries.begin(), gEntries, hit->second);
	return hit->second->image;
}

static void TGTextRenderStoreWithRects(NSString *key, CGImageRef image, NSArray *rects);

void TGTextRenderStore(NSString *key, CGImageRef image) {
	TGTextRenderStoreWithRects(key, image, nil);
}

NSArray *TGTextRenderCachedEmojiRects(NSString *key) {
	auto hit = key ? gIndex.find(key) : gIndex.end();
	return hit == gIndex.end() ? nil : hit->second->emojiRects;
}

static void TGTextRenderStoreWithRects(NSString *key, CGImageRef image, NSArray *rects) {
	if (!key || !image)
		return;
	static dispatch_once_t once;
	static id memoryObserver;
	dispatch_once(&once, ^{
		// The pictures are redrawn on demand; under pressure they go first.
		// Held for the life of the process, as the cache is.
		memoryObserver = [[NSNotificationCenter defaultCenter] addObserverForName:@"UIApplicationDidReceiveMemoryWarningNotification"
				object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
			TGTextRenderClearCache();
		}];
	});
	auto hit = gIndex.find(key);
	if (hit != gIndex.end()) {
		gBytes -= hit->second->bytes;
		CGImageRelease(hit->second->image);
		gEntries.erase(hit->second);
		gIndex.erase(hit);
	}
	size_t bytes = CGImageGetBytesPerRow(image) * CGImageGetHeight(image);
	gEntries.push_front(TGTextEntry{ [key copy], CGImageRetain(image), bytes, rects });
	gIndex[gEntries.front().key] = gEntries.begin();
	gBytes += bytes;
	TGTextEvict();
}

/// Runs `draw` on `queue` and stores its picture, unless it is there already.
static void TGTextRenderAhead(NSString *key, dispatch_queue_t queue, CGImageRef (^draw)(NSArray **rects)) {
	if (!key || !draw || gIndex.count(key))
		return;
	if (!gInFlight)
		gInFlight = [NSMutableSet set];
	if ([gInFlight containsObject:key])
		return;
	[gInFlight addObject:key];
	NSString *name = [key copy];
	dispatch_async(queue, ^{
		pthread_setname_np("tg.text-render");
		double start = TGPerfNow();
		NSArray *rects = nil;
		CGImageRef image = draw(&rects);
		TGPerfReport("text render", "background", start, 50.0);
		dispatch_async(dispatch_get_main_queue(), ^{
			[gInFlight removeObject:name];
			TGTextRenderStoreWithRects(name, image, rects);
			if (image)
				CGImageRelease(image);
		});
	});
}

void TGTextRenderPrefetch(NSString *key, CGSize size, CGFloat scale, NSAttributedString *(^build)(void)) {
	if (!build)
		return;
	dispatch_queue_t queue = size.height > TGMetricTextHoldMaxHeight ? TGTextRenderTallQueue() : TGTextRenderQueue();
	TGTextRenderAhead(key, queue, ^CGImageRef(NSArray **rects) {
		NSAttributedString *text = build();
		CGImageRef image = TGTextRenderCan(text) ? TGTextRenderCreateImage(text, size, scale) : NULL;
		// The same layout places the custom emoji: worked out here, the cell
		// does not lay the text out again on the main thread to find them.
		if (image)
			*rects = TGCustomEmojiRectsCoreText(text, size.width);
		return image;
	});
}

void TGTextRenderPrefetchImage(NSString *key, CGImageRef (^draw)(void)) {
	if (draw)
		TGTextRenderAhead(key, TGTextRenderQueue(), ^CGImageRef(NSArray **rects) { return draw(); });
}

void TGTextRenderAsync(NSString *key, NSAttributedString *text, CGSize size, CGFloat scale,
		void (^completion)(CGImageRef image)) {
	if (!key || !text.length) {
		if (completion) completion(NULL);
		return;
	}
	CGImageRef cached = TGTextRenderCached(key);
	if (cached) {
		if (completion) completion(cached);
		return;
	}
	NSString *name = [key copy];
	NSAttributedString *snapshot = [text copy];
	dispatch_queue_t queue = size.height > TGMetricTextHoldMaxHeight ? TGTextRenderTallQueue() : TGTextRenderQueue();
	dispatch_async(queue, ^{
		pthread_setname_np("tg.text-render");
		double start = TGPerfNow();
		CGImageRef image = TGTextRenderCan(snapshot) ? TGTextRenderCreateImage(snapshot, size, scale) : NULL;
		NSArray *rects = image ? TGCustomEmojiRectsCoreText(snapshot, size.width) : nil;
		TGPerfReport("text render", "background", start, 50.0);
		dispatch_async(dispatch_get_main_queue(), ^{
			TGTextRenderStoreWithRects(name, image, rects);
			CGImageRef stored = TGTextRenderCached(name);
			if (completion)
				completion(stored);
			if (image)
				CGImageRelease(image);
		});
	});
}

void TGTextRenderHold(BOOL held) {
	static BOOL sHeld;
	if (held == sHeld)
		return;
	sHeld = held;
	if (held)
		dispatch_suspend(TGTextRenderQueue());
	else
		dispatch_resume(TGTextRenderQueue());
}

void TGTextRenderClearCache(void) {
	for (TGTextEntry &entry : gEntries)
		CGImageRelease(entry.image);
	gEntries.clear();
	gIndex.clear();
	gBytes = 0;
}

size_t TGTextRenderCacheBytes(void) {
	return gBytes;
}
