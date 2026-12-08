#import "TGWebAppViewController.h"
#import "TGWebAppEvents.h"
#import "TGAlertSheet.h"
#import "TGBarItem.h"
#import "TGPresent.h"
#import "TGStyle.h"
#import "TGTheme.h"
#import "TGLocalization.h"
#import "TGURLSafety.h"
#import "TGCapabilities.h"
#import "TGWebCompat.h"
#import "TGWebTLSProtocol.h"

static const NSTimeInterval kInjectInterval = 0.1;
/// A page that says nothing is shown once this has passed.
static const NSTimeInterval kRevealAfter = 10.0;

@interface TGWebAppViewController () <UIWebViewDelegate>
@end

@implementation TGWebAppViewController {
	NSString *_url;
	UIWebView *_web;
	NSTimer *_inject;
	UIView *_bottomBar;
	UIButton *_mainButton, *_secondaryButton;
	BOOL _backShown, _settingsShown, _asksBeforeClosing, _loaded, _closed, _fullscreen, _tlsSession;
	/// Official's full screen keeps Close and More as pills over the page.
	UIButton *_floatClose, *_floatMore;
	CGSize _toldSize;
}

- (instancetype)initWithTitle:(NSString *)title URL:(NSString *)url {
	if ((self = [super init])){
		self.title = title;
		_url = [url copy];
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	if ([TGCapabilities usesWebProtocol]){
		[TGWebTLSProtocol registerIfNeeded];
		[TGWebTLSProtocol beginWebViewSession];
		_tlsSession = YES;
	}
	_web = [[UIWebView alloc] initWithFrame:self.view.bounds];
	_web.delegate = self;
	_web.scalesPageToFit = NO;
	_web.allowsInlineMediaPlayback = YES;
	_web.mediaPlaybackRequiresUserAction = NO;
	_web.opaque = NO;
	_web.backgroundColor = [UIColor clearColor];
	[self.view addSubview:_web];

	_bottomBar = [[UIView alloc] initWithFrame:CGRectZero];
	_bottomBar.hidden = YES;
	[self.view addSubview:_bottomBar];
	_mainButton = [self addBottomButton:@selector(mainButtonTapped)];
	_secondaryButton = [self addBottomButton:@selector(secondaryButtonTapped)];

	self.navigationItem.rightBarButtonItem = [TGBarItem itemWithRole:TGBarRoleMore
			target:self action:@selector(showMore)];
	[self refreshLeftButton];
	[self applyTheme];
	[self load];
}

- (void)dealloc {
	[_inject invalidate];
	_web.delegate = nil;
	[_web stopLoading];
	if (_tlsSession){
		_tlsSession = NO;
		[TGWebTLSProtocol endWebViewSession];
	}
}

- (void)viewDidDisappear:(BOOL)animated {
	[super viewDidDisappear:animated];
	// Only when the app is going, not when a menu or a system sheet covers it.
	if (![self.navigationController isBeingDismissed] && !_closed)
		return;
	[self finish];
}

/// Once: the timer holds this controller, and Telegram is told the app closed.
- (void)finish {
	if (_fullscreen)
		[[UIApplication sharedApplication] setStatusBarHidden:NO withAnimation:UIStatusBarAnimationFade];
	[_inject invalidate];
	_inject = nil;
	_closed = YES;
	void (^closed)(void) = self.onClosed;
	self.onClosed = nil;
	if (closed)
		closed();
}

- (void)applyTheme {
	[super applyTheme];
	tg_web_compat_set_dark_mode([[TGTheme shared] isDark] ? 1 : 0);
	_bottomBar.backgroundColor = [[TGTheme shared] listBackgroundColour];
}

#pragma mark - layout

- (UIButton *)addBottomButton:(SEL)action {
	UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
	button.titleLabel.font = TGFontRowStrong();
	button.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
	button.layer.cornerRadius = TGMetricCornerControl;
	button.clipsToBounds = YES;
	button.hidden = YES;
	[button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
	[_bottomBar addSubview:button];
	return button;
}

- (void)viewDidLayoutSubviews {
	[super viewDidLayoutSubviews];
	CGSize size = self.view.bounds.size;
	NSMutableArray *shown = [NSMutableArray array];
	for (UIButton *button in @[_secondaryButton, _mainButton])
		if (!button.hidden)
			[shown addObject:button];
	CGFloat barH = shown.count ? TGMetricButtonLargeH + TGDoubled(TGMetricPad) : TGMetricZero;
	_bottomBar.hidden = !shown.count;
	_bottomBar.frame = CGRectMake(TGMetricZero, size.height - barH, size.width, barH);
	CGFloat x = TGMetricPad, width = shown.count
			? (size.width - TGMetricPad * (shown.count + 1)) / shown.count : TGMetricZero;
	for (UIButton *button in shown){
		button.frame = CGRectMake(x, TGMetricPad, width, TGMetricButtonLargeH);
		x += width + TGMetricPad;
	}
	_web.frame = CGRectMake(TGMetricZero, TGMetricZero, size.width, size.height - barH);
	if (_floatClose){
		[_floatClose sizeToFit];
		[_floatMore sizeToFit];
		CGFloat w = _floatClose.frame.size.width + TGDoubled(TGMetricPad);
		_floatClose.frame = CGRectMake(TGMetricPad, TGMetricPad, w, TGMetricButtonSmallH);
		w = _floatMore.frame.size.width + TGDoubled(TGMetricPad);
		_floatMore.frame = CGRectMake(size.width - TGMetricPad - w, TGMetricPad, w, TGMetricButtonSmallH);
	}
	if (!CGSizeEqualToSize(_toldSize, _web.frame.size)){
		_toldSize = _web.frame.size;
		[self sendViewport];
	}
}

#pragma mark - full screen

- (BOOL)prefersStatusBarHidden {
	return _fullscreen;
}

- (UIButton *)addFloatingButton:(NSString *)title action:(SEL)action {
	UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
	button.titleLabel.font = TGFontRowStrong();
	[button setTitle:title forState:UIControlStateNormal];
	[button setTitleColor:[[TGTheme shared] accentColour] forState:UIControlStateNormal];
	button.backgroundColor = [[TGTheme shared] listBackgroundColour];
	button.layer.cornerRadius = TGMetricCornerControl;
	button.hidden = YES;
	[button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:button];
	return button;
}

- (void)floatCloseTapped {
	if (_backShown) [self backTapped]; else [self closeTapped];
}

- (void)setFullscreen:(BOOL)on {
	if (_fullscreen == on){
		[self send:@"fullscreen_failed" data:@{@"error" : on ? @"ALREADY_FULLSCREEN" : @"UNSUPPORTED"}];
		return;
	}
	_fullscreen = on;
	if (!_floatClose){
		_floatClose = [self addFloatingButton:TGLocalized(@"Close") action:@selector(floatCloseTapped)];
		_floatMore = [self addFloatingButton:@"\u22EF" action:@selector(showMore)];
	}
	[_floatClose setTitle:TGLocalized(_backShown ? @"Back" : @"Close") forState:UIControlStateNormal];
	_floatClose.hidden = _floatMore.hidden = !on;
	[self.navigationController setNavigationBarHidden:on animated:YES];
	if ([self respondsToSelector:@selector(setNeedsStatusBarAppearanceUpdate)])
		[self setNeedsStatusBarAppearanceUpdate];
	[[UIApplication sharedApplication] setStatusBarHidden:on withAnimation:UIStatusBarAnimationFade];
	[self.view bringSubviewToFront:_floatClose];
	[self.view bringSubviewToFront:_floatMore];
	[self.view setNeedsLayout];
	[self send:@"fullscreen_changed" data:@{@"is_fullscreen" : @(on)}];
	[self send:@"content_safe_area_changed" data:[self contentSafeArea]];
}

/// In full screen the page keeps its own content below the pills.
- (NSDictionary *)contentSafeArea {
	CGFloat top = _fullscreen ? TGMetricButtonSmallH + TGDoubled(TGMetricPad) : TGMetricZero;
	return @{@"top" : @(top), @"bottom" : @0, @"left" : @0, @"right" : @0};
}

- (void)refreshLeftButton {
	self.navigationItem.leftBarButtonItem = [TGBarItem itemWithRole:_backShown ? TGBarRoleBack : TGBarRoleClose
			target:self action:_backShown ? @selector(backTapped) : @selector(closeTapped)];
}

#pragma mark - page

- (void)load {
	NSURL *url = [NSURL URLWithString:_url];
	if (!url){
		[self showFailure:nil];
		return;
	}
	_loaded = NO;
	_web.alpha = TGAlphaTransparent;
	[self setLoading:YES];
	[_web loadRequest:[TGWebTLSProtocol markedRequestForURL:url]];
	[_inject invalidate];
	_inject = [NSTimer scheduledTimerWithTimeInterval:kInjectInterval target:self
			selector:@selector(injectBridge) userInfo:nil repeats:YES];
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(reveal) object:nil];
	[self performSelector:@selector(reveal) withObject:nil afterDelay:kRevealAfter];
}

- (void)injectBridge {
	[_web stringByEvaluatingJavaScriptFromString:TGWebAppBridgeScript];
}

- (void)reveal {
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(reveal) object:nil];
	_loaded = YES;
	_web.alpha = TGAlphaOpaque;
	[self setLoading:NO];
}

- (void)showFailure:(NSString *)text {
	[self reveal];
	[TGAlertSheet showMessage:text.length ? text : TGLocalized(@"An error occurred.")
						title:nil inView:self.view];
}

- (BOOL)webView:(UIWebView *)webView shouldStartLoadWithRequest:(NSURLRequest *)request
 navigationType:(UIWebViewNavigationType)navigationType {
	NSURL *url = request.URL;
	NSString *scheme = url.scheme.lowercaseString;
	if ([scheme isEqualToString:TGWebAppScheme]){
		// Not from inside the delegate: the page's own turn has to end first.
		dispatch_async(dispatch_get_main_queue(), ^{ [self takeEvents]; });
		return NO;
	}
	if ([self openTelegramLink:url])
		return NO;
	BOOL allow = [@[@"http", @"https", @"about", @"data", @"blob"] containsObject:scheme ?: @""];
	if (allow && _tlsSession && ([scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"]))
		[TGWebTLSProtocol registerActiveDocumentURL:url];
	return allow;
}

- (void)webViewDidStartLoad:(UIWebView *)webView {
	[self injectBridge];
}

- (void)webViewDidFinishLoad:(UIWebView *)webView {
	[self injectBridge];
	if (webView.isLoading)
		return;
	[_inject invalidate];
	_inject = nil;
	[self reveal];
	[self sendViewport];
#if TG_DEV
	__weak TGWebAppViewController *wself = self;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		TGWebAppViewController *s = wself;
		if (!s || !s->_web) return;
		NSString *stat = [s->_web stringByEvaluatingJavaScriptFromString:@"window.__tgMod?window.__tgMod.stat():'no-mod'"];
		NSString *errs = [s->_web stringByEvaluatingJavaScriptFromString:@"(window.__tgErrs||[]).join(' | ')"];
		NSLog(@"TGWebApp JS [%@] %@ errs=%@", s->_url ?: @"", stat ?: @"", errs.length ? errs : @"none");
	});
#endif
}

- (void)webView:(UIWebView *)webView didFailLoadWithError:(NSError *)error {
	// -999 is a load replaced by the next one; 102 is a link we took ourselves.
	if (error.code == NSURLErrorCancelled || error.code == 102 || _loaded || _closed)
		return;
	[_inject invalidate];
	_inject = nil;
	[self showFailure:error.localizedDescription];
}

/// t.me and tg: links are Telegram's, whoever the page thinks will open them.
- (BOOL)openTelegramLink:(NSURL *)url {
	NSString *host = url.host.lowercaseString, *scheme = url.scheme.lowercaseString;
	if (![scheme isEqualToString:@"tg"] && ![@[@"t.me", @"telegram.me", @"telegram.dog"] containsObject:host ?: @""])
		return NO;
	void (^open)(NSString *) = self.onTelegramLink;
	[self closeThen:^{
		if (open)
			open(url.absoluteString);
	}];
	return YES;
}

#pragma mark - events

- (void)send:(NSString *)name data:(NSDictionary *)data {
	[_web stringByEvaluatingJavaScriptFromString:TGWebAppReceiveScript(name, data)];
}

- (void)sendViewport {
	if (_loaded)
		[self send:@"viewport_changed" data:@{@"width" : @(_web.frame.size.width),
				@"height" : @(_web.frame.size.height), @"is_expanded" : @YES, @"is_state_stable" : @YES}];
}

- (void)takeEvents {
	if (_closed)
		return;
	NSString *queue = [_web stringByEvaluatingJavaScriptFromString:TGWebAppDrainScript];
	for (NSDictionary *event in TGWebAppEventsFromQueue(queue)){
		if (_closed)
			return;
		[self handleEvent:event[@"name"] data:event[@"data"]];
	}
}

- (void)handleEvent:(NSString *)name data:(NSDictionary *)data {
	__weak typeof(self) weakSelf = self;
	if ([name isEqualToString:@"web_app_ready"]){
		[self reveal];
	} else if ([name isEqualToString:@"web_app_close"]){
		[self closeThen:nil];
	} else if ([name isEqualToString:@"web_app_request_viewport"]){
		_loaded = YES;
		[self sendViewport];
	} else if ([name isEqualToString:@"web_app_request_fullscreen"] ||
			   [name isEqualToString:@"web_app_exit_fullscreen"]){
		[self setFullscreen:[name isEqualToString:@"web_app_request_fullscreen"]];
	} else if ([name isEqualToString:@"web_app_request_safe_area"]){
		[self send:@"safe_area_changed" data:@{@"top" : @0, @"bottom" : @0, @"left" : @0, @"right" : @0}];
	} else if ([name isEqualToString:@"web_app_request_content_safe_area"]){
		[self send:@"content_safe_area_changed" data:[self contentSafeArea]];
	} else if ([name isEqualToString:@"web_app_request_theme"]){
		NSDictionary *params = TGWebAppThemeParams(_url);
		if (params)
			[self send:@"theme_changed" data:@{@"theme_params" : params}];
	} else if ([name isEqualToString:@"web_app_open_link"]){
		NSURL *url = [data[@"url"] isKindOfClass:NSString.class] ? [NSURL URLWithString:data[@"url"]] : nil;
		if ([@[@"http", @"https"] containsObject:url.scheme.lowercaseString ?: @""] && ![self openTelegramLink:url])
			TGOpenSafeExternalURL(url);
	} else if ([name isEqualToString:@"web_app_open_tg_link"]){
		NSString *path = data[@"path_full"];
		if ([path isKindOfClass:NSString.class] && [path hasPrefix:@"/"])
			[self openTelegramLink:[NSURL URLWithString:[@"https://t.me" stringByAppendingString:path]]];
	} else if ([name isEqualToString:@"web_app_setup_main_button"]){
		[self setUpButton:_mainButton data:data];
	} else if ([name isEqualToString:@"web_app_setup_secondary_button"]){
		[self setUpButton:_secondaryButton data:data];
	} else if ([name isEqualToString:@"web_app_setup_back_button"]){
		_backShown = [data[@"is_visible"] boolValue];
		[self refreshLeftButton];
	} else if ([name isEqualToString:@"web_app_setup_settings_button"]){
		_settingsShown = [data[@"is_visible"] boolValue];
	} else if ([name isEqualToString:@"web_app_setup_closing_behavior"]){
		_asksBeforeClosing = [data[@"need_confirmation"] boolValue];
	} else if ([name isEqualToString:@"web_app_set_background_color"]){
		UIColor *colour = [self colour:data[@"color"]];
		if (colour)
			self.view.backgroundColor = colour;
	} else if ([name isEqualToString:@"web_app_set_bottom_bar_color"]){
		UIColor *colour = [self colour:data[@"color"]];
		if (colour)
			_bottomBar.backgroundColor = colour;
	} else if ([name isEqualToString:@"web_app_hide_keyboard"]){
		[self.view endEditing:YES];
	} else if ([name isEqualToString:@"web_app_open_popup"]){
		NSArray *buttons = TGWebAppPopupButtons(data);
		[TGAlertSheet showAlertActions:[buttons valueForKey:@"title"]
				title:[data[@"title"] isKindOfClass:NSString.class] ? data[@"title"] : nil
				message:[data[@"message"] isKindOfClass:NSString.class] ? data[@"message"] : @""
				inView:self.view onAction:^(NSInteger index){
			NSString *picked = index >= 0 && index < (NSInteger)buttons.count ? buttons[(NSUInteger)index][@"id"] : @"";
			[weakSelf send:@"popup_closed" data:picked.length ? @{@"button_id" : picked} : @{}];
		}];
	} else if ([name isEqualToString:@"web_app_data_send"]){
		NSString *text = data[@"data"];
		void (^send)(NSString *) = self.onData;
		if (!send || ![text isKindOfClass:NSString.class])
			return;
		self.onData = nil;
		send(text);
		[self closeThen:nil];
	} else if ([name isEqualToString:@"web_app_invoke_custom_method"]){
		id request = data[@"req_id"] ?: @"";
		NSData *json = [data[@"params"] isKindOfClass:NSDictionary.class]
				? [NSJSONSerialization dataWithJSONObject:data[@"params"] options:0 error:nil] : nil;
		void (^reply)(NSString *, NSString *) = ^(NSString *result, NSString *error){
			id value = result.length ? [NSJSONSerialization JSONObjectWithData:
					[result dataUsingEncoding:NSUTF8StringEncoding]
					options:NSJSONReadingAllowFragments error:nil] : nil;
			[weakSelf send:@"custom_method_invoked" data:error.length || !value
					? @{@"req_id" : request, @"error" : error.length ? error : @"UNKNOWN_ERROR"}
					: @{@"req_id" : request, @"result" : value}];
		};
		if (self.onCustomMethod && [data[@"method"] isKindOfClass:NSString.class])
			self.onCustomMethod(data[@"method"], json
					? [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] : @"{}", reply);
		else
			reply(nil, @"UNSUPPORTED");
	} else if (!self.onDeviceEvent || !self.onDeviceEvent(name, data, self.view,
			^(NSString *answer, NSDictionary *body){ [weakSelf send:answer data:body]; })){
		NSDictionary *refusal = TGWebAppRefusal(name, data);
		if (refusal)
			[self send:refusal[@"name"] data:refusal[@"data"]];
	}
}

- (UIColor *)colour:(id)value {
	long rgb = TGWebAppColour(value);
	return rgb < 0 ? nil : TGColourFromRGB((uint32_t)rgb);
}

- (void)setUpButton:(UIButton *)button data:(NSDictionary *)data {
	NSString *text = [data[@"text"] isKindOfClass:NSString.class] ? data[@"text"] : @"";
	BOOL busy = [data[@"is_progress_visible"] boolValue];
	button.hidden = ![data[@"is_visible"] boolValue] || !text.length;
	button.enabled = !busy && (!data[@"is_active"] || [data[@"is_active"] boolValue]);
	button.alpha = button.enabled ? TGAlphaOpaque : TGAlphaDisabled;
	button.backgroundColor = [self colour:data[@"color"]] ?: [[TGTheme shared] accentColour];
	[button setTitleColor:[self colour:data[@"text_color"]] ?: [[TGTheme shared] onAccentColour]
				 forState:UIControlStateNormal];
	[button setTitle:busy ? TGLocalized(@"Loading...") : text forState:UIControlStateNormal];
	[self.view setNeedsLayout];
}

- (void)mainButtonTapped {
	[self send:@"main_button_pressed" data:nil];
}

- (void)secondaryButtonTapped {
	[self send:@"secondary_button_pressed" data:nil];
}

#pragma mark - bar

- (void)backTapped {
	[self send:@"back_button_pressed" data:nil];
}

- (void)closeTapped {
	if (!_asksBeforeClosing){
		[self closeThen:nil];
		return;
	}
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:TGLocalized(@"Changes that you made may not be saved.") title:self.title
					   action:TGLocalized(@"Close Anyway") destructive:YES inView:self.view
					onConfirm:^{ [weakSelf closeThen:nil]; }];
}

- (void)closeThen:(void (^)(void))after {
	if (_closed)
		return;
	_closed = YES;
	[_web stopLoading];
	[self.view endEditing:YES];
	[self.navigationController.presentingViewController dismissViewControllerAnimated:YES completion:^{
		[self finish];
		if (after)
			after();
	}];
}

- (void)showMore {
	NSMutableArray *titles = [NSMutableArray array];
	if (_settingsShown)
		[titles addObject:@"Settings"];
	if (self.onOpenBot)
		[titles addObject:@"Open Bot"];
	[titles addObjectsFromArray:@[@"Reload Page", @"Terms of Use", @"Privacy Policy"]];
	__weak typeof(self) weakSelf = self;
	[TGPresent showMenu:TGMenuItems(titles, -1) fromBarItem:self.navigationItem.rightBarButtonItem
				   side:TGBarSideRight onController:self onChoice:^(NSInteger index, NSString *title){
		TGWebAppViewController *me = weakSelf;
		if (!me || index < 0 || index >= (NSInteger)titles.count)
			return;
		NSString *picked = titles[(NSUInteger)index];
		if ([picked isEqualToString:@"Settings"])
			[me send:@"settings_button_pressed" data:nil];
		else if ([picked isEqualToString:@"Open Bot"])
			[me closeThen:me.onOpenBot];
		else if ([picked isEqualToString:@"Reload Page"])
			[me load];
		else
			TGOpenSafeExternalURL([NSURL URLWithString:[picked isEqualToString:@"Terms of Use"]
					? @"https://telegram.org/tos/mini-apps" : @"https://telegram.org/privacy-tpa"]);
	}];
}

@end
