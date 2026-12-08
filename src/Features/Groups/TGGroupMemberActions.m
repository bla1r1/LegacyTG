//
// TGGroupMemberActions.m - the member sheet, moved out of the profile.
//
// Which rows appear is decided by getChatAdministrators rather than guessed:
// a plain member's menu must not list things that will be refused, and the
// owner's must not hide the handover.
//
#import "TGGroupMemberActions.h"
#import "TGAlertSheet.h"
#import "TGRows.h"
#import "TGChatViewController.h"
#import "TGProfileViewController.h"
#import "TGLocalization.h"
#import "TGGroupStore.h"
#import "TGProfileStore.h"
#import "TGMessageStore.h"
#import "TGUIFormat.h"
#import "TGPresent.h"
#import "TGRowsViewController.h"
#import "TGGroupLogic.h"

@interface TGGroupMemberActions ()
+ (void)runAction:(NSString *)action
		   onUser:(int64_t)userId
			named:(NSString *)name
		   inChat:(int64_t)chatId
			 from:(UIViewController *)host
		onChanged:(void (^)(void))onChanged;
+ (void)showRecordFor:(int64_t)userId
				named:(NSString *)name
			   inChat:(int64_t)chatId
				 from:(UIViewController *)host;
@end

@implementation TGGroupMemberActions

+ (void)openProfileForMember:(NSDictionary *)member from:(UIViewController *)host {
	if (!host)
		return;
	int64_t userId = [member[@"id"] longLongValue];
	if (!userId){
		NSLog(@"TGGroupMemberActions: member has no user id, cannot open profile");
		return;
	}
	NSString *name = [member[@"name"] length] ? member[@"name"]
			: [[TGMessageStore shared] nameForUserId:userId];
	TGProfileViewController *profile = [[TGProfileViewController alloc]
			initWithChatId:userId userId:userId title:name ?: @""];
	if (!profile){
		NSLog(@"TGGroupMemberActions: could not create a profile for user %lld",
			  userId);
		return;
	}
	profile.hidesBottomBarWhenPushed = YES;
	[TGPresent openController:profile from:host];
}

+ (void)showForMember:(NSDictionary *)member
			   inChat:(int64_t)chatId
				 from:(UIViewController *)host
			onChanged:(void (^)(void))onChanged {
	if (!host)
		return;
	int64_t userId = [member[@"id"] longLongValue];
	NSString *name = [member[@"name"] length] ? member[@"name"]
			: [[TGMessageStore shared] nameForUserId:userId];
	if (!userId)
		return;

	__weak UIViewController *weakHost = host;
	[[TGGroupStore shared] administratorsOfChat:chatId completion:^(NSArray *admins){
		UIViewController *me = weakHost;
		if (!me)
			return;

		int64_t myId = [[TGProfileStore shared].me[@"id"] longLongValue];
		BOOL iCanEdit = NO, iAmOwner = NO, theyAreAdmin = NO;
		for (NSDictionary *admin in admins){
			int64_t adminId = [admin[@"id"] longLongValue];
			if (adminId == myId){
				iCanEdit = [admin[@"owner"] boolValue] ||
						   [admin[@"editable"] boolValue];
				iAmOwner = [admin[@"owner"] boolValue];
			}
			if (adminId == userId)
				theyAreAdmin = YES;
		}

		NSMutableArray *choices = [NSMutableArray arrayWithObject:@"Send Message"];
		if (iCanEdit){
			[choices addObject:@"Add Member Tag"];
			if (TGGroupMemberCanBePromoted(chatId, iAmOwner, theyAreAdmin,
					[member[@"inviterId"] longLongValue], myId)) {
				[choices addObject:theyAreAdmin ? @"Edit Admin Rights" : @"Promote"];
				if (theyAreAdmin)
					[choices addObject:@"Dismiss Admin"];
			}
			if (!theyAreAdmin)
				[choices addObject:@"Restrict"];
			[choices addObject:@"Remove"];
		}

		[TGPresent showMenuTitles:choices destructiveIndex:(iCanEdit
						 ? (NSInteger)[choices indexOfObject:@"Remove"] : -1)
			fromView:nil onController:me onChoice:^(NSInteger index){
			[self runAction:choices[(NSUInteger)index]
					 onUser:userId named:name inChat:chatId
					   from:me onChanged:onChanged];
		}];
	}];
}

+ (void)runAction:(NSString *)action
		   onUser:(int64_t)userId
			named:(NSString *)name
		   inChat:(int64_t)chatId
			 from:(UIViewController *)host
		onChanged:(void (^)(void))onChanged {
	__weak UIViewController *weakHost = host;
	void (^report)(BOOL) = ^(BOOL ok){
		UIViewController *me = weakHost;
		if (!ok){
			[TGAlertSheet showMessage:@"An error occurred."
								title:action inView:me.view];
			return;
		}
		if (onChanged)
			onChanged();
	};

	if ([action isEqualToString:@"Member Info"]){
		// A person, not a conversation: this opens their profile. Send
		// Message is the row that opens a chat, and only it does.
		[self openProfileForMember:@{@"id" : @(userId), @"name" : name ?: @""}
							  from:host];
		return;

	} else if ([action isEqualToString:@"Member Details"]){
		[self showRecordFor:userId named:name inChat:chatId from:host];
		return;

	} else if ([action isEqualToString:@"Send Message"]){
		// The check before the push: a user who takes no messages from
		// non-contacts turns the composer into a doomed one.
		[[TGProfileStore shared] canSendMessageToUser:userId completion:^(NSString *result){
			UIViewController *me = weakHost;
			if (!me)
				return;
			if ([result isEqualToString:@"ok"]){
				[[TGProfileStore shared] privateChatWithUser:userId completion:^(int64_t privateId){
					UIViewController *again = weakHost;
					if (!again || !privateId)
						return;
					TGChatViewController *chat = [[TGChatViewController alloc] init];
					chat.chatId = privateId;
					chat.chatTitle = name ?: @"";
					chat.hidesBottomBarWhenPushed = YES;
					[again.navigationController pushViewController:chat animated:YES];
				}];
				return;
			}
			NSString *say = [result isEqualToString:@"userRestrictsNewChats"]
					? [TGLocalizedFormat(@"**%@** only accepts messages from contacts and **Premium** users.", name ?: @"")
							stringByReplacingOccurrencesOfString:@"**" withString:@""]
					: TGLocalized(@"An error occurred.");
			[TGAlertSheet showMessage:say
								title:name.length ? name : @"Message"
							   inView:me.view];
		}];
		return;

	} else if ([action isEqualToString:@"Make Admin"] ||
			   [action isEqualToString:@"Promote"] ||
			   [action isEqualToString:@"Edit Admin Rights"]){
		[self showAdminRightsEditorForUser:userId named:name inChat:chatId from:host onChanged:onChanged];

	} else if ([action isEqualToString:@"Restrict"]){
		[[TGProfileStore shared] chatMember:userId inChat:chatId completion:^(NSDictionary *record){
			NSDictionary *status = [record[@"status"] isKindOfClass:NSDictionary.class] ? record[@"status"] : @{};
			[[TGGroupStore shared] permissionsOfChat:chatId completion:^(NSDictionary *permissions, BOOL forum){
				[self showRestrictEditorForMember:@{@"id" : @(userId), @"name" : name ?: @"", @"status" : status}
						inChat:chatId defaults:permissions forum:forum from:weakHost onChanged:onChanged];
			}];
		}];

	} else if ([action isEqualToString:@"Dismiss Admin"]){
		[[TGGroupStore shared] setMember:userId inChat:chatId status:@"member"
						  completion:report];

	} else if ([action isEqualToString:@"Add Member Tag"] ||
			   [action isEqualToString:@"Add Rank"]){
		[TGAlertSheet showInput:@"Member Tag"
						message:nil
					placeholder:@"Tag" text:nil action:@"Save" inView:host.view
					 onSubmit:^(NSString *tag){
			[[TGGroupStore shared] setMemberTag:tag forUser:userId inChat:chatId
					completion:^(BOOL ok){
				UIViewController *me = weakHost;
				[TGAlertSheet showMessage:(ok ? @"Tag edited"
											   : @"An error occurred.")
									title:@"Member Tag" inView:me.view];
				if (ok && onChanged)
					onChanged();
			}];
		}];

	} else if ([action isEqualToString:@"Delete All Reactions"]){
		NSDictionary *sender = @{@"@type" : @"messageSenderUser", @"user_id" : @(userId)};
		[TGAlertSheet showConfirm:
				@"Delete All Reactions"
					title:(name.length ? name : @"Member")
						   action:@"Clear"
					  destructive:YES
						   inView:host.view
						onConfirm:^{
			[[TGMessageStore shared] deleteAllReactionsOfSender:sender inChat:chatId];
		}];

	} else if ([action isEqualToString:@"Delete All Messages"]){
		NSDictionary *sender = @{@"@type" : @"messageSenderUser", @"user_id" : @(userId)};
		[TGAlertSheet showConfirm:
				@"Delete All Messages"
					title:(name.length ? name : @"Member")
						   action:@"Clear"
					  destructive:YES
						   inView:host.view
						onConfirm:^{
			[[TGGroupStore shared] deleteChatMessagesBySender:sender
												   inChat:chatId
												   revoke:YES];
		}];

	} else if ([action isEqualToString:@"Remove"]){
		[[TGGroupStore shared] setMember:userId inChat:chatId status:@"left"
						  completion:report];

	} else if ([action isEqualToString:@"Ban"]){
		[TGAlertSheet showConfirm:[NSString stringWithFormat:
						@"Ban %@",
						name.length ? name : @"They"]
							title:@"Ban"
						   action:@"Ban"
					  destructive:YES
						   inView:host.view
						onConfirm:^{
			[[TGGroupStore shared] banMember:userId inChat:chatId
						  revokeMessages:NO completion:report];
		}];

	} else if ([action isEqualToString:@"Transfer Group Ownership"]){
		// Ownership leaves this account entirely, and TDLib demands the 2FA
		// password for it.
		[TGAlertSheet showConfirm:@"Transfer Group Ownership"
							title:@"Transfer Group Ownership"
						   action:@"Transfer Group Ownership"
					  destructive:NO
						   inView:host.view
						onConfirm:^{
			// Telegram decides whether this session may hand a chat over at
			// all. The pre-check is shown before the password is asked for,
			// because a session that is too new cannot proceed either way.
			[[TGGroupStore shared] canTransferOwnershipWithCompletion:
					^(NSString *result, NSInteger retryAfter, NSString *error){
				(void)retryAfter;
				UIViewController *me = weakHost;
				if (!me)
					return;
				if (error){
					[TGAlertSheet showMessage:error
										title:@"Transfer Group Ownership"
									   inView:me.view];
					return;
				}
				if ([result isEqualToString:@"passwordTooFresh"] ||
						[result isEqualToString:@"sessionTooFresh"]){
					[TGAlertSheet showMessage:@"An error occurred."
										title:@"Transfer Group Ownership"
									   inView:me.view];
					return;
				}
				[[TGGroupStore shared] hasPasswordWithCompletion:
						^(BOOL has, NSString *email){
					void (^hand)(NSString *) = ^(NSString *password){
						[[TGGroupStore shared] transferOwnershipOfChat:chatId
															 toUser:userId
														   password:password
														 completion:report];
					};
					if (!has){
						hand(@"");
						return;
					}
					UIViewController *again = weakHost;
					[TGAlertSheet showSecureInput:@"Your Password"
										  message:nil
									  placeholder:@"Password"
										   action:@"Transfer Group Ownership"
										   inView:again.view
									 onSubmit:hand];
				}];
			}];
		}];
	}
}

/// One member's own record: the status word, the title this group gave them,
/// and when a restriction lifts. getChatMember is the only request that
/// answers for one person, and the sheet is the only place the raw details
/// are shown - Member Info itself opens the person's profile.
+ (void)showRecordFor:(int64_t)userId
				named:(NSString *)name
			   inChat:(int64_t)chatId
				 from:(UIViewController *)host {
	__weak UIViewController *weakHost = host;
	[[TGProfileStore shared] chatMember:userId inChat:chatId completion:^(NSDictionary *member){
		UIViewController *me = weakHost;
		if (!me)
			return;
		NSString *sheetTitle = name.length ? name : @"Member";
		if (!member){
			[TGAlertSheet showMessage:@"An error occurred."
								  title:sheetTitle inView:me.view];
			return;
		}

		NSDictionary *status = [member[@"status"] isKindOfClass:NSDictionary.class]
				? member[@"status"] : @{};
		NSMutableArray *lines = [NSMutableArray array];
		[lines addObject:[NSString stringWithFormat:@"%@: %@",
						  TGLocalized(@"Status"),
						  TGGroupMemberStatusName(status)]];
		if ([member[@"tag"] length])
			[lines addObject:TGLocalizedFormat(@"Title: %@", member[@"tag"])];

		double until = [status[@"restricted_until_date"] doubleValue];
		if (until > 0)
			[lines addObject:TGLocalizedFormat(@"until %@",
					TGAppDate(until, NSDateFormatterMediumStyle, NSDateFormatterNoStyle))];

		NSDictionary *permissions =
				[status[@"permissions"] isKindOfClass:NSDictionary.class]
				? status[@"permissions"] : nil;
		id send = permissions[@"can_send_basic_messages"]
				?: permissions[@"can_send_messages"];
		if (send)
			[lines addObject:[NSString stringWithFormat:@"%@: %@",
							  TGLocalized(@"Send Messages"),
							  [send boolValue] ? TGLocalized(@"Yes")
											   : TGLocalized(@"No")]];

		[TGAlertSheet showMessage:[lines componentsJoinedByString:@"\n"]
							 title:sheetTitle inView:me.view];
	}];
}

+ (void)showAdminRightsEditorForUser:(int64_t)userId
							   named:(NSString *)name
							  inChat:(int64_t)chatId
								from:(UIViewController *)host
						   onChanged:(void (^)(void))onChanged {
	__weak UIViewController *weakHost = host;
	[[TGMessageStore shared] canSendInChat:chatId completion:^(BOOL canSend, BOOL isChannel){
		(void)canSend;
		[self showAdminRightsEditorForUser:userId named:name inChat:chatId channel:isChannel forum:NO
				from:weakHost onChanged:onChanged];
	}];
}

/// Official ChannelAdminController: the admin's rights as they stand, in
/// official order, then the title, Dismiss Admin and, for the owner, the
/// handover. Rights are read from getChatMember so an edit starts from what
/// Telegram holds, not from a preset.
+ (void)showAdminRightsEditorForUser:(int64_t)userId
							   named:(NSString *)name
							  inChat:(int64_t)chatId
							 channel:(BOOL)channel
							   forum:(BOOL)forum
								from:(UIViewController *)host
						   onChanged:(void (^)(void))onChanged {
	if (!host)
		return;
	__weak UIViewController *weakHost = host;
	[[TGGroupStore shared] administratorsOfChat:chatId completion:^(NSArray *admins){
		int64_t myId = [[TGProfileStore shared].me[@"id"] longLongValue];
		BOOL iAmOwner = NO, theyAreAdmin = NO;
		for (NSDictionary *admin in admins) {
			int64_t adminId = [admin[@"id"] longLongValue];
			if (adminId == myId)
				iAmOwner = [admin[@"owner"] boolValue];
			if (adminId == userId)
				theyAreAdmin = YES;
		}
		[[TGProfileStore shared] chatMember:userId inChat:chatId completion:^(NSDictionary *member){
			UIViewController *me = weakHost;
			if (!me)
				return;
			NSDictionary *status = [member[@"status"] isKindOfClass:NSDictionary.class] ? member[@"status"] : @{};
			NSDictionary *held = [status[@"rights"] isKindOfClass:NSDictionary.class] ? status[@"rights"] : nil;
			[self openRightsEditor:userId named:name inChat:chatId channel:channel forum:forum
					rights:TGGroupAdminRightsStart(held, channel)
					title:[status[@"custom_title"] isKindOfClass:NSString.class] ? status[@"custom_title"] : @""
					isAdmin:theyAreAdmin owner:iAmOwner from:me onChanged:onChanged];
		}];
	}];
}

+ (void)openRightsEditor:(int64_t)userId named:(NSString *)name inChat:(int64_t)chatId
				 channel:(BOOL)channel forum:(BOOL)forum rights:(NSDictionary *)start
				   title:(NSString *)title isAdmin:(BOOL)isAdmin owner:(BOOL)owner
					from:(UIViewController *)host onChanged:(void (^)(void))onChanged {
	TGRowsViewController *editor = [[TGRowsViewController alloc] init];
	editor.title = TGLocalized(isAdmin ? @"Admin Rights" : @"Add Admin");
	NSMutableDictionary *rights = [start mutableCopy];
	__block NSString *customTitle = title ?: @"";
	NSArray *specs = channel ? @[
		@[@"can_change_info", @"Change Channel Info"],
		@[@"can_post_messages", @"Post Messages"],
		@[@"can_edit_messages", @"Edit Messages of Others"],
		@[@"can_delete_messages", @"Delete Messages of Others"],
		@[@"can_invite_users", @"Add Subscribers"],
		@[@"can_manage_video_chats", @"Manage Live Streams"],
		@[@"can_promote_members", @"Add New Admins"],
	] : TGGroupAdminRightSpecs(forum);
	__weak TGRowsViewController *weakEditor = editor;
	__block void (^rebuild)(void) = nil;
	rebuild = ^{
		TGRowsViewController *page = weakEditor;
		NSMutableArray *rows = [NSMutableArray array];
		for (NSArray *spec in specs) {
			NSString *key = spec[0];
			[rows addObject:TGSwitchRow(TGLocalized(spec[1]), [rights[key] boolValue], ^(BOOL on){
				rights[key] = @(on);
			})];
		}
		NSMutableArray *sections = [NSMutableArray arrayWithObject:
				TGSection(TGLocalized(@"WHAT CAN THIS ADMIN DO?"), nil, rows)];
		if (!channel)
			[sections addObject:TGSection(TGLocalized(@"CUSTOM TITLE"),
					TGLocalized(@"A title that members will see instead of 'admin'."), @[
				TGTapRow(TGLocalized(@"Custom Title"), customTitle.length ? customTitle : TGLocalized(@"admin"), ^{
					[TGAlertSheet showInput:TGLocalized(@"Custom Title") message:nil placeholder:TGLocalized(@"admin")
							text:customTitle action:TGLocalized(@"Done") inView:weakEditor.view
							onSubmit:^(NSString *text){
						customTitle = text ?: @"";
						rebuild();
					}];
				}),
			])];
		NSMutableArray *more = [NSMutableArray array];
		if (owner && isAdmin && !channel)
			[more addObject:TGActionRow(TGLocalized(@"Transfer Group Ownership"), ^{
				[self runAction:@"Transfer Group Ownership" onUser:userId named:name inChat:chatId
						from:weakEditor onChanged:onChanged];
			})];
		if (isAdmin)
			[more addObject:TGRedRow(TGLocalized(@"Dismiss Admin"), ^{
				[[TGGroupStore shared] setMember:userId inChat:chatId status:@"member" completion:^(BOOL ok){
					if (!ok) {
						[TGAlertSheet showMessage:TGLocalized(@"An error occurred.")
								title:TGLocalized(@"Dismiss Admin") inView:weakEditor.view];
						return;
					}
					if (onChanged) onChanged();
					[weakEditor.navigationController popViewControllerAnimated:YES];
				}];
			})];
		if (more.count)
			[sections addObject:TGSection(nil, nil, more)];
		[sections addObject:TGSection(nil, nil, @[
			TGActionRow(TGLocalized(@"Save"), ^{
				[[TGGroupStore shared] setAdminRights:rights customTitle:customTitle forUser:userId inChat:chatId
						completion:^(BOOL ok, NSString *error){
					if (!ok) {
						[TGAlertSheet showMessage:(error ?: TGLocalized(@"An error occurred."))
								title:TGLocalized(@"Admin Rights") inView:weakEditor.view];
						return;
					}
					if (onChanged) onChanged();
					[weakEditor.navigationController popViewControllerAnimated:YES];
				}];
			}),
		])];
		page.sections = sections;
		[page reloadRows];
	};
	editor.hidesBottomBarWhenPushed = YES;
	[TGPresent openController:editor from:host];
	rebuild();
}

/// Official ChannelBannedMemberController: what this member may still do and
/// for how long. `defaults` is the group's own permissions, where a member
/// with no restriction yet starts.
+ (void)showRestrictEditorForMember:(NSDictionary *)member
							 inChat:(int64_t)chatId
						   defaults:(NSDictionary *)defaults
							  forum:(BOOL)forum
							   from:(UIViewController *)host
						  onChanged:(void (^)(void))onChanged {
	if (!host)
		return;
	int64_t userId = [member[@"id"] longLongValue];
	NSDictionary *status = [member[@"status"] isKindOfClass:NSDictionary.class] ? member[@"status"] : @{};
	NSDictionary *own = [status[@"permissions"] isKindOfClass:NSDictionary.class] ? status[@"permissions"]
			: ([defaults isKindOfClass:NSDictionary.class] ? defaults : @{});
	NSMutableDictionary *permissions = [own mutableCopy];
	__block NSInteger duration = 0;
	__block __weak TGRowsViewController *weakPage = nil;
	__block NSArray *(^build)(void) = nil;
	build = ^NSArray *{
		NSMutableArray *rows = [NSMutableArray array];
		for (NSArray *spec in TGGroupPermissionSpecs(forum)) {
			NSString *key = spec[0];
			[rows addObject:TGSwitchRow(TGLocalized(spec[1]), [permissions[key] boolValue], ^(BOOL on){
				permissions[key] = @(on);
			})];
		}
		NSArray *durations = TGRestrictDurations();
		return @[
			TGSection(TGLocalized(@"WHAT CAN THIS MEMBER DO?"), nil, rows),
			TGSection(nil, nil, @[TGOpenRow(TGLocalized(@"Duration"), TGLocalized(TGRestrictDurationLabel(duration)), ^{
				NSMutableArray *titles = [NSMutableArray array];
				for (NSNumber *d in durations)
					[titles addObject:TGLocalized(TGRestrictDurationLabel(d.integerValue))];
				[TGPresent showMenuTitles:titles destructiveIndex:-1 fromView:nil onController:weakPage
						onChoice:^(NSInteger index){
					duration = [durations[(NSUInteger)index] integerValue];
					weakPage.sections = build();
					[weakPage reloadRows];
				}];
			})]),
			TGSection(nil, nil, @[TGActionRow(TGLocalized(@"Save Changes"), ^{
				int32_t until = duration ? (int32_t)([[NSDate date] timeIntervalSince1970] + duration) : 0;
				[[TGGroupStore shared] restrictMember:userId inChat:chatId permissions:permissions until:until
						completion:^(BOOL ok, NSString *error){
					if (!ok) {
						[TGAlertSheet showMessage:error.length ? error : TGLocalized(@"An error occurred.")
								title:TGLocalized(@"Exception") inView:weakPage.view];
						return;
					}
					[weakPage.navigationController popViewControllerAnimated:YES];
					if (onChanged) onChanged();
				}];
			})]),
		];
	};
	TGRowsViewController *page = [[TGRowsViewController alloc] init];
	page.title = TGLocalized(@"Exception");
	page.hidesBottomBarWhenPushed = YES;
	page.sections = build();
	weakPage = page;
	[TGPresent openController:page from:host];
}

@end
