//
// TGChatViewController+LinkRoutes.m - in-app links opened where official
// opens them (TelegramUI OpenResolvedUrl.swift), from TDLib's
// InternalLinkType through TGInternalLinkRoute.
//
#import "TGWebAppLauncher.h"
#import "TGBrowserViewController.h"
#import "TGGiftAuctionViewController.h"
#import "TGTextStylePreviewViewController.h"
#import "TGTextStylesStore.h"
#import "TGGroupCallViewController.h"
#import "TGStarsCheckout.h"
#import "TGStarsStore.h"
#import "TGProfileStore.h"
#import "TGGroupStore.h"
#import "TGAccountStore.h"
#import "TGGiftViewController.h"
#import "TGChatListViewController.h"
#import "TGChatListViewControllerInternal.h"
#import "TGSearchViewController.h"
#import "TGStoryComposerViewController.h"
#import "TGRowsViewController.h"
#import "TGUIFormat.h"
#import "TGPremiumViewController.h"
#import "TGBusinessStore.h"
#import "TGSettingsStore.h"
#import "TGChatViewControllerInternal.h"
#import "TGMessageStore.h"
#import "TGSnackbar.h"
#import "TGInstantViewController.h"
#import "TGStoryViewerViewController.h"
#import "TGStoryStore.h"
#import "TGSettingsViewController.h"
#import "TGSessionsViewController.h"
#import "TGEditProfileViewController.h"
#import "TGPrivacyRuleViewController.h"
#import "TGStorageViewController.h"
#import "TGSettingsViewControllerInternal.h"
#import "TGContactsViewController.h"
#import "TGNewContactViewController.h"
#import "TGProfileViewController.h"
#import "TGAccountQRViewController.h"
#import "TGBackgroundsViewController.h"
#import "TGStarsGiftsViewController.h"
#import "TGStarsViewController.h"
#import "TGBusinessViewController.h"
#import "TGForwardPicker.h"
#import "TGSendStore.h"
#import "TGAlertSheet.h"
#import "TGPresent.h"
#import "TGSettingsStore.h"
#import "TGLocalization.h"

@implementation TGChatViewController (LinkRoutes)

- (void)pushLinkedScreen:(UIViewController *)screen {
	screen.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:screen animated:YES];
}

- (void)showLinkError {
	[TGSnackbar showInView:self.navigationController.view ?: self.view
					  text:@"An error occurred." seconds:2 onCommit:nil];
}

/// The opener knows every kind of link but needs a chat's methods, not its
/// screen: it stands under `host` with an empty view, so the chat never loads.
+ (void)openLink:(NSString *)link from:(UIViewController *)host {
	if ([host isKindOfClass:TGChatViewController.class]) {
		[(TGChatViewController *)host handleOpenLink:link];
		return;
	}
	static __weak TGChatViewController *last = nil;
	[last removeFromParentViewController];
	TGChatViewController *opener = [[TGChatViewController alloc] init];
	opener.view = [[UIView alloc] init];
	[host addChildViewController:opener];
	last = opener;
	[opener handleOpenLink:link];
}

- (BOOL)openInternalLinkRoute:(NSDictionary *)route {
	NSString *kind = [route[@"route"] isKindOfClass:NSString.class] ? route[@"route"] : nil;
	if (!kind)
		return NO;
	if ([kind isEqualToString:@"ignored"])
		return YES;
	if ([kind isEqualToString:@"instantView"]) {
		[self openLinkedInstantView:route[@"url"] fallback:route[@"fallback"]];
		return YES;
	}
	if ([kind isEqualToString:@"story"]) {
		[self openLinkedStoryOf:route[@"username"] storyId:[route[@"storyId"] intValue]];
		return YES;
	}
	if ([kind isEqualToString:@"directMessages"]) {
		[self openDirectMessagesOf:route[@"username"]];
		return YES;
	}
	if ([kind isEqualToString:@"settings"]) {
		[self openLinkedSettingsPage:route[@"page"] rule:route[@"rule"]];
		return YES;
	}
	if ([kind isEqualToString:@"tab"]) {
		[self openLinkedTab:route[@"name"] section:route[@"section"]];
		return YES;
	}
	if ([kind isEqualToString:@"background"]) {
		(void)route[@"backgroundName"];
		[self pushLinkedScreen:[[TGBackgroundsViewController alloc] init]];
		return YES;
	}
	if ([kind isEqualToString:@"botAddToChannel"] || [kind isEqualToString:@"botStartInGroup"]) {
		[self addLinkedBot:route];
		return YES;
	}
	if ([kind isEqualToString:@"savedMessages"]) {
		[self pushLinkedChat:[[TGMessageStore shared] savedMessagesChatId]
					   title:TGLocalized(@"Saved Messages") text:nil];
		return YES;
	}
	if ([kind isEqualToString:@"newStory"]) {
		[TGStoryComposerViewController openFromController:self chatId:[[TGMessageStore shared] savedMessagesChatId]
													title:@"Your Story" onPosted:nil];
		return YES;
	}
	if ([kind isEqualToString:@"search"]) {
		[self pushLinkedScreen:[[TGSearchViewController alloc] init]];
		return YES;
	}
	if ([kind isEqualToString:@"newMessage"] || [kind isEqualToString:@"newChannel"]) {
		[self openLinkedCompose:[kind isEqualToString:@"newChannel"]];
		return YES;
	}
	if ([kind isEqualToString:@"giftCode"]) {
		[self openLinkedGiftCode:route[@"code"]];
		return YES;
	}
	if ([kind isEqualToString:@"textStyle"]) {
		__weak typeof(self) weakSelf = self;
		[[TGTextStylesStore shared] searchTextCompositionStyleNamed:route[@"name"]
														 completion:^(NSDictionary *style, NSString *error) {
			if (style)
				[weakSelf pushLinkedScreen:[[TGTextStylePreviewViewController alloc] initWithStyle:style]];
			else
				[weakSelf showLinkError];
		}];
		return YES;
	}
	if ([kind isEqualToString:@"auction"]) {
		__weak typeof(self) weakSelf = self;
		[[TGStarsStore shared] auctionById:route[@"id"] completion:^(NSDictionary *auction, NSString *error) {
			if (auction)
				[weakSelf pushLinkedScreen:[TGGiftAuctionViewController screenForAuctions:@[auction]]];
			else
				[weakSelf showLinkError];
		}];
		return YES;
	}
	if ([kind isEqualToString:@"gift"]) {
		__weak typeof(self) weakSelf = self;
		[[TGProfileStore shared] giftNamed:route[@"name"] completion:^(NSDictionary *gift) {
			if (gift)
				[weakSelf pushLinkedScreen:[[TGGiftViewController alloc] initWithGift:gift]];
			else
				[weakSelf showLinkError];
		}];
		return YES;
	}
	if ([kind isEqualToString:@"affiliate"]) {
		__weak typeof(self) weakSelf = self;
		[[TGStarsStore shared] chatForAffiliateProgram:route[@"username"] referrer:route[@"referrer"]
											completion:^(int64_t chatId, NSString *title) {
			if (chatId)
				[weakSelf pushLinkedChat:chatId title:title text:nil];
			else
				[weakSelf showLinkError];
		}];
		return YES;
	}
	if ([kind isEqualToString:@"confirmPhone"]) {
		[self confirmLinkedPhone:route[@"phone"] hash:route[@"hash"]];
		return YES;
	}
	if ([kind isEqualToString:@"game"]) {
		[self shareLinkedGame:route];
		return YES;
	}
	if ([kind isEqualToString:@"messageDraft"]) {
		NSString *text = route[@"text"] ?: @"";
		(void)[route[@"containsLink"] boolValue];
		__weak typeof(self) weakSelf = self;
		TGForwardPicker *picker = [[TGForwardPicker alloc] init];
		picker.onPicked = ^(int64_t pickedChatId) {
			TGChatViewController *me = weakSelf;
			if (pickedChatId == me.chatId && text.length) {
				me.input.text = text;
				[me inputChanged];
			} else {
				[me pushLinkedChat:pickedChatId title:nil text:text];
			}
		};
		[TGPresent presentModal:picker kind:TGModalForm from:self];
		return YES;
	}
	if ([kind isEqualToString:@"giftCollection"] || [kind isEqualToString:@"storyAlbum"]) {
		NSString *username = route[@"username"] ?: @"";
		(void)route[@"collectionId"];
		(void)route[@"albumId"];
		__weak typeof(self) weakSelf = self;
		[[TGMessageStore shared] chatWithUsername:username completion:^(int64_t chatId, NSString *title) {
			TGChatViewController *me = weakSelf;
			if (!me) return;
			if (!chatId) { [me showLinkError]; return; }
			TGProfileViewController *p = [[TGProfileViewController alloc] initWithChatId:chatId userId:0 title:title ?: username];
			[me pushLinkedScreen:p];
		}];
		return YES;
	}
	if ([kind isEqualToString:@"webApp"]) {
		NSString *username = route[@"botUsername"], *app = route[@"shortName"], *start = route[@"startParameter"];
		__weak typeof(self) weakSelf = self;
		[[TGMessageStore shared] chatWithUsername:username completion:^(int64_t botId, NSString *title) {
			TGChatViewController *me = weakSelf;
			if (!me) return;
			if (!botId) { [me showLinkError]; return; }
			if ([app length])
				[TGWebAppLauncher openApp:app ofBot:botId name:title chat:me.chatId startParameter:start mode:route[@"mode"] from:me];
			else
				[TGWebAppLauncher openMainAppOfBot:botId name:title chat:me.chatId startParameter:start mode:route[@"mode"] from:me];
		}];
		return YES;
	}
	if ([kind isEqualToString:@"publicChat"] || [kind isEqualToString:@"phoneNumber"]) {
		[self openLinkedPeer:route];
		return YES;
	}
	if ([kind isEqualToString:@"businessChat"]) {
		__weak typeof(self) weakSelf = self;
		[[TGBusinessStore shared] businessChatLinkInfoForName:route[@"linkName"]
												   completion:^(NSDictionary *info, NSString *error) {
			TGChatViewController *me = weakSelf;
			int64_t chatId = [info[@"chat_id"] longLongValue];
			NSDictionary *text = [info[@"text"] isKindOfClass:NSDictionary.class] ? info[@"text"] : nil;
			if (chatId)
				[me pushLinkedChat:chatId title:nil text:text[@"text"]];
			else
				[me showLinkError];
		}];
		return YES;
	}
	if ([kind isEqualToString:@"invoice"]) {
		[TGStarsCheckout payInvoice:TGNamedInvoice(route[@"name"]) media:nil place:nil from:self done:nil];
		return YES;
	}
	if ([kind isEqualToString:@"premium"]) {
		[self pushLinkedScreen:[[TGPremiumViewController alloc] initWithStyle:UITableViewStyleGrouped]];
		return YES;
	}
	if ([kind isEqualToString:@"starPurchase"]) {
		(void)route[@"starCount"];
		(void)route[@"purpose"];
		[self pushLinkedScreen:[[TGStarsGiftsViewController alloc] init]];
		return YES;
	}
	if ([kind isEqualToString:@"requestManagedBot"]) {
		NSString *msg = [NSString stringWithFormat:@"Manager: @%@\nSuggested: %@ (@%@)",
				route[@"managerUsername"] ?: @"",
				route[@"suggestedName"] ?: @"",
				route[@"suggestedUsername"] ?: @""];
		[TGAlertSheet showMessage:msg title:TGLocalized(@"Create Managed Bot") inView:self.view];
		return YES;
	}
	if ([kind isEqualToString:@"proxy"]) {
		[self askToAddLinkedProxy:route];
		return YES;
	}
	if ([kind isEqualToString:@"folderInvite"]) {
		[self askToAddLinkedFolder:route[@"link"]];
		return YES;
	}
	if ([kind isEqualToString:@"languagePack"]) {
		[self askToApplyLinkedLanguage:route[@"packId"]];
		return YES;
	}
	if ([kind isEqualToString:@"videoChat"]) {
		__weak typeof(self) weakSelf = self;
		[[TGMessageStore shared] chatWithUsername:route[@"username"] completion:^(int64_t chatId, NSString *title){
			TGChatViewController *me = weakSelf;
			if (!chatId) {
				[TGSnackbar showInView:me.navigationController.view text:TGLocalized(@"An error occurred.")
							   seconds:2 onCommit:nil];
				return;
			}
			TGGroupCallViewController *call = [[TGGroupCallViewController alloc] initWithChatId:chatId groupCallId:0];
			call.inviteHash = route[@"inviteHash"];
			[me pushLinkedScreen:call];
		}];
		return YES;
	}
	if ([kind isEqualToString:@"attachmentBot"]) {
		[self openAttachmentBot:route];
		return YES;
	}
	return NO;
}

/// Asks to put the bot on the attachment menu when it is not there yet, then
/// opens it in the chat the link means.
- (void)openAttachmentBot:(NSDictionary *)route {
	__weak typeof(self) weakSelf = self;
	void (^refuse)(NSString *) = ^(NSString *text){
		TGChatViewController *me = weakSelf;
		if (me)
			[TGSnackbar showInView:me.navigationController.view text:text seconds:2 onCommit:nil];
	};
	[[TGMessageStore shared] chatWithUsername:route[@"username"] completion:^(int64_t botId, NSString *name){
		if (!botId) {
			refuse(TGLocalized(@"An error occurred."));
			return;
		}
		void (^openIn)(int64_t) = ^(int64_t chatId){
			TGChatViewController *me = weakSelf;
			UIViewController *from = me;
			if (chatId && chatId != me.chatId) {
				[me pushLinkedChat:chatId title:nil text:nil];
				from = me.navigationController.topViewController;
			}
			[TGWebAppLauncher openURL:route[@"url"] ofBot:botId name:name ?: @"" chat:chatId from:from];
		};
		void (^open)(void) = ^{
			TGChatViewController *me = weakSelf;
			if ([route[@"choose"] boolValue]) {
				TGForwardPicker *picker = [[TGForwardPicker alloc] init];
				picker.onPicked = openIn;
				[TGPresent presentModal:picker kind:TGModalForm from:me];
			} else if ([route[@"chat"] length])
				[[TGMessageStore shared] chatWithUsername:route[@"chat"] completion:^(int64_t chatId, NSString *title){
					if (chatId) openIn(chatId); else refuse(TGLocalized(@"An error occurred."));
				}];
			else
				openIn(me.chatId ?: botId);
		};
		for (NSDictionary *bot in [[TGSendStore shared] attachmentMenuBots])
			if ([bot[@"botUserId"] longLongValue] == botId) {
				open();
				return;
			}
		[TGAlertSheet showConfirm:TGLocalizedFormat(
				@"%@ requests your permission to be added as an option to your attachments menu, so you can access it from any chat.", name)
							title:TGLocalized(@"Add to Attachment Menu") action:TGLocalized(@"Add")
					  destructive:NO inView:weakSelf.navigationController.view onConfirm:^{
			[[TGSendStore shared] toggleBotAddedToAttachmentMenu:botId add:YES completion:^(BOOL ok, NSString *error){
				dispatch_async(dispatch_get_main_queue(), ^{
					if (ok) open(); else refuse(TGLocalized(@"This bot can't be added to the attachment menu."));
				});
			}];
		}];
	}];
}

- (void)pushLinkedChat:(int64_t)chatId title:(NSString *)title text:(NSString *)text {
	TGChatViewController *chat = [[TGChatViewController alloc] init];
	chat.chatId = chatId;
	chat.chatTitle = title.length ? title : ([[TGMessageStore shared] titleForChat:chatId] ?: @"");
	chat.initialText = text;
	[self pushLinkedScreen:chat];
}

/// t.me/bot?startgroup, ?startchannel: the picked chat, a question, then the
/// bot joins, as an admin when the link names rights.
- (void)addLinkedBot:(NSDictionary *)route {
	__weak typeof(self) weakSelf = self;
	NSDictionary *rights = [route[@"rights"] count] ? route[@"rights"] : nil;
	[[TGMessageStore shared] chatWithUsername:route[@"botUsername"] completion:^(int64_t botId, NSString *name) {
		TGChatViewController *me = weakSelf;
		if (!me) return;
		if (!botId) { [me showLinkError]; return; }
		TGForwardPicker *picker = [[TGForwardPicker alloc] init];
		picker.onPicked = ^(int64_t chatId) {
			NSString *title = [[TGMessageStore shared] titleForChat:chatId] ?: @"";
			UIView *host = weakSelf.navigationController.view ?: weakSelf.view;
			if (!host) return;
			[TGAlertSheet showConfirm:rights
						? TGLocalizedFormat(@"Are you sure you want to add the bot as an admin in %@?", title)
						: TGLocalizedFormat(@"Are you sure you want to add the bot as a member in %@?", title)
								title:rights ? TGLocalized(@"Add Bot as Admin?") : TGLocalized(@"Add Bot as Member?")
							   action:rights ? TGLocalized(@"Add as Admin") : TGLocalized(@"Add as Member")
						  destructive:NO inView:host onConfirm:^{
				[[TGGroupStore shared] addBot:botId toChat:chatId parameter:route[@"startParameter"] rights:rights
								   completion:^(NSString *error) {
					TGChatViewController *live = weakSelf;
					if (error)
						[TGAlertSheet showMessage:error title:nil inView:live.navigationController.view ?: live.view];
					else
						[live pushLinkedChat:chatId title:title text:nil];
				}];
			}];
		};
		[TGPresent presentModal:picker kind:TGModalForm from:me];
	}];
}

/// t.me/bot?game=: the chat to play it in.
- (void)shareLinkedGame:(NSDictionary *)route {
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] chatWithUsername:route[@"botUsername"] completion:^(int64_t botId, NSString *name) {
		TGChatViewController *me = weakSelf;
		if (!me) return;
		if (!botId) { [me showLinkError]; return; }
		TGForwardPicker *picker = [[TGForwardPicker alloc] init];
		picker.onPicked = ^(int64_t chatId) {
			NSString *title = [[TGMessageStore shared] titleForChat:chatId] ?: @"";
			UIView *host = weakSelf.navigationController.view ?: weakSelf.view;
			if (!host) return;
			[TGAlertSheet showConfirm:chatId > 0 ? TGLocalizedFormat(@"Share the game with %@?", title)
											 : TGLocalizedFormat(@"Share the game with \"%@\"?", title)
								title:nil action:TGLocalized(@"Send") destructive:NO inView:host onConfirm:^{
				[[TGSendStore shared] sendGame:route[@"game"] ofBot:botId toChat:chatId];
				if (chatId != weakSelf.chatId)
					[weakSelf pushLinkedChat:chatId title:title text:nil];
			}];
		};
		[TGPresent presentModal:picker kind:TGModalForm from:me];
	}];
}

/// New Message, or its New Channel form, belongs to the chat list.
- (void)openLinkedCompose:(BOOL)channel {
	for (UINavigationController *tab in self.tabBarController.viewControllers) {
		if (![tab isKindOfClass:UINavigationController.class])
			continue;
		TGChatListViewController *list = (TGChatListViewController *)tab.viewControllers.firstObject;
		if (![list isKindOfClass:TGChatListViewController.class])
			continue;
		if (channel)
			[list openNewChannelFormFrom:self];
		else {
			self.tabBarController.selectedViewController = tab;
			[list composeTapped];
		}
		return;
	}
	[self showLinkError];
}

/// t.me/giftcode/: who gave it, to whom and what for (PremiumGiftCodeScreen).
- (void)openLinkedGiftCode:(NSString *)code {
	__weak typeof(self) weakSelf = self;
	[[TGStarsStore shared] checkPremiumGiftCode:code completion:^(NSDictionary *info, NSString *error) {
		TGChatViewController *me = weakSelf;
		if (!me) return;
		if (!info) {
			[TGAlertSheet showMessage:error title:nil inView:me.navigationController.view ?: me.view];
			return;
		}
		NSString *(^name)(int64_t) = ^NSString *(int64_t peer) {
			return (peer > 0 ? [[TGMessageStore shared] nameForUserId:peer]
							 : [[TGMessageStore shared] titleForChat:peer]) ?: @"";
		};
		int64_t creator = [info[@"creatorId"] longLongValue], user = [info[@"userId"] longLongValue];
		double used = [info[@"useDate"] doubleValue];
		NSMutableArray *rows = [NSMutableArray array];
		if (creator)
			[rows addObject:TGTapRow(TGLocalized(@"From"), name(creator), nil)];
		[rows addObject:TGTapRow(TGLocalized(@"To"), user ? name(user) : TGLocalized(@"No recipient"), nil)];
		[rows addObject:TGTapRow(TGLocalized(@"Gift"), TGLocalizedPlural(@"Telegram Premium for %d month",
				@"Telegram Premium for %d months", [info[@"monthCount"] integerValue]), nil)];
		[rows addObject:TGTapRow(TGLocalized(@"Reason"), [info[@"isFromGiveaway"] boolValue]
				? (user ? TGLocalized(@"Giveaway") : TGLocalized(@"Incomplete Giveaway"))
				: TGLocalized(@"You were selected by the channel"), nil)];
		[rows addObject:TGTapRow(TGLocalized(@"Date"), TGAppDate([info[@"creationDate"] doubleValue],
				NSDateFormatterMediumStyle, NSDateFormatterShortStyle), nil)];
		TGRowsViewController *page = [[TGRowsViewController alloc] init];
		page.pageKind = TGPageKindDetail;
		page.title = used > 0 ? TGLocalized(@"Used Gift Link") : TGLocalized(@"Gift Link");
		__weak TGRowsViewController *weakPage = page;
		NSMutableArray *sections = [NSMutableArray arrayWithObject:TGSection(nil, used > 0
				? TGLocalizedFormat(@"This link was used on %@.",
						TGAppDate(used, NSDateFormatterMediumStyle, NSDateFormatterShortStyle))
				: TGLocalized(@"This link hasn't been used yet."), rows)];
		int64_t mine = [[[TGMessageStore shared] me][@"id"] longLongValue];
		if (used <= 0 && (!user || user == mine))
			[sections addObject:TGSection(nil, nil, @[TGActionRow(TGLocalized(@"Use Link"), ^{
				[[TGStarsStore shared] applyPremiumGiftCode:code completion:^(BOOL ok, NSString *failure) {
					TGRowsViewController *shown = weakPage;
					if (!shown) return;
					if (ok) {
						UIView *over = shown.navigationController.view;
						[shown.navigationController popViewControllerAnimated:YES];
						[TGSnackbar showInView:over text:TGLocalized(@"Done") seconds:2 onCommit:nil];
					} else {
						[TGAlertSheet showMessage:failure title:nil inView:shown.view];
					}
				}];
			})])];
		page.sections = sections;
		[me pushLinkedScreen:page];
	}];
}

/// t.me/confirmphone: somebody asked to delete this account; the code sent to
/// its number stops that (confirmPhoneNumberCodeController).
- (void)confirmLinkedPhone:(NSString *)phone hash:(NSString *)hash {
	__weak typeof(self) weakSelf = self;
	NSString *number = [phone hasPrefix:@"+"] ? phone : [@"+" stringByAppendingString:phone];
	[[TGAccountStore shared] sendOwnershipCodeToPhone:phone hash:hash completion:^(NSDictionary *info, NSString *error) {
		TGChatViewController *me = weakSelf;
		UIView *host = me.navigationController.view ?: me.view;
		if (!host) return;
		if (!info) {
			[TGAlertSheet showMessage:error title:nil inView:host];
			return;
		}
		[TGAlertSheet showInput:TGLocalized(@"Cancel Account Reset")
						message:TGLocalizedFormat(@"Somebody with access to your phone number %@ has requested to delete your Telegram account and reset your 2-Step Verification password.\n\nIf it wasn't you, please enter the code we've just sent you via SMS to your number.", number)
					placeholder:TGLocalized(@"Code") text:nil action:TGLocalized(@"Next") inView:host
					   onSubmit:^(NSString *code) {
			[[TGAccountStore shared] checkPhoneNumberChangeCode:code completion:^(NSString *failure) {
				TGChatViewController *live = weakSelf;
				UIView *over = live.navigationController.view ?: live.view;
				if (over)
					[TGAlertSheet showMessage:failure ?: TGLocalizedFormat(@"The deletion process was cancelled for your account %@.", number)
										title:nil inView:over];
			}];
		}];
	}];
}

/// A person or public chat whose link carries a text to send or asks for the
/// profile (t.me/name?text=, ?profile).
- (void)openLinkedPeer:(NSDictionary *)route {
	__weak typeof(self) weakSelf = self;
	void (^open)(int64_t, int64_t, NSString *) = ^(int64_t chatId, int64_t userId, NSString *title) {
		TGChatViewController *me = weakSelf;
		if (!chatId)
			[me showLinkError];
		else if ([route[@"profile"] boolValue])
			[me pushLinkedScreen:[[TGProfileViewController alloc] initWithChatId:chatId userId:userId title:title]];
		else
			[me pushLinkedChat:chatId title:title text:route[@"text"]];
	};
	NSString *username = route[@"username"], *phone = route[@"phone"];
	if (username) {
		[[TGMessageStore shared] chatWithUsername:username completion:^(int64_t chatId, NSString *title) {
			open(chatId, 0, title.length ? title : username);
		}];
		return;
	}
	[[TGMessageStore shared] userForPhone:phone completion:^(NSDictionary *user) {
		int64_t userId = [user[@"id"] longLongValue];
		if (!userId) {
			open(0, 0, nil);
			return;
		}
		[[TGMessageStore shared] privateChatWithUser:userId completion:^(int64_t chatId) {
			open(chatId, userId, [[TGMessageStore shared] nameForUserId:userId] ?: phone);
		}];
	}];
}

/// Official pushes a preview with Server, Port and Connect Proxy
/// (ProxyServerPreviewScreen); the same rows as a question here.
- (void)askToAddLinkedProxy:(NSDictionary *)route {
	NSMutableArray *lines = [NSMutableArray arrayWithObjects:
		[NSString stringWithFormat:@"%@: %@", TGLocalized(@"Server"), route[@"server"]],
		[NSString stringWithFormat:@"%@: %@", TGLocalized(@"Port"), route[@"port"]], nil];
	if ([route[@"username"] length])
		[lines addObject:[NSString stringWithFormat:@"%@: %@", TGLocalized(@"Username"), route[@"username"]]];
	if ([route[@"secret"] length])
		[lines addObject:[NSString stringWithFormat:@"%@: %@", TGLocalized(@"Secret"), route[@"secret"]]];
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:[lines componentsJoinedByString:@"\n"]
						title:TGLocalized(@"Proxy")
					   action:TGLocalized(@"Connect Proxy")
				  destructive:NO
					   inView:self.view
					onConfirm:^{
		[[TGSettingsStore shared] addProxyAtServer:route[@"server"] port:[route[@"port"] integerValue]
											  kind:route[@"kind"] username:route[@"username"]
										  password:route[@"password"] secret:route[@"secret"]
											enable:YES completion:^(NSInteger proxyId) {
			if (!proxyId)
				[weakSelf showLinkError];
		}];
	}];
}

/// The same question Settings asks for a pasted t.me/addlist link.
- (void)askToAddLinkedFolder:(NSString *)link {
	__weak typeof(self) weakSelf = self;
	[[TGSettingsStore shared] checkFolderInviteLink:link completion:^(NSDictionary *folder) {
		TGChatViewController *me = weakSelf;
		if (!me)
			return;
		if (!folder) {
			[me showLinkError];
			return;
		}
		[TGAlertSheet showConfirm:folder[@"name"] title:TGLocalized(@"Add Folder") action:TGLocalized(@"Add")
					  destructive:NO inView:me.view onConfirm:^{
			[[TGSettingsStore shared] addFolderByInviteLink:link chatIds:folder[@"missing"] ?: @[]
												 completion:^(BOOL ok) {
				if (!ok)
					[weakSelf showLinkError];
			}];
		}];
	}];
}

/// Official LanguageLinkPreviewController: the pack's name, how complete an
/// unofficial one is, and Change.
- (void)askToApplyLinkedLanguage:(NSString *)packId {
	__weak typeof(self) weakSelf = self;
	[[TGSettingsStore shared] languagePackInfo:packId completion:^(NSDictionary *info) {
		TGChatViewController *me = weakSelf;
		if (!me)
			return;
		if (!info) {
			[me showLinkError];
			return;
		}
		NSString *name = [info[@"name"] length] ? info[@"name"] : packId;
		if ([packId isEqualToString:TGAppLanguage()]) {
			[TGAlertSheet showMessage:[TGLocalized(@"The language %1$@ is already active.")
					stringByReplacingOccurrencesOfString:@"%1$@" withString:name]
								title:nil inView:me.view];
			return;
		}
		NSString *text;
		if ([info[@"official"] boolValue]) {
			text = TGLocalized(@"You are about to apply a language pack **%1$@**.\n\nThis will translate the entire interface. You can suggest corrections in the [translation panel]().\n\nYou can change your language back at any time in Settings.");
		} else {
			long total = [info[@"total"] longValue];
			long percent = total ? [info[@"translated"] longValue] * 100 / total : 0;
			text = [TGLocalized(@"You are about to apply a custom language pack **%1$@** that is %2$@% complete.\n\nThis will translate the entire interface. You can suggest corrections in the [translation panel]().\n\nYou can change your language back at any time in Settings.")
					stringByReplacingOccurrencesOfString:@"%2$@" withString:[NSString stringWithFormat:@"%ld", percent]];
		}
		text = [text stringByReplacingOccurrencesOfString:@"%1$@" withString:name];
		for (NSString *mark in @[@"**", @"[", @"]()"])
			text = [text stringByReplacingOccurrencesOfString:mark withString:@""];
		[TGAlertSheet showConfirm:text title:TGLocalized(@"Change Language?") action:TGLocalized(@"Change")
					  destructive:NO inView:me.view onConfirm:^{
			void (^apply)(BOOL) = ^(BOOL ok) {
				if (!ok) {
					[weakSelf showLinkError];
					return;
				}
				// The same steps as a tap in Settings > Language.
				TGSetAppLanguage(packId);
				TGSetTelegramLanguageLookup(nil);
				[[TGSettingsStore shared] setLanguage:packId];
				[[TGSettingsStore shared] loadAppLanguagePack:packId completion:^(BOOL loaded) {
					TGChatViewController *again = weakSelf;
					if (again)
						[TGAlertSheet showMessage:TGLocalized(@"Restart")
											title:TGLocalized(@"Interface Language") inView:again.view];
				}];
			};
			if ([info[@"installed"] boolValue] || [info[@"official"] boolValue])
				apply(YES);
			else
				[[TGSettingsStore shared] addCustomServerLanguagePack:packId completion:apply];
		}];
	}];
}

/// The reader for the page; a page Telegram has no reader for opens at the
/// link's fallback address instead (internalLinkTypeInstantView.fallback_url).
- (void)openLinkedInstantView:(NSString *)url fallback:(NSString *)fallback {
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] instantViewForURL:url onlyLocal:NO completion:^(NSDictionary *view){
		TGChatViewController *me = weakSelf;
		if (!me)
			return;
		NSArray *blocks = view[@"blocks"];
		if ([blocks isKindOfClass:NSArray.class] && blocks.count) {
			[me openInstantViewForLink:url view:view];
			return;
		}
		[me presentExternalLink:[fallback length] ? fallback : url];
	}];
}

/// One story, or with no id the poster's current ones (a live story link).
- (void)openLinkedStoryOf:(NSString *)username storyId:(int32_t)storyId {
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] chatWithUsername:username completion:^(int64_t chatId, NSString *title){
		TGChatViewController *me = weakSelf;
		if (!me)
			return;
		if (!chatId) {
			[me showLinkError];
			return;
		}
		NSString *name = title.length ? title : username;
		if (storyId) {
			[me pushLinkedScreen:[[TGStoryViewerViewController alloc] initWithChatId:chatId
					title:name stories:@[@(storyId)] startIndex:0 canManage:NO]];
			return;
		}
		[[TGStoryStore shared] activeStoryRowForChat:chatId completion:^(NSDictionary *row){
			TGChatViewController *again = weakSelf;
			NSArray *stories = [row[@"stories"] isKindOfClass:NSArray.class] ? row[@"stories"] : nil;
			if (!again)
				return;
			if (!stories.count) {
				[again showLinkError];
				return;
			}
			[again pushLinkedScreen:[[TGStoryViewerViewController alloc] initWithChatId:chatId
					title:name stories:stories startIndex:0 canManage:NO]];
		}];
	}];
}

/// A channel's direct messages: the channel resolves, its full record names
/// the messages chat, and that chat opens.
- (void)openDirectMessagesOf:(NSString *)username {
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] chatWithUsername:username completion:^(int64_t chatId, NSString *title){
		if (!chatId) {
			[weakSelf showLinkError];
			return;
		}
		[[TGMessageStore shared] chatProfile:chatId completion:^(NSDictionary *info){
			TGChatViewController *me = weakSelf;
			int64_t dmId = [info[@"directMessagesChatId"] longLongValue];
			if (!me)
				return;
			if (!dmId) {
				[me showLinkError];
				return;
			}
			TGChatViewController *chat = [[TGChatViewController alloc] init];
			chat.chatId = dmId;
			chat.chatTitle = title.length ? title : username;
			[me pushLinkedScreen:chat];
		}];
	}];
}

- (void)openLinkedSettingsPage:(NSString *)page rule:(NSString *)rule {
	if ([page isEqualToString:@"privacyRule"]) {
		NSUInteger index = [[TGSettingsViewController privacySettings] indexOfObject:rule];
		if (index != NSNotFound) {
			NSString *title = [TGSettingsViewController privacyTitles][index];
			[self pushLinkedScreen:[[TGPrivacyRuleViewController alloc] initWithSetting:rule
					title:TGLocalized(title)]];
			return;
		}
		page = @"privacy";
	}
	if ([page isEqualToString:@"storage"]) {
		[self pushLinkedScreen:[[TGStorageViewController alloc] init]];
		return;
	}
	if ([page isEqualToString:@"sessions"]) {
		[self pushLinkedScreen:[[TGSessionsViewController alloc] init]];
		return;
	}
	if ([page isEqualToString:@"editProfile"]) {
		[self pushLinkedScreen:[[TGEditProfileViewController alloc] init]];
		return;
	}
	if ([page isEqualToString:@"stars"]) {
		[self pushLinkedScreen:[[TGStarsViewController alloc] initWithStyle:UITableViewStyleGrouped]];
		return;
	}
	if ([page isEqualToString:@"business"]) {
		[self pushLinkedScreen:[[TGBusinessViewController alloc] init]];
		return;
	}
	if ([page isEqualToString:@"privacyPolicy"]) {
		[TGBrowserViewController openURL:[NSURL URLWithString:@"https://telegram.org/privacy"] from:self];
		return;
	}
	if ([page isEqualToString:@"faq"]) {
		[self openLinkedInstantView:@"https://telegram.org/faq" fallback:@"https://telegram.org/faq"];
		return;
	}
	if ([page isEqualToString:@"qrCode"]) {
		NSDictionary *me = [[TGMessageStore shared] me];
		NSString *username = [me[@"username"] isKindOfClass:NSString.class] ? me[@"username"] : nil;
		NSString *code = username.length
				? [NSString stringWithFormat:@"https://t.me/%@", username]
				: [NSString stringWithFormat:@"tg://user?id=%lld", (long long)[me[@"id"] longLongValue]];
		TGAccountQRViewController *qr = [[TGAccountQRViewController alloc] init];
		qr.code = code;
		qr.userId = [me[@"id"] longLongValue];
		[self pushLinkedScreen:qr];
		return;
	}
	NSDictionary *pages = @{
		@"appearance"    : @(TGSettingsPageAppearance),
		@"folders"       : @(TGSettingsPageFolders),
		@"data"          : @(TGSettingsPageData),
		@"language"      : @(TGSettingsPageLanguage),
		@"notifications" : @(TGSettingsPageNotifications),
		@"powerSaving"   : @(TGSettingsPagePowerSaving),
		@"privacy"       : @(TGSettingsPagePrivacy),
		@"blocked"       : @(TGSettingsPageBlocked),
		@"passcode"      : @(TGSettingsPagePasscode),
		@"proxy"         : @(TGSettingsPageProxy),
		@"autosave"      : @(TGSettingsPageAutosave),
		@"wallpaper"     : @(TGSettingsPageWallpaper),
		@"autoNight"     : @(TGSettingsPageAutoNight),
	};
	TGSettingsViewController *settings = [[TGSettingsViewController alloc] init];
	settings.page = (TGSettingsPage)[pages[page] integerValue];
	[self pushLinkedScreen:settings];
	// These three are rows of the root, not pages: it opens and does them.
	SEL then = [page isEqualToString:@"askQuestion"] ? @selector(openSupport)
			: [page isEqualToString:@"search"] ? @selector(focusSettingsSearch)
			: [page isEqualToString:@"sendGift"] ? @selector(openSendGift) : NULL;
	if (then)
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)),
				dispatch_get_main_queue(), ^{ [settings performSelector:then withObject:nil afterDelay:0]; });
}

- (void)openLinkedTab:(NSString *)name section:(NSString *)section {
	if ([name isEqualToString:@"calls"]) {
		TGSettingsViewController *calls = [[TGSettingsViewController alloc] init];
		calls.page = TGSettingsPageRecentCalls;
		[self pushLinkedScreen:calls];
		return;
	}
	if ([name isEqualToString:@"contacts"]) {
		if ([section isEqualToString:@"new"]) {
			[TGPresent presentModal:[[TGNewContactViewController alloc] init]
							   kind:TGModalForm from:self];
			return;
		}
		[self pushLinkedScreen:[[TGContactsViewController alloc] init]];
		return;
	}
	if ([name isEqualToString:@"profile"]) {
		int64_t me = [[TGMessageStore shared] savedMessagesChatId];
		[self pushLinkedScreen:[[TGProfileViewController alloc] initWithChatId:me
				userId:me title:TGLocalized(@"My Profile")]];
	}
}

@end
