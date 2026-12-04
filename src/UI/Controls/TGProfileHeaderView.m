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

NSString *const TGProfileHeaderName = @"name";
NSString *const TGProfileHeaderAvatar = @"avatar";
NSString *const TGProfileHeaderInitials = @"initials";
NSString *const TGProfileHeaderColourId = @"colourId";
NSString *const TGProfileHeaderEmojiStatusId = @"emojiStatusId";
NSString *const TGProfileHeaderEmojiStatusImage = @"emojiStatusImage";
NSString *const TGProfileHeaderVerified = @"verified";
NSString *const TGProfileHeaderPremium = @"premium";
NSString *const TGProfileHeaderBotVerification = @"botVerification";
NSString *const TGProfileHeaderCoverColour = @"coverColour";
NSString *const TGProfileHeaderCoverEdgeColour = @"coverEdgeColour";
NSString *const TGProfileHeaderCoverSymbolColour = @"coverSymbolColour";
NSString *const TGProfileHeaderCoverEmoji = @"coverEmoji";
NSString *const TGProfileHeaderGifts = @"gifts";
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

// The header stacks a picture, a name and a status line, then the action
// plates. These named steps are the header's own; the values are the style
// scale the rest of the app uses.
static const CGFloat kHeaderAvatarTop = TGMetricPadLarge;
static const CGFloat kHeaderNameTop = TGMetricPad;
static const CGFloat kHeaderStatusTop = TGMetricPad + TGMetricLineTitle;
static const CGFloat kHeaderActionsTop = TGMetricPad + TGMetricLineTitle +
		TGMetricLineBody + TGMetricPadMedium;
static const CGFloat kHeaderTextInset = TGMetricPadMedium;
static const CGFloat kHeaderNameBadge = TGMetricLineCaption;
static const CGFloat kHeaderTileGap = 6.0f;
static const CGFloat kHeaderTileMargin = TGMetricPadMedium;
static const CGFloat kHeaderTileMaxWidth = 96.0f;
static const CGFloat kHeaderMusicInset = TGMetricPadMedium;
static const CGFloat kHeaderMusicTitleTop = TGMetricPadSmall;
static const CGFloat kHeaderMusicArtistTop = TGMetricPadSmall +
		TGMetricLineMicro;
static const CGFloat kHeaderMusicHeight = TGMetricRow;
static const CGFloat kHeaderMusicGlyph = TGMetricSearchIconSize;
static const CGFloat kHeaderMusicChevron = TGMetricGiftStar;
static const CGFloat kHeaderGiftSide = TGMetricGiftAvatar;
static const CGFloat kHeaderPatternSide = TGMetricEmojiHeader;
static const CGFloat kHeaderPatternAlpha = 0.22f;

static UIImage *TGSolidTintImage(UIImage *image, UIColor *tint) {
	if (!image.CGImage || !tint)
		return image;
	UIGraphicsBeginImageContextWithOptions(image.size, NO, image.scale);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	CGContextTranslateCTM(ctx, 0, image.size.height);
	CGContextScaleCTM(ctx, 1, -1);
	CGRect r = CGRectMake(0, 0, image.size.width, image.size.height);
	CGContextClipToMask(ctx, r, image.CGImage);
	[tint setFill];
	CGContextFillRect(ctx, r);
	UIImage *tinted = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return tinted ?: image;
}

/// Official PeerInfoCoverComponent draws a radial backdrop gradient centred on
/// the avatar and rings of the symbol emoji tinted to symbol_color fading out
/// toward the edges.
static UIImage *TGHeaderCoverImage(CGFloat width, CGFloat height,
		CGPoint avatarCenter, CGFloat avatarSide,
		UIColor *centerColour, UIColor *edgeColour,
		UIColor *symbolColour, UIImage *pattern) {
	if (width <= 0 || height <= 0)
		return nil;
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(width, height), NO, 0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	if (centerColour) {
		UIColor *outer = edgeColour ?: centerColour;
		CGFloat radius = MAX(TGHalf(width), height - avatarCenter.y);
		CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
		NSArray *colors = @[(id)centerColour.CGColor, (id)outer.CGColor,
				(id)[outer colorWithAlphaComponent:TGAlphaTransparent].CGColor];
		CGFloat locs[] = {0.0f, 0.72f, 1.0f};
		CGGradientRef grad = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colors, locs);
		CGContextDrawRadialGradient(ctx, grad, avatarCenter, 0, avatarCenter, radius,
				kCGGradientDrawsAfterEndLocation);
		CGGradientRelease(grad);
		CGColorSpaceRelease(space);
	}
	if (pattern) {
		UIImage *tinted = symbolColour ? TGSolidTintImage(pattern, symbolColour) : pattern;
		CGFloat baseDist = TGHalf(avatarSide) + kHeaderPatternSide;
		CGFloat rowStep = kHeaderPatternSide + TGMetricPadSmall;
		CGFloat maxDist = MAX(TGHalf(width), height - avatarCenter.y);
		for (NSInteger row = 0; row < 3; row++) {
			CGFloat dist = baseDist + row * rowStep;
			NSInteger count = 8 + row * 4;
			CGFloat angleStep = (CGFloat)(2.0 * M_PI) / count;
			for (NSInteger i = 0; i < count; i++) {
				CGFloat angle = i * angleStep + (row % 2 ? angleStep * 0.5f : 0.0f);
				CGFloat px = avatarCenter.x + cosf(angle) * dist;
				CGFloat py = avatarCenter.y + sinf(angle) * dist;
				if (px < TGMetricPadSmall || px > width - TGMetricPadSmall ||
						py < TGMetricPadSmall || py > height - TGMetricPadSmall)
					continue;
				CGFloat fade = MAX(0.0f, 1.0f - dist / maxDist);
				CGFloat alpha = kHeaderPatternAlpha + fade * 0.32f;
				CGFloat itemSide = kHeaderPatternSide * (0.75f + 0.25f * ((i + row) % 2));
				CGRect rect = CGRectMake(px - TGHalf(itemSide), py - TGHalf(itemSide),
						itemSide, itemSide);
				[tinted drawInRect:rect blendMode:kCGBlendModeNormal alpha:alpha];
			}
		}
	}
	UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return out;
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
@property (nonatomic, strong) AVPlayer *avatarPlayer;
@property (nonatomic, strong) AVPlayerLayer *avatarPlayerLayer;
@property (nonatomic, strong) UIImageView *avatarRing;
@property (nonatomic, strong) UIImageView *avatarFill;
@property (nonatomic, strong) TGLottieView *avatarSticker;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) NSArray *actions;
@property (nonatomic, strong) NSDictionary *music;
@end

@implementation TGProfileHeaderView

+ (CGFloat)heightForWidth:(CGFloat)width model:(NSDictionary *)model {
	(void)width;
	CGFloat side = TGMetricProfileAvatar;
	NSArray *actions = model[TGProfileHeaderActions];
	CGFloat actionsHeight = actions.count ? TGMetricActionTile : 0;
	CGFloat height = kHeaderAvatarTop + side + kHeaderActionsTop +
			actionsHeight + TGMetricPadMedium;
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
	CGFloat side = TGMetricProfileAvatar;
	TGTheme *theme = [TGTheme shared];
	self.actions = model[TGProfileHeaderActions];
	self.music = [model[TGProfileHeaderMusic] isKindOfClass:NSDictionary.class]
			? model[TGProfileHeaderMusic] : nil;

	UIColor *coverColour = [model[TGProfileHeaderCoverColour] isKindOfClass:UIColor.class]
			? model[TGProfileHeaderCoverColour] : nil;
	UIColor *edgeColour = [model[TGProfileHeaderCoverEdgeColour] isKindOfClass:UIColor.class]
			? model[TGProfileHeaderCoverEdgeColour] : nil;
	UIColor *symbolColour = [model[TGProfileHeaderCoverSymbolColour] isKindOfClass:UIColor.class]
			? model[TGProfileHeaderCoverSymbolColour] : nil;
	UIImage *coverEmoji = [model[TGProfileHeaderCoverEmoji] isKindOfClass:UIImage.class]
			? model[TGProfileHeaderCoverEmoji] : nil;
	CGFloat coverHeight = kHeaderAvatarTop + side + kHeaderActionsTop;
	if (coverColour || coverEmoji) {
		CGPoint avatarCenter = CGPointMake(TGHalf(width), kHeaderAvatarTop + TGHalf(side));
		UIImage *coverImg = TGHeaderCoverImage(width, coverHeight, avatarCenter, side,
				coverColour, edgeColour, symbolColour, coverEmoji);
		if (coverImg) {
			UIImageView *coverView = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, width, coverHeight)];
			coverView.autoresizingMask = UIViewAutoresizingFlexibleWidth;
			coverView.image = coverImg;
			[self addSubview:coverView];
		}
	}

	NSArray *gifts = [model[TGProfileHeaderGifts] isKindOfClass:NSArray.class]
			? model[TGProfileHeaderGifts] : nil;
	if (gifts.count){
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
			UIImageView *gv = [[UIImageView alloc] initWithFrame:
					CGRectMake(cx + gdx[i] - TGHalf(kHeaderGiftSide),
							cy + gdy[i] - TGHalf(kHeaderGiftSide),
							kHeaderGiftSide, kHeaderGiftSide)];
			gv.image = giftImg;
			gv.contentMode = UIViewContentModeScaleAspectFit;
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
	if (![avatar isKindOfClass:UIImage.class]){
		NSString *initials = model[TGProfileHeaderInitials];
		avatar = [TGIcons avatarWithInitials:
				[initials isKindOfClass:NSString.class] ? initials : @""
				size:side colourId:[model[TGProfileHeaderColourId] longLongValue]];
	}
	_avatarView.image = avatar;
	UITapGestureRecognizer *avatarTap = [[UITapGestureRecognizer alloc]
			initWithTarget:self action:@selector(avatarTapped)];
	[_avatarView addGestureRecognizer:avatarTap];
	[self addSubview:_avatarView];

	NSString *name = model[TGProfileHeaderName] ?: @"";
	_nameLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(kHeaderTextInset, kHeaderAvatarTop + side + kHeaderNameTop,
					width - TGDoubled(kHeaderTextInset), TGMetricLineTitle)];
	_nameLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	_nameLabel.font = TGFontTitle();
	_nameLabel.textAlignment = NSTextAlignmentCenter;
	_nameLabel.backgroundColor = [UIColor clearColor];
	_nameLabel.textColor = [theme primaryTextColour];
	if (NSFoundationVersionNumber <= NSFoundationVersionNumber_iOS_6_1) {
		_nameLabel.text = name;
	} else {
		_nameLabel.attributedText = TGNameWithStatus(name,
				[model[TGProfileHeaderEmojiStatusId] longLongValue], TGFontTitle(),
				[theme primaryTextColour]);
	}
	[self addSubview:_nameLabel];

	CGFloat measuredNameW = [name sizeWithFont:TGFontTitle()].width;
	if (_nameLabel.attributedText.length > 0 &&
			[_nameLabel.attributedText respondsToSelector:
					@selector(boundingRectWithSize:options:context:)]){
		CGRect r = [_nameLabel.attributedText boundingRectWithSize:
				CGSizeMake(CGFLOAT_MAX, TGMetricLineTitle)
				options:NSStringDrawingUsesLineFragmentOrigin |
						NSStringDrawingUsesFontLeading
				context:nil];
		measuredNameW = ceilf(r.size.width);
	}
	CGFloat markX = TGHalf(width) + TGHalf(MIN(measuredNameW,
			_nameLabel.bounds.size.width)) + TGMetricPadSmall;
	CGFloat markY = kHeaderAvatarTop + side + kHeaderNameTop +
			TGCenteredOrigin(TGMetricLineTitle, kHeaderNameBadge);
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
	if ([model[TGProfileHeaderVerified] boolValue]){
		UIImageView *badge = [[UIImageView alloc] initWithFrame:
				CGRectMake(markX, markY, kHeaderNameBadge, kHeaderNameBadge)];
		badge.image = [TGIcons verifiedBadge];
		badge.contentMode = UIViewContentModeScaleAspectFit;
		[self addSubview:badge];
	} else if (!statusImage && [model[TGProfileHeaderPremium] boolValue]){
		UIImageView *badge = [[UIImageView alloc] initWithFrame:
				CGRectMake(markX, markY, kHeaderNameBadge, kHeaderNameBadge)];
		badge.image = [TGIcons glyphNamed:@"star" colour:[theme accentColour] side:kHeaderNameBadge];
		badge.contentMode = UIViewContentModeScaleAspectFit;
		[self addSubview:badge];
	}

	_statusLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(kHeaderTextInset, kHeaderAvatarTop + side + kHeaderStatusTop,
					width - TGDoubled(kHeaderTextInset), TGMetricLineBody)];
	_statusLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	_statusLabel.font = TGFontSubhead();
	_statusLabel.textAlignment = NSTextAlignmentCenter;
	_statusLabel.backgroundColor = [UIColor clearColor];
	[self addSubview:_statusLabel];
	self.statusColour = model[TGProfileHeaderStatusColour] ?:
			[theme secondaryTextColour];
	// Official puts the rating level in a small badge after the status
	// (PeerInfoRatingComponent); a negative level has no number to show.
	NSNumber *level = model[TGProfileHeaderLevel];
	if ([level isKindOfClass:NSNumber.class]){
		_levelButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_levelButton.titleLabel.font = TGFontMetaStrong();
		[_levelButton setTitle:(level.integerValue < 0 ? @"!" : level.stringValue)
					  forState:UIControlStateNormal];
		[_levelButton setTitleColor:[theme onAccentColour] forState:UIControlStateNormal];
		_levelButton.backgroundColor = level.integerValue < 0
				? [theme destructiveColour] : [theme accentColour];
		_levelButton.layer.cornerRadius = TGHalf(TGMetricLineCaption);
		[_levelButton addTarget:self action:@selector(levelTapped)
			   forControlEvents:UIControlEventTouchUpInside];
		[self addSubview:_levelButton];
	}
	self.statusText = model[TGProfileHeaderStatus];

	[self buildActionsAtY:(kHeaderAvatarTop + side + kHeaderActionsTop)];

	if (self.music){
		CGFloat musicY = kHeaderAvatarTop + side + kHeaderActionsTop +
				(self.actions.count ? TGMetricActionTile : 0) + TGMetricPad;
		[self buildMusicStripAtY:musicY width:width];
	}
}

- (void)buildActionsAtY:(CGFloat)y {
	if (!self.actions.count)
		return;
	CGFloat width = self.bounds.size.width;
	CGFloat tileW = (width - TGDoubled(kHeaderTileMargin) -
			kHeaderTileGap * (self.actions.count - 1)) /
			(CGFloat)MAX(self.actions.count, 1);
	if (tileW > kHeaderTileMaxWidth)
		tileW = kHeaderTileMaxWidth;
	CGFloat totalW = self.actions.count * tileW +
			(self.actions.count - 1) * kHeaderTileGap;
	CGFloat startX = TGCenteredOrigin(width, totalW);
	TGTheme *theme = [TGTheme shared];

	for (NSUInteger i = 0; i < self.actions.count; i++){
		NSDictionary *action = self.actions[i];
		UIButton *tile = [UIButton buttonWithType:UIButtonTypeCustom];
		tile.frame = CGRectMake(startX + i * (tileW + kHeaderTileGap), y,
				tileW, TGMetricActionTile);
		if ([TGTheme drawsSkeuomorphicChrome]){
			[tile setBackgroundImage:[TGTheme buttonImageForStyle:
					TGButtonStyleSecondary highlighted:NO
					height:TGMetricActionTile]
					forState:UIControlStateNormal];
			[tile setBackgroundImage:[TGTheme buttonImageForStyle:
					TGButtonStyleSecondary highlighted:YES
					height:TGMetricActionTile]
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
				CGRectMake(0, TGMetricActionTile - TGMetricQuoteForwardLine,
						tileW, TGMetricLineMicro)];
		label.text = TGLocalized(action[TGProfileHeaderActionTitle] ?: @"");
		label.font = TGFontMicro();
		label.textAlignment = NSTextAlignmentCenter;
		label.textColor = [theme accentColour];
		label.backgroundColor = [UIColor clearColor];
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
	chevron.image = [TGIcons glyphNamed:@"forward"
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
	[self placeLevelBadge];
}

/// The badge follows the centred status text, so it moves with every
/// presence change.
- (void)placeLevelBadge {
	if (!self.levelButton)
		return;
	CGRect label = self.statusLabel.frame;
	CGFloat textW = self.statusText.length
			? [self.statusText sizeWithFont:self.statusLabel.font].width : TGMetricZero;
	textW = MIN(textW, label.size.width);
	NSString *title = [self.levelButton titleForState:UIControlStateNormal];
	CGFloat badgeW = MAX(TGMetricLineCaption,
			[title sizeWithFont:self.levelButton.titleLabel.font].width + TGMetricPad);
	CGFloat x = textW > TGMetricZero
			? CGRectGetMidX(label) + TGHalf(textW) + TGMetricPadSmall
			: CGRectGetMidX(label) - TGHalf(badgeW);
	self.levelButton.frame = CGRectMake(x,
			label.origin.y + TGCenteredOrigin(label.size.height, TGMetricLineCaption),
			badgeW, TGMetricLineCaption);
}

- (void)levelTapped {
	if (self.levelTap)
		self.levelTap();
}

- (void)setStatusColour:(UIColor *)statusColour {
	_statusColour = statusColour;
	self.statusLabel.textColor = statusColour ?:
			[[TGTheme shared] secondaryTextColour];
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

/// The page colour everywhere but a circle: laid over the square video it
/// rounds the clip without a mask, which a scrolling header cannot afford.
static UIImage *TGAvatarRingImage(CGFloat side, UIColor *page) {
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), NO, 0);
	CGContextRef context = UIGraphicsGetCurrentContext();
	CGContextAddRect(context, CGRectMake(0, 0, side, side));
	CGContextAddEllipseInRect(context, CGRectMake(0, 0, side, side));
	CGContextSetFillColorWithColor(context, page.CGColor);
	CGContextEOFillPath(context);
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
			self.backgroundColor ?: [[TGTheme shared] groupedBackgroundColour]);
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

/// The fill in a circle on a clear square: one colour, or the colours top to
/// bottom.
static UIImage *TGAvatarFillImage(CGFloat side, NSArray *colours) {
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), NO, 0);
	CGContextRef context = UIGraphicsGetCurrentContext();
	CGContextAddEllipseInRect(context, CGRectMake(0, 0, side, side));
	CGContextClip(context);
	NSMutableArray *cg = [NSMutableArray array];
	for (NSNumber *value in colours)
		[cg addObject:(__bridge id)TGColourFromRGB((uint32_t)[value unsignedIntValue]).CGColor];
	if (cg.count == 1) {
		CGContextSetFillColorWithColor(context, (__bridge CGColorRef)cg[0]);
		CGContextFillRect(context, CGRectMake(0, 0, side, side));
	} else if (cg.count > 1) {
		CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
		CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)cg, NULL);
		CGContextDrawLinearGradient(context, gradient, CGPointZero, CGPointMake(0, side), 0);
		CGGradientRelease(gradient);
		CGColorSpaceRelease(space);
	}
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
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
