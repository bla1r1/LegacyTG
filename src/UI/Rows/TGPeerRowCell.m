//
// TGPeerRowCell.m
//
#import "TGPeerRowCell.h"
#import "TGRows.h"
#import "TGRowCell.h"
#import "TGBadge.h"
#import "TGIcons.h"
#import "TGPeerStore.h"
#import "TGNameWithStatus.h"
#import "TGMessageLayout.h"
#import "TGStyle.h"
#import "TGTheme.h"
#import <math.h>

static void TGPeerRowAppendVerified(NSMutableAttributedString *name, UIFont *font);

@interface TGPeerRowCell ()
@property (nonatomic, strong) UIImageView *faceView;
@property (nonatomic, strong) UIImageView *pinView;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UILabel *trailingLabel;
@property (nonatomic, strong) UIImageView *checkView;
@property (nonatomic, strong) UIImageView *chevronView;
@property (nonatomic, strong) UISwitch *toggleSwitch;
@property (nonatomic, strong) UIButton *infoButton;
@property (nonatomic, copy) void (^infoTapBlock)(void);
@property (nonatomic, strong) TGBadge *badgeView;
@property (nonatomic, strong) NSDictionary *row;
@property (nonatomic, assign) int64_t avatarPeer;
@property (nonatomic, copy) void (^switchToggleBlock)(BOOL);
@property (nonatomic, weak) UITableView *ownerTable;
@end

@implementation TGPeerRowCell

+ (CGFloat)heightForRow:(NSDictionary *)row inTableView:(UITableView *)tableView {
	(void)tableView;
	NSNumber *height = row[TGRowHeight];
	return height ? [height doubleValue] : TGMetricPersonRow;
}

+ (instancetype)cellForTableView:(UITableView *)tableView
							 row:(NSDictionary *)row {
	static NSString *reuse = @"TGPeerRowCell";
	TGPeerRowCell *cell = [tableView dequeueReusableCellWithIdentifier:reuse];
	if (!cell)
		cell = [[TGPeerRowCell alloc] initWithStyle:UITableViewCellStyleDefault
									  reuseIdentifier:reuse];
	[cell configureWithRow:row inTable:tableView];
	return cell;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style
			   reuseIdentifier:(NSString *)reuseIdentifier {
	self = [super initWithStyle:UITableViewCellStyleDefault
				reuseIdentifier:reuseIdentifier];
	if (!self)
		return nil;

	_faceView = [[UIImageView alloc] initWithFrame:CGRectZero];
	_faceView.contentMode = UIViewContentModeScaleAspectFill;
	_faceView.clipsToBounds = YES;
	[self.contentView addSubview:_faceView];

	_nameLabel = [[UILabel alloc] initWithFrame:CGRectZero];
	_nameLabel.font = TGFontRow();
	_nameLabel.backgroundColor = [UIColor clearColor];
	_nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
	_nameLabel.numberOfLines = 1;
	[self.contentView addSubview:_nameLabel];

	_subtitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
	_subtitleLabel.font = TGFontCaption();
	_subtitleLabel.backgroundColor = [UIColor clearColor];
	_subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
	_subtitleLabel.numberOfLines = 1;
	[self.contentView addSubview:_subtitleLabel];

	return self;
}

- (UIImageView *)pinView {
	if (!_pinView) {
		_pinView = [[UIImageView alloc] initWithFrame:CGRectZero];
		_pinView.contentMode = UIViewContentModeScaleAspectFit;
		_pinView.hidden = YES;
		[self.contentView addSubview:_pinView];
	}
	return _pinView;
}

- (UIImageView *)checkView {
	if (!_checkView) {
		_checkView = [[UIImageView alloc] initWithFrame:CGRectZero];
		_checkView.contentMode = UIViewContentModeCenter;
		_checkView.hidden = YES;
		[self.contentView addSubview:_checkView];
	}
	return _checkView;
}

- (UIImageView *)chevronView {
	if (!_chevronView) {
		_chevronView = [[UIImageView alloc] initWithFrame:CGRectZero];
		_chevronView.contentMode = UIViewContentModeCenter;
		_chevronView.hidden = YES;
		[self.contentView addSubview:_chevronView];
	}
	return _chevronView;
}

- (UISwitch *)toggleSwitch {
	if (!_toggleSwitch) {
		_toggleSwitch = [[UISwitch alloc] initWithFrame:CGRectZero];
		_toggleSwitch.hidden = YES;
		[_toggleSwitch addTarget:self action:@selector(toggleChanged:)
				forControlEvents:UIControlEventValueChanged];
		[self.contentView addSubview:_toggleSwitch];
	}
	return _toggleSwitch;
}

- (UIButton *)infoButton {
	if (!_infoButton) {
		_infoButton = [UIButton buttonWithType:UIButtonTypeInfoDark];
		_infoButton.hidden = YES;
		[_infoButton addTarget:self action:@selector(infoTapped:)
			  forControlEvents:UIControlEventTouchUpInside];
		[self.contentView addSubview:_infoButton];
	}
	return _infoButton;
}

- (TGBadge *)badgeView {
	if (!_badgeView) {
		_badgeView = [TGBadge badgeWithCount:0];
		_badgeView.hidden = YES;
		[self.contentView addSubview:_badgeView];
	}
	return _badgeView;
}

- (UILabel *)trailingLabel {
	if (!_trailingLabel) {
		_trailingLabel = [[UILabel alloc] initWithFrame:CGRectZero];
		_trailingLabel.font = TGFontCaption();
		_trailingLabel.textAlignment = NSTextAlignmentRight;
		_trailingLabel.backgroundColor = [UIColor clearColor];
		[self.contentView addSubview:_trailingLabel];
	}
	return _trailingLabel;
}

- (void)prepareForReuse {
	[super prepareForReuse];
	self.row = nil;
	self.ownerTable = nil;
	self.switchToggleBlock = nil;
	self.avatarPeer = 0;
	self.faceView.image = nil;
	if (_pinView) _pinView.hidden = YES;
	if (_checkView) _checkView.hidden = YES;
	if (_chevronView) _chevronView.hidden = YES;
	if (_toggleSwitch) _toggleSwitch.hidden = YES;
	if (_badgeView) _badgeView.hidden = YES;
	if (_infoButton) _infoButton.hidden = YES;
	if (_trailingLabel) _trailingLabel.text = nil;
	self.subtitleLabel.text = nil;
	self.nameLabel.attributedText = nil;
	self.accessoryView = nil;
	self.accessoryType = UITableViewCellAccessoryNone;
	self.selectionStyle = UITableViewCellSelectionStyleDefault;
	[self applyTheme];
}

#pragma mark - configuration

- (void)configureWithRow:(NSDictionary *)row inTable:(UITableView *)tableView {
	self.row = row;
	self.ownerTable = tableView;

	TGTheme *theme = [TGTheme shared];
	[theme styleCell:self];
	self.accessoryView = nil;
	self.accessoryType = UITableViewCellAccessoryNone;
	self.selectionStyle = row[TGRowTap] ? UITableViewCellSelectionStyleDefault
			: UITableViewCellSelectionStyleNone;

	NSString *title = row[TGRowTitle] ?: @"";
	UIColor *titleColour = row[TGRowTitleColour] ?: [theme primaryTextColour];
	int64_t statusEmojiId = [row[TGRowStatusEmojiId] longLongValue];
	NSMutableAttributedString *name = [TGNameWithStatus(title, statusEmojiId,
			TGFontRow(), titleColour) mutableCopy];
	if ([row[TGRowVerified] boolValue])
		TGPeerRowAppendVerified(name, TGFontRow());
	self.nameLabel.attributedText = name;
	self.nameLabel.font = TGFontRow();

	NSString *subtitle = row[TGRowDetail];
	if (![subtitle isKindOfClass:NSString.class])
		subtitle = nil;
	self.subtitleLabel.hidden = (subtitle.length == 0);
	if (subtitle.length) {
		UIColor *subColour = [row[TGRowDetailColour] isKindOfClass:UIColor.class] ? row[TGRowDetailColour]
				: TGPeerRowSubtitleColour([row[TGRowOnline] boolValue], [theme accentColour],
						[theme secondaryTextColour]);
		NSAttributedString *styled = TGEmojiAttributedText(subtitle, self.subtitleLabel.font);
		if (styled) {
			NSMutableAttributedString *mStyled = [styled mutableCopy];
			[mStyled addAttribute:NSForegroundColorAttributeName value:subColour range:NSMakeRange(0, mStyled.length)];
			self.subtitleLabel.attributedText = mStyled;
		} else {
			self.subtitleLabel.text = subtitle;
			self.subtitleLabel.textColor = subColour;
		}
	} else {
		self.subtitleLabel.text = nil;
	}

	BOOL pinned = [row[TGRowPin] boolValue];
	if (pinned) {
		self.pinView.hidden = NO;
		self.pinView.image = [TGIcons glyphNamed:@"pin" colour:[theme secondaryTextColour]
								side:TGMetricLineCaption];
	} else if (_pinView) {
		_pinView.hidden = YES;
		_pinView.image = nil;
	}

	[self configureAccessory:row theme:theme];
	if ([row[TGRowAccessoryTitle] length])
		self.accessoryView = [TGRowCell accessoryButtonForRow:row target:self
				action:@selector(accessoryTapped:)];
	[self configureBadge:row theme:theme];
	[self configureAvatar:row];
	[self setNeedsLayout];
}

- (void)configureAccessory:(NSDictionary *)row theme:(TGTheme *)theme {
	NSString *accessory = row[TGRowAccessory];
	if (_checkView) _checkView.hidden = YES;
	if (_chevronView) _chevronView.hidden = YES;
	if (_toggleSwitch) _toggleSwitch.hidden = YES;
	if (_trailingLabel) _trailingLabel.text = nil;
	self.switchToggleBlock = nil;
	self.infoTapBlock = row[TGRowInfoTap];
	if (self.infoTapBlock != nil) {
		self.infoButton.hidden = NO;
	} else if (_infoButton) {
		_infoButton.hidden = YES;
	}

	BOOL check = [accessory isEqualToString:TGRowAccessoryCheck];
	if (!accessory && row[TGRowChecked] != nil)
		check = YES;
	if (check){
		self.checkView.hidden = NO;
		self.checkView.image = [TGIcons selectionCheckboxSelected:
				[row[TGRowChecked] boolValue]];
		return;
	}
	if ([accessory isEqualToString:TGRowAccessoryDisclosure]){
		self.chevronView.hidden = NO;
		self.chevronView.image = [TGIcons skeuomorphicDisclosureChevron];
		return;
	}
	if ([accessory isEqualToString:TGRowAccessorySwitch]){
		self.toggleSwitch.hidden = NO;
		self.switchToggleBlock = row[TGRowToggle];
		[self.toggleSwitch setOn:[row[TGRowOn] boolValue] animated:NO];
		return;
	}
	if (accessory.length){
		self.trailingLabel.text = accessory;
		self.trailingLabel.textColor = [theme secondaryTextColour];
	}
}

- (void)accessoryTapped:(UIButton *)sender {
	(void)sender;
	void (^tap)(void) = self.row[TGRowAccessoryTap];
	if (tap)
		tap();
}

- (void)infoTapped:(UIButton *)sender {
	(void)sender;
	void (^tap)(void) = self.infoTapBlock;
	if (tap)
		tap();
}

- (void)configureBadge:(NSDictionary *)row theme:(TGTheme *)theme {
	id badge = row[TGRowBadge];
	(void)theme;
	BOOL hasBadge = NO;
	if ([badge isKindOfClass:NSNumber.class]){
		NSInteger count = [badge integerValue];
		if (count > 0) {
			self.badgeView.count = count;
			hasBadge = YES;
		}
	} else if ([badge isKindOfClass:NSString.class] && [badge length]){
		self.badgeView.text = badge;
		hasBadge = YES;
	}
	if (hasBadge) {
		self.badgeView.hidden = NO;
		NSNumber *variant = row[TGRowBadgeVariant];
		self.badgeView.variant = variant
				? (TGBadgeVariant)[variant integerValue]
				: TGBadgeVariantNotification;
	} else if (_badgeView) {
		_badgeView.hidden = YES;
		_badgeView.text = nil;
	}
}

- (void)configureAvatar:(NSDictionary *)row {
	self.faceView.image = nil;
	int64_t peer = [row[TGRowPeerId] longLongValue];
	UIImage *given = row[TGRowAvatarImage];
	if ([given isKindOfClass:UIImage.class]){
		self.avatarPeer = peer;
		[self setFaceImage:given];
		return;
	}

	NSString *title = row[TGRowTitle] ?: @"";
	// A user row says so explicitly; a group or channel is its negative chat
	// id. Both have a picture now, not only the people.
	BOOL wantsPicture = [row[TGRowAvatarUser] boolValue] || peer < 0;
	if (peer != 0 && wantsPicture){
		UIImage *cached = [[TGPeerStore shared]
				cachedAvatarForPeer:peer side:TGMetricListAvatar];
		if (cached){
			self.avatarPeer = peer;
			[self setFaceImage:cached];
			return;
		}
		NSString *initials = [TGIcons initialsForTitle:title];
		self.faceView.image = [TGIcons avatarWithInitials:
				initials.length ? initials : @"?"
				size:TGMetricListAvatar colourId:peer];
		if (self.avatarPeer == peer)
			return;
		self.avatarPeer = peer;

		__weak typeof(self) weakSelf = self;
		__weak UITableView *weakTable = self.ownerTable;
		[[TGPeerStore shared] loadAvatarForPeer:peer
				side:TGMetricListAvatar completion:^(UIImage *image){
			TGPeerRowCell *cell = weakSelf;
			UITableView *table = weakTable;
			if (!image){
				if (cell && cell.avatarPeer == peer)
					cell.avatarPeer = 0;
				return;
			}
			if (!cell || !table || cell.avatarPeer != peer)
				return;
			[cell setFaceImage:image];
			NSIndexPath *path = [table indexPathForCell:cell];
			if (path)
				[table reloadRowsAtIndexPaths:@[path]
							 withRowAnimation:UITableViewRowAnimationNone];
		}];
		return;
	}

	self.avatarPeer = peer;
	NSString *initials = [TGIcons initialsForTitle:title];
	self.faceView.image = [TGIcons avatarWithInitials:
			initials.length ? initials : @"?"
			size:TGMetricListAvatar colourId:peer];
}

- (void)setFaceImage:(UIImage *)image {
	CGSize side = CGSizeMake(TGMetricListAvatar, TGMetricListAvatar);
	self.faceView.image = [TGIcons roundedImage:image size:side
			radius:TGCornerCapsule(TGMetricListAvatar) corners:UIRectCornerAllCorners];
}

- (void)applyTheme {
	if (!self.row)
		return;
	[self configureWithRow:self.row inTable:self.ownerTable];
}

- (void)toggleChanged:(UISwitch *)sender {
	void (^changed)(BOOL) = self.switchToggleBlock;
	if (changed)
		changed(sender.on);
}

#pragma mark - layout

- (void)layoutSubviews {
	[super layoutSubviews];

	CGRect bounds = self.contentView.bounds;
	CGFloat height = bounds.size.height;
	CGFloat left = TGMetricGutter;
	CGFloat avatarSide = TGMetricListAvatar;
	self.faceView.frame = CGRectMake(left, TGCenteredOrigin(height, avatarSide),
			avatarSide, avatarSide);

	CGFloat x = left + avatarSide + TGMetricPadMedium;
	CGFloat right = bounds.size.width - TGMetricPadMedium;
	CGFloat titleX = x;
	if (!self.pinView.hidden){
		self.pinView.frame = CGRectMake(x,
				TGCenteredOrigin(height, TGMetricLineCaption),
				TGMetricLineCaption, TGMetricLineCaption);
		titleX = CGRectGetMaxX(self.pinView.frame) + TGMetricPadSmall;
	}

	CGFloat accessoryWidth = 0;
	if (_checkView && !_checkView.hidden)
		accessoryWidth = MAX(accessoryWidth, TGMetricMenuGlyph);
	if (_chevronView && !_chevronView.hidden)
		accessoryWidth = MAX(accessoryWidth, TGMetricMenuGlyph);
	if (_toggleSwitch && !_toggleSwitch.hidden)
		accessoryWidth = MAX(accessoryWidth, self.toggleSwitch.bounds.size.width);
	CGFloat infoSide = (_infoButton == nil || _infoButton.hidden) ? 0
			: self.infoButton.bounds.size.width;
	CGFloat labelWidth = 0;
	if (_trailingLabel && _trailingLabel.text.length)
		labelWidth = [self.trailingLabel sizeThatFits:
				CGSizeMake(TGMetricCallLabelWidth, TGMetricLineCaption)].width;
	accessoryWidth = MAX(accessoryWidth, TGPeerRowTrailingWidth(labelWidth, infoSide));
	BOOL inlineBadge = [self.row[TGRowBadgeInline] boolValue];
	if (_badgeView && !_badgeView.hidden && !inlineBadge){
		CGSize size = [self.badgeView sizeThatFits:CGSizeZero];
		accessoryWidth = MAX(accessoryWidth, size.width);
	}

	CGFloat textRight = right - (accessoryWidth > 0
			? accessoryWidth + TGMetricPadSmall : 0);
	CGFloat textWidth = MAX(0, textRight - titleX);
	CGFloat nameHeight = TGMetricLineRow;
	BOOL hasSubtitle = !self.subtitleLabel.hidden;
	CGFloat subtitleHeight = hasSubtitle ? TGMetricLineCaption : 0;
	CGFloat gap = hasSubtitle ? TGMetricPadTiny : 0;
	CGFloat total = nameHeight + gap + subtitleHeight;
	CGFloat top = TGCenteredOrigin(height, total);

	self.nameLabel.frame = CGRectMake(titleX, top, textWidth, nameHeight);
	if (hasSubtitle){
		self.subtitleLabel.frame = CGRectMake(x, top + nameHeight + gap,
				textWidth, subtitleHeight);
	}

	if (_checkView && !_checkView.hidden){
		CGFloat side = TGMetricMenuGlyph;
		self.checkView.frame = CGRectMake(right - side,
				TGCenteredOrigin(height, side), side, side);
	}
	if (_chevronView && !_chevronView.hidden){
		CGFloat side = TGMetricMenuGlyph;
		self.chevronView.frame = CGRectMake(right - side,
				TGCenteredOrigin(height, side), side, side);
	}
	if (_toggleSwitch && !_toggleSwitch.hidden){
		CGSize size = self.toggleSwitch.bounds.size;
		self.toggleSwitch.frame = CGRectMake(right - size.width,
				TGCenteredOrigin(height, size.height), size.width, size.height);
	}
	CGFloat labelRight = right;
	if (_infoButton && !_infoButton.hidden){
		CGSize size = self.infoButton.bounds.size;
		self.infoButton.frame = CGRectMake(right - size.width,
				TGCenteredOrigin(height, size.height), size.width, size.height);
		labelRight = right - size.width - TGMetricPadSmall;
	}
	if (_trailingLabel && _trailingLabel.text.length){
		CGSize size = [self.trailingLabel sizeThatFits:
				CGSizeMake(TGMetricCallLabelWidth, TGMetricLineCaption)];
		self.trailingLabel.frame = CGRectMake(labelRight - size.width, top,
				size.width, TGMetricLineCaption);
	}

	if (_badgeView && !_badgeView.hidden){
		CGSize size = [self.badgeView sizeThatFits:CGSizeZero];
		if (inlineBadge){
			CGSize nameSize = [self.nameLabel sizeThatFits:
					CGSizeMake(textWidth, nameHeight)];
			// On the name's own line, before the chevron; a long name gives way.
			CGFloat badgeX = MIN(titleX + ceilf(nameSize.width) + TGMetricPadSmall,
					textRight - size.width);
			self.badgeView.frame = CGRectMake(badgeX,
					top + TGCenteredOrigin(nameHeight, size.height), size.width, size.height);
			CGRect name = self.nameLabel.frame;
			name.size.width = MAX(0, badgeX - TGMetricPadSmall - titleX);
			self.nameLabel.frame = name;
		} else {
			CGFloat badgeY = (_trailingLabel && _trailingLabel.text.length)
					? CGRectGetMaxY(self.trailingLabel.frame) + TGMetricPadTiny
					: TGCenteredOrigin(height, size.height);
			self.badgeView.frame = CGRectMake(right - size.width, badgeY,
					size.width, size.height);
		}
	}
}

- (void)applyDarkSurfaceForRow:(NSDictionary *)row {
	TGTheme *theme = [TGTheme shared];
	if (!row[TGRowTitleColour])
		self.nameLabel.textColor = [theme onMediaColour];
	if (![row[TGRowOnline] boolValue] && !row[TGRowDetailColour])
		self.subtitleLabel.textColor = [theme callSubtitleColour];
}

@end

/// The verified tick follows the name as an attachment, the same way an emoji
/// status does. iOS 6 has no NSTextAttachment, so the name stays readable and
/// the tick is simply absent there.
static void TGPeerRowAppendVerified(NSMutableAttributedString *name, UIFont *font) {
	Class attachmentClass = NSClassFromString(@"NSTextAttachment");
	// iOS 6 has a private NSTextAttachment without -setBounds:, so the name
	// stays readable and the tick is simply absent there.
	if (!attachmentClass || !name ||
		![attachmentClass instancesRespondToSelector:@selector(setBounds:)])
		return;
	UIImage *badge = [TGIcons verifiedBadge];
	if (!badge)
		return;
	id attachment = [[attachmentClass alloc] init];
	if ([attachment respondsToSelector:@selector(setImage:)])
		[attachment setImage:badge];
	if ([attachment respondsToSelector:@selector(setBounds:)]){
		CGFloat side = ceilf(font.lineHeight);
		[attachment setBounds:CGRectMake(TGMetricZero, roundf(font.descender),
				side, side)];
	}
	NSAttributedString *space = [[NSAttributedString alloc] initWithString:@" "
			attributes:@{NSFontAttributeName : font}];
	[name appendAttributedString:space];
	if ([NSAttributedString respondsToSelector:
			@selector(attributedStringWithAttachment:)]){
		NSAttributedString *mark = [NSAttributedString
				attributedStringWithAttachment:attachment];
		if (mark)
			[name appendAttributedString:mark];
	}
}
