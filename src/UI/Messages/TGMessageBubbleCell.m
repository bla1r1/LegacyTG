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

/// The bubble's parts, back to front; the last three stand beside it. A chat
/// row shows about ten of them, so the others are made when first asked for.
typedef NS_ENUM(NSUInteger, TGBubblePart) {
	TGPartBack, TGPartPicture, TGPartBody, TGPartCaption, TGPartTranscription, TGPartSender,
	TGPartArtwork, TGPartDisc, TGPartWave, TGPartTicks,
	TGPartQuoteBar, TGPartQuoteAuthor, TGPartQuote,
	TGPartLinkBar, TGPartLinkSite, TGPartLinkTitle, TGPartLinkDesc, TGPartLinkAction, TGPartLinkButton,
	TGPartIcon, TGPartSubtitle, TGPartLottie, TGPartForward, TGPartMediaStamp, TGPartStampPlate,
	TGPartTime, TGPartViewsEye, TGPartForwardsIcon,
	TGPartContactLineH, TGPartContactLineV, TGPartContactCall, TGPartContactAdd, TGPartCollage,
	TGPartSenderAvatar, TGPartUnreadDot, TGPartCheckbox,
	TGPartCount
};

@interface TGBubbleCell () {
	CGSize     _waveSize;           // the box the bars were laid out in
	UIView    *_parts[TGPartCount]; // nil until made
}
@property (nonatomic, strong) CAShapeLayer *waveUnplayedLayer;
@property (nonatomic, strong) CALayer *wavePlayedClip;
@property (nonatomic, strong) CAShapeLayer *wavePlayedLayer;
@property (nonatomic, strong) NSData *waveformPathData;
@property (nonatomic, strong) CAShapeLayer *sendRing;
@property (nonatomic, strong) AVPlayer *loopPlayer;
@property (nonatomic, strong, readwrite) CALayer *loopLayer;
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

	self.bubbleBack = [self imageFor:TGPartBack];

	self.picture = [self imageFor:TGPartPicture];
	self.picture.hidden = NO;
	self.picture.contentMode = UIViewContentModeScaleAspectFill;
	// Pictures arrive pre-cropped and pre-rounded (TGIcons roundedImage:);
	// cornerRadius here only shapes the placeholder fill, which costs nothing.
	self.picture.layer.borderColor = [theme separatorColour].CGColor;
	self.picture.layer.borderWidth = TGMetricBorderNone;
	self.picture.layer.cornerRadius = TGMetricCornerSmall;
	self.picture.opaque = NO;

	// On iOS 6 the body's text is a picture TGTextRender drew, usually ahead
	// of time on another thread; elsewhere UILabel draws it.
	self.body = [TGRenderedLabel wanted] ? [[TGRenderedLabel alloc] init] : [[UILabel alloc] init];
	self.body.numberOfLines = 0;
	self.body.lineBreakMode = NSLineBreakByWordWrapping;
	self.body.font = TGFontAtSize(theme.messageFontSize);
	self.body.backgroundColor = [UIColor clearColor];
	_parts[TGPartBody] = self.body;

	self.sender = [self labelFor:TGPartSender font:TGFontMetaStrong()];
	self.sender.lineBreakMode = NSLineBreakByTruncatingTail;

	self.senderAvatar = [self imageFor:TGPartSenderAvatar];
	self.senderAvatar.layer.cornerRadius = TGCornerCapsule(TGMetricGroupAvatarSide);

	self.ticks = [self imageFor:TGPartTicks];
	self.ticks.contentMode = UIViewContentModeScaleAspectFit;

	self.mediaStamp = [self make:[[TGPlateLabel alloc] init] for:TGPartMediaStamp];
	// Clear, or iOS 6 paints the label's default white box.
	self.mediaStamp.backgroundColor = [UIColor clearColor];
	self.mediaStamp.font = TGFontMicro();
	self.mediaStamp.textColor = [theme onMediaColour];
	self.mediaStamp.textAlignment = NSTextAlignmentCenter;
	self.mediaStamp.layer.cornerRadius = TGMetricCornerControl;

	self.stampPlate = [self imageFor:TGPartStampPlate];
	self.stampPlate.layer.cornerRadius = TGMetricCornerControl;

	self.time = [self labelFor:TGPartTime font:TGFontMicro()];
	self.time.hidden = NO;
	self.time.textAlignment = NSTextAlignmentRight;

	self.viewsEye = [self imageFor:TGPartViewsEye];
	self.forwardsIcon = [self imageFor:TGPartForwardsIcon];

	self.customEmojiViews = [[NSMutableArray alloc] initWithCapacity:kMaxCustomEmojiViews];
	self.staticCustomEmojiViews = [[NSMutableArray alloc] initWithCapacity:kMaxCustomEmojiViews];

	// Link tap recognizer on body label
	self.body.userInteractionEnabled = YES;
	UITapGestureRecognizer *bodyTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(bodyTapped:)];
	bodyTap.delegate = (id<UIGestureRecognizerDelegate>)self;
	[self.body addGestureRecognizer:bodyTap];

	[self settleHiddenViews];
	return self;
}

#pragma mark - parts

/// A part starts hidden and out of the tree; settleHiddenViews puts it in at
/// its depth once a row shows it.
- (id)make:(UIView *)view for:(TGBubblePart)part {
	view.hidden = YES;
	_parts[part] = view;
	return view;
}

- (UILabel *)labelFor:(TGBubblePart)part font:(UIFont *)font {
	UILabel *label = [self make:[[UILabel alloc] init] for:part];
	label.font = font;
	// Clear, or iOS 6 paints the label's default white box.
	label.backgroundColor = [UIColor clearColor];
	return label;
}

- (UIImageView *)imageFor:(TGBubblePart)part {
	return [self make:[[UIImageView alloc] init] for:part];
}

- (UILabel *)captionLabel {
	if (!_captionLabel) {
		_captionLabel = [self labelFor:TGPartCaption font:TGFontBody()];
		_captionLabel.numberOfLines = 0;
		_captionLabel.lineBreakMode = NSLineBreakByWordWrapping;
	}
	return _captionLabel;
}

- (UILabel *)transcriptionLabel {
	if (!_transcriptionLabel) {
		_transcriptionLabel = [self labelFor:TGPartTranscription font:TGFontSubhead()];
		_transcriptionLabel.numberOfLines = 0;
		_transcriptionLabel.lineBreakMode = NSLineBreakByWordWrapping;
	}
	return _transcriptionLabel;
}

/// Under the disc: the play arrow sits over the album art.
- (UIImageView *)artwork {
	if (!_artwork) {
		_artwork = [self imageFor:TGPartArtwork];
		_artwork.contentMode = UIViewContentModeScaleAspectFill;
		_artwork.clipsToBounds = YES;
		_artwork.layer.cornerRadius = TGMetricCornerSmall;
	}
	return _artwork;
}

- (UIImageView *)disc {
	return _disc ?: (_disc = [self imageFor:TGPartDisc]);
}

- (UIImageView *)wave {
	return _wave ?: (_wave = [self imageFor:TGPartWave]);
}

- (UIView *)unreadDot {
	if (!_unreadDot) {
		_unreadDot = [self make:[[UIView alloc] init] for:TGPartUnreadDot];
		_unreadDot.backgroundColor = [[TGTheme shared] accentColour];
	}
	return _unreadDot;
}

- (UIImageView *)checkbox {
	if (!_checkbox) {
		_checkbox = [self imageFor:TGPartCheckbox];
		_checkbox.contentMode = UIViewContentModeCenter;
	}
	return _checkbox;
}

- (UIView *)quoteBar {
	return _quoteBar ?: (_quoteBar = [self make:[[UIView alloc] init] for:TGPartQuoteBar]);
}

/// Following a reply: the quote header is the button, the way their client
/// treats it. One recognizer per half, both aimed at the same callback. A label
/// with interaction off swallows nothing, so the head is as much a target as
/// the text under it.
- (UILabel *)quoteHalf:(TGBubblePart)part font:(UIFont *)font {
	UILabel *label = [self labelFor:part font:font];
	label.userInteractionEnabled = YES;
	[label addGestureRecognizer:[[UITapGestureRecognizer alloc]
			initWithTarget:self action:@selector(quoteTapped:)]];
	return label;
}

- (UILabel *)quoteAuthor {
	return _quoteAuthor ?: (_quoteAuthor = [self quoteHalf:TGPartQuoteAuthor font:TGFontCaptionStrong()]);
}

- (UILabel *)quote {
	if (!_quote) {
		_quote = [self quoteHalf:TGPartQuote font:TGFontCaption()];
		_quote.numberOfLines = 2;
	}
	return _quote;
}

- (UIView *)linkPreviewBar {
	return _linkPreviewBar ?: (_linkPreviewBar = [self make:[[UIView alloc] init] for:TGPartLinkBar]);
}

- (UILabel *)linkPreviewSite {
	return _linkPreviewSite ?: (_linkPreviewSite = [self labelFor:TGPartLinkSite font:TGFontMetaStrong()]);
}

- (UILabel *)linkPreviewTitle {
	if (!_linkPreviewTitle) {
		_linkPreviewTitle = [self labelFor:TGPartLinkTitle font:TGFontCaptionStrong()];
		_linkPreviewTitle.numberOfLines = 2;
		_linkPreviewTitle.lineBreakMode = NSLineBreakByTruncatingTail;
	}
	return _linkPreviewTitle;
}

- (UILabel *)linkPreviewDesc {
	if (!_linkPreviewDesc) {
		_linkPreviewDesc = [self labelFor:TGPartLinkDesc font:TGFontCaption()];
		_linkPreviewDesc.numberOfLines = 2;
		_linkPreviewDesc.lineBreakMode = NSLineBreakByTruncatingTail;
	}
	return _linkPreviewDesc;
}

- (UILabel *)linkPreviewAction {
	if (!_linkPreviewAction) {
		_linkPreviewAction = [self labelFor:TGPartLinkAction font:TGFontMetaStrong()];
		_linkPreviewAction.textAlignment = NSTextAlignmentCenter;
	}
	return _linkPreviewAction;
}

- (UIButton *)linkPreviewButton {
	if (!_linkPreviewButton) {
		_linkPreviewButton = [self make:[UIButton buttonWithType:UIButtonTypeCustom] for:TGPartLinkButton];
		[_linkPreviewButton addTarget:self action:@selector(linkPreviewTapped) forControlEvents:UIControlEventTouchUpInside];
	}
	return _linkPreviewButton;
}

/// Unclipped: the rounded corners are its background colour's, and the glyph
/// never leaves the tile, so a clip would buy an offscreen pass for nothing.
- (UILabel *)icon {
	if (!_icon) {
		_icon = [self labelFor:TGPartIcon font:TGFontHeader()];
		_icon.textAlignment = NSTextAlignmentCenter;
		_icon.textColor = [[TGTheme shared] onAccentColour];
	}
	return _icon;
}

- (UILabel *)subtitle {
	if (!_subtitle) {
		_subtitle = [self labelFor:TGPartSubtitle font:TGFontCaption()];
		_subtitle.textColor = [[TGTheme shared] fileMetaColour];
	}
	return _subtitle;
}

- (TGLottieView *)lottie {
	return _lottie ?: (_lottie = [self make:[[TGLottieView alloc] initWithFrame:CGRectZero] for:TGPartLottie]);
}

- (TGLottieView *)lottieIfMade {
	return _lottie;
}

- (UILabel *)forwardLabel {
	return _forwardLabel ?: (_forwardLabel = [self labelFor:TGPartForward font:TGFontMeta()]);
}

- (UIView *)contactSeparatorH {
	return _contactSeparatorH ?: (_contactSeparatorH = [self make:[[UIView alloc] init] for:TGPartContactLineH]);
}

- (UIView *)contactSeparatorV {
	return _contactSeparatorV ?: (_contactSeparatorV = [self make:[[UIView alloc] init] for:TGPartContactLineV]);
}

- (UIButton *)contactButton:(NSString *)title for:(TGBubblePart)part {
	UIButton *button = [self make:[UIButton buttonWithType:UIButtonTypeCustom] for:part];
	button.titleLabel.font = TGFontSubhead();
	[button setTitle:title forState:UIControlStateNormal];
	[button setTitleColor:[[TGTheme shared] accentColour] forState:UIControlStateNormal];
	return button;
}

- (UIButton *)contactCallButton {
	return _contactCallButton ?: (_contactCallButton = [self contactButton:@"Call" for:TGPartContactCall]);
}

- (UIButton *)contactAddButton {
	return _contactAddButton ?: (_contactAddButton = [self contactButton:@"Add" for:TGPartContactAdd]);
}

/// Album collage container
- (UIView *)collageView {
	if (_collageView)
		return _collageView;
	_collageView = [self make:[[UIView alloc] init] for:TGPartCollage];
	_collageView.clipsToBounds = YES;
	_collageViews = [NSMutableArray arrayWithCapacity:4];
	for (NSInteger i = 0; i < 4; i++) {
		UIImageView *cv = [[UIImageView alloc] init];
		cv.contentMode = UIViewContentModeScaleAspectFill;
		cv.layer.cornerRadius = TGMetricCornerSmall;
		cv.userInteractionEnabled = YES;
		cv.tag = i;
		UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(collageItemTapped:)];
		[cv addGestureRecognizer:tap];
		[_collageViews addObject:cv];
		[_collageView addSubview:cv];
	}
	_collageMoreLabel = [[UILabel alloc] init];
	_collageMoreLabel.textAlignment = NSTextAlignmentCenter;
	_collageMoreLabel.textColor = [[TGTheme shared] onMediaColour];
	_collageMoreLabel.font = TGFontHeader();
	_collageMoreLabel.backgroundColor = [[TGTheme shared] mediaOverlayColour];
	_collageMoreLabel.hidden = YES;
	[_collageView addSubview:_collageMoreLabel];
	return _collageView;
}

- (NSMutableArray *)collageViews {
	[self collageView];
	return _collageViews;
}

- (UILabel *)collageMoreLabel {
	[self collageView];
	return _collageMoreLabel;
}

- (UIView *)homeOf:(NSUInteger)part {
	return part < TGPartSenderAvatar ? self.bubble : self.contentView;
}

- (void)settleHiddenViews {
	for (NSUInteger i = 0; i < TGPartCount; i++) {
		UIView *v = _parts[i];
		if (!v)
			continue;
		UIView *parent = v.superview;
		if (v.hidden) {
			if (parent && parent == [self homeOf:i])
				[v removeFromSuperview];
			continue;
		}
		if (parent)
			continue;   // in its place, or moved by its branch (a round note)
		[self insertPart:i];
	}
}

- (void)ensureInTree:(UIView *)view {
	if (view.superview)
		return;
	for (NSUInteger i = 0; i < TGPartCount; i++)
		if (_parts[i] == view)
			[self insertPart:i];
}

/// Back at its depth: under the next part that is in, else over the last one
/// before it, so views a branch added later stay on top.
- (void)insertPart:(NSUInteger)i {
	UIView *v = _parts[i];
	UIView *home = [self homeOf:i];
	for (NSUInteger j = i + 1; j < TGPartCount; j++)
		if (_parts[j].superview == home) {
			[home insertSubview:v belowSubview:_parts[j]];
			return;
		}
	for (NSUInteger j = i; j-- > 0;)
		if (_parts[j].superview == home) {
			[home insertSubview:v aboveSubview:_parts[j]];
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
	// The parts by their ivars: asked for by name, a part is made.
	for (NSInteger i = 0; i < 4; i++)
		[self.bubble viewWithTag:TGBubbleSlotLayerTag + i].hidden = YES;
	[[self.contentView viewWithTag:TGBubbleStickerEffectTag] removeFromSuperview];
	[self.bubble viewWithTag:TGBubbleHeadingArrowTag].hidden = YES;
	[self.contentView viewWithTag:TGBubbleOutcomeTag].hidden = YES;
	self.cardView.hidden = YES;
	self.veilView.hidden = YES;
	[self stopLoopingVideo];
	[self hideSendRing];
	_icon.hidden = YES;
	_subtitle.hidden = YES;
	_subtitle.text = nil;
	self.sender.hidden = YES;
	self.sender.text = nil;
	self.senderAvatar.hidden = YES;
	self.bubble.layer.borderWidth = 0;
	self.bubble.layer.borderColor = [UIColor clearColor].CGColor;
	self.bubble.backgroundColor = [UIColor clearColor];
	self.bubbleBack.hidden = YES;
	self.bubble.clipsToBounds = NO;
	_checkbox.hidden = YES;
	_disc.hidden = YES;
	_artwork.hidden = YES;
	_artwork.image = nil;
	_wave.hidden = YES;
	self.picture.hidden = YES;
	// Also forgets a rounded copy still being drawn for the last message.
	[TGIcons setRoundedImage:nil inView:self.picture size:CGSizeZero radius:0];
	for (UIImageView *cv in _collageViews)
		[TGIcons setRoundedImage:nil inView:cv size:CGSizeZero radius:0];
	self.body.hidden = YES;
	if ([self.body isKindOfClass:TGRenderedLabel.class]) {
		((TGRenderedLabel *)self.body).renderKey = nil;
		((TGRenderedLabel *)self.body).labelKey = nil;
	}
	self.body.text = nil;
	self.body.attributedText = nil;
	self.body.numberOfLines = 0;
	self.body.textAlignment = NSTextAlignmentLeft;
	self.body.shadowColor = nil;
	self.body.shadowOffset = CGSizeZero;
	_captionLabel.shadowColor = nil;
	_captionLabel.shadowOffset = CGSizeZero;
	_captionLabel.hidden = YES;
	_captionLabel.text = nil;
	_captionLabel.attributedText = nil;
	_captionLabel.numberOfLines = 0;
	_transcriptionLabel.hidden = YES;
	_transcriptionLabel.text = nil;
	_transcriptionLabel.numberOfLines = 0;
	self.time.text = nil;
	self.time.shadowColor = nil;
	self.time.shadowOffset = CGSizeZero;
	self.viewsEye.hidden = YES;
	self.viewsEye.image = nil;
	self.forwardsIcon.hidden = YES;
	self.forwardsIcon.image = nil;
	self.ticks.hidden = YES;
	self.ticks.image = nil;
	_contactCallButton.hidden = YES;
	_contactAddButton.hidden = YES;
	_contactSeparatorH.hidden = YES;
	_contactSeparatorV.hidden = YES;
	self.mediaStamp.hidden = YES;
	self.mediaStamp.text = nil;
	self.stampPlate.hidden = YES;
	self.stampPlate.image = nil;
	self.stampPlate.layer.cornerRadius = TGMetricCornerControl;
	self.picture.opaque = NO;
	_unreadDot.hidden = YES;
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
	_quoteBar.hidden = YES;
	_quote.hidden = YES;
	_quote.text = nil;
	_quoteAuthor.hidden = YES;
	_quoteAuthor.text = nil;
	_linkPreviewBar.hidden = YES;
	_linkPreviewSite.hidden = YES;
	_linkPreviewSite.text = nil;
	_linkPreviewTitle.hidden = YES;
	_linkPreviewTitle.text = nil;
	_linkPreviewDesc.hidden = YES;
	_linkPreviewDesc.text = nil;
	_linkPreviewAction.hidden = YES;
	_linkPreviewAction.text = nil;
	_linkPreviewButton.hidden = YES;
	self.linkPreviewUrl = nil;
	_forwardLabel.hidden = YES;
	_forwardLabel.text = nil;
	_forwardLabel.attributedText = nil;
	_lottie.hidden = YES;
	[_lottie stop];
	[self stopCustomEmojiAnimations];
	[self hideStaticCustomEmojiViewsFromIndex:0];

	_collageView.hidden = YES;
	_collageMoreLabel.hidden = YES;
	for (UIImageView *v in _collageViews) {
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
	[_contactCallButton setTitleColor:[theme accentColour] forState:UIControlStateNormal];
	[_contactAddButton setTitleColor:[theme accentColour] forState:UIControlStateNormal];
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
