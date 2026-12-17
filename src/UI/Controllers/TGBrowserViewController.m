//
// TGBrowserViewController.m - In-app web browser with iOS 6 skeuomorphic chrome
// and OpenSSL TLS 1.2/1.3 support on iOS 6-8.
//
#import "TGBrowserViewController.h"
#import "TGAlertSheet.h"
#import "TGBarItem.h"
#import "TGCapabilities.h"
#import "TGLocalization.h"
#import "TGPresent.h"
#import "TGSnackbar.h"
#import "TGStyle.h"
#import "TGTheme.h"
#import "TGIcons.h"
#import "TGURLSafety.h"
#import "TGMediaViewer.h"
#import "TGWebCompat.h"
#import "TGWebPageMedia.h"
#import "TGWebTLSClient.h"
#import "TGWebTLSProtocol.h"

#include <mach/mach.h>

static NSString * const kTGWebBrowserPrefKey = @"TGWebBrowserUseInApp";
static const CGFloat kTGProgressLoadingFraction = 0.65f;
static const CGFloat kTGTitleTopFraction = 0.55f;
static const CGFloat kTGToolbarGlyphSide = 20.0f;

static double TGResidentMemoryMB(void) {
	struct task_basic_info info;
	mach_msg_type_number_t count = TASK_BASIC_INFO_COUNT;
	if (task_info(mach_task_self(), TASK_BASIC_INFO, (task_info_t)&info, &count) == KERN_SUCCESS)
		return (double)info.resident_size / (1024.0 * 1024.0);
	return 0.0;
}

@interface TGBrowserViewController () <UIWebViewDelegate, UITextFieldDelegate, UIGestureRecognizerDelegate>
@end

@implementation TGBrowserViewController {
	NSURL *_initialURL;
	NSURL *_currentURL;
	NSString *_initialTitle;
	BOOL _tabMode;
	UITextField *_addressField;
	UIWebView *_web;
	UIView *_progressBar;
	UIView *_toolbar;
	UIView *_toolbarBorder;
	UIButton *_backButton;
	UIButton *_forwardButton;
	UIButton *_reloadButton;
	UIButton *_shareButton;
	UIButton *_safariButton;
	UIView *_titleContainer;
	UILabel *_titleLabel;
	UILabel *_hostLabel;
	NSInteger _fontPercent;
	BOOL _tlsSession;
	BOOL _loading;
	CFTimeInterval _loadStart;
	NSMutableData *_downloadCancel; // the running download's int32_t flag
}

#pragma mark - Preferences & Opening

+ (BOOL)useInAppBrowser {
	NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
	if ([ud objectForKey:kTGWebBrowserPrefKey] == nil)
		return YES;
	return [ud boolForKey:kTGWebBrowserPrefKey];
}

+ (void)setUseInAppBrowser:(BOOL)useInApp {
	NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
	[ud setBool:useInApp forKey:kTGWebBrowserPrefKey];
	[ud synchronize];
}

+ (void)openURL:(NSURL *)url from:(UIViewController *)host {
	if (!TGIsSafeExternalURL(url))
		return;
	NSString *scheme = url.scheme.lowercaseString;
	BOOL isWeb = [scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"];
	if (isWeb && host){
		NSString *domain = url.host.lowercaseString ?: @"";
		NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
		NSArray *external = [ud arrayForKey:@"TGWebBrowserExternalExceptions"];
		NSArray *inApp = [ud arrayForKey:@"TGWebBrowserInAppExceptions"];
		BOOL forceExternal = domain.length && [external containsObject:domain];
		BOOL forceInApp = domain.length && [inApp containsObject:domain];
		if (!forceExternal && (forceInApp || [self useInAppBrowser])){
			[self openURLInApp:url title:nil from:host];
			return;
		}
	}
	TGOpenSafeExternalURL(url);
}

+ (void)openURLInApp:(NSURL *)url title:(NSString *)title from:(UIViewController *)host {
	if (!TGIsSafeExternalURL(url))
		return;
	if (!host){
		TGOpenSafeExternalURL(url);
		return;
	}
	TGBrowserViewController *vc = [[TGBrowserViewController alloc] initWithURL:url title:title];
	[TGPresent presentModal:vc kind:TGModalInfo from:host];
}

+ (void)clearBrowserCookies {
	NSHTTPCookieStorage *storage = [NSHTTPCookieStorage sharedHTTPCookieStorage];
	for (NSHTTPCookie *cookie in [storage.cookies copy])
		[storage deleteCookie:cookie];
	[[NSURLCache sharedURLCache] removeAllCachedResponses];
	[TGWebTLSClient clearConnectionPool];
}

#pragma mark - Lifecycle

- (instancetype)initWithURL:(NSURL *)url title:(NSString *)title {
	if ((self = [super init])){
		_initialURL = url;
		_currentURL = url;
		_initialTitle = [title copy];
		_fontPercent = 100;
	}
	return self;
}

- (instancetype)initForTab {
	NSURL *home = [NSURL URLWithString:@"https://lite.duckduckgo.com"];
	if ((self = [self initWithURL:home title:TGLocalized(@"Web Browser")])){
		_tabMode = YES;
	}
	return self;
}

- (void)dealloc {
	_addressField.delegate = nil;
	if (_downloadCancel)
		__sync_fetch_and_or((volatile int32_t *)_downloadCancel.mutableBytes, 1);
	_web.delegate = nil;
	[_web stopLoading];
	if (_tlsSession){
		_tlsSession = NO;
		[TGWebTLSProtocol endWebViewSession];
	}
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
	_web.scalesPageToFit = YES;
	_web.allowsInlineMediaPlayback = YES;
	[self.view addSubview:_web];
	UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(pageTapped:)];
	tap.delegate = self;
	tap.cancelsTouchesInView = NO;
	[_web addGestureRecognizer:tap];

	_progressBar = [[UIView alloc] initWithFrame:CGRectZero];
	_progressBar.hidden = YES;
	[self.view addSubview:_progressBar];

	_toolbar = [[UIView alloc] initWithFrame:CGRectZero];
	[self.view addSubview:_toolbar];
	_toolbarBorder = [[UIView alloc] initWithFrame:CGRectZero];
	[_toolbar addSubview:_toolbarBorder];

	_backButton = [self addToolbarButtonWithLabel:TGLocalized(@"Back") action:@selector(goBackTapped)];
	_forwardButton = [self addToolbarButtonWithLabel:TGLocalized(@"Forward") action:@selector(goForwardTapped)];
	_reloadButton = [self addToolbarButtonWithLabel:TGLocalized(@"Reload") action:@selector(reloadOrStopTapped)];
	_shareButton = [self addToolbarButtonWithLabel:TGLocalized(@"Share") action:@selector(shareTapped)];
	_safariButton = [self addToolbarButtonWithLabel:TGLocalizedFormat(@"Open in %@", @"Safari") action:@selector(openInSafariTapped)];

	[self setupTitleView];
	if (!_tabMode){
		self.navigationItem.leftBarButtonItem = [TGBarItem itemWithRole:TGBarRoleClose
		                                                         target:self
		                                                         action:@selector(closeTapped)];
	}
	self.navigationItem.rightBarButtonItem = [TGBarItem itemWithRole:TGBarRoleMore
	                                                          target:self
	                                                          action:@selector(showMore)];

	[self applyTheme];
	[self updateChrome];
	[self loadURL:_initialURL];
}

- (void)setupTitleView {
	if (_tabMode){
		_addressField = [[UITextField alloc] initWithFrame:CGRectMake(TGMetricZero, TGMetricZero,
		                                                              TGMetricPadMasterWidth,
		                                                              TGMetricButtonSmallH)];
		_addressField.delegate = self;
		_addressField.font = TGFontSubhead();
		_addressField.placeholder = TGLocalized(@"Enter URL");
		_addressField.keyboardType = UIKeyboardTypeURL;
		_addressField.returnKeyType = UIReturnKeyGo;
		_addressField.autocapitalizationType = UITextAutocapitalizationTypeNone;
		_addressField.autocorrectionType = UITextAutocorrectionTypeNo;
		_addressField.clearButtonMode = UITextFieldViewModeWhileEditing;
		_addressField.borderStyle = UITextBorderStyleRoundedRect;
		_addressField.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
		self.navigationItem.titleView = _addressField;
		return;
	}
	_titleContainer = [[UIView alloc] initWithFrame:CGRectMake(TGMetricZero, TGMetricZero,
	                                                           TGMetricPadMasterWidth,
	                                                           TGMetricNavigationBarHeight)];
	_titleContainer.backgroundColor = [UIColor clearColor];

	_titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
	_titleLabel.backgroundColor = [UIColor clearColor];
	_titleLabel.font = TGFontBodyStrong();
	_titleLabel.textAlignment = NSTextAlignmentCenter;
	_titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
	[_titleContainer addSubview:_titleLabel];

	_hostLabel = [[UILabel alloc] initWithFrame:CGRectZero];
	_hostLabel.backgroundColor = [UIColor clearColor];
	_hostLabel.font = TGFontMicro();
	_hostLabel.textAlignment = NSTextAlignmentCenter;
	_hostLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
	[_titleContainer addSubview:_hostLabel];

	self.navigationItem.titleView = _titleContainer;
}

- (UIButton *)addToolbarButtonWithLabel:(NSString *)label action:(SEL)action {
	UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
	btn.accessibilityLabel = label;
	[btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
	[_toolbar addSubview:btn];
	return btn;
}

- (void)applyGlyph:(NSString *)name toButton:(UIButton *)btn {
	if (!btn)
		return;
	TGTheme *theme = [TGTheme shared];
	[btn setImage:[TGIcons glyphNamed:name colour:[theme accentColour] side:kTGToolbarGlyphSide]
	     forState:UIControlStateNormal];
	[btn setImage:[TGIcons glyphNamed:name colour:[theme secondaryTextColour] side:kTGToolbarGlyphSide]
	     forState:UIControlStateDisabled];
}

- (void)applyTheme {
	[super applyTheme];
	tg_web_compat_set_dark_mode([[TGTheme shared] isDark] ? 1 : 0);
	if (!_web)
		return;
	TGTheme *theme = [TGTheme shared];
	_web.backgroundColor = [theme listBackgroundColour];
	_progressBar.backgroundColor = [theme accentColour];
	_toolbar.backgroundColor = [theme listBackgroundColour];
	_toolbarBorder.backgroundColor = [theme separatorColour];
	_titleLabel.textColor = [theme barTitleColour];
	_hostLabel.textColor = [theme barSubtitleColour];
	if (_addressField){
		_addressField.textColor = [theme primaryTextColour];
		_addressField.backgroundColor = [theme inputFieldColour];
	}

	[self applyGlyph:@"backChevron" toButton:_backButton];
	[self applyGlyph:@"forwardChevron" toButton:_forwardButton];
	[self applyGlyph:(_loading ? @"close" : @"reload") toButton:_reloadButton];
	[self applyGlyph:@"share" toButton:_shareButton];
	[self applyGlyph:@"browser" toButton:_safariButton];
}

- (void)viewDidLayoutSubviews {
	[super viewDidLayoutSubviews];
	CGSize size = self.view.bounds.size;
	CGFloat barH = TGMetricNavigationBarHeight;
	_toolbar.frame = CGRectMake(TGMetricZero, size.height - barH, size.width, barH);
	_toolbarBorder.frame = CGRectMake(TGMetricZero, TGMetricZero, size.width, TGMetricHairline);
	_web.frame = CGRectMake(TGMetricZero, TGMetricZero, size.width, size.height - barH);

	NSArray *buttons = @[_backButton, _forwardButton, _reloadButton, _shareButton, _safariButton];
	CGFloat slotW = size.width / (CGFloat)buttons.count;
	for (NSUInteger i = 0; i < buttons.count; i++){
		UIButton *b = buttons[i];
		b.frame = CGRectMake(floorf(slotW * (CGFloat)i), TGMetricZero, ceilf(slotW), barH);
	}

	if (_titleContainer){
		CGFloat titleW = _titleContainer.bounds.size.width;
		CGFloat titleH = _titleContainer.bounds.size.height;
		CGFloat topH = floorf(titleH * kTGTitleTopFraction);
		_titleLabel.frame = CGRectMake(TGMetricZero, TGMetricPadTiny, titleW, topH);
		_hostLabel.frame = CGRectMake(TGMetricZero, topH, titleW, titleH - topH - TGMetricPadTiny);
	}

	if (!_progressBar.hidden){
		CGFloat pw = _loading ? floorf(size.width * kTGProgressLoadingFraction) : size.width;
		_progressBar.frame = CGRectMake(TGMetricZero, TGMetricZero, pw, TGMetricPadTiny);
	}
}

#pragma mark - Navigation & Loading

- (void)loadURL:(NSURL *)url {
	if (!url)
		return;
	_currentURL = url;
	_loadStart = CFAbsoluteTimeGetCurrent();
	[self updateChrome];
	[_web loadRequest:[TGWebTLSProtocol markedRequestForURL:url]];
}

- (void)setLoadingProgressVisible:(BOOL)loading {
	_loading = loading;
	[self applyGlyph:(loading ? @"close" : @"reload") toButton:_reloadButton];
	if (loading){
		_progressBar.hidden = NO;
		CGFloat pw = floorf(self.view.bounds.size.width * kTGProgressLoadingFraction);
		_progressBar.frame = CGRectMake(TGMetricZero, TGMetricZero, pw, TGMetricPadTiny);
	} else {
		_progressBar.hidden = YES;
	}
}

- (void)updateChrome {
	NSURL *u = _web.request.URL.absoluteString.length ? _web.request.URL : _currentURL;
	if (u)
		_currentURL = u;
	NSString *pageTitle = [_web stringByEvaluatingJavaScriptFromString:@"document.title"];
	if (!pageTitle.length)
		pageTitle = _initialTitle.length ? _initialTitle : (u.host ?: TGLocalized(@"Web Browser"));
	_titleLabel.text = pageTitle;
	_hostLabel.text = u.host ?: u.absoluteString;
	if (_addressField && !_addressField.isFirstResponder)
		_addressField.text = u.absoluteString ?: @"";
	_backButton.enabled = _web.canGoBack;
	_forwardButton.enabled = _web.canGoForward;
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
	[textField resignFirstResponder];
	NSString *input = [textField.text stringByTrimmingCharactersInSet:
	                   [NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (!input.length)
		return YES;
	NSURL *target = nil;
	if ([input rangeOfString:@"://"].location != NSNotFound){
		target = [NSURL URLWithString:input];
	} else if ([input rangeOfString:@" "].location == NSNotFound &&
	           [input rangeOfString:@"."].location != NSNotFound){
		target = [NSURL URLWithString:[@"https://" stringByAppendingString:input]];
	} else {
		NSString *q = [input stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding] ?: @"";
		target = [NSURL URLWithString:[NSString stringWithFormat:@"https://lite.duckduckgo.com/lite/?q=%@", q]];
	}
	if (target)
		[self loadURL:target];
	return YES;
}

- (void)applyFontSize {
	NSString *js = [NSString stringWithFormat:
	                @"document.documentElement.style.webkitTextSizeAdjust='%ld%%';",
	                (long)_fontPercent];
	[_web stringByEvaluatingJavaScriptFromString:js];
}

#pragma mark - Actions

- (void)closeTapped {
	[_web stopLoading];
	[TGPresent dismissModal:self];
}

- (void)goBackTapped {
	if (_web.canGoBack)
		[_web goBack];
}

- (void)goForwardTapped {
	if (_web.canGoForward)
		[_web goForward];
}

- (void)reloadOrStopTapped {
	if (_loading){
		[_web stopLoading];
		[self setLoadingProgressVisible:NO];
	} else if (_web.request.URL.absoluteString.length){
		[_web reload];
	} else {
		[self loadURL:_currentURL ?: _initialURL];
	}
}

- (void)shareTapped {
	NSURL *u = _currentURL ?: _initialURL;
	if (u)
		[TGPresent shareItems:@[u] from:self sourceView:_shareButton];
}

- (void)openInSafariTapped {
	NSURL *u = _currentURL ?: _initialURL;
	if (u)
		TGOpenSafeExternalURL(u);
}

- (void)copyLinkTapped {
	NSURL *u = _currentURL ?: _initialURL;
	if (!u.absoluteString.length)
		return;
	[UIPasteboard generalPasteboard].string = u.absoluteString;
	[TGSnackbar showInView:self.view
	                  text:TGLocalized(@"Link copied to clipboard.")
	               seconds:2
	              onCommit:nil];
}

#pragma mark - Photos and videos of the page

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer
shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
	return YES;      // the page keeps its own taps, scrolling and zoom
}

/// A tap on a picture or a video that is not a link opens it in the viewer,
/// among the others of the page.
- (void)pageTapped:(UITapGestureRecognizer *)tap {
	CGPoint at = [tap locationInView:_web];
	CGSize size = _web.bounds.size;
	if (size.width >= 1 && size.height >= 1)
		[self openMediaAt:CGPointMake(at.x / size.width, at.y / size.height)];
}

/// `at` is a part of the visible page, 0..1 each way.
- (void)openMediaAt:(CGPoint)at {
	NSString *answer = [_web stringByEvaluatingJavaScriptFromString:TGWebPageMediaScript(at.x, at.y)];
	for (NSNumber *videos in @[@NO, @YES]){
		NSInteger index = NSNotFound;
		NSArray *items = TGWebPageMediaItems(answer, videos.boolValue, _currentURL.host, &index);
		if (index != NSNotFound){
			[TGMediaViewer presentItems:items startAt:index inChat:0];
			return;
		}
	}
}

- (NSArray *)pageMediaVideos:(BOOL)videos {
	return TGWebPageMediaItems([_web stringByEvaluatingJavaScriptFromString:TGWebPageMediaScript(-1, -1)],
			videos, _currentURL.host, NULL);
}

- (void)showMore {
	NSString *openSafari = TGLocalizedFormat(@"Open in %@", @"Safari");
	NSString *larger = [NSString stringWithFormat:@"A+ (%ld%%)", (long)MIN(_fontPercent + 15, 160)];
	NSString *smaller = [NSString stringWithFormat:@"A- (%ld%%)", (long)MAX(_fontPercent - 15, 70)];
	NSArray *photos = [self pageMediaVideos:NO], *videos = [self pageMediaVideos:YES];
	NSArray *titles = @[
		TGLocalized(@"Reload"),
		TGLocalized(@"Share"),
		TGLocalized(@"Copy Link"),
		openSafari,
		larger,
		smaller,
	];
	// A picture in a link is opened from here: its tap belongs to the link.
	NSMutableArray *media = [NSMutableArray array];
	if (photos.count)
		[media addObject:photos];
	if (videos.count)
		[media addObject:videos];
	for (NSArray *items in media)
		titles = [titles arrayByAddingObject:TGLocalized(items == photos ? @"Photos" : @"Videos")];
	NSInteger firstMedia = (NSInteger)(titles.count - media.count);
	__weak typeof(self) weakSelf = self;
	[TGPresent showMenu:TGMenuItems(titles, -1)
	        fromBarItem:self.navigationItem.rightBarButtonItem
	               side:TGBarSideRight
	       onController:self
	           onChoice:^(NSInteger index, NSString *title){
		TGBrowserViewController *me = weakSelf;
		if (!me || index < 0)
			return;
		if (index >= firstMedia){
			[TGMediaViewer presentItems:media[(NSUInteger)(index - firstMedia)] startAt:0 inChat:0];
			return;
		}
		switch (index){
			case 0:
				[me reloadOrStopTapped];
				break;
			case 1:
				[me shareTapped];
				break;
			case 2:
				[me copyLinkTapped];
				break;
			case 3:
				[me openInSafariTapped];
				break;
			case 4:
				me->_fontPercent = MIN(me->_fontPercent + 15, 160);
				[me applyFontSize];
				break;
			case 5:
				me->_fontPercent = MAX(me->_fontPercent - 15, 70);
				[me applyFontSize];
				break;
			default:
				break;
		}
	}];
}

#pragma mark - Downloads

+ (BOOL)isDownloadableURL:(NSURL *)url {
	NSString *host = url.host.lowercaseString ?: @"";
	NSString *path = url.path.lowercaseString ?: @"";
	if ([host isEqualToString:@"codeload.github.com"] ||
	    [host hasSuffix:@".githubusercontent.com"] && [path rangeOfString:@"/releases/"].location != NSNotFound)
		return YES;
	if ([host isEqualToString:@"github.com"] &&
	    ([path rangeOfString:@"/releases/download/"].location != NSNotFound ||
	     [path rangeOfString:@"/archive/"].location != NSNotFound))
		return YES;
	NSString *ext = path.pathExtension;
	if (!ext.length)
		return NO;
	static NSSet *kDownloadExts = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		kDownloadExts = [NSSet setWithArray:@[
			@"zip", @"tar", @"gz", @"tgz", @"bz2", @"xz", @"7z", @"rar",
			@"ipa", @"deb", @"dmg", @"pkg", @"apk", @"exe", @"msi",
			@"epub", @"mp3", @"m4a", @"wav", @"flac", @"mp4", @"mov",
			@"doc", @"docx", @"xls", @"xlsx", @"ppt", @"pptx",
		]];
	});
	return [kDownloadExts containsObject:ext];
}

- (void)promptDownloadURL:(NSURL *)url {
	if (!url)
		return;
	NSString *name = TGSafeDownloadName(url.lastPathComponent) ?: (url.host ?: @"file");
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:TGLocalizedFormat(@"Do you want to download \"%@\"?", name)
	                    title:TGLocalized(@"Download")
	                   action:TGLocalized(@"Download")
	              destructive:NO
	                   inView:self.view
	                onConfirm:^{
		[weakSelf startDownloadURL:url fallbackName:name];
	}];
}

- (void)startDownloadURL:(NSURL *)url fallbackName:(NSString *)fallbackName {
	// The worker holds the flag and not the screen: closing the browser then
	// cancels the download, and the web view is never released off main.
	NSMutableData *cancel = [NSMutableData dataWithLength:sizeof(int32_t)];
	_downloadCancel = cancel;
	[TGSnackbar showInView:self.view
	                  text:TGLocalizedFormat(@"Downloading %@...", fallbackName)
	               seconds:3
	              onCommit:nil];

	NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject
			?: NSTemporaryDirectory();
	NSString *downloadsDir = [docs stringByAppendingPathComponent:@"Downloads"];
	NSString *tmpPath = [downloadsDir stringByAppendingPathComponent:
	                     [NSString stringWithFormat:@".part-%u-%@", arc4random(), fallbackName]];

	__weak typeof(self) weakSelf = self;
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		NSString *suggested = nil;
		NSError *err = [TGWebTLSClient downloadURL:url
		                                    toPath:tmpPath
		                                cancelFlag:(volatile int32_t *)cancel.mutableBytes
		                                onProgress:nil
		                             suggestedName:&suggested];
		NSString *finalName = suggested.length ? suggested : fallbackName;
		NSString *finalPath = [downloadsDir stringByAppendingPathComponent:finalName];
		if (!err){
			NSFileManager *fm = [NSFileManager defaultManager];
			[fm removeItemAtPath:finalPath error:nil];
			[fm moveItemAtPath:tmpPath toPath:finalPath error:nil];
			NSDictionary *attrs = [fm attributesOfItemAtPath:finalPath error:nil];
			NSLog(@"TGBrowser: downloaded %@ (%llu bytes)", finalName,
			      (unsigned long long)[attrs fileSize]);
		}
		dispatch_async(dispatch_get_main_queue(), ^{
			TGBrowserViewController *me = weakSelf;
			if (!me)
				return;
			if (err){
				if (err.code != NSURLErrorCancelled){
					[TGAlertSheet showMessage:err.localizedDescription ?: TGLocalized(@"An error occurred.")
					                    title:TGLocalized(@"Download")
					                   inView:me.view];
				}
				return;
			}
			[TGPresent openDocument:[NSURL fileURLWithPath:finalPath]
			                   from:me
			             sourceView:me.view];
		});
	});
}

#pragma mark - UIWebViewDelegate

- (BOOL)webView:(UIWebView *)webView shouldStartLoadWithRequest:(NSURLRequest *)request
 navigationType:(UIWebViewNavigationType)navigationType {
	NSURL *url = request.URL;
	NSString *scheme = url.scheme.lowercaseString;
	NSString *host = url.host.lowercaseString;

	if ([scheme isEqualToString:@"tg"] ||
	    [@[@"t.me", @"telegram.me", @"telegram.dog"] containsObject:host ?: @""]){
		if (self.onTelegramLink){
			void (^open)(NSString *) = self.onTelegramLink;
			[TGPresent dismissModal:self];
			open(url.absoluteString);
			return NO;
		}
	}

	if ([scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"]){
		if (navigationType == UIWebViewNavigationTypeLinkClicked &&
		    [TGBrowserViewController isDownloadableURL:url]){
			[self promptDownloadURL:url];
			return NO;
		}
		if (_tlsSession)
			[TGWebTLSProtocol registerActiveDocumentURL:url];
		if ([url.absoluteString isEqualToString:request.mainDocumentURL.absoluteString])
			_currentURL = url;
		return YES;
	}
	if ([scheme isEqualToString:@"about"] || [scheme isEqualToString:@"data"])
		return YES;

	// tel:, mailto:, etc. go to the OS.
	if (TGIsSafeExternalURL(url))
		TGOpenSafeExternalURL(url);
	return NO;
}

- (void)webViewDidStartLoad:(UIWebView *)webView {
	[self setLoadingProgressVisible:YES];
	[self updateChrome];
}

- (void)webViewDidFinishLoad:(UIWebView *)webView {
	if (!webView.isLoading){
		[self setLoadingProgressVisible:NO];
		if (_fontPercent != 100)
			[self applyFontSize];
		[self updateChrome];
		if (_loadStart > 0){
			long ms = (long)((CFAbsoluteTimeGetCurrent() - _loadStart) * 1000.0);
			_loadStart = 0;
			NSLog(@"TGBrowser: loaded %@ in %ldms mem=%.1fMB title=\"%@\"",
			      _currentURL.absoluteString, ms, TGResidentMemoryMB(), _titleLabel.text ?: @"");
		}
#if TG_DEV
		__weak UIWebView *wv = webView;
		NSString *hostCopy = [_currentURL.host copy] ?: @"";
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
			UIWebView *w = wv;
			if (!w) return;
			NSString *stat = [w stringByEvaluatingJavaScriptFromString:@"window.__tgMod?window.__tgMod.stat():'no-mod'"];
			NSString *errs = [w stringByEvaluatingJavaScriptFromString:@"(window.__tgErrs||[]).join(' | ')"];
			NSLog(@"TGBrowser JS [%@] %@ errs=%@", hostCopy, stat ?: @"", errs.length ? errs : @"none");
		});
#endif
	}
}

- (void)webView:(UIWebView *)webView didFailLoadWithError:(NSError *)error {
	if (error.code == NSURLErrorCancelled)
		return;
	// WebKit 102 ("Frame load interrupted") fires when a server serves a binary
	// attachment (Content-Disposition: attachment) that UIWebView cannot render.
	if (error.code == 102){
		NSURL *failing = error.userInfo[NSURLErrorFailingURLErrorKey];
		if (!failing){
			NSString *s = error.userInfo[NSURLErrorFailingURLStringErrorKey];
			if (s.length)
				failing = [NSURL URLWithString:s];
		}
		NSString *sc = failing.scheme.lowercaseString;
		if (failing && ([sc isEqualToString:@"http"] || [sc isEqualToString:@"https"])){
			[self setLoadingProgressVisible:NO];
			[self promptDownloadURL:failing];
		}
		return;
	}
	[self setLoadingProgressVisible:NO];
	[self updateChrome];
	NSLog(@"TGBrowser: error %@ code=%ld (%@)",
	      _currentURL.absoluteString, (long)error.code, error.localizedDescription);
	[TGAlertSheet showMessage:error.localizedDescription ?: TGLocalized(@"An error occurred.")
	                    title:_currentURL.host ?: TGLocalized(@"Web Browser")
	                   inView:self.view];
}

@end
