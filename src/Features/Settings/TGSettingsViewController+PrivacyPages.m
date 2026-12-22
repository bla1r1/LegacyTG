//
// TGSettingsViewController+PrivacyPages.m
// Settings pages for notifications, privacy, security, and blocked users.
//
#import "TGSettingsViewControllerInternal.h"
#import "TGLocalization.h"
#import "TGAlertSheet.h"
#import "TGPasscode.h"
#import "TGPasscodeViewController.h"
#import "TGURLSafety.h"
#import "TGCloseFriendsViewController.h"
#import "TGSessionsViewController.h"
#import "TGChatViewController.h"
#import "TGListViewController.h"
#import "TGAdminRightsViewController.h"
#import "TGNotificationCategoryViewController.h"
#import "TGUserPickerViewController.h"
#import "TGUpdateStore.h"
#import "TGAccountStore.h"
#import "TGMessageStore.h"
#import "TGProfileStore.h"
#import "TGSessionsStore.h"
#import "TGTweakLink.h"
#import "TGSettingsStore.h"
#import "TGUIFormat.h"
#import "TGSettingsPageModels.h"
#import "TGPresent.h"
#import "TGPageViewController.h"
#import "TGProfileViewController.h"
#import "TGInAppAlert.h"
#import "TGReactionNotificationsViewController.h"


/// Subscription flags are not exclusive: a canceled subscription can also
/// carry a failed payment. The row names the one that changes what to do.
@implementation TGSettingsViewController (PrivacyPages)

static NSString *TGNotificationWhen(NSNumber *stamp) {
	double date = [stamp isKindOfClass:NSNumber.class] ? stamp.doubleValue : 0;
	return TGAppDate(date, NSDateFormatterShortStyle, NSDateFormatterShortStyle) ?: @"";
}

- (NSArray *)notificationSections {
	__weak typeof(self) weakSelf = self;
	NSArray *scopes = @[@"private", @"groups", @"channels"];
	NSArray *titles = @[@"Private Chats", @"Groups", @"Channels"];

	NSMutableArray *show = [NSMutableArray array];
	for (NSUInteger i = 0; i < scopes.count; i++){
		NSString *scope = scopes[i];
		NSNumber *known = weakSelf.muted[scope];
		BOOL on = ![known boolValue];
		// Official's category row is a disclosure with the scope's On/Off
		// value; the switch and the per-chat exceptions live on the page.
		[show addObject:TGOpenRow(titles[i],
				known ? (on ? @"On" : @"Off") : nil, ^{
			TGNotificationCategoryViewController *category =
					[[TGNotificationCategoryViewController alloc]
							initWithScope:scope title:titles[i]];
			category.hidesBottomBarWhenPushed = YES;
			[weakSelf.navigationController pushViewController:category animated:YES];
		})];
	}

	// Official's category list ends with Reactions: which sources ring, on
	// its own page.
	NSDictionary *reactionSettings = [TGSettingsStore shared].reactionNotificationSettings ?: @{};
	NSString *reactionSources = TGReactionSourcesSummary(reactionSettings);
	[show addObject:TGSubtitleOpenRow(@"Reactions",
			reactionSources.length ? reactionSources : TGLocalized(@"Off"), ^{
		TGReactionNotificationsViewController *page = [[TGReactionNotificationsViewController alloc] init];
		page.hidesBottomBarWhenPushed = YES;
		[weakSelf.navigationController pushViewController:page animated:YES];
	})];

	// The in-app switches live on the device, as official keeps them.
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	TGInAppAlert inApp = TGInAppAlertFromDefaults(defaults);
	void (^setFlag)(NSString *, BOOL) = ^(NSString *key, BOOL on){
		[defaults setBool:on forKey:key];
		[defaults synchronize];
		[weakSelf rebuild];
	};
	BOOL showNames = TGInAppAlertFlag(defaults, @"TGNotificationShowNames", YES);
	NSArray *inAppRows = @[
		TGSwitchRow(@"In-App Sounds", inApp.sound, ^(BOOL on){ setFlag(TGInAppSoundsKey, on); }),
		TGSwitchRow(@"In-App Vibrate", inApp.vibrate, ^(BOOL on){ setFlag(TGInAppVibrateKey, on); }),
		TGSwitchRow(@"In-App Preview", inApp.banner, ^(BOOL on){ setFlag(TGInAppPreviewKey, on); }),
	];
	NSArray *lockRows = @[
		TGSwitchRow(@"Names on lock-screen", showNames, ^(BOOL on){
			setFlag(@"TGNotificationShowNames", on);
		}),
	];

	// Reactions are their own settings record in TDLib, not a scope. The
	// switch writes one field of it; the default and the recent list are the
	// two things the reaction bar reads before it draws.
	NSString *defaultEmoji = [TGMessageStore shared].defaultReactionEmoji ?: @"\U0001F44D";
	NSArray *reactionRows = @[
		TGOpenRow(@"Quick Reaction", defaultEmoji, ^{
			TGPageTemplate *tpl = [TGPageTemplate templateWithKind:TGPageKindSettings];
			tpl.title = TGLocalized(@"Quick Reaction");
			TGPageViewController *page = [[TGPageViewController alloc] initWithTemplate:tpl];
			page.hidesBottomBarWhenPushed = YES;
			__weak TGPageViewController *weakPage = page;
			__block NSString *current = defaultEmoji;
			__block void (^reloadPicker)(void) = nil;
			reloadPicker = ^{
				TGPageViewController *p = weakPage;
				if (!p) return;
				NSMutableArray *picks = [NSMutableArray array];
				for (NSString *emoji in [TGReactionPicker defaultReactions]){
					[picks addObject:TGCheckRow(emoji, nil, [emoji isEqualToString:current], ^{
						current = emoji;
						reloadPicker();
						[[TGMessageStore shared] setDefaultReactionEmoji:emoji completion:^(BOOL ok){
							if (!ok)
								[TGAlertSheet showMessage:@"An error occurred."
													 title:@"Reactions" inView:p.view];
							[weakSelf loadForPage];
						}];
					})];
				}
				p.sections = @[
					TGSection(TGLocalized(@"CURRENT REACTION"),
							TGLocalized(@"Double-tap any message to quickly react with this emoji."),
							@[TGSubtitleRow(current, TGLocalized(@"Quick Reaction"), nil)]),
					TGSection(TGLocalized(@"CHOOSE REACTION"), nil, picks),
				];
				[p.tableView reloadData];
			};
			reloadPicker();
			[weakSelf.navigationController pushViewController:page animated:YES];
		}),
		TGRedRow(@"Clear Recent Emoji", ^{
			[TGAlertSheet showConfirm:nil
								title:@"Clear Recent Emoji"
							   action:@"Clear"
						  destructive:YES
							   inView:weakSelf.view
							onConfirm:^{
				[[TGSettingsStore shared] clearRecentReactionsWithCompletion:^(BOOL ok){
					if (ok)
						[TGAlertSheet showMessage:@"Done"
											 title:@"Reactions"
											inView:weakSelf.view];
				}];
			}];
		}),
	];

	NSArray *keepAliveRows = @[
		TGSwitchRow(@"Background Connection", [TGSettingsStore shared].keepAliveEnabled, ^(BOOL on){
			[TGSettingsStore shared].keepAliveEnabled = on;
			if (on) {
				UIApplication *app = [UIApplication sharedApplication];
				if ([app respondsToSelector:@selector(registerUserNotificationSettings:)]) {
					UIUserNotificationType types = UIUserNotificationTypeAlert | UIUserNotificationTypeBadge | UIUserNotificationTypeSound;
					UIUserNotificationSettings *settings = [UIUserNotificationSettings settingsForTypes:types categories:nil];
					[app registerUserNotificationSettings:settings];
				}
			}
			[weakSelf rebuild];
		}),
	];

	NSUInteger activeGroups = [TGSettingsStore shared].activeNotificationGroups.count;
	(void)activeGroups;

	BOOL permissionDenied = NO;
	UIApplication *app = [UIApplication sharedApplication];
	if ([app respondsToSelector:@selector(currentUserNotificationSettings)]){
		UIUserNotificationSettings *s = [app currentUserNotificationSettings];
		permissionDenied = (s && s.types == UIUserNotificationTypeNone);
	} else if ([app respondsToSelector:@selector(enabledRemoteNotificationTypes)]){
		permissionDenied = ([app enabledRemoteNotificationTypes] == 0);
	}

	NSMutableArray *sections = [NSMutableArray array];
	if (permissionDenied){
		[sections addObject:TGSection(nil, nil, @[
			TGRow(TGKindPlain, @"Notifications are disabled in iOS Settings. Turn them on to receive alerts.")
		])];
	}
	[sections addObject:TGSection(@"MESSAGE NOTIFICATIONS", nil, show)];
	[sections addObject:TGSection(@"IN-APP NOTIFICATIONS", nil, inAppRows)];
	[sections addObject:TGSection(nil,
			@"Display names in notifications when the device is locked.", lockRows)];

	BOOL includeMuted = [[NSUserDefaults standardUserDefaults] boolForKey:@"TGNotificationBadgeIncludeMuted"];
	BOOL countMessages = [[NSUserDefaults standardUserDefaults] objectForKey:@"TGNotificationBadgeCountMessages"]
			? [[NSUserDefaults standardUserDefaults] boolForKey:@"TGNotificationBadgeCountMessages"] : YES;

	NSArray *badgeRows = @[
		TGSwitchRow(@"Include Muted Chats", includeMuted, ^(BOOL on){
			[[NSUserDefaults standardUserDefaults] setBool:on forKey:@"TGNotificationBadgeIncludeMuted"];
			[[NSUserDefaults standardUserDefaults] synchronize];
			[weakSelf rebuild];
		}),
		TGSwitchRow(@"Count Unread Messages", countMessages, ^(BOOL on){
			[[NSUserDefaults standardUserDefaults] setBool:on forKey:@"TGNotificationBadgeCountMessages"];
			[[NSUserDefaults standardUserDefaults] synchronize];
			[weakSelf rebuild];
		}),
	];
	[sections addObject:TGSection(@"BADGE ICON",
			@"Turn this off to count unread chats instead of messages.",
			badgeRows)];
	[sections addObject:TGSection(nil,
			@"Receive push notifications when one of your contacts becomes available on Telegram.",
			@[TGSwitchRow(@"New Contacts", weakSelf.contactJoined ? weakSelf.contactJoined.boolValue : YES,
					^(BOOL on){
		weakSelf.contactJoined = @(on);
		[[TGSettingsStore shared] setContactJoinedNotifications:on];
		[weakSelf rebuild];
	})])];
	[sections addObject:TGSection(@"REACTIONS", nil, reactionRows)];
	[sections addObject:TGSection(@"BACKGROUND NOTIFICATIONS",
			@"Keeps a minimal connection in background for notifications without APNs certificate.",
			keepAliveRows)];

	// Without the tweak in SpringBoard the switch would do nothing.
	if ([TGTweakLink shared].installed)
		[sections addObject:TGSection(@"INCOMING CALLS",
				@"The LegacyTG Calls tweak keeps the app connected and shows calls over the lock screen and other apps.",
				@[TGSwitchRow(@"Full-Screen Calls", [TGSettingsStore shared].tweakCallsEnabled, ^(BOOL on){
			[TGSettingsStore shared].tweakCallsEnabled = on;
			[[TGTweakLink shared] announce:on];
		})])];

	[sections addObject:TGSection(nil,
			@"Undo all custom notification settings for all your contacts and groups.",
			@[
		TGRedRow(@"Reset All Notifications", ^{
		[TGAlertSheet showConfirm:@"Are you sure you want to reset all notification settings to default?"
							title:@"Reset All Notifications"
						   action:@"Reset"
					  destructive:YES
						   inView:weakSelf.view
						onConfirm:^{
			[[TGSettingsStore shared] resetAllNotificationSettings];
			[weakSelf loadForPage];
		}];
	})])];

	return sections;
}

- (NSArray *)soundSections {
	__weak typeof(self) weakSelf = self;
	NSMutableArray *rows = [NSMutableArray array];
	for (NSDictionary *sound in self.savedSounds){
		NSString *when = TGNotificationWhen(sound[@"date"]);
		NSString *detail = [NSString stringWithFormat:@"%ld s%@%@",
				(long)[sound[@"duration"] integerValue],
				when.length ? @" · " : @"", when];
		[rows addObject:TGTapRow(TGSoundName(sound), detail, ^{
			[weakSelf showSavedSound:sound];
		})];
	}
	// Official has one cloud section: the installed tones, then the upload
	// row, then the sentence on how a tone gets here; no "Empty" row when
	// there are none. Adding a bundled sample or reading the sandbox's
	// Documents folder are developer tools, not a user's upload path.
	[rows addObject:TGAddRow(@"Upload Sound", ^{
		[weakSelf addSoundFromDocuments];
	})];

#if TG_DEV
	[rows addObject:TGActionRow(@"Add Bundled Sample", ^{
		[weakSelf addSoundFromBundle];
	})];
	[rows addObject:TGActionRow(@"Add MP3 from Documents", ^{
		[weakSelf addSoundFromDocuments];
	})];
#endif

	return @[
		TGSection(@"Telegram Tones",
				@"Press and hold a short voice note or mp3 file in any chat and select \"Save for Notifications\". It will appear here.",
				rows),
	];
}

- (void)addSoundFromBundle {
	NSString *path = [[NSBundle mainBundle] pathForResource:@"notification-sample"
													 ofType:@"mp3"];
	if (!path.length){
		[TGAlertSheet showMessage:@"An error occurred."
							 title:@"Sound" inView:self.view];
		return;
	}
	[self addSavedSoundAtPath:path];
}

/// The only picker this OS gives a sandboxed app is its own Documents folder,
/// which iTunes file sharing exposes. MP3 only, because that is the format
/// addSavedNotificationSound accepts.
- (void)addSoundFromDocuments {
	NSString *documents = [NSSearchPathForDirectoriesInDomains(
			NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
	NSArray *entries = [[NSFileManager defaultManager]
			contentsOfDirectoryAtPath:documents error:nil];
	NSMutableArray *names = [NSMutableArray array];
	for (NSString *entry in entries){
		if (![[entry pathExtension].lowercaseString isEqualToString:@"mp3"])
			continue;
		[names addObject:entry];
	}
	if (!names.count){
		[TGAlertSheet showMessage:@"An error occurred."
							 title:@"Sound" inView:self.view];
		return;
	}
	__weak typeof(self) weakSelf = self;
	if (names.count == 1){
		[self addSavedSoundAtPath:[documents stringByAppendingPathComponent:names[0]]];
		return;
	}
	[TGAlertSheet showChoices:names
						title:@"Upload Sound"
			 destructiveIndex:-1
					   inView:self.view
					 onChoice:^(NSInteger index){
		if (index < 0 || index >= (NSInteger)names.count)
			return;
		[weakSelf addSavedSoundAtPath:
				[documents stringByAppendingPathComponent:names[(NSUInteger)index]]];
	}];
}

- (void)addSavedSoundAtPath:(NSString *)path {
	__weak typeof(self) weakSelf = self;
	[[TGSettingsStore shared] addSavedNotificationSoundAtPath:path
											completion:^(NSDictionary *sound,
														 NSString *error){
		if (error || !sound){
			[TGAlertSheet showMessage:(error ?: @"An error occurred.")
								 title:@"Sound" inView:weakSelf.view];
			return;
		}
		[TGAlertSheet showMessage:@"Sound Added"
							 title:@"Sound" inView:weakSelf.view];
		[weakSelf loadForPage];
	}];
}

- (void)showSavedSound:(NSDictionary *)sound {
	__weak typeof(self) weakSelf = self;
	NSString *name = TGSoundName(sound);
	[TGPresent showMenuTitles:@[@"Sound", @"Remove"] destructiveIndex:1
			fromView:nil onController:self onChoice:^(NSInteger index){
		if (index == 1){
			[weakSelf removeSavedSound:sound];
			return;
		}
		[[TGSettingsStore shared] savedNotificationSound:[sound[@"id"] longLongValue]
									   completion:^(NSDictionary *fresh){
			if (!fresh){
				[TGAlertSheet showMessage:@"An error occurred."
									 title:@"Sound" inView:weakSelf.view];
				[weakSelf loadForPage];
				return;
			}
			NSString *when = TGNotificationWhen(fresh[@"date"]);
			NSMutableString *detail = [NSMutableString stringWithFormat:
					@"%@\n%ld s\n%@\n%@",
					TGSoundName(fresh),
					(long)[fresh[@"duration"] integerValue],
					when.length ? when : @"—",
					TGBytes([fresh[@"size"] longLongValue])];
			if ([fresh[@"data"] length])
				[detail appendFormat:@"\n%@", fresh[@"data"]];
			[TGAlertSheet showMessage:detail title:@"Sound"
									inView:weakSelf.view];
		}];
	}];
}

- (void)removeSavedSound:(NSDictionary *)sound {
	__weak typeof(self) weakSelf = self;
	NSString *name = TGSoundName(sound);
	[TGAlertSheet showConfirm:nil
						title:name
					   action:@"Remove"
				 destructive:YES
					   inView:self.view
					onConfirm:^{
		[[TGSettingsStore shared] removeSavedNotificationSound:[sound[@"id"] longLongValue]
										   completion:^(BOOL ok, NSString *error){
			if (!ok){
				[TGAlertSheet showMessage:(error ?: @"An error occurred.")
									 title:@"Sound" inView:weakSelf.view];
				return;
			}
			[TGAlertSheet showMessage:@"Done"
								 title:@"Sound" inView:weakSelf.view];
			[weakSelf loadForPage];
		}];
	}];
}

- (NSArray *)activeNotificationSections {
	NSArray *groups = [TGSettingsStore shared].activeNotificationGroups;
	if (!groups.count)
		return @[];   // emptySentenceForPage says None in the middle

	__weak typeof(self) weakSelf = self;
	NSMutableArray *sections = [NSMutableArray array];
	for (NSDictionary *group in groups){
		NSMutableArray *rows = [NSMutableArray array];
		for (NSDictionary *notification in group[@"notifications"]){
			NSString *when = TGNotificationWhen(notification[@"date"]);
			NSString *silent = [notification[@"isSilent"] boolValue]
					? @" · Silent" : @"";
			NSString *detail = [NSString stringWithFormat:@"%@%@",
					when.length ? when : @"—", silent];
			[rows addObject:TGTapRow(notification[@"text"] ?: @"Notifications",
					detail, ^{
				[weakSelf removeNotificationRow:notification inGroup:group];
			})];
		}
		if (!rows.count)
			[rows addObject:TGRow(TGKindPlain, @"Empty")];
		[rows addObject:TGRedRow(@"Remove", ^{
			[weakSelf removeNotificationGroup:group];
		})];

		NSString *chat = group[@"chatTitle"];
		NSString *header = chat.length ? chat
				: [NSString stringWithFormat:@"Group %@", group[@"id"] ?: @(0)];
		NSString *footer = [NSString stringWithFormat:@"%ld · %@",
				(long)[group[@"totalCount"] integerValue],
				TGNotificationGroupLabel(group[@"type"])];
		[sections addObject:TGSection(header, footer, rows)];
	}
	return sections;
}

- (void)removeNotificationRow:(NSDictionary *)notification
					  inGroup:(NSDictionary *)group {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:nil
						title:notification[@"text"] ?: @"Notifications"
					   action:@"Remove"
				 destructive:YES
					   inView:self.view
					onConfirm:^{
		[[TGSettingsStore shared] removeNotification:[notification[@"id"] intValue]
									  inGroup:[group[@"id"] intValue]
								   completion:^(BOOL ok, NSString *error){
			if (!ok){
				[TGAlertSheet showMessage:(error ?: @"An error occurred.")
									 title:@"Notifications"
									inView:weakSelf.view];
				return;
			}
			[weakSelf rebuild];
		}];
	}];
}

- (void)removeNotificationGroup:(NSDictionary *)group {
	int32_t maxId = 0;
	for (NSDictionary *notification in group[@"notifications"])
		maxId = MAX(maxId, [notification[@"id"] intValue]);
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:nil
						title:group[@"chatTitle"] ?: @"Notifications"
					   action:@"Remove"
				 destructive:YES
					   inView:self.view
					onConfirm:^{
		[[TGSettingsStore shared] removeNotificationGroup:[group[@"id"] intValue]
								maxNotificationId:maxId
									   completion:^(BOOL ok, NSString *error){
			if (!ok){
				[TGAlertSheet showMessage:(error ?: @"An error occurred.")
									 title:@"Notifications"
									inView:weakSelf.view];
				return;
			}
			[weakSelf rebuild];
		}];
	}];
}

- (NSArray *)privacySections {
	__weak typeof(self) weakSelf = self;

	NSMutableArray *rules = [NSMutableArray array];
	NSArray *settings = [TGSettingsViewController privacySettings];
	for (NSUInteger i = 0; i < settings.count; i++){
		NSString *setting = settings[i];
		NSUInteger index = i;
		[rules addObject:TGTapRow([TGSettingsViewController privacyTitles][index],
				TGPrivacyLabel(weakSelf.privacy[setting]), ^{
			[weakSelf askPrivacyRuleAtIndex:index];
		})];
	}

	NSString *passwordDetail = !weakSelf.passwordKnown ? @"Loading..."
			: (weakSelf.hasPassword ? @"On" : @"Off");

	NSInteger ttl = weakSelf.accountTtl;
	NSString *deleteLabel = TGSettingsAccountTtlLabel(ttl, weakSelf.accountTtlLoaded);

	NSString *autoDeleteLabel;
	NSInteger autoTtl = weakSelf.autoDeleteDefault;
	if (autoTtl < 0)            autoDeleteLabel = @"Loading...";
	else if (autoTtl == 0)      autoDeleteLabel = @"Off";
	else if (autoTtl == 86400)  autoDeleteLabel = @"1 day";
	else if (autoTtl == 604800) autoDeleteLabel = @"1 week";
	else if (autoTtl == 2592000) autoDeleteLabel =
			TGLocalizedPluralValue(@"%@ month", @"%@ months", @"1", 1);
	else                        autoDeleteLabel = TGLocalizedPluralValue(
			@"%@ day", @"%@ days",
			[NSString stringWithFormat:@"%ld", (long)(autoTtl / 86400)],
			autoTtl / 86400);

	// Official keeps one list: the general security rows, Auto-Delete, the
	// login email, then the privacy rules. The extra chat tools and cards
	// belonged to other screens and are not repeated here.
	return @[
		TGSection(nil,
			@"Automatically delete messages for everyone after a period of time in all new chats you start.",
			@[
			TGIconTapOpenRow(@"Blocked Users",
					(weakSelf.blocked.count ? [NSString stringWithFormat:@"%lu", (unsigned long)weakSelf.blocked.count] : nil),
					@"close", TGIconTileCoral(), ^{
				[weakSelf openPage:TGSettingsPageBlocked];
			}),
			TGIconTapOpenRow(@"Passcode Lock", [TGPasscode hasPasscode] ? @"On" : @"Off",
					@"privacy", TGIconTileSky(), ^{
				[weakSelf openPage:TGSettingsPagePasscode];
			}),
			TGIconTapRow(@"Two-Step Verification", passwordDetail,
					@"privacy", TGIconTileGrey(), ^{
				[weakSelf showTwoStepState];
			}),
			TGIconTapRow(@"Auto-Delete Messages", autoDeleteLabel,
					@"archive", TGIconTileGrey(), ^{
				[TGAlertSheet showChoices:@[@"Off", @"1 day", @"1 week",
						TGLocalizedPluralValue(@"%@ month", @"%@ months", @"1", 1),
						TGLocalized(@"Set Custom Time")]
									title:@"Auto-Delete Messages"
						 destructiveIndex:-1
								   inView:weakSelf.view
								 onChoice:^(NSInteger index){
					if (index == 4){
						[TGAlertSheet showInput:TGLocalized(@"Set Custom Time")
										message:TGLocalized(@"Enter number of days (1–365)")
									placeholder:@"7" text:nil action:TGLocalized(@"Save")
										 inView:weakSelf.view onSubmit:^(NSString *text){
							NSInteger custom = TGSettingsAutoDeleteSecondsForDays(text);
							if (custom <= 0){
								[TGAlertSheet showMessage:TGLocalized(@"Please enter a number between 1 and 365.")
													title:TGLocalized(@"Auto-Delete Messages")
												   inView:weakSelf.view];
								return;
							}
							[[TGSettingsStore shared] setDefaultMessageAutoDeleteTime:custom];
							weakSelf.autoDeleteDefault = custom;
							[weakSelf rebuild];
						}];
						return;
					}
					static const NSInteger seconds[4] = {0, 86400, 604800, 2592000};
					[[TGSettingsStore shared] setDefaultMessageAutoDeleteTime:seconds[index]];
					weakSelf.autoDeleteDefault = seconds[index];
					[weakSelf rebuild];
				}];
			}),
		]),

		TGSection(nil,
			@"You will receive Telegram login codes via email and not SMS. Please enter an email address to which you have access.",
			@[
			TGIconTapRow(@"Login Email",
					([weakSelf.passwordState[@"loginEmail"] length] ? weakSelf.passwordState[@"loginEmail"] : nil),
					@"chat", TGIconTileSky(), ^{
				[weakSelf showLoginEmailFlow];
			}),
		]),

		TGSection(@"PRIVACY",
			@"You can restrict which users are allowed to add you to groups and channels.",
			[rules arrayByAddingObjectsFromArray:@[
				TGOpenRow(TGLocalized(@"Messages"),
						TGSettingsNewChatPrivacyLabel(weakSelf.incomingChatPrivacy), ^{
					[weakSelf openMessagesPrivacyPage];
				}),
				TGOpenRow(TGLocalized(@"Close Birthdays"),
						(weakSelf.closeBirthdayRows.count
								? [NSString stringWithFormat:@"%lu", (unsigned long)weakSelf.closeBirthdayRows.count]
								: nil), ^{
					[weakSelf showCloseBirthdaysList];
				}),
			]]),

		TGSection(nil,
			@"Automatically archive and mute new chats, groups and channels from non-contacts.",
			@[
			// Official's auto-archive row is a switch, and its section has
			// no icon tile.
			TGSwitchRow(@"Automatically Archive",
					[[TGSettingsStore shared].archiveSettings[@"archive_and_mute_new_chats_from_unknown_users"] boolValue],
					^(BOOL on){
				NSDictionary *settings = [TGSettingsStore shared].archiveSettings ?: @{};
				[[TGSettingsStore shared] setArchiveSettingsArchiveAndMute:on
												keepUnmutedArchived:
						[settings[@"keep_unmuted_chats_archived"] boolValue]
											  keepFolderChatsArchived:
						[settings[@"keep_chats_from_folders_archived"] boolValue]];
				[weakSelf rebuild];
			}),
		]),

		TGSection(@"AUTOMATICALLY DELETE MY ACCOUNT",
			@"If you do not come online at least once within this period, your account will be deleted along with all messages and contacts.",
			@[
			TGOpenRow(@"If Away For", deleteLabel, ^{
				NSArray *choices = @[
						TGLocalizedPluralValue(@"%@ month", @"%@ months", @"1", 1),
						TGLocalizedPluralValue(@"%@ month", @"%@ months", @"3", 3),
						TGLocalizedPluralValue(@"%@ month", @"%@ months", @"6", 6),
						TGLocalizedPluralValue(@"%@ month", @"%@ months", @"12", 12),
						TGLocalizedPluralValue(@"%@ month", @"%@ months", @"18", 18),
						TGLocalizedPluralValue(@"%@ month", @"%@ months", @"24", 24),
						@"Delete My Account"];
				[TGAlertSheet showChoices:choices
									title:@"If Away For"
						 destructiveIndex:6
								   inView:weakSelf.view
								 onChoice:^(NSInteger index){
					if (index == 6){
						[weakSelf askDeleteAccountNow];
						return;
					}
					static const NSInteger months[6] = {1, 3, 6, 12, 18, 24};
					NSInteger days = TGSettingsAccountTtlDaysForMonths(months[index]);
					[[TGSettingsStore shared] setAccountTtlDays:days];
					weakSelf.accountTtl = days;
					[weakSelf rebuild];
				}];
			}),
		]),

		TGSection(nil,
			@"Manage synced contacts, payment info, cloud drafts and secret-chat link previews.",
			@[
			TGOpenRow(@"Data Settings", nil, ^{
				[weakSelf openPrivacyDataSettings];
			}),
		]),

		// The update check sends this to our bot; nothing else is shared.
		// "Share Statistics" is the pack's short label; the sentence that
		// explains what is sent stays in the footer, where it has the width.
		TGSection(nil,
			TGLocalized(@"Send anonymous usage statistics. The update check sends the app "
			@"version, iOS version, device model, device tier, jailbreak yes/no "
			@"and language. The bot stores a salted hash of your account id, "
			@"never the id itself. Turning this off sends stats=0 and update "
			@"checks still work."),
			@[
			TGSwitchRow(@"Share Statistics",
					[TGUpdateStore usageStatisticsEnabled], ^(BOOL on){
				[TGUpdateStore setUsageStatisticsEnabled:on];
				[weakSelf rebuild];
			}),
		]),
	];
}

- (NSArray *)blockedSections {
	__weak typeof(self) weakSelf = self;
	// The official list has Edit only when there is something to edit.
	self.navigationItem.rightBarButtonItem = self.blocked.count
			? self.editButtonItem : nil;
	// BlockedPeersController: Block User... first, then the people; the
	// sentence on what blocking does is the footer.
	NSMutableArray *rows = [NSMutableArray array];
	[rows addObject:TGAddRow(@"Block User...", ^{ [weakSelf pickUserToBlock]; })];
	for (NSDictionary *user in self.blocked){
		int64_t userId = [user[@"id"] longLongValue];
		// The shared person row: the photo through the peer store, the name
		// as the account has it (not a pack key).
		NSMutableDictionary *row = TGPeerRow(@(userId), user[@"name"] ?: @"", nil, ^{
			TGProfileViewController *profile = [[TGProfileViewController alloc]
					initWithChatId:userId userId:userId
							 title:user[@"name"] ?: @"Profile"];
			profile.hidesBottomBarWhenPushed = YES;
			[weakSelf.navigationController pushViewController:profile animated:YES];
		});
		if (userId > 0)
			row[TGRowAvatarUser] = @YES;
		[rows addObject:row];
	}
	return @[TGSection(nil,
			@"Blocked users can't send you messages or add you to groups. They will not see your profile pictures, online and last seen status.",
			rows)];
}

- (void)pickUserToBlock {
	TGUserPickerViewController *picker = [[TGUserPickerViewController alloc]
			initWithSelectedUserIds:[NSSet set] title:TGLocalized(@"Block User")];
	__weak typeof(self) weakSelf = self;
	picker.onDone = ^(NSSet *chosenIds){
		__block NSUInteger left = chosenIds.count;
		for (NSNumber *userId in chosenIds)
			[[TGAccountStore shared] setUser:userId.longLongValue blocked:YES
								  completion:^(BOOL ok){
				(void)ok;
				if (--left == 0)
					[weakSelf loadForPage];
			}];
	};
	picker.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:picker animated:YES];
}

/// The add row is row 0; the people follow it, and only they can be swiped.
static NSInteger TGBlockedPersonIndex(NSIndexPath *indexPath) {
	return indexPath.row - 1;
}

- (BOOL)canEditBlockedRowAtIndexPath:(NSIndexPath *)indexPath {
	NSInteger person = TGBlockedPersonIndex(indexPath);
	return person >= 0 && person < (NSInteger)self.blocked.count;
}

- (void)commitBlockedEditingStyle:(UITableViewCellEditingStyle)editingStyle
				forRowAtIndexPath:(NSIndexPath *)indexPath
					  inTableView:(UITableView *)tableView {
	if (editingStyle != UITableViewCellEditingStyleDelete ||
			![self canEditBlockedRowAtIndexPath:indexPath])
		return;
	NSDictionary *user = self.blocked[(NSUInteger)TGBlockedPersonIndex(indexPath)];
	[[TGAccountStore shared] setUser:[user[@"id"] longLongValue] blocked:NO];
	NSMutableArray *rest = [self.blocked mutableCopy];
	[rest removeObject:user];
	self.blocked = rest;
	[tableView deleteRowsAtIndexPaths:@[indexPath]
					 withRowAnimation:UITableViewRowAnimationFade];
	if (!self.blocked.count)
		[self rebuild];
}


/// The freeze record is four fields and a date each. The row says whether it
/// is on; the sheet says until when and where the appeal goes, and offers the
/// link the update named rather than only printing it.
- (void)showFreezeState {
	NSDictionary *state = [TGAccountStore shared].freezeState;
	if (![state isKindOfClass:NSDictionary.class]){
		[TGAlertSheet showMessage:@"Empty"
							title:@"Your Account is Frozen" inView:self.view];
		return;
	}
	NSString *appeal = state[@"appeal_link"];
	NSString *details = TGFreezeDetail(state);
	__weak typeof(self) weakSelf = self;
	if (!appeal.length){
		[TGAlertSheet showMessage:details title:@"Your Account is Frozen" inView:self.view];
		return;
	}
	[TGAlertSheet showChoices:@[@"Open Link"]
						title:@"Your Account is Frozen"
					  message:details
			 destructiveIndex:-1
					   inView:self.view
					 onChoice:^(NSInteger index){
		[weakSelf openURL:appeal];
	}];
}

- (void)showSubscriptionState {
	NSDictionary *record = [[TGAccountStore shared] subscriptionForUserId:
			[[TGProfileStore shared].me[@"id"] longLongValue]];
	if (![record isKindOfClass:NSDictionary.class]){
		[TGAlertSheet showMessage:@"Empty"
							title:@"Subscription" inView:self.view];
		return;
	}
	[TGAlertSheet showMessage:TGSubscriptionDetail(record)
						title:@"Subscription" inView:self.view];
}

/// The age gate names the country and the bot that answers it. Opening the
/// bot is the action the protocol names; there is no td_api call that solves
/// it on the app's behalf.
- (void)showAgeVerificationState {
	NSDictionary *parameters = [TGAccountStore shared].ageVerificationParameters;
	if (![parameters isKindOfClass:NSDictionary.class]){
		[TGAlertSheet showMessage:@"Empty"
							title:@"Age Verification" inView:self.view];
		return;
	}
	NSString *bot = parameters[@"verification_bot_username"];
	NSString *details = TGAgeVerificationDetail(parameters);
	__weak typeof(self) weakSelf = self;
	if (!bot.length){
		[TGAlertSheet showMessage:details title:@"Age Verification" inView:self.view];
		return;
	}
	[TGAlertSheet showChoices:@[[NSString stringWithFormat:@"@%@", bot]]
						title:@"Age Verification"
					  message:details
			 destructiveIndex:-1
					   inView:self.view
					 onChoice:^(NSInteger index){
		[weakSelf openURL:[NSString stringWithFormat:@"https://t.me/%@", bot]];
	}];
}

/// A reCAPTCHA cannot be drawn by this client: there is no web view in the
/// app and no td_api call that answers one. The sheet shows the exact request
/// (action, site key, verification id) and can copy the key for an official
/// client, instead of pretending the request was handled.
- (void)showRecaptchaVerification {
	NSDictionary *request = [TGAccountStore shared].recaptchaVerificationRequest;
	if (![request isKindOfClass:NSDictionary.class]){
		[TGAlertSheet showMessage:@"Empty"
							title:@"Verify" inView:self.view];
		return;
	}
	NSString *action = request[@"action"];
	NSString *key = request[@"recaptcha_key_id"];
	NSString *details = [NSString stringWithFormat:
			@"Verification is required to continue. Please complete this check in another Telegram app.\n\n"
			@"Verification id: %lld\nAction: %@\nreCAPTCHA key: %@",
			(long long)[request[@"verification_id"] longLongValue],
			action.length ? action : @"—",
			key.length ? key : @"—"];
	__weak typeof(self) weakSelf = self;
	if (!key.length){
		[TGAlertSheet showMessage:details title:@"Verify" inView:self.view];
		return;
	}
	[TGAlertSheet showChoices:@[@"Copy"]
						title:@"Verify"
					  message:details
			 destructiveIndex:-1
					   inView:self.view
					 onChoice:^(NSInteger index){
		TGCopySensitiveStringToPasteboard(key, 60.0);
		[weakSelf toast:@"Text copied."];
	}];
}

- (void)choosePersonalChat {
	__weak typeof(self) weakSelf = self;
	[[TGSettingsStore shared] suitablePersonalChatsWithCompletion:^(NSArray *chats){
		TGSettingsViewController *me = weakSelf;
		if (!me)
			return;
		if (!chats.count){
			[TGAlertSheet showMessage:@"An error occurred."
								title:@"Chat" inView:me.view];
			return;
		}
		NSMutableArray *titles = [NSMutableArray arrayWithObject:@"None"];
		for (NSDictionary *chat in chats)
			[titles addObject:chat[@"title"] ?: @"Channel"];
		[TGAlertSheet showChoices:titles title:@"Chat"
				destructiveIndex:-1 inView:me.view onChoice:^(NSInteger index){
			int64_t chatId = index == 0 ? 0 : [chats[index - 1][@"id"] longLongValue];
			[[TGSettingsStore shared] setPersonalChat:chatId completion:^(BOOL ok){
				if (!ok){
					[TGAlertSheet showMessage:@"An error occurred."
										title:@"Chat" inView:me.view];
					return;
				}
				me.personalChatId = chatId;
				[NSUserDefaults.standardUserDefaults setObject:@(chatId)
													   forKey:TGAccountStoreDefaultsKey(@"TGPersonalChatId")];
				[me rebuild];
			}];
		}];
	}];
}

- (void)showInactiveGroups {
	__weak typeof(self) weakSelf = self;
	[[TGSettingsStore shared] inactiveSupergroupChatsWithCompletion:^(NSArray *chats){
		TGSettingsViewController *me = weakSelf;
		if (!me)
			return;
		NSMutableArray *rows = [NSMutableArray array];
		for (NSDictionary *chat in chats){
			[rows addObject:@{@"title" : chat[@"title"] ?: @"Group",
							  @"detail" : @"Open",
							  @"opens" : @YES,
							  @"tap" : ^{
				TGChatViewController *vc = [[TGChatViewController alloc] init];
				vc.chatId = [chat[@"id"] longLongValue];
				vc.chatTitle = chat[@"title"];
				vc.isGroup = YES;
				vc.hidesBottomBarWhenPushed = YES;
				[me.navigationController pushViewController:vc animated:YES];
			}}];
		}
		TGListViewController *list = [[TGListViewController alloc] init];
		list.listTitle = @"Groups";
		list.rows = rows;
		list.emptyText = @"Empty";
		list.listFooter = nil;
		list.hidesBottomBarWhenPushed = YES;
		[me.navigationController pushViewController:list animated:YES];
	}];
}

- (void)showPublicChats {
	__weak typeof(self) weakSelf = self;
	[[TGSettingsStore shared] createdPublicChatsOfType:@"username" completion:^(NSArray *chats){
		TGSettingsViewController *me = weakSelf;
		if (!me)
			return;
		[[TGSettingsStore shared] checkCreatedPublicChatsLimitForType:@"username"
				completion:^(BOOL ok, NSString *reason){
			NSMutableArray *rows = [NSMutableArray arrayWithObject:@{
				@"title" : @"Username",
				@"tap" : ^{ [me checkUsernameForChat:@{@"id" : @(0)}]; },
			}];
			for (NSDictionary *chat in chats){
				[rows addObject:@{@"title" : chat[@"title"] ?: @"Channel",
								  @"tap" : ^{ [me checkUsernameForChat:chat]; }}];
			}
			TGListViewController *list = [[TGListViewController alloc] init];
			list.listTitle = @"Public Chats";
			list.rows = rows;
			list.emptyText = @"Empty";
			list.listFooter = ok ? nil : reason;
			list.hidesBottomBarWhenPushed = YES;
			[me.navigationController pushViewController:list animated:YES];
		}];
	}];
}

- (void)checkUsernameForChat:(NSDictionary *)chat {
	__weak typeof(self) weakSelf = self;
	int64_t chatId = [chat[@"id"] longLongValue];
	[TGAlertSheet showInput:@"Username"
					message:nil
				placeholder:@"username" text:nil action:@"Check"
					 inView:self.view onSubmit:^(NSString *username){
		[[TGSettingsStore shared] checkUsername:username forChat:chatId
							  completion:^(NSString *result){
			NSString *say = nil;
			if ([result isEqualToString:@"ok"])
				say = @"Done";
			else if ([result isEqualToString:@"occupied"])
				say = @"Sorry, this username is already taken.";
			else if ([result isEqualToString:@"invalid"])
				say = @"Sorry, this username is invalid.";
			else
				say = @"An error occurred.";
			[TGAlertSheet showMessage:say title:@"Username"
							   inView:weakSelf.view];
		}];
	}];
}

- (void)showCloseBirthdaysList {
	__weak typeof(self) weakSelf = self;
	NSArray *items = self.closeBirthdayRows.count
			? self.closeBirthdayRows : ([[TGProfileStore shared] contactCloseBirthdayUsers] ?: @[]);
	NSMutableArray *rows = [NSMutableArray array];
	for (NSDictionary *entry in items){
		int64_t uid = [entry[@"user_id"] longLongValue];
		NSString *name = uid ? ([[TGMessageStore shared] nameForUserId:uid] ?: TGLocalized(@"Contact")) : TGLocalized(@"Contact");
		NSDictionary *bday = [entry[@"birthdate"] isKindOfClass:NSDictionary.class] ? entry[@"birthdate"] : nil;
		NSString *detail = bday ? [NSString stringWithFormat:@"%02ld.%02ld",
				(long)[bday[@"day"] integerValue], (long)[bday[@"month"] integerValue]] : @"";
		[rows addObject:@{
			@"title" : name,
			@"detail" : detail,
			@"opens" : @YES,
			@"tap" : ^{
				if (!uid) return;
				TGProfileViewController *p = [[TGProfileViewController alloc]
						initWithChatId:uid userId:uid title:name];
				p.hidesBottomBarWhenPushed = YES;
				[weakSelf.navigationController pushViewController:p animated:YES];
			}
		}];
	}
	if (items.count){
		[rows addObject:@{
			@"title" : TGLocalized(@"Hide Birthdays"),
			@"destructive" : @YES,
			@"tap" : ^{ [weakSelf hideCloseBirthdays]; }
		}];
	}
	TGListViewController *list = [[TGListViewController alloc] init];
	list.listTitle = TGLocalized(@"Close Birthdays");
	list.rows = rows;
	list.emptyText = TGLocalized(@"No upcoming birthdays");
	list.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:list animated:YES];
}

- (void)openMessagesPrivacyPage {
	__weak typeof(self) weakSelf = self;
	TGPageTemplate *tpl = [TGPageTemplate templateWithKind:TGPageKindSettings];
	tpl.title = TGLocalized(@"Messages");
	TGPageViewController *page = [[TGPageViewController alloc] initWithTemplate:tpl];
	page.hidesBottomBarWhenPushed = YES;
	__weak TGPageViewController *weakPage = page;

	__block BOOL allowUnknown = [self.incomingChatPrivacy[@"allow_new_chats_from_unknown_users"] boolValue];
	__block int64_t stars = [self.incomingChatPrivacy[@"incoming_paid_message_star_count"] longLongValue];
	__block void (^reloadPage)(void) = nil;
	reloadPage = ^{
		TGPageViewController *p = weakPage;
		if (!p) return;
		NSString *priceText = stars > 0 ? [NSString stringWithFormat:@"%lld Stars", stars] : TGLocalized(@"Off");
		p.sections = @[
			TGSection(TGLocalized(@"WHO CAN SEND ME MESSAGES"),
					TGLocalized(@"Restrict new chats from users who are not in your contacts. Premium users can also charge Stars for incoming messages."),
					@[
				TGSwitchRow(TGLocalized(@"Allow from Everybody"), allowUnknown, ^(BOOL on){
					allowUnknown = on;
					if (on) stars = 0;
					[[TGSettingsStore shared] setNewChatPrivacyAllowUnknown:allowUnknown
														   paidMessageStars:stars
																 completion:^(BOOL ok, NSString *err){
						if (!ok && err.length)
							[TGAlertSheet showMessage:err title:TGLocalized(@"Messages") inView:p.view];
						weakSelf.incomingChatPrivacy = @{
							@"allow_new_chats_from_unknown_users" : @(allowUnknown),
							@"incoming_paid_message_star_count" : @(stars),
						};
						[weakSelf rebuild];
						reloadPage();
					}];
				}),
				TGTapRow(TGLocalized(@"Charge for Messages"), priceText, ^{
					[TGAlertSheet showInput:TGLocalized(@"Charge for Messages")
									message:TGLocalized(@"Enter Stars per message (0 to turn off)")
								placeholder:@"0"
									   text:(stars > 0 ? [NSString stringWithFormat:@"%lld", stars] : @"")
									 action:TGLocalized(@"Save")
									 inView:p.view
								   onSubmit:^(NSString *text){
						int64_t val = MAX((int64_t)0, [text longLongValue]);
						stars = val;
						if (stars > 0) allowUnknown = NO;
						[[TGSettingsStore shared] setNewChatPrivacyAllowUnknown:allowUnknown
															   paidMessageStars:stars
																	 completion:^(BOOL ok, NSString *err){
							if (!ok && err.length)
								[TGAlertSheet showMessage:err title:TGLocalized(@"Messages") inView:p.view];
							weakSelf.incomingChatPrivacy = @{
								@"allow_new_chats_from_unknown_users" : @(allowUnknown),
								@"incoming_paid_message_star_count" : @(stars),
							};
							[weakSelf rebuild];
							reloadPage();
						}];
					}];
				}),
			]),
		];
		[p.tableView reloadData];
	};
	reloadPage();
	[self.navigationController pushViewController:page animated:YES];
}

- (void)openPrivacyDataSettings {
	__weak typeof(self) weakSelf = self;
	TGPageTemplate *tpl = [TGPageTemplate templateWithKind:TGPageKindSettings];
	tpl.title = TGLocalized(@"Data Settings");
	TGPageViewController *page = [[TGPageViewController alloc] initWithTemplate:tpl];
	page.hidesBottomBarWhenPushed = YES;
	__weak TGPageViewController *weakPage = page;

	BOOL linkPreviews = [[NSUserDefaults standardUserDefaults] objectForKey:@"TGSecretChatLinkPreviews"]
			? [[NSUserDefaults standardUserDefaults] boolForKey:@"TGSecretChatLinkPreviews"] : YES;
	page.sections = @[
		TGSection(TGLocalized(@"CONTACTS"), nil, @[
			TGRedRow(TGLocalized(@"Delete Synced Contacts"), ^{
				[TGAlertSheet showConfirm:TGLocalized(@"Delete all synced contacts from Telegram servers?")
									title:TGLocalized(@"Delete Synced Contacts")
								   action:TGLocalized(@"Delete")
							  destructive:YES
								   inView:weakPage.view ?: weakSelf.view
								onConfirm:^{
					[[TGSettingsStore shared] clearImportedContacts];
					[weakSelf toast:TGLocalized(@"Done")];
				}];
			}),
		]),
		TGSection(TGLocalized(@"PAYMENTS"), nil, @[
			TGRedRow(TGLocalized(@"Clear Payment and Shipping Info"), ^{
				[TGAlertSheet showConfirm:TGLocalized(@"Clear your saved payment and shipping information?")
									title:TGLocalized(@"Clear Payment and Shipping Info")
								   action:TGLocalized(@"Clear")
							  destructive:YES
								   inView:weakPage.view ?: weakSelf.view
								onConfirm:^{
					[[TGSettingsStore shared] deleteSavedOrderInfoWithCompletion:^(BOOL ok, NSString *err){
						[TGAlertSheet showMessage:(ok ? TGLocalized(@"Done") : (err ?: TGLocalized(@"An error occurred.")))
											title:TGLocalized(@"Payments")
										   inView:weakPage.view ?: weakSelf.view];
					}];
				}];
			}),
		]),
		TGSection(TGLocalized(@"CLOUD DRAFTS"), nil, @[
			TGRedRow(TGLocalized(@"Clear All Cloud Drafts"), ^{
				[TGAlertSheet showConfirm:TGLocalized(@"Clear all unsent draft messages across your devices?")
									title:TGLocalized(@"Clear All Cloud Drafts")
								   action:TGLocalized(@"Clear")
							  destructive:YES
								   inView:weakPage.view ?: weakSelf.view
								onConfirm:^{
					[[TGSettingsStore shared] clearAllDraftMessages];
					[weakSelf toast:TGLocalized(@"Done")];
				}];
			}),
		]),
		TGSection(TGLocalized(@"SECRET CHATS"),
				TGLocalized(@"Link previews will be generated on Telegram servers. We do not store data about the links you send."),
				@[
			TGSwitchRow(TGLocalized(@"Link Previews"), linkPreviews, ^(BOOL on){
				[[NSUserDefaults standardUserDefaults] setBool:on forKey:@"TGSecretChatLinkPreviews"];
				[[NSUserDefaults standardUserDefaults] synchronize];
			}),
		]),
	];
	[self.navigationController pushViewController:page animated:YES];
}

- (void)hideCloseBirthdays {
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] hideContactCloseBirthdaysWithCompletion:^(BOOL ok, NSString *error){
		if (!ok){
			[TGAlertSheet showMessage:(error ?: @"An error occurred.")
								title:@"Birthday" inView:weakSelf.view];
			return;
		}
		weakSelf.closeBirthdayRows = @[];
		[weakSelf rebuild];
		[TGAlertSheet showMessage:@"Done"
							title:@"Birthday" inView:weakSelf.view];
	}];
}

/// The close-friends list is a contact picker, because Telegram accepts only
/// contacts in setCloseFriends. The controller behind it writes the whole
/// list back and reports the count that stuck.
- (void)showCloseFriends {
	__weak typeof(self) weakSelf = self;
	TGCloseFriendsViewController *friends = [[TGCloseFriendsViewController alloc] init];
	friends.onCountChanged = ^(NSInteger count){
		weakSelf.closeFriendsCount = count;
		[weakSelf rebuild];
	};
	friends.hidesBottomBarWhenPushed = YES;
	[weakSelf.navigationController pushViewController:friends animated:YES];
}

- (NSArray *)passcodeSections {
	__weak typeof(self) weakSelf = self;
	NSString *help = @"When a passcode is set, a lock icon appears above your chat list. "
			@"Tap it to lock your Telegram app.\n\nNote: if you forget your passcode, "
			@"you'll need to reinstall the app. All your Secret Chats will be lost.";
	if (![TGPasscode hasPasscode]) {
		return @[
			TGSection(nil, help, @[
				TGOpenRow(@"Turn Passcode On", nil, ^{
					TGPasscodeViewController *vc = [[TGPasscodeViewController alloc] init];
					vc.mode = TGPasscodeModeSetup;
					vc.onSuccess = ^{
						[weakSelf.navigationController popViewControllerAnimated:YES];
						[weakSelf rebuild];
					};
					vc.onCancel = ^{
						[weakSelf.navigationController popViewControllerAnimated:YES];
					};
					[weakSelf.navigationController pushViewController:vc animated:YES];
				})
			])
		];
	}

	NSInteger timeout = [TGPasscode autoLockTimeout];
	NSString *timeoutTitle;
	if (timeout < 0)
		timeoutTitle = @"Disabled";
	else if (timeout == 60)
		timeoutTitle = @"If away for 1 min";
	else if (timeout == 300)
		timeoutTitle = @"If away for 5 min";
	else if (timeout == 3600)
		timeoutTitle = @"If away for 1 hour";
	else if (timeout == 18000)
		timeoutTitle = @"If away for 5 hours";
	else
		timeoutTitle = @"Disabled";

	return @[
		TGSection(nil, help, @[
			TGOpenRow(@"Turn Passcode Off", nil, ^{
				TGPasscodeViewController *vc = [[TGPasscodeViewController alloc] init];
				vc.mode = TGPasscodeModeTurnOff;
				vc.onSuccess = ^{
					[weakSelf.navigationController popViewControllerAnimated:YES];
					[weakSelf rebuild];
				};
				vc.onCancel = ^{
					[weakSelf.navigationController popViewControllerAnimated:YES];
				};
				[weakSelf.navigationController pushViewController:vc animated:YES];
			}),
			TGOpenRow(@"Change Passcode", nil, ^{
				TGPasscodeViewController *vc = [[TGPasscodeViewController alloc] init];
				vc.mode = TGPasscodeModeChange;
				vc.onSuccess = ^{
					[weakSelf.navigationController popViewControllerAnimated:YES];
					[weakSelf rebuild];
				};
				vc.onCancel = ^{
					[weakSelf.navigationController popViewControllerAnimated:YES];
				};
				[weakSelf.navigationController pushViewController:vc animated:YES];
			})
		]),
		TGSection(@"LOCK TELEGRAM", nil, @[
			TGTapRow(@"Auto-Lock", timeoutTitle, ^{
				NSArray *choices = @[
					@"Disabled",
					@"If away for 1 min",
					@"If away for 5 min",
					@"If away for 1 hour",
					@"If away for 5 hours"
				];
				static const NSInteger timeouts[5] = {-1, 60, 300, 3600, 18000};
				[TGAlertSheet showChoices:choices
									title:@"Auto-Lock"
						 destructiveIndex:-1
								   inView:weakSelf.view
								 onChoice:^(NSInteger index){
					if (index >= 0 && index < 5) {
						[TGPasscode setAutoLockTimeout:timeouts[index]];
						[weakSelf rebuild];
					}
				}];
			})
		]),
		TGSection(nil,
				TGLocalized(@"Erase all local Telegram data after 10 failed passcode attempts."),
				[TGPasscode biometricsAvailable] ? @[
					TGSwitchRow(TGLocalized(@"Unlock with Touch ID"), [TGPasscode biometricsEnabled], ^(BOOL on){
						[TGPasscode setBiometricsEnabled:on];
					}),
					TGSwitchRow(TGLocalized(@"Erase Data"), [TGPasscode eraseDataEnabled], ^(BOOL on){
						[TGPasscode setEraseDataEnabled:on];
					}),
				] : @[
					TGSwitchRow(TGLocalized(@"Erase Data"), [TGPasscode eraseDataEnabled], ^(BOOL on){
						[TGPasscode setEraseDataEnabled:on];
					}),
				]),
	];
}

@end
