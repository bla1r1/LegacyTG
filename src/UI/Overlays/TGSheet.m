//
// TGSheet.m - backdrop, cards, one slide.
//
#import "TGSheet.h"
#import "TGTheme.h"
#import <QuartzCore/QuartzCore.h>
#import "TGStyle.h"
#import "TGBarItem.h"
#import <objc/runtime.h>

static char kDatePickerHolderKey;

@interface TGDatePickerHolder : NSObject
@property (nonatomic, weak) TGSheet *sheet;
@property (nonatomic, weak) UIDatePicker *picker;
@property (nonatomic, copy) void (^onDone)(NSDate *date);
@end

@implementation TGDatePickerHolder
- (void)done {
	NSDate *date = self.picker.date;
	void (^onDone)(NSDate *) = self.onDone;
	[self.sheet dismiss];
	if (onDone && date)
		onDone(date);
}
@end

static const CGFloat kCorner     = TGMetricCornerCard;   ///< a floating card, all four
static const CGFloat kEdgeCorner = TGMetricCornerCard; ///< a pinned card, top two
static const NSTimeInterval kIn  = TGAnimationDurationMedium;
static const NSTimeInterval kOut = TGAnimationDurationNormal;

// One sheet at a time, the way TGPopupMenu keeps its menu.
static TGSheet *sOpenSheet = nil;

@implementation TGSheet {
	UIView *_backdrop;
	NSMutableArray *_cards;        ///< top to bottom, as they were added
	NSMutableArray *_edgeFlags;
	__weak UIView *_host;
}

+ (void)dismissOpen {
	[sOpenSheet removeFromSuperview];
	sOpenSheet = nil;
}

+ (instancetype)sheetForView:(UIView *)host {
	// A caller that is not a view at all is a programming mistake, and it
	// used to be a crash: the media viewer is an NSObject and passed itself,
	// so a picture finishing saving asked a plain object for its bounds.
	if (![host isKindOfClass:UIView.class]){
		if (host)
			NSLog(@"TGSheet: asked to rise from a %@, which is not a view",
					NSStringFromClass([host class]));
		return nil;
	}
	TGSheet *sheet = [[self alloc] initWithFrame:host.bounds];
	sheet->_host = host;
	return sheet;
}

- (id)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (!self)
		return nil;
	self.autoresizingMask = UIViewAutoresizingFlexibleWidth |
							UIViewAutoresizingFlexibleHeight;
	_cards = [NSMutableArray array];
	_edgeFlags = [NSMutableArray array];

	_backdrop = [[UIView alloc] initWithFrame:self.bounds];
	_backdrop.autoresizingMask = self.autoresizingMask;
	_backdrop.backgroundColor = [[TGTheme shared] scrimColour];
	_backdrop.alpha = 0;
	// The cards sit above the backdrop, so a tap that lands on one never
	// reaches this recognizer and only the dimmed area closes the sheet.
	[_backdrop addGestureRecognizer:[[UITapGestureRecognizer alloc]
			initWithTarget:self action:@selector(dismiss)]];
	[self addSubview:_backdrop];
	return self;
}

- (UIView *)addCardOfHeight:(CGFloat)height edgeToEdge:(BOOL)edgeToEdge {
	CGFloat width = edgeToEdge ? self.bounds.size.width
							   : self.bounds.size.width - TGDoubled(TGMetricCardMargin);
	UIView *card = [[UIView alloc] initWithFrame:CGRectMake(
			edgeToEdge ? 0 : TGMetricCardMargin, self.bounds.size.height, width, height)];
	card.backgroundColor = [UIColor clearColor];

	// A stretched image rather than a mask layer: a mask renders the card and
	// whatever scrolls in it offscreen for every frame, which the A4 cannot
	// spare. The plate carries the fill and the outline on both OS looks.
	UIImageView *plate = [[UIImageView alloc] initWithFrame:card.bounds];
	plate.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	if (edgeToEdge){
		// Only the top corners: the card stands on the screen edge, and a
		// rounded bottom would show the backdrop through it.
		plate.image = [TGTheme chromePlateImageWithColour:[[TGTheme shared] cardBackgroundColour]
												   height:height
											 cornerRadius:kEdgeCorner
												  corners:UIRectCornerTopLeft | UIRectCornerTopRight
													  rim:nil];
	} else {
		plate.image = [TGTheme chromePlateImageWithColour:[[TGTheme shared] cardBackgroundColour]
												   height:height
											 cornerRadius:kCorner
												  corners:UIRectCornerAllCorners
													  rim:[[TGTheme shared] separatorColour]];
	}
	[card addSubview:plate];

	[_cards addObject:card];
	[_edgeFlags addObject:@(edgeToEdge)];
	[self addSubview:card];
	return card;
}

/// Shown: the stack rests on the bottom edge, each floating card with a gap
/// under it. Hidden: every card sits just below the screen, where the slide
/// starts and ends.
- (void)setBottomInset:(CGFloat)bottomInset {
	_bottomInset = bottomInset;
	if (self.superview)
		[self layoutCardsShown:YES];
}

- (void)layoutCardsShown:(BOOL)shown {
	CGFloat y = self.bounds.size.height - (shown ? self.bottomInset : 0);
	for (NSInteger i = (NSInteger)_cards.count - 1; i >= 0; i--){
		UIView *card = _cards[i];
		CGRect frame = card.frame;
		if (shown){
			if ([_edgeFlags[i] boolValue] == NO)
				y -= TGMetricCardMargin;
			y -= frame.size.height;
			frame.origin.y = y;
		} else {
			frame.origin.y = self.bounds.size.height;
		}
		card.frame = frame;
	}
}

- (void)present {
	UIView *host = _host;
	if (!host)
		return;
	[TGSheet dismissOpen];
	[host addSubview:self];
	sOpenSheet = self;

	[self layoutCardsShown:NO];
	[UIView animateWithDuration:kIn animations:^{
		self->_backdrop.alpha = 1;
		[self layoutCardsShown:YES];
	}];
}

- (void)dismiss {
	[UIView animateWithDuration:kOut animations:^{
		self->_backdrop.alpha = 0;
		[self layoutCardsShown:NO];
	} completion:^(BOOL done){
		if (sOpenSheet == self)
			sOpenSheet = nil;
		[self removeFromSuperview];
	}];
}

// The screen under the sheet can go away while it is open; the static that
// keeps one sheet at a time must not keep the view alive past that.
- (void)didMoveToWindow {
	[super didMoveToWindow];
	if (!self.window && sOpenSheet == self)
		sOpenSheet = nil;
}

#pragma mark - date picker

+ (void)showDatePickerInView:(UIView *)host minimum:(NSDate *)minimum maximum:(NSDate *)maximum
						date:(NSDate *)date doneTitle:(NSString *)doneTitle
					  onDone:(void (^)(NSDate *date))onDone {
	TGSheet *sheet = [TGSheet sheetForView:host];
	UIView *card = [sheet addCardOfHeight:TGMetricRow + TGMetricPickerHeight edgeToEdge:YES];
	UIDatePicker *picker = [[UIDatePicker alloc] initWithFrame:
			CGRectMake(0, TGMetricRow, card.bounds.size.width, TGMetricPickerHeight)];
	picker.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	picker.datePickerMode = UIDatePickerModeDateAndTime;
	picker.minimumDate = minimum;
	picker.maximumDate = maximum;
	picker.date = date ?: minimum ?: [NSDate date];
	[card addSubview:picker];

	// The bar's buttons answer through the holder, which lives as long as the bar.
	TGDatePickerHolder *holder = [[TGDatePickerHolder alloc] init];
	holder.sheet = sheet;
	holder.picker = picker;
	holder.onDone = onDone;
	UIToolbar *bar = [[UIToolbar alloc] initWithFrame:CGRectMake(0, 0, card.bounds.size.width, TGMetricRow)];
	bar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	bar.items = @[
		[TGBarItem plainItemWithTitle:@"Cancel" target:sheet action:@selector(dismiss)],
		[TGBarItem flexibleSpace],
		[TGBarItem itemWithTitle:doneTitle ?: @"Done" primary:YES target:holder action:@selector(done)],
	];
	objc_setAssociatedObject(bar, &kDatePickerHolderKey, holder, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	[card addSubview:bar];
	[sheet present];
}

@end
