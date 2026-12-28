//
// TGMessageResultRowCell.m
//
#import "TGMessageResultRowCell.h"
#import "TGRows.h"
#import "TGIcons.h"
#import "TGStyle.h"
#import "TGTheme.h"
#import "TGTextDraw.h"
#import "TGMediaStore.h"

@interface TGMessageResultRowCell ()
@property (nonatomic, strong) UIImageView *faceView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *textLabelCustom;
@property (nonatomic, strong) UILabel *dateLabel;
@property (nonatomic, strong) UIImageView *pictureView;
@property (nonatomic, strong) NSDictionary *row;
@end

/// Where the text of a row starts and how wide it is.
static CGFloat TGMessageTextWidth(CGFloat width) {
	return MAX(0, width - TGMetricGutter - TGMetricListAvatar - TGDoubled(TGMetricPadMedium));
}

/// The text of a row with TGRowMessageLines; a search hit keeps its one line.
static CGFloat TGMessageTextHeight(NSDictionary *row, CGFloat width) {
	NSInteger lines = [row[TGRowMessageLines] integerValue];
	if (lines <= 1)
		return TGMetricLineCaption;
	UIFont *font = TGFontCaption();
	CGFloat full = TGTextHeight(row[TGRowMessageText], font, TGMessageTextWidth(width));
	return MAX(TGMetricLineCaption, MIN(full, ceilf(font.lineHeight * lines)));
}

static CGFloat TGMessagePictureHeight(NSDictionary *row, CGFloat width) {
	CGFloat ratio = [row[TGRowMessagePictureRatio] doubleValue];
	if (!row[TGRowMessagePicture] || ratio <= 0)
		return 0;
	return MIN(TGMetricNewsPictureMax, floorf(TGMessageTextWidth(width) * ratio));
}

@implementation TGMessageResultRowCell

+ (CGFloat)heightForRow:(NSDictionary *)row inTableView:(UITableView *)tableView {
	CGFloat width = tableView.bounds.size.width;
	CGFloat more = TGMessageTextHeight(row, width) - TGMetricLineCaption;
	CGFloat picture = TGMessagePictureHeight(row, width);
	if (picture > 0)
		more += picture + TGMetricPadMedium;
	return TGMetricPersonRow + more;
}

+ (instancetype)cellForTableView:(UITableView *)tableView
							 row:(NSDictionary *)row {
	static NSString *reuse = @"TGMessageResultRowCell";
	TGMessageResultRowCell *cell =
			[tableView dequeueReusableCellWithIdentifier:reuse];
	if (!cell)
		cell = [[TGMessageResultRowCell alloc] initWithStyle:UITableViewCellStyleDefault
											reuseIdentifier:reuse];
	// A new cell is 320 wide until the table lays it out; the picture is
	// decoded for the width it will have.
	CGRect frame = cell.frame;
	frame.size.width = tableView.bounds.size.width;
	cell.frame = frame;
	[cell configureWithRow:row];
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

	_titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
	_titleLabel.font = TGFontBodyStrong();
	_titleLabel.backgroundColor = [UIColor clearColor];
	_titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
	_titleLabel.numberOfLines = 1;
	[self.contentView addSubview:_titleLabel];

	_dateLabel = [[UILabel alloc] initWithFrame:CGRectZero];
	_dateLabel.font = TGFontCaption();
	_dateLabel.textAlignment = NSTextAlignmentRight;
	_dateLabel.backgroundColor = [UIColor clearColor];
	_dateLabel.lineBreakMode = NSLineBreakByTruncatingTail;
	_dateLabel.numberOfLines = 1;
	[self.contentView addSubview:_dateLabel];

	_textLabelCustom = [[UILabel alloc] initWithFrame:CGRectZero];
	_textLabelCustom.font = TGFontCaption();
	_textLabelCustom.backgroundColor = [UIColor clearColor];
	_textLabelCustom.lineBreakMode = NSLineBreakByTruncatingTail;
	_textLabelCustom.numberOfLines = 1;
	[self.contentView addSubview:_textLabelCustom];

	_pictureView = [[UIImageView alloc] initWithFrame:CGRectZero];
	_pictureView.contentMode = UIViewContentModeScaleAspectFill;
	_pictureView.clipsToBounds = YES;
	_pictureView.hidden = YES;
	[self.contentView addSubview:_pictureView];

	[self applyTheme];
	return self;
}

- (void)prepareForReuse {
	[super prepareForReuse];
	self.row = nil;
	self.faceView.image = nil;
	self.titleLabel.text = nil;
	self.dateLabel.text = nil;
	self.textLabelCustom.text = nil;
	self.pictureView.image = nil;
	[self applyTheme];
}

- (void)configureWithRow:(NSDictionary *)row {
	self.row = row;
	TGTheme *theme = [TGTheme shared];
	[theme styleCell:self];
	self.accessoryType = UITableViewCellAccessoryNone;
	self.accessoryView = nil;
	self.selectionStyle = row[TGRowTap] ? UITableViewCellSelectionStyleDefault
			: UITableViewCellSelectionStyleNone;

	NSString *title = row[TGRowTitle] ?: @"";
	NSString *text = row[TGRowMessageText] ?: @"";
	NSString *date = row[TGRowMessageDate] ?: @"";
	self.titleLabel.text = title;
	self.textLabelCustom.text = text;
	self.dateLabel.text = date;
	self.textLabelCustom.numberOfLines = MAX(1, [row[TGRowMessageLines] integerValue]);
	[self loadPicture:row];

	UIImage *given = row[TGRowAvatarImage];
	if ([given isKindOfClass:UIImage.class]){
		self.faceView.image = [TGIcons roundedImage:given
				size:CGSizeMake(TGMetricListAvatar, TGMetricListAvatar)
				radius:TGCornerCapsule(TGMetricListAvatar)
				corners:UIRectCornerAllCorners];
	} else {
		int64_t peer = [row[TGRowPeerId] longLongValue];
		NSString *initials = [TGIcons initialsForTitle:title];
		self.faceView.image = [TGIcons avatarWithInitials:
				initials.length ? initials : @"?"
				size:TGMetricListAvatar colourId:peer];
	}
	[self applyTheme];
	[self setNeedsLayout];
}

/// The picture is held only while its row is on screen: thirty decoded posts
/// would be 30 MB on a phone with 256.
- (void)loadPicture:(NSDictionary *)row {
	NSNumber *fileId = row[TGRowMessagePicture];
	self.pictureView.hidden = (fileId == nil);
	self.pictureView.image = nil;
	if (!fileId)
		return;
	CGFloat width = TGMessageTextWidth(self.bounds.size.width);
	CGSize box = CGSizeMake(width, TGMessagePictureHeight(row, self.bounds.size.width));
	CGFloat scale = [UIScreen mainScreen].scale;
	__weak typeof(self) weakSelf = self;
	[[TGMediaStore shared] downloadFile:fileId.integerValue completion:^(NSString *path){
		if (!path.length || ![weakSelf.row[TGRowMessagePicture] isEqual:fileId])
			return;
		dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
			UIImage *image = [TGIcons decodedImageAtPath:path fittingSize:box fill:YES scale:scale];
			dispatch_async(dispatch_get_main_queue(), ^{
				if ([weakSelf.row[TGRowMessagePicture] isEqual:fileId])
					weakSelf.pictureView.image = image;
			});
		});
	}];
}

- (void)applyTheme {
	TGTheme *theme = [TGTheme shared];
	self.backgroundColor = [theme cardBackgroundColour];
	self.contentView.backgroundColor = [theme cardBackgroundColour];
	self.titleLabel.textColor = [theme primaryTextColour];
	self.textLabelCustom.textColor = [theme secondaryTextColour];
	self.dateLabel.textColor = [theme secondaryTextColour];
	self.pictureView.backgroundColor = [theme groupedBackgroundColour];
}

- (void)layoutSubviews {
	[super layoutSubviews];

	CGRect bounds = self.contentView.bounds;
	// The name, the date and the picture of the channel keep their places at
	// the top of a taller row.
	CGFloat height = MIN(bounds.size.height, TGMetricPersonRow);
	CGFloat left = TGMetricGutter;
	CGFloat avatarSide = TGMetricListAvatar;
	self.faceView.frame = CGRectMake(left, TGCenteredOrigin(height, avatarSide),
			avatarSide, avatarSide);

	CGFloat x = left + avatarSide + TGMetricPadMedium;
	CGFloat right = bounds.size.width - TGMetricPadMedium;
	CGFloat dateWidth = 0;
	if (self.dateLabel.text.length){
		CGSize size = [self.dateLabel sizeThatFits:
				CGSizeMake(TGMetricCallLabelWidth, TGMetricLineCaption)];
		dateWidth = ceilf(size.width);
		self.dateLabel.frame = CGRectMake(right - dateWidth,
				TGCenteredOrigin(height, TGMetricLineRow),
				dateWidth, TGMetricLineCaption);
	} else {
		self.dateLabel.frame = CGRectZero;
	}

	CGFloat titleRight = right - (dateWidth > 0
			? dateWidth + TGMetricPadSmall : 0);
	CGFloat titleWidth = MAX(0, titleRight - x);
	CGFloat total = TGMetricLineRow + TGMetricPadTiny + TGMetricLineCaption;
	CGFloat top = TGCenteredOrigin(height, total);
	self.titleLabel.frame = CGRectMake(x, top, titleWidth, TGMetricLineRow);
	self.textLabelCustom.frame = CGRectMake(x, top + TGMetricLineRow +
			TGMetricPadTiny, MAX(0, right - x),
			TGMessageTextHeight(self.row, bounds.size.width));
	if (!self.pictureView.hidden)
		self.pictureView.frame = CGRectMake(x,
				CGRectGetMaxY(self.textLabelCustom.frame) + TGMetricPadSmall,
				MAX(0, right - x), TGMessagePictureHeight(self.row, bounds.size.width));
}

@end
