#import "TGSettingsViewControllerInternal.h"
#import "TGLocalization.h"
#import "TGUIFormat.h"
#import "TGDateFormat.h"
#import "RootViewController.h"
#import "TGAlertSheet.h"
#import "TGForwardPicker.h"
#import "TGListViewController.h"
#import "TGStyle.h"
#import "TGDevGalleryViewController.h"
#import "TGGhostMode.h"
#import "AppDelegate.h"
#import "TGChatViewController.h"
#import "TGDevShowcase.h"
#import "TGStickerPacksViewController.h"
#import "TGStorySettingsViewController.h"
#import "TGStoriesMenuViewController.h"
#import "TGSettingsViewController+Tier2.h"
#import "TGEmojiStatusViewController.h"
#import "TGSponsoredMessagesViewController.h"
#import "TGDevEnvironmentViewController.h"
#import "TGDevBotConsoleViewController.h"
#import "TGStarsGiftsViewController.h"
#import "TGStarsViewController.h"
#import "TGStarsStore.h"
#import "TGDevTestHarnessViewController.h"
#import "TGAffiliateProgramsViewController.h"
#import "TGSupportInfoViewController.h"
#import "TGCallViewController.h"
#import "TGContactsViewController.h"
#import "TGGroupCallViewController.h"
#import "TGChatListStore.h"
#import "TGCallStore.h"
#import "TGBackgroundsViewController.h"
#import "TGProfileAppearanceViewController.h"
#import "TGAccountStore.h"
#import "TGAccountsViewController.h"
#import "TGProfileStore.h"
#import "TGSessionsStore.h"
#import "TGSettingsPageModels.h"
#import "TGProfileViewController.h"
#import "TGSettingsStore.h"
#import "TGOptions.h"




/// Undenied? iOS 8+ answers with the settings the user granted, iOS 6/7 with
/// the enabled remote types. No permission at all is the warning state.
static BOOL TGNotificationsWarning(void) {
	UIApplication *app = [UIApplication sharedApplication];
	if ([app respondsToSelector:@selector(currentUserNotificationSettings)]){
		UIUserNotificationSettings *settings = [app currentUserNotificationSettings];
		UIUserNotificationType wanted = UIUserNotificationTypeAlert |
				UIUserNotificationTypeSound | UIUserNotificationTypeBadge;
		return (settings.types & wanted) == 0;
	}
	if ([app respondsToSelector:@selector(enabledRemoteNotificationTypes)]){
		UIRemoteNotificationType wanted = UIRemoteNotificationTypeAlert |
				UIRemoteNotificationTypeSound | UIRemoteNotificationTypeBadge;
		return ([app enabledRemoteNotificationTypes] & wanted) == 0;
	}
	return NO;
}


@implementation TGSettingsViewController (TGSettingsPagesCore)

#pragma mark - pages

- (NSArray *)buildSections {
	if (self.page == TGSettingsPageRoot && self.settingsSearchText.length > 0)
		return [self settingsSearchSections];
	switch (self.page){
		case TGSettingsPageAppearance:    return [self appearanceSections];
		case TGSettingsPageData:          return [self dataSections];
		case TGSettingsPageNotifications: return [self notificationSections];
		case TGSettingsPageNotificationSounds: return [self soundSections];
#if TG_DEV
		case TGSettingsPageActiveNotifications:
			return [self activeNotificationSections];
#endif
		case TGSettingsPagePrivacy:       return [self privacySections];
		case TGSettingsPagePasscode:      return [self passcodeSections];
		case TGSettingsPageLanguage:      return [self languageSections];
		case TGSettingsPageBlocked:       return [self blockedSections];
		case TGSettingsPagePowerSaving:   return [self powerSavingSections];
		case TGSettingsPageRecentCalls:   return [self recentCallSections];
		case TGSettingsPageFolders:       return [self folderSections];
		case TGSettingsPageProxy:         return [self proxySections];
		case TGSettingsPageDownloads:     return [self downloadSections];
		case TGSettingsPageAutosave:      return [self autosaveSections];
		case TGSettingsPageWallpaper:     return @[];   // the URL opens the gallery itself
		case TGSettingsPageChatThemes:    return [self chatThemesSections];
		case TGSettingsPageAutoNight:     return [self autoNightSections];
		case TGSettingsPagePaymentData:   return [self paymentSections];
#if TG_DEV
		case TGSettingsPageDebug:         return [self debugSections];
		case TGSettingsPageLanguageDev:   return [self languageDevSections];
		case TGSettingsPagePaymentDev:    return [self paymentDevSections];
#endif
		default:                          return [self rootSections];
	}
}

- (NSString *)emptySentenceForPage {
	switch (self.page){
		case TGSettingsPageDownloads:
			return @"No downloads yet. Files you download in chats will appear here.";
#if TG_DEV
		case TGSettingsPageActiveNotifications:
			return @"None";
#endif
		default:
			return nil;
	}
}

- (NSArray *)rootSections {
	__weak typeof(self) weakSelf = self;
	NSDictionary *me = [TGProfileStore shared].me;

	// The values Telegram shows on the right of these rows. They stay nil
	// until the client answers, so a slow network leaves the row exactly as
	// it was instead of a dash that never fills in.
	NSString *username = [me[@"username"] length]
			? [NSString stringWithFormat:@"@%@", me[@"username"]] : nil;
	NSString *foldersDetail = nil;
	NSString *cacheDetail = nil;
	NSString *languageDetail = self.rootLanguageName.length
			? self.rootLanguageName : self.currentLanguage;
	NSString *proxyDetail = self.rootProxyDetail.length
			? self.rootProxyDetail : nil;

	NSMutableArray *sections = [NSMutableArray array];
	[sections addObject:TGSection(nil, nil, @[
		TGRow(TGKindProfile, @""),
	])];
	NSMutableArray *accountRows = [NSMutableArray array];
	// Logged out or still connecting with no cached account there is no account
	// to show or edit; the one useful row is the way back in.
	BOOL signedIn = ([TGAccountStore shared].authState == TGAuthStateReady) ||
			([me[@"id"] longLongValue] != 0 &&
			 [TGAccountStore shared].authState == TGAuthStateUnknown);
	if (!signedIn){
		[accountRows addObject:TGIconRow(@"Log in to Telegram", @"login", TGIconTileAzure(), ^{
			[[AppDelegate sharedDelegate] showLoginUI];
		})];
		[sections addObject:TGSection(nil, nil, accountRows)];
	} else {
		// Official lists the other accounts here, then Add Account; with one
		// account there is no section and Edit Profile offers another.
		if ([TGAccountStore accountSlots].count > 1)
			[sections addObject:TGSection(nil, nil, [TGAccountsViewController
					accountRowsWithActive:NO host:self done:^{ [weakSelf rebuild]; }])];
		[accountRows addObject:TGIconOpenRow(@"My Profile", @"contacts", TGIconTileSky(), ^{
			[weakSelf openMyProfile];
		})];
		[accountRows addObject:TGIconOpenRow(TGLocalized(@"Change Profile Photo"), @"camera", TGIconTileAzure(), ^{
			[weakSelf openEditProfile];
		})];
		if (!username.length)
			[accountRows addObject:TGIconOpenRow(@"Set Username", @"mention", TGIconTileAzure(), ^{
				[weakSelf openUsername];
			})];
		if (TGSettingsShowsEmojiStatusRow(me)){
			[accountRows addObject:TGIconOpenRow(TGLocalized(@"Emoji Status"), @"react", TGIconTileGold(), ^{
				TGEmojiStatusViewController *status =
						[[TGEmojiStatusViewController alloc] init];
				status.target = TGEmojiStatusTargetSelf;
				status.userId = [[TGProfileStore shared].me[@"id"] longLongValue];
				status.subjectTitle = TGLocalized(@"Emoji Status");
				status.hidesBottomBarWhenPushed = YES;
				[weakSelf.navigationController pushViewController:status animated:YES];
			})];
		}
		[sections addObject:TGSection(nil, nil, accountRows)];
	}

	if (proxyDetail.length)
		[sections addObject:TGSection(nil, nil, @[
			TGIconTapOpenRow(TGLocalized(@"Proxy"), proxyDetail, @"wifi", TGIconTileGrey(), ^{
				[weakSelf openPage:TGSettingsPageProxy];
			}),
		])];

	[sections addObject:TGSection(nil, nil, @[
		TGIconOpenRow(TGLocalized(@"Saved Messages"), @"bookmark", TGIconTileSky(), ^{
			[weakSelf openSavedMessages];
		}),
		TGIconOpenRow(TGLocalized(@"Recent Calls"), @"call", TGIconTileGreen(), ^{
			[weakSelf openPage:TGSettingsPageRecentCalls];
		}),
		TGIconTapOpenRow(TGLocalized(@"Devices"),
				self.rootDeviceName.length
						? TGSettingsDevicesValue(self.rootSessionCount) : nil,
				@"devices", TGIconTileAmber(), ^{
			TGSessionsViewController *sessions = [[TGSessionsViewController alloc] init];
			sessions.hidesBottomBarWhenPushed = YES;
			[weakSelf.navigationController pushViewController:sessions animated:YES];
		}),
		TGIconTapOpenRow(TGLocalized(@"Chat Folders"), foldersDetail, @"folder", TGIconTileCyan(), ^{
			[weakSelf openPage:TGSettingsPageFolders];
		}),
	])];
	[sections addObject:TGSection(nil, nil, @[
		({ NSMutableDictionary *row = [TGIconOpenRow(TGLocalized(@"Notifications and Sounds"), @"notifications", TGIconTileRed(), ^{
			[weakSelf openPage:TGSettingsPageNotifications];
		}) mutableCopy];
		   if (TGNotificationsWarning()) row[TGRowBadge] = @YES;
		   row; }),
		TGIconOpenRow(TGLocalized(@"Privacy and Security"), @"privacy", TGIconTileGrey(), ^{
			[weakSelf openPage:TGSettingsPagePrivacy];
		}),
		TGIconTapOpenRow(TGLocalized(@"Data and Storage"), cacheDetail, @"data", TGIconTileGreen(), ^{
			[weakSelf openPage:TGSettingsPageData];
		}),
		TGIconOpenRow(TGLocalized(@"Appearance"), @"brush", TGIconTileSky(), ^{
			[weakSelf openPage:TGSettingsPageAppearance];
		}),
		TGIconTapOpenRow(TGLocalized(@"Power Saving"),
				(![TGCapabilities gifAutoplayWanted] ||
				 ([TGDevice tier] > TGDeviceTierVintage &&
				  (![TGCapabilities animatedStickersWanted] || ![TGCapabilities wallpaperWanted])))
						? @"On" : @"Off",
				@"battery", TGIconTileAmber(), ^{
			[weakSelf openPage:TGSettingsPagePowerSaving];
		}),
		TGIconTapOpenRow(TGLocalized(@"Language"), languageDetail, @"language", TGIconTileViolet(), ^{
			[weakSelf openPage:TGSettingsPageLanguage];
		}),
	])];
	NSMutableArray *premiumRows = [@[
		TGIconRow(TGLocalized(@"Telegram Premium"), @"star", TGIconTilePurple(), ^{
			[weakSelf showPremiumState];
		}),
		TGIconTapOpenRow(TGLocalized(@"Telegram Stars"), [NSString stringWithFormat:@"%lld",
				(long long)[TGAccountStore shared].ownedStarCount], @"star", TGIconTileGold(), ^{
			TGStarsViewController *stars = [[TGStarsViewController alloc] initWithStyle:UITableViewStyleGrouped];
			stars.hidesBottomBarWhenPushed = YES;
			[weakSelf.navigationController pushViewController:stars animated:YES];
		}),
		TGIconOpenRow(TGLocalized(@"Send a Gift"), @"gift", TGIconTileViolet(), ^{
			TGContactsViewController *contacts = [[TGContactsViewController alloc] init];
			contacts.title = TGLocalized(@"Send a Gift");
			contacts.hidesBottomBarWhenPushed = YES;
			__weak typeof(contacts) weakContacts = contacts;
			contacts.onSelectUser = ^(NSDictionary *user){
				int64_t uid = [user[@"id"] longLongValue];
				if (!uid)
					return;
				NSString *name = [user[@"name"] isKindOfClass:NSString.class] ? user[@"name"] : @"";
				TGProfileViewController *profile = [[TGProfileViewController alloc] initWithChatId:uid userId:uid title:name];
				profile.hidesBottomBarWhenPushed = YES;
				[weakContacts.navigationController pushViewController:profile animated:YES];
			};
			[weakSelf.navigationController pushViewController:contacts animated:YES];
		}),
	] mutableCopy];
	if (TGSettingsShowsEmojiStatusRow(me))
		[premiumRows addObject:[weakSelf tier2BusinessRow]];
	[sections addObject:TGSection(nil, nil, premiumRows)];
	[sections addObject:TGSection(nil, nil, @[
		TGIconOpenRow(TGLocalized(@"Ask a Question"), @"chat", TGIconTileAmber(), ^{
			[weakSelf openSupport];
		}),
		TGIconRow(TGLocalized(@"Telegram FAQ"), @"faq", TGIconTileCyan(), ^{
			[weakSelf openFAQ];
		}),
		TGIconRow(TGLocalized(@"Telegram Features"), @"flash", TGIconTileGold(), ^{
			[weakSelf openTelegramTips];
		}),
	])];
	[sections addObject:TGSection(nil, nil, @[
		TGIconTapOpenRow(TGLocalized(@"Device"), [TGDevice tierName], @"settings", TGIconTileSlate(), ^{
			TGDeviceViewController *device = [[TGDeviceViewController alloc] init];
			device.hidesBottomBarWhenPushed = YES;
			[weakSelf.navigationController pushViewController:device animated:YES];
		}),
		TGRedRow(TGLocalized(@"Log out"), ^{
			[TGAlertSheet showConfirm:@"Are you sure you want to log out from this device?"
								title:@"Log out?"
							   action:TGLocalized(@"Log out")
						  destructive:YES
							   inView:weakSelf.view
							onConfirm:^{ [[TGAccountStore shared] logOut]; }];
		}),
	])];
	return sections;
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
	if (searchBar == self.languageSearchBar) {
		self.languageSearchText = searchText;
	} else {
		self.settingsSearchText = searchText;
	}
	[self rebuild];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
	[searchBar resignFirstResponder];
}

- (NSArray *)settingsSearchSections {
	NSString *query = [self.settingsSearchText stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]].lowercaseString;
	if (!query.length)
		return [self rootSections];

	__weak typeof(self) weakSelf = self;
	NSMutableArray *rows = [NSMutableArray array];

	NSArray *catalog = @[
		@{
			@"title": @"Notifications and Sounds",
			@"subtitle": @"Settings > Notifications",
			@"icon": @"notifications",
			@"kw": @"notifications sounds alert ringtone vibration badge reply tone",
			@"action": ^{ [weakSelf openPage:TGSettingsPageNotifications]; }
		},
		@{
			@"title": @"Privacy and Security",
			@"subtitle": @"Settings > Privacy",
			@"icon": @"privacy",
			@"kw": @"privacy security passcode password 2fa two-step verification blocked users last seen profile photos calls forward groups",
			@"action": ^{ [weakSelf openPage:TGSettingsPagePrivacy]; }
		},
		@{
			@"title": @"Passcode Lock",
			@"subtitle": @"Settings > Privacy > Passcode",
			@"icon": @"lock",
			@"kw": @"passcode lock password pin touch id face id biometrics auto-lock",
			@"action": ^{ [weakSelf openPage:TGSettingsPagePasscode]; }
		},
		@{
			@"title": @"Data and Storage",
			@"subtitle": @"Settings > Data and Storage",
			@"icon": @"data",
			@"kw": @"data storage cache usage clear memory network usage disk bandwidth download",
			@"action": ^{ [weakSelf openPage:TGSettingsPageData]; }
		},
		@{
			@"title": @"Storage Usage",
			@"subtitle": @"Settings > Data and Storage > Storage",
			@"icon": @"folder",
			@"kw": @"storage cache clean clear disk usage keep media maximum size",
			@"action": ^{
				TGStorageViewController *storage = [[TGStorageViewController alloc] init];
				storage.hidesBottomBarWhenPushed = YES;
				[weakSelf.navigationController pushViewController:storage animated:YES];
			}
		},
		@{
			@"title": @"Appearance",
			@"subtitle": @"Settings > Appearance",
			@"icon": @"brush",
			@"kw": @"appearance theme night mode dark mode auto-night color wallpaper chat themes font size text size",
			@"action": ^{ [weakSelf openPage:TGSettingsPageAppearance]; }
		},
		@{
			@"title": @"Auto-Night Theme",
			@"subtitle": @"Settings > Appearance > Auto-Night",
			@"icon": @"timer",
			@"kw": @"auto-night night dark scheduled theme schedule sunset sunrise time",
			@"action": ^{ [weakSelf openPage:TGSettingsPageAutoNight]; }
		},
		@{
			@"title": @"Chat Wallpaper",
			@"subtitle": @"Settings > Appearance > Wallpaper",
			@"icon": @"gallery",
			@"kw": @"wallpaper background chat wallpaper photo image",
			@"action": ^{
				TGBackgroundsViewController *bg = [[TGBackgroundsViewController alloc] init];
				bg.hidesBottomBarWhenPushed = YES;
				[weakSelf.navigationController pushViewController:bg animated:YES];
			}
		},
		@{
			@"title": @"Chat Themes",
			@"subtitle": @"Settings > Appearance > Chat Themes",
			@"icon": @"brush",
			@"kw": @"chat themes emoji themes bubble color palette custom classic",
			@"action": ^{ [weakSelf openPage:TGSettingsPageChatThemes]; }
		},
		@{
			@"title": @"Your Color",
			@"subtitle": @"Settings > Appearance > Your Color",
			@"icon": @"brush",
			@"kw": @"your color profile color name color accent reply color",
			@"action": ^{
				TGProfileAppearanceViewController *colours = [[TGProfileAppearanceViewController alloc] init];
				colours.hidesBottomBarWhenPushed = YES;
				[weakSelf.navigationController pushViewController:colours animated:YES];
			}
		},
		@{
			@"title": @"Chat Folders",
			@"subtitle": @"Settings > Folders",
			@"icon": @"folder",
			@"kw": @"folders chat folders tabs organize groups unread archive",
			@"action": ^{ [weakSelf openPage:TGSettingsPageFolders]; }
		},
		@{
			@"title": @"Devices",
			@"subtitle": @"Settings > Devices",
			@"icon": @"devices",
			@"kw": @"devices sessions active sessions terminate link desktop qr login web mac windows",
			@"action": ^{
				TGSessionsViewController *sessions = [[TGSessionsViewController alloc] init];
				sessions.hidesBottomBarWhenPushed = YES;
				[weakSelf.navigationController pushViewController:sessions animated:YES];
			}
		},
		@{
			@"title": @"Language",
			@"subtitle": @"Settings > Language",
			@"icon": @"language",
			@"kw": @"language translate interface english russian pack translation",
			@"action": ^{ [weakSelf openPage:TGSettingsPageLanguage]; }
		},
		@{
			@"title": @"Power Saving",
			@"subtitle": @"Settings > Power Saving",
			@"icon": @"battery",
			@"kw": @"power saving battery animations sticker animation performance tuning vintage capabilities low power",
			@"action": ^{ [weakSelf openPage:TGSettingsPagePowerSaving]; }
		},
		@{
			@"title": @"Stickers and Emoji",
			@"subtitle": @"Settings > Stickers",
			@"icon": @"sticker",
			@"kw": @"stickers emoji animated stickers sticker packs trending custom emoji reactions",
			@"action": ^{
				TGStickerPacksViewController *packs = [[TGStickerPacksViewController alloc] init];
				packs.hidesBottomBarWhenPushed = YES;
				[weakSelf.navigationController pushViewController:packs animated:YES];
			}
		},
		@{
			@"title": @"Saved Messages",
			@"subtitle": @"Cloud storage",
			@"icon": @"bookmark",
			@"kw": @"saved messages cloud notes bookmarks files personal",
			@"action": ^{
				int64_t savedId = [[TGProfileStore shared] savedMessagesChatId];
				if (savedId) {
					TGChatViewController *chat = [[TGChatViewController alloc] init];
					chat.chatId = savedId;
					chat.chatTitle = TGLocalized(@"Saved Messages");
					chat.hidesBottomBarWhenPushed = YES;
					[weakSelf.navigationController pushViewController:chat animated:YES];
				}
			}
		},
		@{
			@"title": @"Recent Calls",
			@"subtitle": @"Settings > Recent Calls",
			@"icon": @"call",
			@"kw": @"recent calls phone missed history audio video call",
			@"action": ^{ [weakSelf openPage:TGSettingsPageRecentCalls]; }
		},
		@{
			@"title": @"Proxy Settings",
			@"subtitle": @"Settings > Data and Storage > Proxy",
			@"icon": @"wifi",
			@"kw": @"proxy socks5 mtproto network connection bypass vpn",
			@"action": ^{ [weakSelf openPage:TGSettingsPageProxy]; }
		},
		@{
			@"title": @"Edit Profile",
			@"subtitle": @"Account",
			@"icon": @"contacts",
			@"kw": @"edit profile name bio username avatar photo change phone number",
			@"action": ^{ [weakSelf openEditProfile]; }
		},
	];

	for (NSDictionary *item in catalog) {
		NSString *title = item[@"title"];
		NSString *kw = item[@"kw"];
		if ([title.lowercaseString rangeOfString:query].location != NSNotFound ||
			[kw rangeOfString:query].location != NSNotFound) {
			void (^act)(void) = item[@"action"];
			NSMutableDictionary *row = [TGSubtitleOpenRow(TGLocalized(title), TGLocalized(item[@"subtitle"]), act) mutableCopy];
			row[TGRowRawTitle] = @YES;
			row[TGRowRawDetail] = @YES;
			[rows addObject:row];
		}
	}

	if (!rows.count) {
		NSMutableDictionary *emptyRow = [TGRow(TGKindPlain, TGLocalized(@"No Results")) mutableCopy];
		emptyRow[TGRowCentred] = @YES;
		emptyRow[TGRowTitleColour] = [[TGTheme shared] secondaryTextColour];
		[rows addObject:emptyRow];
	}

	return @[TGSection(TGLocalized(@"SEARCH RESULTS"), nil, rows)];
}

- (NSArray *)languageSections {
	__weak typeof(self) weakSelf = self;
	NSString *appLanguage = TGAppLanguage();
	NSString *query = [self.languageSearchText stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]].lowercaseString;
	NSMutableArray *rows = [NSMutableArray array];
	if (!query.length)
		[rows addObject:TGCheckRow(@"System", nil, TGAppLanguageIsSystem(), ^{
			TGSetAppLanguage(nil);
			TGSetTelegramLanguageLookup(nil);
			[[TGSettingsStore shared] loadAppLanguagePack:TGAppLanguage() completion:^(BOOL ok){
				[TGAlertSheet showMessage:@"Restart"
									title:@"Interface Language" inView:weakSelf.view];
			}];
			[weakSelf rebuild];
		})];
	for (NSDictionary *language in self.languages){
		NSString *packId = language[@"id"];
		if (!packId.length)
			continue;
		NSString *name = language[@"name"];
		NSString *english = language[@"englishName"];
		if (query.length &&
			[name.lowercaseString rangeOfString:query].location == NSNotFound &&
			[english.lowercaseString rangeOfString:query].location == NSNotFound &&
			[packId.lowercaseString rangeOfString:query].location == NSNotFound)
			continue;
		// Official shows the language's native name and a checkmark. The
		// pack id on the right read as "en" under "Русский".
		// One checkmark: following the system is its own choice, not also
		// the language the system happens to resolve to.
		// D12: LocalizationListItem's two lines, the English name over the
		// native one, both as the server names them (not pack keys).
		BOOL twoLines = english.length && ![english isEqualToString:name];
		NSMutableDictionary *row = [TGCheckRow(twoLines ? english : name,
				twoLines ? name : nil,
				!TGAppLanguageIsSystem() && [packId isEqualToString:appLanguage], ^{
			TGSetAppLanguage(packId);
			TGSetTelegramLanguageLookup(nil);
			// One choice sets both the UI pack and TDLib's language, as the
			// official list does.
			[[TGSettingsStore shared] setLanguage:packId];
			weakSelf.currentLanguage = packId;
			[[TGSettingsStore shared] loadAppLanguagePack:packId completion:^(BOOL ok){
				[TGAlertSheet showMessage:@"Restart"
									title:@"Interface Language" inView:weakSelf.view];
			}];
			[weakSelf rebuild];
		}) mutableCopy];
		row[TGRowRawTitle] = @YES;
		row[TGRowRawDetail] = @YES;
		if (twoLines)
			row[TGRowSubtitle] = @YES;
		[rows addObject:row];
	}
	if (!rows.count && !query.length)
		for (NSUInteger i = 0; i < 8; i++)
			[rows addObject:TGRow(TGKindPlain, @"Loading...")];

	NSArray *sections = @[TGSection(@"Interface Language", nil, rows)];
	if (!query.length) {
		NSArray *skip = TGDoNotTranslateLanguages();
		NSString *skipDetail = skip.count
				? [[skip componentsJoinedByString:@", "] uppercaseString]
				: TGLocalized(@"None");
		NSMutableDictionary *skipRow = [TGOpenRow(TGLocalized(@"Do Not Translate"), skipDetail, ^{
			[weakSelf editDoNotTranslate];
		}) mutableCopy];
		skipRow[TGRowRawDetail] = @YES;
		NSArray *translateRows = @[
			TGSwitchRow(TGLocalized(@"Show Translate Button"), TGShowTranslateButton(), ^(BOOL on){
				TGSetShowTranslateButton(on);
			}),
			TGSwitchRow(TGLocalized(@"Translate Entire Chats"), TGAutoTranslateChats(), ^(BOOL on){
				TGSetAutoTranslateChats(on);
			}),
			skipRow,
		];
		NSDictionary *translateSection = TGSection(TGLocalized(@"TRANSLATE MESSAGES"),
				TGLocalized(@"Show a Translate button when holding a message."),
				translateRows);
		sections = @[translateSection, sections[0]];
	}
	return sections;
}

- (void)editDoNotTranslate {
	NSMutableArray *choices = [NSMutableArray array];
	NSMutableArray *codes = [NSMutableArray array];
	NSArray *current = TGDoNotTranslateLanguages();
	NSArray *source = self.languages.count ? self.languages : @[
		@{@"id" : @"en", @"name" : @"English"},
		@{@"id" : @"ru", @"name" : @"Русский"},
		@{@"id" : @"uk", @"name" : @"Українська"},
		@{@"id" : @"es", @"name" : @"Español"},
		@{@"id" : @"de", @"name" : @"Deutsch"},
		@{@"id" : @"fr", @"name" : @"Français"},
	];
	NSUInteger cap = MIN(source.count, (NSUInteger)20);
	for (NSUInteger i = 0; i < cap; i++) {
		NSDictionary *lang = source[i];
		NSString *code = lang[@"id"];
		NSString *name = lang[@"englishName"] ?: lang[@"name"] ?: code;
		if (!code.length) continue;
		BOOL on = [current containsObject:code];
		[choices addObject:(on ? [@"✓ " stringByAppendingString:name] : name)];
		[codes addObject:code];
	}
	if (!choices.count) return;
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:choices title:TGLocalized(@"Do Not Translate") destructiveIndex:-1
					   inView:self.view onChoice:^(NSInteger index) {
		if (index < 0 || index >= (NSInteger)codes.count) return;
		NSString *code = codes[(NSUInteger)index];
		NSMutableArray *updated = [TGDoNotTranslateLanguages() mutableCopy];
		if ([updated containsObject:code])
			[updated removeObject:code];
		else
			[updated addObject:code];
		TGSetDoNotTranslateLanguages(updated);
		[weakSelf rebuild];
	}];
}

#if TG_DEV
/// Reading and writing packs string by string is a console, not a language picker.
- (NSArray *)languageDevSections {
	__weak typeof(self) weakSelf = self;
	NSString *code = self.countryCode ?: @"US";
	NSString *countryName = self.countryInfo[@"name"] ?: code;
	NSString *flag = self.countryFlag.length ? self.countryFlag
			: (self.countryInfo[@"flag"] ?: @"");
	NSString *countryDetail = flag.length
			? [NSString stringWithFormat:@"%@  %@", flag, countryName]
			: countryName;
	NSString *preferred = self.preferredCountryLanguage ?: @"Unknown";
	NSMutableDictionary *preferredRow =
			TGRow(TGKindPlain, @"Preferred Country Language");
	preferredRow[TGRowDetail] = preferred;
	NSArray *countryRows = @[
		TGTapRow(@"Country", countryDetail, ^{ [weakSelf askCountryCode]; }),
		preferredRow,
	];

	NSString *packName = self.languageInfo[@"name"] ?: self.currentLanguage ?: @"en";
	NSString *packDetail = self.languageInfo
			? [NSString stringWithFormat:@"%@ of %@ strings",
					self.languageInfo[@"translated"] ?: @(0),
					self.languageInfo[@"total"] ?: @(0)]
			: @"Read the current pack";
	NSString *stringsDetail = weakSelf.languagePackStrings
			? [NSString stringWithFormat:@"%lu strings read",
					(unsigned long)weakSelf.languagePackStrings.count]
			: @"Read the pack's strings back";
	NSArray *packRows = @[
		TGTapRow(@"Pack Info", packDetail, ^{ [weakSelf showLanguagePackInfo]; }),
		TGTapRow(@"Strings", stringsDetail, ^{
			[weakSelf showLanguagePackStrings];
		}),
		TGTapRow(@"Read a String", @"One key from the local database", ^{
			[weakSelf readLanguagePackString];
		}),
	];

	NSArray *editRows = @[
		TGTapRow(@"New Custom Pack", @"A local pack, id starts with X", ^{
			[weakSelf createCustomLanguagePack];
		}),
		TGTapRow(@"Edit Pack Name", packName, ^{ [weakSelf editLanguagePackName]; }),
		TGTapRow(@"Set a String", @"Add or change one key", ^{
			[weakSelf setLanguagePackString];
		}),
		TGTapRow(@"Delete a String", @"Fall back to the base pack", ^{
			[weakSelf deleteLanguagePackString];
		}),
		TGTapRow(@"Install Pack from Telegram", @"Add a server pack by id", ^{
			[weakSelf installServerLanguagePack];
		}),
		TGTapRow(@"Synchronize Pack", @"Fetch the latest strings", ^{
			[weakSelf synchronizeCurrentLanguagePack];
		}),
		TGRedRow(@"Delete Pack", ^{ [weakSelf deleteCurrentLanguagePack]; }),
	];

	return @[
		TGSection(@"Country",
			@"Telegram answers the country's name, flag and preferred language; "
			@"the code is the two-letter ISO one.", countryRows),
		TGSection(@"Current Pack",
			@"Pack info, the strings it carries and a read-back of one key.", packRows),
		TGSection(@"Custom Packs",
			@"A local pack starts with X and overrides the base one string at a "
			@"time. Install adds a pack Telegram already serves.", editRows),
	];
}

/// The country rows are read once per open; changing the code re-reads all
/// three answers rather than leaving a flag from the previous country.
- (void)askCountryCode {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showInput:@"Country Code"
					message:@"Two-letter ISO 3166-1 code, for example DE."
				placeholder:@"DE"
					   text:self.countryCode ?: @""
					 action:@"Read"
					 inView:self.view
				 onSubmit:^(NSString *text){
		NSString *code = text.uppercaseString;
		weakSelf.countryCode = code;
		[[TGSettingsStore shared] countryInfoForCode:code completion:^(NSDictionary *country){
			weakSelf.countryInfo = country;
			[weakSelf rebuild];
		}];
		[[TGSettingsStore shared] preferredCountryLanguageForCode:code
												completion:^(NSString *language){
			weakSelf.preferredCountryLanguage = language;
			[weakSelf rebuild];
		}];
		[[TGSettingsStore shared] countryFlagEmojiForCode:code completion:^(NSString *emoji){
			weakSelf.countryFlag = emoji;
			[weakSelf rebuild];
		}];
	}];
}

- (void)showLanguagePackInfo {
	NSString *packId = self.currentLanguage ?: @"en";
	__weak typeof(self) weakSelf = self;
	[[TGSettingsStore shared] languagePackInfo:packId completion:^(NSDictionary *info){
		weakSelf.languageInfo = info;
		[weakSelf rebuild];
		if (!info){
			[TGAlertSheet showMessage:@"Telegram returned no record for this pack."
							   title:@"Language Pack"
							   inView:weakSelf.view];
			return;
		}
		NSMutableString *body = [NSMutableString string];
		NSString *displayName = info[@"nativeName"] ?: info[@"name"] ?: info[@"id"];
		[body appendFormat:@"%@ (%@)\n", displayName ?: @"Unknown", info[@"id"]];
		if ([info[@"name"] length] && ![info[@"name"] isEqualToString:info[@"nativeName"]])
			[body appendFormat:@"English name: %@\n", info[@"name"]];
		[body appendFormat:@"Base: %@\nStrings: %@ of %@ translated, %@ local\n",
				info[@"base"] ?: @"none", info[@"translated"] ?: @(0),
				info[@"total"] ?: @(0), info[@"local"] ?: @(0)];
		[body appendFormat:@"Official: %@ · Installed: %@ · RTL: %@",
				[info[@"official"] boolValue] ? @"yes" : @"no",
				[info[@"installed"] boolValue] ? @"yes" : @"no",
				[info[@"rtl"] boolValue] ? @"yes" : @"no"];
		[TGAlertSheet showMessage:body title:@"Language Pack" inView:weakSelf.view];
	}];
}

- (void)showLanguagePackStrings {
	NSString *packId = self.currentLanguage ?: @"en";
	__weak typeof(self) weakSelf = self;
	[[TGSettingsStore shared] languagePackStrings:packId keys:@[] completion:^(NSArray *strings){
		if (!weakSelf)
			return;
		weakSelf.languagePackStrings = strings;
		[weakSelf rebuild];
		if (!strings.count){
			[TGAlertSheet showMessage:@"This pack has no strings on the device yet."
							   title:@"Strings"
							   inView:weakSelf.view];
			return;
		}
		NSMutableString *body = [NSMutableString string];
		NSUInteger shown = MIN(strings.count, (NSUInteger)20);
		for (NSUInteger i = 0; i < shown; i++){
			NSDictionary *string = strings[i];
			[body appendFormat:@"%@ = %@\n", string[@"key"], string[@"value"]];
		}
		if (strings.count > shown)
			[body appendFormat:@"…and %lu more.", (unsigned long)(strings.count - shown)];
		[TGAlertSheet showMessage:body
						   title:[NSString stringWithFormat:@"%@ Strings", packId]
						   inView:weakSelf.view];
	}];
}

- (void)readLanguagePackString {
	NSString *packId = self.currentLanguage ?: @"en";
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showInput:@"Read a String"
					message:@"The key as the pack stores it, for example Continue."
				placeholder:@"Continue"
					   text:@""
					 action:@"Read"
					 inView:self.view
				 onSubmit:^(NSString *key){
		[[TGSettingsStore shared] languagePackString:key pack:packId
								   completion:^(NSString *value, NSString *kind){
			if (!weakSelf)
				return;
			NSString *body = value == nil
					? @"That key is not in this pack."
					: [NSString stringWithFormat:@"%@ = %@ (%@)", key, value, kind ?: @"value"];
			[TGAlertSheet showMessage:body title:@"Language String" inView:weakSelf.view];
		}];
	}];
}

- (void)createCustomLanguagePack {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showInput:@"New Custom Pack"
					message:@"An id for the local pack. X is added when missing."
				placeholder:@"Xmytest"
					   text:@"X"
					 action:@"Next"
					 inView:self.view
				 onSubmit:^(NSString *packId){
		[TGAlertSheet showInput:@"Pack Name"
						message:@"What the language list calls this pack."
					placeholder:@"My Test Pack"
						   text:@""
						 action:@"Create"
						 inView:weakSelf.view
					 onSubmit:^(NSString *name){
			[[TGSettingsStore shared] setCustomLanguagePack:packId name:name
										  nativeName:name strings:@[]
										  completion:^(BOOL ok){
				if (!weakSelf)
					return;
				if (ok){
					NSString *customId = [packId hasPrefix:@"X"] ? packId
							: [@"X" stringByAppendingString:packId];
					weakSelf.currentLanguage = customId;
					[[TGSettingsStore shared] setLanguage:customId];
					[[TGSettingsStore shared] languagePackInfo:customId
											completion:^(NSDictionary *info){
						weakSelf.languageInfo = info;
						[weakSelf rebuild];
					}];
				}
				[weakSelf toast:ok ? @"Custom pack created" : @"An error occurred."];
				[weakSelf refreshLanguagePage];
			}];
		}];
	}];
}

- (void)editLanguagePackName {
	NSString *packId = self.currentLanguage ?: @"en";
	__weak typeof(self) weakSelf = self;
	void (^ask)(NSDictionary *) = ^(NSDictionary *info){
		if (!weakSelf)
			return;
		if (!info){
			[TGAlertSheet showMessage:@"Read Pack Info first."
							   title:@"Edit Pack"
							   inView:weakSelf.view];
			return;
		}
		[TGAlertSheet showInput:@"Edit Pack Name"
						message:@"Only a custom local pack can be changed."
					placeholder:@"Name"
						   text:info[@"name"] ?: @""
						 action:@"Save"
						 inView:weakSelf.view
					 onSubmit:^(NSString *name){
			NSMutableDictionary *changed = [info mutableCopy];
			changed[@"name"] = name;
			changed[@"nativeName"] = name;
			[[TGSettingsStore shared] editCustomLanguagePackInfo:changed completion:^(BOOL ok){
				if (!weakSelf)
					return;
				[weakSelf toast:ok ? @"Pack renamed" : @"An error occurred."];
				[weakSelf refreshLanguagePage];
			}];
		}];
	};
	if (self.languageInfo)
		ask(self.languageInfo);
	else
		[[TGSettingsStore shared] languagePackInfo:packId completion:^(NSDictionary *info){
			ask(info);
		}];
}

- (void)setLanguagePackString {
	NSString *packId = self.currentLanguage ?: @"Xcustom";
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showInput:@"Set a String"
					message:@"The key to add or change in this local pack."
				placeholder:@"Continue"
					   text:@""
					 action:@"Next"
					 inView:self.view
				 onSubmit:^(NSString *key){
		[TGAlertSheet showInput:@"String Value"
						message:[NSString stringWithFormat:@"Value for %@.", key]
					placeholder:@"Continue"
						   text:@""
						 action:@"Save"
						 inView:weakSelf.view
					 onSubmit:^(NSString *value){
			[[TGSettingsStore shared] setCustomLanguagePackString:key value:value
													 pack:packId
											   completion:^(BOOL ok){
				if (!weakSelf)
					return;
				[weakSelf toast:ok ? @"String saved" : @"An error occurred."];
				[weakSelf refreshLanguagePage];
			}];
		}];
	}];
}

- (void)deleteLanguagePackString {
	NSString *packId = self.currentLanguage ?: @"Xcustom";
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showInput:@"Delete a String"
					message:@"The key falls back to the base pack."
				placeholder:@"Continue"
					   text:@""
					 action:@"Delete"
					 inView:self.view
				 onSubmit:^(NSString *key){
		[[TGSettingsStore shared] setCustomLanguagePackString:key value:nil
												 pack:packId
										   completion:^(BOOL ok){
			if (!weakSelf)
				return;
			[weakSelf toast:ok ? @"String deleted" : @"An error occurred."];
			[weakSelf refreshLanguagePage];
		}];
	}];
}

- (void)installServerLanguagePack {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showInput:@"Install Language Pack"
					message:@"The id Telegram serves, for example de."
				placeholder:@"de"
					   text:@""
					 action:@"Install"
					 inView:self.view
				 onSubmit:^(NSString *packId){
		[[TGSettingsStore shared] addCustomServerLanguagePack:packId completion:^(BOOL ok){
			if (!weakSelf)
				return;
			[weakSelf toast:ok ? @"Pack installed" : @"An error occurred."];
			[weakSelf refreshLanguagePage];
		}];
	}];
}

- (void)synchronizeCurrentLanguagePack {
	NSString *packId = self.currentLanguage ?: @"en";
	__weak typeof(self) weakSelf = self;
	[[TGSettingsStore shared] synchronizeLanguagePack:packId completion:^(BOOL ok){
		if (!weakSelf)
			return;
		[weakSelf toast:ok ? @"Strings synchronized" : @"An error occurred."];
		[weakSelf refreshLanguagePage];
	}];
}

- (void)deleteCurrentLanguagePack {
	NSString *packId = self.currentLanguage ?: @"en";
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:[NSString stringWithFormat:@"%@ is removed from this device. The pack Telegram serves is untouched.", packId]
						title:@"Delete Pack"
					   action:@"Delete"
				  destructive:YES
					   inView:self.view
					onConfirm:^{
		[[TGSettingsStore shared] deleteLanguagePack:packId completion:^(BOOL ok){
			if (!weakSelf)
				return;
			[weakSelf toast:ok ? @"Pack deleted" : @"An error occurred."];
			weakSelf.languageInfo = nil;
			[weakSelf refreshLanguagePage];
		}];
	}];
}

#endif

- (void)refreshLanguagePage {
	[self rebuild];
	[self loadForPage];
}

static NSString *TGCallRecordWhen(NSNumber *stamp) {
	return TGAppDate(stamp.doubleValue, NSDateFormatterMediumStyle,
			NSDateFormatterShortStyle) ?: @"unknown time";
}

/// The record this client writes for sendCallLog. TDLib's own log is not a
/// file this app can read - setLogStream is a stream the client would have to
/// own - so the log it sends is the call's facts and the device it ran on.
static NSString *TGCallLogText(NSDictionary *call) {
	NSDictionary *info = [NSBundle mainBundle].infoDictionary;
	return [NSString stringWithFormat:
			@"LegacyTG call log\n"
			@"Client: LegacyTG %@ (%@)\n"
			@"System: iOS %@\n"
			@"Device: %@\n"
			@"Call: %@\n"
			@"Direction: %@\n"
			@"Time: %@\n"
			@"Duration: %ld s\n"
			@"Missed: %@\n"
			@"Chat: %lld\n"
			@"Message: %lld\n",
			info[@"CFBundleShortVersionString"] ?: @"?",
			info[@"CFBundleVersion"] ?: @"?",
			[UIDevice currentDevice].systemVersion ?: @"?",
			[TGDevice modelName] ?: @"?",
			call[@"name"] ?: @"?",
			[call[@"outgoing"] boolValue] ? @"outgoing" : @"incoming",
			TGCallRecordWhen(call[@"date"]),
			(long)[call[@"duration"] integerValue],
			[call[@"missed"] boolValue] ? @"yes" : @"no",
			(long long)[call[@"chatId"] longLongValue],
			(long long)[call[@"messageId"] longLongValue]];
}

/// The debug record: the same facts as JSON, because that is what TDLib
/// forwards and what Telegram's call team reads.
static NSString *TGCallDebugText(NSDictionary *call) {
	NSDictionary *record = @{
		@"client"    : @"LegacyTG",
		@"system"    : [NSString stringWithFormat:@"iOS %@",
						[UIDevice currentDevice].systemVersion ?: @"?"],
		@"device"    : [TGDevice modelName] ?: @"?",
		@"peer"      : call[@"name"] ?: @"?",
		@"outgoing"  : [call[@"outgoing"] boolValue] ? @"yes" : @"no",
		@"missed"    : [call[@"missed"] boolValue] ? @"yes" : @"no",
		@"date"      : call[@"date"] ?: @0,
		@"duration"  : call[@"duration"] ?: @0,
		@"chat_id"   : call[@"chatId"] ?: @0,
		@"message_id": call[@"messageId"] ?: @0,
	};
	NSData *json = [NSJSONSerialization dataWithJSONObject:record options:0 error:NULL];
	if (!json)
		return nil;
	return [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
}

/// Telegram changed a pack. The page re-reads its record so the translated
/// count moves, and a string list it had already read is read again: the
/// update carries only what changed, not a complete pack to draw.
- (void)languagePackStringsChanged:(NSString *)packId {
	if (self.page != TGSettingsPageLanguage)
		return;
	if (!packId.length || ![packId isEqualToString:self.currentLanguage ?: @""])
		return;
	[self loadForPage];
	if (!self.languagePackStrings.count)
		return;
	__weak typeof(self) weakSelf = self;
	[[TGSettingsStore shared] languagePackStrings:packId keys:@[]
								completion:^(NSArray *strings){
		weakSelf.languagePackStrings = strings;
		[weakSelf rebuild];
	}];
}

- (NSArray *)recentCallSections {
	__weak typeof(self) weakSelf = self;
	// The bar's filter belongs to this page, and its English-only titles were
	// what overflowed once the pack supplied "Пропущ.". Size each segment to
	// its own title instead of splitting the bar in two.
	UISegmentedControl *filter =
			(UISegmentedControl *)self.navigationItem.titleView;
	if ([filter isKindOfClass:UISegmentedControl.class] &&
		filter.numberOfSegments == 2){
		NSString *all = TGLocalized(@"All");
		NSString *missed = TGLocalized(@"Missed");
		UIFont *font = TGFontCaption();
		[filter setTitle:all forSegmentAtIndex:0];
		[filter setTitle:missed forSegmentAtIndex:1];
		[filter setTitleTextAttributes:@{NSFontAttributeName : font}
							  forState:UIControlStateNormal];
		// The pack's "Пропущ." is nine characters; the control's equal split
		// cut it. Each segment gets its own measured width and the same
		// narrowed padding, so the whole word is on screen.
		filter.apportionsSegmentWidthsByContent = NO;
		[filter setWidth:TGSettingsSegmentWidth(all, font, TGMetricPadSmall)
		 forSegmentAtIndex:0];
		[filter setWidth:TGSettingsSegmentWidth(missed, font, TGMetricPadSmall)
		 forSegmentAtIndex:1];
		[filter sizeToFit];
	}

	NSArray *displayCalls = self.calls;
	if (self.recentCallsFilter == 1) {
		NSPredicate *pred = [NSPredicate predicateWithBlock:^BOOL(NSDictionary *c, NSDictionary *bindings) {
			return [c[@"missed"] boolValue];
		}];
		displayCalls = [self.calls filteredArrayUsingPredicate:pred];
	}

	// Telegram's switch for its fourth tab sits with the list it shows, so
	// the tab can be turned off from inside it.
	NSDictionary *tabSection = TGSection(nil,
			@"You can add a Calls Tab to the tab bar.", @[
			TGSwitchRow(@"Show Calls Tab", [RootViewController showsCallsTab], ^(BOOL on){
				[RootViewController setShowsCallsTab:on];
			})]);

	NSMutableArray *allSections = [NSMutableArray array];
	NSDictionary *newCallRow = TGAddGlyphRow(TGLocalized(@"New Call"), @"call", ^{
		TGContactsViewController *picker = [[TGContactsViewController alloc] init];
		picker.title = TGLocalized(@"New Call");
		picker.hidesBottomBarWhenPushed = YES;
		picker.onSelectUser = ^(NSDictionary *user) {
			int64_t uid = [user[@"id"] longLongValue];
			if (!uid) return;
			NSString *first = user[@"first_name"] ?: @"";
			NSString *last = user[@"last_name"] ?: @"";
			NSString *name = last.length ? [NSString stringWithFormat:@"%@ %@", first, last] : first;
			[TGCallViewController presentForUserId:uid name:name outgoing:YES];
		};
		[weakSelf.navigationController pushViewController:picker animated:YES];
	});
	[allSections addObject:TGSection(nil, nil, @[newCallRow])];

	NSArray *activeGroupCalls = TGActiveGroupCallsFromChats([TGChatListStore shared].chats);
	if (activeGroupCalls.count) {
		NSMutableArray *groupCallRows = [NSMutableArray array];
		for (NSDictionary *gc in activeGroupCalls) {
			int64_t chatId = [gc[@"chatId"] longLongValue];
			int32_t groupCallId = [gc[@"groupCallId"] intValue];
			NSString *gcTitle = gc[@"title"] ?: TGLocalized(@"Group Call");
			NSString *gcDetail = [gc[@"hasParticipants"] boolValue]
					? TGLocalized(@"Ongoing")
					: TGLocalized(@"Active");
			[groupCallRows addObject:TGSubtitleOpenRow(gcTitle, gcDetail, ^{
				TGGroupCallViewController *vc = [[TGGroupCallViewController alloc]
						initWithChatId:chatId groupCallId:groupCallId];
				vc.hidesBottomBarWhenPushed = YES;
				[weakSelf.navigationController pushViewController:vc animated:YES];
			})];
		}
		[allSections addObject:TGSection(TGLocalized(@"ACTIVE GROUP CALLS"), nil, groupCallRows)];
	}
	[allSections addObject:tabSection];

	// CallListController's empty sentences, under the switch like any other
	// list page's empty text.
	if (!displayCalls.count) {
		[allSections addObject:TGSection(nil, self.recentCallsFilter == 1
				? @"You have no missed calls" : @"Your recent calls will appear here", @[])];
		return allSections;
	}

	NSMutableArray *rows = [NSMutableArray array];
	for (NSDictionary *call in displayCalls){
		BOOL missed = [call[@"missed"] boolValue];
		BOOL outgoing = [call[@"outgoing"] boolValue];
		NSInteger duration = [call[@"duration"] integerValue];
		// Pack words and the chat list's date shapes (time today, weekday
		// this week, date beyond), not English and the locale's 06/11/26.
		NSString *when = TGLocalized(TGUIFormatChatDate([call[@"date"] doubleValue],
				TGOptionNow()));
		NSDictionary *text = TGRecentCallRowText(
				TGLocalized(TGRecentCallKindKey(missed, outgoing)), missed, when,
				duration > 0 ? TGUIFormatCallDuration(duration) : nil);
		NSString *detail = text[@"subtitle"];
#if TG_DEV
		NSString *key = [NSString stringWithFormat:@"%lld:%lld",
				(long long)[call[@"chatId"] longLongValue],
				(long long)[call[@"messageId"] longLongValue]];
		NSArray *already = weakSelf.callDiagnostics[key];
		if (already.count){
			NSMutableArray *done = [NSMutableArray array];
			if ([already containsObject:@"log"])
				[done addObject:@"log sent"];
			if ([already containsObject:@"debug"])
				[done addObject:@"debug sent"];
			if (done.count)
				detail = [NSString stringWithFormat:@"%@ · %@", detail,
						[done componentsJoinedByString:@", "]];
		}
#endif

		// The shared person row, as Blocked Users and every list of people:
		// the photo, the name (red for a missed call), the call line under it.
		int64_t userId = [call[@"userId"] longLongValue];
		NSMutableDictionary *row = TGPeerRow(userId ? @(userId) : nil,
				call[@"name"] ?: @"", detail, ^{
			if (userId)
				[TGCallViewController presentForUserId:userId name:call[@"name"] outgoing:YES];
		});
		row[TGRowAvatarUser] = @YES;
		// CallListCallItem: the date at the trailing edge, then the info
		// button, which opens the person's profile (official openInfo).
		row[TGRowAccessory] = text[@"trailing"];
		if (userId){
			NSString *name = call[@"name"] ?: @"";
			row[TGRowInfoTap] = [^{
				TGProfileViewController *profile = [[TGProfileViewController alloc]
						initWithChatId:userId userId:userId title:name];
				// ponytail: the ten newest loaded calls; official groups one
				// row's calls and shows that group.
				NSArray *theirs = [weakSelf.calls filteredArrayUsingPredicate:
						[NSPredicate predicateWithFormat:@"userId == %@", @(userId)]];
				profile.callMessages = [theirs subarrayWithRange:
						NSMakeRange(0, MIN(theirs.count, (NSUInteger)10))];
				profile.hidesBottomBarWhenPushed = YES;
				[weakSelf.navigationController pushViewController:profile animated:YES];
			} copy];
		}
		if (missed)
			row[TGRowTitleColour] = [[TGTheme shared] destructiveColour];
		[rows addObject:row];
	}
	if (self.recentCallsNextOffset.length){
		NSString *offset = self.recentCallsNextOffset;
		[rows addObject:TGActionRow(TGLocalized(@"Load More"), ^{
			[[TGSettingsStore shared] recentCallsFromOffset:offset
												 completion:^(NSArray *more, NSString *next){
				TGSettingsViewController *me = weakSelf;
				if (!me) return;
				if (more.count)
					me.calls = [me.calls arrayByAddingObjectsFromArray:more];
				me.recentCallsNextOffset = next ?: @"";
				[me rebuild];
			}];
		})];
	}
	[allSections addObject:TGSection(nil, nil, rows)];
	return allSections;
}

#if TG_DEV
/// A finished call leaves a message, and that message is an InputCall. The
/// action sheet offers the two diagnostics TDLib accepts for one, and shows
/// Telegram's own sentence when it refuses - a user account usually is.
- (void)runRecentCallActionFor:(NSDictionary *)call {
	NSString *name = call[@"name"] ?: @"Call";
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:@[@"Send Call Log", @"Send Debug Information"]
						title:name
					  message:[NSString stringWithFormat:@"%@ · %@",
							  [call[@"missed"] boolValue] ? @"Missed" : ([call[@"outgoing"] boolValue] ? @"Outgoing" : @"Incoming"),
							  TGCallRecordWhen(call[@"date"])]
			 destructiveIndex:-1
					   inView:self.view
					 onChoice:^(NSInteger index){
		int64_t chatId = [call[@"chatId"] longLongValue];
		int64_t messageId = [call[@"messageId"] longLongValue];
		if (!chatId || !messageId){
			[TGAlertSheet showMessage:@"This call record has no message to report."
								title:name inView:weakSelf.view];
			return;
		}
		if (index == 0){
			NSString *log = TGCallLogText(call);
			[[TGSettingsStore shared] sendCallLog:log forMessage:messageId inChat:chatId
								completion:^(BOOL ok, NSString *error){
				if (ok)
					[weakSelf noteCallDiagnostic:@"log" forCall:call];
				[TGAlertSheet showMessage:(ok ? @"Telegram accepted the call log."
						: (error ?: @"An error occurred."))
									title:@"Send Call Log" inView:weakSelf.view];
			}];
			return;
		}
		NSString *debug = TGCallDebugText(call);
		if (!debug.length){
			[TGAlertSheet showMessage:@"The debug record could not be encoded."
								title:name inView:weakSelf.view];
			return;
		}
		[[TGSettingsStore shared] sendCallDebugInformation:debug
										forMessage:messageId
											inChat:chatId
										completion:^(BOOL ok, NSString *error){
			if (ok)
				[weakSelf noteCallDiagnostic:@"debug" forCall:call];
			[TGAlertSheet showMessage:(ok ? @"Telegram accepted the debug information."
					: (error ?: @"An error occurred."))
								title:@"Send Debug Information" inView:weakSelf.view];
		}];
	}];
}
#endif


@end
