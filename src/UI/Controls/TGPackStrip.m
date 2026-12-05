//
// TGPackStrip.m - the row of pack icons over an emoji grid.
//
#import "TGPackStrip.h"
#import "TGCustomEmojiStore.h"
#import "TGGridRowCell.h"
#import "TGStyle.h"
#import "TGTheme.h"

@interface TGPackStrip ()
@property (nonatomic, strong) UIScrollView *scroller;
@property (nonatomic, strong) NSMutableArray *buttons;
@end

@implementation TGPackStrip

- (instancetype)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (!self)
		return nil;
	self.backgroundColor = [[TGTheme shared] groupedBackgroundColour];   // the page it is pinned over
	_scroller = [[UIScrollView alloc] initWithFrame:self.bounds];
	_scroller.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	_scroller.showsHorizontalScrollIndicator = NO;
	_scroller.scrollsToTop = NO;
	[self addSubview:_scroller];
	_buttons = [NSMutableArray array];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshPictures)
			name:TGCustomEmojiLoadedNotification object:nil];
	return self;
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (CGFloat)side {
	return CGRectGetHeight(self.bounds) ?: TGMetricEmojiStripHeight;
}

- (void)setEmojiIds:(NSArray *)emojiIds {
	_emojiIds = [emojiIds copy];
	for (UIButton *button in self.buttons)
		[button removeFromSuperview];
	[self.buttons removeAllObjects];
	for (NSUInteger i = 0; i < _emojiIds.count; i++){
		UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
		button.tag = (NSInteger)i;
		button.layer.cornerRadius = TGMetricCornerSmall;
		button.imageEdgeInsets = UIEdgeInsetsMake(TGMetricPadSmall, TGMetricPadSmall, TGMetricPadSmall, TGMetricPadSmall);
		[button addTarget:self action:@selector(tapped:) forControlEvents:UIControlEventTouchUpInside];
		[self.scroller addSubview:button];
		[self.buttons addObject:button];
	}
	[self refreshPictures];
	[self setNeedsLayout];
}

- (void)refreshPictures {
	CGFloat side = [self side] - TGDoubled(TGMetricPadSmall);
	for (UIButton *button in self.buttons){
		if ([button imageForState:UIControlStateNormal])
			continue;
		UIImage *image = [[TGCustomEmojiStore shared]
				imageForId:[self.emojiIds[(NSUInteger)button.tag] longLongValue] side:side];
		if (image)
			[button setImage:TGTemplateTinted(image, self.tint) forState:UIControlStateNormal];
	}
}

- (void)setSelectedIndex:(NSInteger)selectedIndex {
	if (_selectedIndex == selectedIndex && self.buttons.count)
		return;
	_selectedIndex = selectedIndex;
	[self paintSelection];
	if (selectedIndex < 0 || selectedIndex >= (NSInteger)self.buttons.count)
		return;
	[self.scroller scrollRectToVisible:[self.buttons[(NSUInteger)selectedIndex] frame] animated:YES];
}

- (void)paintSelection {
	UIColor *lit = [[[TGTheme shared] secondaryTextColour] colorWithAlphaComponent:TGAlphaTagFill];
	for (UIButton *button in self.buttons)
		button.backgroundColor = button.tag == self.selectedIndex ? lit : [UIColor clearColor];
}

- (void)tapped:(UIButton *)button {
	self.selectedIndex = button.tag;
	if (self.onPick)
		self.onPick(button.tag);
}

- (void)layoutSubviews {
	[super layoutSubviews];
	CGFloat side = [self side];
	for (UIButton *button in self.buttons)
		button.frame = CGRectMake(TGMetricPadSmall + button.tag * side, 0, side, side);
	self.scroller.contentSize = CGSizeMake(TGDoubled(TGMetricPadSmall) + side * self.buttons.count, side);
	[self paintSelection];
}

@end
