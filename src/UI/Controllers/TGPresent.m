//
// TGPresent.m
//
#import "TGPresent.h"
#import <objc/runtime.h>
#import <QuartzCore/QuartzCore.h>
#import <MobileCoreServices/MobileCoreServices.h>
#import "TGBarItem.h"
#import "TGNavController.h"
#import "TGPopupMenu.h"
#import "TGChatActionMenuModel.h"
#import "TGControls.h"
#import "TGTheme.h"
#import "TGCapabilities.h"
#import "TGDateFormat.h"
#import "TGIcons.h"
#import "TGRowsViewController.h"
#import "TGStyle.h"

static char kTGPresentHelperKey;

static BOOL TGPresentNeedsPopover(void) {
	return TGSystemPickerNeedsPopover(
			UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad,
			[[[UIDevice currentDevice] systemVersion] integerValue]);
}

/// What a popover points at: the source view, or the middle of the screen.
static CGRect TGPresentSourceRect(UIView *sourceView, UIView *anchor) {
	if (sourceView)
		return sourceView.bounds;
	return CGRectMake(CGRectGetMidX(anchor.bounds), CGRectGetMidY(anchor.bounds),
			TGMetricHairline, TGMetricHairline);
}

/// Lives as long as the thing it answers for: the picker's delegate, the
/// pre-iOS 8 popover, the document controller. UIKit holds all three weakly.
@interface TGPresentHelper : NSObject <UIImagePickerControllerDelegate,
		UINavigationControllerDelegate, UIPopoverControllerDelegate,
		UIDocumentInteractionControllerDelegate>
@property (nonatomic, copy) void (^onPick)(NSDictionary *info);
@property (nonatomic, strong) UIPopoverController *popover;
@property (nonatomic, strong) UIDocumentInteractionController *document;
@property (nonatomic, weak) UIViewController *host;
@end

@implementation TGPresentHelper

- (void)close:(UIViewController *)picker then:(void (^)(void))after {
	if (self.popover){
		[self.popover dismissPopoverAnimated:YES];
		self.popover = nil;
		if (after)
			after();
	} else {
		[picker dismissViewControllerAnimated:YES completion:after];
	}
}

- (void)imagePickerController:(UIImagePickerController *)picker
		didFinishPickingMediaWithInfo:(NSDictionary *)info {
	void (^onPick)(NSDictionary *) = self.onPick;
	// The helper is the picker's associated object: keep it until the
	// block has run, the picker may be gone by then.
	TGPresentHelper *me = self;
	[self close:picker then:^{
		if (onPick)
			onPick(info);
		me.onPick = nil;
	}];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
	[self close:picker then:nil];
}

- (void)popoverControllerDidDismissPopover:(UIPopoverController *)popover {
	self.popover = nil;
}

- (UIViewController *)documentInteractionControllerViewControllerForPreview:
		(UIDocumentInteractionController *)controller {
	return self.host;
}

@end

@interface UIViewController (TGPresentClose)
- (void)tg_closeModal:(id)sender;
@end

@implementation UIViewController (TGPresentClose)
- (void)tg_closeModal:(id)sender {
	[TGPresent dismissModal:self];
}
@end

/// The drawn card, not the plain TGPopupMenu call: that one hands a bare
/// list to the system action sheet, and an action menu hangs from its source
/// the way official's context menu does.
static void TGPresentCard(NSArray *items, CGPoint at, UIView *host,
		void (^choice)(NSInteger, NSString *)) {
	[TGPopupMenu showItems:items atPoint:at inView:host headerView:nil reactions:nil
		  selectedReaction:nil onReaction:nil onDefaultReaction:nil onChoice:choice];
}

/// Official's context menu: the screen dims, the thing the finger is on
/// stays lit where it is, and the card hangs from it. The lit copy is a
/// picture of the source taken now, so the dim never covers it.
static UIView *TGPresentPeekHeader(NSString *title, NSString *body) {
	if (!title.length && !body.length)
		return nil;
	TGTheme *theme = [TGTheme shared];
	CGFloat pad = TGMetricPad;
	CGFloat w = TGMetricScreenWidth - TGDoubled(TGMetricPadLarge);
	UIView *box = [[UIView alloc] initWithFrame:CGRectMake(TGMetricZero, TGMetricZero, w, TGMetricZero)];
	box.backgroundColor = [UIColor clearColor];
	CGFloat y = pad;
	if (title.length){
		UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(pad, y, w - TGDoubled(pad), TGMetricZero)];
		t.backgroundColor = [UIColor clearColor];
		t.font = TGFontBody();
		t.textColor = [theme primaryTextColour];
		t.text = title;
		[t sizeToFit];
		t.frame = CGRectMake(pad, y, w - TGDoubled(pad), t.bounds.size.height);
		[box addSubview:t];
		y = CGRectGetMaxY(t.frame) + TGMetricPadTiny;
	}
	if (body.length){
		UILabel *b = [[UILabel alloc] initWithFrame:CGRectMake(pad, y, w - TGDoubled(pad), TGMetricZero)];
		b.backgroundColor = [UIColor clearColor];
		b.font = TGFontCaption();
		b.textColor = [theme secondaryTextColour];
		b.numberOfLines = 4;
		b.text = body;
		CGSize fit = [b sizeThatFits:CGSizeMake(w - TGDoubled(pad), CGFLOAT_MAX)];
		b.frame = CGRectMake(pad, y, w - TGDoubled(pad), fit.height);
		[box addSubview:b];
		y = CGRectGetMaxY(b.frame);
	}
	box.frame = CGRectMake(TGMetricZero, TGMetricZero, w, y + pad);
	return box;
}

static void TGPresentCardFromHeader(NSArray *items, UIView *headerView, UIView *source, UIView *host,
		void (^choice)(NSInteger, NSString *)) {
	CGRect rect = CGRectIntegral([source convertRect:source.bounds toView:host]);
	// The dim goes round the source in four bands rather than over it, so the
	// real control stays lit with its own border, gloss and corners; a
	// picture of it (renderInContext) loses the corner clip on iOS 6.
	UIView *dim = [[UIView alloc] initWithFrame:host.bounds];
	dim.alpha = TGAlphaTransparent;
	UIColor *wash = [[TGTheme shared] holdDimColour];
	CGFloat w = host.bounds.size.width, h = host.bounds.size.height;
	CGRect bands[4] = {
		CGRectMake(0, 0, w, CGRectGetMinY(rect)),
		CGRectMake(0, CGRectGetMaxY(rect), w, h - CGRectGetMaxY(rect)),
		CGRectMake(0, CGRectGetMinY(rect), CGRectGetMinX(rect), rect.size.height),
		CGRectMake(CGRectGetMaxX(rect), CGRectGetMinY(rect), w - CGRectGetMaxX(rect),
				rect.size.height),
	};
	for (int b = 0; b < 4; b++){
		UIView *band = [[UIView alloc] initWithFrame:bands[b]];
		band.backgroundColor = wash;
		[dim addSubview:band];
	}
	[host addSubview:dim];

	TGMotionQuick(^{ dim.alpha = TGAlphaOpaque; }, nil);
	[TGPopupMenu showItems:items anchoredAt:rect inView:host headerView:headerView reactions:nil
		  selectedReaction:nil onReaction:nil onDefaultReaction:nil onChoice:choice
				 onDismiss:^{
		TGMotionQuick(^{ dim.alpha = TGAlphaTransparent; },
				^(BOOL finished){ [dim removeFromSuperview]; });
	}];
}

static void TGPresentCardFrom(NSArray *items, UIView *source, UIView *host,
		void (^choice)(NSInteger, NSString *)) {
	TGPresentCardFromHeader(items, nil, source, host, choice);
}

static NSString *TGPeekTimeString(NSTimeInterval stamp) {
	if (stamp <= 0)
		return @"";
	struct tm parts;
	time_t t = (time_t)stamp;
	if (!localtime_r(&t, &parts))
		return @"";
	char buf[8];
	snprintf(buf, sizeof(buf), "%02d:%02d", parts.tm_hour, parts.tm_min);
	return [NSString stringWithUTF8String:buf];
}

@interface TGChatPeekCard : UIView
@property (nonatomic, strong) UIView *clipView;
@property (nonatomic, strong) UIView *bodyView;
@property (nonatomic, copy) void (^onOpenChat)(void);
- (instancetype)initWithFrame:(CGRect)frame
						title:(NSString *)title
					 subtitle:(NSString *)subtitle
					   avatar:(UIImage *)avatar;
- (void)renderMessages:(NSArray *)messages;
@end

@implementation TGChatPeekCard

- (instancetype)initWithFrame:(CGRect)frame
						title:(NSString *)title
					 subtitle:(NSString *)subtitle
					   avatar:(UIImage *)avatar {
	self = [super initWithFrame:frame];
	if (!self)
		return nil;
	TGTheme *theme = [TGTheme shared];
	self.backgroundColor = [UIColor clearColor];
	self.layer.shadowColor = [UIColor blackColor].CGColor;
	self.layer.shadowOpacity = TGMetricShadowMenuOpacity;
	self.layer.shadowRadius = TGMetricShadowMenuRadius;
	self.layer.shadowOffset = TGMetricShadowOffsetMenu;
	self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds
													   cornerRadius:TGMetricCornerCard].CGPath;

	_clipView = [[UIView alloc] initWithFrame:self.bounds];
	_clipView.backgroundColor = [theme chatBackgroundColour];
	_clipView.layer.cornerRadius = TGMetricCornerCard;
	_clipView.layer.masksToBounds = YES;
	_clipView.layer.borderColor = [theme calloutBorderColour].CGColor;
	_clipView.layer.borderWidth = TGMetricHairline;
	[self addSubview:_clipView];

	CGFloat w = frame.size.width;
	CGFloat headerH = TGMetricRow;
	// Classic iOS 6-12 full-width flat header bar (not an iOS 18 floating pill).
	UIView *header = [[UIView alloc] initWithFrame:CGRectMake(TGMetricZero, TGMetricZero, w, headerH)];
	header.backgroundColor = [theme cardBackgroundColour];
	[_clipView addSubview:header];

	BOOL hasSub = subtitle.length > 0;
	UIFont *titleFont = TGFontBodyStrong();
	UIFont *subFont = TGFontMicro();
	CGFloat innerW = w - TGDoubled(TGMetricPadLarge);
	CGFloat titleY = hasSub ? TGMetricPadSmall : TGCenteredOrigin(headerH, TGMetricLineRow);
	UILabel *titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(TGMetricPadLarge, titleY, innerW, TGMetricLineRow)];
	titleLabel.backgroundColor = [UIColor clearColor];
	titleLabel.font = titleFont;
	titleLabel.textColor = [theme primaryTextColour];
	titleLabel.textAlignment = NSTextAlignmentCenter;
	titleLabel.text = title ?: @"";
	titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
	[header addSubview:titleLabel];

	if (hasSub) {
		UILabel *subLabel = [[UILabel alloc] initWithFrame:CGRectMake(
				TGMetricPadLarge, CGRectGetMaxY(titleLabel.frame), innerW, TGMetricLineMicro)];
		subLabel.backgroundColor = [UIColor clearColor];
		subLabel.font = subFont;
		subLabel.textColor = [theme secondaryTextColour];
		subLabel.textAlignment = NSTextAlignmentCenter;
		subLabel.text = subtitle;
		subLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		[header addSubview:subLabel];
	}

	UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(
			TGMetricZero, headerH - TGMetricHairline, w, TGMetricHairline)];
	sep.backgroundColor = [theme separatorColour];
	[header addSubview:sep];

	_bodyView = [[UIView alloc] initWithFrame:CGRectMake(
			TGMetricZero, headerH, w, frame.size.height - headerH)];
	_bodyView.backgroundColor = [theme chatBackgroundColour];
	_bodyView.clipsToBounds = YES;
	if ([TGCapabilities canShowWallpaper]) {
		UIImage *wp = [theme wallpaper];
		if (wp) {
			UIImageView *bg = [[UIImageView alloc] initWithFrame:_bodyView.bounds];
			bg.image = wp;
			bg.contentMode = UIViewContentModeScaleAspectFill;
			bg.clipsToBounds = YES;
			[_bodyView addSubview:bg];
		}
	}
	[_clipView addSubview:_bodyView];
	(void)avatar;

	// Tagged 0x909E so TGPopupMenu's background tap recognizer passes taps to us.
	UIButton *openBtn = [UIButton buttonWithType:UIButtonTypeCustom];
	openBtn.frame = self.bounds;
	openBtn.tag = 0x909E;
	openBtn.backgroundColor = [UIColor clearColor];
	[openBtn addTarget:self action:@selector(cardTapped) forControlEvents:UIControlEventTouchUpInside];
	[self addSubview:openBtn];
	return self;
}

- (void)cardTapped {
	void (^open)(void) = [self.onOpenChat copy];
	[TGPopupMenu dismiss];
	if (open)
		open();
}

- (void)renderMessages:(NSArray *)messages {
	for (UIView *sub in [_bodyView.subviews copy]) {
		if (sub.tag == 0x7700)
			[sub removeFromSuperview];
	}
	if (!messages.count)
		return;

	TGTheme *theme = [TGTheme shared];
	CGFloat bodyW = _bodyView.bounds.size.width;
	CGFloat y = _bodyView.bounds.size.height - TGMetricPadSmall;
	CGFloat maxBubbleW = floorf(bodyW * 0.78f);
	UIFont *bodyFont = TGFontSubhead();
	UIFont *timeFont = TGFontMicro();

	// Lay out newest messages from bottom to top until we reach the top of _bodyView.
	CGFloat topLimit = TGMetricPadSmall;
	NSInteger count = (NSInteger)messages.count;
	for (NSInteger i = count - 1; i >= 0 && i >= count - 8; i--) {
		NSDictionary *m = messages[(NSUInteger)i];
		if (![m isKindOfClass:NSDictionary.class])
			continue;
		NSString *text = [m[@"text"] isKindOfClass:NSString.class] ? m[@"text"] : @"";
		if (!text.length && [m[@"caption"] isKindOfClass:NSString.class])
			text = m[@"caption"];
		if (!text.length && [m[@"previewText"] isKindOfClass:NSString.class])
			text = m[@"previewText"];
		if (!text.length)
			continue;

		BOOL service = [m[@"service"] boolValue];
		if (service) {
			CGSize fit = [text sizeWithFont:TGFontCaption()
						  constrainedToSize:CGSizeMake(bodyW - TGDoubled(TGMetricPadLarge), TGMetricRow)
							  lineBreakMode:NSLineBreakByTruncatingTail];
			CGFloat pw = ceilf(fit.width) + TGDoubled(TGMetricPadMedium);
			CGFloat ph = ceilf(fit.height) + TGMetricPadSmall;
			if (y - ph < topLimit)
				break;
			UIView *pill = [[UIView alloc] initWithFrame:CGRectMake(
					TGCenteredOrigin(bodyW, pw), y - ph, pw, ph)];
			pill.tag = 0x7700;
			pill.backgroundColor = [theme serviceBubbleColour];
			pill.layer.cornerRadius = TGCornerCapsule(ph);
			UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectInset(pill.bounds, TGMetricPadMedium, TGMetricPadTiny)];
			lbl.backgroundColor = [UIColor clearColor];
			lbl.font = TGFontCaption();
			lbl.textColor = [theme serviceTextColour];
			lbl.textAlignment = NSTextAlignmentCenter;
			lbl.text = text;
			[pill addSubview:lbl];
			[_bodyView addSubview:pill];
			y -= ph + TGMetricPadSmall;
			continue;
		}

		BOOL outgoing = [m[@"outgoing"] boolValue];
		NSString *timeStr = TGPeekTimeString([m[@"date"] doubleValue]);
		CGSize timeSize = timeStr.length ? [timeStr sizeWithFont:timeFont] : CGSizeZero;
		UIImage *ticks = outgoing ? [TGIcons ticksColour:[theme bubbleSecondaryColour:YES] read:YES] : nil;
		CGFloat tickW = ticks ? (ticks.size.width + TGMetricPadTiny) : TGMetricZero;
		CGFloat metaW = ceilf(timeSize.width) + tickW;
		CGFloat padH = TGMetricPadMedium;
		CGFloat padV = TGMetricPadSmall;
		CGFloat maxTextH = TGMetricLineSubhead * 3.0f;
		CGSize textFit = [text sizeWithFont:bodyFont
						  constrainedToSize:CGSizeMake(maxBubbleW - TGDoubled(padH), maxTextH)
							  lineBreakMode:NSLineBreakByTruncatingTail];
		CGFloat bw = MIN(maxBubbleW, MAX(ceilf(textFit.width), metaW + TGMetricPadSmall) + TGDoubled(padH));
		BOOL singleLine = textFit.height <= bodyFont.lineHeight + 2.0f;
		if (singleLine && metaW > 0 && bw + metaW + TGMetricPadSmall <= maxBubbleW) {
			bw = ceilf(textFit.width) + metaW + TGMetricPadSmall + TGDoubled(padH);
		}
		CGFloat bh = ceilf(textFit.height) + TGDoubled(padV) + (singleLine ? TGMetricZero : TGMetricLineMicro);
		if (y - bh < topLimit)
			break;

		CGFloat bx = outgoing ? (bodyW - TGMetricPadSmall - bw) : TGMetricPadSmall;
		UIView *bubble = [[UIView alloc] initWithFrame:CGRectMake(bx, y - bh, bw, bh)];
		bubble.tag = 0x7700;
		bubble.backgroundColor = outgoing ? [theme bubbleMineColour] : [theme bubbleTheirsColour];
		bubble.layer.cornerRadius = TGMetricCornerCard;

		CGFloat labelW = bw - TGDoubled(padH) - (singleLine && metaW > 0 ? metaW + TGMetricPadSmall : TGMetricZero);
		UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(padH, padV, labelW, ceilf(textFit.height))];
		lbl.backgroundColor = [UIColor clearColor];
		lbl.font = bodyFont;
		lbl.textColor = [theme primaryTextColour];
		lbl.numberOfLines = 3;
		lbl.lineBreakMode = NSLineBreakByTruncatingTail;
		lbl.text = text;
		[bubble addSubview:lbl];

		if (timeStr.length) {
			CGFloat metaY = bh - padV - TGMetricLineMicro + TGMetricBorderWidth;
			UILabel *tl = [[UILabel alloc] initWithFrame:CGRectMake(
					bw - padH - tickW - ceilf(timeSize.width), metaY,
					ceilf(timeSize.width), TGMetricLineMicro)];
			tl.backgroundColor = [UIColor clearColor];
			tl.font = timeFont;
			tl.textColor = [theme bubbleSecondaryColour:outgoing];
			tl.textAlignment = NSTextAlignmentRight;
			tl.text = timeStr;
			[bubble addSubview:tl];
			if (ticks) {
				UIImageView *tv = [[UIImageView alloc] initWithFrame:CGRectMake(
						bw - padH - ticks.size.width,
						metaY + TGCenteredOrigin(TGMetricLineMicro, ticks.size.height),
						ticks.size.width, ticks.size.height)];
				tv.image = ticks;
				[bubble addSubview:tv];
			}
		}

		[_bodyView addSubview:bubble];
		y -= bh + TGMetricPadTiny;
	}
}

@end

@implementation TGPresent

+ (UIViewController *)topControllerFrom:(UIViewController *)host {
	UIViewController *top = host ?: [UIApplication sharedApplication].keyWindow.rootViewController;
	while (top.presentedViewController && !top.presentedViewController.isBeingDismissed)
		top = top.presentedViewController;
	return top;
}

/// What a modal shows: the first screen of its stack, or the modal itself.
static Class TGPresentedClass(UIViewController *modal) {
	if ([modal isKindOfClass:UINavigationController.class])
		return [((UINavigationController *)modal).viewControllers.firstObject class];
	return modal.class;
}

/// iOS 6 throws when a modal is asked for while another one is still moving in
/// or out, and a heavy page can stretch that animation to seconds. The screen
/// waits its turn; after 5 s it is dropped, a tap can ask again.
static void TGPresentWhenSettled(UIViewController *controller, UIViewController *host, int triesLeft) {
	UIViewController *top = [TGPresent topControllerFrom:host];
	BOOL moving = top.isBeingPresented || top.isBeingDismissed
			|| top.presentedViewController != nil;
	if (!moving){
		[top presentViewController:controller animated:YES completion:nil];
		return;
	}
	// The second tap of a double tap: the same screen is already on its way in.
	if (top.isBeingPresented && TGPresentedClass(top) == TGPresentedClass(controller))
		return;
	if (triesLeft <= 0)
		return;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)),
			dispatch_get_main_queue(), ^{
		TGPresentWhenSettled(controller, host, triesLeft - 1);
	});
}

static const int kPresentTries = 50;

+ (UINavigationController *)presentModal:(UIViewController *)root
									kind:(TGModalKind)kind
									from:(UIViewController *)host {
	[TGPopupMenu dismiss];   // a menu never outlives the screen it opened
	UIViewController *top = [self topControllerFrom:host];
	if (!root || !top)
		return nil;
	TGBarRole role;
	if (TGModalDismissRole(kind, &role) && !root.navigationItem.leftBarButtonItem)
		root.navigationItem.leftBarButtonItem = [TGBarItem itemWithRole:role
				target:root action:@selector(tg_closeModal:)];
	TGNavController *nav = [[TGNavController alloc] initWithRootViewController:root];
	// A bare modal is a canvas (story viewer, player) and dresses its own bar.
	if (kind != TGModalBare)
		[[TGTheme shared] styleNavigationBar:nav.navigationBar];
	TGPresentWhenSettled(nav, host, kPresentTries);
	return nav;
}

+ (void)presentFlow:(UIViewController *)flow from:(UIViewController *)host {
	[TGPopupMenu dismiss];   // a menu never outlives the screen it opened
	UIViewController *top = [self topControllerFrom:host];
	if (flow && top)
		TGPresentWhenSettled(flow, host, kPresentTries);
}

+ (void)openController:(UIViewController *)controller from:(UIViewController *)host {
	[TGPopupMenu dismiss];   // a menu never outlives the screen it opened
	if (!controller || !host)
		return;
	UINavigationController *stack = host.navigationController;
	if (stack)
		[stack pushViewController:controller animated:YES];
	else
		[self presentModal:controller kind:TGModalInfo from:host];
}

static void TGPresentFade(UIView *view) {
	CATransition *fade = [CATransition animation];
	fade.type = kCATransitionFade;
	fade.duration = TGAnimationDurationNormal;
	[view.layer addAnimation:fade forKey:@"inPlace"];
}

+ (void)openInPlace:(UIViewController *)form from:(UIViewController *)host {
	[TGPopupMenu dismiss];
	UINavigationController *stack = host.navigationController;
	if (!stack){
		[self presentModal:form kind:TGModalForm from:host];
		return;
	}
	form.hidesBottomBarWhenPushed = YES;
	TGPresentFade(stack.view);
	[stack pushViewController:form animated:NO];
}

+ (void)closeInPlace:(UIViewController *)form {
	UINavigationController *stack = form.navigationController;
	if (stack.viewControllers.firstObject == form || !stack){
		[self dismissModal:form];
		return;
	}
	TGPresentFade(stack.view);
	[stack popViewControllerAnimated:NO];
}

+ (void)dismissModal:(UIViewController *)controller {
	UIViewController *modal = controller.navigationController ?: controller;
	UIViewController *presenter = modal.presentingViewController;
	if (presenter)
		[presenter dismissViewControllerAnimated:YES completion:nil];
}

+ (void)showMenu:(NSArray *)items
	 fromBarItem:(UIBarButtonItem *)item
			side:(TGBarSide)side
	onController:(UIViewController *)controller
		onChoice:(void (^)(NSInteger, NSString *))choice {
	UIView *host = controller.navigationController.view ?: controller.view;
	UIView *view = item.customView;
	if (!view && [item respondsToSelector:@selector(view)]){
		id v = [item valueForKey:@"view"];
		view = [v isKindOfClass:UIView.class] ? v : nil;
	}
	if (view.window && host){
		TGPresentCardFrom(items, view, host, choice);
		return;
	}
	CGRect frame = [TGBarItem frameOfItem:item onController:controller
									side:side inView:host];
	TGPresentCard(items, TGMenuAnchorUnder(frame), host, choice);
}

+ (void)showMenu:(NSArray *)items
		fromView:(UIView *)source
	onController:(UIViewController *)controller
		onChoice:(void (^)(NSInteger, NSString *))choice {
	[self showMenu:items previewTitle:nil previewBody:nil fromView:source onController:controller onChoice:choice];
}

+ (void)showMenu:(NSArray *)items
	previewTitle:(NSString *)previewTitle
	 previewBody:(NSString *)previewBody
		fromView:(UIView *)source
	onController:(UIViewController *)controller
		onChoice:(void (^)(NSInteger, NSString *))choice {
	UIView *host = controller.navigationController.view ?: controller.view;
	UIView *header = TGPresentPeekHeader(previewTitle, previewBody);
	if (source.window && host){
		TGPresentCardFromHeader(items, header, source, host, choice);
		return;
	}
	[TGPopupMenu showItems:items atPoint:TGMenuAnchorUnder(host.bounds) inView:host headerView:header reactions:nil
		  selectedReaction:nil onReaction:nil onDefaultReaction:nil onChoice:choice];
}

+ (void)showChatPeekMenu:(NSArray *)items
				   title:(NSString *)title
				subtitle:(NSString *)subtitle
				  avatar:(UIImage *)avatar
		 initialMessages:(NSArray *)messages
				loadMore:(void (^)(void (^deliver)(NSArray *messages)))loadMore
			  onOpenChat:(void (^)(void))openChat
			onController:(UIViewController *)controller
				onChoice:(void (^)(NSInteger index, NSString *title))choice {
	UIView *host = controller.tabBarController.view
			?: (controller.navigationController.view ?: controller.view);
	if (!host)
		return;

	UIView *dim = [[UIView alloc] initWithFrame:host.bounds];
	dim.backgroundColor = [[TGTheme shared] holdDimColour];
	dim.alpha = TGAlphaTransparent;
	[host addSubview:dim];
	TGMotionQuick(^{ dim.alpha = TGAlphaOpaque; }, nil);

	CGFloat w = host.bounds.size.width;
	CGFloat h = host.bounds.size.height;
	CGFloat peekW = w - TGDoubled(TGMetricPad);
	CGFloat peekH = (h <= 500.0f) ? 206.0f : 268.0f;
	CGFloat statusH = [UIApplication sharedApplication].statusBarFrame.size.height;
	CGFloat peekY = (h > 430.0f) ? (statusH + TGMetricPad) : TGMetricPad;
	CGFloat menuH = 0;
	[TGPopupMenu liftedRoomForItems:items headerView:nil reactions:nil above:NULL below:&menuH];
	peekH = TGChatPeekHeight(peekH, TGMetricRow, menuH, peekY, h - TGMetricPad);
	CGRect peekFrame = CGRectMake(TGMetricPad, peekY, peekW, peekH);

	TGChatPeekCard *peekCard = [[TGChatPeekCard alloc] initWithFrame:peekFrame
															   title:title
															subtitle:subtitle
															  avatar:avatar];
	peekCard.onOpenChat = openChat;
	[peekCard renderMessages:messages];

	if (loadMore) {
		__weak TGChatPeekCard *weakCard = peekCard;
		loadMore(^(NSArray *loaded){
			TGChatPeekCard *card = weakCard;
			if (card && loaded.count)
				[card renderMessages:loaded];
		});
	}

	[TGPopupMenu showItems:items
				anchoredAt:peekFrame
				liftedView:peekCard
					inView:host
				headerView:nil
				 reactions:nil
		  selectedReaction:nil
				onReaction:nil
		 onDefaultReaction:nil
				  onChoice:choice
				 onDismiss:^{
		TGMotionQuick(^{
			dim.alpha = TGAlphaTransparent;
			peekCard.alpha = TGAlphaTransparent;
		}, ^(BOOL finished){
			[dim removeFromSuperview];
			[peekCard removeFromSuperview];
		});
	}];
}

+ (void)showMenuTitles:(NSArray *)titles
	  destructiveIndex:(NSInteger)destructiveIndex
			  fromView:(UIView *)source
		  onController:(UIViewController *)controller
			  onChoice:(void (^)(NSInteger))choice {
	NSArray *items = TGMenuItems(titles, destructiveIndex);
	void (^pick)(NSInteger, NSString *) = ^(NSInteger index, NSString *title){
		if (choice)
			choice(index);
	};
	if (source.window){
		[self showMenu:items fromView:source onController:controller onChoice:pick];
		return;
	}
	// No source named: a list's chosen row is where the finger was.
	if ([controller isKindOfClass:UITableViewController.class]){
		UITableView *table = ((UITableViewController *)controller).tableView;
		NSIndexPath *path = table.indexPathForSelectedRow;
		UITableViewCell *cell = path ? [table cellForRowAtIndexPath:path] : nil;
		if (cell.window){
			[self showMenu:items fromView:cell onController:controller onChoice:pick];
			return;
		}
	}
	UIView *host = controller.navigationController.view ?: controller.view;
	TGPresentCard(items, CGPointMake(CGRectGetMidX(host.bounds), CGRectGetMidY(host.bounds)),
			host, pick);
}

+ (void)showList:(NSArray *)lines
		   title:(NSString *)title
destructiveIndex:(NSInteger)destructiveIndex
			from:(UIViewController *)host
		  onPick:(void (^)(NSInteger))onPick {
	TGRowsViewController *list = [[TGRowsViewController alloc] init];
	list.title = title;
	NSArray *entries = TGListEntries(lines, destructiveIndex);
	if (onPick){
		NSMutableArray *tappable = [NSMutableArray arrayWithCapacity:entries.count];
		__weak TGRowsViewController *weakList = list;
		[entries enumerateObjectsUsingBlock:^(NSDictionary *entry, NSUInteger i, BOOL *stop){
			NSMutableDictionary *row = [entry mutableCopy];
			row[@"tap"] = [^{
				TGRowsViewController *me = weakList;
				if (me.navigationController.viewControllers.count > 1)
					[me.navigationController popViewControllerAnimated:YES];
				else
					[self dismissModal:me];
				onPick((NSInteger)i);
			} copy];
			[tappable addObject:row];
		}];
		entries = tappable;
	} else {
		list.offersCopy = YES;
	}
	list.listRows = entries;
	[self openController:list from:[self navigationHostFor:host]];
}

/// The controller with a stack under `host`: a canvas hands its top
/// controller, which may be a modal on its own.
+ (UIViewController *)navigationHostFor:(UIViewController *)host {
	UIViewController *top = [self topControllerFrom:host];
	if ([top isKindOfClass:UINavigationController.class])
		return ((UINavigationController *)top).topViewController;
	return top;
}

+ (void)showMenu:(NSArray *)items
		 atPoint:(CGPoint)point
		  inView:(UIView *)host
		onChoice:(void (^)(NSInteger, NSString *))choice {
	if (host)
		TGPresentCard(items, point, host, choice);
}

+ (void)presentSystem:(UIViewController *)controller
				 from:(UIViewController *)host
		   sourceView:(UIView *)sourceView {
	if (controller && host)
		[self presentSystem:controller from:host sourceView:sourceView
					 helper:[[TGPresentHelper alloc] init]];
}

+ (void)presentSystem:(UIViewController *)controller
				 from:(UIViewController *)host
		   sourceView:(UIView *)sourceView
			   helper:(TGPresentHelper *)helper {
	UIViewController *top = [self topControllerFrom:host];
	UIView *anchor = sourceView ?: top.view;
	CGRect rect = TGPresentSourceRect(sourceView, anchor);
	// Only the library and the share sheet raise outside a popover; people,
	// document and music pickers and the camera stay full screen.
	BOOL library = [controller isKindOfClass:UIImagePickerController.class] &&
			((UIImagePickerController *)controller).sourceType
					!= UIImagePickerControllerSourceTypeCamera;
	BOOL share = [controller isKindOfClass:UIActivityViewController.class];
	if ((library || share) && TGPresentNeedsPopover()){
		UIPopoverController *popover = [[UIPopoverController alloc]
				initWithContentViewController:controller];
		popover.delegate = helper;
		helper.popover = popover;
		objc_setAssociatedObject(controller, &kTGPresentHelperKey, helper,
				OBJC_ASSOCIATION_RETAIN_NONATOMIC);
		[popover presentPopoverFromRect:rect inView:anchor
			   permittedArrowDirections:UIPopoverArrowDirectionAny animated:YES];
		return;
	}
	if ([controller respondsToSelector:@selector(popoverPresentationController)]){
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability"
		// ios7-guarded: respondsToSelector above, nil on a phone.
		UIPopoverPresentationController *pop = controller.popoverPresentationController;
#pragma clang diagnostic pop
		pop.sourceView = anchor;
		pop.sourceRect = rect;
	}
	TGPresentWhenSettled(controller, host, kPresentTries);
}

+ (void)dismissSystem:(UIViewController *)controller {
	[self dismissSystem:controller completion:nil];
}

+ (void)dismissSystem:(UIViewController *)controller completion:(void (^)(void))after {
	TGPresentHelper *helper = objc_getAssociatedObject(controller, &kTGPresentHelperKey);
	if (helper.popover){
		[helper.popover dismissPopoverAnimated:YES];
		helper.popover = nil;
		if (after)
			after();
		return;
	}
	[controller dismissViewControllerAnimated:YES completion:after];
}

+ (BOOL)pickMediaFrom:(UIViewController *)host
			   source:(TGMediaSource)source
			   videos:(BOOL)videos
		   sourceView:(UIView *)sourceView
			   onPick:(void (^)(NSDictionary *))onPick {
	UIImagePickerControllerSourceType type = source == TGMediaSourceCamera
			? UIImagePickerControllerSourceTypeCamera
			: UIImagePickerControllerSourceTypePhotoLibrary;
	if (!host || ![UIImagePickerController isSourceTypeAvailable:type])
		return NO;
	UIImagePickerController *picker = [[UIImagePickerController alloc] init];
	picker.sourceType = type;
	// Without the movie type the library shows photos only and the camera
	// takes stills only.
	picker.mediaTypes = videos ? @[(NSString *)kUTTypeImage, (NSString *)kUTTypeMovie]
			: @[(NSString *)kUTTypeImage];
	TGPresentHelper *helper = [[TGPresentHelper alloc] init];
	helper.onPick = onPick;
	picker.delegate = helper;
	objc_setAssociatedObject(picker, &kTGPresentHelperKey, helper,
			OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	// The camera is full screen on every iPad; only the library is a popover.
	if (source == TGMediaSourceCamera){
		TGPresentWhenSettled(picker, host, kPresentTries);
		return YES;
	}
	[self presentSystem:picker from:host sourceView:sourceView helper:helper];
	return YES;
}

+ (void)shareItems:(NSArray *)items
			  from:(UIViewController *)host
		sourceView:(UIView *)sourceView {
	if (!host || !items.count)
		return;
	UIActivityViewController *share = [[UIActivityViewController alloc]
			initWithActivityItems:items applicationActivities:nil];
	TGPresentHelper *helper = [[TGPresentHelper alloc] init];
	if (TGPresentNeedsPopover()){
		// iOS 6-7 leave a finished share sheet standing in its popover.
		__weak TGPresentHelper *weakHelper = helper;
		share.completionHandler = ^(NSString *activityType, BOOL completed){
			[weakHelper.popover dismissPopoverAnimated:YES];
			weakHelper.popover = nil;
		};
	}
	[self presentSystem:share from:host sourceView:sourceView helper:helper];
}

+ (BOOL)openDocument:(NSURL *)url
				from:(UIViewController *)host
		  sourceView:(UIView *)sourceView {
	if (!url || !host)
		return NO;
	TGPresentHelper *helper = [[TGPresentHelper alloc] init];
	helper.host = [self topControllerFrom:host];
	helper.document = [UIDocumentInteractionController interactionControllerWithURL:url];
	helper.document.delegate = helper;
	// One open document per screen: the next replaces it.
	objc_setAssociatedObject(host, &kTGPresentHelperKey, helper,
			OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	if ([helper.document presentPreviewAnimated:YES])
		return YES;
	UIView *anchor = sourceView ?: helper.host.view;
	CGRect rect = TGPresentSourceRect(sourceView, anchor);
	return [helper.document presentOpenInMenuFromRect:rect inView:anchor animated:YES];
}

+ (UIEdgeInsets)safeInsetsOfView:(UIView *)view {
	if (![view respondsToSelector:NSSelectorFromString(@"safeAreaInsets")])
		return UIEdgeInsetsZero;
	return [[view valueForKey:@"safeAreaInsets"] UIEdgeInsetsValue];
}

@end
