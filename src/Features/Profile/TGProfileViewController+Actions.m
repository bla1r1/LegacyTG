#import "TGReportViewController.h"
#import "TGProfileViewControllerInternal.h"
#import "TGMessageStore.h"
#import "TGStarsStore.h"
#import "TGChatParityModel.h"
#import "TGRows.h"
#import "TGProfileHeaderView.h"
#import "TGLocalization.h"
#import "TGCapabilities.h"
#import "TGStatusText.h"
#import "TGStyle.h"
#import "TGAlertSheet.h"
#import "TGSnackbar.h"
#import "TGChatViewController.h"
#import "TGProfilePhotosViewController.h"
#import "TGGroupSettingsViewController.h"
#import "TGGroupMemberActions.h"
#import "TGGroupCallViewController.h"
#import "TGContactsViewController.h"
#import "TGNewContactViewController.h"
#import "TGProfileBirthdaySuggestViewController.h"
#import "TGProfileViewController+Tier2.h"
#import "TGSponsoredMessagesViewController.h"
#import "TGStoryComposerViewController.h"
#import "TGURLSafety.h"
#import "TGProfileLogic.h"
#import "TGPeerStore.h"
#import "TGGroupStore.h"
#import "TGAffiliateSetupViewController.h"
#import "TGBackgroundsViewController.h"
#import "TGGroupLogic.h"
#import "TGBarItem.h"
#import "TGPresent.h"
#import "TGAvatarPicker.h"
#import "TGLabel.h"
#import "TGAccountQRViewController.h"
#import <CoreImage/CoreImage.h>

@implementation TGProfileViewController (Actions)

/// Whose phrase the status line carries: the network state first, then the
/// resting answer (last seen or member count). B4: a profile opened offline
/// used to freeze at its captured status instead of saying why it cannot
/// answer - "Waiting for network".
- (void)statusLabelOwnerChanged:(NSNotification *)note {
	NSString *network = TGNetworkSubtitleForState(
			(NSInteger)[TGProfileStore shared].connectionState, nil);
	NSString *line = network ?: (self.restingStatus ?: @"");
	if (![self.headerView.statusText ?: @"" isEqualToString:line])
		self.headerView.statusText = line;
}

/// The Story tile and the empty Stories tab's link both start here.
- (void)addStoryTapped {
	__weak typeof(self) weakSelf = self;
	[TGStoryComposerViewController openFromController:self chatId:self.chatId
												title:@"Your Story" onPosted:^{
		[weakSelf reloadOwnStories];
	}];
}

- (void)handleActionKey:(NSString *)action {
	if ([action isEqualToString:@"saved"]){
		int64_t myId = [[TGProfileStore shared].me[@"id"] longLongValue];
		int64_t savedChatId = [[TGProfileStore shared] savedMessagesChatId] ?: myId;
		TGChatViewController *chat = [[TGChatViewController alloc] init];
		chat.chatId = savedChatId;
		chat.chatTitle = @"Saved Messages";
		chat.hidesBottomBarWhenPushed = YES;
		[self.navigationController pushViewController:chat animated:YES];
	} else if ([action isEqualToString:@"edit"]){
		[self editProfileTapped];
	} else if ([action isEqualToString:@"story"]){
		[self addStoryTapped];
	} else if ([action isEqualToString:@"call"] || [action isEqualToString:@"video"]){
		[TGCallViewController presentForUserId:self.userId
										  name:self.name
									  outgoing:YES
										 video:[action isEqualToString:@"video"]];
	} else if ([action isEqualToString:@"stop"]){
		[self stopBot];
	} else if ([action isEqualToString:@"message"]){
		if (self.isChannel)
			[self openDirectMessages];
		else
			[self messageTapped];
	} else if ([action isEqualToString:@"voice"]){
		TGGroupCallViewController *call = [[TGGroupCallViewController alloc]
				initWithChatId:self.chatId groupCallId:self.videoChatId];
		call.hidesBottomBarWhenPushed = YES;
		[TGPresent openController:call from:self];
	} else if ([action isEqualToString:@"discuss"]){
		NSString *group = [[TGMessageStore shared] titleForChat:self.linkedChatId];
		[self openChat:self.linkedChatId title:(group.length ? group : TGLocalized(@"Discussion"))
			   message:0];
	} else if ([action isEqualToString:@"leave"]){
		[self leaveChatTapped];
	} else if ([action isEqualToString:@"add"]){
		[self addMemberTapped];
	} else if ([action hasSuffix:@"mute"] && self.topicId){
		[self toggleTopicMute];
	} else if ([action hasSuffix:@"mute"]){
		self.muted = !self.muted;
		[[TGProfileStore shared] setChat:self.chatId muted:self.muted];
		[self buildHeader];              // the tile says the opposite now
	} else if ([action isEqualToString:@"search"]){
		if (self.onSearchTapped) self.onSearchTapped();
	} else {
		[self showMoreMenuFrom:(self.headerView.lastTappedTile ?: self.headerView ?: self.view)];
	}
}

/// The Message tile. A profile reached from Contacts has no chat behind it,
/// and Telegram opens one from here after the same can-send pre-check the
/// member sheet uses.
/// The Add to Contacts row opens the contact form prefilled with the name
/// and known number, and writes only when the person taps Done.
- (void)addToContactsTapped {
	NSArray *words = [self.name componentsSeparatedByString:@" "];
	TGNewContactViewController *contact = [[TGNewContactViewController alloc] init];
	contact.first = words.firstObject ?: @"";
	contact.last = words.count > 1
			? [[words subarrayWithRange:NSMakeRange(1, words.count - 1)]
					componentsJoinedByString:@" "] : @"";
	contact.phone = self.phoneNumber ?: @"";
	contact.userId = self.userId;
	contact.offersPhoneShare = self.offersPhoneShare;
	contact.shareName = words.firstObject ?: @"";
	[TGPresent presentModal:contact kind:TGModalForm from:self];
}

/// Stop is the bot's block: Telegram marks the bot stopped so it cannot
/// message again until the person starts it.
- (void)stopBot {
	int64_t userId = self.userId;
	if (!userId)
		return;
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] setUser:userId blocked:YES completion:^(BOOL ok){
		TGProfileViewController *me = weakSelf;
		if (!me || !ok)
			return;
		me.blocked = YES;
		[me loadDetails];
	}];
}

/// The bot's own policy page when it declares one. Official falls back to the
/// public page for a bot that has no URL of its own.
- (void)openBotPrivacyPolicy {
	int64_t userId = self.userId;
	if (!userId)
		return;
	[[TGProfileStore shared] request:@{@"@type" : @"getUserFullInfo", @"user_id" : @(userId)}
				   completion:^(NSDictionary *full){
		NSString *url = full[@"bot_info"][@"privacy_policy_url"];
		if (![url isKindOfClass:NSString.class] || !url.length)
			url = @"https://telegram.org/privacy";
		NSURL *target = [NSURL URLWithString:url];
		if (target)
			TGOpenSafeExternalURL(target);
	}];
}

/// A bot command is a chat message; open the bot's chat once and send it.
- (void)performBotCommand:(NSString *)command {
	int64_t userId = self.userId;
	if (!userId || !command.length)
		return;
	NSString *name = self.name;
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] privateChatWithUser:userId completion:^(int64_t chatId){
		TGProfileViewController *me = weakSelf;
		if (!me || !chatId)
			return;
		[[TGProfileStore shared] sendText:[@"/" stringByAppendingString:command]
							 toChat:chatId];
		TGChatViewController *chat = [[TGChatViewController alloc] init];
		chat.chatId = chatId;
		chat.chatTitle = name ?: @"";
		chat.hidesBottomBarWhenPushed = YES;
		[me.navigationController pushViewController:chat animated:YES];
	}];
}

- (void)messageTapped {
	int64_t userId = self.userId;
	if (!userId)
		return;
	NSString *name = self.name;
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] canSendMessageToUser:userId completion:^(NSString *result){
		TGProfileViewController *me = weakSelf;
		if (!me)
			return;
		if (![result isEqualToString:@"ok"]){
			// Chat.ToastMessagingRestrictedToPremium for a person who takes
			// new chats from contacts and Premium accounts only.
			NSString *say = [result isEqualToString:@"userRestrictsNewChats"]
					? [TGLocalizedFormat(@"**%@** only accepts messages from contacts and **Premium** users.", name ?: @"")
							stringByReplacingOccurrencesOfString:@"**" withString:@""]
					: TGLocalized(@"An error occurred.");
			[TGAlertSheet showMessage:say
								title:name.length ? name : @"Message"
							   inView:me.view];
			return;
		}
		[[TGProfileStore shared] privateChatWithUser:userId completion:^(int64_t chatId){
			TGProfileViewController *again = weakSelf;
			if (!again || !chatId)
				return;
			TGChatViewController *chat = [[TGChatViewController alloc] init];
			chat.chatId = chatId;
			chat.chatTitle = name ?: @"";
			chat.hidesBottomBarWhenPushed = YES;
			[again.navigationController pushViewController:chat animated:YES];
		}];
	}];
}

/// The group's Add tile and its menu row both land here: the contacts picker
/// in add-to-chat mode, which is the same picker Group Settings uses.
- (void)addMemberTapped {
	if (!self.chatId || !self.canInvite || self.isChannel)
		return;
	TGContactsViewController *contacts = [[TGContactsViewController alloc] init];
	contacts.addingToChatId = self.chatId;
	contacts.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:contacts animated:YES];
}

/// Tapping a member of a group: message them, or - where this account is
/// allowed to - change what they are in it. The sheet moved to
/// TGGroupMemberActions so Group Settings opens the same one.
- (void)showMemberActionsFor:(NSDictionary *)member {
	__weak typeof(self) weakSelf = self;
	[TGGroupMemberActions showForMember:member
								 inChat:self.chatId
								   from:self
							  onChanged:^{
		[weakSelf loadDetails];
	}];
}

/// The "more" menu from the current client, minus what this app cannot do:
/// no secret chats, no gifts.
/// Mute and Unmute on Topic Info change the topic, not the group.
- (void)toggleTopicMute {
	NSDictionary *next = TGTopicMuteSettings(self.topicInfo[@"notificationSettings"], ![self topicMuted]);
	__weak typeof(self) weakSelf = self;
	[[TGGroupStore shared] setForumTopicNotificationSettings:next topic:self.topicId inChat:self.chatId
												  completion:^(BOOL ok, NSString *error){
		TGProfileViewController *me = weakSelf;
		if (!me)
			return;
		if (!ok){
			[TGAlertSheet showMessage:error ?: @"An error occurred." title:@"Notifications" inView:me.view];
			return;
		}
		NSMutableDictionary *info = [me.topicInfo mutableCopy] ?: [NSMutableDictionary dictionary];
		info[@"notificationSettings"] = next;
		me.topicInfo = info;
		[me buildHeader];   // the tile says the opposite now
	}];
}

- (void)showMoreMenuFrom:(UIView *)tile {
	NSMutableArray *items = [NSMutableArray array];
	if (self.topicId){
		// A topic's More: its link, and the group it belongs to.
		[items addObject:@{@"title" : @"Copy Link", @"icon" : @"link"}];
		[items addObject:@{@"title" : @"Group Info", @"icon" : @"info"}];
		__weak typeof(self) weakSelf = self;
		[TGPresent showMenu:items fromView:tile onController:self
				   onChoice:^(NSInteger index, NSString *title){
			[weakSelf runTopicMoreAction:title];
		}];
		return;
	}
	// Emoji status, profile audio, direct messages and stake dice: one
	// category answers the rows and the tap so this menu stays a menu.
	[items addObjectsFromArray:[self tier2MoreItems]];
	if (self.userId){
		// Share Contact only exists for a real contact with a number to send.
		if (self.isContact && self.phoneNumber.length)
			[items addObject:@{@"title" : @"Share Contact", @"icon" : @"contacts"}];
		if (self.userId == [[TGProfileStore shared].me[@"id"] longLongValue])
			[items addObject:@{@"title" : @"Copy Link", @"icon" : @"link"}];
		[items addObject:@{@"title" : @"QR Code", @"icon" : @"qr"}];
		// Bots cannot have secret chats.
		if (!self.isBot)
			[items addObject:@{@"title" : @"Start Secret Chat", @"icon" : @"lock"}];
	}
	// Notes, the photo only this account sees and what can be suggested to a
	// person are in Edit, where official has them.
	if (self.userId && self.userId != [[TGProfileStore shared].me[@"id"] longLongValue]){
		// Official's UserInfo.ChangeWallpaper: a person, not a bot; removing it
		// is a row on the Choose Wallpaper page.
		if (!self.isBot && self.chatId)
			[items addObject:@{@"title" : @"Change Wallpaper", @"icon" : @"brush"}];
		if (self.canSendGift)
			[items addObject:@{@"title" : @"Send a Gift", @"icon" : @"gift"}];
		[items addObject:@{@"title" : @"Share", @"icon" : @"share"}];
	}
	// A group's own management lives on one screen now. The menu keeps the
	// way in and the rows that are not group management (a note, the date
	// picker, the chat's own history actions).
	if (!self.userId){
		if (self.canManage) {
			[items addObject:@{@"title" : self.isChannel ? @"Channel Settings"
														 : @"Group Settings",
							   @"icon" : @"settings"}];
			if (self.isChannel)
				[items addObject:@{@"title" : @"Telegram Ads",
								   @"icon" : @"megaphone"}];
			if (self.isChannel)
				[items addObject:@{@"title" : @"Affiliate Programs",
								   @"icon" : @"percent"}];
		}
		if (!self.isChannel) {
			[items addObject:@{@"title" : @"View as Topics", @"icon" : @"topics"}];
		}
	}
	// Settings and Help run the bot's own commands and show only when it has
	// them; the owner's Bot Settings is a row on the profile, as official.
	if (self.userId && (self.isBot || [[TGProfileStore shared] userIsBot:self.userId])){
		NSDictionary *icons = @{@"Settings" : @"settings", @"Help" : @"faq", @"Privacy Policy" : @"policy"};
		for (NSString *title in TGProfileBotMoreTitles(self.botCommands, self.botPrivacyUrl.length > 0))
			[items addObject:@{@"title" : title, @"icon" : icons[title]}];
	}
	if ([[TGProfileStore shared] chatIsSavedMessages:self.chatId])
		[items insertObject:@{@"title" : @"Topics", @"icon" : @"topics"} atIndex:0];
	if (self.onJumpToDateTapped)
		[items addObject:@{@"title" : @"Jump to Date", @"icon" : @"calendar"}];
	if (self.userId || !self.isChannel || self.canManage)
		[items addObject:@{@"title" : @"Auto-Delete Messages", @"icon" : @"timer"}];
	if (self.userId || !self.isChannel)
		[items addObject:@{@"title" : @"Clear history", @"icon" : @"broom"}];
	[items addObject:@{@"title" : @"Report", @"icon" : @"report",
					   @"destructive" : @YES}];
	BOOL isMe = self.userId == [[TGProfileStore shared].me[@"id"] longLongValue];
	// Leaving and deleting are not the same row. Telegram keeps Delete Group
	// for the owner, because a group without one cannot be left; everybody
	// else gets Leave Group. The role arrives with loadOwnRole.
	if (!self.userId){
		if ([self isOwner]){
			[items addObject:@{@"title" : (self.isChannel ? @"Delete Channel"
														   : @"Delete Group"),
							   @"icon" : @"delete", @"destructive" : @YES}];
		} else {
			[items addObject:@{@"title" : (self.isChannel ? @"Leave Channel"
														   : @"Leave Group"),
							   @"icon" : @"logout", @"destructive" : @YES}];
		}
	}
	// A non-contact gets Block User in the card; a contact keeps it in More.
	if (self.userId && !isMe && !self.isBot && self.isContact) {
		[items addObject:@{@"title" : (self.blocked ? @"Unblock" : @"Block"),
						   @"icon" : @"block", @"destructive" : @YES}];
	}

	// Official's More: the page dims, the More tile stays lit and the card
	// hangs from it.
	__weak typeof(self) weakSelf = self;
	[TGPresent showMenu:items fromView:tile onController:self
			   onChoice:^(NSInteger index, NSString *title){
		[weakSelf runMoreAction:title];
	}];
}

- (void)runTopicMoreAction:(NSString *)title {
	if ([title isEqualToString:@"Copy Link"]){
		if (!self.topicLink.length){
			[TGAlertSheet showMessage:@"An error occurred." title:@"Copy Link" inView:self.view];
			return;
		}
		[UIPasteboard generalPasteboard].string = self.topicLink;
		[TGAlertSheet showMessage:self.topicLink title:@"Link copied to clipboard." inView:self.view];
	} else if ([title isEqualToString:@"Group Info"]){
		TGProfileViewController *group = [[TGProfileViewController alloc]
				initWithChatId:self.chatId userId:0 title:[[TGPeerStore shared] peerForId:self.chatId].title];
		[self.navigationController pushViewController:group animated:YES];
	}
}

/// Official's report sheet, named by what is reported. Some reasons want the
/// messages named: those are picked in the chat.
- (void)reportThisChat {
	int64_t chatId = self.chatId;
	NSString *title = self.isBot ? TGLocalized(@"Report Bot")
			: self.userId ? TGLocalized(@"Report User")
			: self.isChannel ? TGLocalized(@"Report Channel") : TGLocalized(@"Report Group");
	__weak typeof(self) weakSelf = self;
	[TGReportViewController reportWithTitle:title optionId:nil
			send:^(NSString *optionId, NSString *text, void (^answer)(NSDictionary *, NSString *)){
		[[TGProfileStore shared] reportChat:chatId messageIds:nil optionId:optionId
									   text:text completion:answer];
	} selectMessages:^(NSString *reason, NSString *optionId){
		TGProfileViewController *me = weakSelf;
		TGChatViewController *chat = [[TGChatViewController alloc] init];
		chat.chatId = chatId;
		chat.chatTitle = me.name;
		chat.isGroup = !me.userId;
		chat.reportReason = @{@"title" : reason ?: @"", @"id" : optionId ?: @""};
		chat.hidesBottomBarWhenPushed = YES;
		[me.navigationController pushViewController:chat animated:YES];
	} from:self];
}

- (void)leaveChatTapped {
	int64_t chatId = self.chatId;
	NSString *title = self.isChannel ? @"Leave Channel" : @"Leave Group";
	NSString *name = self.name ?: @"";
	NSString *message = self.isChannel
			? TGLocalizedFormat(@"Are you sure you want to leave the channel **%@**?", name)
			: TGLocalizedFormat(@"Do you want to leave the group **%@**?", name);
	[TGAlertSheet showConfirm:TGStripBoldMarkers(message)
						title:title
					   action:@"Leave"
				  destructive:YES
					   inView:self.view
					onConfirm:^{
		// deleteChat removes the row and leaves the group in one call,
		// so a later message cannot put it back on the list.
		[[TGProfileStore shared] deleteChat:chatId];
		[self.navigationController popToRootViewControllerAnimated:YES];
	}];
}

- (void)runMoreAction:(NSString *)title {
	if ([self runTier2Action:title])
		return;
	if ([title isEqualToString:@"Edit Profile"]){
		[self editProfileTapped];
		return;
	}
	if ([title isEqualToString:@"QR Code"]){
		NSString *username = self.username;
		NSString *code = username.length
				? [NSString stringWithFormat:@"https://t.me/%@", username]
				: [NSString stringWithFormat:@"tg://user?id=%lld", (long long)self.userId];
		TGAccountQRViewController *qr = [[TGAccountQRViewController alloc] init];
		qr.code = code;
		qr.hidesBottomBarWhenPushed = YES;
		[self.navigationController pushViewController:qr animated:YES];
		return;
	}
	if ([title isEqualToString:@"Copy Link"]){
		// The link is Telegram's, not the username's spellcheck: ask whose
		// account it hands out, which here is the signed-in one.
		NSString *name = self.name;
		__weak typeof(self) weakSelf = self;
		[[TGProfileStore shared] myUserLink:^(NSString *link){
			if (!link.length){
				[TGAlertSheet showMessage:@"An error occurred."
									title:@"Copy Link"
								   inView:weakSelf.view];
				return;
			}
			[UIPasteboard generalPasteboard].string = link;
			NSString *message = @"Link copied.";
			[TGAlertSheet showMessage:message
								title:@"Copy Link"
							   inView:weakSelf.view];
		}];
		return;
	}

	if ([title isEqualToString:@"Story Archive"]){
		[self mediaTabSelected:@"archive"];
		return;
	}

	if ([title isEqualToString:@"Change Wallpaper"]){
		TGBackgroundsViewController *choose = [[TGBackgroundsViewController alloc] init];
		choose.chatId = self.chatId;
		choose.peerName = [[self.name componentsSeparatedByString:@" "] firstObject];
		choose.chatHasWallpaper = self.hasPerChatBackground;
		choose.hidesBottomBarWhenPushed = YES;
		[TGPresent openController:choose from:self];
		return;
	}

	if ([title isEqualToString:@"Send a Gift"]){
		NSString *ownerKind = self.userId > 0 ? @"user" : @"chat";
		int64_t ownerId = self.userId > 0 ? self.userId : self.chatId;
		__weak typeof(self) weakSelf = self;
		[[TGStarsStore shared] availableGiftsWithCompletion:^(NSArray *gifts, NSString *error){
			dispatch_async(dispatch_get_main_queue(), ^{
				TGProfileViewController *me = weakSelf;
				if (!me)
					return;
				if (!gifts.count){
					[TGAlertSheet showMessage:(error.length ? error : TGLocalized(@"An error occurred."))
										title:TGLocalized(@"Send a Gift") inView:me.view];
					return;
				}
				NSUInteger limit = MIN(gifts.count, (NSUInteger)15);
				NSMutableArray *choices = [NSMutableArray arrayWithCapacity:limit];
				for (NSUInteger i = 0; i < limit; i++){
					NSDictionary *g = gifts[i];
					NSString *emoji = [g[@"emoji"] isKindOfClass:NSString.class] ? g[@"emoji"] : @"🎁";
					NSString *label = [g[@"title"] isKindOfClass:NSString.class] && [g[@"title"] length]
							? g[@"title"] : TGLocalized(@"Gift");
					long long stars = [g[@"starCount"] longLongValue];
					[choices addObject:[NSString stringWithFormat:@"%@ %@ — %lld ★", emoji, label, stars]];
				}
				[TGAlertSheet showChoices:choices
									title:TGLocalized(@"Send a Gift")
								  message:nil
						 destructiveIndex:-1
								   inView:me.view
								 onChoice:^(NSInteger index){
					if (index < 0 || (NSUInteger)index >= limit)
						return;
					NSDictionary *picked = gifts[(NSUInteger)index];
					int64_t giftId = [picked[@"id"] longLongValue];
					void (^doSend)(NSString *) = ^(NSString *note){
						[[TGStarsStore shared] sendGift:giftId
												toOwner:ownerKind
												ownerId:ownerId
												   text:note
											  isPrivate:NO
										  payForUpgrade:NO
											 completion:^(BOOL ok, NSString *sendError){
							dispatch_async(dispatch_get_main_queue(), ^{
								TGProfileViewController *s = weakSelf;
								if (!s)
									return;
								if (ok)
									[TGSnackbar showInView:s.view text:TGLocalized(@"Gift sent.") seconds:2 onCommit:nil];
								else
									[TGAlertSheet showMessage:(sendError.length ? sendError : TGLocalized(@"An error occurred."))
														title:TGLocalized(@"Send a Gift") inView:s.view];
							});
						}];
					};
					[TGAlertSheet showChoices:@[TGLocalized(@"Send"), TGLocalized(@"Add a Message")]
										title:choices[(NSUInteger)index]
									  message:nil
							 destructiveIndex:-1
									   inView:me.view
									 onChoice:^(NSInteger sendIdx){
						if (sendIdx == 0){
							doSend(@"");
						} else if (sendIdx == 1){
							[TGAlertSheet showInput:choices[(NSUInteger)index]
											message:nil
										placeholder:TGLocalized(@"Message")
											   text:@""
											 action:TGLocalized(@"Send")
											 inView:me.view
										   onSubmit:doSend];
						}
					}];
				}];
			});
		}];
		return;
	}

	if ([title isEqualToString:@"Share Contact"]){
		NSString *phone = self.phoneNumber;
		if (!phone.length)
			return;
		NSString *name = self.name.length ? self.name : phone;
		NSString *card = [NSString stringWithFormat:
				@"BEGIN:VCARD\nVERSION:3.0\nFN:%@\nTEL;TYPE=CELL:+%@\nEND:VCARD\n",
				name, phone];
		NSString *path = [NSTemporaryDirectory()
				stringByAppendingPathComponent:@"contact.vcf"];
		[card writeToFile:path atomically:YES
				 encoding:NSUTF8StringEncoding error:NULL];
		NSURL *url = [NSURL fileURLWithPath:path];
		[TGPresent shareItems:@[url] from:self sourceView:nil];
		return;
	}

	if ([title isEqualToString:@"Auto-Delete Messages"]){
		int64_t chatId = self.chatId;
		[TGAlertSheet showChoices:@[@"Off", @"1 day", @"1 week", TGLocalizedPluralValue(@"%@ month", @"%@ months", @"1", 1)]
							title:@"Auto-Delete After..."
				 destructiveIndex:-1
						   inView:self.view
						 onChoice:^(NSInteger index){
			static const NSInteger seconds[4] = {0, 86400, 604800, 2592000};
			[[TGProfileStore shared] setChat:chatId autoDeleteSeconds:seconds[index]];
		}];
		return;
	}

	if ([title isEqualToString:@"Add Story"]){
		__weak typeof(self) weakSelf = self;
		[TGStoryComposerViewController openFromController:self chatId:self.chatId
													title:@"Your Story" onPosted:^{
			[weakSelf reloadOwnStories];
		}];
		return;
	}

	if ([title isEqualToString:@"Start Secret Chat"]){
		int64_t userId = self.userId;
		NSString *name = self.name ?: @"";
		__weak typeof(self) weakSelf = self;
		// Official asks first, then opens the new chat; it says "waiting for
		// the other side" with the padlock and the empty-chat panel.
		[TGAlertSheet showConfirm:TGLocalizedFormat(@"Are you sure you want to start a secret chat with %@?", name)
							 title:nil action:TGLocalized(@"Start") destructive:NO
							inView:self.navigationController.view ?: self.view onConfirm:^{
			[[TGProfileStore shared] createSecretChatWithUser:userId completion:^(int64_t chatId){
				TGProfileViewController *me = weakSelf;
				if (!chatId){
					[TGAlertSheet showMessage:TGLocalized(@"An error occurred.")
										title:nil inView:me.view];
					return;
				}
				Class chatClass = NSClassFromString(@"TGChatViewController");
				UIViewController *chat = [[chatClass alloc] init];
				[chat setValue:@(chatId) forKey:@"chatId"];
				[chat setValue:name forKey:@"chatTitle"];
				chat.hidesBottomBarWhenPushed = YES;
				[me.navigationController pushViewController:chat animated:YES];
			}];
		}];
		return;
	}








	if ([title isEqualToString:@"Telegram Ads"]){
		TGSponsoredMessagesViewController *ads =
				[[TGSponsoredMessagesViewController alloc] init];
		ads.chatId = self.chatId;
		ads.hidesBottomBarWhenPushed = YES;
		[TGPresent openController:ads from:self];
		return;
	}
	// A channel joins programs as an affiliate; the bot row a visitor taps
	// shows the programs this account can join, the bot's among them.
	if ([title isEqualToString:@"Affiliate Programs"] || [title isEqualToString:@"Affiliate Program"]){
		TGAffiliateJoinViewController *affiliate = [[TGAffiliateJoinViewController alloc] init];
		affiliate.kind = self.userId ? @"user" : @"channel";
		affiliate.chatId = self.userId ? 0 : self.chatId;
		affiliate.hidesBottomBarWhenPushed = YES;
		[TGPresent openController:affiliate from:self];
		return;
	}
	if ([title isEqualToString:@"Settings"] || [title isEqualToString:@"Help"]){
		[self performBotCommand:[title lowercaseString]];
		return;
	}
	if ([title isEqualToString:@"Privacy"] || [title isEqualToString:@"Privacy Policy"]){
		if (!self.botPrivacyUrl.length && [self.botCommands containsObject:@"privacy"])
			[self performBotCommand:@"privacy"];
		else
			[self openBotPrivacyPolicy];
		return;
	}

	if ([title isEqualToString:@"Group Settings"] ||
			[title isEqualToString:@"Channel Settings"]){
		// Build through the runtime class name so a build that somehow lost
		// the screen says so in the log instead of pushing nil and looking
		// like a dead row.
		Class settingsClass = NSClassFromString(@"TGGroupSettingsViewController");
		TGGroupSettingsViewController *settings = settingsClass
				? [[settingsClass alloc] init] : nil;
		if (!settings){
			NSLog(@"TGProfile: Group Settings unavailable (class %@, chat %lld)",
				  settingsClass ? @"present but init returned nil" : @"missing",
				  self.chatId);
			[TGAlertSheet showMessage:@"An error occurred."
								title:title inView:self.view];
			return;
		}
		settings.chatId = self.chatId;
		settings.chatTitle = self.name;
		settings.hidesBottomBarWhenPushed = YES;
		NSLog(@"TGProfile: opening Group Settings for chat %lld", self.chatId);
		// Pushing is right when this profile is on a stack. A profile shown
		// modally has none, and `[nil pushViewController:]` is the tap that
		// does nothing; the shared helper presents it instead.
		[TGPresent openController:settings from:self];
		return;
	}

	/// The picker answers the same way the settings screen's own does: one
	/// UIImagePicker serves both wallpaper and avatar there, one serves this
	/// screen's group photo here.



	if ([title isEqualToString:@"Topics"]){
		__weak typeof(self) weakSelf = self;
		Class topicsClass = NSClassFromString(@"TGSavedTopicsViewController");
		UIViewController *topics = [[topicsClass alloc] init];
		if (topics){
			topics.hidesBottomBarWhenPushed = YES;
			[weakSelf.navigationController pushViewController:topics animated:YES];
		}
		return;
	}





	if ([title isEqualToString:@"View as Topics"]){
		int64_t chatId = self.chatId;
		NSString *chatTitle = self.name;
		__weak typeof(self) weakSelf = self;
		// What it is now is read off the chat, so the menu row says the
		// move it is about to make rather than one it has already made.
		NSString *next = @"Show in Topics";
		NSString *warn = @"View as Topics";
		NSString *now = @"Messages";
		NSString *warnBack = @"View as Topics";
		[[TGProfileStore shared] chatWithViewAsTopics:chatId completion:^(BOOL viewAsTopics){
			NSString *action = viewAsTopics ? now : next;
			NSString *say = viewAsTopics ? warnBack : warn;
			[TGAlertSheet showConfirm:say
								title:nil
							   action:action
						  destructive:NO
							   inView:weakSelf.view
							onConfirm:^{
				[[TGProfileStore shared] setChatViewAsTopics:chatId
										  viewAsTopics:!viewAsTopics
											completion:^(BOOL ok){
					TGProfileViewController *me = weakSelf;
					if (!ok)
						[TGAlertSheet showMessage:@"An error occurred."
											title:(chatTitle ?: @"Topics")
										   inView:me.view];
				}];
			}];
		}];
		return;
	}

	if ([title isEqualToString:@"Share"]){
		int64_t userId = self.userId;
		__weak typeof(self) weakSelf = self;
		[[TGProfileStore shared] profileShareThemeBackdropsWithCompletion:^(NSArray *backdrops,
																	   NSString *error){
			TGProfileViewController *me = weakSelf;
			if (!me)
				return;
			if (error.length){
				[TGAlertSheet showMessage:error title:@"Share" inView:me.view];
				return;
			}
			NSMutableArray *titles = [NSMutableArray arrayWithObject:@"Default"];
			for (NSDictionary *backdrop in backdrops)
				[titles addObject:backdrop[@"name"] ?: @"Backdrop"];
			if (titles.count == 1){
				[TGAlertSheet showMessage:@"An error occurred."
									title:@"Share" inView:me.view];
				return;
			}
			[TGAlertSheet showChoices:titles
								title:@"Share"
							  message:nil
					 destructiveIndex:-1
							   inView:me.view
							 onChoice:^(NSInteger index){
				[[TGProfileStore shared] privateChatWithUser:userId completion:^(int64_t chatId){
					if (!chatId){
						[TGAlertSheet showMessage:@"An error occurred."
											title:@"Share" inView:me.view];
						return;
					}
					void (^answer)(BOOL, NSString *) = ^(BOOL ok, NSString *error){
						[TGAlertSheet showMessage:(ok
								? @"Saved"
								: (error ?: @"An error occurred."))
											title:@"Share" inView:me.view];
						if (ok)
							[me loadDetails];
					};
					if (index == 0){
						[[TGProfileStore shared] clearProfileShareThemeForChat:chatId
															  completion:answer];
						return;
					}
					NSDictionary *backdrop = backdrops[(NSUInteger)index - 1];
					[[TGProfileStore shared] setProfileShareThemeForChat:chatId
														backdropId:[backdrop[@"id"] integerValue]
														useDefault:NO
														completion:answer];
				}];
			}];
		}];
		return;
	}

	if ([title isEqualToString:@"Report"]){
		[self reportThisChat];
		return;
	}

	if ([title isEqualToString:@"Jump to Date"]){
		if (self.onJumpToDateTapped)
			self.onJumpToDateTapped();
		return;
	}

	if ([title isEqualToString:@"Leave Group"] || [title isEqualToString:@"Leave Channel"]){
		[self leaveChatTapped];
		return;
	}

	if ([title isEqualToString:@"Delete Group"] || [title isEqualToString:@"Delete Channel"] ||
			[title isEqualToString:@"Delete for Everyone"]){
		int64_t chatId = self.chatId;
		NSString *name = self.name ?: @"";
		NSString *message = [title isEqualToString:@"Delete Channel"]
				? TGLocalizedFormat(@"Do you want to delete the channel **%@** and all of its messages for all subscribers?", name)
				: TGLocalizedFormat(@"Do you want to delete the group **%@** and all of its messages for all members?", name);
		__weak typeof(self) weakSelf = self;
		[TGAlertSheet showConfirm:TGStripBoldMarkers(message)
							title:title
						   action:@"Delete"
					  destructive:YES
						   inView:self.view
						onConfirm:^{
			[[TGProfileStore shared] deleteChatForEveryone:chatId completion:^(NSString *error){
				TGProfileViewController *me = weakSelf;
				if (error) {
					[TGAlertSheet showMessage:error title:title inView:me.view];
					return;
				}
				[me.navigationController popToRootViewControllerAnimated:YES];
			}];
		}];
		return;
	}

	if ([title isEqualToString:@"Clear history"]){
		int64_t chatId = self.chatId;
		[TGAlertSheet showConfirm:@"This will **delete all messages** in this chat."
							title:@"Clear history"
						   action:@"Clear"
					  destructive:YES
						   inView:self.view
						onConfirm:^{ [[TGProfileStore shared] clearHistoryInChat:chatId]; }];
		return;
	}

	// The last row of a user's menu is Block/Unblock; an unknown title must
	// not fall through and silently block them.
	if ([title isEqualToString:@"Block"] || [title isEqualToString:@"Unblock"]){
		BOOL block = ![title isEqualToString:@"Unblock"];
		int64_t userId = self.userId;
		__weak typeof(self) weakSelf = self;
		if (!block){
			[[TGProfileStore shared] setUser:userId blocked:NO completion:^(BOOL ok){
				TGProfileViewController *me = weakSelf;
				if (!me || !ok)
					return;
				me.blocked = NO;
				[me loadDetails];
			}];
			return;
		}
		[TGAlertSheet showConfirm:TGLocalizedFormat(@"Do you want to block %@ from messaging and calling you on Telegram?", self.name ?: @"")
							title:nil
						   action:TGLocalizedFormat(@"Block %@", self.name ?: @"")
					  destructive:YES
						   inView:self.view
						onConfirm:^{
			[[TGProfileStore shared] setUser:userId blocked:YES completion:^(BOOL ok){
				TGProfileViewController *me = weakSelf;
				if (!me || !ok)
					return;
				me.blocked = YES;
				[me loadDetails];
			}];
		}];
	}
}

/// A username row's QR: the t.me address drawn as a code, with the address
/// under it for anyone who has to type it. CoreImage's generator is used when
/// the OS has it; the oldest devices fall back to the plain address.
- (void)showQRCodeForValue:(NSString *)value {
	NSString *address = value ?: @"";
	if ([address hasPrefix:@"@"])
		address = [@"https://t.me/" stringByAppendingString:
				[address substringFromIndex:1]];
	UIViewController *sheet = [[UIViewController alloc] init];
	sheet.title = @"QR Code";
	sheet.view.backgroundColor = [[TGTheme shared] groupedBackgroundColour];
	CGFloat width = sheet.view.bounds.size.width;
	UIImageView *image = [[UIImageView alloc] initWithFrame:
			CGRectMake(TGCenteredOrigin(width, TGMetricProfileAvatar), TGMetricPadLarge,
					TGMetricProfileAvatar, TGMetricProfileAvatar)];
	image.contentMode = UIViewContentModeScaleAspectFit;
	image.backgroundColor = [[TGTheme shared] cardBackgroundColour];
	Class filterClass = NSClassFromString(@"CIFilter");
	if (filterClass){
		CIFilter *filter = [CIFilter filterWithName:@"CIQRCodeGenerator"];
		[filter setValue:[address dataUsingEncoding:NSUTF8StringEncoding]
				  forKey:@"inputMessage"];
		[filter setValue:@"H" forKey:@"inputCorrectionLevel"];
		CIImage *output = filter.outputImage;
		if (output){
			CIContext *context = [CIContext contextWithOptions:nil];
			CGFloat scale = TGMetricProfileAvatar / MAX(1, output.extent.size.width);
			CGImageRef cg = [context createCGImage:output
										 fromRect:CGRectMake(0, 0,
												 output.extent.size.width * scale,
												 output.extent.size.height * scale)];
			if (cg){
				image.image = [UIImage imageWithCGImage:cg];
				CGImageRelease(cg);
			}
		}
	}
	if (!image.image)
		image.hidden = YES;
	[sheet.view addSubview:image];

	UILabel *label = TGLabelWith(TGLabelBodySecondary, CGRectMake(TGMetricPadLarge, CGRectGetMaxY(image.frame) + TGMetricPad,
					width - TGDoubled(TGMetricPadLarge), TGDoubled(TGMetricLineBody)), nil);
	label.numberOfLines = 2;
	label.textAlignment = NSTextAlignmentCenter;
	label.text = address;
	[sheet.view addSubview:label];

	[TGPresent presentModal:sheet kind:TGModalInfo from:self];
}

@end
