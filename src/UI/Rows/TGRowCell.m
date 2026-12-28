//
// TGRowCell.m
//
#import "TGRowCell.h"
#import "TGRowGeometry.h"
#import "TGRows.h"
#import "TGTheme.h"
#import "TGStyle.h"
#import "TGIcons.h"
#import "TGLocalization.h"

@interface TGRowCell ()
@property (nonatomic, strong) NSDictionary *row;
@property (nonatomic, assign) NSInteger rowIndex;
@property (nonatomic, assign) NSInteger totalRows;
@property (nonatomic, copy) void (^switchToggleBlock)(BOOL on);
@property (nonatomic, copy) void (^accessoryTapBlock)(void);
@property (nonatomic, strong) UISwitch *toggleSwitch;
/// The table's style, known at dequeue: R6 picks the title font by it.
@property (nonatomic, assign) BOOL inCard;
@end

void TGRowCellStandOnPage(UITableViewCell *cell) {
	UIView *clear = [[UIView alloc] initWithFrame:CGRectZero];
	clear.backgroundColor = [UIColor clearColor];
	cell.backgroundView = clear;
	cell.backgroundColor = [UIColor clearColor];
	cell.contentView.backgroundColor = [UIColor clearColor];
	cell.selectionStyle = UITableViewCellSelectionStyleNone;
}

@implementation TGRowCell

+ (BOOL)isSubtitleRow:(NSDictionary *)row {
	NSString *kind = row[TGRowKind] ?: TGKindPlain;
	return [row[TGRowSubtitle] boolValue] ||
			[kind isEqualToString:TGKindToggleInfo];
}

+ (NSString *)reuseIdentifierForRow:(NSDictionary *)row {
	NSString *kind = row[TGRowKind] ?: TGKindPlain;
	if ([kind isEqualToString:TGKindToggleInfo])
		return @"TGRowCellToggleInfo";
	if ([row[TGRowSubtitle] boolValue])
		return @"TGRowCellSubtitle";
	if ([kind isEqualToString:TGKindPlain])
		return @"TGRowCellPlain";
	return [@"TGRowCell-" stringByAppendingString:kind];
}

+ (CGFloat)heightForRow:(NSDictionary *)row inTableView:(UITableView *)tableView {
	NSString *kind = row[TGRowKind];
	if ([kind isEqualToString:TGKindPeerRow]){
		NSNumber *height = row[TGRowHeight];
		return height ? [height doubleValue] : TGMetricPersonRow;
	}
	NSNumber *height = row[TGRowHeight];
	if (height)
		return [height doubleValue];
	if ([kind isEqualToString:TGKindToggleInfo]){
		// The detail is the row's second line and wraps in Russian, so both
		// labels are measured: the switch and the icon take their own width
		// out of the text column, which the old fixed 30 + detail formula did
		// not account for.
		CGFloat width = TGRowsToggleInfoTextWidth(tableView.bounds.size.width,
				tableView.style == UITableViewStyleGrouped,
				NSFoundationVersionNumber <= NSFoundationVersionNumber_iOS_6_1,
				row[TGRowIcon] != nil);
		CGSize title = [TGLocalized(row[TGRowTitle] ?: @"")
				sizeWithFont:[self toggleInfoTitleFontInCard:
						tableView.style == UITableViewStyleGrouped]
				constrainedToSize:CGSizeMake(width, TGMetricImageMax)
				lineBreakMode:NSLineBreakByWordWrapping];
		CGSize detail = [TGLocalized(row[TGRowDetail] ?: @"")
				sizeWithFont:TGFontCaption()
				constrainedToSize:CGSizeMake(width, TGMetricImageMax)
				lineBreakMode:NSLineBreakByWordWrapping];
		return TGRowsToggleInfoHeight(title.height, detail.height);
	}
	if ([kind isEqualToString:TGKindEmptyPane])
		return TGDoubled(TGMetricRow);
	if (row[TGRowTitleLines]){
		CGFloat width = tableView.bounds.size.width - TGMetricPadLarge -
				TGMetricRowAccessoryRoom;
		if (width <= 0)
			width = TGMetricScreenWidth - TGMetricPadLarge -
					TGMetricRowAccessoryRoom;
		CGSize title = [TGLocalized(row[TGRowTitle] ?: @"")
				sizeWithFont:TGFontBody()
				constrainedToSize:CGSizeMake(width, CGFLOAT_MAX)
				lineBreakMode:NSLineBreakByWordWrapping];
		CGFloat total = ceilf(title.height) + TGDoubled(TGMetricPadMedium);
		NSString *detail = row[TGRowDetail];
		if ([detail isKindOfClass:NSString.class] && detail.length){
			CGSize sub = [TGLocalized(detail) sizeWithFont:TGFontCaption()
					constrainedToSize:CGSizeMake(width, CGFLOAT_MAX)
					lineBreakMode:NSLineBreakByWordWrapping];
			total += ceilf(sub.height);
		}
		return MAX(TGMetricRow, total);
	}
	return TGMetricRow;
}

/// R6: a card row's title is the system cell font, the same as the rows
/// around it; a white list row keeps TGFontRow.
+ (UIFont *)toggleInfoTitleFontInCard:(BOOL)inCard {
	if (TGRowTitleFontRole(inCard) == TGRowFontCard){
		// iOS 6 leaves a cell's bold font at size 0 until a table lays the
		// cell out: the height pass measured the title as 0 pt tall and the
		// row came out a whole line short, its note under the next row.
		UIFont *font = [TGTheme systemCellOfStyle:UITableViewCellStyleSubtitle].textLabel.font;
		return font.pointSize > 0 ? font : TGFontRowStrong();
	}
	return TGFontRow();
}

+ (instancetype)cellForTableView:(UITableView *)tableView
							 row:(NSDictionary *)row
					   rowIndex:(NSInteger)rowIndex
					   totalRows:(NSInteger)totalRows {
	NSString *reuse = [self reuseIdentifierForRow:row];
	TGRowCell *cell = [tableView dequeueReusableCellWithIdentifier:reuse];
	if (!cell){
		UITableViewCellStyle style = [self isSubtitleRow:row]
				? UITableViewCellStyleSubtitle : UITableViewCellStyleValue1;
		cell = [[TGRowCell alloc] initWithStyle:style reuseIdentifier:reuse];
	}
	cell.inCard = tableView.style == UITableViewStyleGrouped;
	[cell configureWithRow:row rowIndex:rowIndex totalRows:totalRows];
	// Every screen wants its colour, raw text and accessory keys honoured;
	// four screens overrode cellForRow just to call this.
	[cell applyAppendedOptions:row];
	return cell;
}

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuse {
	self = [super initWithStyle:style reuseIdentifier:reuse];
	if (self)
		[self applyTheme];
	return self;
}

- (void)prepareForReuse {
	[super prepareForReuse];
	self.switchToggleBlock = nil;
	self.accessoryTapBlock = nil;
	self.accessoryView = nil;
	self.accessoryType = UITableViewCellAccessoryNone;
	self.imageView.image = nil;
	self.selectionStyle = UITableViewCellSelectionStyleDefault;
	self.row = nil;
	[self applyTheme];
}

- (void)configureWithRow:(NSDictionary *)row
				rowIndex:(NSInteger)rowIndex
			   totalRows:(NSInteger)totalRows {
	self.row = row;
	self.rowIndex = rowIndex;
	self.totalRows = totalRows;

	TGTheme *theme = [TGTheme shared];
	NSString *kind = row[TGRowKind] ?: TGKindPlain;
	BOOL subtitle = [self.class isSubtitleRow:row];
	UITableViewCellStyle style = subtitle ? UITableViewCellStyleSubtitle
			: UITableViewCellStyleValue1;

	self.accessoryType = UITableViewCellAccessoryNone;
	self.accessoryView = nil;
	self.accessoryTapBlock = nil;
	self.imageView.image = nil;
	self.selectionStyle = UITableViewCellSelectionStyleDefault;
	self.textLabel.textAlignment = NSTextAlignmentLeft;
	NSInteger detailLines = [row[TGRowDetailLines] integerValue];
	self.detailTextLabel.numberOfLines = detailLines > 0 ? detailLines : 1;
	NSNumber *titleLines = row[TGRowTitleLines];
	self.textLabel.numberOfLines = titleLines ? [titleLines integerValue] : 1;
	self.textLabel.lineBreakMode = titleLines &&
			[titleLines integerValue] != 1
			? NSLineBreakByWordWrapping : NSLineBreakByTruncatingTail;
	[theme styleGroupedCell:self forRow:rowIndex totalRows:totalRows];

	self.textLabel.text = TGLocalized(row[TGRowTitle]);
	self.detailTextLabel.text = TGLocalized(row[TGRowDetail]);
	UITableViewCell *system = [TGTheme systemCellOfStyle:style];
	self.textLabel.font = system.textLabel.font;
	self.detailTextLabel.font = system.detailTextLabel.font;
	if ([theme isDark]){
		self.textLabel.textColor = [theme primaryTextColour];
		self.detailTextLabel.textColor = [theme cellDetailColour];
	} else {
		self.textLabel.textColor = system.textLabel.textColor;
		self.detailTextLabel.textColor = system.detailTextLabel.textColor;
	}
	if ([kind isEqualToString:TGKindDestructive])
		self.textLabel.textColor = [theme destructiveColour];

	if (row[TGRowIcon])
		self.imageView.image = [TGIcons settingsIconNamed:row[TGRowIcon]
												   color:row[TGRowColour]];
	else if (row[TGRowAvatarImage])
		self.imageView.image = row[TGRowAvatarImage];

	if ([kind isEqualToString:TGKindToggle]){
		self.switchToggleBlock = row[TGRowToggle];
		self.toggleSwitch.enabled = row[TGRowEnabled]
				? [row[TGRowEnabled] boolValue] : YES;
		[self.toggleSwitch setOn:[row[TGRowOn] boolValue] animated:NO];
		self.accessoryView = self.toggleSwitch;
		self.selectionStyle = UITableViewCellSelectionStyleNone;
	} else if ([kind isEqualToString:TGKindCheck]){
		self.accessoryType = [row[TGRowChecked] boolValue]
				? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
	} else if ([kind isEqualToString:TGKindDisclosure]){
		if ([row[TGRowOpens] boolValue])
			self.accessoryView = [[UIImageView alloc] initWithImage:
					[TGIcons skeuomorphicDisclosureChevron]];
		else
			self.accessoryView = nil;
		self.accessoryType = UITableViewCellAccessoryNone;
	} else if ([kind isEqualToString:TGKindAction]){
		self.textLabel.textColor = [theme accentColour];
		self.textLabel.textAlignment = NSTextAlignmentCenter;
	} else if ([kind isEqualToString:TGKindAdd]){
		// R9: the + sits in the icon column, the title follows it in the
		// accent colour, left aligned like the rows below it. Plain lists keep
		// TGFontRow (R6) so action rows match the contact names beneath them.
		if (!self.inCard)
			self.textLabel.font = TGFontRow();
		self.textLabel.textColor = [theme accentColour];
		NSString *glyph = row[TGRowAddGlyph];
		self.imageView.image = [TGIcons glyphNamed:glyph.length ? glyph : @"plus"
				colour:[theme accentColour] side:TGMetricRowIconSide];
	} else if ([kind isEqualToString:TGKindEmptyPane]){
		self.textLabel.font = TGFontBody();
		self.textLabel.textColor = [theme secondaryTextColour];
		self.textLabel.textAlignment = NSTextAlignmentCenter;
		self.textLabel.numberOfLines = 2;
		self.selectionStyle = UITableViewCellSelectionStyleNone;
	} else if ([kind isEqualToString:TGKindPlain]){
		self.textLabel.textColor = [theme secondaryTextColour];
		self.selectionStyle = UITableViewCellSelectionStyleNone;
	} else if ([kind isEqualToString:TGKindToggleInfo]){
		self.textLabel.text = TGLocalized(row[TGRowTitle]);
		self.textLabel.font = [self.class toggleInfoTitleFontInCard:self.inCard];
		self.textLabel.textAlignment = NSTextAlignmentLeft;
		self.textLabel.textColor = [theme primaryTextColour];

		self.detailTextLabel.text = TGLocalized(row[TGRowDetail]);
		self.detailTextLabel.font = TGFontCaption();
		self.detailTextLabel.textColor = [theme secondaryTextColour];
		self.detailTextLabel.numberOfLines = 0;

		self.imageView.image = row[TGRowIcon]
				? [TGIcons settingsIconNamed:row[TGRowIcon]
									   color:row[TGRowColour]] : nil;

		self.switchToggleBlock = row[TGRowToggle];
		self.toggleSwitch.enabled = row[TGRowEnabled]
				? [row[TGRowEnabled] boolValue] : YES;
		[self.toggleSwitch setOn:[row[TGRowOn] boolValue] animated:NO];
		self.accessoryView = self.toggleSwitch;
		self.selectionStyle = UITableViewCellSelectionStyleNone;
	}

	if ([row[TGRowAccessoryTitle] length]){
		self.accessoryTapBlock = row[TGRowAccessoryTap];
		self.accessoryView = [TGRowCell accessoryButtonForRow:row target:self
				action:@selector(accessoryTapped:)];
	}

	if ([row[TGRowBadge] boolValue]){
		CGFloat side = TGMetricBadgeH + TGMetricPadTiny;
		UILabel *badge = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, side, side)];
		badge.text = @"!";
		badge.font = TGFontMicro();
		badge.textAlignment = NSTextAlignmentCenter;
		badge.textColor = [theme onAccentColour];
		badge.backgroundColor = [theme destructiveColour];
		badge.layer.cornerRadius = TGCornerCapsule(side);
		badge.clipsToBounds = YES;
		self.accessoryView = badge;
	}

	NSString *trailing = row[TGRowAccessory];
	if ([trailing isKindOfClass:NSString.class] && trailing.length){
		UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
		// Clear, or iOS 6 paints the label's default white box.
		label.backgroundColor = [UIColor clearColor];
		label.font = TGFontSubheadStrong();
		label.text = trailing;
		UIColor *trailingColour = row[TGRowAccessoryColour];
		label.textColor = trailingColour ?: [theme secondaryTextColour];
		[label sizeToFit];
		self.accessoryView = label;
	}

	if (row[TGRowTap] == nil)
		self.selectionStyle = UITableViewCellSelectionStyleNone;
}

- (void)applyTheme {
	if (!self.row)
		return;
	[self configureWithRow:self.row rowIndex:self.rowIndex
				 totalRows:self.totalRows];
}

- (UISwitch *)toggleSwitch {
	if (_toggleSwitch)
		return _toggleSwitch;
	_toggleSwitch = [[UISwitch alloc] init];
	[_toggleSwitch addTarget:self action:@selector(toggleChanged:)
			forControlEvents:UIControlEventValueChanged];
	return _toggleSwitch;
}

- (void)toggleChanged:(UISwitch *)sender {
	void (^changed)(BOOL) = self.switchToggleBlock;
	if (changed)
		changed(sender.on);
}

+ (UIButton *)accessoryButtonForRow:(NSDictionary *)row target:(id)target action:(SEL)action {
	UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
	button.frame = CGRectMake(0, 0, TGMetricStoryBubble,
			TGMetricSearchScopeHeight);
	button.titleLabel.font = TGFontCaption();
	[button setTitle:row[TGRowAccessoryTitle] forState:UIControlStateNormal];
	[button setTitleColor:[[TGTheme shared] accentColour]
			forState:UIControlStateNormal];
	[button addTarget:target action:action
			forControlEvents:UIControlEventTouchUpInside];
	return button;
}

- (void)accessoryTapped:(UIButton *)sender {
	(void)sender;
	void (^tap)(void) = self.accessoryTapBlock;
	if (tap)
		tap();
}

- (void)layoutSubviews {
	[super layoutSubviews];
	[self keepValueWhole];
	[self shiftIconToGutter];
	[self layoutToggleInfo];
	NSString *kind = self.row[TGRowKind];
	if ([kind isEqualToString:TGKindEmptyPane] || [self.row[TGRowCentred] boolValue])
		self.textLabel.frame = TGRowCentredTitleFrame(self.textLabel.frame,
				self.contentView.bounds.size.width);
}

/// UIKit centres a subtitle cell's two labels as if each were one line. This
/// row's description wraps, so both are placed from the top at the width
/// the row's height was measured with.
- (void)layoutToggleInfo {
	if (![self.reuseIdentifier isEqualToString:@"TGRowCellToggleInfo"])
		return;
	UITableView *table = (UITableView *)self.superview;
	while (table && ![table isKindOfClass:UITableView.class])
		table = (UITableView *)table.superview;
	CGFloat x = self.textLabel.frame.origin.x;
	CGFloat width = TGRowsToggleInfoTextWidth(
			table ? table.bounds.size.width : self.bounds.size.width,
			table.style == UITableViewStyleGrouped,
			NSFoundationVersionNumber <= NSFoundationVersionNumber_iOS_6_1,
			self.imageView.image != nil);
	width = MIN(width, MAX(0, self.contentView.bounds.size.width - x));
	CGSize bound = CGSizeMake(width, TGMetricImageMax);
	self.textLabel.numberOfLines = 0;
	CGFloat titleHeight = ceilf([self.textLabel.text sizeWithFont:self.textLabel.font
			constrainedToSize:bound lineBreakMode:NSLineBreakByWordWrapping].height);
	CGFloat detailHeight = ceilf([self.detailTextLabel.text sizeWithFont:self.detailTextLabel.font
			constrainedToSize:bound lineBreakMode:NSLineBreakByWordWrapping].height);
	if (!self.detailTextLabel.text.length){
		// No description: the title sits on the row's middle like any other.
		self.textLabel.frame = CGRectMake(x,
				floorf(TGHalf(self.contentView.bounds.size.height - titleHeight)),
				width, titleHeight);
		return;
	}
	self.textLabel.frame = CGRectMake(x, TGMetricPad, width, titleHeight);
	self.detailTextLabel.frame = CGRectMake(x, TGMetricPad + titleHeight + TGMetricPadTiny,
			width, detailHeight);
}

- (void)shiftIconToGutter {
	if (!self.imageView.image ||
		NSFoundationVersionNumber > NSFoundationVersionNumber_iOS_6_1)
		return;
	CGRect icon = self.imageView.frame;
	CGFloat shift = TGMetricGutter - icon.origin.x;
	if (shift <= 0)
		return;
	CGFloat iconRight = CGRectGetMaxX(icon);
	icon.origin.x += shift;
	self.imageView.frame = icon;
	CGFloat edge = self.contentView.bounds.size.width - TGMetricPadMedium;
	for (UILabel *label in @[self.textLabel, self.detailTextLabel]) {
		CGRect frame = label.frame;
		if (frame.origin.x > iconRight + TGMetricGutter)
			continue;
		frame.origin.x += shift;
		frame.size.width = MIN(frame.size.width, MAX(0, edge - frame.origin.x));
		label.frame = frame;
	}
}

/// Value1 gives the title priority and cut "121 МБ" to "1…" next to a long
/// Russian title. The value is the answer the row exists for, so it keeps its
/// full width and the title takes the ellipsis instead.
- (void)keepValueWhole {
	UILabel *value = self.detailTextLabel;
	UILabel *title = self.textLabel;
	if (!value.text.length || !title.text.length || value.numberOfLines != 1 ||
		CGRectGetMinY(value.frame) > CGRectGetMinY(title.frame) + TGMetricPadSmall)
		return;   // empty, wrapping or a subtitle row: nothing side by side
	CGFloat need = ceilf([value.text sizeWithFont:value.font].width);
	if (need <= value.frame.size.width)
		return;
	CGRect valueFrame = value.frame, titleFrame = title.frame;
	TGRowValueSplit split = TGRowKeepValueWhole(titleFrame.origin.x,
			titleFrame.size.width, ceilf([title.text sizeWithFont:title.font].width),
			CGRectGetMaxX(valueFrame), valueFrame.size.width, need);
	valueFrame.origin.x = split.valueX;
	valueFrame.size.width = split.valueWidth;
	value.frame = valueFrame;
	titleFrame.size.width = split.titleWidth;
	title.frame = titleFrame;
}

#pragma mark - appended row options

/// The keys above are applied after the row's own configure, so a screen that
/// needs a coloured value or a centred destructive row does not paint labels
/// itself. Raw text wins over TGLocalized: a bio is the account's, not the
/// pack's.
- (void)applyAppendedOptions:(NSDictionary *)row {
	if (![row isKindOfClass:NSDictionary.class])
		return;

	if ([row[TGRowRawTitle] boolValue])
		self.textLabel.text = row[TGRowTitle] ?: @"";
	if ([row[TGRowRawDetail] boolValue])
		self.detailTextLabel.text = row[TGRowDetail] ?: @"";

	if ([row[TGRowLabelAbove] boolValue]){
		TGTheme *theme = [TGTheme shared];
		// PeerInfoScreenLabeledValueItem: a 14 pt label over a 17 pt value.
		self.textLabel.font = TGFontSubhead();
		self.textLabel.textColor = [theme secondaryTextColour];
		self.detailTextLabel.font = TGFontInput();
		self.detailTextLabel.textColor = [row[TGRowDetailAccent] boolValue]
				? [theme accentColour] : [theme primaryTextColour];
	}

	UIColor *titleColour = row[TGRowTitleColour];
	if ([titleColour isKindOfClass:UIColor.class])
		self.textLabel.textColor = titleColour;

	UIColor *swatch = row[TGRowTitleSwatchColour];
	NSUInteger swatchAt = [row[TGRowTitleSwatchLocation] unsignedIntegerValue];
	NSString *shown = self.textLabel.text;
	if ([swatch isKindOfClass:UIColor.class] && row[TGRowTitleSwatchLocation] &&
			swatchAt < shown.length){
		NSMutableAttributedString *painted = [[NSMutableAttributedString alloc]
				initWithString:shown attributes:@{
					NSFontAttributeName : self.textLabel.font,
					NSForegroundColorAttributeName : self.textLabel.textColor,
				}];
		[painted addAttribute:NSForegroundColorAttributeName value:swatch
						range:[shown rangeOfComposedCharacterSequenceAtIndex:swatchAt]];
		self.textLabel.attributedText = painted;
	}
	UIColor *detailColour = row[TGRowDetailColour];
	if ([detailColour isKindOfClass:UIColor.class])
		self.detailTextLabel.textColor = detailColour;

	NSString *tail = row[TGRowDetailAccentTail];
	NSString *detailText = self.detailTextLabel.text;
	if (tail.length && [detailText hasSuffix:tail]){
		NSMutableAttributedString *painted = [[NSMutableAttributedString alloc]
				initWithString:detailText attributes:@{
					NSFontAttributeName : self.detailTextLabel.font,
					NSForegroundColorAttributeName : self.detailTextLabel.textColor,
				}];
		[painted addAttribute:NSForegroundColorAttributeName value:[[TGTheme shared] accentColour]
						range:NSMakeRange(detailText.length - tail.length, tail.length)];
		self.detailTextLabel.attributedText = painted;
	}

	if ([row[TGRowCentred] boolValue]){
		self.textLabel.textAlignment = NSTextAlignmentCenter;
		self.detailTextLabel.text = nil;
		self.accessoryView = nil;
		self.accessoryType = UITableViewCellAccessoryNone;
	}

	UIImage *mark = row[TGRowTrailingImage];
	if ([mark isKindOfClass:UIImage.class] && [row[TGRowOpens] boolValue] &&
			self.accessoryView && !self.accessoryView.subviews.count){   // this runs twice a row
		UIView *chevron = self.accessoryView;
		self.accessoryView = nil;   // or the cell takes the chevron out of its new place
		CGSize size = chevron.bounds.size;
		CGFloat height = MAX(size.height, mark.size.height);
		UIView *both = [[UIView alloc] initWithFrame:CGRectMake(0, 0,
				mark.size.width + TGMetricPad + size.width, height)];
		UIImageView *picture = [[UIImageView alloc] initWithImage:mark];
		picture.frame = CGRectMake(0, TGCenteredOrigin(height, mark.size.height),
				mark.size.width, mark.size.height);
		chevron.frame = CGRectMake(both.bounds.size.width - size.width,
				TGCenteredOrigin(height, size.height), size.width, size.height);
		[both addSubview:picture];
		[both addSubview:chevron];
		self.accessoryView = both;
	}

	UIImage *accessoryImage = row[TGRowAccessoryImage];
	if ([accessoryImage isKindOfClass:UIImage.class]){
		UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
		button.frame = CGRectMake(0, 0, TGMetricRow, TGMetricRow);
		[button setImage:accessoryImage forState:UIControlStateNormal];
		[button addTarget:self action:@selector(accessoryTapped:)
				forControlEvents:UIControlEventTouchUpInside];
		self.accessoryTapBlock = row[TGRowAccessoryTap];
		self.accessoryView = button;
	}
}

@end
