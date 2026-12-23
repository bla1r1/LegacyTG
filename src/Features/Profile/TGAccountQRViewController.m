//
// TGAccountQRViewController.m
//
#import "TGAccountQRViewController.h"
#import "TGQRCode.h"
#import "TGTheme.h"
#import "TGStyle.h"
#import "TGLabel.h"
#import "TGLocalization.h"
#import "TGCustomEmojiStore.h"
#import "TGProfileHeaderView.h"
#import "TGProfileStore.h"
#import "TGBarItem.h"
#import "TGAlertSheet.h"

static const CGFloat kAccountQRSide = 220.0f;
static const CGFloat kAccountQRTopOffset = 36.0f;

/// The card's theme: a vertical run of the backdrop's two colours with the
/// chosen emoji in staggered rows over it.
@interface TGQRThemeView : UIView
@property (nonatomic, copy) NSDictionary *theme;
@end

@implementation TGQRThemeView

- (id)initWithFrame:(CGRect)frame {
	if ((self = [super initWithFrame:frame])) {
		self.contentMode = UIViewContentModeRedraw;
		[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(setNeedsDisplay)
				name:TGCustomEmojiLoadedNotification object:nil];
	}
	return self;
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)drawRect:(CGRect)rect {
	CGContextRef context = UIGraphicsGetCurrentContext();
	CGSize size = self.bounds.size;
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	NSArray *colours = @[(id)[self.theme[@"top"] CGColor], (id)[self.theme[@"bottom"] CGColor]];
	CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colours, NULL);
	CGContextDrawLinearGradient(context, gradient, CGPointZero, CGPointMake(0, size.height), 0);
	CGGradientRelease(gradient);
	CGColorSpaceRelease(space);
	NSArray *emojis = self.theme[@"emojis"];
	if (!emojis.count)
		return;
	CGContextSetAlpha(context, TGAlphaDimmed);
	CGFloat side = TGMetricTopicIcon, step = TGDoubled(side);
	NSUInteger next = 0;
	for (NSInteger row = 0; row * step < size.height; row++)
		for (CGFloat x = row % 2 ? side : 0; x < size.width; x += step) {
			id emoji = emojis[next++ % emojis.count];
			CGPoint at = CGPointMake(x, row * step);
			if ([emoji isKindOfClass:NSString.class]) {
				[emoji drawAtPoint:at withFont:TGFontEmoji()];
				continue;
			}
			UIImage *image = [[TGCustomEmojiStore shared] imageForId:[emoji longLongValue] side:side];
			if ([self.theme[@"tinted"] boolValue])
				image = TGSolidTintImage(image, self.theme[@"symbol"]);
			[image drawAtPoint:at];
		}
}

@end

@interface TGAccountQRViewController ()
@property (nonatomic, weak) UILabel *caption;
@property (nonatomic, weak) UIView *themeView;
@end

@implementation TGAccountQRViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = TGLocalized(@"QR Code");
	self.view.backgroundColor = [[TGTheme shared] groupedBackgroundColour];
	CGFloat side = kAccountQRSide;
	NSString *displayCode = self.code.length ? self.code : @"https://t.me/telegram";
	UIImageView *image = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, side, side)];
	image.center = CGPointMake(CGRectGetMidX(self.view.bounds),
			CGRectGetMidY(self.view.bounds) - kAccountQRTopOffset);
	image.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin |
			UIViewAutoresizingFlexibleRightMargin;
	image.image = TGQRCodeImage(displayCode, side);
	[self.view addSubview:image];
	UILabel *caption = TGLabelWith(TGLabelBodySecondary, CGRectMake(TGMetricPadLarge,
			CGRectGetMaxY(image.frame) + TGMetricPadLarge,
			self.view.bounds.size.width - TGDoubled(TGMetricPadLarge), TGMetricLineRow), nil);
	caption.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	caption.textAlignment = NSTextAlignmentCenter;
	caption.text = displayCode;
	[self.view addSubview:caption];
	self.caption = caption;
	if (!self.userId)
		return;
	if (self.userId == [[TGProfileStore shared].me[@"id"] longLongValue])
		self.navigationItem.rightBarButtonItem = [TGBarItem itemWithGlyph:@"brush"
				label:@"Colors" target:self action:@selector(chooseTheme)];
	[self loadTheme];
}

- (void)loadTheme {
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] qrThemeOfUser:self.userId completion:^(NSDictionary *theme){
		UIView *page = weakSelf.view;
		if (!page)
			return;
		[weakSelf.themeView removeFromSuperview];
		weakSelf.caption.textColor = theme[@"text"] ?: [[TGTheme shared] secondaryTextColour];
		if (!theme)
			return;
		TGQRThemeView *back = [[TGQRThemeView alloc] initWithFrame:page.bounds];
		back.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
		back.theme = theme;
		[page insertSubview:back atIndex:0];
		weakSelf.themeView = back;
	}];
}

/// Official's Colors and Gifts tabs of the QR page.
- (void)chooseTheme {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:@[TGLocalized(@"Default"), TGLocalized(@"Colors"), TGLocalized(@"Collectibles")]
						title:TGLocalized(@"QR Code") message:nil destructiveIndex:-1 inView:self.view
					 onChoice:^(NSInteger index){
		TGAccountQRViewController *me = weakSelf;
		if (!me || index < 0)
			return;
		TGProfileStore *store = [TGProfileStore shared];
		int64_t chatId = me.userId;
		if (index == 0) {
			[store clearProfileShareThemeForChat:chatId completion:[me themeAnswer]];
		} else if (index == 1) {
			[store profileShareThemeBackdropsWithCompletion:^(NSArray *backdrops, NSString *error){
				[weakSelf chooseFrom:backdrops names:[backdrops valueForKey:@"name"] error:error picked:^(NSDictionary *backdrop){
					[store setProfileShareThemeForChat:chatId backdropId:[backdrop[@"id"] integerValue]
											completion:[weakSelf themeAnswer]];
				}];
			}];
		} else {
			[store collectiblesOfUser:chatId completion:^(NSArray *gifts, NSString *error){
				NSMutableArray *names = [NSMutableArray array];
				for (NSDictionary *gift in gifts)
					[names addObject:[NSString stringWithFormat:@"%@ #%@", gift[@"title"], gift[@"number"]]];
				[weakSelf chooseFrom:gifts names:names error:(error ?: (gifts.count ? nil
						: TGLocalized(@"Use any collectible gift you own\nto style your QR code."))) picked:^(NSDictionary *gift){
					[store setProfileShareThemeForChat:chatId gift:gift[@"receivedGiftId"]
											completion:[weakSelf themeAnswer]];
				}];
			}];
		}
	}];
}

- (void)chooseFrom:(NSArray *)items names:(NSArray *)names error:(NSString *)error picked:(void (^)(NSDictionary *))picked {
	if (error.length || !items.count) {
		[TGAlertSheet showMessage:(error ?: TGLocalized(@"An error occurred.")) title:nil inView:self.view];
		return;
	}
	[TGAlertSheet showChoices:names title:nil message:nil destructiveIndex:-1 inView:self.view
					 onChoice:^(NSInteger index){
		if (index >= 0 && (NSUInteger)index < items.count)
			picked(items[(NSUInteger)index]);
	}];
}

- (void (^)(BOOL, NSString *))themeAnswer {
	__weak typeof(self) weakSelf = self;
	return ^(BOOL ok, NSString *error){
		if (ok)
			[weakSelf loadTheme];
		else
			[TGAlertSheet showMessage:(error ?: TGLocalized(@"An error occurred.")) title:nil inView:weakSelf.view];
	};
}

@end
