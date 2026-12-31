//
// TGChatPreviewRowCell.m - the Appearance sample conversation, moved out of
// the Settings controller so the page describes a row and nothing else.
//
#import "TGChatPreviewRowCell.h"
#import "TGRows.h"
#import "TGTheme.h"
#import "TGStyle.h"
#import "TGIcons.h"
#import "TGBubbleBackImage.h"
#import "TGSettingsFormatting.h"
#import "TGThemeCardsRowCell.h"

/// The theme preview: a strip of wallpaper carrying the same four things
/// ThemeSettingsChatPreviewItem lays out - a sender, a reply, the incoming
/// message and your answer - plus the time. One bitmap per theme, size and
/// wallpaper, so scrolling creates no gradient layer.
static const CGFloat kPreviewInset      = TGMetricPadMedium;
static const CGFloat kPreviewTop        = TGMetricPadLarge;
static const CGFloat kPreviewGap        = TGMetricPad;
static const CGFloat kPreviewTextLeft   = TGMetricBubblePadH;
static const CGFloat kPreviewStampRoom  = 46.0f;
static const CGFloat kPreviewStampW     = 30.0f;
static const CGFloat kPreviewTicksRoom  = 18.0f;
static const CGFloat kPreviewTextMaxW   = 230.0f;
static const CGFloat kPreviewTextMaxH   = 80.0f;
static const CGFloat kPreviewBubbleMinH = 34.0f;
static const CGFloat kPreviewFallbackW  = 320.0f;
static const CGFloat kPreviewReplyPad   = TGMetricPadSmall;

static NSCache *TGPreviewImageCache;

/// 32-bit devices have a 16 MB internal cache ceiling. The preview and card
/// caches take 3 MB each; the chat theme store owns the other 10 MB.
static NSUInteger TGAppearanceImageCacheLimit(void) {
	return sizeof(void *) == 4 ? 3 * 1024 * 1024 : 32 * 1024 * 1024;
}

/// Shared with the theme cards: one decoded pattern, not one per file.
UIImage *TGAppearancePatternImage(void) {
	static UIImage *pattern = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		pattern = [UIImage imageNamed:@"builtin-wallpaper-0-thumbnail.jpg"];
	});
	return pattern;
}

static void TGDrawImageFillingRect(UIImage *image, CGRect rect,
								   CGBlendMode blendMode) {
	if (!image || image.size.width <= 0 || image.size.height <= 0)
		return;
	CGFloat scale = MAX(rect.size.width / image.size.width,
			rect.size.height / image.size.height);
	CGSize drawn = CGSizeMake(image.size.width * scale, image.size.height * scale);
	CGRect frame = CGRectMake(CGRectGetMinX(rect) + TGCenteredOrigin(rect.size.width, drawn.width),
			CGRectGetMinY(rect) + TGCenteredOrigin(rect.size.height, drawn.height),
			drawn.width, drawn.height);
	[image drawInRect:frame blendMode:blendMode alpha:TGAlphaOpaque];
}

/// The wallpaper behind the sample chat. A theme may carry a picture; without
/// one, Telegram's own doodle pattern is laid over the chat paper, dark on a
/// dark theme so white doodles do not turn into a light card.
static void TGDrawAppearanceWallpaper(UIImage *paper, UIColor *paperColour,
									  CGRect rect, UIImage *pattern) {
	if (paper && paper.size.width > 0){
		TGDrawImageFillingRect(paper, rect, kCGBlendModeNormal);
		return;
	}
	[paperColour setFill];
	UIRectFill(rect);
	TGDrawImageFillingRect(pattern, rect, kCGBlendModeNormal);
}

typedef struct {
	CGSize reply, incoming, outgoing;
	CGFloat replyH, textW, incomingW, incomingH, outgoingW, outgoingH, height;
} TGPreviewPlaces;

/// Where everything stands, from the text alone: the row's height is asked for
/// before there is a picture, and used to draw one to know it.
static TGPreviewPlaces TGPreviewPlacesFor(CGFloat width, NSDictionary *texts, CGFloat fontSize) {
	TGPreviewPlaces p;
	UIFont *body = TGFontAtSize(fontSize);
	CGFloat room = width - TGDoubled(kPreviewInset);
	p.incomingW = MIN(TGMetricBubbleMaxW, room);
	p.textW = p.incomingW - TGDoubled(kPreviewTextLeft) - kPreviewStampRoom;
	p.reply = [texts[@"reply"] sizeWithFont:TGFontMeta()
						  constrainedToSize:CGSizeMake(p.textW - TGDoubled(kPreviewReplyPad),
								  TGMetricLineCaption * TGMetricPad)];
	p.replyH = p.reply.height + TGMetricLineMicro + TGDoubled(kPreviewReplyPad);
	p.incoming = [texts[@"incoming"] sizeWithFont:body
								constrainedToSize:CGSizeMake(p.textW, kPreviewTextMaxH)];
	p.incomingH = kPreviewGap + p.replyH + kPreviewGap +
			p.incoming.height + TGMetricLineCaption + kPreviewGap;
	p.outgoing = [texts[@"outgoing"] sizeWithFont:body
								constrainedToSize:CGSizeMake(kPreviewTextMaxW, kPreviewTextMaxH)];
	p.outgoingW = MIN(room, ceilf(p.outgoing.width + TGDoubled(kPreviewTextLeft) +
			kPreviewStampRoom + kPreviewTicksRoom));
	p.outgoingH = MAX(kPreviewBubbleMinH, p.outgoing.height +
			TGMetricLineCaption + TGDoubled(kPreviewGap));
	p.height = kPreviewTop + p.incomingH + kPreviewGap + p.outgoingH + kPreviewTop;
	return p;
}

/// Any thread: the pictures come in, the colours are the theme's palette.
static UIImage *TGDrawAppearancePreview(CGFloat width, TGPreviewPlaces p, NSDictionary *texts,
										CGFloat fontSize, UIImage *paper, UIImage *pattern,
										UIImage *theirBubble, UIImage *myBubble, UIImage *ticks) {
	TGTheme *theme = [TGTheme shared];
	UIFont *body = TGFontAtSize(fontSize);
	UIFont *nameFont = TGFontMetaStrong();
	UIFont *metaFont = TGFontMeta();
	NSString *author = texts[@"author"];
	NSString *reply = texts[@"reply"];
	NSString *incoming = texts[@"incoming"];
	NSString *outgoing = texts[@"outgoing"];
	CGFloat incomingW = p.incomingW, incomingH = p.incomingH, textW = p.textW, replyH = p.replyH;
	CGFloat outgoingW = p.outgoingW, outgoingH = p.outgoingH;
	CGFloat totalH = p.height;

	UIGraphicsBeginImageContextWithOptions(CGSizeMake(width, totalH), YES, 0);
	[theme.chatBackgroundColour setFill];
	UIRectFill(CGRectMake(0, 0, width, totalH));
	TGDrawAppearanceWallpaper(paper, theme.chatBackgroundColour,
			CGRectMake(0, 0, width, totalH), pattern);

	// Incoming: the reply quote at the top, then the message and its time.
	CGRect incomingRect = CGRectMake(kPreviewInset, kPreviewTop, incomingW, incomingH);
	// The chat's own bubble picture, so corners, tail and rim match a real
	// conversation; it hangs the tail TGMetricBubbleTailWidth outside.
	[theirBubble drawInRect:CGRectMake(
			CGRectGetMinX(incomingRect) - TGMetricBubbleTailWidth,
			CGRectGetMinY(incomingRect),
			CGRectGetWidth(incomingRect) + TGMetricBubbleTailWidth,
			CGRectGetHeight(incomingRect))];

	CGRect replyRect = CGRectMake(CGRectGetMinX(incomingRect) + kPreviewTextLeft,
			CGRectGetMinY(incomingRect) + kPreviewGap,
			incomingW - TGDoubled(kPreviewTextLeft), replyH);
	// The bar alone, as a real bubble draws its quote: the fill here was the
	// service pill's colour, a grey slab under the sender's name.
	[theme.accentColour setFill];
	UIRectFill(CGRectMake(CGRectGetMinX(replyRect), CGRectGetMinY(replyRect),
			TGMetricBorderThick, CGRectGetHeight(replyRect)));
	CGRect replyTextRect = CGRectInset(replyRect, TGMetricPadSmall, 0);
	[theme.bubbleTheirsTextColour setFill];
	[author drawInRect:CGRectMake(CGRectGetMinX(replyTextRect),
			CGRectGetMinY(replyTextRect) + kPreviewReplyPad,
			CGRectGetWidth(replyTextRect), TGMetricLineMicro)
			 withFont:nameFont
		lineBreakMode:NSLineBreakByTruncatingTail
			alignment:NSTextAlignmentLeft];
	[reply drawInRect:CGRectMake(CGRectGetMinX(replyTextRect),
			CGRectGetMinY(replyTextRect) + kPreviewReplyPad + TGMetricLineMicro,
			CGRectGetWidth(replyTextRect), p.reply.height)
			withFont:metaFont
	   lineBreakMode:NSLineBreakByTruncatingTail
		   alignment:NSTextAlignmentLeft];

	[theme.bubbleTheirsTextColour setFill];
	[incoming drawInRect:CGRectMake(CGRectGetMinX(incomingRect) + kPreviewTextLeft,
			CGRectGetMaxY(replyRect) + kPreviewGap,
			textW, p.incoming.height)
			   withFont:body
		  lineBreakMode:NSLineBreakByWordWrapping
			  alignment:NSTextAlignmentLeft];
	NSString *stamp = @"19:20";
	[theme.timeColour setFill];
	[stamp drawInRect:CGRectMake(CGRectGetMaxX(incomingRect) - kPreviewStampW -
			kPreviewTextLeft, CGRectGetMaxY(incomingRect) -
			TGMetricLineCaption - kPreviewGap, kPreviewStampW, TGMetricLineCaption)
			 withFont:TGFontMicro()
		lineBreakMode:NSLineBreakByClipping
			alignment:NSTextAlignmentRight];

	// Outgoing: the same gradient official draws, with the time and two ticks.
	CGFloat outgoingX = width - kPreviewInset - outgoingW;
	CGFloat outgoingY = CGRectGetMaxY(incomingRect) + kPreviewGap;
	CGRect outgoingRect = CGRectMake(outgoingX, outgoingY, outgoingW, outgoingH);
	[myBubble drawInRect:CGRectMake(
			CGRectGetMinX(outgoingRect), CGRectGetMinY(outgoingRect),
			CGRectGetWidth(outgoingRect) + TGMetricBubbleTailWidth,
			CGRectGetHeight(outgoingRect))];
	[theme.bubbleMineTextColour setFill];
	[outgoing drawInRect:CGRectMake(CGRectGetMinX(outgoingRect) + kPreviewTextLeft,
			CGRectGetMinY(outgoingRect) + kPreviewGap,
			outgoingW - TGDoubled(kPreviewTextLeft) - kPreviewStampRoom -
					kPreviewTicksRoom, p.outgoing.height)
			   withFont:body
		  lineBreakMode:NSLineBreakByWordWrapping
			  alignment:NSTextAlignmentLeft];
	[theme.timeMineColour setFill];
	[stamp drawInRect:CGRectMake(CGRectGetMaxX(outgoingRect) - kPreviewStampW -
			kPreviewTextLeft - kPreviewTicksRoom - TGMetricPad,
			CGRectGetMaxY(outgoingRect) - TGMetricLineCaption - kPreviewGap,
			kPreviewStampW, TGMetricLineCaption)
			 withFont:TGFontMicro()
		lineBreakMode:NSLineBreakByClipping
			alignment:NSTextAlignmentRight];
	[ticks drawInRect:CGRectMake(CGRectGetMaxX(outgoingRect) - kPreviewTicksRoom -
			TGMetricPad, CGRectGetMaxY(outgoingRect) - TGMetricLineCaption -
			kPreviewGap + TGMetricPadTiny, TGMetricTicksWidth, TGMetricTicksHeight)];

	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

@interface TGChatPreviewRowCell ()
@property (nonatomic, strong) NSDictionary *row;
@property (nonatomic, strong) UIImageView *previewView;
@property (nonatomic, assign) CGFloat previewWidth;
@property (nonatomic, copy) NSString *previewKey;   // what the picture shows, or will
@end

@implementation TGChatPreviewRowCell

+ (CGFloat)heightForRow:(NSDictionary *)row inTableView:(UITableView *)tableView {
	(void)row;
	return TGPreviewPlacesFor(tableView.bounds.size.width ?: kPreviewFallbackW,
			TGSettingsAppearancePreviewTexts(), [TGTheme shared].messageFontSize).height;
}

+ (instancetype)cellForTableView:(UITableView *)tableView
							 row:(NSDictionary *)row {
	static NSString *reuse = @"TGChatPreviewRowCell";
	TGChatPreviewRowCell *cell = [tableView dequeueReusableCellWithIdentifier:reuse];
	if (!cell)
		cell = [[TGChatPreviewRowCell alloc]
				initWithStyle:UITableViewCellStyleDefault reuseIdentifier:reuse];
	[cell configureWithRow:row];
	return cell;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style
			   reuseIdentifier:(NSString *)reuseIdentifier {
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (!self)
		return nil;
	self.selectionStyle = UITableViewCellSelectionStyleNone;
	self.backgroundColor = [UIColor clearColor];
	self.contentView.backgroundColor = [UIColor clearColor];
	_previewView = [[UIImageView alloc] initWithFrame:CGRectZero];
	_previewView.contentMode = UIViewContentModeTop;
	_previewView.clipsToBounds = YES;
	[self.contentView addSubview:_previewView];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(showPreview)
			name:TGThemePicturesChangedNotification object:nil];
	return self;
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)prepareForReuse {
	[super prepareForReuse];
	self.row = nil;
}

- (void)configureWithRow:(NSDictionary *)row {
	self.row = row;
	[self applyTheme];
	[self setNeedsLayout];
}

- (void)applyTheme {
	if (!self.row)
		return;
	self.previewView.backgroundColor = [[TGTheme shared] chatBackgroundColour];
	[self showPreview];
}

/// Puts the sample chat in, drawn off the main thread the first time: 400 ms of
/// an iPod touch 4. What is shown stays until the new picture is ready.
- (void)showPreview {
	CGFloat width = self.previewWidth;
	if (!self.row || width <= 0)
		return;
	TGTheme *theme = [TGTheme shared];
	CGFloat fontSize = theme.messageFontSize;
	UIImage *paper = theme.wallpaper;
	NSDictionary *texts = TGSettingsAppearancePreviewTexts();
	NSString *key = [NSString stringWithFormat:@"%lu|%.1f|%.1f|%.1f|%lu|%@|%@",
			(unsigned long)theme.paletteVersion, theme.bubbleCornerRadius, width, fontSize,
			(unsigned long)paper.hash, TGAppLanguage(),
			[texts.allValues componentsJoinedByString:@"|"]];
	if ([self.previewKey isEqualToString:key])
		return;
	self.previewKey = key;
	TGPreviewPlaces places = TGPreviewPlacesFor(width, texts, fontSize);
	// Past the content view's end: the picture covers the line under the row.
	self.previewView.frame = CGRectMake(0, 0, width, places.height);
	UIImage *ready = [TGPreviewImageCache objectForKey:key];
	if (ready){
		self.previewView.image = ready;
		return;
	}
	// The bubble pictures are flushed by an open chat on a theme change; with
	// no chat open they would still be the previous theme's.
	TGBubbleFlushCache();
	// The chat's own bubble pictures, so corners, tail and rim match a real
	// conversation.
	UIImage *theirs = TGBubbleBackImage(theme, NO, YES, YES);
	UIImage *mine = TGBubbleBackImage(theme, YES, YES, YES);
	UIImage *ticks = [TGIcons ticksColour:[theme timeMineColour] read:YES];
	UIImage *pattern = [theme isDark] ? nil : TGAppearancePatternImage();
	__weak typeof(self) weakSelf = self;
	dispatch_async(TGAppearanceDrawQueue(), ^{
		UIImage *drawn;
		@autoreleasepool {
			drawn = TGDrawAppearancePreview(width, places, texts, fontSize, paper, pattern,
					theirs, mine, ticks);
		}
		dispatch_async(dispatch_get_main_queue(), ^{
			if (!drawn)
				return;
			if (!TGPreviewImageCache){
				TGPreviewImageCache = [[NSCache alloc] init];
				TGPreviewImageCache.totalCostLimit = TGAppearanceImageCacheLimit();
			}
			[TGPreviewImageCache setObject:drawn forKey:key
					cost:(NSUInteger)(width * places.height * drawn.scale * drawn.scale * 4)];
			TGChatPreviewRowCell *me = weakSelf;
			if ([me.previewKey isEqualToString:key])
				me.previewView.image = drawn;
		});
	});
}

- (void)layoutSubviews {
	[super layoutSubviews];
	CGFloat width = self.contentView.bounds.size.width;
	if (width > 0 && width != self.previewWidth){
		self.previewWidth = width;
		[self showPreview];
	}
}

@end

// vim:ft=objc
