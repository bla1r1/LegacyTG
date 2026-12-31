//
// TGMessageLayout.h - Geometry, sizing and layout cache for chat bubbles.
//
#import <UIKit/UIKit.h>
#import "TGStyle.h"

static const CGFloat kBubbleMaxW      = TGMetricBubbleMaxW;   // text width; the bubble is ~83% of the screen
static const CGFloat kPadH            = TGMetricBubblePadH;
static const CGFloat kAvatarSide      = TGMetricGroupAvatarSide;   // sender avatar in groups
static const CGFloat kPadV            = TGMetricBubblePadV;
static const CGFloat kImageMax        = TGMetricImageMax;
static const CGFloat kSendSide        = TGMetricSendSide;   // the round send button
static const CGFloat kTrackArt        = TGMetricTrackArt;   // album cover on a track bubble
static const CGFloat kTrackDisc       = TGMetricTrackDisc;   // the play arrow over it
static const CGFloat kTrackRow        = TGMetricTrackRow;   // the whole bubble, which is fixed
static const CGFloat kPlayerBarHeight = TGMetricPlayerBarHeight;  // the strip under the header
static const CGFloat kPlayerArt       = TGMetricPlayerArt;   // its album cover
static const CGFloat kMediaRadius     = TGMetricCornerMedium;
static const CGFloat kPollRow         = TGMetricPollRow;
static const CGFloat kTailWidth       = TGMetricBubbleTailWidth;    // the hook on the last bubble of a run
static const CGFloat kTailHeight      = TGMetricBubbleTailHeight;

#ifdef __cplusplus
extern "C" {
#endif

UIFont *TGEmojiFontOfSize(CGFloat size);
BOOL TGIsEmojiScalar(UTF32Char c);
/// The text without the characters no font on this device has. Each one
/// sent CoreText through every font on disk before drawing nothing: a sticker
/// set titled with one small-capital M (U+1D0D) cost 2.75 s on a 4S. Checked
/// against the system font and its fallback list, cached per character.
/// Returns the same object when nothing goes.
NSString *TGStripUndrawableScalars(NSString *text);

/// The text with a box for each character no font here has, which is what is
/// drawn for it anyway. iOS 6 searched every font for such a character on
/// each measure and draw: one name cost 1 s of a scroll on an iPod touch 4.
/// Later iOS, and text asked about before the fonts were read (in the
/// background, on the first call), come back as they are. Any thread.
/// The text with attributes also gets the faces TGFarLettersInTheirFaces names.
NSString *TGBoxUndrawable(NSString *text);
NSAttributedString *TGBoxUndrawableText(NSAttributedString *text);
/// NO while the first launch still reads what the fonts have: a text boxed
/// before that may come out with other letters after it.
BOOL TGBoxCoverageKnown(void);
/// The letters `faceFor` has a face for, set in it. iOS 6 can draw them, but
/// found the face by reading every font on disk, 3.4 s of an iPod touch 4 for
/// the first; told the face, it has nothing to look for. The same object when
/// there are none.
NSAttributedString *TGFarLettersInTheirFaces(NSAttributedString *text, NSString *(*faceFor)(UTF32Char));
/// The same with the coverage test passed in, for host tests.
NSAttributedString *TGBoxScalars(NSAttributedString *text, BOOL (*drawable)(UTF32Char));
/// Boxing by this test on any iOS, for host tests; NULL puts the device's back.
void TGSetBoxCoverageForTesting(BOOL (*drawable)(UTF32Char));
/// A name as it is drawn, and so as it must be measured: emoji in their own
/// face, a box for each character no font has.
NSMutableAttributedString *TGNameText(NSString *name, UIFont *font, UIColor *colour);

/// The first character of a title this device can draw, for a pack's
/// letter tile; "?" when none can be.
NSString *TGFirstDrawableCharacter(NSString *title);
/// Drops U+FE0F after emoji Apple Color Emoji lacks: no face has it, and
/// CoreText searched every font on disk for it. YES if anything went.
BOOL TGMarkUndrawableEmoji(NSMutableAttributedString *text, CGFloat size);
/// Whether the text has such a selector; cached per character, no shaping.
BOOL TGTextHasUndrawableEmoji(NSString *text);
/// The same drop with the coverage test passed in, for host tests.
BOOL TGDropEmojiSelectors(NSMutableAttributedString *text, BOOL (*lacking)(UTF32Char));
/// The same walk with the coverage test passed in, so a host test does not
/// depend on the fonts of the machine it runs on.
NSString *TGStripScalars(NSString *text, BOOL (*drawable)(UTF32Char));
/// What the fonts have, as it is kept between launches: the characters of all
/// of them, of the fallback ones, and of those without the app's emoji face.
/// `fonts` names the set they were read from,
/// and a record of another set is no answer (nil).
NSDictionary *TGFontCoverageRecord(NSArray *coverage, NSString *fonts);
NSArray *TGFontCoverageFromRecord(NSDictionary *record, NSString *fonts);
/// `text` in `base` with its emoji in their own face, and on iOS 6 far letters
/// in theirs; nil when it has neither, and is as well shown as a plain string.
NSAttributedString *TGEmojiAttributedText(NSString *text, UIFont *base);
/// The ranges (two regional indicators, four UTF-16 units each) of flags
/// `has` says the system emoji face cannot draw. NSValue ranges; empty for
/// text without flags, which is found by one pass over its UTF-16 units.
NSArray *TGUnsupportedFlagRanges(NSString *text, BOOL (*has)(UTF32Char first, UTF32Char second));
/// Whether Apple Color Emoji makes one glyph of this pair: iOS 6 knows ten
/// flags and draws the rest as two boxed letters. Cached per pair. Main thread.
BOOL TGAppleEmojiHasFlag(UTF32Char first, UTF32Char second);
/// `text` in `base` and `colour` with the flags this device cannot draw in
/// the bundled emoji face; nil when there are none. For any label: the chat
/// list's previews, names and titles drew [I][Q] for an Iraqi flag.
NSAttributedString *TGFlagFallbackText(NSString *text, UIFont *base, UIColor *colour);
/// Where the message text gets a custom emoji's picture: the app points this
/// at TGCustomEmojiStore at launch; nil (host tests) draws the clear stand-in.
typedef UIImage *(*TGCustomEmojiProvider)(int64_t emojiId, CGFloat side);
void TGSetCustomEmojiProvider(TGCustomEmojiProvider provider);
/// The square a custom emoji takes in text set in `font`: one line high.
CGFloat TGCustomEmojiSide(UIFont *font);
/// What stands in the text for a custom emoji where the OS draws no inline
/// picture (iOS 6): one clear character as wide as the picture, carrying the
/// emoji's id for TGCustomEmojiRectsCoreText.
NSAttributedString *TGCustomEmojiSpacer(int64_t emojiId, UIFont *font);
/// Rects and custom emoji IDs for attachments in attributed text laid out at `width`.
/// Returns an array of dictionaries: @{ @"id": @(emojiId), @"rect": [NSValue valueWithCGRect:rect] }.
NSArray *TGCustomEmojiRectsInText(NSAttributedString *text, CGFloat width);
/// YES when the OS draws an inline attachment glyph itself (iOS 7+ TextKit).
/// On iOS 6 the private NSTextAttachment has no bounds, so an inline picture
/// would come out at its own size and move the text; there the fallback
/// characters stay in the string and the bubble draws the picture over them.
BOOL TGCustomEmojiInlineSupported(void);
/// The iOS 6 path of TGCustomEmojiRectsInText (no TextKit), by CoreText.
NSArray *TGCustomEmojiRectsCoreText(NSAttributedString *text, CGFloat width);
/// The string with every font attribute as a CTFont of the same name and
/// size, which CoreText needs on iOS 6 (a UIFont there is ignored); the same
/// object when nothing needed it.
NSAttributedString *TGCoreTextFonts(NSAttributedString *text);
/// The CTFont for one of them; nil for a CTFont and for none.
id TGCoreTextFont(id font);
NSAttributedString *TGAttributedMessageText(NSString *text, NSArray *entities, UIFont *baseFont, UIColor *textColor);
/// The same text with spoiler runs either drawn under an opaque plate or, once
/// the reader has tapped the bubble, left as plain text. The plain call above
/// keeps them hidden, which is what a bubble shows until that tap.
NSAttributedString *TGAttributedMessageTextRevealing(NSString *text, NSArray *entities, UIFont *baseFont, UIColor *textColor, BOOL revealSpoilers);
/// YES when any entity marks a spoiler, in either TDLib spelling.
BOOL TGEntitiesHaveSpoiler(NSArray *entities);
void TGSetBodyText(UILabel *label, NSString *text, UIColor *colour);
CGSize TGTextSize(NSString *text, UIFont *font, CGFloat width);
CGSize TGTextSizeWithEntities(NSString *text, NSArray *entities, UIFont *font, CGFloat width);
/// The top of a time stamp that shares the body's last line, from the body's
/// own frame. Read off bodyFrame, never off the running y that lays out what
/// follows the body: that y already includes the body, and adding its height
/// twice put every stamp under its bubble.
CGFloat TGInlineStampY(CGRect bodyFrame);

#ifdef __cplusplus
}
#endif

@interface TGMessageLayout : NSObject
@property (nonatomic, assign) CGFloat rowHeight;
@property (nonatomic, assign) CGRect bubbleFrame;
@property (nonatomic, assign) CGRect bodyFrame;
@property (nonatomic, assign) CGRect senderAvatarFrame;
@property (nonatomic, assign) CGRect senderFrame;
/// The sender's group tag at the end of the name line; empty without one.
@property (nonatomic, assign) CGRect senderTagFrame;
@property (nonatomic, copy) NSString *senderTag;
@property (nonatomic, copy) NSString *senderTagRole;
@property (nonatomic, assign) CGRect tailFrame;
@property (nonatomic, assign) CGRect quoteBarFrame;
@property (nonatomic, assign) CGRect quoteAuthorFrame;
@property (nonatomic, assign) CGRect quoteFrame;
@property (nonatomic, assign) CGRect pictureFrame;
/// The file block of a document bubble (tile, name, size): the part a tap
/// opens. A caption under it is not.
@property (nonatomic, assign) CGRect documentFrame;
/// The comments footer, across the bubble at its bottom; empty without one.
@property (nonatomic, assign) CGRect commentsFrame;
@property (nonatomic, assign) CGRect collageFrame;
@property (nonatomic, strong) NSArray *albumFrames;
@property (nonatomic, assign) CGRect mediaStampFrame;
@property (nonatomic, assign) CGRect linkPreviewFrame;
@property (nonatomic, assign) CGRect linkBarFrame;
@property (nonatomic, assign) CGRect linkSiteFrame;
@property (nonatomic, assign) CGRect linkTitleFrame;
@property (nonatomic, assign) CGRect linkDescFrame;
/// The preview's picture: full column above or below the words, or a square
/// in the top right corner beside them. Zero for a preview without one.
@property (nonatomic, assign) CGRect linkMediaFrame;
@property (nonatomic, copy)   NSString *linkSite;
@property (nonatomic, copy)   NSString *linkTitle;
@property (nonatomic, copy)   NSString *linkDesc;
@property (nonatomic, copy)   NSString *linkUrl;
/// Official's button under a Telegram link's preview ("VIEW CHANNEL"); nil
/// and a zero frame when the kind has none.
@property (nonatomic, copy)   NSString *linkAction;
@property (nonatomic, assign) CGRect linkActionFrame;
/// The row of reaction chips under a bubble; empty when there are none.
@property (nonatomic, assign) CGRect reactionChipsFrame;
@property (nonatomic, assign) CGRect timeFrame;
/// The views eye and the ticks of the stamp, placed with its text by
/// TGMessageStampPlace: in the text line, or on the plate over a picture.
@property (nonatomic, assign) CGRect stampEyeFrame;
@property (nonatomic, assign) CGRect stampTicksFrame;
@property (nonatomic, assign) CGSize bodySize;
@property (nonatomic, assign) CGSize picSize;
@property (nonatomic, assign) BOOL inlineStamp;
@property (nonatomic, assign) BOOL stampOnPicture;
@property (nonatomic, copy)   NSString *stamp;
@property (nonatomic, assign) CGFloat timeWidth;
@property (nonatomic, copy)   NSString *senderName;
@property (nonatomic, copy)   NSString *quoteText;
@property (nonatomic, copy)   NSString *quoteAuthor;
@property (nonatomic, strong) NSArray  *quoteEntities;
@property (nonatomic, assign) BOOL isService;
/// Which service plate the row is: a day header has more air and a heavier
/// line; the unread band is full width with no plate at all. The factory uses
/// these resolved flags, so a card that also came in as a service update stays
/// a bubble.
@property (nonatomic, assign) BOOL isDateHeader;
@property (nonatomic, assign) BOOL isUnreadSeparator;
/// The final service line, worked out once with the layout and cached with it.
@property (nonatomic, copy)   NSString *serviceText;
/// The line was handed to the render queue (TGMessageServiceCell).
@property (nonatomic, assign) BOOL serviceDrawnAhead;
/// A stake dice's "Alice won 2 TON" plate under the sticker, and its frame.
@property (nonatomic, copy)   NSString *outcomeText;
@property (nonatomic, assign) CGRect outcomeFrame;
/// Which side sent the message, for the shared bubble configure.
@property (nonatomic, assign) BOOL mine;
@property (nonatomic, assign) BOOL isSticker;
@property (nonatomic, assign) BOOL isVoice;
@property (nonatomic, assign) BOOL isPoll;
/// A checklist: its title, one tappable row per task and a progress line.
@property (nonatomic, assign) BOOL isChecklist;
/// Invoices, gifts, giveaways, games, shared peers, calls, stories: one card.
@property (nonatomic, assign) BOOL isCard;
/// Official's centred service card: the service plate, no bubble skin.
@property (nonatomic, assign) BOOL isPlateCard;
@property (nonatomic, assign) BOOL isCall;
@property (nonatomic, assign) BOOL isDoc;
/// A track: a file with a title and a performer of its own, drawn as one
/// rather than as the document it also is.
@property (nonatomic, assign) BOOL isTrack;
@property (nonatomic, assign) BOOL isContact;
@property (nonatomic, assign) BOOL isRound;
@property (nonatomic, assign) BOOL isLocation;
@property (nonatomic, assign) BOOL isAlbum;
@property (nonatomic, assign) CGFloat fwdHeight;
/// Where this message sat in its run when the geometry was worked out. The
/// row height carries a gap that depends on both, so a cached layout whose
/// neighbours have since changed is no longer the right one.
@property (nonatomic, assign) BOOL runStart;
@property (nonatomic, assign) BOOL runEnd;
@property (nonatomic, strong) NSArray *entities;
/// The body with its entities as the cell last set it, and the colour it was
/// set in: rebuilt for every configure, it was 4% of a chat's first scroll on
/// the iPod touch 4. Dropped with the layout (a picture arrived, an edit).
@property (nonatomic, strong) NSAttributedString *attributedBody;
@property (nonatomic, strong) UIColor *attributedBodyColour;
/// Its body picture was sent to TGTextRender ahead of the cell (iOS 6); the
/// key is built once per layout, not on every row that scrolls in near it.
@property (nonatomic, assign) BOOL bodyPrefetched;
@property (nonatomic, strong) NSArray *customEmojiRects;
@end

@interface TGMessageLayoutCache : NSObject

- (instancetype)initWithCapacity:(NSUInteger)capacity;
- (TGMessageLayout *)layoutForMessageId:(int64_t)msgId;
- (void)setLayout:(TGMessageLayout *)layout forMessageId:(int64_t)msgId;
- (void)removeLayoutForMessageId:(int64_t)msgId;
- (void)clear;
- (NSUInteger)count;
/// Moves when a cached layout is replaced or dropped (remove, clear), not
/// when one is added or evicted for room: a height measured from a layout
/// stays right until that layout changes. TGChatViewController keeps its row
/// heights while this and the message array stay the same.
@property (nonatomic, readonly) NSUInteger generation;

- (TGMessageLayout *)objectForKeyedSubscript:(id)key;
- (void)setObject:(TGMessageLayout *)obj forKeyedSubscript:(id)key;
- (void)removeAllObjects;
- (void)removeObjectForKey:(id)key;

@end

#ifdef __cplusplus
extern "C" {
#endif

NSString *TGDescribeMessageContent(NSDictionary *m);

/// The clock in the corner of a bubble: "12:29", or "12:29 edited" once the
/// message has been changed. Telegram appends the mark after the time; a
/// prefix ("edited 12:29") reads as a different word at the start of the line.
/// A zero or missing timestamp answers an empty string, which keeps a service
/// row without a clock from drawing one.
NSString *TGMessageStamp(NSTimeInterval timestamp, BOOL edited);

void TGVideoNoteLayoutBottomBar(CGRect bubbleFrame,
								CGFloat durWidth,
								CGFloat clockWidth,
								bool mine,
								bool unplayed,
								CGRect *outDurFrame,
								CGRect *outTimeFrame,
								CGRect *outTicksFrame,
								CGRect *outDotFrame);

#ifdef __cplusplus
}
#endif
