#import "TGChatRowCell.h"
#import "TGTextDraw.h"
#import "TGMessageLayout.h"
#import "TGLocalization.h"
#import "TGNameWithStatus.h"
#import "TGPeerStore.h"
#import "TGChatListRowGeometry.h"
#import "TGChatListStore.h"
#import "TGTheme.h"
#import "TGCustomEmojiStore.h"
#import "TGCapabilities.h"
#import "TGIcons.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

static const CGFloat kInset    = TGMetricPadMedium;   // picture from the left edge, text from the right
static const CGFloat kTextLeft = kInset + kAvatar + TGMetricPadMedium;
/// The row carries two lines: the name with the date and ticks beside it,
/// then the preview with the unread badge or the pin beside that.
static const CGFloat kFirstLineTop  = TGMetricPadMedium;
static const CGFloat kSecondLineTop = 32.0f;
static const CGFloat kPreviewMax    = 40.0f;
static const CGFloat kMuteGlyph     = 16.0f;
static const CGFloat kMuteRoom      = 20.0f;
/// The mute and pin marks are drawn at this side and fitted into the smaller
/// box the cell gives them, which keeps their strokes even.
static const CGFloat kRowGlyph      = 28.0f;
/// Telegram draws the status a little larger than the mute glyph beside it.
static const CGFloat kStatusGlyph   = 18.0f;
static const CGFloat kStatusRoom    = 22.0f;
static const CGFloat kPinGlyph      = 16.0f;
static const CGFloat kBadgePad      = TGMetricPadMedium + TGMetricPadTiny;
/// Three buttons fit beside a 320 pt row without clipping.
static const CGFloat kSwipeActionWidth = 76.0f;
static const CGFloat kOnlineDotSide = 15.0f;

/// A single composite view that renders the date, delivery ticks, unread count badge,
/// mention badge, and pinned icon in one drawRect: pass. Consolidates 5 CALayers into 1.
@interface TGChatRowMetaView : UIView

@property (nonatomic, strong) UIImage *tickImage;
@property (nonatomic, assign) CGRect tickRect;

@property (nonatomic, copy) NSString *dateText;
@property (nonatomic, strong) UIFont *dateFont;
@property (nonatomic, strong) UIColor *dateColor;
@property (nonatomic, assign) CGRect dateRect;

@property (nonatomic, strong) UIImage *pinImage;
@property (nonatomic, assign) CGRect pinRect;

@property (nonatomic, copy) NSString *badgeText;
@property (nonatomic, strong) UIFont *badgeFont;
@property (nonatomic, strong) UIColor *badgeTextColor;
@property (nonatomic, strong) UIColor *badgeColor;
@property (nonatomic, assign) CGRect badgeRect;

@property (nonatomic, assign) BOOL hasMention;
@property (nonatomic, strong) UIColor *mentionColor;
@property (nonatomic, strong) UIColor *mentionTextColor;
@property (nonatomic, assign) CGRect mentionRect;

@property (nonatomic, assign) BOOL hasReaction;
@property (nonatomic, strong) UIColor *reactionColor;
@property (nonatomic, strong) UIColor *reactionGlyphColor;
@property (nonatomic, assign) CGRect reactionRect;

@property (nonatomic, assign) BOOL hasPollVote;
@property (nonatomic, strong) UIColor *pollColor;
@property (nonatomic, strong) UIColor *pollGlyphColor;
@property (nonatomic, assign) CGRect pollRect;

@property (nonatomic, strong) UIColor *separatorColor;
@property (nonatomic, assign) CGRect separatorRect;

- (void)reset;

@end

@implementation TGChatRowMetaView

- (id)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (self) {
		self.backgroundColor = [UIColor clearColor];
		self.opaque = NO;
		self.userInteractionEnabled = NO;
	}
	return self;
}

- (void)reset {
	self.tickImage = nil;
	self.tickRect = CGRectZero;
	self.dateText = nil;
	self.dateFont = nil;
	self.dateColor = nil;
	self.dateRect = CGRectZero;
	self.pinImage = nil;
	self.pinRect = CGRectZero;
	self.badgeText = nil;
	self.badgeFont = nil;
	self.badgeTextColor = nil;
	self.badgeColor = nil;
	self.badgeRect = CGRectZero;
	self.hasMention = NO;
	self.mentionColor = nil;
	self.mentionTextColor = nil;
	self.mentionRect = CGRectZero;
	self.hasReaction = NO;
	self.reactionColor = nil;
	self.reactionGlyphColor = nil;
	self.reactionRect = CGRectZero;
	self.hasPollVote = NO;
	self.pollColor = nil;
	self.pollGlyphColor = nil;
	self.pollRect = CGRectZero;
	self.separatorColor = nil;
	self.separatorRect = CGRectZero;
	[self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
	[super drawRect:rect];
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	if (self.separatorColor && !CGRectIsEmpty(self.separatorRect)) {
		[self.separatorColor setFill];
		UIRectFill(self.separatorRect);
	}
	if (self.tickImage && !CGRectIsEmpty(self.tickRect)) {
		[self.tickImage drawInRect:self.tickRect];
	}
	if (self.dateText.length && !CGRectIsEmpty(self.dateRect)) {
		if (ctx) {
			CGContextSaveGState(ctx);
			CGContextClipToRect(ctx, self.dateRect);
		}
		TGDrawText(self.dateText, self.dateRect, self.dateFont ?: TGFontSubhead(),
				   self.dateColor ?: [UIColor grayColor], NSTextAlignmentRight, nil);
		if (ctx)
			CGContextRestoreGState(ctx);
	}
	if (self.pinImage && !CGRectIsEmpty(self.pinRect)) {
		[self.pinImage drawInRect:self.pinRect];
	}
	if (self.badgeText.length && !CGRectIsEmpty(self.badgeRect)) {
		UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:self.badgeRect
													 cornerRadius:TGCornerCapsule(self.badgeRect.size.height)];
		[self.badgeColor setFill];
		[p fill];
		UIFont *font = self.badgeFont ?: TGFontCaptionStrong();
		CGFloat textY = self.badgeRect.origin.y + floorf(TGCenteredOrigin(self.badgeRect.size.height, font.lineHeight));
		CGRect textRect = CGRectMake(self.badgeRect.origin.x, textY, self.badgeRect.size.width, font.lineHeight);
		TGDrawText(self.badgeText, textRect, font,
				   self.badgeTextColor ?: [UIColor whiteColor], NSTextAlignmentCenter, nil);
	}
	if (self.hasMention && !CGRectIsEmpty(self.mentionRect)) {
		UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:self.mentionRect
													 cornerRadius:TGCornerCapsule(self.mentionRect.size.height)];
		[self.mentionColor setFill];
		[p fill];
		UIFont *font = self.badgeFont ?: TGFontCaptionStrong();
		CGFloat textY = self.mentionRect.origin.y + floorf(TGCenteredOrigin(self.mentionRect.size.height, font.lineHeight));
		CGRect textRect = CGRectMake(self.mentionRect.origin.x, textY, self.mentionRect.size.width, font.lineHeight);
		TGDrawText(@"@", textRect, font,
				   self.mentionTextColor ?: [UIColor whiteColor], NSTextAlignmentCenter, nil);
	}
	if (self.hasReaction && !CGRectIsEmpty(self.reactionRect)) {
		UIBezierPath *circle = [UIBezierPath bezierPathWithRoundedRect:self.reactionRect
														  cornerRadius:TGCornerCapsule(self.reactionRect.size.height)];
		[self.reactionColor setFill];
		[circle fill];
		// Crisp vector heart centered inside the badge circle (no emoji font dependency on iOS 6).
		CGFloat insetH = TGMetricPadSmall + TGMetricBorderWidth;
		CGFloat insetV = TGMetricPadSmall + TGMetricPadTiny;
		CGRect hr = CGRectInset(self.reactionRect, insetH, insetV);
		CGFloat cx = CGRectGetMidX(hr);
		CGFloat topY = CGRectGetMinY(hr);
		CGFloat botY = CGRectGetMaxY(hr);
		CGFloat leftX = CGRectGetMinX(hr);
		CGFloat rightX = CGRectGetMaxX(hr);
		CGFloat hw = hr.size.width;
		CGFloat hh = hr.size.height;
		CGFloat lobeY = topY + hh * 0.32f;
		CGFloat notchY = topY + hh * 0.25f;
		CGFloat midCtrlY = topY + hh * 0.65f;
		CGFloat botCtrlY = botY - hh * 0.25f;
		CGFloat topCtrlY = topY - hh * 0.05f;
		CGFloat sideSpan = hw * 0.45f;
		CGFloat innerSpan = hw * 0.08f;
		UIBezierPath *heart = [UIBezierPath bezierPath];
		[heart moveToPoint:CGPointMake(cx, botY)];
		[heart addCurveToPoint:CGPointMake(leftX, lobeY)
				 controlPoint1:CGPointMake(cx - sideSpan, botCtrlY)
				 controlPoint2:CGPointMake(leftX, midCtrlY)];
		[heart addCurveToPoint:CGPointMake(cx, notchY)
				 controlPoint1:CGPointMake(leftX, topCtrlY)
				 controlPoint2:CGPointMake(cx - innerSpan, topCtrlY)];
		[heart addCurveToPoint:CGPointMake(rightX, lobeY)
				 controlPoint1:CGPointMake(cx + innerSpan, topCtrlY)
				 controlPoint2:CGPointMake(rightX, topCtrlY)];
		[heart addCurveToPoint:CGPointMake(cx, botY)
				 controlPoint1:CGPointMake(rightX, midCtrlY)
				 controlPoint2:CGPointMake(cx + sideSpan, botCtrlY)];
		[heart closePath];
		[self.reactionGlyphColor ?: [UIColor whiteColor] setFill];
		[heart fill];
	}
	if (self.hasPollVote && !CGRectIsEmpty(self.pollRect)) {
		UIBezierPath *circle = [UIBezierPath bezierPathWithRoundedRect:self.pollRect
														  cornerRadius:TGCornerCapsule(self.pollRect.size.height)];
		[self.pollColor setFill];
		[circle fill];
		// Three mini horizontal bars representing poll results.
		[self.pollGlyphColor ?: [UIColor whiteColor] setFill];
		CGFloat padX = TGMetricPadSmall + TGMetricBorderWidth;
		CGFloat padY = TGMetricPadSmall + TGMetricPadTiny;
		CGFloat bx = self.pollRect.origin.x + padX;
		CGFloat by = self.pollRect.origin.y + padY;
		CGFloat bw = self.pollRect.size.width - TGDoubled(padX);
		CGFloat barH = TGMetricBorderMedium;
		CGFloat stepY = TGMetricPadSmall;
		CGFloat w1 = bw * 0.65f;
		CGFloat w3 = bw * 0.80f;
		UIRectFill(CGRectMake(bx, by, w1, barH));
		UIRectFill(CGRectMake(bx, by + stepY, bw, barH));
		UIRectFill(CGRectMake(bx, by + TGDoubled(stepY), w3, barH));
	}
}

@end

@interface TGChatRowCell ()
@property (nonatomic, strong) TGChatRowMetaView *metaView;
@property (nonatomic, strong) UIImageView *avatar;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *previewLabel;
@property (nonatomic, strong) UILabel *dateLabel;
@property (nonatomic, strong) UILabel *badge;
@property (nonatomic, strong) UILabel *mentionBadge;
@property (nonatomic, strong) UIView *onlineDot;
@property (nonatomic, strong) UIImageView *storyRing;
@property (nonatomic, strong) UIImageView *tick;   // your own last message
@property (nonatomic, strong) UIImageView *pin;   // pinned to the top
@property (nonatomic, strong) UIImageView *statusIcon; // the emoji status after the title
@property (nonatomic, strong) UIImageView *lockIcon;   // a secret chat's padlock before it
@property (nonatomic, strong) UIImageView *muteIcon;   // beside the title of a muted chat
@property (nonatomic, strong) UIImageView *previewThumb; // 16x16 mini media thumbnail before preview text

@property (nonatomic, strong) NSMutableArray *trailingActionButtons;
@property (nonatomic, assign) CGFloat trailingActionsWidth;
@property (nonatomic, strong) NSMutableArray *leadingActionButtons;
@property (nonatomic, assign) CGFloat leadingActionsWidth;
@property (nonatomic, assign) BOOL swipeActionsOpen;
@property (nonatomic, assign) CGFloat currentSwipeOffset;
/// A close animation must not strip the buttons of a row that was swiped
/// again before the first animation finished.
@property (nonatomic, assign) NSUInteger swipeActionsGeneration;

@property (nonatomic, strong) NSDictionary *row;
@property (nonatomic, assign) TGChatRowAccessories accessories;
@property (nonatomic, assign) BOOL hasAccessories;

- (void)removeSwipeActionButtons;
- (void)setPreview:(NSString *)text author:(NSString *)author;
- (void)setPreview:(NSString *)text author:(NSString *)author customEmoji:(NSArray *)customEmoji;
- (void)setDraftPreview:(NSString *)draftText;
@end

static CGSize TGChatRowCellTextSize(NSString *text, UIFont *font) {
	return TGLineTextSize(text, font);
}

/// Their titles are a medium weight, not bold; Helvetica Neue has carried one
/// since iOS 5, and bold is the fallback where it does not.
static UIFont *TGChatRowCellTitleFont(void) {
	return TGFontListTitle();
}

/// The unread count occupies the badge slot; compact counts stop at 99+.

/// The unread count occupies the badge slot.
static NSString *TGChatRowCellBadgeText(NSDictionary *row) {
	NSInteger unread = [row[TGRowChatUnread] integerValue];
	if (unread <= 0)
		return @"";
	return [[TGChatListStore shared] compactBadgeTextForCount:unread];
}

static TGChatRowAccessories TGChatRowCellAccessories(NSDictionary *row,
		CGFloat width) {
	TGChatRowAccessories a = {0};
	CGFloat w = width > 0 ? width : TGMetricScreenWidth;
	a.width = w;
	CGFloat right = w - kInset;
	NSInteger unread = [row[TGRowChatUnread] integerValue];
	BOOL marked = [row[TGRowChatMarkedUnread] boolValue];
	BOOL hasBadge = unread > 0 || marked;
	BOOL hasPin = !hasBadge && [row[TGRowChatPinned] boolValue];
	CGFloat badgeW = 0;
	if (hasBadge){
		CGSize size = TGChatRowCellTextSize(TGChatRowCellBadgeText(row),
				TGFontCaptionStrong());
		badgeW = MAX(TGMetricChatBadgeHeight, ceilf(size.width) + kBadgePad);
	}
	a.hasBadge = hasBadge;
	a.hasPin = hasPin;
	a.badgeWidth = badgeW;

	CGFloat previewRight = right;
	TGChatListRowAccessories(right, TGMetricChatBadgeTop, hasBadge, badgeW,
			TGMetricChatBadgeHeight, hasPin, kPinGlyph, TGMetricPad,
			&a.badgeFrame, &a.pinFrame, &previewRight);

	a.hasMentions = [row[TGRowChatMentions] integerValue] > 0;
	if (a.hasMentions){
		CGFloat side = TGMetricChatBadgeHeight;
		CGFloat x = previewRight - side;
		a.mentionFrame = CGRectMake(x, TGMetricChatBadgeTop, side, side);
		previewRight = x - TGMetricPadSmall;
	}
	a.hasReactions = [row[TGRowChatReactions] integerValue] > 0;
	if (a.hasReactions){
		CGFloat side = TGMetricChatBadgeHeight;
		CGFloat x = previewRight - side;
		a.reactionFrame = CGRectMake(x, TGMetricChatBadgeTop, side, side);
		previewRight = x - TGMetricPadSmall;
	}
	a.hasPollVotes = [row[TGRowChatPollVotes] integerValue] > 0;
	if (a.hasPollVotes){
		CGFloat side = TGMetricChatBadgeHeight;
		CGFloat x = previewRight - side;
		a.pollFrame = CGRectMake(x, TGMetricChatBadgeTop, side, side);
		previewRight = x - TGMetricPadSmall;
	}
	a.previewRight = previewRight;
	return a;
}

/// The ring, drawn once per colour: a stroked layer on a scrolling row is
/// what the pre-baked avatar circle exists to avoid.
static UIImage *TGChatRowStoryRingImage(CGSize side, UIColor *colour) {
	static NSMutableDictionary *cache = nil;
	if (!cache)
		cache = [NSMutableDictionary dictionary];
	id key = colour ?: [NSNull null];
	UIImage *image = cache[key];
	if (image)
		return image;
	UIGraphicsBeginImageContextWithOptions(side, NO, 0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	CGContextSetStrokeColorWithColor(ctx, colour.CGColor);
	CGContextSetLineWidth(ctx, TGMetricBorderMedium);
	CGFloat half = TGHalf(TGMetricBorderMedium);
	CGContextStrokeEllipseInRect(ctx, CGRectMake(half, half, side.width - TGMetricBorderMedium, side.height - TGMetricBorderMedium));
	image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	if (image)
		cache[key] = image;
	return image;
}

@implementation TGChatRowCell

+ (CGFloat)statusSide {
	return kStatusGlyph;
}

+ (CGFloat)heightForRow:(NSDictionary *)row {
	(void)row;
	return kRowHeight;
}

+ (instancetype)cellForTableView:(UITableView *)tableView
							 row:(NSDictionary *)row {
	static NSString *reuse = @"TGChatRowCell";
	TGChatRowCell *cell = [tableView dequeueReusableCellWithIdentifier:reuse];
	if (!cell)
		cell = [[TGChatRowCell alloc] initWithStyle:UITableViewCellStyleDefault
									 reuseIdentifier:reuse];
	[cell configureWithRow:row];
	return cell;
}

+ (NSValue *)accessoriesValueForRow:(NSDictionary *)row width:(CGFloat)width {
	TGChatRowAccessories accessories = TGChatRowCellAccessories(row, width);
	return [NSValue valueWithBytes:&accessories
						  objCType:@encode(TGChatRowAccessories)];
}

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (!self)
		return nil;

	TGTheme *theme = [TGTheme shared];

	self.backgroundColor = [theme listBackgroundColour];
	self.contentView.backgroundColor = [theme listBackgroundColour];

	self.avatar = [[UIImageView alloc] initWithFrame:CGRectMake(kInset, TGCenteredOrigin(kRowHeight, kAvatar), kAvatar, kAvatar)];
	// Pre-baked circle bitmap: no cornerRadius or shouldRasterize layer on scrolling rows.
	self.avatar.contentMode = UIViewContentModeScaleAspectFill;
	self.avatar.opaque = NO;
	self.avatar.backgroundColor = [UIColor clearColor];
	[self.contentView addSubview:self.avatar];

	self.titleLabel = [[UILabel alloc] init];
	// Clear, or iOS 6 paints the label's default white box.
	self.titleLabel.backgroundColor = [UIColor clearColor];
	self.titleLabel.font = TGChatRowCellTitleFont();
	self.titleLabel.textColor = [theme primaryTextColour];
	self.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
	[self.contentView addSubview:self.titleLabel];

	self.previewLabel = [[UILabel alloc] init];
	// Clear, or iOS 6 paints the label's default white box.
	self.previewLabel.backgroundColor = [UIColor clearColor];
	self.previewLabel.font = TGFontBody();
	self.previewLabel.textColor = [theme secondaryTextColour];
	self.previewLabel.numberOfLines = 2;
	self.previewLabel.lineBreakMode = NSLineBreakByTruncatingTail;
	[self.contentView addSubview:self.previewLabel];

	self.metaView = [[TGChatRowMetaView alloc] init];
	[self.contentView addSubview:self.metaView];

	// Layout and measurement helpers: NOT added to contentView so backboardd
	// has 0 CALayers allocated for them during table scroll.
	self.dateLabel = [[UILabel alloc] init];
	self.dateLabel.font = TGFontSubhead();
	self.dateLabel.textColor = [theme listDateColour];

	self.badge = [[UILabel alloc] init];
	self.badge.textColor = [theme badgeTextColour];
	self.mentionBadge = [[UILabel alloc] init];
	self.mentionBadge.textColor = [theme badgeTextColour];
	self.tick = [[UIImageView alloc] init];
	self.pin = [[UIImageView alloc] init];

	// No disclosure arrow: a chat row is not a settings row.
	self.accessoryType = UITableViewCellAccessoryNone;
	return self;
}

- (UIImageView *)storyRing {
	if (!_storyRing) {
		CGFloat ringOut = TGMetricPadTiny + TGMetricBorderMedium;
		_storyRing = [[UIImageView alloc] initWithFrame:CGRectInset(self.avatar.frame, -ringOut, -ringOut)];
		_storyRing.hidden = YES;
		[self.contentView insertSubview:_storyRing belowSubview:self.avatar];
	}
	return _storyRing;
}

- (UIView *)onlineDot {
	if (!_onlineDot) {
		TGTheme *theme = [TGTheme shared];
		CGFloat dot = kOnlineDotSide;
		_onlineDot = [[UIView alloc] initWithFrame:
				CGRectMake(kInset + kAvatar - dot, TGCenteredOrigin(kRowHeight, kAvatar) + kAvatar - dot, dot, dot)];
		_onlineDot.backgroundColor = [theme onlineColour];
		_onlineDot.layer.cornerRadius = TGCornerCapsule(dot);
		_onlineDot.layer.borderWidth = TGMetricBorderThick;
		_onlineDot.layer.borderColor = [theme listBackgroundColour].CGColor;
		_onlineDot.hidden = YES;
		[self.contentView addSubview:_onlineDot];
	}
	return _onlineDot;
}

- (UIImageView *)muteIcon {
	if (!_muteIcon) {
		_muteIcon = [[UIImageView alloc] init];
		_muteIcon.contentMode = UIViewContentModeScaleAspectFit;
		_muteIcon.hidden = YES;
		[self.contentView addSubview:_muteIcon];
	}
	return _muteIcon;
}

- (UIImageView *)lockIcon {
	if (!_lockIcon) {
		_lockIcon = [[UIImageView alloc] init];
		_lockIcon.contentMode = UIViewContentModeScaleAspectFit;
		_lockIcon.hidden = YES;
		[self.contentView addSubview:_lockIcon];
	}
	return _lockIcon;
}

- (UIImageView *)statusIcon {
	if (!_statusIcon) {
		_statusIcon = [[UIImageView alloc] init];
		_statusIcon.contentMode = UIViewContentModeScaleAspectFit;
		_statusIcon.hidden = YES;
		[self.contentView addSubview:_statusIcon];
	}
	return _statusIcon;
}

- (UIImageView *)previewThumb {
	if (!_previewThumb) {
		_previewThumb = [[UIImageView alloc] init];
		_previewThumb.contentMode = UIViewContentModeScaleAspectFill;
		_previewThumb.clipsToBounds = YES;
		_previewThumb.hidden = YES;
		[self.contentView addSubview:_previewThumb];
	}
	return _previewThumb;
}

#pragma mark - row

- (void)configureWithRow:(NSDictionary *)row {
	self.row = row;
	TGTheme *theme = [TGTheme shared];
	// M24: a pinned row keeps a faint plate behind it, as official lists do.
	BOOL pinnedRow = [row[TGRowChatPinned] boolValue];
	UIColor *bg = pinnedRow ? [theme pinnedChatBackgroundColour]
			: [theme listBackgroundColour];

	self.backgroundColor = bg;
	self.contentView.backgroundColor = bg;
	self.titleLabel.backgroundColor = bg;
	self.titleLabel.opaque = YES;
	self.titleLabel.textColor = [theme primaryTextColour];
	self.previewLabel.backgroundColor = bg;
	self.previewLabel.opaque = YES;
	self.previewLabel.textColor = [theme secondaryTextColour];
	self.dateLabel.backgroundColor = bg;
	self.dateLabel.opaque = YES;
	self.dateLabel.textColor = [theme listDateColour];
	self.dateLabel.text = @"";
	if (_onlineDot) {
		_onlineDot.layer.borderColor = bg.CGColor;
		_onlineDot.hidden = YES;
	}
	if (_storyRing)
		_storyRing.hidden = YES;
	self.metaView.separatorColor = [theme separatorColour];
	if ([theme isDark]) {
		UIView *selection = [[UIView alloc] init];
		selection.backgroundColor = [theme inputBarColour];
		self.selectedBackgroundView = selection;
	} else {
		self.selectedBackgroundView = nil;
	}

	self.tick.hidden = YES;
	self.tick.image = nil;
	if (_muteIcon) {
		_muteIcon.hidden = YES;
		_muteIcon.image = nil;
	}
	self.pin.hidden = YES;
	self.pin.image = nil;
	if (_statusIcon) {
		_statusIcon.hidden = YES;
		_statusIcon.image = nil;
	}
	if (_lockIcon) {
		_lockIcon.hidden = YES;
		_lockIcon.image = nil;
	}
	self.mentionBadge.hidden = YES;
	self.badge.hidden = YES;
	self.badge.text = @"";
	self.badge.backgroundColor = [theme badgeColour];
	self.avatar.image = nil;
	self.avatar.opaque = NO;
	self.avatar.backgroundColor = [UIColor clearColor];

	NSString *title = row[TGRowTitle];
	if (![title isKindOfClass:NSString.class])
		title = @"";
	BOOL saved = [row[TGRowChatSaved] boolValue];
	int64_t statusId = saved ? 0
			: [row[TGRowChatStatusEmojiId] longLongValue];
	BOOL secret = [row[TGRowChatSecret] boolValue];
	if (secret) {
		self.lockIcon.hidden = NO;
		self.lockIcon.image = [TGIcons glyphNamed:@"lock" colour:[theme onlineColour]
											  side:kMuteGlyph];
	} else if (_lockIcon) {
		_lockIcon.hidden = YES;
		_lockIcon.image = nil;
	}
	BOOL verified = [row[TGRowVerified] boolValue];
	BOOL premium = [row[TGRowPremium] boolValue];
	if (!verified || !premium){
		int64_t peerId = [row[TGRowChatId] longLongValue];
		if (peerId){
			TGPeer *peer = [[TGPeerStore shared] peerForId:peerId];
			if (peer){
				if (!verified) verified = peer.verified;
				if (!premium) premium = peer.isPremium;
			}
		}
	}
	self.titleLabel.attributedText = TGNameWithBadges(title, statusId, verified, premium,
			self.titleLabel.font, [self titleColour]);

	NSString *date = row[TGRowChatDate];
	self.dateLabel.text = [date isKindOfClass:NSString.class] ? date : @"";

	NSString *action = row[TGRowChatAction];
	NSString *draft = row[TGRowChatDraft];
	UIImage *previewImg = [row[TGRowChatPreviewImage] isKindOfClass:UIImage.class]
			? row[TGRowChatPreviewImage] : nil;
	if ([action isKindOfClass:NSString.class] && action.length){
		self.previewLabel.text = action;
		self.previewLabel.textColor = [theme typingColour];
		if (_previewThumb) { _previewThumb.hidden = YES; _previewThumb.image = nil; }
	} else if ([draft isKindOfClass:NSString.class] && draft.length){
		[self setDraftPreview:draft];
		if (_previewThumb) { _previewThumb.hidden = YES; _previewThumb.image = nil; }
	} else {
		[self setPreview:row[TGRowChatPreview]
				  author:row[TGRowChatAuthor]
			 customEmoji:row[TGRowChatCustomEmoji]];
		if (previewImg) {
			self.previewThumb.image = previewImg;
			self.previewThumb.hidden = NO;
		} else if (_previewThumb) {
			_previewThumb.hidden = YES;
			_previewThumb.image = nil;
		}
	}

	BOOL online = [row[TGRowChatOnline] boolValue];
	if (online) {
		self.onlineDot.hidden = NO;
	} else if (_onlineDot) {
		_onlineDot.hidden = YES;
	}

	NSInteger ring = [row[TGRowChatStoryRing] integerValue];
	if (ring) {
		self.storyRing.hidden = NO;
		self.storyRing.image = TGChatRowStoryRingImage(self.storyRing.bounds.size,
				ring == 2 ? [theme accentColour] : [theme secondaryTextColour]);
	} else if (_storyRing) {
		_storyRing.hidden = YES;
	}

	// Your own last message shows whether it has been read, beside the date.
	// Saved Messages has no one to read it. A refused message takes the tick's
	// slot with the same mark the chat bubble uses.
	if (!saved && [row[TGRowChatFailed] boolValue]){
		self.tick.image = [TGIcons glyphNamed:@"error"
									   colour:[theme destructiveColour]
										 side:kRowGlyph];
		self.tick.hidden = NO;
	} else if (!saved && [row[TGRowChatOutgoing] boolValue] && ![action length]){
		BOOL read = [row[TGRowChatRead] boolValue];
		self.tick.image = [TGIcons ticksColour:[theme ticksColour] read:read];
		self.tick.hidden = NO;
	}

	BOOL muted = [row[TGRowChatMuted] boolValue];
	if (muted) {
		self.muteIcon.hidden = NO;
		self.muteIcon.image = [TGIcons glyphNamed:@"mute"
										   colour:[theme listDateColour]
											 side:kRowGlyph];
	} else if (_muteIcon) {
		_muteIcon.hidden = YES;
		_muteIcon.image = nil;
	}

	NSInteger unread = [row[TGRowChatUnread] integerValue];
	NSInteger mentions = [row[TGRowChatMentions] integerValue];
	self.mentionBadge.hidden = (mentions <= 0);

	BOOL marked = [row[TGRowChatMarkedUnread] boolValue];
	BOOL anyBadge = unread > 0 || marked;
	self.badge.hidden = !anyBadge;
	// The unread count occupies the badge slot; the pin only shows when that
	// slot is free.
	self.pin.hidden = anyBadge || ![row[TGRowChatPinned] boolValue];
	if (!self.pin.hidden)
		self.pin.image = [TGIcons glyphNamed:@"pin"
									  colour:[theme listDateColour]
										side:kRowGlyph];
	self.badge.text = TGChatRowCellBadgeText(row);
	// A muted chat still counts, it just stops shouting about it.
	self.badge.backgroundColor = muted
			? [theme mutedBadgeColour] : [theme badgeColour];

	NSString *glyph = row[TGRowChatAvatarGlyph];
	UIImage *photo = row[TGRowChatAvatarImage];
	if ([glyph isEqualToString:TGChatAvatarGlyphArchive])
		photo = [TGIcons archiveAvatarOfSide:kAvatar];
	else if ([glyph isEqualToString:TGChatAvatarGlyphSaved])
		photo = [TGIcons savedMessagesAvatarOfSide:kAvatar];
	if (![photo isKindOfClass:UIImage.class]){
		NSString *initials = [TGIcons initialsForTitle:title];
		photo = [TGIcons avatarWithInitials:initials
									   size:kAvatar
								   colourId:[row[TGRowChatAvatarId] longLongValue]];
	}
	self.avatar.image = photo;

	NSValue *boxed = row[TGRowChatLayout];
	if ([boxed isKindOfClass:NSValue.class]){
		[boxed getValue:&_accessories];
	} else {
		_accessories = TGChatRowCellAccessories(row, 0);
	}
	self.hasAccessories = YES;
	[self setNeedsLayout];
}

- (void)setPreview:(NSString *)text author:(NSString *)author {
	[self setPreview:text author:author customEmoji:nil];
}

static NSString *TGSafeEmojiFallback(NSString *emoji) {
	if (!emoji.length) return @"";
	if ([TGCapabilities canDrawEmoji:emoji]) return emoji;
	NSString *fallback = TGChatListSafeEmojiFallback(emoji);
	if (fallback.length && [TGCapabilities canDrawEmoji:fallback])
		return fallback;
	return [TGCapabilities canDrawEmoji:@"✨"] ? @"✨" : @"";
}

- (void)setPreview:(NSString *)text author:(NSString *)author customEmoji:(NSArray *)customEmoji {
	TGTheme *theme = [TGTheme shared];
	text = text ?: @"";

	Class attachmentClass = NSClassFromString(@"NSTextAttachment");
	// iOS 6 has a private NSTextAttachment without -setBounds:, so the
	// picture would be laid out at its own size and move the line.
	BOOL canUseAttachments = (attachmentClass != nil &&
			[attachmentClass instancesRespondToSelector:@selector(setBounds:)] &&
			[NSAttributedString respondsToSelector:@selector(attributedStringWithAttachment:)]);

	if (![self.previewLabel respondsToSelector:@selector(setAttributedText:)]) {
		self.previewLabel.text = [TGChatRowPreviewPrefix(author) stringByAppendingString:text];
		return;
	}

	if (![TGCapabilities canRenderCustomEmoji])
		customEmoji = nil;

	BOOL undrawable = TGTextHasUndrawableEmoji(text);
	self.previewLabel.font = TGFontBody();
	if (!author.length && !undrawable && (!canUseAttachments || customEmoji.count == 0)) {
		self.previewLabel.text = text;
		self.previewLabel.textColor = [theme secondaryTextColour];
		return;
	}

	NSString *prefix = TGChatRowPreviewPrefix(author);
	NSUInteger authorOffset = prefix.length;
	NSString *fullText = authorOffset > 0 ? [prefix stringByAppendingString:text] : text;

	NSMutableAttributedString *line = [[NSMutableAttributedString alloc]
			initWithString:fullText
				attributes:@{NSFontAttributeName: TGFontBody(),
							 NSForegroundColorAttributeName: [theme secondaryTextColour]}];

	if (authorOffset > 0) {
		[line addAttribute:NSForegroundColorAttributeName
					 value:[theme primaryTextColour]
					 range:NSMakeRange(0, authorOffset)];
	}

	UIFont *font = TGFontBody();
	CGFloat side = font.pointSize;
	UIFont *emojiFont = TGEmojiFontOfSize(side);

	if (customEmoji.count > 0) {
		NSMutableArray *entries = [NSMutableArray array];
		for (id item in customEmoji) {
			NSInteger off = 0;
			NSInteger len = 0;
			int64_t eid = 0;
			if ([item isKindOfClass:[NSDictionary class]]) {
				NSDictionary *dict = (NSDictionary *)item;
				off = [dict[@"offset"] integerValue];
				len = [dict[@"length"] integerValue];
				eid = [dict[@"customEmojiId"] longLongValue];
			} else if ([item isKindOfClass:[NSArray class]]) {
				NSArray *arr = (NSArray *)item;
				if (arr.count >= 3) {
					off = [arr[0] integerValue];
					len = [arr[1] integerValue];
					eid = [arr[2] longLongValue];
				}
			}
			if (len > 0 && eid > 0) {
				[entries addObject:@{
					@"offset" : @(off),
					@"length" : @(len),
					@"id"     : @(eid)
				}];
			}
		}

		// Sort from highest offset backwards so replacing earlier glyphs is not affected.
		[entries sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
			return [b[@"offset"] compare:a[@"offset"]];
		}];

		for (NSDictionary *entry in entries) {
			NSUInteger off = [entry[@"offset"] unsignedIntegerValue] + authorOffset;
			NSUInteger len = [entry[@"length"] unsignedIntegerValue];
			int64_t eid = [entry[@"id"] longLongValue];

			if (off + len > line.length) {
				continue;
			}

			UIImage *picture = canUseAttachments ? [[TGCustomEmojiStore shared] imageForId:eid side:side] : nil;
			if (picture) {
				id attachment = [[attachmentClass alloc] init];
				if ([attachment respondsToSelector:@selector(setImage:)])
					[attachment setImage:picture];
				if ([attachment respondsToSelector:@selector(setBounds:)])
					[attachment setBounds:CGRectMake(0, roundf(font.descender), side, side)];

				NSAttributedString *glyph = [NSAttributedString attributedStringWithAttachment:attachment];
				if (glyph) {
					[line replaceCharactersInRange:NSMakeRange(off, len) withAttributedString:glyph];
				}
			} else {
				// No attachment (iOS 6 or picture still loading): ensure fallback is drawable without tofu.
				NSString *fallback = [line.string substringWithRange:NSMakeRange(off, len)];
				if (![TGCapabilities canDrawEmoji:fallback]) {
					NSString *safe = TGSafeEmojiFallback(fallback);
					[line replaceCharactersInRange:NSMakeRange(off, len) withString:safe];
				}
			}
		}
	}

	// Drop selectors and map any remaining undrawable emojis across the whole line.
	if (undrawable)
		TGMarkUndrawableEmoji(line, TGFontBody().pointSize);

	// Ensure any remaining emoji characters in line have a safe fallback and use emojiFont.
	NSString *curr = line.string;
	NSUInteger currLen = curr.length;
	for (NSUInteger i = 0; i < currLen; ) {
		NSRange seqRange = [curr rangeOfComposedCharacterSequenceAtIndex:i];
		NSString *seq = [curr substringWithRange:seqRange];
		UTF32Char c = [seq characterAtIndex:0];
		if (CFStringIsSurrogateHighCharacter((UniChar)c) && seq.length >= 2) {
			c = CFStringGetLongCharacterForSurrogatePair((UniChar)c, [seq characterAtIndex:1]);
		}
		if (TGIsEmojiScalar(c)) {
			if (![TGCapabilities canDrawEmoji:seq]) {
				NSString *safe = TGSafeEmojiFallback(seq);
				[line replaceCharactersInRange:seqRange withString:safe];
				curr = line.string;
				currLen = curr.length;
				i += safe.length;
				continue;
			}
			if (emojiFont) {
				[line addAttribute:NSFontAttributeName value:emojiFont range:seqRange];
			}
		}
		i = NSMaxRange(seqRange);
	}

	self.previewLabel.attributedText = line;
}

- (void)setDraftPreview:(NSString *)draftText {
	TGTheme *theme = [TGTheme shared];
	draftText = draftText ?: @"";
	NSString *prefix = [TGLocalized(@"Draft") stringByAppendingString:@": "];
	if (![self.previewLabel respondsToSelector:@selector(setAttributedText:)]) {
		self.previewLabel.text = [prefix stringByAppendingString:draftText];
		self.previewLabel.textColor = [theme destructiveColour];
		return;
	}
	NSMutableAttributedString *line = [[NSMutableAttributedString alloc]
			initWithString:[prefix stringByAppendingString:draftText]
				attributes:@{NSFontAttributeName: TGFontBody(),
							 NSForegroundColorAttributeName: [theme secondaryTextColour]}];
	[line addAttribute:NSForegroundColorAttributeName
				 value:[theme destructiveColour]
				 range:NSMakeRange(0, prefix.length)];
	self.previewLabel.attributedText = line;
}

- (void)layoutSubviews {
	// UIKit sets the content view's frame in here, and a frame set under a
	// transform lands somewhere else: the swiped row ended up 228 pt to the right
	// of where it was slid to, covering the buttons it had just uncovered.
	CGAffineTransform slid = self.contentView.transform;
	BOOL isSlid = !CGAffineTransformIsIdentity(slid);
	if (isSlid)
		self.contentView.transform = CGAffineTransformIdentity;
	[super layoutSubviews];
	CGFloat w = self.contentView.bounds.size.width;
	CGFloat h = self.contentView.bounds.size.height;
	CGFloat right = w - kInset;

	// The first line: the date pinned to the right edge, the ticks before it,
	// and the title taking whatever is left.
	CGSize date = TGChatRowCellTextSize(self.dateLabel.text, self.dateLabel.font);
	CGRect dateFrame = CGRectMake(right - ceilf(date.width), kFirstLineTop + TGMetricBorderWidth,
			ceilf(date.width), TGMetricLineBody);
	self.dateLabel.frame = dateFrame;
	CGFloat titleRight = CGRectGetMinX(dateFrame) - TGMetricChatCellDateGap;
	CGRect tickFrame = CGRectZero;
	if (!self.tick.hidden) {
		tickFrame = CGRectMake(titleRight - TGMetricTicksWidth,
				kFirstLineTop + TGMetricPadSmall, TGMetricTicksWidth,
				TGMetricTicksHeight);
		self.tick.frame = tickFrame;
		titleRight -= (TGMetricTicksWidth + TGMetricPadSmall);
	}

	// Title, then the status, then the mute glyph: the title gives way to both.
	CGFloat muteW = (_muteIcon && !_muteIcon.hidden) ? kMuteRoom : 0;
	CGFloat statusW = (_statusIcon && !_statusIcon.hidden) ? kStatusRoom : 0;
	CGFloat titleLeft = kTextLeft;
	if (_lockIcon && !_lockIcon.hidden){
		_lockIcon.frame = CGRectMake(kTextLeft, kFirstLineTop + TGMetricPadTiny,
				kMuteGlyph, kMuteGlyph);
		titleLeft += kMuteRoom;
	}
	CGFloat titleRoom = MAX(0, titleRight - titleLeft - muteW - statusW);
	CGFloat titleW = titleRoom;
	if (muteW > 0 || statusW > 0) {
		CGFloat textW = 0;
		if (self.titleLabel.attributedText.length > 0 && [self.titleLabel.attributedText respondsToSelector:@selector(boundingRectWithSize:options:context:)]) {
			CGRect r = [self.titleLabel.attributedText boundingRectWithSize:CGSizeMake(titleRoom, TGMetricLineRow)
															        options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
															        context:nil];
			textW = ceilf(r.size.width) + TGMetricPadSmall;
		} else {
			NSString *titleStr = self.titleLabel.text.length ? self.titleLabel.text : (self.row[TGRowTitle] ?: @"");
			textW = ceilf(TGChatRowCellTextSize(titleStr, self.titleLabel.font).width) + TGMetricPadSmall;
		}
		titleW = MIN(textW, titleRoom);
	}
	self.titleLabel.frame = CGRectMake(titleLeft, kFirstLineTop, titleW, TGMetricLineRow);
	CGFloat afterTitle = titleLeft + titleW + TGMetricBubbleRowInset;
	if (_statusIcon && !_statusIcon.hidden){
		_statusIcon.frame = CGRectMake(afterTitle,
				kFirstLineTop + TGCenteredOrigin(TGMetricLineRow, kStatusGlyph), kStatusGlyph, kStatusGlyph);
		afterTitle += statusW;
	}
	if (_muteIcon && !_muteIcon.hidden)
		_muteIcon.frame = CGRectMake(afterTitle,
				kFirstLineTop + TGMetricPadTiny, kMuteGlyph, kMuteGlyph);

	// The second line: the unread count at the right edge, the pin beside it,
	// and the preview wrapping onto a second line up to whichever is leftmost.
	// The two are not alternatives - a pinned chat with unread messages keeps
	// both, which is what the official row shows.
	TGChatRowAccessories accessories = self.accessories;
	if (!self.hasAccessories || fabs(accessories.width - w) > 0.5f)
		accessories = TGChatRowCellAccessories(self.row, w);
	self.badge.frame = accessories.badgeFrame;
	self.pin.frame = accessories.pinFrame;
	if (!self.mentionBadge.hidden)
		self.mentionBadge.frame = accessories.mentionFrame;
	CGFloat previewRight = accessories.previewRight;

	// Flatten trailing accessories (date, ticks, badge, mentionBadge, pin) and hairline separator into self.metaView
	CGFloat metaLeft = kTextLeft;
	self.metaView.frame = CGRectMake(metaLeft, 0, w - metaLeft, h);

	CGFloat hair = TGMetricHairline;
	self.metaView.separatorColor = [[TGTheme shared] separatorColour];
	self.metaView.separatorRect = CGRectMake(0, h - hair, w - metaLeft, hair);

	self.metaView.dateText = self.dateLabel.text;
	self.metaView.dateFont = TGFontSubhead();
	self.metaView.dateColor = self.dateLabel.textColor;
	self.metaView.dateRect = CGRectOffset(dateFrame, -metaLeft, 0);

	if (!self.tick.hidden && self.tick.image) {
		self.metaView.tickImage = self.tick.image;
		self.metaView.tickRect = CGRectOffset(tickFrame, -metaLeft, 0);
	} else {
		self.metaView.tickImage = nil;
		self.metaView.tickRect = CGRectZero;
	}

	if (!self.badge.hidden && self.badge.text.length) {
		self.metaView.badgeText = self.badge.text;
		self.metaView.badgeFont = TGFontCaptionStrong();
		self.metaView.badgeColor = self.badge.backgroundColor;
		self.metaView.badgeTextColor = self.badge.textColor;
		self.metaView.badgeRect = CGRectOffset(accessories.badgeFrame, -metaLeft, 0);
	} else {
		self.metaView.badgeText = nil;
		self.metaView.badgeRect = CGRectZero;
	}

	if (!self.pin.hidden && self.pin.image) {
		self.metaView.pinImage = self.pin.image;
		self.metaView.pinRect = CGRectOffset(accessories.pinFrame, -metaLeft, 0);
	} else {
		self.metaView.pinImage = nil;
		self.metaView.pinRect = CGRectZero;
	}

	if (!self.mentionBadge.hidden) {
		self.metaView.hasMention = YES;
		self.metaView.mentionColor = self.mentionBadge.backgroundColor;
		self.metaView.mentionTextColor = self.mentionBadge.textColor;
		self.metaView.mentionRect = CGRectOffset(accessories.mentionFrame, -metaLeft, 0);
	} else {
		self.metaView.hasMention = NO;
		self.metaView.mentionRect = CGRectZero;
	}

	TGTheme *metaTheme = [TGTheme shared];
	if (accessories.hasReactions) {
		self.metaView.hasReaction = YES;
		self.metaView.reactionColor = [metaTheme destructiveColour];
		self.metaView.reactionGlyphColor = [metaTheme badgeTextColour];
		self.metaView.reactionRect = CGRectOffset(accessories.reactionFrame, -metaLeft, 0);
	} else {
		self.metaView.hasReaction = NO;
		self.metaView.reactionRect = CGRectZero;
	}

	if (accessories.hasPollVotes) {
		self.metaView.hasPollVote = YES;
		self.metaView.pollColor = [metaTheme accentColour];
		self.metaView.pollGlyphColor = [metaTheme badgeTextColour];
		self.metaView.pollRect = CGRectOffset(accessories.pollFrame, -metaLeft, 0);
	} else {
		self.metaView.hasPollVote = NO;
		self.metaView.pollRect = CGRectZero;
	}

	[self.metaView setNeedsDisplay];

	// Keep individual accessories hidden so CALayer skips compositing them
	self.dateLabel.hidden = YES;
	self.tick.hidden = YES;
	self.badge.hidden = YES;
	self.mentionBadge.hidden = YES;
	self.pin.hidden = YES;

	CGFloat previewX = kTextLeft;
	if (_previewThumb && !_previewThumb.hidden) {
		_previewThumb.frame = CGRectMake(kTextLeft, kSecondLineTop + TGMetricBorderWidth,
				kMuteGlyph, kMuteGlyph);
		previewX = kTextLeft + kMuteGlyph + TGMetricPadSmall;
	}
	CGFloat previewW = MAX(0, previewRight - previewX);
	CGSize fit = [self.previewLabel sizeThatFits:CGSizeMake(previewW, kPreviewMax)];
	self.previewLabel.frame = CGRectMake(previewX, kSecondLineTop, previewW,
			MIN(ceilf(fit.height), kPreviewMax - TGMetricPadTiny));

	// Layout trailing buttons along the right edge
	if (self.trailingActionButtons.count){
		CGFloat x = self.bounds.size.width - self.trailingActionsWidth;
		for (UIButton *button in self.trailingActionButtons){
			button.frame = CGRectMake(x, 0, kSwipeActionWidth, self.bounds.size.height);
			x += kSwipeActionWidth;
		}
	}
	// Layout leading buttons along the left edge
	if (self.leadingActionButtons.count){
		CGFloat x = 0;
		for (UIButton *button in self.leadingActionButtons){
			button.frame = CGRectMake(x, 0, kSwipeActionWidth, self.bounds.size.height);
			x += kSwipeActionWidth;
		}
	}
	if (isSlid)
		self.contentView.transform = slid;
}

- (void)applyTheme {
	TGTheme *theme = [TGTheme shared];
	BOOL pinnedRow = [self.row[TGRowChatPinned] boolValue];
	UIColor *bg = pinnedRow ? [theme pinnedChatBackgroundColour]
			: [theme listBackgroundColour];
	self.backgroundColor = bg;
	self.contentView.backgroundColor = bg;
	self.titleLabel.backgroundColor = bg;
	self.previewLabel.backgroundColor = bg;
	self.dateLabel.backgroundColor = bg;
	self.titleLabel.textColor = [self titleColour];
	self.previewLabel.textColor = [theme secondaryTextColour];
	self.dateLabel.textColor = [theme listDateColour];
	self.badge.backgroundColor = [theme badgeColour];
	self.badge.textColor = [theme badgeTextColour];
	self.mentionBadge.backgroundColor = [theme accentColour];
	self.mentionBadge.textColor = [theme badgeTextColour];
	if (_onlineDot) {
		_onlineDot.backgroundColor = [theme onlineColour];
		_onlineDot.layer.borderColor = bg.CGColor;
	}
	self.metaView.separatorColor = [theme separatorColour];
	self.metaView.dateColor = [theme listDateColour];
	[self.metaView setNeedsDisplay];
}

- (CGFloat)swipeActionsWidth {
	return self.trailingActionsWidth + self.leadingActionsWidth;
}

static NSString *TGSwipeGlyphForTitle(NSString *title) {
	NSString *low = title.lowercaseString;
	if ([low isEqualToString:@"unmute"]) return @"unmute";
	if ([low isEqualToString:@"mute"]) return @"mute";
	if ([low isEqualToString:@"delete"] || [low isEqualToString:@"leave"]) return @"delete";
	if ([low isEqualToString:@"unarchive"]) return @"unarchive";
	if ([low isEqualToString:@"archive"]) return @"archive";
	if ([low isEqualToString:@"unpin"]) return @"unpin";
	if ([low isEqualToString:@"pin"]) return @"pin";
	if ([low rangeOfString:@"read"].location != NSNotFound) return @"chats";
	return nil;
}

static UIButton *TGBuildSwipeActionButton(NSString *title, UIColor *bg, CGRect frame,
		id target, SEL action) {
	UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
	button.frame = frame;
	button.backgroundColor = bg;
	[button addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
	// Keep title on UIButton for action dispatch while rendering stacked glyph + label.
	[button setTitle:title ?: @"" forState:UIControlStateNormal];
	[button setTitleColor:[UIColor clearColor] forState:UIControlStateNormal];

	UIColor *fg = [[TGTheme shared] onAccentColour];
	NSString *glyphName = TGSwipeGlyphForTitle(title);
	UIImage *glyph = glyphName ? [TGIcons menuGlyphNamed:glyphName] : nil;
	CGFloat w = frame.size.width;
	CGFloat h = frame.size.height;
	if (glyph) {
		CGFloat iconSide = TGMetricMenuGlyph;
		CGFloat labelH = TGMetricLineMicro;
		CGFloat gap = TGMetricPadTiny;
		CGFloat topY = TGCenteredOrigin(h, iconSide + gap + labelH);
		UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(
				TGCenteredOrigin(w, iconSide), topY, iconSide, iconSide)];
		iv.image = glyph;
		iv.contentMode = UIViewContentModeScaleAspectFit;
		iv.userInteractionEnabled = NO;
		[TGIcons tintImageView:iv colour:fg];
		[button addSubview:iv];

		UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(
				TGMetricPadTiny, topY + iconSide + gap, w - TGDoubled(TGMetricPadTiny), labelH)];
		lbl.backgroundColor = [UIColor clearColor];
		lbl.font = TGFontCaptionStrong();
		lbl.textColor = fg;
		lbl.textAlignment = NSTextAlignmentCenter;
		lbl.text = title ?: @"";
		lbl.userInteractionEnabled = NO;
		[button addSubview:lbl];
	} else {
		[button setTitleColor:fg forState:UIControlStateNormal];
		button.titleLabel.font = TGFontCaptionStrong();
	}
	return button;
}

- (void)revealSwipeActionsWithTrailingTitles:(NSArray *)trailingTitles
                             trailingColours:(NSArray *)trailingColours
                               leadingTitles:(NSArray *)leadingTitles
                              leadingColours:(NSArray *)leadingColours
                                      target:(id)target
                                      action:(SEL)action {
	self.swipeActionsGeneration++;
	[self removeSwipeActionButtons];

	CGFloat h = self.bounds.size.height > 0 ? self.bounds.size.height : kRowHeight;
	CGFloat w = self.bounds.size.width > 0 ? self.bounds.size.width : (self.superview.bounds.size.width > 0 ? self.superview.bounds.size.width : 320.0f);

	// Trailing buttons (shown when dragging left, offset < 0)
	if (trailingTitles.count){
		self.trailingActionButtons = [NSMutableArray arrayWithCapacity:trailingTitles.count];
		self.trailingActionsWidth = (CGFloat)trailingTitles.count * kSwipeActionWidth;
		CGFloat x = w - self.trailingActionsWidth;
		for (NSUInteger i = 0; i < trailingTitles.count; i++){
			NSString *title = i < trailingTitles.count ? trailingTitles[i] : @"";
			UIColor *bg = i < trailingColours.count ? trailingColours[i] : [[TGTheme shared] archiveActionColour];
			UIButton *button = TGBuildSwipeActionButton(title, bg, CGRectMake(x, 0, kSwipeActionWidth, h), target, action);
			x += kSwipeActionWidth;
			[self insertSubview:button belowSubview:self.contentView];
			[self.trailingActionButtons addObject:button];
		}
	}

	// Leading buttons (shown when dragging right, offset > 0)
	if (leadingTitles.count){
		self.leadingActionButtons = [NSMutableArray arrayWithCapacity:leadingTitles.count];
		self.leadingActionsWidth = (CGFloat)leadingTitles.count * kSwipeActionWidth;
		CGFloat x = 0;
		for (NSUInteger i = 0; i < leadingTitles.count; i++){
			NSString *title = i < leadingTitles.count ? leadingTitles[i] : @"";
			UIColor *bg = i < leadingColours.count ? leadingColours[i] : [[TGTheme shared] accentColour];
			UIButton *button = TGBuildSwipeActionButton(title, bg, CGRectMake(x, 0, kSwipeActionWidth, h), target, action);
			x += kSwipeActionWidth;
			[self insertSubview:button belowSubview:self.contentView];
			[self.leadingActionButtons addObject:button];
		}
	}

	self.clipsToBounds = YES;
	self.swipeActionsOpen = NO;
	self.currentSwipeOffset = 0;
	self.contentView.transform = CGAffineTransformIdentity;
	[self setNeedsLayout];
}

- (void)revealSwipeActionsWithTitles:(NSArray *)titles
                             colours:(NSArray *)colours
                              target:(id)target
                              action:(SEL)action {
	[self revealSwipeActionsWithTrailingTitles:titles
	                           trailingColours:colours
	                             leadingTitles:nil
	                            leadingColours:nil
	                                    target:target
	                                    action:action];
}

- (void)setSwipeActionsOffset:(CGFloat)offset {
	if (offset < 0){
		// Dragging left: show trailing, hide leading
		for (UIButton *b in self.leadingActionButtons) b.hidden = YES;
		for (UIButton *b in self.trailingActionButtons) b.hidden = NO;
		CGFloat maxOffset = self.trailingActionsWidth;
		if (maxOffset > 0 && offset < -maxOffset)
			offset = -maxOffset;
	} else if (offset > 0){
		// Dragging right: show leading, hide trailing
		for (UIButton *b in self.leadingActionButtons) b.hidden = NO;
		for (UIButton *b in self.trailingActionButtons) b.hidden = YES;
		CGFloat maxOffset = self.leadingActionsWidth;
		if (maxOffset > 0 && offset > maxOffset)
			offset = maxOffset;
	}
	self.currentSwipeOffset = offset;
	self.contentView.transform = CGAffineTransformMakeTranslation(offset, 0);
}

- (void)openTrailingSwipeActionsAnimated:(BOOL)animated {
	CGFloat width = self.trailingActionsWidth;
	if (width <= 0)
		return;
	CGFloat h = self.bounds.size.height > 0 ? self.bounds.size.height : kRowHeight;
	CGFloat w = self.bounds.size.width > 0 ? self.bounds.size.width : (self.superview.bounds.size.width > 0 ? self.superview.bounds.size.width : 320.0f);
	CGFloat x = w - width;
	for (UIButton *button in self.trailingActionButtons){
		button.frame = CGRectMake(x, 0, kSwipeActionWidth, h);
		x += kSwipeActionWidth;
		button.hidden = NO;
	}
	for (UIButton *b in self.leadingActionButtons) b.hidden = YES;
	self.swipeActionsOpen = YES;
	self.currentSwipeOffset = -width;
	if (!animated){
		self.contentView.transform = CGAffineTransformMakeTranslation(-width, 0);
		return;
	}
	[UIView animateWithDuration:TGAnimationDurationFast animations:^{
		self.contentView.transform = CGAffineTransformMakeTranslation(-width, 0);
	}];
}

- (void)openLeadingSwipeActionsAnimated:(BOOL)animated {
	CGFloat width = self.leadingActionsWidth;
	if (width <= 0)
		return;
	CGFloat h = self.bounds.size.height > 0 ? self.bounds.size.height : kRowHeight;
	CGFloat x = 0;
	for (UIButton *button in self.leadingActionButtons){
		button.frame = CGRectMake(x, 0, kSwipeActionWidth, h);
		x += kSwipeActionWidth;
		button.hidden = NO;
	}
	for (UIButton *b in self.trailingActionButtons) b.hidden = YES;
	self.swipeActionsOpen = YES;
	self.currentSwipeOffset = width;
	if (!animated){
		self.contentView.transform = CGAffineTransformMakeTranslation(width, 0);
		return;
	}
	[UIView animateWithDuration:TGAnimationDurationFast animations:^{
		self.contentView.transform = CGAffineTransformMakeTranslation(width, 0);
	}];
}

- (void)openSwipeActionsAnimated:(BOOL)animated {
	[self openTrailingSwipeActionsAnimated:animated];
}

- (void)closeSwipeActionsAnimated:(BOOL)animated {
	self.swipeActionsOpen = NO;
	self.currentSwipeOffset = 0;
	NSUInteger generation = ++self.swipeActionsGeneration;
	void (^finish)(void) = ^{
		if (self.swipeActionsGeneration != generation)
			return;
		[self removeSwipeActionButtons];
	};
	if (!animated || (!self.trailingActionButtons.count && !self.leadingActionButtons.count)){
		self.contentView.transform = CGAffineTransformIdentity;
		finish();
		return;
	}
	[UIView animateWithDuration:TGAnimationDurationFast animations:^{
		self.contentView.transform = CGAffineTransformIdentity;
	} completion:^(BOOL finished){
		finish();
	}];
}

- (void)removeSwipeActionButtons {
	for (UIButton *button in self.trailingActionButtons)
		[button removeFromSuperview];
	self.trailingActionButtons = nil;
	self.trailingActionsWidth = 0;

	for (UIButton *button in self.leadingActionButtons)
		[button removeFromSuperview];
	self.leadingActionButtons = nil;
	self.leadingActionsWidth = 0;
}

- (void)setEditing:(BOOL)editing animated:(BOOL)animated {
	[super setEditing:editing animated:animated];
	if (editing)
		[self closeSwipeActionsAnimated:NO];
}

/// Official marks a secret chat with a green padlock and a green name.
- (UIColor *)titleColour {
	TGTheme *theme = [TGTheme shared];
	return [self.row[TGRowChatSecret] boolValue] ? [theme onlineColour] : [theme primaryTextColour];
}

- (void)setSelected:(BOOL)selected animated:(BOOL)animated {
	[super setSelected:selected animated:animated];
	if (selected && !self.swipeActionsOpen)
		[self closeSwipeActionsAnimated:NO];
	TGTheme *theme = [TGTheme shared];
	if (selected) {
		self.contentView.backgroundColor = [theme accentColour];
		self.contentView.opaque = YES;
		self.titleLabel.backgroundColor = [UIColor clearColor];
		self.titleLabel.opaque = NO;
		self.titleLabel.textColor = [UIColor whiteColor];
		self.previewLabel.backgroundColor = [UIColor clearColor];
		self.previewLabel.opaque = NO;
		self.previewLabel.textColor = [UIColor whiteColor];
		self.dateLabel.backgroundColor = [UIColor clearColor];
		self.dateLabel.opaque = NO;
		self.dateLabel.textColor = [UIColor whiteColor];
		self.metaView.dateColor = [UIColor whiteColor];
	} else {
		BOOL pinnedRow = [self.row[TGRowChatPinned] boolValue];
		UIColor *bg = pinnedRow ? [theme cardBackgroundColour] : [theme listBackgroundColour];
		self.contentView.backgroundColor = bg;
		self.contentView.opaque = YES;
		self.titleLabel.backgroundColor = bg;
		self.titleLabel.opaque = YES;
		self.titleLabel.textColor = [self titleColour];
		self.previewLabel.backgroundColor = bg;
		self.previewLabel.opaque = YES;
		self.previewLabel.textColor = [theme secondaryTextColour];
		self.dateLabel.backgroundColor = bg;
		self.dateLabel.opaque = YES;
		self.dateLabel.textColor = [theme listDateColour];
		self.metaView.dateColor = [theme listDateColour];
	}
	[self.metaView setNeedsDisplay];
}

- (void)prepareForReuse {
	[super prepareForReuse];
	[self closeSwipeActionsAnimated:NO];
	[self.metaView reset];
	self.row = nil;
	self.hasAccessories = NO;
	self.dateLabel.hidden = YES;
}

@end
