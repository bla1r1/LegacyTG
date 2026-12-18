//
// TGProfileHeaderView.m
//
#import "TGProfileHeaderView.h"
#import "TGTheme.h"
#import "TGLottieView.h"
#import <AVFoundation/AVFoundation.h>
#import "TGStyle.h"
#import "TGIcons.h"
#import "TGNameWithStatus.h"
#import "TGLocalization.h"
#import "TGUIFormat.h"
#import "TGProfilePhotoPager.h"
#import "TGAvatarFill.h"

NSString *const TGProfileHeaderName = @"name";
NSString *const TGProfileHeaderAvatar = @"avatar";
NSString *const TGProfileHeaderInitials = @"initials";
NSString *const TGProfileHeaderColourId = @"colourId";
NSString *const TGProfileHeaderEmojiStatusId = @"emojiStatusId";
NSString *const TGProfileHeaderEmojiStatusImage = @"emojiStatusImage";
NSString *const TGProfileHeaderVerified = @"verified";
NSString *const TGProfileHeaderPremium = @"premium";
NSString *const TGProfileHeaderBotVerification = @"botVerification";
NSString *const TGProfileHeaderCoverTopColour = @"coverTopColour";
NSString *const TGProfileHeaderCoverBottomColour = @"coverBottomColour";
NSString *const TGProfileHeaderCoverSymbolColour = @"coverSymbolColour";
NSString *const TGProfileHeaderCoverEmoji = @"coverEmoji";
NSString *const TGProfileHeaderGifts = @"gifts";
NSString *const TGProfileHeaderStoryRing = @"storyRing";
NSString *const TGProfileHeaderStatus = @"status";
NSString *const TGProfileHeaderStatusColour = @"statusColour";
NSString *const TGProfileHeaderActions = @"actions";
NSString *const TGProfileHeaderActionTitle = @"title";
NSString *const TGProfileHeaderActionGlyph = @"glyph";
NSString *const TGProfileHeaderActionKey = @"key";
NSString *const TGProfileHeaderMusic = @"music";
NSString *const TGProfileHeaderMusicTitle = @"title";
NSString *const TGProfileHeaderMusicPerformer = @"performer";
NSString *const TGProfileHeaderLevel = @"level";
NSString *const TGProfileHeaderPhotoPager = @"photoPager";
NSString *const TGProfileHeaderTag = @"tag";
NSString *const TGProfileHeaderForum = @"forum";

// The header stacks a picture, a name and a status line, then the action
// plates. These named steps are the header's own; the values are the style
// scale the rest of the app uses.
static const CGFloat kHeaderAvatarTop = TGMetricPadLarge;
static const CGFloat kHeaderStoryRingOut = TGMetricPadSmall + TGMetricBorderThick;
static const CGFloat kHeaderNameTop = TGMetricPad;
static const CGFloat kHeaderTextInset = TGMetricPadMedium;
static const CGFloat kHeaderNameBadge = TGMetricLineCaption;
static const CGFloat kHeaderTileGap = TGMetricProfileButtonGap;
static const CGFloat kHeaderTileMargin = TGMetricPadMedium;
static const CGFloat kHeaderMusicInset = TGMetricPadMedium;
static const CGFloat kHeaderMusicTitleTop = TGMetricPadSmall;
static const CGFloat kHeaderMusicArtistTop = TGMetricPadSmall +
		TGMetricLineMicro;
static const CGFloat kHeaderMusicHeight = TGMetricRow;
static const CGFloat kHeaderMusicGlyph = TGMetricSearchIconSize;
static const CGFloat kHeaderMusicChevron = TGMetricGiftStar;
// The corner arcs of the square reach 0.25 * (1 + sqrt 2) of it from the centre.
static const CGFloat kHeaderForumCircle = 1.21f;
static const CGFloat kHeaderGiftSide = TGMetricGiftAvatar;
// PeerInfoCoverComponent's pattern: five rings of six symbols, the first 22 pt
// off the picture, fading out over a 380 x 254 ellipse.
static const NSInteger kHeaderPatternRows = 5;
static const NSInteger kHeaderPatternPerRow = 6;
static const CGFloat kHeaderPatternSide = 26.0f;
static const CGFloat kHeaderPatternMinScale = 0.7f;
static const CGFloat kHeaderPatternGap = 22.0f;
static const CGFloat kHeaderPatternRowStep = 28.0f;
static const CGFloat kHeaderPatternReachX = 190.0f;
static const CGFloat kHeaderPatternReachY = 127.0f;
static const CGFloat kHeaderPatternAlpha = 0.48f; // 0.6 fill under a 0.8 tint

/// Where the parts stand: the picture's bottom, the name in as many lines as
/// it needs, the status under it, then the tiles.
typedef struct {
	CGFloat nameY, nameHeight, statusY, actionsY;
} TGHeaderPlaces;

/// What stands beside the name: the marks after it, and the verifier's before
/// it, which the centred text needs on both sides.
static CGFloat TGHeaderTagWidth(NSDictionary *model) {
	NSString *tag = model[TGProfileHeaderTag];
	return tag.length ? ceilf([tag sizeWithFont:TGFontMicroStrong()].width) + TGMetricPad : 0;
}

static CGFloat TGHeaderNameRoom(CGFloat width, NSDictionary *model) {
	CGFloat marks = TGHeaderTagWidth(model);
	if (marks > 0)
		marks += TGMetricPadSmall;
	if ([model[TGProfileHeaderEmojiStatusImage] isKindOfClass:UIImage.class] ||
			[model[TGProfileHeaderEmojiStatusId] longLongValue])
		marks += kHeaderNameBadge + TGMetricPadSmall;
	if ([model[TGProfileHeaderVerified] boolValue] || [model[TGProfileHeaderPremium] boolValue])
		marks += kHeaderNameBadge + TGMetricPadSmall;
	if ([model[TGProfileHeaderBotVerification] isKindOfClass:UIImage.class])
		marks = MAX(marks, kHeaderNameBadge + TGMetricPadSmall);
	return width - TGDoubled(kHeaderTextInset) - TGDoubled(marks);
}

static NSArray *TGHeaderNameLines(CGFloat width, NSDictionary *model) {
	UIFont *font = TGFontProfileName();
	return TGWrappedLines(model[TGProfileHeaderName] ?: @"", TGHeaderNameRoom(width, model),
			^CGFloat(NSString *text){ return [text sizeWithFont:font].width; });
}

static TGHeaderPlaces TGHeaderPlacesFor(CGFloat width, NSDictionary *model) {
	TGHeaderPlaces places;
	places.nameHeight = TGMetricLineHero * TGHeaderNameLines(width, model).count;
	if (model[TGProfileHeaderPhotoPager]){
		// The photo takes the top; the name and status lie on its lower edge.
		CGFloat bottom = [TGProfilePhotoPager heightForWidth:width];
		places.statusY = bottom - TGMetricPad - TGMetricLineHeader;
		places.nameY = places.statusY - places.nameHeight;
		places.actionsY = bottom + TGMetricPadMedium;
	} else {
		places.nameY = kHeaderAvatarTop + TGMetricProfileHeaderAvatar + kHeaderNameTop;
		places.statusY = places.nameY + places.nameHeight;
		places.actionsY = places.statusY + TGMetricLineHeader + TGMetricPadMedium;
	}
	return places;
}

/// The symbol's shape in one colour. Symbols arrive white or black depending on
/// the pack, so only their alpha is kept.
static UIImage *TGSolidTintImage(UIImage *image, UIColor *tint) {
	UIGraphicsBeginImageContextWithOptions(image.size, NO, image.scale);
	CGRect bounds = CGRectMake(0, 0, image.size.width, image.size.height);
	[image drawInRect:bounds];
	[tint setFill];
	UIRectFillUsingBlendMode(bounds, kCGBlendModeSourceIn);
	UIImage *tinted = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return tinted ?: image;
}

/// The whole header's backdrop in one bitmap: a straight top to bottom fill,
/// as an iOS 6 bar has, under the official symbol rings. Official lights a gift
/// cover from a spot behind the picture; here it is the same bar gradient.
static UIImage *TGHeaderCoverImage(CGSize size, CGPoint avatarCenter, CGFloat avatarSide,
		UIColor *top, UIColor *bottom, UIColor *symbolColour, UIImage *pattern) {
	if (size.width <= 0 || size.height <= 0)
		return nil;
	BOOL filled = top && bottom;
	UIGraphicsBeginImageContextWithOptions(size, filled, 0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	if (filled) {
		CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
		NSArray *colours = @[(id)top.CGColor, (id)bottom.CGColor];
		CGGradientRef gradient = CGGradientCreateWithColors(space,
				(__bridge CFArrayRef)colours, NULL);
		CGContextDrawLinearGradient(ctx, gradient, CGPointZero,
				CGPointMake(0, size.height), 0);
		CGGradientRelease(gradient);
		CGColorSpaceRelease(space);
	}
	if (pattern) {
		UIColor *ink = symbolColour ?: (filled ? [UIColor blackColor]
				: [[TGTheme shared] secondaryTextColour]);
		UIImage *tinted = TGSolidTintImage(pattern, ink);
		CGBlendMode blend = filled && !symbolColour ? kCGBlendModeOverlay : kCGBlendModeNormal;
		CGFloat step = (CGFloat)(2.0 * M_PI) / kHeaderPatternPerRow;
		for (NSInteger row = 0; row < kHeaderPatternRows; row++) {
			CGFloat distance = TGHalf(avatarSide) + kHeaderPatternGap + row * kHeaderPatternRowStep;
			for (NSInteger i = 0; i < kHeaderPatternPerRow; i++) {
				CGFloat angle = (CGFloat)-M_PI_2 + i * step + (row % 2 ? TGHalf(step) : 0);
				CGFloat dx = cosf(angle) * distance, dy = sinf(angle) * distance;
				CGFloat fade = 1.0f - hypotf(dx / kHeaderPatternReachX, dy / kHeaderPatternReachY);
				if (fade <= 0)
					continue;
				// Official draws the size from a fixed seed; any fixed spread does.
				CGFloat spread = ((row * 5 + i * 3) % 7) / 6.0f;
				CGFloat side = floorf(kHeaderPatternSide *
						(kHeaderPatternMinScale + (1.0f - kHeaderPatternMinScale) * spread));
				[tinted drawInRect:CGRectMake(avatarCenter.x + dx - TGHalf(side),
						avatarCenter.y + dy - TGHalf(side), side, side)
						 blendMode:blend alpha:kHeaderPatternAlpha * fade];
			}
		}
	}
	UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return out;
}

/// A forum without a photo. The letters come in a circle, so one that just
/// covers the rounded square is cut down to it.
static UIImage *TGHeaderForumInitials(NSString *initials, CGFloat side, int64_t colourId) {
	CGFloat drawn = ceilf(side * kHeaderForumCircle);
	CGRect square = CGRectMake(0, 0, side, side);
	UIGraphicsBeginImageContextWithOptions(square.size, NO, 0);
	[[UIBezierPath bezierPathWithRoundedRect:square
			cornerRadius:[TGProfileHeaderView avatarRadiusForSide:side forum:YES]] addClip];
	[[TGIcons avatarWithInitials:initials size:drawn colourId:colourId]
			drawInRect:CGRectInset(square, TGHalf(side - drawn), TGHalf(side - drawn))];
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

/// One arc a story, clockwise from the top, as AvatarStoryIndicatorComponent.
static UIImage *TGHeaderStoryRingImage(CGFloat side, NSArray *stories, UIColor *unseen, UIColor *seen, BOOL forum) {
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), NO, 0);
	if (forum){
		// ponytail: one unbroken frame; arcs along a rounded square if groups with topics post many stories
		UIBezierPath *frame = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(
				CGRectMake(0, 0, side, side), TGMetricBorderThick, TGMetricBorderThick)
				cornerRadius:[TGProfileHeaderView avatarRadiusForSide:side forum:YES]];
		frame.lineWidth = TGMetricBorderThick;
		[([stories containsObject:@YES] ? unseen : seen) setStroke];
		[frame stroke];
		stories = nil;
	}
	CGFloat radius = TGHalf(side) - TGMetricBorderThick;
	CGFloat step = (CGFloat)(2.0 * M_PI) / MAX(stories.count, (NSUInteger)1);
	// Past a point the gaps would eat the arcs, so they shrink with them.
	CGFloat gap = stories.count > 1 ? MIN(TGDoubled(TGMetricBorderThick) / radius, step / 3.0f) : 0;
	for (NSUInteger i = 0; i < stories.count; i++){
		CGFloat start = (CGFloat)-M_PI_2 + i * step + TGHalf(gap);
		UIBezierPath *arc = [UIBezierPath bezierPathWithArcCenter:CGPointMake(TGHalf(side), TGHalf(side))
				radius:radius startAngle:start endAngle:start + step - gap clockwise:YES];
		arc.lineWidth = TGMetricBorderThick;
		[([stories[i] boolValue] ? unseen : seen) setStroke];
		[arc stroke];
	}
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

/// A 1 pt image of one colour, stretched by UIButton as its pressed background.
static UIImage *TGHeaderSolidImage(UIColor *colour) {
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(1, 1), YES, 0);
	[colour setFill];
	UIRectFill(CGRectMake(0, 0, 1, 1));
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

@interface TGProfileHeaderView ()
@property (nonatomic, strong) UIImageView *avatarView;
@property (nonatomic, strong) UIButton *levelButton;
@property (nonatomic, strong) UIButton *hiddenButton;
@property (nonatomic, strong) UIColor *coverInk;
@property (nonatomic, assign) CGFloat nameBottom;
@property (nonatomic, strong) AVPlayer *avatarPlayer;
@property (nonatomic, strong) AVPlayerLayer *avatarPlayerLayer;
@property (nonatomic, strong) UIImageView *avatarRing;
@property (nonatomic, strong) UIImageView *avatarFill;
@property (nonatomic, strong) TGLottieView *avatarSticker;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) NSArray *actions;
@property (nonatomic, strong) NSDictionary *music;
@property (nonatomic, assign) BOOL covered;
/// The opened photo is behind the name and status.
@property (nonatomic, assign) BOOL overPhoto;
@property (nonatomic, strong) UIImage *coverImage;
@end

@implementation TGProfileHeaderView

+ (CGFloat)avatarRadiusForSide:(CGFloat)side forum:(BOOL)forum {
	return forum ? floorf(side * 0.25f) : TGHalf(side);
}

+ (CGFloat)heightForWidth:(CGFloat)width model:(NSDictionary *)model {
	NSArray *actions = model[TGProfileHeaderActions];
	CGFloat height = TGHeaderPlacesFor(width, model).actionsY +
			(actions.count ? TGMetricProfileButton : 0) + TGMetricPadMedium;
	NSDictionary *music = model[TGProfileHeaderMusic];
	if ([music isKindOfClass:NSDictionary.class])
		height += kHeaderMusicHeight + TGMetricPad;
	return height;
}

- (instancetype)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (!self)
		return nil;
	self.backgroundColor = [[TGTheme shared] groupedBackgroundColour];
	return self;
}

- (void)configureWithModel:(NSDictionary *)model {
	for (UIView *view in [self.subviews copy])
		[view removeFromSuperview];

	CGFloat width = self.bounds.size.width;
	CGFloat side = TGMetricProfileHeaderAvatar;
	TGTheme *theme = [TGTheme shared];
	TGHeaderPlaces places = TGHeaderPlacesFor(width, model);
	UIView *pager = model[TGProfileHeaderPhotoPager];
	self.actions = model[TGProfileHeaderActions];
	self.music = [model[TGProfileHeaderMusic] isKindOfClass:NSDictionary.class]
			? model[TGProfileHeaderMusic] : nil;

	UIColor *coverTop = model[TGProfileHeaderCoverTopColour];
	UIColor *coverBottom = model[TGProfileHeaderCoverBottomColour];
	UIImage *coverEmoji = model[TGProfileHeaderCoverEmoji];
	self.covered = coverTop && coverBottom;
	self.coverInk = coverBottom;
	self.nameBottom = places.nameY + places.nameHeight;
	self.coverImage = nil;
	if (self.covered || coverEmoji) {
		self.coverImage = TGHeaderCoverImage(self.bounds.size,
				CGPointMake(TGHalf(width), kHeaderAvatarTop + TGHalf(side)), side,
				coverTop, coverBottom, model[TGProfileHeaderCoverSymbolColour], coverEmoji);
		UIImageView *coverView = [[UIImageView alloc] initWithFrame:self.bounds];
		coverView.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		coverView.image = self.coverImage;
		[self addSubview:coverView];
	}
	if (self.covered) {
		// Pulling the table down shows more of the cover, not the page.
		UIView *above = [[UIView alloc] initWithFrame:
				CGRectMake(0, -TGMetricScreenWidth, width, TGMetricScreenWidth)];
		above.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		above.backgroundColor = coverTop;
		[self addSubview:above];
		UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0,
				self.bounds.size.height - TGMetricHairline, width, TGMetricHairline)];
		line.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		line.backgroundColor = [theme separatorColour];
		[self addSubview:line];
	}
	self.overPhoto = pager != nil;
	UIColor *nameColour = self.covered || pager ? [theme onMediaColour] : [theme primaryTextColour];

	NSArray *gifts = [model[TGProfileHeaderGifts] isKindOfClass:NSArray.class]
			? model[TGProfileHeaderGifts] : nil;
	if (gifts.count && !pager){
		CGFloat cx = TGHalf(width);
		CGFloat cy = kHeaderAvatarTop + TGHalf(side);
		const CGFloat gdx[] = {-TGHalf(side) - TGMetricPadLarge, TGHalf(side) + TGMetricPadLarge,
				-TGHalf(side) - TGMetricPadLarge - TGMetricPadMedium, TGHalf(side) + TGMetricPadLarge + TGMetricPadMedium,
				-TGHalf(side) - TGMetricPadMedium, TGHalf(side) + TGMetricPadMedium};
		const CGFloat gdy[] = {-TGMetricPadLarge, -TGMetricPadLarge,
				TGMetricPadSmall, TGMetricPadSmall,
				TGMetricPadLarge, TGMetricPadLarge};
		NSUInteger limit = MIN(gifts.count, (NSUInteger)6);
		for (NSUInteger i = 0; i < limit; i++){
			UIImage *giftImg = gifts[i];
			if (![giftImg isKindOfClass:UIImage.class])
				continue;
			UIButton *gv = [UIButton buttonWithType:UIButtonTypeCustom];
			gv.frame = CGRectMake(cx + gdx[i] - TGHalf(kHeaderGiftSide),
							cy + gdy[i] - TGHalf(kHeaderGiftSide),
							kHeaderGiftSide, kHeaderGiftSide);
			[gv setImage:giftImg forState:UIControlStateNormal];
			gv.imageView.contentMode = UIViewContentModeScaleAspectFit;
			gv.accessibilityLabel = TGLocalized(@"Gift");
			gv.tag = (NSInteger)i;
			[gv addTarget:self action:@selector(giftTapped:)
		 forControlEvents:UIControlEventTouchUpInside];
			[self addSubview:gv];
		}
	}

	_avatarView = [[UIImageView alloc] initWithFrame:
			CGRectMake(TGCenteredOrigin(width, side), kHeaderAvatarTop,
					side, side)];
	_avatarView.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin |
			UIViewAutoresizingFlexibleRightMargin;
	_avatarView.contentMode = UIViewContentModeScaleAspectFill;
	_avatarView.opaque = NO;
	_avatarView.backgroundColor = [UIColor clearColor];
	_avatarView.userInteractionEnabled = YES;
	UIImage *avatar = model[TGProfileHeaderAvatar];
	BOOL forum = [model[TGProfileHeaderForum] boolValue];
	if (![avatar isKindOfClass:UIImage.class]){
		NSString *initials = model[TGProfileHeaderInitials];
		initials = [initials isKindOfClass:NSString.class] ? initials : @"";
		int64_t colourId = [model[TGProfileHeaderColourId] longLongValue];
		avatar = forum ? TGHeaderForumInitials(initials, side, colourId)
				: [TGIcons avatarWithInitials:initials size:side colourId:colourId];
	}
	_avatarView.image = avatar;
	UIButton *avatarButton = [UIButton buttonWithType:UIButtonTypeCustom];
	avatarButton.frame = _avatarView.bounds;
	avatarButton.accessibilityLabel = TGLocalized(@"Photo");
	[avatarButton addTarget:self action:@selector(avatarTapped)
		   forControlEvents:UIControlEventTouchUpInside];
	[_avatarView addSubview:avatarButton];
	[avatarButton addGestureRecognizer:[[UILongPressGestureRecognizer alloc]
			initWithTarget:self action:@selector(avatarHeld:)]];
	NSArray *storyRing = model[TGProfileHeaderStoryRing];
	if (storyRing.count && !pager){
		UIColor *seen = self.covered
				? [nameColour colorWithAlphaComponent:TGAlphaSecondary]
				: [theme secondaryTextColour];
		UIColor *unseen = self.covered ? nameColour : [theme accentColour];
		UIImageView *ring = [[UIImageView alloc] initWithFrame:
				CGRectInset(_avatarView.frame, -kHeaderStoryRingOut, -kHeaderStoryRingOut)];
		ring.autoresizingMask = _avatarView.autoresizingMask;
		ring.image = TGHeaderStoryRingImage(ring.bounds.size.width, storyRing, unseen, seen, forum);
		[self addSubview:ring];
	}
	if (pager){
		pager.frame = CGRectMake(0, 0, width, [TGProfilePhotoPager heightForWidth:width]);
		pager.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self addSubview:pager];
	} else {
		[self addSubview:_avatarView];
	}

	// The breaks are made here, so the marks can follow the last line.
	NSArray *lines = TGHeaderNameLines(width, model);
	NSString *name = [lines componentsJoinedByString:@"\n"];
	_nameLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(kHeaderTextInset, places.nameY,
					width - TGDoubled(kHeaderTextInset), places.nameHeight)];
	_nameLabel.numberOfLines = 0;
	_nameLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	_nameLabel.font = TGFontProfileName();
	_nameLabel.textAlignment = NSTextAlignmentCenter;
	_nameLabel.backgroundColor = [UIColor clearColor];
	_nameLabel.textColor = nameColour;
	[self etchOnCover:_nameLabel];
	if (NSFoundationVersionNumber <= NSFoundationVersionNumber_iOS_6_1) {
		_nameLabel.text = name;
	} else {
		_nameLabel.attributedText = TGNameWithStatus(name,
				[model[TGProfileHeaderEmojiStatusId] longLongValue], TGFontProfileName(),
				nameColour);
	}
	[self addSubview:_nameLabel];

	CGFloat measuredNameW = [lines.lastObject sizeWithFont:TGFontProfileName()].width;
	NSUInteger lastStart = name.length - [lines.lastObject length];
	if (_nameLabel.attributedText.length > lastStart &&
			[_nameLabel.attributedText respondsToSelector:
					@selector(boundingRectWithSize:options:context:)]){
		NSAttributedString *last = [_nameLabel.attributedText attributedSubstringFromRange:
				NSMakeRange(lastStart, _nameLabel.attributedText.length - lastStart)];
		CGRect r = [last boundingRectWithSize:
				CGSizeMake(CGFLOAT_MAX, TGMetricLineHero)
				options:NSStringDrawingUsesLineFragmentOrigin |
						NSStringDrawingUsesFontLeading
				context:nil];
		measuredNameW = ceilf(r.size.width);
	}
	CGFloat markX = TGHalf(width) + TGHalf(MIN(measuredNameW,
			_nameLabel.bounds.size.width)) + TGMetricPadSmall;
	CGFloat markY = places.nameY + places.nameHeight - TGMetricLineHero +
			TGCenteredOrigin(TGMetricLineHero, kHeaderNameBadge);
	// A third-party verifier's mark sits before the name, mirroring the
	// Telegram mark after it (PeerInfoHeaderNode verifiedIcon).
	UIImage *verifier = [model[TGProfileHeaderBotVerification] isKindOfClass:UIImage.class]
			? model[TGProfileHeaderBotVerification] : nil;
	if (verifier){
		CGFloat leftX = TGHalf(width) - TGHalf(MIN(measuredNameW,
				_nameLabel.bounds.size.width)) - TGMetricPadSmall - kHeaderNameBadge;
		UIImageView *mark = [[UIImageView alloc] initWithFrame:
				CGRectMake(leftX, markY, kHeaderNameBadge, kHeaderNameBadge)];
		mark.image = verifier;
		mark.contentMode = UIViewContentModeScaleAspectFit;
		[self addSubview:mark];
	}
	UIImage *statusImage = [model[TGProfileHeaderEmojiStatusImage] isKindOfClass:UIImage.class]
			? model[TGProfileHeaderEmojiStatusImage] : nil;
	if (statusImage && NSFoundationVersionNumber <= NSFoundationVersionNumber_iOS_6_1){
		UIImageView *statusView = [[UIImageView alloc] initWithFrame:
				CGRectMake(markX, markY, kHeaderNameBadge, kHeaderNameBadge)];
		statusView.image = statusImage;
		statusView.contentMode = UIViewContentModeScaleAspectFit;
		[self addSubview:statusView];
		markX += kHeaderNameBadge + TGMetricPadSmall;
	}
	BOOL premiumStar = !statusImage && ![model[TGProfileHeaderVerified] boolValue] &&
			[model[TGProfileHeaderPremium] boolValue];
	if (self.emojiStatusTap){
		// iOS 7 draws the status inside the name's own text, so the target is
		// the end of the line on both: the mark and a finger's width around.
		UIButton *statusButton = [UIButton buttonWithType:UIButtonTypeCustom];
		statusButton.frame = CGRectMake(markX - (premiumStar ? TGMetricPadMedium : TGMetricRow),
				markY + TGHalf(kHeaderNameBadge) - TGHalf(TGMetricRow), TGMetricRow, TGMetricRow);
		statusButton.accessibilityLabel = TGLocalized(@"Gift");
		[statusButton addTarget:self action:@selector(emojiStatusTapped)
			   forControlEvents:UIControlEventTouchUpInside];
		[self addSubview:statusButton];
	}
	if ([model[TGProfileHeaderVerified] boolValue]){
		UIImageView *badge = [[UIImageView alloc] initWithFrame:
				CGRectMake(markX, markY, kHeaderNameBadge, kHeaderNameBadge)];
		badge.image = [TGIcons verifiedBadge];
		badge.contentMode = UIViewContentModeScaleAspectFit;
		[self addSubview:badge];
	} else if ([model[TGProfileHeaderTag] length]){
		UILabel *tag = [[UILabel alloc] initWithFrame:
				CGRectMake(markX, markY, TGHeaderTagWidth(model), kHeaderNameBadge)];
		UIColor *ink = self.covered || pager ? nameColour : [theme destructiveColour];
		tag.text = model[TGProfileHeaderTag];
		tag.font = TGFontMicroStrong();
		tag.textAlignment = NSTextAlignmentCenter;
		tag.textColor = ink;
		tag.backgroundColor = [UIColor clearColor];
		tag.layer.borderColor = ink.CGColor;
		tag.layer.borderWidth = TGMetricBorderWidth;
		tag.layer.cornerRadius = TGMetricCornerSmall;
		[self addSubview:tag];
	} else if (premiumStar){
		UIImageView *badge = [[UIImageView alloc] initWithFrame:
				CGRectMake(markX, markY, kHeaderNameBadge, kHeaderNameBadge)];
		badge.image = [TGIcons glyphNamed:@"star"
				colour:(self.covered || pager ? nameColour : [theme accentColour]) side:kHeaderNameBadge];
		badge.contentMode = UIViewContentModeScaleAspectFit;
		[self addSubview:badge];
	}

	_statusLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(kHeaderTextInset, places.statusY,
					width - TGDoubled(kHeaderTextInset), TGMetricLineHeader)];
	_statusLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	_statusLabel.font = TGFontProfileStatus();
	_statusLabel.textAlignment = NSTextAlignmentCenter;
	_statusLabel.backgroundColor = [UIColor clearColor];
	[self etchOnCover:_statusLabel];
	[self addSubview:_statusLabel];
	self.statusColour = model[TGProfileHeaderStatusColour] ?:
			[theme secondaryTextColour];
	// Official puts the rating level in a small badge after the status
	// (PeerInfoRatingComponent); a negative level has no number to show.
	NSNumber *level = model[TGProfileHeaderLevel];
	if ([level isKindOfClass:NSNumber.class]){
		BOOL negative = level.integerValue < 0;
		_levelButton = [self statusPlateWithTitle:(negative ? @"!" : level.stringValue)
				fill:(negative ? [theme destructiveColour] : nil) action:@selector(levelTapped)];
	} else {
		_levelButton = nil;
	}
	// PeerInfoSubtitleBadgeView: their last seen is hidden because ours is.
	_hiddenButton = self.hiddenStatusTap ? [self statusPlateWithTitle:TGLocalized(@"when?")
			fill:nil action:@selector(hiddenStatusTapped)] : nil;
	self.statusText = model[TGProfileHeaderStatus];

	[self buildActionsAtY:places.actionsY];

	if (self.music){
		CGFloat musicY = places.actionsY +
				(self.actions.count ? TGMetricProfileButton : 0) + TGMetricPad;
		[self buildMusicStripAtY:musicY width:width];
	}
}

/// A small round plate that follows the status text. Official turns it white on
/// a cover, with the cover's ink.
- (UIButton *)statusPlateWithTitle:(NSString *)title fill:(UIColor *)fill action:(SEL)action {
	TGTheme *theme = [TGTheme shared];
	UIButton *plate = [UIButton buttonWithType:UIButtonTypeCustom];
	plate.titleLabel.font = TGFontMetaStrong();
	[plate setTitle:title forState:UIControlStateNormal];
	[plate setTitleColor:(self.covered && !fill ? self.coverInk : [theme onAccentColour])
				forState:UIControlStateNormal];
	plate.backgroundColor = fill ?: (self.covered ? [theme onMediaColour] : [theme accentColour]);
	plate.layer.cornerRadius = TGCornerCapsule(TGMetricLineCaption);
	[plate addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
	[self addSubview:plate];
	return plate;
}

- (void)buildActionsAtY:(CGFloat)y {
	if (!self.actions.count)
		return;
	CGFloat width = self.bounds.size.width;
	CGFloat tileW = (width - TGDoubled(kHeaderTileMargin) -
			kHeaderTileGap * (self.actions.count - 1)) /
			(CGFloat)MAX(self.actions.count, 1);
	CGFloat totalW = self.actions.count * tileW +
			(self.actions.count - 1) * kHeaderTileGap;
	CGFloat startX = TGCenteredOrigin(width, totalW);
	TGTheme *theme = [TGTheme shared];

	for (NSUInteger i = 0; i < self.actions.count; i++){
		NSDictionary *action = self.actions[i];
		UIButton *tile = [UIButton buttonWithType:UIButtonTypeCustom];
		tile.frame = CGRectMake(startX + i * (tileW + kHeaderTileGap), y,
				tileW, TGMetricProfileButton);
		if ([TGTheme drawsSkeuomorphicChrome]){
			[tile setBackgroundImage:[TGTheme buttonImageForStyle:
					TGButtonStyleSecondary highlighted:NO
					height:TGMetricProfileButton]
					forState:UIControlStateNormal];
			[tile setBackgroundImage:[TGTheme buttonImageForStyle:
					TGButtonStyleSecondary highlighted:YES
					height:TGMetricProfileButton]
					forState:UIControlStateHighlighted];
			tile.backgroundColor = [UIColor clearColor];
		} else {
			tile.backgroundColor = [theme cardBackgroundColour];
			[tile setBackgroundImage:TGHeaderSolidImage(
					[theme groupedBackgroundColour])
					forState:UIControlStateHighlighted];
		}
		tile.layer.cornerRadius = TGMetricCornerControl;
		tile.clipsToBounds = YES;
		tile.tag = (NSInteger)i;
		[tile addTarget:self action:@selector(actionTapped:)
				forControlEvents:UIControlEventTouchUpInside];
		[self addSubview:tile];

		UIImageView *glyph = [[UIImageView alloc] initWithFrame:
				CGRectMake(TGCenteredOrigin(tileW, TGMetricMenuGlyph),
						TGMetricPad, TGMetricMenuGlyph, TGMetricMenuGlyph)];
		glyph.image = [TGIcons menuGlyphNamed:action[TGProfileHeaderActionGlyph]];
		glyph.contentMode = UIViewContentModeScaleAspectFit;
		[TGIcons tintImageView:glyph colour:[theme accentColour]];
		[tile addSubview:glyph];

		UILabel *label = [[UILabel alloc] initWithFrame:
				CGRectMake(0, TGMetricProfileButton - TGMetricPad - TGMetricLineMicro,
						tileW, TGMetricLineMicro)];
		// Official prints the words in lower case (PeerInfoHeaderButtonNode).
		label.text = [TGLocalized(action[TGProfileHeaderActionTitle] ?: @"") lowercaseString];
		label.font = TGFontMicro();
		label.textAlignment = NSTextAlignmentCenter;
		label.textColor = [theme accentColour];
		label.backgroundColor = [UIColor clearColor];
		label.adjustsFontSizeToFitWidth = YES;   // "Live Stream" on a fifth of 320 pt
		[tile addSubview:label];
	}
}

- (void)buildMusicStripAtY:(CGFloat)y width:(CGFloat)width {
	TGTheme *theme = [TGTheme shared];
	UIView *band = [[UIView alloc] initWithFrame:
			CGRectMake(kHeaderMusicInset, y,
					width - TGDoubled(kHeaderMusicInset), kHeaderMusicHeight)];
	band.backgroundColor = [theme cardBackgroundColour];
	band.layer.cornerRadius = TGMetricCornerControl;
	[self addSubview:band];

	UIImageView *glyph = [[UIImageView alloc] initWithFrame:
			CGRectMake(TGMetricPadMedium,
					TGCenteredOrigin(kHeaderMusicHeight, kHeaderMusicGlyph),
					kHeaderMusicGlyph, kHeaderMusicGlyph)];
	glyph.image = [TGIcons glyphNamed:@"music" colour:[theme accentColour]
								side:kHeaderMusicGlyph];
	glyph.contentMode = UIViewContentModeScaleAspectFit;
	[band addSubview:glyph];

	CGFloat textX = TGMetricPadMedium + kHeaderMusicGlyph + TGMetricPad;
	CGFloat textW = band.bounds.size.width - textX - TGMetricPadMedium -
			kHeaderMusicChevron - TGMetricPad;
	UILabel *title = [[UILabel alloc] initWithFrame:
			CGRectMake(textX, kHeaderMusicTitleTop, textW,
					TGMetricLineCaption)];
	title.font = TGFontMetaStrong();
	title.textColor = [theme accentColour];
	title.backgroundColor = [UIColor clearColor];
	title.lineBreakMode = NSLineBreakByTruncatingTail;
	title.text = self.music[TGProfileHeaderMusicTitle] ?: TGLocalized(@"Audio");
	[band addSubview:title];

	UILabel *artist = [[UILabel alloc] initWithFrame:
			CGRectMake(textX, kHeaderMusicArtistTop, textW,
					TGMetricLineCaption)];
	artist.font = TGFontMeta();
	artist.textColor = [theme secondaryTextColour];
	artist.backgroundColor = [UIColor clearColor];
	artist.lineBreakMode = NSLineBreakByTruncatingTail;
	artist.text = self.music[TGProfileHeaderMusicPerformer] ?:
			TGLocalized(@"Unknown artist");
	[band addSubview:artist];

	UIImageView *chevron = [[UIImageView alloc] initWithFrame:
			CGRectMake(band.bounds.size.width - TGMetricPadMedium -
					kHeaderMusicChevron,
					TGCenteredOrigin(kHeaderMusicHeight, kHeaderMusicChevron),
					kHeaderMusicChevron, kHeaderMusicChevron)];
	chevron.image = [TGIcons glyphNamed:@"chevronRight"
			colour:[theme secondaryTextColour] side:kHeaderMusicChevron];
	chevron.contentMode = UIViewContentModeScaleAspectFit;
	[band addSubview:chevron];

	UIButton *tap = [UIButton buttonWithType:UIButtonTypeCustom];
	tap.frame = band.bounds;
	[tap addTarget:self action:@selector(musicTapped)
			forControlEvents:UIControlEventTouchUpInside];
	[band addSubview:tap];
}

- (void)setStatusText:(NSString *)statusText {
	_statusText = [statusText copy];
	self.statusLabel.text = _statusText;
	[self placeStatusPlates];
}

/// The plates follow the centred status text, so they move with every
/// presence change.
- (void)placeStatusPlates {
	CGRect label = self.statusLabel.frame;
	CGFloat textW = self.statusText.length
			? MIN([self.statusText sizeWithFont:self.statusLabel.font].width, label.size.width)
			: TGMetricZero;
	CGFloat x = CGRectGetMidX(label) + TGHalf(textW) + TGMetricPadSmall;
	CGFloat y = label.origin.y + TGCenteredOrigin(label.size.height, TGMetricLineCaption);
	for (NSUInteger i = 0; i < 2; i++){
		UIButton *plate = i ? self.levelButton : self.hiddenButton;
		if (!plate)
			continue;
		CGFloat plateW = MAX(TGMetricLineCaption, ceilf([[plate titleForState:UIControlStateNormal]
				sizeWithFont:plate.titleLabel.font].width) + TGMetricPad);
		if (textW <= TGMetricZero && plate == self.levelButton && !self.hiddenButton)
			x = CGRectGetMidX(label) - TGHalf(plateW);
		plate.frame = CGRectMake(x, y, plateW, TGMetricLineCaption);
		x += plateW + TGMetricPadSmall;
	}
}

- (void)hiddenStatusTapped {
	if (self.hiddenStatusTap)
		self.hiddenStatusTap();
}

- (void)giftTapped:(UIButton *)gift {
	if (self.giftTap)
		self.giftTap(gift.tag);
}

- (void)levelTapped {
	if (self.levelTap)
		self.levelTap();
}

- (void)setStatusColour:(UIColor *)statusColour {
	_statusColour = statusColour;
	// The accent "online" and the grey both drown in a coloured cover.
	self.statusLabel.textColor = self.covered || self.overPhoto
			? [[[TGTheme shared] onMediaColour] colorWithAlphaComponent:TGAlphaSecondary]
			: (statusColour ?: [[TGTheme shared] secondaryTextColour]);
}

/// White text on a cover carries the bar's engraved shadow on iOS 6.
- (void)etchOnCover:(UILabel *)label {
	if (!self.covered)
		return;
	label.shadowColor = [[TGTheme shared] navBarTextShadowColour];
	label.shadowOffset = CGSizeMake(0, -TGMetricBorderWidth);
}

- (void)setAvatarImage:(UIImage *)avatarImage {
	_avatarImage = avatarImage;
	if ([avatarImage isKindOfClass:UIImage.class])
		self.avatarView.image = avatarImage;
}

- (void)avatarTapped {
	if (self.avatarTap)
		self.avatarTap();
}

- (void)avatarHeld:(UILongPressGestureRecognizer *)hold {
	if (hold.state == UIGestureRecognizerStateBegan && self.avatarHold)
		self.avatarHold();
}

- (void)emojiStatusTapped {
	if (self.emojiStatusTap)
		self.emojiStatusTap();
}

- (void)actionTapped:(UIButton *)tile {
	if (tile.tag < 0 || tile.tag >= (NSInteger)self.actions.count)
		return;
	NSDictionary *action = self.actions[(NSUInteger)tile.tag];
	NSString *key = action[TGProfileHeaderActionKey];
	if (!key.length)
		key = [action[TGProfileHeaderActionTitle] lowercaseString];
	_lastTappedTile = tile;
	if (key.length && self.actionTap)
		self.actionTap(key);
}

- (void)musicTapped {
	if (self.musicTap)
		self.musicTap();
}

#pragma mark - video avatar

/// The page, and the cover over it, everywhere but a circle: laid over the square video it
/// rounds the clip without a mask, which a scrolling header cannot afford.
static UIImage *TGAvatarRingImage(CGFloat side, UIColor *page,
		UIImage *cover, CGPoint origin) {
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), NO, 0);
	CGContextRef context = UIGraphicsGetCurrentContext();
	CGContextAddRect(context, CGRectMake(0, 0, side, side));
	CGContextAddEllipseInRect(context, CGRectMake(0, 0, side, side));
	CGContextSetFillColorWithColor(context, page.CGColor);
	CGContextEOClip(context);
	CGContextFillRect(context, CGRectMake(0, 0, side, side));
	[cover drawAtPoint:CGPointMake(-origin.x, -origin.y)];
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

- (void)playAvatarVideoAtPath:(NSString *)path from:(double)seconds {
	if (!path.length)
		return;
	[self stopAvatarVideo];
	NSURL *url = [NSURL fileURLWithPath:path];
	AVPlayerItem *item = [AVPlayerItem playerItemWithURL:url];
	AVPlayer *player = [AVPlayer playerWithPlayerItem:item];
	player.muted = YES;
	player.actionAtItemEnd = AVPlayerActionAtItemEndNone;
	AVPlayerLayer *layer = [AVPlayerLayer playerLayerWithPlayer:player];
	layer.videoGravity = AVLayerVideoGravityResizeAspectFill;
	layer.frame = self.avatarView.bounds;
	[self.avatarView.layer addSublayer:layer];

	UIImageView *ring = [[UIImageView alloc] initWithFrame:self.avatarView.bounds];
	ring.image = TGAvatarRingImage(self.avatarView.bounds.size.width,
			self.backgroundColor ?: [[TGTheme shared] groupedBackgroundColour],
			self.coverImage, self.avatarView.frame.origin);
	[self.avatarView addSubview:ring];

	self.avatarPlayer = player;
	self.avatarPlayerLayer = layer;
	self.avatarRing = ring;
	[[NSNotificationCenter defaultCenter] addObserver:self
			selector:@selector(avatarVideoEnded:)
				name:AVPlayerItemDidPlayToEndTimeNotification object:item];
	if (seconds > 0)
		[player seekToTime:CMTimeMakeWithSeconds(seconds, 600)];
	[player play];
}

- (void)avatarVideoEnded:(NSNotification *)note {
	[self.avatarPlayer seekToTime:kCMTimeZero];
	[self.avatarPlayer play];
}

- (void)stopAvatarVideo {
	if (!self.avatarPlayer)
		return;
	[[NSNotificationCenter defaultCenter] removeObserver:self
			name:AVPlayerItemDidPlayToEndTimeNotification object:self.avatarPlayer.currentItem];
	[self.avatarPlayer pause];
	[self.avatarPlayerLayer removeFromSuperlayer];
	[self.avatarRing removeFromSuperview];
	self.avatarPlayer = nil;
	self.avatarPlayerLayer = nil;
	self.avatarRing = nil;
}

- (void)playAvatarSticker:(NSString *)path colours:(NSArray *)colours {
	if (!path.length)
		return;
	[self.avatarSticker removeFromSuperview];
	[self.avatarFill removeFromSuperview];
	CGRect bounds = self.avatarView.bounds;
	TGLottieView *sticker = [[TGLottieView alloc] initWithFrame:CGRectInset(bounds,
			bounds.size.width * TGMetricAvatarStickerInset, bounds.size.height * TGMetricAvatarStickerInset)];
	sticker.userInteractionEnabled = NO;
	if (![sticker loadStickerFile:path])
		return;
	if (colours.count) {
		UIImageView *fill = [[UIImageView alloc] initWithFrame:bounds];
		fill.image = TGAvatarFillImage(bounds.size.width, colours);
		[self.avatarView addSubview:fill];
		self.avatarFill = fill;
	}
	[self.avatarView addSubview:sticker];
	self.avatarSticker = sticker;
	[sticker play];
}

- (void)dealloc {
	[self stopAvatarVideo];
}

@end

// vim:ft=objc
