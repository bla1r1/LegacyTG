#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import "TGSiteLogin.h"
#import "TGEditPeerViewController.h"
#import "TGEmojiAvatarViewController.h"
#import "TGPresent.h"
#import "TGMediaViewer.h"
#import "TGChatViewControllerInternal.h"
//
// AppDelegate+Walk.m
//
#import "TGGiftShopViewController.h"
#import "TGStoryViewerViewController.h"
#import "TGInstantViewController.h"
#import "TGAccountQRViewController.h"
#import "TGGiftViewController.h"
#import "TGGiftCraftViewController.h"
#import "TGGiftFormViewControllers.h"
#import "TGGiftShopLogic.h"
#import "TGReportViewController.h"
#import "TGAvatarPicker.h"
#import "TGGiftCollectionPages.h"
#import "TGProfileAudioViewController.h"
#import "TGWebAppDevice.h"
#import "TGProfileViewController.h"
#import "TGProfileHeaderView.h"
#import "TGProfileViewControllerInternal.h"
#import "TGWebAppViewController.h"
#import "AppDelegate+Walk.h"
#import "TGClient.h"
#import "TGClientInternal.h"
#import "TGDevScreenRoute.h"
#import "TGGroupCallViewController.h"
#import "TGPopupMenu.h"
#import "TGSheet.h"
#import "TGProfileStore.h"
#import "TGDevShowcase.h"
#import "TGGroupSettingsViewController.h"
#import "TGGroupSettingsViewControllerInternal.h"
#import "TGMemberListViewController.h"
#import "TGContactsViewController.h"
#import "TGGroupMemberActions.h"
#import "TGQRCode.h"
#import "TGStyle.h"
#import "TGRows.h"
#import "TGBrowserViewController.h"
#import "TGJoinSheet.h"

/// AppDelegate+URL's: the tab bar the routes act on, dev mode's when it is up.
@interface AppDelegate (WalkTabs)
- (UITabBarController *)activeTabBarController;
@end

@interface TGBrowserViewController (Walk)
- (void)openMediaAt:(CGPoint)at;
- (void)showMore;
- (NSArray *)pageMediaVideos:(BOOL)videos;
@end

#if TG_DEV
/// Stands in for a tap recogniser: all a handler asks one is where it was.
@interface TGWalkTap : NSObject
@property (nonatomic, assign) CGPoint point;
@property (nonatomic, weak) UIWindow *window;
@end

@implementation TGWalkTap
- (CGPoint)locationInView:(UIView *)view {
	return [view convertPoint:self.point fromView:self.window];
}
@end
#endif

@implementation AppDelegate (Walk)

- (BOOL)tg_handleWalkURL:(NSURL *)url {
#if TG_DEV
	NSString *host = url.host;
	if ([host isEqualToString:@"browser"] || [host isEqualToString:@"webapp"]){
		NSString *raw = url.path ?: @"";
		if ([raw hasPrefix:@"/"])
			raw = [raw substringFromIndex:1];
		if (url.query.length)
			raw = [NSString stringWithFormat:@"%@?%@", raw, url.query];
		raw = [raw stringByReplacingPercentEscapesUsingEncoding:NSUTF8StringEncoding] ?: raw;
		if (raw.length && ![raw hasPrefix:@"http://"] && ![raw hasPrefix:@"https://"])
			raw = [@"https://" stringByAppendingString:raw];
		NSURL *target = [NSURL URLWithString:raw];
		BOOL isWebApp = [host isEqualToString:@"webapp"];
		dispatch_async(dispatch_get_main_queue(), ^{
			UIViewController *root = self.rootViewController ?: self.window.rootViewController;
			if (!target || !root)
				return;
			if (isWebApp){
				TGWebAppViewController *app = [[TGWebAppViewController alloc] initWithTitle:target.host ?: @"Mini App"
				                                                                        URL:target.absoluteString];
				[TGPresent presentModal:app kind:TGModalInfo from:root];
			} else {
				[TGBrowserViewController openURLInApp:target title:nil from:root];
			}
		});
		return YES;
	}

	// pagemedia/photos|videos, pagemedia/tap/<x>/<y> (0..1): what the browser on
	// screen would open in the viewer. pagemedia/menu: its ... menu.
	if ([host isEqualToString:@"pagemedia"]){
		NSArray *parts = url.path.pathComponents;
		UIViewController *top = [TGPresent topControllerFrom:self.window.rootViewController];
		if ([top isKindOfClass:UINavigationController.class])
			top = [(UINavigationController *)top topViewController];
		if (![top isKindOfClass:TGBrowserViewController.class] || parts.count < 2)
			return YES;
		TGBrowserViewController *browser = (TGBrowserViewController *)top;
		if (parts.count == 4){
			CGFloat x = [parts[2] floatValue], y = [parts[3] floatValue];
			[browser openMediaAt:CGPointMake(x, y)];
		} else if ([parts[1] isEqualToString:@"menu"])
			[browser showMore];
		else {
			NSArray *items = [browser pageMediaVideos:[parts[1] isEqualToString:@"videos"]];
			NSLog(@"pagemedia: %lu %@", (unsigned long)items.count, parts[1]);
			[TGMediaViewer presentItems:items startAt:0 inChat:0];
		}
		return YES;
	}

	// itglegacy://corners - names every view on the screen whose radius is past
	// half its side, which iOS 6 draws with points. No lint sees it: the radius
	// and the frame are set in different places.
	if ([host isEqualToString:@"corners"]){
		dispatch_async(dispatch_get_main_queue(), ^{
			NSMutableArray *queue = [NSMutableArray arrayWithObject:self.window];
			NSUInteger seen = 0, bad = 0;
			while (seen < queue.count){
				UIView *view = queue[seen++];
				if (view.hidden)
					continue;
				[queue addObjectsFromArray:view.subviews];
				CGSize size = view.bounds.size;
				CGFloat cap = TGCornerCapsule(MIN(size.width, size.height));
				if (cap > 0 && view.layer.cornerRadius > cap + TGMetricEpsilon){
					bad++;
					NSLog(@"corners: %@ in %@ radius %.1f size %@", view.class, view.superview.class,
							view.layer.cornerRadius, NSStringFromCGSize(size));
				}
			}
			NSLog(@"corners: %lu views, %lu wrong", (unsigned long)seen, (unsigned long)bad);
		});
		return YES;
	}

	// itglegacy://reset - nothing open over the tabs: no menu, sheet or modal,
	// so a walk step starts from the same place whatever the one before left.
	if ([host isEqualToString:@"reset"]){
		dispatch_async(dispatch_get_main_queue(), ^{
			[TGPopupMenu dismiss];
			[TGSheet dismissOpen];
			[TGMediaViewer dismissOpen];
			UIViewController *root = self.rootViewController ?: self.window.rootViewController;
			if (root.presentedViewController) {
				Class devCls = NSClassFromString(@"TGDevModeViewController");
				if (devCls && [root.presentedViewController isKindOfClass:devCls]) {
					UITabBarController *devTabs = (UITabBarController *)root.presentedViewController;
					if (devTabs.presentedViewController)
						[devTabs dismissViewControllerAnimated:NO completion:nil];
					if (devTabs.selectedIndex < devTabs.viewControllers.count) {
						UINavigationController *nc = devTabs.viewControllers[devTabs.selectedIndex];
						if ([nc isKindOfClass:[UINavigationController class]])
							[nc popToRootViewControllerAnimated:NO];
					}
				} else {
					[root dismissViewControllerAnimated:NO completion:nil];
				}
			}
		});
		return YES;
	}

	// itglegacy://vc/<Class>[/<chat id | @username | current>] - any screen by
	// its class, pushed on the open tab, for the emulator walk (scripts/emu.sh
	// walk). "current" is the chat or profile on top; a username is resolved
	// first, so a public group or channel stands in for one of the account's.
	// itglegacy://report walks the report pages on canned answers: the real ones
	// would file a report.
	if ([host isEqualToString:@"report"]){
		dispatch_async(dispatch_get_main_queue(), ^{
			[TGReportViewController reportWithTitle:@"Report" optionId:nil
					send:^(NSString *optionId, NSString *text, void (^reply)(NSDictionary *, NSString *)){
				NSLog(@"report: option %@ text %@", optionId, text);
				if (!optionId.length)
					reply(@{@"state" : @"options", @"title" : @"Why are you reporting this?",
							@"options" : @[@{@"id" : @"a", @"text" : @"I don't like it"},
										   @{@"id" : @"b", @"text" : @"Violence"},
										   @{@"id" : @"c", @"text" : @"Scam or spam"}]}, nil);
				else if ([optionId isEqualToString:@"b"])
					reply(@{@"state" : @"options", @"title" : @"Violence",
							@"options" : @[@{@"id" : @"c", @"text" : @"Incitement"}]}, nil);
				else if (text.length || [optionId isEqualToString:@"a"])
					reply(@{@"state" : @"ok"}, nil);
				else
					reply(@{@"state" : @"text", @"optionId" : optionId, @"optional" : @NO}, nil);
			} selectMessages:nil from:self.window.rootViewController];
		});
		return YES;
	}

	// itglegacy://webapp/<percent-encoded address> opens a page as a Mini App:
	// the screen and its bridge, with no bot and no account behind them.
	// crop/<name>: the avatar crop screen over /tmp/<name>, a picture or an MP4;
	// what it would upload is left in /tmp/avatar-out.* and nothing is sent.
	if ([host isEqualToString:@"crop"]){
		NSString *path = [@"/tmp" stringByAppendingPathComponent:url.path.lastPathComponent];
		BOOL movie = [path.pathExtension isEqualToString:@"mp4"];
		NSDictionary *info = movie
				? @{UIImagePickerControllerMediaURL : [NSURL fileURLWithPath:path]}
				: @{UIImagePickerControllerOriginalImage : [UIImage imageWithContentsOfFile:path] ?: [[UIImage alloc] init]};
		[TGAvatarPicker cropInfo:info from:self.window.rootViewController onPick:^(NSString *file, UIImage *still){
			NSString *out = [@"/tmp/avatar-out." stringByAppendingString:file.pathExtension];
			[[NSFileManager defaultManager] removeItemAtPath:out error:NULL];
			[[NSFileManager defaultManager] copyItemAtPath:file toPath:out error:NULL];
			NSLog(@"crop: %@ still %@", out, NSStringFromCGSize(still.size));
		}];
		return YES;
	}
	// musicdemo: three made-up tracks on the own profile's music page.
	if ([host isEqualToString:@"musicdemo"]){
		UINavigationController *nav = (UINavigationController *)[self activeTabBarController].selectedViewController;
		TGProfileAudioViewController *music = [[TGProfileAudioViewController alloc] init];
		music.userId = [[TGProfileStore shared].me[@"id"] longLongValue];
		[nav pushViewController:music animated:NO];
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
			NSMutableArray *tracks = [NSMutableArray array];
			for (NSString *title in @[@"First", @"Second", @"Third"])
				[tracks addObject:@{@"fileId" : @(900000 + tracks.count), @"title" : title,
						@"performer" : @"Demo", @"duration" : @(180)}];
			[music setValue:tracks forKey:@"audios"];
			[music setValue:@3 forKey:@"total"];
			[music performSelector:@selector(rebuildSections)];
		});
		return YES;
	}
	// viewer/chat opens the last picture loaded in the open chat, if it has one.
	// viewer/photo|album|video: the media viewer on the bundled pictures and, for
	// the video, /tmp/t.mp4 on the device. Nothing is asked of the server.
	if ([host isEqualToString:@"viewer"]){
		NSString *part = url.path.lastPathComponent;
		NSMutableArray *items = [NSMutableArray array];
		if ([part isEqualToString:@"chat"]){     // what the open chat really holds
			UIViewController *top = [(UINavigationController *)
					[self activeTabBarController].selectedViewController topViewController];
			if ([top isKindOfClass:TGChatViewController.class]){
				NSArray *messages = [top valueForKey:@"messages"];
				NSLog(@"viewer: %lu messages in the chat", (unsigned long)messages.count);
				[TGMediaViewer presentItems:messages startAt:(NSInteger)messages.count - 1
									 inChat:((TGChatViewController *)top).chatId isAlbum:NO];
			}
			return YES;
		}
		for (NSInteger i = 1; i <= ([part isEqualToString:@"album"] ? 4 : 1); i++)
			[items addObject:@{@"kind" : @"messagePhoto", @"photoId" : @(-300 - i), @"date" : @1764800000,
					@"senderId" : [TGProfileStore shared].me[@"id"] ?: @0, @"hasStickers" : @YES,
					@"text" : @"Mountains in the morning. A caption long enough to take a second line."}];
		if ([part isEqualToString:@"video"]){
			NSMutableDictionary *video = [items[0] mutableCopy];
			video[@"kind"] = @"messageVideo";
			video[@"duration"] = @30;
			video[@"devPath"] = @"/tmp/t.mp4";
			items[0] = video;
		}
		[TGMediaViewer presentItems:items startAt:0 inChat:0 isAlbum:items.count > 1];
		return YES;
	}
	// editdemo/<page>: contact (the first one in the list), bot (one this account
	// does not own, opened as if it did), birthday (unfolds it on the open form),
	// movie (the crop over /tmp/t.mp4), emoji (the avatar out of an emoji).
	if ([host isEqualToString:@"editdemo"]){
		NSString *part = url.path.lastPathComponent;
		UINavigationController *stack = (UINavigationController *)[self activeTabBarController].selectedViewController;
		if ([part isEqualToString:@"birthday"]){
			if ([stack.topViewController respondsToSelector:NSSelectorFromString(@"toggleBirthday")])
				[stack.topViewController performSelector:NSSelectorFromString(@"toggleBirthday") withObject:nil afterDelay:0];
			return YES;
		}
		if ([part isEqualToString:@"emoji"]){
			[TGPresent presentModal:[[TGEmojiAvatarViewController alloc] init] kind:TGModalForm from:stack];
			return YES;
		}
		if ([part isEqualToString:@"movie"]){
			NSURL *movie = [NSURL fileURLWithPath:@"/tmp/t.mp4"];
			AVAssetImageGenerator *frames = [AVAssetImageGenerator assetImageGeneratorWithAsset:
					[AVURLAsset URLAssetWithURL:movie options:nil]];
			frames.appliesPreferredTrackTransform = YES;
			CGImageRef frame = [frames copyCGImageAtTime:kCMTimeZero actualTime:NULL error:NULL];
			if (!frame)
				return YES;
			TGAvatarCropViewController *crop = [[TGAvatarCropViewController alloc]
					initWithImage:[UIImage imageWithCGImage:frame]];
			CGImageRelease(frame);
			crop.movie = movie;
			crop.onDone = ^(NSString *path, UIImage *still){
				NSLog(@"LegacyTG: avatar movie %@ %llu bytes", path.lastPathComponent, [[[NSFileManager defaultManager]
						attributesOfItemAtPath:path error:NULL] fileSize]);
			};
			[TGPresent presentModal:crop kind:TGModalForm from:stack];
			return YES;
		}
		if ([part isEqualToString:@"contact"]){
			[[TGClient shared] request:@{@"@type" : @"getContacts"} completion:^(NSDictionary *people){
				TGEditPeerViewController *page = [[TGEditPeerViewController alloc]
						initWithUserId:[[people[@"user_ids"] lastObject] longLongValue]];
				[TGPresent openInPlace:page from:stack.topViewController];
			}];
			return YES;
		}
		[[TGClient shared] request:@{@"@type" : @"searchPublicChat", @"username" : @"gif"} completion:^(NSDictionary *chat){
			[TGPresent openInPlace:[[TGEditPeerViewController alloc] initWithUserId:[chat[@"id"] longLongValue]]
							  from:stack.topViewController];
		}];
		return YES;
	}
	// headerdemo/<state>: what the profile on screen looks like as somebody else's:
	// scam, long, stories, hidden, forum, premium; /scroll takes the name off
	// the screen; /gift, /mark and /ask are taps on a gift, the mark and "when?".
	if ([host isEqualToString:@"headerdemo"]){
		TGProfileViewController *top = (TGProfileViewController *)
				[(UINavigationController *)[self activeTabBarController].selectedViewController topViewController];
		if (![top isKindOfClass:TGProfileViewController.class])
			return YES;
		NSString *part = url.path.lastPathComponent;
		if ([part isEqualToString:@"scam"])
			top.isScam = YES, top.isVerified = NO;
		else if ([part isEqualToString:@"long"])
			top.name = @"Konstantin Konstantinopolsky-Rozhdestvensky of the Northern Isles";
		else if ([part isEqualToString:@"stories"])
			top.activeStories = @{@"maxReadStoryId" : @2, @"stories" : @[@{@"storyId" : @1},
					@{@"storyId" : @2}, @{@"storyId" : @3}, @{@"storyId" : @4}, @{@"storyId" : @5}]};
		else if ([part isEqualToString:@"hidden"]){
			[TGClient shared].rawUsersById[@(top.userId)] = @{@"@type" : @"user", @"id" : @(top.userId),
					@"type" : @{@"@type" : @"userTypeRegular"},
					@"status" : @{@"@type" : @"userStatusRecently", @"by_my_privacy_settings" : @YES}};
		} else if ([part isEqualToString:@"forum"])
			top.isForum = YES, top.avatarImage = nil;
		else if ([part isEqualToString:@"premium"])
			top.isPremium = YES, top.isVerified = NO, top.emojiStatusId = 0;
		[top buildHeader];
		[top statusLabelOwnerChanged:nil];
		if ([part isEqualToString:@"forum"])
			[top loadForumAvatar];
		else if ([part isEqualToString:@"gift"] && top.headerView.giftTap)
			top.headerView.giftTap(0);
		else if ([part isEqualToString:@"mark"] && top.headerView.emojiStatusTap)
			top.headerView.emojiStatusTap();
		else if ([part isEqualToString:@"scroll"])
			[top.tableView setContentOffset:CGPointMake(0, top.headerView.nameBottom + TGMetricRow) animated:NO];
		else if ([part isEqualToString:@"ask"])
			[top hiddenStatusTapped];
		return YES;
	}

	// joindemo[/channel]: the invite link card with a made-up chat behind it.
	if ([url.host isEqualToString:@"joindemo"]){
		BOOL channel = [url.path.lastPathComponent isEqualToString:@"channel"];
		[TGJoinSheet showCard:@{@"title" : @"Weekend Walkers", @"members" : @128, @"isChannel" : @(channel),
				@"about" : @"Routes around the city every Saturday. Bring water, good shoes and a friend.",
				@"memberIds" : channel ? @[] : @[@1, @2, @3, @4, @5, @6, @7, @8],
				@"needsRequest" : @(channel), @"verified" : @(channel), @"colourId" : @3}
				link:@"" inView:self.window.rootViewController.view opened:nil];
		return YES;
	}

	// giftdemo: made-up gifts and two collections on the own profile on screen,
	// so the owner's side of the tab can be looked at without owning any.
	// giftdemo/gift and /tab open the two hold menus, /pick the picker over them.
	if ([host isEqualToString:@"giftdemo"]){
		TGProfileViewController *top = (TGProfileViewController *)
				[(UINavigationController *)[self activeTabBarController].selectedViewController topViewController];
		if (![top isKindOfClass:TGProfileViewController.class])
			return YES;
		NSString *part = url.path.lastPathComponent;
		if ([part isEqualToString:@"gift"]){
			[top giftHeld:top.gifts.firstObject];
			return YES;
		}
		if ([part isEqualToString:@"tab"]){
			[top giftCollectionHeld:1];
			return YES;
		}
		if ([part isEqualToString:@"pick"]){
			[top addGiftsToCollection:2];
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
				[top.giftPicker setValue:[top.gifts mutableCopy] forKey:@"gifts"];
				[top.giftPicker hideEmpty];
				[top.giftPicker rebuildSections];
			});
			return YES;
		}
		NSMutableArray *gifts = [NSMutableArray array];
		for (NSInteger i = 0; i < 7; i++)
			[gifts addObject:@{@"receivedGiftId" : [NSString stringWithFormat:@"demo%ld", (long)i],
					@"emoji" : @[@"\U0001F9F8", @"\U0001F381", @"\U0001F339"][(NSUInteger)i % 3],
					@"starCount" : @(15 * (i + 1)), @"collectionIds" : i < 3 ? @[@1] : @[]}];
		top.gifts = gifts;
		top.giftCollections = @[@{@"id" : @1, @"name" : @"Bears", @"giftCount" : @3},
				@{@"id" : @2, @"name" : @"Empty", @"giftCount" : @0}];
		top.mediaCounts[@"gifts"] = @7;
		top.storedMediaKind = @"gifts";
		[top.loadedMediaKinds addObject:@"gifts"];
		[top rebuildSections];
		return YES;
	}
	// wallpick: the photo library cannot be driven from a route, so hand the
	// background page a bundled picture as if the picker had returned it.
	// itglegacy://tme/<path?query> - a tap on that t.me link in the open chat.
	// itglegacy://replyopts - answers the newest message and taps the strip.
	if ([host isEqualToString:@"tme"] || [host isEqualToString:@"replyopts"]){
		TGChatViewController *chat = (TGChatViewController *)[(UINavigationController *)
				[self activeTabBarController].selectedViewController topViewController];
		if (![chat isKindOfClass:TGChatViewController.class])
			return YES;
		if ([host isEqualToString:@"tme"]){
			[chat handleOpenLink:[@"https://t.me/" stringByAppendingString:
					[url.absoluteString substringFromIndex:[url.absoluteString rangeOfString:@"tme/"].location + 4]]];
			return YES;
		}
		chat.replyToId = [[chat.rawMessages.lastObject objectForKey:@"id"] longLongValue];
		[chat showComposeBanner:@"Reply" subtitle:@"newest message"];
		[chat composeBannerTapped];
		return YES;
	}
	// itglegacy://sitelogin - the "Log in to example.com" page with made-up data.
	if ([host isEqualToString:@"sitelogin"]){
		[TGSiteLogin confirm:@{@"domain" : @"example.com", @"platform" : @"macOS", @"browser" : @"Safari 26",
				@"ip" : @"203.0.113.7", @"location" : @"Berlin, Germany", @"askWrite" : @YES, @"botUserId" : @777000}
				url:@"tg://oauth?token=bench" code:nil from:[self activeTabBarController]];
		return YES;
	}
	if ([host isEqualToString:@"wallpick"]){
		UIViewController *top = [(UINavigationController *)[self activeTabBarController].selectedViewController topViewController];
		UIImage *image = [UIImage imageNamed:@"builtin-wallpaper-0.jpg"];
		SEL pick = NSSelectorFromString(@"didPickMedia:");
		if (image && [top respondsToSelector:pick])
			[top performSelector:pick withObject:@{UIImagePickerControllerOriginalImage : image}];
		return YES;
	}
	if ([host isEqualToString:@"webapp"]){
		NSString *address = [url.absoluteString substringFromIndex:@"itglegacy://webapp/".length];
		address = [address stringByReplacingPercentEscapesUsingEncoding:NSUTF8StringEncoding];
		dispatch_async(dispatch_get_main_queue(), ^{
			TGWebAppViewController *app = [[TGWebAppViewController alloc] initWithTitle:@"Mini App" URL:address];
			app.onOpenBot = ^{ NSLog(@"webapp: open bot"); };
			app.onTelegramLink = ^(NSString *link){ NSLog(@"webapp: link %@", link); };
			app.onData = ^(NSString *data){ NSLog(@"webapp: data %@", data); };
			app.onClosed = ^{ NSLog(@"webapp: closed"); };
			TGWebAppDevice *device = [[TGWebAppDevice alloc] initWithBot:1 name:@"Mini App"];
			app.onDeviceEvent = ^BOOL(NSString *event, NSDictionary *data, UIView *view,
					void (^reply)(NSString *, NSDictionary *)){
				return [device handleEvent:event data:data inView:view
									 reply:^(NSString *name, NSDictionary *body){
					NSLog(@"webapp: %@ %@", name, body);
					reply(name, body);
				}];
			};
			[TGPresent presentModal:app kind:TGModalInfo from:self.window.rootViewController];
		});
		return YES;
	}

	// itglegacy://groupcall/<chat id> - the chat's video chat screen, which
	// vc/ leaves out because it needs the chat's call looked up first.
	if ([host isEqualToString:@"groupcall"]){
		int64_t chatId = [[url.path substringFromIndex:MIN(url.path.length, 1)] longLongValue];
		dispatch_async(dispatch_get_main_queue(), ^{
			UITabBarController *tabs = [self activeTabBarController];
			UINavigationController *nc = tabs.viewControllers[tabs.selectedIndex];
			TGGroupCallViewController *call = [[TGGroupCallViewController alloc] initWithChatId:chatId groupCallId:0];
			call.hidesBottomBarWhenPushed = YES;
			[nc pushViewController:call animated:NO];
		});
		return YES;
	}
	if ([host isEqualToString:@"vc"]){
		NSArray *parts = [url.path componentsSeparatedByString:@"/"];
		NSString *name = parts.count > 1 ? parts[1] : @"";
		NSString *target = parts.count > 2 ? parts[2] : @"";
		Class cls = TGDevScreenClass(name, [UIViewController class]);
		if ([cls isSubclassOfClass:[UINavigationController class]])
			cls = Nil;                  // a flow, not a screen to push
		if (!cls){
			NSLog(@"vc: no screen named %@", name);
			return YES;
		}
		void (^push)(int64_t, NSString *) = ^(int64_t chatId, NSString *title){
			dispatch_async(dispatch_get_main_queue(), ^{
				UITabBarController *tabs = [self activeTabBarController];
				if (![tabs isKindOfClass:UITabBarController.class])
					return;
				UINavigationController *nc = tabs.viewControllers[tabs.selectedIndex];
				int64_t chat = chatId;
				NSString *chatTitle = title;
				UIViewController *top = nc.topViewController;
				if ([target isEqualToString:@"current"] && [top respondsToSelector:NSSelectorFromString(@"chatId")]){
					chat = [[top valueForKey:@"chatId"] longLongValue];
					chatTitle = top.title;
				}
				UIViewController *screen = TGDevScreenMake(cls, chat, chatTitle);
				if (!screen)
					return;
				screen.hidesBottomBarWhenPushed = YES;
				[nc pushViewController:screen animated:NO];
				NSLog(@"vc: %@ chat %lld", name, chat);
			});
		};
		if ([target hasPrefix:@"@"])
			[[TGClient shared] chatWithUsername:[target substringFromIndex:1] completion:push];
		else
			push(target.longLongValue, nil);
		return YES;
	}
	// itglegacy://secret/<private chat title> - a new secret chat with that
	// person, opened; the profile's Start Secret Chat without the taps.
	if ([host isEqualToString:@"secret"]){
		NSString *title = [[url.path substringFromIndex:MIN(url.path.length, 1)]
				stringByReplacingPercentEscapesUsingEncoding:NSUTF8StringEncoding];
		[[TGClient shared] searchChatsForQuery:title completion:^(NSArray *chats){
			int64_t userId = 0;
			for (NSDictionary *c in chats)
				if ([c[@"id"] longLongValue] > 0 && [c[@"title"] isEqualToString:title])
					userId = [c[@"id"] longLongValue];
			[[TGProfileStore shared] createSecretChatWithUser:userId completion:^(int64_t chatId){
				NSLog(@"secret: chat %lld with %@", chatId, title);
				if (!chatId)
					return;
				UITabBarController *tabs = [self activeTabBarController];
				UINavigationController *nc = tabs.viewControllers[tabs.selectedIndex];
				UIViewController *chat = TGDevScreenMake(NSClassFromString(@"TGChatViewController"), chatId, title);
				chat.hidesBottomBarWhenPushed = YES;
				[nc pushViewController:chat animated:NO];
			}];
		}];
		return YES;
	}
	// itglegacy://devadmin/<settings|admins|banned|members|permissions|reactions|type|history|appearance|recent|rights|invites|joinrequests|qr>
	if ([host isEqualToString:@"devadmin"]) {
		NSString *sub = [[url.path substringFromIndex:MIN(url.path.length, 1)] lowercaseString];
		dispatch_async(dispatch_get_main_queue(), ^{
			UITabBarController *tabs = [self activeTabBarController];
			if (![tabs isKindOfClass:UITabBarController.class]) {
				UIViewController *root = self.rootViewController ?: self.window.rootViewController;
				Class devCls = NSClassFromString(@"TGDevModeViewController");
				if (devCls && [devCls respondsToSelector:@selector(presentFrom:)])
					[devCls performSelector:@selector(presentFrom:) withObject:root];
				tabs = [self activeTabBarController];
			}
			if (![tabs isKindOfClass:UITabBarController.class])
				return;
			if (tabs.presentedViewController)
				[tabs dismissViewControllerAnimated:NO completion:nil];
			UINavigationController *nc = tabs.viewControllers[tabs.selectedIndex];
			[nc popToRootViewControllerAnimated:NO];
			if (NO) {
			} else if ([sub isEqualToString:@"rights"]) {
				[TGGroupMemberActions showAdminRightsEditorForUser:20002
															 named:@"Alice"
															inChat:kDevChatId
															  from:nc.topViewController
														 onChanged:nil];
			} else if ([sub isEqualToString:@"newgroup"]) {
				TGContactsViewController *contacts = [[TGContactsViewController alloc] init];
				contacts.hidesBottomBarWhenPushed = YES;
				[nc pushViewController:contacts animated:NO];
				[contacts performSelector:@selector(openNewGroupFormWithUsers:) withObject:@[@20002, @30003]];
			} else if ([sub isEqualToString:@"qr"]) {
				NSString *inviteUrl = @"https://t.me/+DevShowcasePrimary";
				UIImage *qr = TGQRCodeImage(inviteUrl, TGMetricLoginQRSize);
				TGRowsViewController *qrPage = [[TGRowsViewController alloc] init];
				qrPage.title = @"QR Code";
				qrPage.sections = @[TGSection(nil, nil, @[TGPageHeaderRow(qr, nil, inviteUrl)])];
				qrPage.hidesBottomBarWhenPushed = YES;
				[nc pushViewController:qrPage animated:NO];
			} else {
				TGGroupSettingsViewController *settings = [[TGGroupSettingsViewController alloc] init];
				settings.chatId = kDevChatId;
				settings.chatTitle = @"LegacyTG Dev Group";
				settings.hidesBottomBarWhenPushed = YES;
				[nc pushViewController:settings animated:NO];
				// A page of the edit screen opens the way its row does.
				NSString *action = @{@"admins" : @"administrators", @"banned" : @"removedUsers",
						@"members" : @"members", @"permissions" : @"permissionsPage",
						@"reactions" : @"reactionsPage", @"type" : @"groupTypePage",
						@"history" : @"historyPage", @"appearance" : @"appearancePage",
						@"recent" : @"recentActions", @"welcome" : @"welcome", @"boosts" : @"boosts",
						@"stats" : @"statistics", @"requests" : @"joinRequests"}[sub];
				if (action) {
					dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
						[settings performSelector:@selector(runAction:) withObject:action];
					});
				} else if ([sub isEqualToString:@"invites"]) {
					dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
						[settings showAllInviteLinks];
					});
				} else if ([sub isEqualToString:@"joinrequests"]) {
					dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
						[settings showJoinRequests];
					});
				}
			}
		});
		return YES;
	}

	if ([host isEqualToString:@"screenshot"]){
		dispatch_async(dispatch_get_main_queue(), ^{
			// The framebuffer itself where UIKit still offers it (iOS 6 and
			// earlier): renderInContext redraws layers and misses what the
			// system draws, like the tab bar's glow and the status bar.
			CGImageRef (*grab)(void) = (CGImageRef (*)(void))dlsym(RTLD_DEFAULT, "UIGetScreenImage");
			CGImageRef screen = grab ? grab() : NULL;
			if (screen) {
				NSString *dir = [NSSearchPathForDirectoriesInDomains(
						NSCachesDirectory, NSUserDomainMask, YES) objectAtIndex:0];
				BOOL ok = [UIImagePNGRepresentation([UIImage imageWithCGImage:screen])
						writeToFile:[dir stringByAppendingPathComponent:@"screen.png"] atomically:YES];
				CGImageRelease(screen);
				NSLog(@"screenshot (framebuffer) %@", ok ? @"saved" : @"FAILED");
				return;
			}
			// Opaque: with an alpha channel, white text over a solid bubble
			// composited wrongly and came out orange in the capture - a
			// screenshot artifact that looked exactly like a colour bug.
			UIGraphicsBeginImageContextWithOptions(self.window.bounds.size, YES, 0.0f);
			CGContextRef ctx = UIGraphicsGetCurrentContext();
			// An action sheet, an alert and the keyboard each live in a window
			// of their own, so rendering only ours photographed the screen
			// underneath them and made a menu that was open look like one that
			// had never opened.
			for (UIWindow *w in [UIApplication sharedApplication].windows){
				if (w.hidden || w.alpha <= 0.01f)
					continue;
				CGContextSaveGState(ctx);
				CGContextTranslateCTM(ctx, w.frame.origin.x, w.frame.origin.y);
				[w.layer renderInContext:ctx];
				CGContextRestoreGState(ctx);
			}
			UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
			UIGraphicsEndImageContext();

			NSString *dir = [NSSearchPathForDirectoriesInDomains(
					NSCachesDirectory, NSUserDomainMask, YES) objectAtIndex:0];
			NSString *path = [dir stringByAppendingPathComponent:@"screen.png"];
			BOOL ok = [UIImagePNGRepresentation(img) writeToFile:path atomically:YES];
			NSLog(@"screenshot %@", ok ? @"saved" : @"FAILED");
		});
		return YES;
	}
#endif
	return NO;
}

#if TG_DEV
/// screen/giftshop[/send|store|auction]: a gift for this account, and the first
/// page such a tap opens. Nothing is bought by a route.
/// screen/giftshop/<unique|gift|craft|upgrade|offer>: the page of a made-up gift,
/// for an account that owns none. Its buttons reach a server that knows no such gift.
static UIViewController *TGWalkGiftPage(NSString *value) {
	int64_t me = [[TGProfileStore shared].me[@"id"] longLongValue];
	BOOL regular = [value isEqualToString:@"gift"] || [value isEqualToString:@"upgrade"];
	NSMutableDictionary *gift = [@{@"receivedGiftId" : @"1", @"date" : @([[NSDate date] timeIntervalSince1970] - 86400),
			@"giftId" : @5170145012310081615LL, @"title" : @"Bow", @"number" : @1207, @"isCollectible" : @(!regular)} mutableCopy];
	[gift addEntriesFromDictionary:regular
			? @{@"starCount" : @15, @"sellStarCount" : @13, @"canBeUpgraded" : @YES, @"upgradeStarCount" : @25,
				@"canBeDeleted" : @YES, @"emoji" : @"🎀"}
			: @{@"giftName" : @"Bow-1207", @"ownerUserId" : @(me), @"isSaved" : @YES, @"canBeTransferred" : @YES,
				@"canBeTheme" : @YES, @"craftDate" : @1, @"craftPerMille" : @105, @"modelName" : @"Silk",
				@"symbolName" : @"Fox", @"backdropName" : @"Onyx Black",
				@"backdropCenterColor" : @0x4d5254, @"backdropEdgeColor" : @0x22272b}];
	Class kind = @{@"unique" : TGGiftViewController.class, @"gift" : TGGiftViewController.class,
			@"craft" : TGGiftCraftViewController.class, @"upgrade" : TGGiftUpgradeViewController.class,
			@"offer" : TGGiftOfferViewController.class}[value];
	if (!kind)
		return nil;
	if (kind == TGGiftViewController.class)
		return [[TGGiftViewController alloc] initWithGift:gift];
	id page = [[kind alloc] initWithPageKind:TGPageKindForm];
	[page setGift:gift];
	return page;
}

/// screen/instant: an Instant View with a table, an embed and an embedded post,
/// then a page of Telegram's blog with its pictures.
static UIViewController *TGWalkInstantPage(void) {
	NSDictionary *(^words)(NSString *) = ^(NSString *text){ return @{@"@type" : @"richTextPlain", @"text" : text}; };
	NSDictionary *(^cell)(NSString *, int, int, NSString *) = ^(NSString *text, int across, int down, NSString *align){
		return @{@"text" : [text hasPrefix:@"http"] ? @{@"@type" : @"richTextUrl", @"text" : words(@"link"), @"url" : text} : words(text),
				@"is_header" : @(across > 1), @"colspan" : @(across), @"rowspan" : @(down),
				@"align" : @{@"@type" : [@"pageBlockHorizontalAlignment" stringByAppendingString:align]},
				@"valign" : @{@"@type" : @"pageBlockVerticalAlignmentMiddle"}};
	};
	NSArray *rows = @[@[cell(@"Devices this client runs on", 3, 1, @"Center")],
			@[cell(@"Vintage", 1, 2, @"Left"), cell(@"iPhone 4", 1, 1, @"Left"), cell(@"512 MB", 1, 1, @"Right")],
			@[cell(@"iPod touch 4", 1, 1, @"Left"), cell(@"256 MB", 1, 1, @"Right")],
			@[cell(@"Legacy", 1, 1, @"Left"), cell(@"https://telegram.org", 1, 1, @"Left"), cell(@"512 MB", 1, 1, @"Right")]];
	NSArray *blocks = @[@{@"@type" : @"pageBlockTitle", @"title" : words(@"Tables")},
			@{@"@type" : @"pageBlockTable", @"caption" : words(@"Bordered and striped"), @"cells" : rows, @"is_bordered" : @YES, @"is_striped" : @YES},
			@{@"@type" : @"pageBlockTable", @"cells" : rows, @"is_compact" : @YES},
			@{@"@type" : @"pageBlockEmbedded", @"url" : @"https://telegram.org", @"caption" : @{@"text" : words(@"An embedded page")}},
			@{@"@type" : @"pageBlockEmbeddedPost", @"author" : @"Telegram", @"date" : @1700000000,
				@"blocks" : @[@{@"@type" : @"pageBlockParagraph", @"text" : words(@"A post inside the page.")}]}];
	TGInstantViewController *page = [[TGInstantViewController alloc] init];
	page.pageTitle = @"Instant View";
	page.blocks = blocks;
	[[TGMessageStore shared] instantViewForURL:@"https://telegram.org/blog/instant-view" onlyLocal:NO
			completion:^(NSDictionary *view){
		NSLog(@"screen/instant: %lu blocks from the blog", (unsigned long)[view[@"blocks"] count]);
		page.blocks = [blocks arrayByAddingObjectsFromArray:view[@"blocks"] ?: @[]];
		[page performSelector:NSSelectorFromString(@"showText")];
	}];
	return page;
}

/// Instant View's text answers a tap recogniser, which touch/ cannot fire.
- (void)tg_walkTouchText:(CGPoint)point inWindow:(UIWindow *)window {
	UITabBarController *tabs = (UITabBarController *)window.rootViewController;
	UINavigationController *nav = [tabs isKindOfClass:UITabBarController.class] ? (id)tabs.selectedViewController : nil;
	UIViewController *top = [nav isKindOfClass:UINavigationController.class] ? nav.topViewController : nil;
	if (![top isKindOfClass:TGInstantViewController.class]) {
		NSLog(@"touch: nothing actionable at that point");
		return;
	}
	TGWalkTap *tap = [[TGWalkTap alloc] init];
	tap.point = point;
	tap.window = window;
	[(TGInstantViewController *)top performSelector:NSSelectorFromString(@"readerTapped:") withObject:tap];
}

- (UIViewController *)tg_walkScreen:(NSString *)name value:(NSString *)value {
	if ([name isEqualToString:@"instant"])
		return TGWalkInstantPage();
	// screen/storymusic: a made-up story with a caption and a track under it;
	// screen/storymusic/again shows it twice, as an edited caption does.
	if ([name isEqualToString:@"storymusic"]) {
		BOOL again = [value isEqualToString:@"again"];
		NSDictionary *story = @{@"storyId" : @0, @"caption" : @"A caption over\nthe music line",
			@"isVideo" : @YES, @"duration" : @60, @"date" : @((long long)time(NULL)), @"isEdited" : @YES,
			@"repostedFrom" : value.length && !again ? @{@"chatId" : @(value.longLongValue), @"storyId" : @1}
					: @{@"name" : @"Hidden Author"},
			@"music" : @{@"title" : @"Song", @"performer" : @"Band"}};
		TGStoryViewerViewController *viewer = [[TGStoryViewerViewController alloc]
				initWithChatId:[[TGProfileStore shared].me[@"id"] longLongValue]
				title:@"Story" stories:@[story] startIndex:0 canManage:NO];
		if (again)
			[viewer performSelector:NSSelectorFromString(@"showStory:") withObject:story afterDelay:1];
		return viewer;
	}
	if ([name isEqualToString:@"qr"]) {
		TGAccountQRViewController *qr = [[TGAccountQRViewController alloc] init];
		qr.userId = [[TGProfileStore shared].me[@"id"] longLongValue];
		if (value.length)
			[qr performSelector:NSSelectorFromString(@"chooseTheme") withObject:nil afterDelay:4];
		return qr;
	}
	UIViewController *page = value.length ? TGWalkGiftPage(value) : nil;
	if (page)
		return page;
	TGGiftShopViewController *shop = [[TGGiftShopViewController alloc] initWithStyle:UITableViewStyleGrouped];
	shop.ownerKind = @"user";
	shop.ownerId = [[TGProfileStore shared].me[@"id"] longLongValue];
	shop.ownerName = [[TGMessageStore shared] nameForUserId:shop.ownerId];
	NSUInteger tap = [@[@"send", @"store", @"auction"] indexOfObject:value];
	if (tap != NSNotFound)
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
			TGGiftTap want = (TGGiftTap[]){TGGiftTapSend, TGGiftTapStore, TGGiftTapAuction}[tap];
			for (NSDictionary *gift in [shop valueForKey:@"gifts"])
				if (TGGiftTapFor(gift, NO) == want){
					[shop performSelector:NSSelectorFromString(@"openGift:") withObject:gift];
					return;
				}
			NSLog(@"screen/giftshop: no gift to %@", value);
		});
	return shop;
}
#endif

@end
