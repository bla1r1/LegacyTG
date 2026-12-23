//
// TGChatViewController+Bots.m - what a bot puts in a chat besides text: the
// buttons under its messages and the keyboard it can swap in for the system
// one. Neither was drawn before, so a bot that asked a question offered no
// way to answer it.
//
#import "TGChatParityModel.h"
#import "TGWebAppLauncher.h"
#import "TGChatViewControllerInternal.h"
#import "TGLocalization.h"
#import "TGOptions.h"
#import "TGClientNotifications.h"
#import "TGSettingsStore.h"
#import "TGProfileViewController.h"
#import "TGDevShowcase.h"
#import "TGForwardPicker.h"
#import "TGPresent.h"
#import "TGMediaStore.h"
#import "TGGroupStore.h"
#import "TGStickerStore.h"
#import "TGMessageLayout.h"
#import "TGPollComposeViewController.h"
#import "TGUserPickerViewController.h"
#import "TGOneShotLocation.h"
#import "TGSuggestedOffer.h"
#import "TGSuggestPostViewController.h"
#import <objc/runtime.h>

static char kTGAutocompleteKindKey;
static char kTGAutocompleteTokenRangeKey;

@implementation TGChatViewController (Bots)

#pragma mark - inline buttons

/// The tapped button's message and place come from where it sits: the tag is
/// row * 16 + column, and the row is found from the table.
- (void)botButtonTapped:(UIButton *)key {
	CGPoint at = [key convertPoint:CGPointZero toView:self.table];
	NSIndexPath *path = [self.table indexPathForRowAtPoint:at];
	if (!path || path.row >= (NSInteger)self.messages.count)
		return;
	NSDictionary *m = self.messages[path.row];
	NSArray *rows = m[@"inlineRows"];
	NSUInteger r = (NSUInteger)key.tag / 16, c = (NSUInteger)key.tag % 16;
	if (r >= rows.count || c >= [rows[r] count])
		return;
	[self pressBotButton:rows[r][c] onMessage:m];
}

/// A game card's Play: the bot hands out the page, which opens in the app
/// as official opens games.
- (void)playGameOfMessage:(NSDictionary *)m {
	NSDictionary *game = [m[@"game"] isKindOfClass:NSDictionary.class] ? m[@"game"] : @{};
	[self pressBotButton:@{@"kind" : @"callback", @"text" : game[@"title"] ?: @"",
						   @"gameShortName" : game[@"shortName"] ?: @""} onMessage:m];
}

- (void)pressBotButton:(NSDictionary *)button onMessage:(NSDictionary *)m {
	NSString *kind = button[@"kind"];
	int64_t chatId = self.chatId, messageId = [m[@"id"] longLongValue];
	__weak typeof(self) weakSelf = self;

	if ([kind isEqualToString:@"game"]) {
		NSDictionary *game = [m[@"game"] isKindOfClass:NSDictionary.class] ? m[@"game"] : @{};
		NSMutableDictionary *withGame = [button mutableCopy];
		withGame[@"kind"] = @"callback";
		withGame[@"gameShortName"] = game[@"shortName"] ?: @"";
		[self pressBotButton:withGame onMessage:m];
	} else if ([kind isEqualToString:@"callbackPassword"]) {
		[TGAlertSheet showSecureInput:TGLocalized(@"Enter Password")
							  message:TGLocalized(@"Please enter your 2-Step Verification password to complete the transfer.")
						  placeholder:TGLocalized(@"Password") action:TGLocalized(@"Done") inView:self.view
							 onSubmit:^(NSString *password){
			NSMutableDictionary *withPassword = [button mutableCopy];
			withPassword[@"kind"] = @"callback";
			withPassword[@"password"] = password;
			[weakSelf pressBotButton:withPassword onMessage:m];
		}];
	} else if ([kind isEqualToString:@"buy"]) {
		[self payInvoiceOfMessage:m];
	} else if ([kind isEqualToString:@"callback"]) {
		[[TGMessageStore shared] pressCallbackButton:button inChat:chatId messageId:messageId
									completion:^(NSString *text, BOOL alert, NSString *url, NSString *error){
			TGChatViewController *me = weakSelf;
			if (error)
				[TGSnackbar showInView:me.view text:error seconds:2 onCommit:nil];
			else if (url.length && [button[@"gameShortName"] length])
				[TGWebAppLauncher openGameURL:url title:[m[@"game"] isKindOfClass:NSDictionary.class] ? m[@"game"][@"title"] : nil
										ofBot:[m[@"viaBotId"] longLongValue] ?: [m[@"senderId"] longLongValue] from:me];
			else if (url.length)
				[me handleOpenLink:url];
			else if (text.length && alert)
				[TGAlertSheet showMessage:text title:(button[@"text"] ?: @"") inView:me.view];
			else if (text.length)
				[TGSnackbar showInView:me.view text:text seconds:2 onCommit:nil];
		}];
	} else if ([kind isEqualToString:@"url"]) {
		[self handleOpenLink:button[@"url"]];
	} else if ([kind isEqualToString:@"login"]) {
		[[TGMessageStore shared] loginURLForButton:button inChat:chatId messageId:messageId
								  completion:^(NSString *url, NSString *domain, NSString *error){
			TGChatViewController *me = weakSelf;
			if (url.length) {
				[me handleOpenLink:url];
				return;
			}
			if (!domain.length)
				return;
			[TGAlertSheet showConfirm:nil
								title:@"Log In"
							   action:@"Log In"
						  destructive:NO
							   inView:me.view
							onConfirm:^{
				[[TGMessageStore shared] confirmLoginButton:button inChat:chatId messageId:messageId
										   completion:^(NSString *link, NSString *refused){
					if (link.length)
						[weakSelf handleOpenLink:link];
					else
						[TGSnackbar showInView:weakSelf.view text:refused seconds:2 onCommit:nil];
				}];
			}];
		}];
	} else if ([kind isEqualToString:@"switch"]) {
		// Inline mode is typed into the composer: "@bot query" - here, or in
		// a chat the user picks first when the button says so.
		BOOL choose = [button[@"chooseChat"] boolValue] || [button[@"chatUsername"] length];
		[[TGMessageStore shared] userInfo:[m[@"senderId"] longLongValue] completion:^(NSDictionary *user){
			TGChatViewController *me = weakSelf;
			NSArray *names = user[@"usernames"][@"active_usernames"];
			NSString *bot = names.count ? [@"@" stringByAppendingString:names[0]] : @"";
			NSString *text = [[NSString stringWithFormat:@"%@ %@", bot, button[@"query"] ?: @""]
					stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
			if (!choose){
				me.input.text = text;
				[me.input becomeFirstResponder];
				[me inputChanged];
				return;
			}
			void (^typeIn)(int64_t) = ^(int64_t targetChatId){
				TGChatViewController *other = [[TGChatViewController alloc] init];
				other.chatId = targetChatId;
				other.chatTitle = [[TGMessageStore shared] titleForChat:targetChatId] ?: @"";
				other.hidesBottomBarWhenPushed = YES;
				[weakSelf.navigationController pushViewController:other animated:YES];
				(void)other.view;   // the composer is built in viewDidLoad
				other.input.text = text;
				[other inputChanged];
			};
			if ([button[@"chatUsername"] length]){
				[[TGMessageStore shared] chatWithUsername:button[@"chatUsername"] completion:^(int64_t named, NSString *title){
					if (named)
						typeIn(named);
				}];
				return;
			}
			TGForwardPicker *picker = [[TGForwardPicker alloc] init];
			picker.sourceChatId = me.chatId;
			picker.onPicked = typeIn;
			[TGPresent presentModal:picker kind:TGModalForm from:me];
		}];
	} else if ([kind isEqualToString:@"copy"]) {
		[UIPasteboard generalPasteboard].string = button[@"copy"] ?: @"";
		[TGSnackbar showInView:self.view text:@"Text copied." seconds:1 onCommit:nil];
	} else if ([kind isEqualToString:@"user"]) {
		int64_t userId = [button[@"userId"] longLongValue];
		TGProfileViewController *profile = [[TGProfileViewController alloc]
				initWithChatId:userId userId:userId title:button[@"text"]];
		[self.navigationController pushViewController:profile animated:YES];
	} else if ([kind isEqualToString:@"webApp"]) {
		// A message sent through a bot carries that bot's keys.
		int64_t botId = [m[@"viaBotId"] longLongValue] ?: [m[@"senderId"] longLongValue];
		[TGWebAppLauncher openURL:button[@"url"] ofBot:botId
				name:[[TGMessageStore shared] titleForChat:botId] ?: button[@"text"]
				chat:chatId from:self];
	} else {
		[TGSnackbar showInView:self.view text:@"Update Telegram" seconds:2 onCommit:nil];
	}
}

#pragma mark - bot commands

/// Official's "/" key sits where the keyboard key would (ChatTextInputPanelNode's
/// commands accessory) when the chat's bots have commands and no keyboard
/// is up; a reply keyboard takes the place instead.
- (void)refreshBotCommands {
	__weak typeof(self) weakSelf = self;
	void (^apply)(NSArray *) = ^(NSArray *commands){
		TGChatViewController *me = weakSelf;
		if (!me || me.replyKeyboard)
			return;
		me.botCommands = commands;
		[me refreshBotMenuButton];
		if (!commands.count){
			[me hideBotCommands];
			return;
		}
		if (!me.botCommandsToggle){
			UIButton *toggle = [UIButton buttonWithType:UIButtonTypeCustom];
			toggle.frame = CGRectMake(0, 0, TGMetricRow - TGMetricPadMedium, me.input.bounds.size.height);
			[toggle addTarget:me action:@selector(toggleBotCommands)
			 forControlEvents:UIControlEventTouchUpInside];
			me.botCommandsToggle = toggle;
		}
		[me.botCommandsToggle setImage:[TGIcons glyphNamed:@"botCommands"
				colour:[[TGTheme shared] secondaryTextColour] side:TGMetricMenuGlyph]
							  forState:UIControlStateNormal];
		me.input.rightView = me.botCommandsToggle;
		me.input.rightViewMode = UITextFieldViewModeAlways;
	};
#if TG_DEV
	NSArray *fixture = [TGDevShowcase botCommandsForChatId:self.chatId];
	if (fixture){
		apply(fixture);
		return;
	}
#endif
	[[TGMessageStore shared] botCommandsForChat:self.chatId completion:apply];
}

#pragma mark - posts for a channel

- (void)setCanSuggestPost:(BOOL)can {
	if (can == self.canSuggestPost)
		return;
	objc_setAssociatedObject(self, @selector(canSuggestPost), @(can), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	NSDictionary *kept = can ? [[TGMessageStore shared] draftOfferForChat:self.chatId] : nil;
	if (kept)
		[self offerPost:kept];
	else
		[self refreshSuggestPostKey];
}

- (BOOL)canSuggestPost {
	return [objc_getAssociatedObject(self, @selector(canSuggestPost)) boolValue];
}

- (void)setSuggestedOffer:(NSDictionary *)offer {
	objc_setAssociatedObject(self, @selector(suggestedOffer), offer, OBJC_ASSOCIATION_COPY_NONATOMIC);
	if (self.canSuggestPost)
		[self refreshSuggestPostKey];
}

- (NSDictionary *)suggestedOffer {
	return objc_getAssociatedObject(self, @selector(suggestedOffer));
}

/// In a channel's direct messages the field carries a key that offers the
/// post being typed for publishing; it leaves while an offer is up
/// (ChatInterfaceInputContexts, .suggestPost).
- (void)refreshSuggestPostKey {
	if (!self.canSuggestPost || self.suggestedOffer) {
		self.input.rightViewMode = UITextFieldViewModeNever;
		return;
	}
	UIButton *key = [UIButton buttonWithType:UIButtonTypeCustom];
	key.frame = CGRectMake(0, 0, TGMetricRow - TGMetricPadMedium, self.input.bounds.size.height);
	[key setImage:[TGIcons glyphNamed:@"compose" colour:[[TGTheme shared] secondaryTextColour] side:TGMetricMenuGlyph]
			forState:UIControlStateNormal];
	[key addTarget:self action:@selector(suggestPostTapped) forControlEvents:UIControlEventTouchUpInside];
	self.input.rightView = key;
	self.input.rightViewMode = UITextFieldViewModeAlways;
}

- (void)suggestPostTapped {
	[self offerPost:TGSuggestedOffer(0, 0)];
	[self.input becomeFirstResponder];
}

- (void)offerPost:(NSDictionary *)offer {
	self.suggestedOffer = offer;
	[self showComposeBanner:TGLocalized(@"Suggest a post below") subtitle:TGSuggestedOfferLine(offer)];
}

- (void)openSuggestedTerms {
	TGSuggestPostViewController *page = [[TGSuggestPostViewController alloc] init];
	page.offer = self.suggestedOffer;
	page.channelTitle = self.chatTitle;
	page.hidesBottomBarWhenPushed = YES;
	__weak typeof(self) weakSelf = self;
	page.onOffer = ^(NSDictionary *offer){ [weakSelf offerPost:offer]; };
	[self.navigationController pushViewController:page animated:YES];
}

/// A bot's own menu button carries the bot's text and opens its Mini App
/// (official ChatTextInputPanelNode menuButton). It takes the commands key's
/// place in the field, as official shows one or the other.
- (void)refreshBotMenuButton {
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] botMenuButtonForChat:self.chatId completion:^(NSString *text, NSString *url){
		TGChatViewController *me = weakSelf;
		if (!me)
			return;
		if (!text.length || me.replyKeyboard)
			return;
		UIButton *menu = [UIButton buttonWithType:UIButtonTypeCustom];
		menu.titleLabel.font = TGFontBodyStrong();
		[menu setTitle:text forState:UIControlStateNormal];
		[menu setTitleColor:[[TGTheme shared] accentColour] forState:UIControlStateNormal];
		[menu sizeToFit];
		menu.frame = CGRectMake(0, 0, menu.bounds.size.width + TGMetricPadMedium, me.input.bounds.size.height);
		int64_t bot = me.chatId;
		NSString *title = me.chatTitle;
		[menu addTarget:me action:@selector(botMenuButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
		objc_setAssociatedObject(menu, @selector(botMenuButtonTapped:), ^{
			TGChatViewController *again = weakSelf;
			if (again)
				[TGWebAppLauncher openURL:url ofBot:bot name:title chat:bot from:again];
		}, OBJC_ASSOCIATION_COPY_NONATOMIC);
		me.input.rightView = menu;
		me.input.rightViewMode = UITextFieldViewModeAlways;
	}];
}

- (void)botMenuButtonTapped:(UIButton *)menu {
	void (^open)(void) = objc_getAssociatedObject(menu, @selector(botMenuButtonTapped:));
	if (open)
		open();
}

- (void)hideBotCommands {
	[self.botCommandsPanel removeFromSuperview];
	self.botCommandsPanel = nil;
}

/// The list rises over the composer, a row per command: "/start" and what
/// it does, as official's commands panel shows them. A row sends its command.
- (void)toggleBotCommands {
	if (self.botCommandsPanel){
		[self hideBotCommands];
		return;
	}
	NSArray *commands = self.botCommands;
	if (!commands.count)
		return;
	TGTheme *theme = [TGTheme shared];
	CGFloat width = self.view.bounds.size.width;
	CGFloat rowH = TGMetricRow;
	CGFloat height = MIN((CGFloat)commands.count, TGMetricBotCommandRowsShown) * rowH;
	CGFloat bottom = CGRectGetMinY(self.inputBar.frame);
	UIScrollView *panel = [[UIScrollView alloc] initWithFrame:CGRectMake(0, bottom - height, width, height)];
	panel.backgroundColor = [theme inputBarColour];
	panel.contentSize = CGSizeMake(width, commands.count * rowH);
	for (NSUInteger i = 0; i < commands.count; i++){
		NSDictionary *command = commands[i];
		UIButton *row = [UIButton buttonWithType:UIButtonTypeCustom];
		row.frame = CGRectMake(0, i * rowH, width, rowH);
		row.tag = (NSInteger)i;
		[row addTarget:self action:@selector(botCommandTapped:) forControlEvents:UIControlEventTouchUpInside];
		UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(TGMetricPadLarge, 0,
				width - TGDoubled(TGMetricPadLarge), TGHalf(rowH) + TGMetricPadSmall)];
		name.backgroundColor = [UIColor clearColor];
		name.font = TGFontBodyStrong();
		name.textColor = [theme primaryTextColour];
		name.text = [@"/" stringByAppendingString:command[@"command"]];
		[row addSubview:name];
		UILabel *about = [[UILabel alloc] initWithFrame:CGRectMake(TGMetricPadLarge,
				TGHalf(rowH), width - TGDoubled(TGMetricPadLarge), TGHalf(rowH) - TGMetricPadSmall)];
		about.backgroundColor = [UIColor clearColor];
		about.font = TGFontCaption();
		about.textColor = [theme secondaryTextColour];
		about.text = command[@"description"];
		[row addSubview:about];
		UIView *rule = [[UIView alloc] initWithFrame:CGRectMake(TGMetricPadLarge, rowH - TGMetricHairline,
				width - TGMetricPadLarge, TGMetricHairline)];
		rule.backgroundColor = [theme separatorColour];
		[row addSubview:rule];
		[panel addSubview:row];
	}
	[self.view addSubview:panel];
	self.botCommandsPanel = panel;
}

- (void)botCommandTapped:(UIButton *)row {
	NSArray *commands = self.botCommands;
	if (row.tag < 0 || row.tag >= (NSInteger)commands.count)
		return;
	// ponytail: "/cmd" without "@bot"; a group with two bots that share a
	// command name answers from both, as Telegram itself routes it.
	NSString *text = [@"/" stringByAppendingString:commands[(NSUInteger)row.tag][@"command"]];
	[[TGSendStore shared] sendText:text toChat:self.chatId thread:self.threadId];
	[self hideBotCommands];
}

#pragma mark - reply keyboard

/// Asks for the chat's keyboard and shows or hides the key in the composer.
/// Run on open and whenever the chat's keyboard changes.
- (void)refreshReplyKeyboard {
	__weak typeof(self) weakSelf = self;
	void (^apply)(NSDictionary *) = ^(NSDictionary *keyboard){
		TGChatViewController *me = weakSelf;
		if (!me)
			return;
		me.replyKeyboard = keyboard;
		if (TGChatTakesForcedReply(keyboard, me.replyToId, me.editingId, me.input.text,
				me.forcedReplyId))
			[me takeForcedReply:keyboard];
		if (![keyboard[@"rows"] count]) {
			[me hideBotKeyboard];
			me.input.rightView = nil;
			me.input.rightViewMode = UITextFieldViewModeNever;
			[me refreshBotCommands];
			return;
		}
		if (!me.botKeyboardToggle) {
			UIButton *toggle = [UIButton buttonWithType:UIButtonTypeCustom];
			toggle.frame = CGRectMake(0, 0, TGMetricRow - TGMetricPadMedium, me.input.bounds.size.height);
			[toggle setImage:[TGIcons botKeyboard] forState:UIControlStateNormal];
			[TGIcons tintButton:toggle colour:[[TGTheme shared] secondaryTextColour]];
			[toggle addTarget:me action:@selector(toggleBotKeyboard)
			 forControlEvents:UIControlEventTouchUpInside];
			me.botKeyboardToggle = toggle;
		}
		me.input.rightView = me.botKeyboardToggle;
		me.input.rightViewMode = UITextFieldViewModeAlways;
		NSString *placeholder = keyboard[@"placeholder"];
		if (placeholder.length)
			me.input.placeholder = placeholder;
		// Show the bot's reply keyboard when it is active and the text keyboard
		// is not up (not only when is_persistent is set, since bots rarely set it).
		// If it is already open, rebuild it so new buttons from updateChatReplyMarkup appear.
		if ([me botKeyboardShown]) {
			[me.botKeyboardPanel removeFromSuperview];
			me.botKeyboardPanel = nil;
			[me toggleBotKeyboard];
		} else if (![me.input isFirstResponder]) {
			[me toggleBotKeyboard];
		}
	};
#if TG_DEV
	NSDictionary *fixture = [TGDevShowcase replyKeyboardForChatId:self.chatId];
	if (fixture) {
		apply(fixture);
		return;
	}
#endif
	[[TGMessageStore shared] replyKeyboardForChat:self.chatId completion:apply];
}

/// Official opens the field on the bot's message, under its placeholder, as
/// if Reply had been tapped on it (ChatInterfaceState's forced reply).
- (void)takeForcedReply:(NSDictionary *)keyboard {
	int64_t messageId = [keyboard[@"messageId"] longLongValue];
	self.forcedReplyId = messageId;
	NSDictionary *m = nil;
	for (NSDictionary *one in self.rawMessages)
		if ([one[@"id"] longLongValue] == messageId)
			m = one;
	self.replyToId = messageId;
	self.replyQuoteText = nil;
	NSString *who = [[TGMessageStore shared] nameForUserId:[m[@"senderId"] longLongValue]]
			?: self.chatTitle ?: TGLocalized(@"Reply");
	[self showComposeBanner:who subtitle:m ? TGDescribeMessageContent(m) : @""];
	if ([keyboard[@"placeholder"] length])
		self.input.placeholder = keyboard[@"placeholder"];
	[self.input becomeFirstResponder];
}

- (void)replyMarkupChanged:(NSNotification *)note {
	if ([note.userInfo[@"chatId"] longLongValue] == self.chatId)
		[self refreshReplyKeyboard];
}

- (BOOL)botKeyboardShown {
	return self.botKeyboardPanel && !self.botKeyboardPanel.hidden;
}

static void TGStyleBotKeyboardKey(UIButton *key, TGTheme *theme) {
	key.backgroundColor = [theme isDark]
			? [theme inputFieldColour]
			: [theme cardBackgroundColour];
	key.layer.cornerRadius = TGMetricCornerControl;
	key.layer.borderWidth = [theme isDark] ? TGMetricBorderNone : TGMetricBorderWidth;
	key.layer.borderColor = [theme separatorColour].CGColor;
	key.titleLabel.font = TGFontBodyStrong();
	[key setTitleColor:[theme primaryTextColour] forState:UIControlStateNormal];
}

- (void)applyBotKeyboardTheme {
	TGTheme *theme = [TGTheme shared];
	if (self.botKeyboardToggle)
		[TGIcons tintButton:self.botKeyboardToggle colour:[theme secondaryTextColour]];
	if (!self.botKeyboardPanel)
		return;
	self.botKeyboardPanel.backgroundColor = [theme inputBarColour];
	for (UIView *sub in self.botKeyboardPanel.subviews) {
		if ([sub isKindOfClass:UIButton.class])
			TGStyleBotKeyboardKey((UIButton *)sub, theme);
	}
}

- (void)toggleBotKeyboard {
	if ([self botKeyboardShown]) {
		[self.input becomeFirstResponder];     // its arrival puts the panel away
		return;
	}
	NSArray *rows = self.replyKeyboard[@"rows"];
	if (!rows.count)
		return;
	[self hideStickerPanel];
	if ([self.input isFirstResponder])
		[self.input resignFirstResponder];

	CGRect b = self.view.bounds;
	CGFloat pitch = TGMetricBotKeyHeight;
	CGFloat height = TGBotKeyboardPanelHeight((NSInteger)rows.count,
			[self.replyKeyboard[@"resize"] boolValue], TGMetricBotKeyboardHeight,
			TGMetricBotButtonGap, &pitch);
	[self.botKeyboardPanel removeFromSuperview];
	UIScrollView *panel = [[UIScrollView alloc] initWithFrame:CGRectMake(0, b.size.height, b.size.width, height)];
	panel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
	TGTheme *theme = [TGTheme shared];
	panel.backgroundColor = [theme inputBarColour];
	CGFloat gap = TGMetricPadSmall;
	for (NSUInteger r = 0; r < rows.count; r++) {
		NSArray *row = rows[r];
		CGFloat w = (b.size.width - gap * (row.count + 1)) / row.count;
		for (NSUInteger c = 0; c < row.count; c++) {
			UIButton *key = [UIButton buttonWithType:UIButtonTypeCustom];
			key.frame = CGRectMake(gap + c * (w + gap), gap + r * pitch,
								   w, pitch - gap);
			TGStyleBotKeyboardKey(key, theme);
			key.tag = (NSInteger)(r * 64 + c);
			[key setTitle:row[c] forState:UIControlStateNormal];
			[key addTarget:self action:@selector(botKeyTapped:) forControlEvents:UIControlEventTouchUpInside];
			[panel addSubview:key];
		}
	}
	panel.contentSize = CGSizeMake(b.size.width, rows.count * pitch + gap);
	[self.view addSubview:panel];
	self.botKeyboardPanel = panel;
	[UIView animateWithDuration:TGAnimationDurationMedium animations:^{
		panel.frame = CGRectMake(0, b.size.height - height, b.size.width, height);
	}];
	[self shiftForKeyboardHeight:height];
}

- (void)hideBotKeyboard {
	if (![self botKeyboardShown])
		return;
	UIView *panel = self.botKeyboardPanel;
	CGRect b = self.view.bounds;
	[UIView animateWithDuration:TGAnimationDurationNormal animations:^{
		CGRect f = panel.frame;
		f.origin.y = b.size.height;
		panel.frame = f;
	} completion:^(BOOL finished) {
		panel.hidden = YES;
	}];
	if (![self.input isFirstResponder])
		[self shiftForKeyboardHeight:0];
}

/// A key sends its own label, which is the whole protocol of a reply
/// keyboard. Request buttons (poll, chat, users, managed bot) open their
/// native picker/composer. A one-time keyboard folds away after one key.
- (void)botKeyTapped:(UIButton *)key {
	NSArray *specs = [self.replyKeyboard[@"buttonSpecs"] isKindOfClass:NSArray.class]
			? self.replyKeyboard[@"buttonSpecs"] : nil;
	NSUInteger r = (NSUInteger)key.tag / 64, c = (NSUInteger)key.tag % 64;
	NSDictionary *spec = (r < specs.count && c < [specs[r] count]) ? specs[r][c] : nil;
	NSString *btype = spec[@"type"] ?: @"";
	int64_t replyMsgId = [self.replyKeyboard[@"messageId"] longLongValue];
	__weak typeof(self) weakSelf = self;

	if ([btype isEqualToString:@"keyboardButtonTypeRequestPoll"]) {
		TGPollComposeViewController *poll = [[TGPollComposeViewController alloc]
				initWithChatId:self.chatId isChannel:self.isChannel];
		poll.forceQuiz = [spec[@"forceQuiz"] boolValue];
		poll.forceRegular = [spec[@"forceRegular"] boolValue];
		[TGPresent presentModal:poll kind:TGModalForm from:self];
	} else if ([btype isEqualToString:@"keyboardButtonTypeRequestChat"]) {
		int32_t buttonId = [spec[@"buttonId"] intValue];
		BOOL wantChannel = [spec[@"chatIsChannel"] boolValue];
		BOOL restrictForum = [spec[@"restrictChatIsForum"] boolValue];
		BOOL wantForum = [spec[@"chatIsForum"] boolValue];
		BOOL restrictUser = [spec[@"restrictChatHasUsername"] boolValue];
		BOOL wantUser = [spec[@"chatHasUsername"] boolValue];
		BOOL wantCreated = [spec[@"chatIsCreated"] boolValue];
		BOOL wantBotMember = [spec[@"botIsMember"] boolValue];
		(void)spec[@"userAdministratorRights"];
		(void)spec[@"botAdministratorRights"];
		(void)spec[@"requestTitle"];
		(void)spec[@"requestUsername"];
		(void)spec[@"requestPhoto"];
		(void)wantChannel; (void)restrictForum; (void)wantForum;
		(void)restrictUser; (void)wantUser; (void)wantCreated; (void)wantBotMember;
		TGForwardPicker *picker = [[TGForwardPicker alloc] init];
		picker.onPicked = ^(int64_t pickedChatId) {
			[[TGSendStore shared] shareChatWithBotInChat:weakSelf.chatId
											   messageId:replyMsgId
												buttonId:buttonId
											sharedChatId:pickedChatId
											   onlyCheck:NO
											  completion:^(BOOL ok, NSString *err) {
				if (!ok && err.length)
					[TGAlertSheet showMessage:err title:nil inView:weakSelf.view];
			}];
		};
		[TGPresent presentModal:picker kind:TGModalForm from:self];
	} else if ([btype isEqualToString:@"keyboardButtonTypeRequestUsers"]) {
		int32_t buttonId = [spec[@"buttonId"] intValue];
		NSInteger maxQty = [spec[@"maxQuantity"] integerValue] ?: 1;
		BOOL restrictBot = [spec[@"restrictUserIsBot"] boolValue];
		BOOL wantBot = [spec[@"userIsBot"] boolValue];
		BOOL restrictPrem = [spec[@"restrictUserIsPremium"] boolValue];
		BOOL wantPrem = [spec[@"userIsPremium"] boolValue];
		(void)spec[@"requestName"];
		(void)spec[@"requestUsername"];
		(void)spec[@"requestPhoto"];
		(void)restrictBot; (void)wantBot; (void)restrictPrem; (void)wantPrem;
		TGUserPickerViewController *picker = [[TGUserPickerViewController alloc]
				initWithSelectedUserIds:[NSSet set] title:spec[@"text"] ?: TGLocalized(@"Select Users")];
		picker.onDone = ^(NSSet *selectedIds) {
			NSArray *ids = [selectedIds allObjects];
			if ((NSInteger)ids.count > maxQty && maxQty > 0)
				ids = [ids subarrayWithRange:NSMakeRange(0, (NSUInteger)maxQty)];
			if (!ids.count)
				return;
			[[TGSendStore shared] shareUsersWithBotInChat:weakSelf.chatId
												messageId:replyMsgId
												 buttonId:buttonId
											sharedUserIds:ids
												onlyCheck:NO
											   completion:^(BOOL ok, NSString *err) {
				if (!ok && err.length)
					[TGAlertSheet showMessage:err title:nil inView:weakSelf.view];
			}];
		};
		[TGPresent presentModal:picker kind:TGModalForm from:self];
	} else if ([btype isEqualToString:@"keyboardButtonTypeRequestManagedBot"]) {
		NSString *name = spec[@"suggestedName"] ?: @"";
		NSString *uname = spec[@"suggestedUsername"] ?: @"";
		NSString *msg = uname.length ? [NSString stringWithFormat:@"%@ (@%@)", name, uname] : name;
		[TGAlertSheet showAlertActions:@[TGLocalized(@"Send"), TGLocalized(@"Cancel")]
								 title:TGLocalized(@"Create Managed Bot")
							   message:msg.length ? msg : (key.currentTitle ?: @"")
								inView:self.view
							  onAction:^(NSInteger idx) {
			if (idx == 0 && key.currentTitle.length)
				[[TGSendStore shared] sendText:key.currentTitle toChat:weakSelf.chatId thread:weakSelf.threadId];
		}];
	} else if ([btype isEqualToString:@"keyboardButtonTypeRequestPhoneNumber"]) {
		// Official asks first (Conversation.ShareBotContactConfirmation).
		[TGAlertSheet showConfirm:TGLocalized(@"The bot will know your phone number. This can be useful for integration with other services.")
							title:TGLocalized(@"Share Your Phone Number?")
						   action:TGLocalized(@"OK")
					  destructive:NO inView:self.view onConfirm:^{
			[[TGSendStore shared] sendOwnContactToChat:weakSelf.chatId];
		}];
	} else if ([btype isEqualToString:@"keyboardButtonTypeRequestLocation"]) {
		[TGAlertSheet showConfirm:TGLocalized(@"This will send your current location to the bot.")
							title:TGLocalized(@"Share Your Location?")
						   action:TGLocalized(@"OK")
					  destructive:NO inView:self.view onConfirm:^{
			[TGOneShotLocation locate:^(CLLocation *location, NSString *error) {
				TGChatViewController *me = weakSelf;
				if (!me)
					return;
				if (!location) {
					[TGAlertSheet showMessage:error title:nil inView:me.view];
					return;
				}
				[[TGSendStore shared] sendLocation:location.coordinate.latitude
										 longitude:location.coordinate.longitude toChat:me.chatId];
			}];
		}];
	} else if ([btype isEqualToString:@"keyboardButtonTypeWebApp"]) {
		// Telegram allows these keys in the bot's own chat only.
		[TGWebAppLauncher openSimpleURL:spec[@"url"] ofBot:self.chatId name:self.chatTitle
								 button:key.currentTitle from:self];
		return;
	} else {
		NSString *text = key.currentTitle;
		if (!text.length)
			return;
		[[TGSendStore shared] sendText:text toChat:self.chatId thread:self.threadId];
	}
	if ([self.replyKeyboard[@"oneTime"] boolValue]){
		// A one-time keyboard is spent; TDLib wants the markup dropped so a
		// reload of the chat does not bring the dead keys back.
		[[TGMessageStore shared] dismissReplyMarkupInChat:self.chatId];
		[self hideBotKeyboard];
	}
}

#pragma mark - inline bot mode

static NSData *TGDecodeMiniThumb(id value) {
	if ([value isKindOfClass:NSData.class])
		return value;
	if (![value isKindOfClass:NSString.class] || ![value length])
		return nil;
	return [[NSData alloc] initWithBase64Encoding:value];
}

static void TGInlineResultThumbnailInfo(NSDictionary *item, NSInteger *outFileId, NSData **outMiniThumb) {
	NSInteger fileId = 0;
	NSData *mini = nil;
	NSDictionary *thumb = [item[@"thumbnail"] isKindOfClass:NSDictionary.class] ? item[@"thumbnail"] : nil;
	if (!thumb) {
		for (NSString *k in @[@"animation", @"video", @"document", @"sticker"]) {
			NSDictionary *media = [item[k] isKindOfClass:NSDictionary.class] ? item[k] : nil;
			if (!media)
				continue;
			if ([media[@"thumbnail"] isKindOfClass:NSDictionary.class])
				thumb = media[@"thumbnail"];
			if (media[@"minithumbnail"][@"data"])
				mini = TGDecodeMiniThumb(media[@"minithumbnail"][@"data"]);
			break;
		}
	}
	NSDictionary *audio = [item[@"audio"] isKindOfClass:NSDictionary.class] ? item[@"audio"] : nil;
	if (!thumb && [audio[@"album_cover_thumbnail"] isKindOfClass:NSDictionary.class])
		thumb = audio[@"album_cover_thumbnail"];
	if (thumb && [thumb[@"file"][@"id"] isKindOfClass:NSNumber.class]) {
		fileId = [thumb[@"file"][@"id"] integerValue];
	}
	NSDictionary *game = [item[@"game"] isKindOfClass:NSDictionary.class] ? item[@"game"] : nil;
	NSDictionary *photo = item[@"photo"] ?: game[@"photo"];
	if (!fileId && [photo isKindOfClass:NSDictionary.class]) {
		if (!mini && photo[@"minithumbnail"][@"data"])
			mini = TGDecodeMiniThumb(photo[@"minithumbnail"][@"data"]);
		NSArray *sizes = [photo[@"sizes"] isKindOfClass:NSArray.class] ? photo[@"sizes"] : nil;
		if (sizes.count) {
			NSDictionary *pick = sizes.count > 1 ? sizes[1] : sizes[0];
			if ([pick[@"photo"][@"id"] isKindOfClass:NSNumber.class])
				fileId = [pick[@"photo"][@"id"] integerValue];
		}
	}
	if (outFileId) *outFileId = fileId;
	if (outMiniThumb) *outMiniThumb = mini;
}

static BOOL TGInlineResultIsMediaTile(NSDictionary *item) {
	NSString *type = [item[@"@type"] isKindOfClass:NSString.class] ? item[@"@type"] : @"";
	BOOL isMedia = [type isEqualToString:@"inlineQueryResultAnimation"]
			|| [type isEqualToString:@"inlineQueryResultPhoto"]
			|| [type isEqualToString:@"inlineQueryResultSticker"]
			|| [type isEqualToString:@"inlineQueryResultVideo"];
	NSString *title = [item[@"title"] isKindOfClass:NSString.class] ? item[@"title"] : @"";
	return isMedia && !title.length;
}

- (void)loadInlineThumbnailInto:(UIImageView *)imageView fileId:(NSInteger)fileId miniThumb:(NSData *)mini {
	if (mini.length) {
		UIImage *miniImg = [UIImage imageWithData:mini];
		if (miniImg)
			imageView.image = miniImg;
	}
	if (fileId <= 0)
		return;
	__weak UIImageView *weakIV = imageView;
	[[TGMediaStore shared] downloadFile:fileId completion:^(NSString *path){
		UIImageView *iv = weakIV;
		if (!iv || !path.length)
			return;
		UIImage *img = [UIImage imageWithContentsOfFile:path];
		if (img)
			iv.image = img;
	}];
}

- (UIScrollView *)prepareInlineBotPanelWithHeight:(CGFloat)panelH {
	TGTheme *theme = [TGTheme shared];
	CGFloat width = self.view.bounds.size.width;
	CGFloat bottom = CGRectGetMinY(self.inputBar.frame);
	CGFloat maxH = MAX(TGMetricPersonRow, bottom - TGMetricNavigationBarHeight - TGMetricPadWide);
	CGFloat height = MIN(panelH, maxH);

	if (!self.inlineBotPanel) {
		UIScrollView *panel = [[UIScrollView alloc] initWithFrame:CGRectMake(0, bottom - height, width, height)];
		panel.backgroundColor = [theme inputBarColour];
		panel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
		[self.view addSubview:panel];
		self.inlineBotPanel = panel;
	} else {
		self.inlineBotPanel.frame = CGRectMake(0, bottom - height, width, height);
		for (UIView *sub in [self.inlineBotPanel.subviews copy]) {
			[sub removeFromSuperview];
		}
	}

	UIView *topBorder = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, TGMetricHairline)];
	topBorder.backgroundColor = [theme separatorColour];
	[self.inlineBotPanel addSubview:topBorder];
	return self.inlineBotPanel;
}

- (void)checkInlineBotQuery {
	NSString *text = self.input.text ?: @"";
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(performInlineBotQuery) object:nil];

	// 1. Single emoji in composer -> sticker suggestions strip.
	NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	BOOL singleEmoji = NO;
	if (trimmed.length >= 1 && trimmed.length <= 4 &&
			[trimmed rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].location == NSNotFound) {
		UTF32Char cp = [trimmed characterAtIndex:0];
		if (CFStringIsSurrogateHighCharacter((UniChar)cp) && trimmed.length >= 2)
			cp = CFStringGetLongCharacterForSurrogatePair((UniChar)cp, [trimmed characterAtIndex:1]);
		singleEmoji = TGIsEmojiScalar(cp);
	}
	if (singleEmoji) {
		__weak typeof(self) weakSelf = self;
		[[TGStickerStore shared] stickersForEmoji:trimmed completion:^(NSArray *stickers){
			TGChatViewController *me = weakSelf;
			if (!me || ![[me.input.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] isEqualToString:trimmed])
				return;
			if (stickers.count)
				[me showStickerSuggestions:stickers];
			else
				[me hideInlineBotResults];
		}];
		return;
	}

	// 2. Trailing #hashtag autocomplete anywhere in the draft.
	NSRange lastSpace = [text rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]
											  options:NSBackwardsSearch];
	NSUInteger tokenStart = (lastSpace.location == NSNotFound) ? 0 : NSMaxRange(lastSpace);
	NSString *token = tokenStart < text.length ? [text substringFromIndex:tokenStart] : @"";
	NSRange tokenRange = NSMakeRange(tokenStart, text.length - tokenStart);

	if ([token hasPrefix:@"#"] && token.length >= 1) {
		NSString *prefix = [[token substringFromIndex:1] lowercaseString];
		NSMutableOrderedSet *foundTags = [NSMutableOrderedSet orderedSet];
		for (NSDictionary *m in self.messages) {
			NSString *body = [m[@"text"] isKindOfClass:NSString.class] ? m[@"text"] : @"";
			if ([body rangeOfString:@"#"].location == NSNotFound) continue;
			NSArray *words = [body componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
			for (NSString *w in words) {
				if (![w hasPrefix:@"#"] || w.length < 2) continue;
				NSString *clean = [w stringByTrimmingCharactersInSet:[NSCharacterSet punctuationCharacterSet]];
				NSString *bodyTag = [clean hasPrefix:@"#"] ? [clean substringFromIndex:1] : clean;
				if (!bodyTag.length) continue;
				if (!prefix.length || [[bodyTag lowercaseString] hasPrefix:prefix])
					[foundTags addObject:[@"#" stringByAppendingString:bodyTag]];
				if (foundTags.count >= 8) break;
			}
			if (foundTags.count >= 8) break;
		}
		if (foundTags.count) {
			NSMutableArray *items = [NSMutableArray arrayWithCapacity:foundTags.count];
			for (NSString *t in foundTags)
				[items addObject:@{@"name" : t, @"username" : t}];
			objc_setAssociatedObject(self, &kTGAutocompleteKindKey, @"hashtag", OBJC_ASSOCIATION_COPY_NONATOMIC);
			objc_setAssociatedObject(self, &kTGAutocompleteTokenRangeKey, [NSValue valueWithRange:tokenRange], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
			[self showInlineBotSuggestions:items];
			return;
		}
	}

	// 3. Trailing @mention autocomplete in groups (anywhere in text, or mid-sentence).
	if (self.isGroup && [token hasPrefix:@"@"] && tokenStart > 0) {
		NSString *prefix = [token substringFromIndex:1];
		__weak typeof(self) weakSelf = self;
		[[TGGroupStore shared] searchMembersInChat:self.chatId query:prefix completion:^(NSArray *members){
			TGChatViewController *me = weakSelf;
			if (!me || ![me.input.text isEqualToString:text]) return;
			NSMutableArray *items = [NSMutableArray array];
			for (NSDictionary *m in members) {
				NSString *uname = [m[@"username"] isKindOfClass:NSString.class] ? m[@"username"] : @"";
				NSString *name = [m[@"name"] isKindOfClass:NSString.class] ? m[@"name"] : uname;
				if (!name.length && !uname.length) continue;
				[items addObject:@{
					@"name" : name,
					@"username" : uname.length ? uname : name,
					@"photoFileId" : m[@"photoFileId"] ?: @0,
				}];
				if (items.count >= 8) break;
			}
			if (items.count) {
				objc_setAssociatedObject(me, &kTGAutocompleteKindKey, @"mention", OBJC_ASSOCIATION_COPY_NONATOMIC);
				objc_setAssociatedObject(me, &kTGAutocompleteTokenRangeKey, [NSValue valueWithRange:tokenRange], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
				[me showInlineBotSuggestions:items];
			} else {
				[me hideInlineBotResults];
			}
		}];
		return;
	}

	if (![text hasPrefix:@"@"]) {
		[self hideInlineBotResults];
		return;
	}
	objc_setAssociatedObject(self, &kTGAutocompleteKindKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
	objc_setAssociatedObject(self, &kTGAutocompleteTokenRangeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

	static NSRegularExpression *prefixRegex = nil;
	static NSRegularExpression *queryRegex = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		prefixRegex = [NSRegularExpression regularExpressionWithPattern:@"^@([A-Za-z0-9_]{0,32})$"
		                                                        options:0
		                                                          error:nil];
		queryRegex = [NSRegularExpression regularExpressionWithPattern:@"^@([A-Za-z0-9_]{3,32})\\s+(.*)$"
		                                                       options:NSRegularExpressionDotMatchesLineSeparators
		                                                         error:nil];
	});

	NSTextCheckingResult *prefixMatch = [prefixRegex firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
	if (prefixMatch && prefixMatch.numberOfRanges >= 2) {
		NSString *prefix = [[text substringWithRange:[prefixMatch rangeAtIndex:1]] lowercaseString];
		__weak typeof(self) weakSelf = self;
		[[TGMessageStore shared] recentInlineBots:^(NSArray *bots){
			TGChatViewController *me = weakSelf;
			if (!me || ![me.input.text isEqualToString:text])
				return;
			NSMutableArray *filtered = [NSMutableArray array];
			for (NSDictionary *bot in bots) {
				NSString *uname = [bot[@"username"] lowercaseString] ?: @"";
				if (!prefix.length || [uname hasPrefix:prefix])
					[filtered addObject:bot];
			}
			if (filtered.count)
				[me showInlineBotSuggestions:filtered];
			else
				[me hideInlineBotResults];
		}];
		return;
	}

	NSTextCheckingResult *match = [queryRegex firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
	if (!match || match.numberOfRanges < 3) {
		[self hideInlineBotResults];
		return;
	}

	[self performSelector:@selector(performInlineBotQuery) withObject:nil afterDelay:0.35];
}

- (void)performInlineBotQuery {
	NSString *text = self.input.text ?: @"";
	static NSRegularExpression *regex = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		regex = [NSRegularExpression regularExpressionWithPattern:@"^@([A-Za-z0-9_]{3,32})\\s+(.*)$"
		                                                  options:NSRegularExpressionDotMatchesLineSeparators
		                                                    error:nil];
	});

	NSTextCheckingResult *match = [regex firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
	if (!match || match.numberOfRanges < 3) {
		[self hideInlineBotResults];
		return;
	}

	NSString *botName = [text substringWithRange:[match rangeAtIndex:1]];
	NSString *query = [text substringWithRange:[match rangeAtIndex:2]];

	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] queryInlineBot:botName query:query inChat:self.chatId offset:@""
	                         fullCompletion:^(NSArray *results, int64_t queryId, NSDictionary *button, NSString *nextOffset, int64_t botUserId){
		TGChatViewController *me = weakSelf;
		if (!me)
			return;
		NSString *current = me.input.text ?: @"";
		NSString *expectedPrefix = [NSString stringWithFormat:@"@%@", botName.lowercaseString];
		if (![current.lowercaseString hasPrefix:expectedPrefix]) {
			[me hideInlineBotResults];
			return;
		}
		me.inlineBotName = botName;
		[me showInlineBotResults:results queryId:queryId button:button botUserId:botUserId];
	}];
}

- (void)hideInlineBotResults {
	if (self.inlineBotPanel) {
		[self.inlineBotPanel removeFromSuperview];
		self.inlineBotPanel = nil;
		self.inlineBotResults = nil;
		self.inlineBotSuggestions = nil;
		self.inlineBotButton = nil;
		self.inlineBotQueryId = 0;
		self.inlineBotUserId = 0;
	}
}

- (void)showInlineBotSuggestions:(NSArray *)bots {
	if (!bots.count) {
		[self hideInlineBotResults];
		return;
	}
	self.inlineBotSuggestions = bots;
	self.inlineBotResults = nil;
	self.inlineBotButton = nil;
	self.inlineBotQueryId = 0;

	TGTheme *theme = [TGTheme shared];
	CGFloat width = self.view.bounds.size.width;
	CGFloat rowH = TGMetricPersonRow;
	CGFloat maxH = TGMetricSettingsProfileRow + TGMetricRow;
	CGFloat contentH = bots.count * rowH;
	UIScrollView *panel = [self prepareInlineBotPanelWithHeight:MIN(contentH, maxH)];
	panel.contentSize = CGSizeMake(width, contentH);

	for (NSUInteger i = 0; i < bots.count; i++) {
		NSDictionary *bot = bots[i];
		UIButton *row = [UIButton buttonWithType:UIButtonTypeCustom];
		row.frame = CGRectMake(0, i * rowH, width, rowH);
		row.tag = (NSInteger)i;
		[row addTarget:self action:@selector(inlineBotSuggestionTapped:) forControlEvents:UIControlEventTouchUpInside];

		CGFloat avatarSide = TGMetricListAvatar;
		UIImageView *avatar = [[UIImageView alloc] initWithFrame:CGRectMake(
				TGMetricPadLarge, TGCenteredOrigin(rowH, avatarSide), avatarSide, avatarSide)];
		avatar.backgroundColor = [theme separatorColour];
		avatar.layer.cornerRadius = TGCornerCapsule(avatarSide);
		avatar.clipsToBounds = YES;
		avatar.contentMode = UIViewContentModeScaleAspectFill;
		[row addSubview:avatar];
		NSInteger photoId = [bot[@"photoFileId"] integerValue];
		if (photoId > 0)
			[self loadInlineThumbnailInto:avatar fileId:photoId miniThumb:nil];

		CGFloat textX = TGMetricPadLarge + avatarSide + TGMetricPadMedium;
		CGFloat textW = width - textX - TGMetricPadLarge;

		UILabel *nameLabel = [[UILabel alloc] initWithFrame:CGRectMake(textX, TGMetricPadSmall, textW, TGHalf(rowH))];
		nameLabel.backgroundColor = [UIColor clearColor];
		nameLabel.font = TGFontBodyStrong();
		nameLabel.textColor = [theme primaryTextColour];
		nameLabel.text = bot[@"name"] ?: bot[@"username"];
		[row addSubview:nameLabel];

		UILabel *userLabel = [[UILabel alloc] initWithFrame:CGRectMake(textX, TGHalf(rowH) - TGMetricPadTiny, textW, TGHalf(rowH) - TGMetricPadSmall)];
		userLabel.backgroundColor = [UIColor clearColor];
		userLabel.font = TGFontCaption();
		userLabel.textColor = [theme secondaryTextColour];
		NSString *uname = bot[@"username"] ?: @"";
		NSString *ph = [bot[@"inlinePlaceholder"] isKindOfClass:NSString.class] ? bot[@"inlinePlaceholder"] : @"";
		userLabel.text = ph.length
				? [NSString stringWithFormat:@"@%@ %@", uname, ph]
				: [@"@" stringByAppendingString:uname];
		[row addSubview:userLabel];

		UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(textX, rowH - TGMetricHairline, textW, TGMetricHairline)];
		sep.backgroundColor = [theme separatorColour];
		[row addSubview:sep];

		[panel addSubview:row];
	}
}

- (void)showStickerSuggestions:(NSArray *)stickers {
	if (!stickers.count) {
		[self hideInlineBotResults];
		return;
	}
	self.inlineBotSuggestions = stickers;
	self.inlineBotResults = nil;
	self.inlineBotButton = nil;
	self.inlineBotQueryId = 0;
	objc_setAssociatedObject(self, &kTGAutocompleteKindKey, @"sticker", OBJC_ASSOCIATION_COPY_NONATOMIC);

	CGFloat side = TGMetricSettingsProfileRow - TGDoubled(TGMetricPadSmall);
	UIScrollView *panel = [self prepareInlineBotPanelWithHeight:TGMetricSettingsProfileRow];
	CGFloat x = TGMetricPad;
	NSUInteger count = MIN(stickers.count, (NSUInteger)12);
	for (NSUInteger i = 0; i < count; i++) {
		NSDictionary *s = stickers[i];
		UIButton *tile = [UIButton buttonWithType:UIButtonTypeCustom];
		tile.frame = CGRectMake(x, TGMetricPadSmall, side, side);
		tile.tag = (NSInteger)i;
		[tile addTarget:self action:@selector(stickerSuggestionTapped:) forControlEvents:UIControlEventTouchUpInside];
		UIImageView *iv = [[UIImageView alloc] initWithFrame:tile.bounds];
		iv.contentMode = UIViewContentModeScaleAspectFit;
		iv.userInteractionEnabled = NO;
		[tile addSubview:iv];
		NSInteger fid = [s[@"thumbFileId"] integerValue] ?: [s[@"fileId"] integerValue];
		if (fid > 0)
			[self loadInlineThumbnailInto:iv fileId:fid miniThumb:nil];
		[panel addSubview:tile];
		x += side + TGMetricPad;
	}
	panel.contentSize = CGSizeMake(x, TGMetricSettingsProfileRow);
}

- (void)stickerSuggestionTapped:(UIButton *)btn {
	NSInteger index = btn.tag;
	if (index < 0 || index >= (NSInteger)self.inlineBotSuggestions.count)
		return;
	NSDictionary *sticker = self.inlineBotSuggestions[(NSUInteger)index];
	int32_t fileId = [sticker[@"fileId"] intValue];
	self.input.text = @"";
	[self hideInlineBotResults];
	[self inputChanged];
	if (fileId > 0)
		[[TGSendStore shared] sendStickerWithFileId:fileId toChat:self.chatId thread:self.threadId];
}

- (void)inlineBotSuggestionTapped:(UIButton *)btn {
	NSInteger index = btn.tag;
	if (index < 0 || index >= (NSInteger)self.inlineBotSuggestions.count)
		return;
	NSDictionary *bot = self.inlineBotSuggestions[(NSUInteger)index];
	NSString *username = bot[@"username"];
	if (!username.length)
		return;
	NSString *kind = objc_getAssociatedObject(self, &kTGAutocompleteKindKey);
	NSValue *rangeVal = objc_getAssociatedObject(self, &kTGAutocompleteTokenRangeKey);
	if (([kind isEqualToString:@"hashtag"] || [kind isEqualToString:@"mention"]) && rangeVal) {
		NSRange r = [rangeVal rangeValue];
		NSString *current = self.input.text ?: @"";
		if (NSMaxRange(r) <= current.length) {
			NSString *replacement = [kind isEqualToString:@"hashtag"]
					? [username stringByAppendingString:@" "]
					: [NSString stringWithFormat:@"@%@ ", username];
			self.input.text = [current stringByReplacingCharactersInRange:r withString:replacement];
			[self hideInlineBotResults];
			[self inputChanged];
			[self.input becomeFirstResponder];
			return;
		}
	}
	self.input.text = [NSString stringWithFormat:@"@%@ ", username];
	[self inputChanged];
	[self.input becomeFirstResponder];
}

- (void)showInlineBotResults:(NSArray *)results
                     queryId:(int64_t)queryId
                      button:(NSDictionary *)button
                   botUserId:(int64_t)botUserId {
	NSString *buttonText = [button[@"text"] isKindOfClass:NSString.class] ? button[@"text"] : @"";
	if (!results.count && !buttonText.length) {
		[self hideInlineBotResults];
		return;
	}

	self.inlineBotSuggestions = nil;
	self.inlineBotResults = results;
	self.inlineBotQueryId = queryId;
	self.inlineBotButton = button;
	self.inlineBotUserId = botUserId;

	TGTheme *theme = [TGTheme shared];
	CGFloat width = self.view.bounds.size.width;
	CGFloat yOffset = 0.0f;

	BOOL useGrid = results.count > 0;
	for (NSDictionary *item in results) {
		if (!TGInlineResultIsMediaTile(item)) {
			useGrid = NO;
			break;
		}
	}

	CGFloat headerH = buttonText.length ? TGMetricRow : 0.0f;
	CGFloat bodyH = 0.0f;
	NSInteger cols = TGMetricThemeGridColumns;
	CGFloat gap = TGMetricGridGap;
	CGFloat tileSide = floorf((width - (cols + 1) * gap) / cols);

	if (results.count) {
		if (useGrid) {
			NSInteger rows = ((NSInteger)results.count + cols - 1) / cols;
			bodyH = gap + rows * (tileSide + gap);
		} else {
			bodyH = results.count * TGMetricPersonRow;
		}
	}

	CGFloat contentH = headerH + bodyH;
	CGFloat maxPanelH = TGMetricSettingsProfileRow + TGMetricRow;
	UIScrollView *panel = [self prepareInlineBotPanelWithHeight:MIN(contentH, maxPanelH)];
	panel.contentSize = CGSizeMake(width, contentH);

	if (buttonText.length) {
		UIButton *pmBtn = [UIButton buttonWithType:UIButtonTypeCustom];
		pmBtn.frame = CGRectMake(0, 0, width, TGMetricRow);
		[pmBtn setTitle:buttonText forState:UIControlStateNormal];
		[pmBtn setTitleColor:[theme accentColour] forState:UIControlStateNormal];
		pmBtn.titleLabel.font = TGFontBodyStrong();
		[pmBtn addTarget:self action:@selector(inlineBotButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
		UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(0, TGMetricRow - TGMetricHairline, width, TGMetricHairline)];
		sep.backgroundColor = [theme separatorColour];
		[pmBtn addSubview:sep];
		[panel addSubview:pmBtn];
		yOffset += TGMetricRow;
	}

	if (useGrid) {
		for (NSUInteger i = 0; i < results.count; i++) {
			NSDictionary *item = results[i];
			NSInteger col = (NSInteger)(i % cols);
			NSInteger rowIdx = (NSInteger)(i / cols);
			CGFloat x = gap + col * (tileSide + gap);
			CGFloat y = yOffset + gap + rowIdx * (tileSide + gap);

			UIButton *tile = [UIButton buttonWithType:UIButtonTypeCustom];
			tile.frame = CGRectMake(x, y, tileSide, tileSide);
			tile.tag = (NSInteger)i;
			tile.backgroundColor = [theme separatorColour];
			tile.layer.cornerRadius = TGMetricCornerSmall;
			tile.clipsToBounds = YES;
			[tile addTarget:self action:@selector(inlineBotResultTapped:) forControlEvents:UIControlEventTouchUpInside];

			UIImageView *iv = [[UIImageView alloc] initWithFrame:tile.bounds];
			iv.contentMode = UIViewContentModeScaleAspectFill;
			iv.clipsToBounds = YES;
			[tile addSubview:iv];

			NSInteger fileId = 0;
			NSData *mini = nil;
			TGInlineResultThumbnailInfo(item, &fileId, &mini);
			[self loadInlineThumbnailInto:iv fileId:fileId miniThumb:mini];

			[panel addSubview:tile];
		}
		return;
	}

	CGFloat rowH = TGMetricPersonRow;
	for (NSUInteger i = 0; i < results.count; i++) {
		NSDictionary *item = results[i];
		UIButton *row = [UIButton buttonWithType:UIButtonTypeCustom];
		row.frame = CGRectMake(0, yOffset + i * rowH, width, rowH);
		row.tag = (NSInteger)i;
		[row addTarget:self action:@selector(inlineBotResultTapped:) forControlEvents:UIControlEventTouchUpInside];

		NSInteger fileId = 0;
		NSData *mini = nil;
		TGInlineResultThumbnailInfo(item, &fileId, &mini);
		BOOL hasThumb = (fileId > 0 || mini.length > 0);

		CGFloat textX = TGMetricPadLarge;
		if (hasThumb) {
			CGFloat thumbSide = TGMetricListAvatar;
			UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(
					TGMetricPadLarge, TGCenteredOrigin(rowH, thumbSide), thumbSide, thumbSide)];
			iv.backgroundColor = [theme separatorColour];
			iv.layer.cornerRadius = TGMetricCornerSmall;
			iv.clipsToBounds = YES;
			iv.contentMode = UIViewContentModeScaleAspectFill;
			[row addSubview:iv];
			[self loadInlineThumbnailInto:iv fileId:fileId miniThumb:mini];
			textX = TGMetricPadLarge + thumbSide + TGMetricPadMedium;
		}

		NSDictionary *texts = TGInlineResultTexts(item);
		NSString *title = texts[@"title"], *desc = texts[@"subtitle"];
		if (!title.length && !desc.length) {
			title = [item[@"@type"] stringByReplacingOccurrencesOfString:@"inlineQueryResult" withString:@""];
		}

		CGFloat textW = width - textX - TGMetricPadLarge;
		if (desc.length && title.length) {
			UILabel *titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(textX, TGMetricPadSmall, textW, TGHalf(rowH))];
			titleLabel.backgroundColor = [UIColor clearColor];
			titleLabel.font = TGFontBodyStrong();
			titleLabel.textColor = [theme primaryTextColour];
			titleLabel.text = title;
			[row addSubview:titleLabel];

			UILabel *descLabel = [[UILabel alloc] initWithFrame:CGRectMake(textX, TGHalf(rowH) - TGMetricPadTiny, textW, TGHalf(rowH) - TGMetricPadSmall)];
			descLabel.backgroundColor = [UIColor clearColor];
			descLabel.font = TGFontCaption();
			descLabel.textColor = [theme secondaryTextColour];
			descLabel.text = desc;
			[row addSubview:descLabel];
		} else {
			UILabel *titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(textX, 0, textW, rowH)];
			titleLabel.backgroundColor = [UIColor clearColor];
			titleLabel.font = TGFontBody();
			titleLabel.textColor = [theme primaryTextColour];
			titleLabel.text = title.length ? title : desc;
			[row addSubview:titleLabel];
		}

		UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(textX, rowH - TGMetricHairline, textW, TGMetricHairline)];
		sep.backgroundColor = [theme separatorColour];
		[row addSubview:sep];

		[panel addSubview:row];
	}
}

- (void)inlineBotButtonTapped:(UIButton *)btn {
	NSDictionary *button = self.inlineBotButton;
	NSDictionary *type = [button[@"type"] isKindOfClass:NSDictionary.class] ? button[@"type"] : nil;
	NSString *kind = type[@"@type"];
	if ([kind isEqualToString:@"inlineQueryResultsButtonTypeWebApp"]) {
		[TGWebAppLauncher openSimpleURL:type[@"url"] ofBot:self.inlineBotUserId
								   name:self.inlineBotName ?: button[@"text"] button:nil from:self];
		return;
	}
	if ([kind isEqualToString:@"inlineQueryResultsButtonTypeStartBot"] && self.inlineBotUserId) {
		NSString *param = [type[@"parameter"] isKindOfClass:NSString.class] ? type[@"parameter"] : @"";
		__weak typeof(self) weakSelf = self;
		[[TGMessageStore shared] openBot:self.inlineBotUserId startParameter:param
		                      completion:^(int64_t chatId){
			TGChatViewController *me = weakSelf;
			if (!me || !chatId)
				return;
			TGChatViewController *vc = [[TGChatViewController alloc] init];
			vc.chatId = chatId;
			vc.chatTitle = me.inlineBotName ?: @"Bot";
			vc.hidesBottomBarWhenPushed = YES;
			[me.navigationController pushViewController:vc animated:YES];
		}];
	}
}

- (void)inlineBotResultTapped:(UIButton *)btn {
	NSInteger index = btn.tag;
	if (index < 0 || index >= (NSInteger)self.inlineBotResults.count)
		return;
	NSDictionary *item = self.inlineBotResults[(NSUInteger)index];
	NSString *resultId = item[@"id"];
	if (resultId.length && self.inlineBotQueryId) {
		[[TGSendStore shared] sendInlineQueryResult:resultId
		                                    queryId:self.inlineBotQueryId
		                                     toChat:self.chatId
		                                     thread:self.threadId];
	}
	self.input.text = @"";
	[self clearComposeState];
	[self inputChanged];
	[self hideInlineBotResults];
}

#pragma mark - an answer being written

- (void)pendingAnswerArrived:(NSNotification *)note {
	NSDictionary *info = note.userInfo;
	int64_t topicId = [info[@"forum_topic_id"] longLongValue];
	int64_t draftId = [info[@"draft_id"] longLongValue];
	if ([info[@"chat_id"] longLongValue] != self.chatId || draftId == self.stoppedAnswerId ||
			(topicId && self.threadId && topicId != self.threadId))
		return;
	BOOL first = !self.pendingAnswer;
	self.pendingAnswer = info;
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(dropPendingAnswer) object:nil];
	[self performSelector:@selector(dropPendingAnswer) withObject:nil
			   afterDelay:TGOptionInteger("pending_text_message_period", 30)];
	// Pieces come several times a second, and each redraw lays the table out.
	if (first)
		[self showPendingAnswer];
	else {
		[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(showPendingAnswer) object:nil];
		static NSTimeInterval drawn = 0;
		NSTimeInterval now = CACurrentMediaTime();
		if (now - drawn >= TGAnimationDurationSlow){
			drawn = now;
			[self showPendingAnswer];
		} else {
			[self performSelector:@selector(showPendingAnswer) withObject:nil afterDelay:TGAnimationDurationSlow];
		}
	}
}

- (void)showPendingAnswer {
	BOOL follow = [self isNearBottom];
	NSNumber *shown = self.messages.lastObject[@"pendingAnswer"] ? self.messages.lastObject[@"id"] : nil;
	if (shown)
		[self.layoutCache removeLayoutForMessageId:shown.longLongValue];
	self.messages = [self groupedMessagesFromMessages:self.rawMessages];
	[self.table reloadData];
	if (follow)
		[self scrollToBottomAnimated:NO];
	[self refreshStopAnswerButton];
}

/// Official covers Send and the microphone with Stop while the answer runs.
- (void)refreshStopAnswerButton {
	BOOL canStop = [self.pendingAnswer[@"can_stop"] boolValue] &&
			[self.pendingAnswer[@"draft_id"] longLongValue] != self.stoppedAnswerId;
	if (canStop && !self.stopAnswerButton){
		UIButton *stop = [UIButton buttonWithType:UIButtonTypeCustom];
		CGFloat side = self.sendButton.bounds.size.height;
		[stop setBackgroundImage:[TGTheme buttonImageForStyle:TGButtonStyleAction highlighted:NO height:side]
						forState:UIControlStateNormal];
		[stop setBackgroundImage:[TGTheme buttonImageForStyle:TGButtonStyleAction highlighted:YES height:side]
						forState:UIControlStateHighlighted];
		[stop setImage:[TGIcons glyphNamed:@"stop" colour:[[TGTheme shared] onAccentColour] side:TGMetricMenuGlyph]
			  forState:UIControlStateNormal];
		stop.accessibilityLabel = TGLocalized(@"Stop");
		[stop addTarget:self action:@selector(stopAnswerTapped) forControlEvents:UIControlEventTouchUpInside];
		self.stopAnswerButton = stop;
	}
	if (canStop){
		self.stopAnswerButton.frame = self.sendButton.frame;
		[self.inputBar addSubview:self.stopAnswerButton];
	} else {
		[self.stopAnswerButton removeFromSuperview];
	}
}

- (void)stopAnswerTapped {
	int64_t draftId = [self.pendingAnswer[@"draft_id"] longLongValue];
	[[TGSettingsStore shared] stopTextDraft:draftId inChat:self.chatId
									  topic:[self.pendingAnswer[@"forum_topic_id"] longLongValue]
								 completion:nil];
	[self pendingAnswerStopped:draftId];
}

/// The device that stopped it hears no update, so the tap comes here too.
- (void)pendingAnswerStopped:(int64_t)draftId {
	if (!self.pendingAnswer || [self.pendingAnswer[@"draft_id"] longLongValue] != draftId)
		return;
	self.stoppedAnswerId = draftId;
	if ([self.pendingAnswer[@"keep_on_stop"] boolValue]){
		[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(dropPendingAnswer) object:nil];
		[self refreshStopAnswerButton];
	} else {
		[self dropPendingAnswer];
	}
}

- (void)dropPendingAnswer {
	if (!self.pendingAnswer)
		return;
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(showPendingAnswer) object:nil];
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(dropPendingAnswer) object:nil];
	self.pendingAnswer = nil;
	[self showPendingAnswer];
}

@end
