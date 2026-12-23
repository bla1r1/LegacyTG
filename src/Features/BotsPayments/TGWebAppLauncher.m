#import "TGWebAppLauncher.h"
#import "TGSnackbar.h"
#import "TGWebAppViewController.h"
#import "TGWebAppDevice.h"
#import "TGChatViewController.h"
#import "TGDevStore.h"
#import "TGChatListStore.h"
#import "TGAlertSheet.h"
#import "TGPresent.h"
#import "TGTheme.h"
#import "TGLocalization.h"
#import "TGStarsCheckout.h"
#import "TGSettingsStore.h"

BOOL TGWebAppTLSAvailable(void) {
	return [[UIDevice currentDevice].systemVersion compare:@"9.0" options:NSNumericSearch] != NSOrderedAscending;
}

/// What a request for the address answers with; launchId is 0 when Telegram
/// does not follow the session.
typedef void (^TGWebAppAnswer)(NSString *url, int64_t launchId, NSString *error);

static NSNumber *TGWebAppRGB(UIColor *colour) {
	CGFloat r = 0, g = 0, b = 0, a = 0;
	[colour getRed:&r green:&g blue:&b alpha:&a];
	return @((int32_t)(0xff000000u | ((uint32_t)lrintf(r * 255) << 16) |
			((uint32_t)lrintf(g * 255) << 8) | (uint32_t)lrintf(b * 255)));
}

@implementation TGWebAppLauncher

+ (void)openMainAppOfBot:(int64_t)botId name:(NSString *)name chat:(int64_t)chatId
		  startParameter:(NSString *)parameter mode:(NSString *)mode from:(UIViewController *)host {
	[self launchBot:botId name:name chat:chatId button:nil from:host request:^(TGWebAppAnswer answer){
		[[TGDevStore shared] mainWebAppForBot:botId chatId:chatId startParameter:parameter
				mode:mode completion:^(NSString *url, NSString *error){ answer(url, 0, error); }];
	}];
}

+ (void)openApp:(NSString *)shortName ofBot:(int64_t)botId name:(NSString *)name chat:(int64_t)chatId
 startParameter:(NSString *)parameter mode:(NSString *)mode from:(UIViewController *)host {
	[self launchBot:botId name:name chat:chatId button:nil from:host request:^(TGWebAppAnswer answer){
		[[TGDevStore shared] webAppLinkURLForBot:botId chatId:chatId shortName:shortName
				startParameter:parameter allowWrite:NO mode:mode
				completion:^(NSString *url, NSString *error){ answer(url, 0, error); }];
	}];
}

+ (void)openURL:(NSString *)address ofBot:(int64_t)botId name:(NSString *)name chat:(int64_t)chatId
		   from:(UIViewController *)host {
	[self launchBot:botId name:name chat:chatId button:nil from:host request:^(TGWebAppAnswer answer){
		[[TGDevStore shared] openWebAppInChat:chatId bot:botId url:address mode:@"fullSize"
				completion:^(NSDictionary *info, NSString *error){
			answer(info[@"url"], [info[@"launchId"] longLongValue], error);
		}];
	}];
}

+ (void)openSimpleURL:(NSString *)address ofBot:(int64_t)botId name:(NSString *)name
			   button:(NSString *)button from:(UIViewController *)host {
	[self launchBot:botId name:name chat:0 button:button from:host request:^(TGWebAppAnswer answer){
		[[TGDevStore shared] webAppURLForBot:botId url:address mode:@"fullSize"
				completion:^(NSString *url, NSString *error){ answer(url, 0, error); }];
	}];
}

+ (void)openGameURL:(NSString *)url title:(NSString *)title ofBot:(int64_t)botId
			   from:(UIViewController *)host {
	[self rememberTheme];
	[self showURL:url launch:0 bot:botId name:title chat:0 button:nil from:host];
}

/// The Mini App of a bot that decides on joins: it closes by itself when the
/// bot has answered.
+ (void)openGuardURL:(NSString *)url title:(NSString *)title ofBot:(int64_t)botId
				from:(UIViewController *)host {
	[self rememberTheme];
	__weak TGWebAppViewController *app = [self showURL:url launch:0 bot:botId name:title chat:0 button:nil from:host];
	__weak UIViewController *weakHost = host;
	__block id token = nil;
	token = [[NSNotificationCenter defaultCenter] addObserverForName:TGJoinRequestAnsweredNotification object:nil
			queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note){
		[[NSNotificationCenter defaultCenter] removeObserver:token];
		token = nil;
		BOOL queued = [note.userInfo[@"queued"] boolValue];
		[app closeThen:queued ? ^{
			UIViewController *from = weakHost;
			if (from.view.window)
				[TGSnackbar showInView:from.view text:TGLocalized(@"Request to join sent") seconds:3 onCommit:nil];
		} : nil];
	}];
}

/// The terms are asked once for each bot, as official does, then the app opens
/// at once.
+ (void)launchBot:(int64_t)botId name:(NSString *)name chat:(int64_t)chatId button:(NSString *)button
			 from:(UIViewController *)host request:(void (^)(TGWebAppAnswer))request {
	[self rememberTheme];
	__weak UIViewController *weakHost = host;
	void (^open)(void) = ^{
		request(^(NSString *url, int64_t launchId, NSString *error){
			dispatch_async(dispatch_get_main_queue(), ^{
				UIViewController *from = weakHost;
				if (!from.view.window)
					return;
				if (!url.length){
					[TGAlertSheet showMessage:error.length ? error : TGLocalized(@"An error occurred.")
										title:nil inView:from.view];
					return;
				}
				[self showURL:url launch:launchId bot:botId name:name chat:chatId button:button from:from];
			});
		});
	};

	NSString *key = [NSString stringWithFormat:@"TGWebAppTerms.%ld", (long)[TGChatListStore activeAccountSlot]];
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	if ([[defaults arrayForKey:key] containsObject:@(botId)]){
		open();
		return;
	}
	NSString *terms = [[TGLocalizedKey(@"WebApp.LaunchTermsConfirmation",
			@"By launching this mini app, you agree to the [Terms of Service for Mini Apps]().")
			stringByReplacingOccurrencesOfString:@"]()" withString:@""]
			stringByReplacingOccurrencesOfString:@"[" withString:@""];
	// telegram.org and most Mini App hosts take only AES-GCM ciphers, which
	// iOS gained in 9; the first launch says so instead of a blank page later.
	if (!TGWebAppTLSAvailable())
		terms = [terms stringByAppendingFormat:@"\n\n%@",
				TGLocalizedFormat(@"Mini Apps need iOS 9 or later and may not load on iOS %@.",
								  [UIDevice currentDevice].systemVersion)];
	[TGAlertSheet showConfirm:terms title:name action:@"Open App" destructive:NO inView:host.view onConfirm:^{
		[defaults setObject:[([defaults arrayForKey:key] ?: @[]) arrayByAddingObject:@(botId)] forKey:key];
		open();
	}];
}

+ (TGWebAppViewController *)showURL:(NSString *)url launch:(int64_t)launchId bot:(int64_t)botId name:(NSString *)name
		   chat:(int64_t)chatId button:(NSString *)button from:(UIViewController *)host {
	TGWebAppViewController *app = [[TGWebAppViewController alloc] initWithTitle:name URL:url];
	__weak UIViewController *weakHost = host;
	UIViewController *(^botChat)(void) = ^UIViewController *{
		TGChatViewController *chat = [[TGChatViewController alloc] init];
		chat.chatId = botId;
		chat.chatTitle = name;
		chat.hidesBottomBarWhenPushed = YES;
		return chat;
	};
	BOOL inBotChat = [host isKindOfClass:TGChatViewController.class] &&
			((TGChatViewController *)host).chatId == botId;
	if (!inBotChat)
		app.onOpenBot = ^{
			UIViewController *from = weakHost;
			if (from)
				[TGPresent openController:botChat() from:from];
		};
	app.onTelegramLink = ^(NSString *link){
		UIViewController *from = weakHost;
		// The chat knows every kind of link, so a screen that is not one opens
		// the link from the bot's chat.
		if (!from)
			return;
		if (![from isKindOfClass:TGChatViewController.class]){
			from = botChat();
			[TGPresent openController:from from:weakHost];
		}
		[(TGChatViewController *)from handleOpenLink:link];
	};
	if (button.length)
		app.onData = ^(NSString *data){
			[[TGDevStore shared] sendWebAppData:botId buttonText:button data:data completion:nil];
		};
	app.onCustomMethod = ^(NSString *method, NSString *parameters, void (^reply)(NSString *, NSString *)){
		[[TGDevStore shared] sendWebAppCustomRequest:botId method:method parameters:parameters
				completion:^(NSString *result, NSString *error){
			dispatch_async(dispatch_get_main_queue(), ^{ reply(result, error); });
		}];
	};
	TGWebAppDevice *device = [[TGWebAppDevice alloc] initWithBot:botId name:name];
	__weak TGWebAppViewController *weakApp = app;
	app.onDeviceEvent = ^BOOL(NSString *event, NSDictionary *data, UIView *view,
			void (^reply)(NSString *, NSDictionary *)){
		NSString *slug = [data[@"slug"] isKindOfClass:NSString.class] ? data[@"slug"] : nil;
		if ([event isEqualToString:@"web_app_open_invoice"] && slug.length){
			[TGStarsCheckout payInvoice:TGNamedInvoice(slug) media:nil place:name from:weakApp
								   done:^(NSString *status){
				reply(@"invoice_closed", @{@"slug" : slug, @"status" : status});
			}];
			return YES;
		}
		return [device handleEvent:event data:data inView:view reply:reply];
	};
	if (launchId){
		id sent = [[NSNotificationCenter defaultCenter] addObserverForName:TGWebAppMessageSentNotification
				object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n){
			if ([n.userInfo[@"launchId"] longLongValue] == launchId)
				[weakApp closeThen:nil];
		}];
		app.onClosed = ^{
			[[NSNotificationCenter defaultCenter] removeObserver:sent];
			[[TGDevStore shared] closeWebApp:launchId completion:nil];
		};
	}
	[TGPresent presentModal:app kind:TGModalInfo from:host];
	return app;
}

/// The page dresses itself in the client's colours, which travel with the
/// request for its address.
+ (void)rememberTheme {
	TGTheme *theme = [TGTheme shared];
	[[TGDevStore shared] setWebAppTheme:@{
		@"@type" : @"themeParameters",
		@"background_color"           : TGWebAppRGB([theme listBackgroundColour]),
		@"secondary_background_color" : TGWebAppRGB([theme groupedBackgroundColour]),
		@"header_background_color"    : TGWebAppRGB([theme barColour]),
		@"bottom_bar_background_color" : TGWebAppRGB([theme listBackgroundColour]),
		@"section_background_color"   : TGWebAppRGB([theme cardBackgroundColour]),
		@"section_separator_color"    : TGWebAppRGB([theme separatorColour]),
		@"text_color"                 : TGWebAppRGB([theme primaryTextColour]),
		@"accent_text_color"          : TGWebAppRGB([theme accentColour]),
		@"section_header_text_color"  : TGWebAppRGB([theme sectionHeaderColour]),
		@"subtitle_text_color"        : TGWebAppRGB([theme secondaryTextColour]),
		@"destructive_text_color"     : TGWebAppRGB([theme destructiveColour]),
		@"hint_color"                 : TGWebAppRGB([theme secondaryTextColour]),
		@"link_color"                 : TGWebAppRGB([theme accentColour]),
		@"button_color"               : TGWebAppRGB([theme accentColour]),
		@"button_text_color"          : TGWebAppRGB([theme onAccentColour]),
	}];
}

@end
