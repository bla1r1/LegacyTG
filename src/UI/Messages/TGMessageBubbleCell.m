//
// TGMessageBubbleCell.m - the shared chat message bubble.
//
#import "TGMessageBubbleCell.h"
#import "TGRenderedLabel.h"
#import "TGTextRender.h"
#import "TGTheme.h"
#import "TGIcons.h"
#import <AVFoundation/AVFoundation.h>
#import "TGStyle.h"
#import "TGAppActivity.h"
#import <CoreText/CoreText.h>

/// How visible the part of a voice note nobody has heard yet is.
static const CGFloat kWaveUnplayedAlpha = TGAlphaHighlight;
/// A sending arc is a thin line just inside the disc, the same weight as the
/// recorder's own progress ring.
static const CGFloat kSendRingLineWidth = 2.0f;
/// Telegram keeps a sliver of the ring visible before any progress arrives, so
/// a send that has not started does not look like a disc with no control.
static const CGFloat kSendRingMinimum = 0.2f;
static const NSUInteger kMaxCustomEmojiViews = 3;

/// The time and duration plates on photos and round notes. From iOS 7 a
/// UILabel paints its background into its own contents, which cornerRadius
/// does not round, so the plates came out square. The colour goes on the
/// layer instead, which the radius does round, with no mask on a scrolling row.
@interface TGPlateLabel : UILabel
@end

@implementation TGPlateLabel

- (void)setBackgroundColor:(UIColor *)backgroundColor {
	[super setBackgroundColor:[UIColor clearColor]];
	self.layer.backgroundColor = backgroundColor.CGColor;
}

- (UIColor *)backgroundColor {
	return self.layer.backgroundColor ? [UIColor colorWithCGColor:self.layer.backgroundColor] : nil;
}

@end

@interface TGBubbleCell () {
	CGSize     _waveSize;           // the box the bars were laid out in
	// The views init built, in the order it stacked them, and their parents.
	NSMutableArray *_built;
	NSMutableArray *_builtParents;
}
@property (nonatomic, strong) CAShapeLayer *waveUnplayedLayer;
@property (nonatomic, strong) CALayer *wavePlayedClip;
@property (nonatomic, strong) CAShapeLayer *wavePlayedLayer;
@property (nonatomic, strong) NSData *waveformPathData;
@property (nonatomic, strong) CAShapeLayer *sendRing;
@property (nonatomic, strong) AVPlayer *loopPlayer;
@property (nonatomic, strong) AVPlayerLayer *loopLayer;
@property (nonatomic, copy) NSString *loopingPath;
@end

@implementation TGBubbleCell

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (!self)
		return nil;

	self.backgroundColor = [UIColor clearColor];
	self.contentView.backgroundColor = [UIColor clearColor];
	self.selectionStyle = UITableViewCellSelectionStyleNone;

	TGTheme *theme = [TGTheme shared];
	self.bubble = [[UIView alloc] init];
	self.bubble.layer.cornerRadius = [theme bubbleCornerRadius];
	self.bubble.layer.borderWidth = 0;
	self.bubble.layer.borderColor = [UIColor clearColor].CGColor;
	// Not clipped and not rasterized. Rounded corners with a clip cost an
	// offscreen pass per frame, and a rasterized bubble is re-rendered into
	// a fresh texture on every reuse, which is every 40 pt of scrolling.
	// cornerRadius alone still rounds the background colour, for free.
	[self.contentView addSubview:self.bubble];

	self.bubbleBack = [[UIImageView alloc] init];
	self.bubbleBack.hidden = YES;
	[self.bubble addSubview:self.bubbleBack];

	self.picture = [[UIImageView alloc] init];
	self.picture.contentMode = UIViewContentModeScaleAspectFill;
	// Pictures arrive pre-cropped and pre-rounded (TGIcons roundedImage:);
	// cornerRadius here only shapes the placeholder fill, which costs nothing.
	self.picture.layer.borderColor = [theme separatorColour].CGColor;
	self.picture.layer.borderWidth = TGMetricBorderNone;
	self.picture.layer.cornerRadius = TGMetricCornerSmall;
	[self.bubble addSubview:self.picture];

	// On iOS 6 the body's text is a picture TGTextRender drew, usually ahead
	// of time on another thread; elsewhere UILabel draws it.
	self.body = [TGRenderedLabel wanted] ? [[TGRenderedLabel alloc] init] : [[UILabel alloc] init];
	self.body.numberOfLines = 0;
	self.body.lineBreakMode = NSLineBreakByWordWrapping;
	self.body.font = TGFontAtSize(theme.messageFontSize);
	self.body.backgroundColor = [UIColor clearColor];
	[self.bubble addSubview:self.body];

	self.captionLabel = [[UILabel alloc] init];
	self.captionLabel.numberOfLines = 0;
	self.captionLabel.lineBreakMode = NSLineBreakByWordWrapping;
	self.captionLabel.font = TGFontBody();
	self.captionLabel.backgroundColor = [UIColor clearColor];
	self.captionLabel.hidden = YES;
	[self.bubble addSubview:self.captionLabel];

	self.transcriptionLabel = [[UILabel alloc] init];
	self.transcriptionLabel.numberOfLines = 0;
	self.transcriptionLabel.lineBreakMode = NSLineBreakByWordWrapping;
	self.transcriptionLabel.font = TGFontSubhead();
	self.transcriptionLabel.backgroundColor = [UIColor clearColor];
	self.transcriptionLabel.hidden = YES;
	[self.bubble addSubview:self.transcriptionLabel];

	self.sender = [[UILabel alloc] init];
	self.sender.font = TGFontMetaStrong();
	self.sender.lineBreakMode = NSLineBreakByTruncatingTail;
	self.sender.backgroundColor = [UIColor clearColor];
	self.sender.hidden = YES;
	[self.bubble addSubview:self.sender];

	// Under the disc: the play arrow sits over the album art.
	self.artwork = [[UIImageView alloc] init];
	self.artwork.hidden = YES;
	self.artwork.contentMode = UIViewContentModeScaleAspectFill;
	self.artwork.clipsToBounds = YES;
	self.artwork.layer.cornerRadius = TGMetricCornerSmall;
	[self.bubble addSubview:self.artwork];

	self.disc = [[UIImageView alloc] init];
	self.disc.hidden = YES;
	[self.bubble addSubview:self.disc];

	self.wave = [[UIImageView alloc] init];
	self.wave.hidden = YES;
	[self.bubble addSubview:self.wave];

	self.tail = [[UIImageView alloc] init];
	self.tail.hidden = YES;
	[self.contentView addSubview:self.tail];

	self.senderAvatar = [[UIImageView alloc] init];
	self.senderAvatar.layer.cornerRadius = TGHalf(TGMetricGroupAvatarSide);
	self.senderAvatar.hidden = YES;
	[self.contentView addSubview:self.senderAvatar];

	self.ticks = [[UIImageView alloc] init];
	self.ticks.contentMode = UIViewContentModeScaleAspectFit;
	self.ticks.hidden = YES;
	[self.bubble addSubview:self.ticks];

	self.shineBar = [[UIView alloc] init];
	self.shineBar.userInteractionEnabled = NO;
	self.shineBar.hidden = YES;
	self.shineGradientLayer = [CAGradientLayer layer];
	self.shineGradientLayer.colors = [theme skeuoShineGradientColours];
	[self.shineBar.layer addSublayer:self.shineGradientLayer];
	[self.bubble addSubview:self.shineBar];

	self.unreadDot = [[UIView alloc] init];
	self.unreadDot.hidden = YES;
	self.unreadDot.backgroundColor = [[TGTheme shared] accentColour];
	[self.contentView addSubview:self.unreadDot];

	self.checkbox = [[UIImageView alloc] init];
	self.checkbox.hidden = YES;
	self.checkbox.contentMode = UIViewContentModeCenter;
	[self.contentView addSubview:self.checkbox];

	self.quoteBar = [[UIView alloc] init];
	self.quoteBar.hidden = YES;
	self.quoteBar.userInteractionEnabled = YES;
	[self.bubble addSubview:self.quoteBar];

	self.quoteAuthor = [[UILabel alloc] init];
	self.quoteAuthor.font = TGFontCaptionStrong();
	self.quoteAuthor.backgroundColor = [UIColor clearColor];
	self.quoteAuthor.hidden = YES;
	// The label with interaction off swallows nothing, so both halves of the
	// quote are a hit target: the head the same as the text under it.
	self.quoteAuthor.userInteractionEnabled = YES;
	[self.bubble addSubview:self.quoteAuthor];

	self.quote = [[UILabel alloc] init];
	self.quote.font = TGFontCaption();
	self.quote.numberOfLines = 2;
	self.quote.backgroundColor = [UIColor clearColor];
	self.quote.hidden = YES;
	self.quote.userInteractionEnabled = YES;
	[self.bubble addSubview:self.quote];

	// Following a reply: the quote header is the button, the way their client
	// treats it. One recognizer per half, both aimed at the same callback.
	for (UILabel *label in @[self.quoteAuthor, self.quote]){
		UITapGestureRecognizer *quoteTap = [[UITapGestureRecognizer alloc]
				initWithTarget:self action:@selector(quoteTapped:)];
		[label addGestureRecognizer:quoteTap];
	}

	self.linkPreviewBar = [[UIView alloc] init];
	self.linkPreviewBar.hidden = YES;
	[self.bubble addSubview:self.linkPreviewBar];

	self.linkPreviewSite = [[UILabel alloc] init];
	self.linkPreviewSite.font = TGFontMetaStrong();
	self.linkPreviewSite.backgroundColor = [UIColor clearColor];
	self.linkPreviewSite.hidden = YES;
	[self.bubble addSubview:self.linkPreviewSite];

	self.linkPreviewTitle = [[UILabel alloc] init];
	self.linkPreviewTitle.font = TGFontCaptionStrong();
	self.linkPreviewTitle.numberOfLines = 2;
	self.linkPreviewTitle.lineBreakMode = NSLineBreakByTruncatingTail;
	self.linkPreviewTitle.backgroundColor = [UIColor clearColor];
	self.linkPreviewTitle.hidden = YES;
	[self.bubble addSubview:self.linkPreviewTitle];

	self.linkPreviewDesc = [[UILabel alloc] init];
	self.linkPreviewDesc.font = TGFontCaption();
	self.linkPreviewDesc.numberOfLines = 2;
	self.linkPreviewDesc.lineBreakMode = NSLineBreakByTruncatingTail;
	self.linkPreviewDesc.backgroundColor = [UIColor clearColor];
	self.linkPreviewDesc.hidden = YES;
	[self.bubble addSubview:self.linkPreviewDesc];

	self.linkPreviewAction = [[UILabel alloc] init];
	self.linkPreviewAction.font = TGFontMetaStrong();
	self.linkPreviewAction.textAlignment = NSTextAlignmentCenter;
	self.linkPreviewAction.backgroundColor = [UIColor clearColor];
	self.linkPreviewAction.hidden = YES;
	[self.bubble addSubview:self.linkPreviewAction];

	self.linkPreviewButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.linkPreviewButton.hidden = YES;
	[self.linkPreviewButton addTarget:self action:@selector(linkPreviewTapped) forControlEvents:UIControlEventTouchUpInside];
	[self.bubble addSubview:self.linkPreviewButton];

	self.icon = [[UILabel alloc] init];
	// Clear, or iOS 6 paints the label's default white box.
	self.icon.backgroundColor = [UIColor clearColor];
	self.icon.textAlignment = NSTextAlignmentCenter;
	self.icon.textColor = [[TGTheme shared] onAccentColour];
	self.icon.font = TGFontHeader();
	// Unclipped: the rounded corners are its background colour's, and the
	// glyph never leaves the tile, so a clip would buy an offscreen pass for
	// nothing.
	self.icon.hidden = YES;
	[self.bubble addSubview:self.icon];

	self.subtitle = [[UILabel alloc] init];
	self.subtitle.font = TGFontCaption();
	self.subtitle.textColor = [[TGTheme shared] fileMetaColour];
	self.subtitle.backgroundColor = [UIColor clearColor];
	self.subtitle.hidden = YES;
	[self.bubble addSubview:self.subtitle];

	self.lottie = [[TGLottieView alloc] initWithFrame:CGRectZero];
	self.lottie.hidden = YES;
	[self.bubble addSubview:self.lottie];

	self.customEmojiViews = [[NSMutableArray alloc] initWithCapacity:kMaxCustomEmojiViews];
	self.staticCustomEmojiViews = [[NSMutableArray alloc] initWithCapacity:kMaxCustomEmojiViews];

	self.forwardLabel = [[UILabel alloc] init];
	self.forwardLabel.font = TGFontMeta();
	self.forwardLabel.backgroundColor = [UIColor clearColor];
	self.forwardLabel.hidden = YES;
	[self.bubble addSubview:self.forwardLabel];

	self.mediaStamp = [[TGPlateLabel alloc] init];
	// Clear, or iOS 6 paints the label's default white box.
	self.mediaStamp.backgroundColor = [UIColor clearColor];
	self.mediaStamp.font = TGFontMicro();
	self.mediaStamp.textColor = [[TGTheme shared] onMediaColour];
	self.mediaStamp.textAlignment = NSTextAlignmentCenter;
	self.mediaStamp.layer.cornerRadius = TGMetricCornerControl;
	self.mediaStamp.hidden = YES;
	[self.bubble addSubview:self.mediaStamp];

	self.stampPlate = [[UIImageView alloc] init];
	self.stampPlate.layer.cornerRadius = TGMetricCornerControl;
	self.stampPlate.hidden = YES;
	self.stampPlate.image = nil;
	self.stampPlate.layer.cornerRadius = TGMetricCornerControl;
	self.picture.opaque = NO;
	[self.bubble addSubview:self.stampPlate];

	self.time = [[UILabel alloc] init];
	self.time.font = TGFontMicro();
	self.time.backgroundColor = [UIColor clearColor];
	self.time.textAlignment = NSTextAlignmentRight;
	[self.bubble addSubview:self.time];

	self.viewsEye = [[UIImageView alloc] init];
	self.viewsEye.hidden = YES;
	[self.bubble addSubview:self.viewsEye];

	self.forwardsIcon = [[UIImageView alloc] init];
	self.forwardsIcon.hidden = YES;
	[self.bubble addSubview:self.forwardsIcon];

	self.contactSeparatorH = [[UIView alloc] init];
	self.contactSeparatorH.hidden = YES;
	[self.bubble addSubview:self.contactSeparatorH];

	self.contactSeparatorV = [[UIView alloc] init];
	self.contactSeparatorV.hidden = YES;
	[self.bubble addSubview:self.contactSeparatorV];

	self.contactCallButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.contactCallButton.titleLabel.font = TGFontSubhead();
	self.contactCallButton.hidden = YES;
	[self.contactCallButton setTitle:@"Call" forState:UIControlStateNormal];
	[self.contactCallButton setTitleColor:[theme accentColour] forState:UIControlStateNormal];
	[self.bubble addSubview:self.contactCallButton];

	self.contactAddButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.contactAddButton.titleLabel.font = TGFontSubhead();
	self.contactAddButton.hidden = YES;
	[self.contactAddButton setTitle:@"Add" forState:UIControlStateNormal];
	[self.contactAddButton setTitleColor:[theme accentColour] forState:UIControlStateNormal];
	[self.bubble addSubview:self.contactAddButton];

	// Album collage container
	self.collageView = [[UIView alloc] init];
	self.collageView.hidden = YES;
	self.collageView.clipsToBounds = YES;
	self.collageViews = [NSMutableArray arrayWithCapacity:4];
	for (NSInteger i = 0; i < 4; i++) {
		UIImageView *cv = [[UIImageView alloc] init];
		cv.contentMode = UIViewContentModeScaleAspectFill;
		cv.layer.cornerRadius = TGMetricCornerSmall;
		cv.userInteractionEnabled = YES;
		cv.tag = i;
		UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(collageItemTapped:)];
		[cv addGestureRecognizer:tap];
		[self.collageViews addObject:cv];
		[self.collageView addSubview:cv];
	}
	self.collageMoreLabel = [[UILabel alloc] init];
	self.collageMoreLabel.textAlignment = NSTextAlignmentCenter;
	self.collageMoreLabel.textColor = [[TGTheme shared] onMediaColour];
	self.collageMoreLabel.font = TGFontHeader();
	self.collageMoreLabel.backgroundColor = [[TGTheme shared] mediaOverlayColour];
	self.collageMoreLabel.layer.cornerRadius = TGMetricCornerSmall;
	self.collageMoreLabel.clipsToBounds = YES;
	self.collageMoreLabel.hidden = YES;
	[self.collageView addSubview:self.collageMoreLabel];
	[self.bubble addSubview:self.collageView];

	// Link tap recognizer on body label
	self.body.userInteractionEnabled = YES;
	UITapGestureRecognizer *bodyTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(bodyTapped:)];
	bodyTap.delegate = (id<UIGestureRecognizerDelegate>)self;
	[self.body addGestureRecognizer:bodyTap];

	_built = [NSMutableArray array];
	_builtParents = [NSMutableArray array];
	for (UIView *v in self.bubble.subviews) {
		[_built addObject:v];
		[_builtParents addObject:self.bubble];
	}
	for (UIView *v in self.contentView.subviews) {
		if (v == self.bubble)
			continue;
		[_built addObject:v];
		[_builtParents addObject:self.contentView];
	}
	[self settleHiddenViews];
	return self;
}

- (void)settleHiddenViews {
	NSUInteger count = _built.count;
	for (NSUInteger i = 0; i < count; i++) {
		UIView *v = _built[i];
		UIView *home = _builtParents[i];
		UIView *parent = v.superview;
		if (v.hidden) {
			if (parent == home)
				[v removeFromSuperview];
			continue;
		}
		if (parent)
			continue;   // in its place, or moved by its branch (a round note)
		[self insertBuiltAt:i];
	}
}

- (void)ensureInTree:(UIView *)view {
	if (view.superview)
		return;
	NSUInteger i = [_built indexOfObjectIdenticalTo:view];
	if (i != NSNotFound)
		[self insertBuiltAt:i];
}

/// Back at its depth: under the next built view that is in, else over the
/// last one before it, so views a branch added later stay on top.
- (void)insertBuiltAt:(NSUInteger)i {
	NSUInteger count = _built.count;
	UIView *v = _built[i];
	UIView *home = _builtParents[i];
	for (NSUInteger j = i + 1; j < count; j++)
		if (_builtParents[j] == home && ((UIView *)_built[j]).superview == home) {
			[home insertSubview:v belowSubview:_built[j]];
			return;
		}
	for (NSInteger j = (NSInteger)i - 1; j >= 0; j--)
		if (_builtParents[(NSUInteger)j] == home && ((UIView *)_built[(NSUInteger)j]).superview == home) {
			[home insertSubview:v aboveSubview:_built[(NSUInteger)j]];
			return;
		}
	[home insertSubview:v atIndex:0];
}

- (void)configureWithLayout:(TGMessageLayout *)layout theme:(TGTheme *)theme {
	[self resetForReuse];

	BOOL mine = layout.mine;
	self.bubble.frame = layout.bubbleFrame;
	UIColor *fill = mine ? [theme bubbleMineColour] : [theme bubbleTheirsColour];
	self.bubble.backgroundColor = layout.isSticker ? [UIColor clearColor] : fill;

	self.tail.hidden = YES;
	self.bubble.layer.borderWidth = TGMetricBorderNone;
	self.bubble.layer.borderColor = [UIColor clearColor].CGColor;
	self.bubble.layer.cornerRadius = [theme bubbleCornerRadius];
	self.body.textColor = mine ? [theme bubbleMineTextColour] : [theme bubbleTheirsTextColour];
}

/// Which character sits under `point`, or NSNotFound off any glyph. The
/// layout is TGTextRender's, the one the iOS 6 body is drawn from and the
/// custom emoji are placed by; handed the label's UIFont, iOS 6 CoreText had
/// laid the text out in 12 pt and missed links on long messages.
- (NSUInteger)characterIndexAtPoint:(CGPoint)point inLabel:(UILabel *)label {
	return TGTextRenderIndexAtPoint(label.attributedText, label.bounds.size, point);
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
	if (gestureRecognizer.view == self.body) {
		CGPoint pt = [touch locationInView:self.body];
		NSUInteger idx = [self characterIndexAtPoint:pt inLabel:self.body];
		if (idx != NSNotFound && idx < self.body.attributedText.length) {
			NSDictionary *attrs = [self.body.attributedText attributesAtIndex:idx effectiveRange:NULL];
			return (attrs[@"TGLinkURL"] != nil);
		}
		return NO;
	}
	return YES;
}

- (void)bodyTapped:(UITapGestureRecognizer *)tap {
	if (tap.state != UIGestureRecognizerStateEnded) return;
	CGPoint pt = [tap locationInView:self.body];
	NSUInteger idx = [self characterIndexAtPoint:pt inLabel:self.body];
	if (idx != NSNotFound && idx < self.body.attributedText.length) {
		NSDictionary *attrs = [self.body.attributedText attributesAtIndex:idx effectiveRange:NULL];
		NSString *url = attrs[@"TGLinkURL"];
		if (url.length && self.onLinkTapped) {
			self.onLinkTapped(url);
		}
	}
}

- (void)collageItemTapped:(UITapGestureRecognizer *)tap {
	if (tap.state != UIGestureRecognizerStateEnded) return;
	NSInteger idx = tap.view.tag;
	if (self.onCollageItemTapped) {
		self.onCollageItemTapped(idx);
	}
}

- (void)quoteTapped:(UITapGestureRecognizer *)tap {
	if (tap.state != UIGestureRecognizerStateEnded) return;
	if (self.onQuoteTapped) self.onQuoteTapped();
}

- (void)linkPreviewTapped {
	if (self.onLinkTapped && self.linkPreviewUrl.length)
		self.onLinkTapped(self.linkPreviewUrl);
}

#pragma mark - voice waveform

- (void)setWaveform:(NSData *)waveform size:(CGSize)size colour:(UIColor *)colour {
	if (!self.waveUnplayedLayer){
		// Two fills of one path. The dim one is the whole waveform; the solid
		// one is the same path inside a layer that clips, and moving that
		// layer's edge is the whole of following playback. Before this the
		// cell asked TGIcons for a fresh bitmap - and built an NSString key
		// for it - five times a second, which is twenty offscreen contexts
		// over a ten-second voice note.
		self.waveUnplayedLayer = [CAShapeLayer layer];
		self.wavePlayedLayer = [CAShapeLayer layer];
		self.wavePlayedClip = [CALayer layer];
		self.wavePlayedClip.masksToBounds = YES;
		// Without this the clip's edge animates itself over a quarter of a
		// second every tick, which reads as the bars smearing.
		self.wavePlayedClip.actions = @{@"bounds"   : [NSNull null],
										@"position" : [NSNull null]};
		[self.wavePlayedClip addSublayer:self.wavePlayedLayer];
		[self.wave.layer addSublayer:self.waveUnplayedLayer];
		[self.wave.layer addSublayer:self.wavePlayedClip];
	}

	BOOL sameBars = (self.waveformPathData == waveform ||
					 [self.waveformPathData isEqualToData:waveform]) &&
					CGSizeEqualToSize(_waveSize, size);
	if (!sameBars){
		UIBezierPath *path = [TGIcons waveformPath:waveform size:size];
		self.waveUnplayedLayer.path = path.CGPath;
		self.wavePlayedLayer.path = path.CGPath;
		self.waveformPathData = waveform;
		_waveSize = size;
		self.waveUnplayedLayer.frame = CGRectMake(0, 0, size.width, size.height);
		self.wavePlayedLayer.frame = self.waveUnplayedLayer.frame;
	}

	self.waveUnplayedLayer.fillColor =
			[colour colorWithAlphaComponent:kWaveUnplayedAlpha].CGColor;
	self.wavePlayedLayer.fillColor = colour.CGColor;
}

- (void)setWavePlayed:(CGFloat)played {
	if (!self.wavePlayedClip)
		return;
	if (played < 0) played = 0;
	if (played > 1) played = 1;
	self.wavePlayedClip.frame = CGRectMake(0, 0, _waveSize.width * played,
										   _waveSize.height);
}

#pragma mark - sending ring

- (void)showSendRingWithProgress:(CGFloat)progress {
	CGRect bounds = self.disc.bounds;
	if (bounds.size.width <= 0 || bounds.size.height <= 0)
		return;

	if (!self.sendRing){
		self.sendRing = [CAShapeLayer layer];
		self.sendRing.fillColor = [UIColor clearColor].CGColor;
		// The media disc's glyph is the theme's over-media white, so the arc
		// reads as the same control rather than a second blue ring.
		self.sendRing.strokeColor = [[TGTheme shared] onMediaColour].CGColor;
		self.sendRing.lineWidth = kSendRingLineWidth;
		self.sendRing.lineCap = kCALineCapRound;
		// Progress lands several times a second. Without this every value
		// would fade in over the default quarter second.
		self.sendRing.actions = @{@"path"      : [NSNull null],
								  @"bounds"    : [NSNull null],
								  @"position"  : [NSNull null],
								  @"strokeEnd" : [NSNull null],
								  @"transform" : [NSNull null]};
		[self.disc.layer addSublayer:self.sendRing];
	}

	if (!CGSizeEqualToSize(self.sendRing.bounds.size, bounds.size)){
		self.sendRing.frame = bounds;
		CGFloat radius = TGHalf(MIN(bounds.size.width, bounds.size.height)) -
				TGHalf(kSendRingLineWidth);
		UIBezierPath *circle = [UIBezierPath bezierPathWithArcCenter:
				CGPointMake(TGHalf(bounds.size.width), TGHalf(bounds.size.height))
				radius:radius startAngle:(CGFloat)-M_PI_2
				endAngle:(CGFloat)(M_PI + M_PI_2) clockwise:YES];
		self.sendRing.path = circle.CGPath;
	}

	if (progress < kSendRingMinimum)
		progress = kSendRingMinimum;
	if (progress > 1)
		progress = 1;
	self.sendRing.strokeEnd = progress;

	// The render server drops an animation when its layer leaves the tree, so
	// a cell scrolled back in has to ask for the turn again. The disc is
	// already drawn; only the arc moves.
	if (![self.sendRing animationForKey:@"sendSpin"]){
		CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation"];
		spin.fromValue = @(0);
		spin.toValue = @((CGFloat)(M_PI * 2));
		spin.duration = TGAnimationDurationSlow * 4;
		spin.repeatCount = HUGE_VALF;
		spin.timingFunction = [CAMediaTimingFunction functionWithName:
				kCAMediaTimingFunctionLinear];
		[self.sendRing addAnimation:spin forKey:@"sendSpin"];
	}
}

- (void)hideSendRing {
	if (!self.sendRing)
		return;
	[self.sendRing removeFromSuperlayer];
	self.sendRing = nil;
}

#pragma mark - looping GIF

- (BOOL)isPlayingLoop {
	return self.loopPlayer != nil;
}

- (void)playLoopingVideoAtPath:(NSString *)path {
	if (!path.length)
		return;
	if (self.loopPlayer && [self.loopingPath isEqualToString:path]){
		self.loopLayer.frame = self.picture.bounds;
		return;
	}
	[self stopLoopingVideo];

	AVPlayer *player = [AVPlayer playerWithURL:[NSURL fileURLWithPath:path]];
	if (!player)
		return;
	if ([player respondsToSelector:@selector(setMuted:)])
		player.muted = YES;
	player.actionAtItemEnd = AVPlayerActionAtItemEndNone;

	AVPlayerLayer *layer = [AVPlayerLayer playerLayerWithPlayer:player];
	layer.videoGravity = AVLayerVideoGravityResizeAspectFill;
	layer.frame = self.picture.bounds;
	[self.picture.layer addSublayer:layer];

	[[NSNotificationCenter defaultCenter] addObserver:self
			selector:@selector(loopEnded:)
				name:AVPlayerItemDidPlayToEndTimeNotification
			  object:player.currentItem];

	[[NSNotificationCenter defaultCenter] addObserver:self
			selector:@selector(loopActivityChanged)
				name:TGAppActivityChangedNotification object:nil];

	self.loopPlayer = player;
	self.loopLayer = layer;
	self.loopingPath = path;
	if (!TGAppInBackground())
		[player play];
}

/// A muted GIF loop kept decoding behind the Home screen while Background
/// Connection held the app alive.
- (void)loopActivityChanged {
	if (TGAppInBackground())
		[self.loopPlayer pause];
	else
		[self.loopPlayer play];
}

- (void)loopEnded:(NSNotification *)note {
	if (note.object != self.loopPlayer.currentItem)
		return;
	[self.loopPlayer seekToTime:kCMTimeZero];
	if (!TGAppInBackground())
		[self.loopPlayer play];
}

- (void)stopLoopingVideo {
	if (!self.loopPlayer)
		return;
	[[NSNotificationCenter defaultCenter] removeObserver:self
			name:AVPlayerItemDidPlayToEndTimeNotification object:self.loopPlayer.currentItem];
	[[NSNotificationCenter defaultCenter] removeObserver:self
			name:TGAppActivityChangedNotification object:nil];
	[self.loopPlayer pause];
	[self.loopLayer removeFromSuperlayer];
	self.loopLayer = nil;
	self.loopPlayer = nil;
	self.loopingPath = nil;
}

- (void)dealloc {
	[self stopLoopingVideo];
}

- (void)prepareForReuse {
	[super prepareForReuse];
	[self hideSendRing];
}

- (void)resetForReuse {
	for (NSInteger i = 0; i < 4; i++)
		[self.bubble viewWithTag:TGBubbleSlotLayerTag + i].hidden = YES;
	[[self.contentView viewWithTag:TGBubbleStickerEffectTag] removeFromSuperview];
	[self.bubble viewWithTag:TGBubbleHeadingArrowTag].hidden = YES;
	[self.contentView viewWithTag:TGBubbleOutcomeTag].hidden = YES;
	self.cardView.hidden = YES;
	self.veilView.hidden = YES;
	[self stopLoopingVideo];
	[self hideSendRing];
	self.icon.hidden = YES;
	self.subtitle.hidden = YES;
	self.subtitle.text = nil;
	self.sender.hidden = YES;
	self.sender.text = nil;
	self.senderAvatar.hidden = YES;
	self.tail.hidden = YES;
	self.bubble.layer.borderWidth = 0;
	self.bubble.layer.borderColor = [UIColor clearColor].CGColor;
	self.bubble.backgroundColor = [UIColor clearColor];
	self.bubbleBack.hidden = YES;
	self.bubble.clipsToBounds = NO;
	self.shineBar.hidden = YES;
	self.checkbox.hidden = YES;
	self.disc.hidden = YES;
	self.artwork.hidden = YES;
	self.artwork.image = nil;
	self.wave.hidden = YES;
	self.picture.hidden = YES;
	// Also forgets a rounded copy still being drawn for the last message.
	[TGIcons setRoundedImage:nil inView:self.picture size:CGSizeZero radius:0];
	for (UIImageView *cv in self.collageViews)
		[TGIcons setRoundedImage:nil inView:cv size:CGSizeZero radius:0];
	self.body.hidden = YES;
	if ([self.body isKindOfClass:TGRenderedLabel.class])
		((TGRenderedLabel *)self.body).renderKey = nil;
	self.body.text = nil;
	self.body.attributedText = nil;
	self.body.numberOfLines = 0;
	self.body.textAlignment = NSTextAlignmentLeft;
	self.body.shadowColor = nil;
	self.body.shadowOffset = CGSizeZero;
	self.captionLabel.shadowColor = nil;
	self.captionLabel.shadowOffset = CGSizeZero;
	self.captionLabel.hidden = YES;
	self.captionLabel.text = nil;
	self.captionLabel.attributedText = nil;
	self.captionLabel.numberOfLines = 0;
	self.transcriptionLabel.hidden = YES;
	self.transcriptionLabel.text = nil;
	self.transcriptionLabel.numberOfLines = 0;
	self.time.text = nil;
	self.time.shadowColor = nil;
	self.time.shadowOffset = CGSizeZero;
	self.viewsEye.hidden = YES;
	self.viewsEye.image = nil;
	self.forwardsIcon.hidden = YES;
	self.forwardsIcon.image = nil;
	self.ticks.hidden = YES;
	self.ticks.image = nil;
	self.contactCallButton.hidden = YES;
	self.contactAddButton.hidden = YES;
	self.contactSeparatorH.hidden = YES;
	self.contactSeparatorV.hidden = YES;
	self.mediaStamp.hidden = YES;
	self.mediaStamp.text = nil;
	self.stampPlate.hidden = YES;
	self.stampPlate.image = nil;
	self.stampPlate.layer.cornerRadius = TGMetricCornerControl;
	self.picture.opaque = NO;
	self.unreadDot.hidden = YES;
	self.docMessageId = 0;

	// The poll's option rows are five views apiece and were torn down and
	// built again on every single reuse, because clearing pollMessageId here
	// meant the cell's own "same poll, keep them" check could never hold.
	// Hidden instead: the poll branch rebuilds them when the message under
	// the cell actually changes.
	for (UIView *old in self.bubble.subviews) {
		if (old.tag >= 0x9100 && old.tag < 0x9400) old.hidden = YES;
	}

	// A round note moves the clock and the ticks out of the bubble, because a
	// circle clips them away. Every other kind places them in the bubble's
	// own coordinates, so a reused cell has to get them back first.
	// A view out of the tree because it was hidden is settleHiddenViews' to
	// put back, at its depth.
	if (self.time.superview && self.time.superview != self.bubble)
		[self.bubble addSubview:self.time];
	if (self.viewsEye.superview && self.viewsEye.superview != self.bubble)
		[self.bubble addSubview:self.viewsEye];
	if (self.forwardsIcon.superview && self.forwardsIcon.superview != self.bubble)
		[self.bubble addSubview:self.forwardsIcon];
	if (self.ticks.superview && self.ticks.superview != self.bubble)
		[self.bubble addSubview:self.ticks];
	if (self.stampPlate.superview && self.stampPlate.superview != self.bubble) {
		[self ensureInTree:self.time];
		[self.bubble insertSubview:self.stampPlate belowSubview:self.time];
	}
	if (self.mediaStamp.superview && self.mediaStamp.superview != self.bubble) {
		[self.bubble addSubview:self.mediaStamp];
		self.mediaStamp.layer.cornerRadius = TGMetricCornerControl;
		self.mediaStamp.textColor = [[TGTheme shared] onMediaColour];
	}
	self.quoteBar.hidden = YES;
	self.quote.hidden = YES;
	self.quote.text = nil;
	self.quoteAuthor.hidden = YES;
	self.quoteAuthor.text = nil;
	self.linkPreviewBar.hidden = YES;
	self.linkPreviewSite.hidden = YES;
	self.linkPreviewSite.text = nil;
	self.linkPreviewTitle.hidden = YES;
	self.linkPreviewTitle.text = nil;
	self.linkPreviewDesc.hidden = YES;
	self.linkPreviewDesc.text = nil;
	self.linkPreviewAction.hidden = YES;
	self.linkPreviewAction.text = nil;
	self.linkPreviewButton.hidden = YES;
	self.linkPreviewUrl = nil;
	self.forwardLabel.hidden = YES;
	self.forwardLabel.text = nil;
	self.forwardLabel.attributedText = nil;
	self.lottie.hidden = YES;
	[self.lottie stop];
	[self stopCustomEmojiAnimations];
	[self hideStaticCustomEmojiViewsFromIndex:0];

	self.collageView.hidden = YES;
	self.collageMoreLabel.hidden = YES;
	for (UIImageView *v in self.collageViews) {
		v.hidden = YES;
		v.image = nil;
	}
	self.onCollageItemTapped = nil;
	self.onLinkTapped = nil;
}

- (void)applyTheme {
	TGTheme *theme = [TGTheme shared];
	self.bubble.layer.cornerRadius = [theme bubbleCornerRadius];
	self.bubble.layer.borderWidth = 0;
	self.bubble.layer.borderColor = [UIColor clearColor].CGColor;
	self.body.font = TGFontAtSize(theme.messageFontSize);
	self.body.textColor = [theme primaryTextColour];
	[self.contactCallButton setTitleColor:[theme accentColour] forState:UIControlStateNormal];
	[self.contactAddButton setTitleColor:[theme accentColour] forState:UIControlStateNormal];
}

- (TGLottieView *)customEmojiViewAtIndex:(NSUInteger)index {
	if (!self.customEmojiViews)
		self.customEmojiViews = [[NSMutableArray alloc] initWithCapacity:kMaxCustomEmojiViews];
	while (self.customEmojiViews.count <= index) {
		TGLottieView *view = [[TGLottieView alloc] initWithFrame:CGRectZero];
		view.hidden = YES;
		view.backgroundColor = [UIColor clearColor];
		[self.body addSubview:view];
		[self.customEmojiViews addObject:view];
	}
	return self.customEmojiViews[index];
}

- (void)hideCustomEmojiViewsFromIndex:(NSUInteger)startIndex {
	for (NSUInteger i = startIndex; i < self.customEmojiViews.count; i++) {
		TGLottieView *view = self.customEmojiViews[i];
		view.hidden = YES;
		[view stop];
	}
}

- (void)stopCustomEmojiAnimations {
	for (TGLottieView *view in self.customEmojiViews) {
		view.hidden = YES;
		[view stop];
	}
}

- (UIImageView *)staticCustomEmojiViewAtIndex:(NSUInteger)index {
	if (!self.staticCustomEmojiViews)
		self.staticCustomEmojiViews = [[NSMutableArray alloc] initWithCapacity:kMaxCustomEmojiViews];
	while (self.staticCustomEmojiViews.count <= index) {
		UIImageView *view = [[UIImageView alloc] initWithFrame:CGRectZero];
		view.hidden = YES;
		view.backgroundColor = [UIColor clearColor];
		// The decoded picture is exactly one line square; aspect fit keeps it
		// honest if a rounded-off rect lands a hair off that size.
		view.contentMode = UIViewContentModeScaleAspectFit;
		[self.body addSubview:view];
		[self.staticCustomEmojiViews addObject:view];
	}
	return self.staticCustomEmojiViews[index];
}

- (void)hideStaticCustomEmojiViewsFromIndex:(NSUInteger)startIndex {
	for (NSUInteger i = startIndex; i < self.staticCustomEmojiViews.count; i++) {
		UIImageView *view = self.staticCustomEmojiViews[i];
		view.hidden = YES;
		view.image = nil;
	}
}

@end
