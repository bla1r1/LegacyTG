#import "TGMessageCardView.h"
#import "TGNameWithStatus.h"
#import "TGStyle.h"
#import "TGTheme.h"
#import "TGMediaStore.h"
#import "TGPeerStore.h"
#import "TGIcons.h"
#import "TGLottieView.h"
#import "TGCapabilities.h"
#import "UIImage+WebP.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

static const size_t kCardBitsPerComponent = 8;
static const size_t kCardBytesPerPixel = 4;
static const NSUInteger kCardLineViewsCount = 6;

@interface TGMessageCardView ()
@property (nonatomic, strong) TGMessageCard *card;
@property (nonatomic, strong) UIImageView *picture;
@property (nonatomic, strong) TGLottieView *lottieView;
@property (nonatomic, strong) UILabel *kicker;
@property (nonatomic, strong) UILabel *title;
@property (nonatomic, strong) NSArray *lineLabels;
@property (nonatomic, strong) UIButton *button;
@property (nonatomic, strong) NSArray *chips;
@property (nonatomic, strong) UITapGestureRecognizer *cardTap;
@end

@implementation TGMessageCardView

- (instancetype)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (self) {
		self.backgroundColor = [UIColor clearColor];

		// Picture
		_picture = [[UIImageView alloc] initWithFrame:CGRectZero];
		_picture.contentMode = UIViewContentModeScaleAspectFill;
		_picture.clipsToBounds = YES;
		[self addSubview:_picture];

		_lottieView = [[TGLottieView alloc] initWithFrame:CGRectZero];
		_lottieView.clipsToBounds = YES;
		_lottieView.hidden = YES;
		[self addSubview:_lottieView];

		// Kicker
		_kicker = [[UILabel alloc] initWithFrame:CGRectZero];
		_kicker.font = TGFontCaptionStrong();
		_kicker.textColor = [[TGTheme shared] accentColour];
		_kicker.backgroundColor = [UIColor clearColor];
		[self addSubview:_kicker];

		// Title
		_title = [[UILabel alloc] initWithFrame:CGRectZero];
		_title.font = TGFontBodyStrong();
		_title.textColor = [[TGTheme shared] primaryTextColour];
		_title.numberOfLines = 2;
		_title.lineBreakMode = NSLineBreakByTruncatingTail;
		_title.backgroundColor = [UIColor clearColor];
		[self addSubview:_title];

		// The line labels
		NSMutableArray *lines = [NSMutableArray arrayWithCapacity:kCardLineViewsCount];
		for (NSUInteger i = 0; i < kCardLineViewsCount; i++) {
			UILabel *lineLabel = [[UILabel alloc] initWithFrame:CGRectZero];
			lineLabel.font = TGFontSubhead();
			lineLabel.textColor = [[TGTheme shared] secondaryTextColour];
			lineLabel.numberOfLines = 2;
			lineLabel.lineBreakMode = NSLineBreakByTruncatingTail;
			lineLabel.backgroundColor = [UIColor clearColor];
			[self addSubview:lineLabel];
			[lines addObject:lineLabel];
		}
		_lineLabels = lines;

		// Action button
		_button = [UIButton buttonWithType:UIButtonTypeCustom];
		_button.titleLabel.font = TGFontBodyStrong();
		[_button setTitleColor:[[TGTheme shared] accentColour] forState:UIControlStateNormal];
		_button.layer.borderWidth = TGMetricBorderWidth;
		_button.layer.borderColor = [[TGTheme shared] accentColour].CGColor;
		_button.layer.cornerRadius = TGMetricCornerControl;
		_button.backgroundColor = [UIColor clearColor];
		[_button addTarget:self action:@selector(actionButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
		[self addSubview:_button];

		// A card with no button acts on a tap anywhere (a forwarded story).
		_cardTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(cardTapped:)];
		[self addGestureRecognizer:_cardTap];
	}
	return self;
}

- (void)cardTapped:(UITapGestureRecognizer *)tap {
	if (!self.card.buttonTitle.length && self.card.action != TGMessageCardActionNone && self.onAction)
		self.onAction(self.card);
}

- (void)actionButtonTapped:(id)sender {
	if (self.onAction) {
		self.onAction(self.card);
	}
}

/// A giveaway's channels or its winners, each opening its chat.
- (void)showChipsOf:(TGMessageCard *)card {
	[self.chips makeObjectsPerformSelector:@selector(removeFromSuperview)];
	NSMutableArray *chips = [NSMutableArray array];
	TGTheme *theme = [TGTheme shared];
	for (NSNumber *peerId in card.chipIds) {
		UIButton *chip = [UIButton buttonWithType:UIButtonTypeCustom];
		chip.tag = (NSInteger)chips.count;
		chip.titleLabel.font = TGFontMeta();
		chip.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		chip.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
		CGFloat inset = TGHalf(TGMetricCardChip - TGMetricCardChipPicture);
		chip.contentEdgeInsets = UIEdgeInsetsMake(0, inset, 0, TGMetricPad);
		chip.titleEdgeInsets = UIEdgeInsetsMake(0, inset, 0, -inset);
		chip.backgroundColor = [theme bubbleSeparatorColour:self.mine];
		chip.layer.cornerRadius = TGCornerCapsule(TGMetricCardChip);
		[chip setTitleColor:[theme bubbleAccentColour:self.mine] forState:UIControlStateNormal];
		[chip addTarget:self action:@selector(chipTapped:) forControlEvents:UIControlEventTouchUpInside];
		int64_t peer = peerId.longLongValue;
		TGPeer *known = [[TGPeerStore shared] peerForId:peer];
		[chip setTitle:known.title ?: @"" forState:UIControlStateNormal];
		[chip setImage:[TGIcons avatarWithInitials:known.initials ?: @"" size:TGMetricCardChipPicture colourId:peer]
			  forState:UIControlStateNormal];
		__weak UIButton *weakChip = chip;
		if (!known.title.length)
			[[TGPeerStore shared] refreshPeerForId:peer completion:^(TGPeer *fresh){
				[weakChip setTitle:fresh.title ?: @"" forState:UIControlStateNormal];
			}];
		[[TGPeerStore shared] loadAvatarForPeer:peer side:TGMetricCardChipPicture completion:^(UIImage *image){
			if (image)
				[weakChip setImage:image forState:UIControlStateNormal];
		}];
		[self addSubview:chip];
		[chips addObject:chip];
	}
	self.chips = chips;
}

- (void)chipTapped:(UIButton *)chip {
	TGMessageCard *target = [[TGMessageCard alloc] init];
	target.title = [chip titleForState:UIControlStateNormal];
	target.action = TGMessageCardActionOpenChat;
	target.actionTargetId = [self.card.chipIds[(NSUInteger)chip.tag] longLongValue];
	if (self.onAction)
		self.onAction(target);
}

- (void)applyCardLayout {
	TGMessageCard *card = self.card;
	if (!card) {
		self.picture.hidden = YES;
		self.lottieView.hidden = YES;
		self.kicker.hidden = YES;
		self.title.hidden = YES;
		for (UILabel *lineLabel in self.lineLabels) {
			lineLabel.hidden = YES;
		}
		self.button.hidden = YES;
		[self showChipsOf:nil];
		return;
	}

	CGFloat width = self.bounds.size.width;
	TGMessageCardFrames frames = TGMessageCardLayout(card, width);

	// Picture
	self.picture.frame = frames.image;
	self.picture.hidden = CGRectIsEmpty(frames.image);
	self.lottieView.frame = frames.image;
	if (CGRectIsEmpty(frames.image) || card.stickerFileId <= 0)
		self.lottieView.hidden = YES;

	// Kicker
	self.kicker.frame = frames.kicker;
	self.kicker.hidden = CGRectIsEmpty(frames.kicker);
	self.kicker.text = card.kicker ?: @"";

	// Title
	self.title.frame = frames.title;
	self.title.hidden = CGRectIsEmpty(frames.title);
	if (card.titleStatusEmojiId != 0) {
		self.title.attributedText = TGNameWithStatus(card.title ?: @"", card.titleStatusEmojiId, self.title.font, [[TGTheme shared] primaryTextColour]);
	} else {
		self.title.text = card.title ?: @"";
	}

	// Lines
	NSUInteger lineCount = [card.lines isKindOfClass:NSArray.class] ? card.lines.count : 0;
	for (NSUInteger i = 0; i < kCardLineViewsCount; i++) {
		UILabel *lineLabel = self.lineLabels[i];
		lineLabel.frame = frames.lines[i];
		lineLabel.hidden = CGRectIsEmpty(frames.lines[i]);
		if (i < lineCount && [card.lines[i] isKindOfClass:NSString.class]) {
			lineLabel.text = card.lines[i];
		} else {
			lineLabel.text = @"";
		}
	}

	[self.chips enumerateObjectsUsingBlock:^(UIButton *chip, NSUInteger i, BOOL *stop){
		chip.frame = TGMessageCardChipFrame(i, self.chips.count, frames.chips);
	}];
	self.cardTap.enabled = !card.buttonTitle.length && card.action != TGMessageCardActionNone;

	// Button
	self.button.frame = frames.button;
	self.button.hidden = CGRectIsEmpty(frames.button);
	[self.button setTitle:(card.buttonTitle ?: @"") forState:UIControlStateNormal];
}

- (void)layoutSubviews {
	[super layoutSubviews];
	[self applyCardLayout];
}

- (void)applyColoursForPlate:(BOOL)plate {
	TGTheme *theme = [TGTheme shared];
	NSTextAlignment align = plate ? NSTextAlignmentCenter : NSTextAlignmentLeft;
	self.title.textAlignment = align;
	self.title.numberOfLines = plate ? 0 : 2;
	for (UILabel *line in self.lineLabels){
		line.textAlignment = align;
		line.numberOfLines = plate ? 0 : 2;
	}
	// The plate's round picture is baked into the bitmap; until it comes
	// the place is a disc of the plate's own colour (a radius on a layer
	// that does not clip costs no offscreen pass).
	self.picture.clipsToBounds = !plate;
	self.picture.layer.cornerRadius = plate ? TGCornerCapsule(TGMetricServiceCardPicture) : TGMetricZero;
	if (plate){
		UIColor *text = [theme serviceTextColour];
		self.title.textColor = text;
		for (UILabel *line in self.lineLabels)
			line.textColor = text;
		self.picture.backgroundColor = [theme serviceBubbleColour];
		[self.button setTitleColor:text forState:UIControlStateNormal];
		self.button.backgroundColor = [theme serviceBubbleColour];
		self.button.layer.borderWidth = TGMetricBorderNone;
		self.button.layer.cornerRadius = TGCornerCapsule(TGMetricServiceCardButton);
		return;
	}
	self.picture.backgroundColor = [UIColor clearColor];
	self.button.backgroundColor = [UIColor clearColor];
	self.button.layer.borderWidth = TGMetricBorderWidth;
	self.button.layer.cornerRadius = TGMetricCornerControl;
	UIColor *accent = [theme bubbleAccentColour:self.mine];
	self.kicker.textColor = accent;
	self.title.textColor = self.mine ? [theme bubbleMineTextColour] : [theme bubbleTheirsTextColour];
	for (UILabel *line in self.lineLabels)
		line.textColor = [theme bubbleSecondaryColour:self.mine];
	[self.button setTitleColor:accent forState:UIControlStateNormal];
	self.button.layer.borderColor = accent.CGColor;
}

- (void)showCard:(TGMessageCard *)card {
	[self applyColoursForPlate:card.plate];
	if (card.centred) {
		self.title.textAlignment = NSTextAlignmentCenter;
		self.title.numberOfLines = 0;
		for (UILabel *line in self.lineLabels){
			line.textAlignment = NSTextAlignmentCenter;
			line.numberOfLines = 0;
		}
	}
	// A gift's sticker stands on the plate itself, as official's does.
	if (card.plate && !card.imageIsRound)
		self.picture.backgroundColor = [UIColor clearColor];
	if (card.imageColour >= 0)
		self.picture.backgroundColor = TGColourFromRGB((uint32_t)card.imageColour);
	// A row rebuilds its card on every reload; the same file already drawn
	// stays, or each reload would blank and re-decode the picture.
	BOOL samePicture = card && self.card && card.imageFileId == self.card.imageFileId &&
			card.stickerFileId == self.card.stickerFileId &&
			card.imageIsRound == self.card.imageIsRound && (self.picture.image || self.lottieView.loaded);
	if (card.chipIds.count ? ![card.chipIds isEqual:self.card.chipIds] : self.chips.count > 0)
		[self showChipsOf:card];
	self.card = card;
	[self applyCardLayout];

	if (!card || (card.imageFileId <= 0 && card.stickerFileId <= 0)) {
		self.picture.image = nil;
		[self.lottieView stop];
		self.lottieView.hidden = YES;
		return;
	}
	if (samePicture)
		return;

	self.picture.image = nil;
	[self.lottieView stop];
	self.lottieView.hidden = YES;

	if (card.stickerFileId > 0) {
		int64_t stickerId = card.stickerFileId;
		__weak typeof(self) weakSelf = self;
		TGMessageCard *stickerCard = card;
		[[TGMediaStore shared] downloadFile:(NSInteger)stickerId completion:^(NSString *path) {
			if (!path.length) return;
			dispatch_async(dispatch_get_main_queue(), ^{
				TGMessageCardView *me = weakSelf;
				if (!me || me.card != stickerCard) return;
				BOOL canPlay = [TGCapabilities canPlayAnimatedStickers] && [TGCapabilities animatedStickersWanted];
				me.lottieView.onStickerReady = ^{
					TGMessageCardView *inner = weakSelf;
					if (!inner || inner.card != stickerCard) return;
					inner.lottieView.hidden = NO;
					if (canPlay)
						[inner.lottieView play];
					else
						[inner.lottieView stop];
				};
				if ([me.lottieView loadStickerFile:path]) {
					me.lottieView.hidden = NO;
					if (canPlay)
						[me.lottieView play];
					else
						[me.lottieView stop];
				}
			});
		}];
	}

	if (card.imageFileId <= 0)
		return;

	int64_t fileId = card.imageFileId;
	__weak typeof(self) weakSelf = self;
	TGMessageCard *thatCard = card;
	BOOL isRound = card.imageIsRound;
	CGFloat picSide = self.picture.frame.size.width;
	CGFloat screenScale = [UIScreen mainScreen].scale;

	[[TGMediaStore shared] downloadFile:(NSInteger)fileId completion:^(NSString *path) {
		if (!path || path.length == 0) {
			return;
		}

		dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
			NSData *data = [NSData dataWithContentsOfFile:path];
			if (!data || data.length < 2) {
				return;
			}

			const unsigned char *bytes = (const unsigned char *)data.bytes;
			UIImage *image = nil;
			if (data.length >= 4 && bytes[0] == 'R' && bytes[1] == 'I' && bytes[2] == 'F' && bytes[3] == 'F') {
				image = [UIImage convertFromWebP:path compressedData:NULL error:NULL];
			} else if (bytes[0] == 0x1F && bytes[1] == 0x8B) {
				// Gzip indicates an animated sticker, which cannot be displayed in a static card.
				return;
			} else {
				image = [UIImage imageWithData:data];
			}

			if (!image) {
				return;
			}

			if (isRound) {
				CGFloat scale = screenScale > 0.0f ? screenScale : 1.0f;
				CGFloat sidePt = picSide > 0.0f ? picSide : TGMetricPersonRow;
				size_t px = (size_t)ceil(sidePt * scale);
				if (px > 0 && image.CGImage) {
					CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
					CGContextRef ctx = CGBitmapContextCreate(NULL,
															 px,
															 px,
															 kCardBitsPerComponent,
															 kCardBytesPerPixel * px,
															 colorSpace,
															 (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
					CGColorSpaceRelease(colorSpace);
					if (ctx) {
						CGRect rect = CGRectMake(0, 0, px, px);
						CGContextAddEllipseInRect(ctx, rect);
						CGContextClip(ctx);
						// A bitmap context already draws a CGImage upright; flipping
						// here would turn every face upside down.

						CGFloat imgW = (CGFloat)CGImageGetWidth(image.CGImage);
						CGFloat imgH = (CGFloat)CGImageGetHeight(image.CGImage);
						CGRect drawRect = rect;
						if (imgW > 0.0f && imgH > 0.0f) {
							if (imgW > imgH) {
								CGFloat scaledW = (imgW / imgH) * px;
								drawRect = CGRectMake(TGHalf(px - scaledW), 0, scaledW, px);
							} else if (imgH > imgW) {
								CGFloat scaledH = (imgH / imgW) * px;
								drawRect = CGRectMake(0, TGHalf(px - scaledH), px, scaledH);
							}
						}
						CGContextDrawImage(ctx, drawRect, image.CGImage);

						CGImageRef roundImageRef = CGBitmapContextCreateImage(ctx);
						if (roundImageRef) {
							image = [UIImage imageWithCGImage:roundImageRef scale:scale orientation:UIImageOrientationUp];
							CGImageRelease(roundImageRef);
						}
						CGContextRelease(ctx);
					}
				}
			}

			dispatch_async(dispatch_get_main_queue(), ^{
				__strong typeof(weakSelf) strongSelf = weakSelf;
				if (strongSelf && strongSelf.card == thatCard) {
					strongSelf.picture.image = image;
				}
			});
		});
	}];
}

@end
