#import "TGSiteLogin.h"
#import "TGAlertSheet.h"
#import "TGBarItem.h"
#import "TGDevStore.h"
#import "TGLocalization.h"
#import "TGMessageStore.h"
#import "TGPageViewController.h"
#import "TGPresent.h"
#import "TGProfileStore.h"
#import "TGRows.h"
#import "TGSnackbar.h"
#import "TGURLSafety.h"

@interface TGSiteLogin ()
+ (void)askEmoji:(NSDictionary *)info message:(NSString *)message from:(UIViewController *)from
		  picked:(void (^)(NSString *code))picked;
+ (void)failed:(NSDictionary *)info from:(UIViewController *)host;
@end

@interface TGSiteLoginPage : TGPageViewController
@property (nonatomic, copy) NSDictionary *info;
@property (nonatomic, copy) NSString *url;
@property (nonatomic, copy) NSString *matchCode;
@property (nonatomic, assign) BOOL allowMessages;
- (void)accept;
@end

/// The official strings mark bold with ** and links with []().
static NSString *TGPlainLoginText(NSString *text) {
	for (NSString *mark in @[@"**", @"[", @"]()"])
		text = [text stringByReplacingOccurrencesOfString:mark withString:@""];
	return text;
}

static NSString *TGLoginSource(NSDictionary *info) {
	NSString *app = info[@"appName"];
	if ([info[@"fromApp"] boolValue])
		return app.length ? app : TGLocalized(@"Unverified App");
	return info[@"domain"];
}

@implementation TGSiteLogin

+ (void)openRequest:(NSString *)url from:(UIViewController *)host {
	__weak UIViewController *weakHost = host;
	[[TGDevStore shared] oauthLinkInfo:url origin:@"" completion:^(NSDictionary *info, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			UIViewController *from = weakHost;
			if (!from)
				return;
			if (!info) {
				[TGAlertSheet showMessage:TGLocalized(@"Please try logging in again.")
									title:TGLocalized(@"Login Failed") inView:from.view];
				return;
			}
			if (![info[@"matchCodeFirst"] boolValue] || ![info[@"matches"] count]) {
				[self confirm:info url:url code:nil from:from];
				return;
			}
			[self askEmoji:info message:TGLocalizedFormat(@"Telegram wants to make sure it's really you trying to log in to **%@**.",
					TGLoginSource(info)) from:from picked:^(NSString *code){
				[[TGDevStore shared] checkOauthMatchCode:code forURL:url completion:^(BOOL ok, NSString *failure){
					dispatch_async(dispatch_get_main_queue(), ^{
						if (ok)
							[self confirm:info url:url code:code from:weakHost];
						else
							[self failed:info from:weakHost];
					});
				}];
			}];
		});
	}];
}

+ (void)askEmoji:(NSDictionary *)info message:(NSString *)message from:(UIViewController *)from
		  picked:(void (^)(NSString *code))picked {
	NSArray *codes = info[@"matches"];
	NSString *title = [TGLocalized(@"Tap the emoji shown\non your other device")
			stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
	[TGAlertSheet showChoices:codes title:title message:TGPlainLoginText(message) destructiveIndex:-1
					   inView:from.view onChoice:^(NSInteger index){
		if (index >= 0 && index < (NSInteger)codes.count)
			picked(codes[(NSUInteger)index]);
	}];
}

+ (void)confirm:(NSDictionary *)info url:(NSString *)url code:(NSString *)code from:(UIViewController *)host {
	if (!host)
		return;
	TGPageTemplate *template = [TGPageTemplate templateWithKind:TGPageKindForm];
	template.title = TGLocalized(@"Log In");
	template.headerTitle = TGPlainLoginText(TGLocalizedFormat(@"Log in to **%@**", TGLoginSource(info)));
	template.headerText = [TGPlainLoginText([info[@"fromApp"] boolValue]
			? TGLocalized(@"This app will receive your **name**,\n**username** and **profile photo**.")
			: TGLocalized(@"This site will receive your **name**,\n**username** and **profile photo**."))
			stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
	template.barActionTitle = TGLocalized(@"Log In");
	TGSiteLoginPage *page = [[TGSiteLoginPage alloc] initWithTemplate:template];
	page.info = info;
	page.url = url;
	page.matchCode = code;
	page.allowMessages = YES;
	__weak TGSiteLoginPage *weakPage = page;
	page.onBarAction = ^{ [weakPage accept]; };

	NSMutableArray *place = [NSMutableArray array];
	NSMutableArray *device = [NSMutableArray array];
	for (NSString *key in @[@"platform", @"browser"])
		if ([info[key] length])
			[device addObject:info[key]];
	if (device.count)
		[place addObject:TGSubtitleRow(TGLocalized(@"Device"), [device componentsJoinedByString:@", "], nil)];
	if ([info[@"ip"] length])
		[place addObject:TGSubtitleRow(TGLocalized(@"IP Address"), [info[@"location"] length]
				? [NSString stringWithFormat:@"%@ (%@)", info[@"ip"], info[@"location"]] : info[@"ip"], nil)];
	NSMutableArray *sections = [NSMutableArray array];
	if (place.count)
		[sections addObject:TGSection(nil, TGLocalized(@"This login attempt came from the device above."), place)];
	if ([info[@"askWrite"] boolValue]) {
		NSString *bot = [[TGMessageStore shared] nameForUserId:[info[@"botUserId"] longLongValue]];
		[sections addObject:TGSection(nil, bot.length
				? TGLocalizedFormat(@"This will allow %@ to message you.", bot) : nil,
				@[TGSwitchRow(TGLocalized(@"Allow Messages"), YES, ^(BOOL on){ weakPage.allowMessages = on; })])];
	}
	page.sections = sections;
	[TGPresent presentModal:page kind:TGModalForm from:host];
}

+ (void)failed:(NSDictionary *)info from:(UIViewController *)host {
	if (host)
		[TGAlertSheet showMessage:TGPlainLoginText(TGLocalizedFormat(@"Please try logging in to [%@]() again.", TGLoginSource(info)))
							title:TGLocalized(@"Login Failed") inView:host.view];
}

@end

@implementation TGSiteLoginPage

/// Leaving the page is an answer too: the site is told no.
- (void)viewDidLoad {
	[super viewDidLoad];
	self.navigationItem.leftBarButtonItem = [TGBarItem itemWithRole:TGBarRoleCancel target:self action:@selector(decline)];
}

- (void)decline {
	[[TGDevStore shared] declineOauthRequest:self.url completion:nil];
	[TGPresent dismissModal:self];
}

- (void)accept {
	NSArray *codes = self.info[@"matches"];
	if (self.matchCode || !codes.count) {
		[self askPhoneNumber];
		return;
	}
	__weak typeof(self) weakSelf = self;
	[TGSiteLogin askEmoji:self.info message:TGLocalized(@"Telegram wants to make sure it's really you.")
					 from:self picked:^(NSString *code){
		weakSelf.matchCode = code;
		[weakSelf askPhoneNumber];
	}];
}

- (void)askPhoneNumber {
	if (![self.info[@"askPhone"] boolValue]) {
		[self finishWithPhone:NO];
		return;
	}
	__weak typeof(self) weakSelf = self;
	NSString *phone = [TGProfileStore shared].me[@"phone"] ?: @"";
	if (phone.length && ![phone hasPrefix:@"+"])
		phone = [@"+" stringByAppendingString:phone];
	[TGAlertSheet showAlertActions:@[TGLocalized(@"Deny"), TGLocalized(@"Allow")]
							 title:TGLocalized(@"Phone Number")
						   message:TGPlainLoginText(TGLocalizedFormat(@"**%1$@** wants to access your phone number **%2$@**.\n\nAllow access?",
								TGLoginSource(self.info), phone))
							inView:self.view onAction:^(NSInteger index){
		[weakSelf finishWithPhone:index == 1];
	}];
}

- (void)finishWithPhone:(BOOL)sharePhone {
	NSDictionary *info = self.info;
	BOOL refused = [info[@"askPhone"] boolValue] && !sharePhone;
	[[TGDevStore shared] acceptOauthRequest:self.url matchCode:self.matchCode ?: @""
						   allowWriteAccess:[info[@"askWrite"] boolValue] && self.allowMessages
					 allowPhoneNumberAccess:sharePhone completion:^(NSString *link, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			UIViewController *under = self.navigationController.presentingViewController;
			[TGPresent dismissModal:self];
			if (error) {
				[TGSiteLogin failed:info from:under];
				return;
			}
			NSString *said = refused
					? TGLocalizedFormat(@"You are logged in to [%@](), but you didn't grant access to your phone number.", TGLoginSource(info))
					: TGLocalizedFormat(@"You are now logged in to [%@]().", TGLoginSource(info));
			if (under)
				[TGSnackbar showInView:under.view text:TGPlainLoginText(said) seconds:3 onCommit:nil];
			if (link.length)
				TGOpenSafeExternalURL([NSURL URLWithString:link]);
		});
	}];
}

@end
