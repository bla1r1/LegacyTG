//
// TGSettingsFormatting.h - the value formatting the settings pages share.
//
// Kept apart from the row model so the host tests can compile it without
// UIKit or TGClient.
//
#ifndef TGSETTINGSFORMATTING_H
#define TGSETTINGSFORMATTING_H

#import <Foundation/Foundation.h>
#include <math.h>
#import "TGLocalization.h"
#import "TGThemeTypes.h"
#import "TGThemeList.h"
#import "TGUIFormat.h"
#import "TGStyle.h"
#import "TGRows.h"

/// The auto-download value as official's autodownloadDataSizeString makes it:
/// a whole number of MB from 10 MB up, one decimal below that, and the app
/// language's decimal separator. "121,5 МБ" was wider than the value column
/// beside "Using Wi-Fi"; "121 МБ" fits.
static inline NSString *TGSettingsAutoDownloadBytesForLanguage(long long bytes,
															   NSString *language) {
	if (bytes <= 0)
		return TGLocalized(@"Off");
	NSString *code = language.length ? language : @"en";
	NSLocale *locale = [NSLocale localeWithLocaleIdentifier:code];
	NSString *separator = [locale objectForKey:NSLocaleDecimalSeparator] ?: @".";
	NSString *unit;
	long long whole;
	long long fraction = 0;
	if (bytes >= 1024LL * 1024 * 1024){
		unit = @"GB";
		whole = bytes / (1024LL * 1024 * 1024);
		fraction = (bytes % (1024LL * 1024 * 1024)) / (1024LL * 1024 * 102);
	} else if (bytes >= 1024 * 1024){
		unit = @"MB";
		whole = bytes / (1024 * 1024);
		fraction = (bytes % (1024 * 1024)) / (1024 * 102);
		if (whole >= 10)
			fraction = 0;
	} else if (bytes >= 1024){
		unit = @"KB";
		whole = bytes / 1024;
	} else {
		return TGLocalizedFormat(@"%@ B",
				[NSString stringWithFormat:@"%lld", bytes]);
	}
	if (fraction == 10){
		fraction = 9;
	}
	while (fraction != 0 && fraction % 10 == 0)
		fraction /= 10;
	NSString *number = fraction > 0
			? [NSString stringWithFormat:@"%lld%@%lld", whole, separator, fraction]
			: [NSString stringWithFormat:@"%lld", whole];
	return TGLocalizedFormat([@"%@ " stringByAppendingString:TGLocalized(unit)],
			number);
}

static inline NSString *TGSettingsAutoDownloadBytes(long long bytes) {
	return TGSettingsAutoDownloadBytesForLanguage(bytes, TGAppLanguage());
}

/// A segmented-control segment wide enough for the translated title plus the
/// control's own side inset. "Пропущ." was clipped because the control split
/// the bar in half; each segment now gets its own measured width.
static inline CGFloat TGSettingsSegmentWidth(NSString *title, UIFont *font,
											 CGFloat horizontalPadding) {
	if (!title.length)
		return TGMetricZero;
	UIFont *face = font ?: TGFontCaption();
	return ceilf([title sizeWithFont:face].width) +
			TGDoubled(horizontalPadding);
}

/// A capability row on This Device: the feature name and On (in the online
/// green, applied by the screen) or the reason it is unavailable.
static inline NSDictionary *TGDeviceCapabilityRowModel(NSString *name,
													   BOOL available,
													   NSString *requirement) {
	NSString *detail = available ? TGLocalized(@"On")
			: TGLocalized(requirement ?: @"");
	return TGTapRow(TGLocalized(name ?: @""), detail, nil);
}

/// The storage page's category rows: "Photos  42.3%" over the size, with the
/// panel's check state. The screen adds the chart-coloured disc; the model
/// keeps the order, the share and the selection rule testable.
static inline NSArray *TGSettingsStorageCategoryRowModels(NSArray *categories,
														  long long total,
														  NSSet *selectedKinds) {
	NSMutableArray *rows = [NSMutableArray array];
	for (NSDictionary *category in categories){
		long long bytes = [category[@"bytes"] longLongValue];
		double share = total > 0 ? (bytes / (double)total) * 100.0 : 0;
		NSString *title = [NSString stringWithFormat:@"%@  %.1f%%",
				category[@"name"] ?: @"", share];
		NSArray *kinds = category[@"kinds"] ?: @[];
		BOOL allSelected = kinds.count > 0;
		for (NSString *kind in kinds)
			if (![selectedKinds containsObject:kind]){
				allSelected = NO;
				break;
			}
		NSMutableDictionary *row = [TGCheckRow(title, TGBytes(bytes),
				allSelected, nil) mutableCopy];
		row[@"storageKinds"] = kinds;
		[rows addObject:row];
	}
	return rows;
}

#pragma mark - usernames

/// The field lets people type the leading @ they see on every link. The case
/// is kept: it is how the name is shown, and lowering it changed "@Durov" to
/// "@durov" on save. TDLib compares without case, and so do the checks below.
static inline NSString *TGUsernameNormalized(NSString *text) {
	NSString *trimmed = [text ?: @"" stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if ([trimmed hasPrefix:@"@"])
		trimmed = [trimmed substringFromIndex:1];
	return trimmed;
}

/// What official finds wrong before asking the server, in its order
/// (checkAddressNameFormat): a digit or "_" first, any character outside
/// a-z 0-9 _, "_" last, then fewer than 5 characters. nil for a good name.
static inline NSString *TGUsernameFormatProblem(NSString *name) {
	NSUInteger length = name.length;
	for (NSUInteger i = 0; i < length; i++){
		unichar c = [name characterAtIndex:i];
		BOOL digit = c >= '0' && c <= '9';
		BOOL letter = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z');
		if (digit && i == 0)
			return @"startsWithNumber";
		if (c == '_'){
			if (i == 0)
				return @"startsWithUnderscore";
			if (i == length - 1)
				return @"endsWithUnderscore";
		} else if (!digit && !letter)
			return @"invalidCharacters";
	}
	return length < 5 ? @"tooShort" : nil;
}

/// Empty and unchanged text need no request. The rest is one check per pause
/// in the field, not one per keystroke.
static inline BOOL TGUsernameShouldCheck(NSString *typed, NSString *current) {
	NSString *normalized = TGUsernameNormalized(typed);
	return normalized.length > 0 &&
			[normalized caseInsensitiveCompare:TGUsernameNormalized(current)] != NSOrderedSame;
}

/// The line under the username field, in official's words (Username.*).
static inline NSString *TGUsernameAvailabilityText(NSString *result,
												   NSString *username) {
	if ([result isEqualToString:@"checking"])
		return TGLocalized(@"Checking username...");
	if ([result isEqualToString:@"ok"])
		return TGLocalizedFormat(@"%@ is available.", username ?: @"");
	if ([result isEqualToString:@"occupied"])
		return TGLocalized(@"Sorry, this username is already taken.");
	if ([result isEqualToString:@"purchasable"])
		return TGLocalized(@"This username is already taken. However, it is currently available for purchase.");
	if ([result isEqualToString:@"tooShort"])
		return TGLocalized(@"A username must have at least 5 characters.");
	if ([result isEqualToString:@"startsWithNumber"])
		return TGLocalized(@"Sorry, a username can't start with a number.");
	if ([result isEqualToString:@"startsWithUnderscore"])
		return TGLocalized(@"Sorry, a username can't start with an underscore.");
	if ([result isEqualToString:@"endsWithUnderscore"])
		return TGLocalized(@"Sorry, a username can't end with an underscore.");
	return TGLocalized(@"Sorry, this username is invalid.");
}

/// A reply belongs to the text that asked for it. Typing on while a check is
/// in flight must not paint the old answer under the new name.
static inline BOOL TGUsernameAnswerStillApplies(NSString *answerFor,
												NSString *current) {
	return [TGUsernameNormalized(answerFor) caseInsensitiveCompare:
			TGUsernameNormalized(current)] == NSOrderedSame;
}

#pragma mark - notifications

/// getChatNotificationSettingsExceptions is asked once for the whole account;
/// the category page keeps the chats that belong to its scope. A channel is a
/// supergroup with is_channel, so groups exclude it explicitly.
static inline NSArray *TGNotificationExceptionsForScope(NSArray *chats,
														NSString *scope) {
	BOOL channels = [scope isEqualToString:@"channels"];
	BOOL groups = [scope isEqualToString:@"groups"];
	NSMutableArray *out = [NSMutableArray array];
	for (NSDictionary *chat in chats){
		if (![chat isKindOfClass:NSDictionary.class])
			continue;
		BOOL isChannel = [chat[@"isChannel"] boolValue];
		BOOL isGroup = [chat[@"isGroup"] boolValue];
		BOOL matches = channels ? isChannel
				: (groups ? (isGroup && !isChannel) : (!isGroup && !isChannel));
		if (matches)
			[out addObject:chat];
	}
	[out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b){
		NSString *left = [a[@"title"] isKindOfClass:NSString.class]
				? a[@"title"] : @"";
		NSString *right = [b[@"title"] isKindOfClass:NSString.class]
				? b[@"title"] : @"";
		return [left caseInsensitiveCompare:right];
	}];
	return out;
}

/// Official counts a mute this long as for ever (NotificationsPeerCategory-
/// Controller: until >= Int32.max - 1); the client mutes for 365 days.
#define TGNotificationMuteForeverSeconds (365 * 24 * 3600)

/// The state line under an exception's name, as official builds it: the mute
/// state, then a custom sound and a fixed preview while the chat still rings.
static inline NSString *TGNotificationExceptionDetailAt(NSDictionary *chat,
														NSTimeInterval now) {
	NSDictionary *settings = chat[@"notificationSettings"];
	if (![settings isKindOfClass:NSDictionary.class])
		settings = @{};
	NSMutableArray *parts = [NSMutableArray array];
	NSInteger muteFor = [settings[@"mute_for"] integerValue];
	BOOL muted = NO;
	if (![settings[@"use_default_mute_for"] boolValue]){
		if (muteFor >= TGNotificationMuteForeverSeconds){
			muted = YES;
			[parts addObject:TGLocalized(@"Always Off")];
		} else if (muteFor > 0){
			NSDate *until = [NSDate dateWithTimeIntervalSince1970:now + muteFor];
			NSCalendar *calendar = [NSCalendar currentCalendar];
			NSUInteger day = NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay;
			BOOL today = [[calendar dateFromComponents:[calendar components:day fromDate:until]]
					isEqualToDate:[calendar dateFromComponents:[calendar components:day
							fromDate:[NSDate dateWithTimeIntervalSince1970:now]]]];
			NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
			formatter.dateFormat = today ? @"HH:mm" : @"E, d MMM HH:mm";
			[parts addObject:TGLocalizedFormat(@"Muted until %@",
					[formatter stringFromDate:until])];
		} else {
			[parts addObject:TGLocalized(@"Always On")];
		}
	}
	if (!muted){
		if ([settings[@"use_default_sound"] isKindOfClass:NSNumber.class]
				&& ![settings[@"use_default_sound"] boolValue])
			[parts addObject:TGLocalized(@"Sound: Custom")];
		if ([settings[@"use_default_show_preview"] isKindOfClass:NSNumber.class]
				&& ![settings[@"use_default_show_preview"] boolValue])
			[parts addObject:[settings[@"show_preview"] boolValue]
					? TGLocalized(@"Show Preview") : TGLocalized(@"Hide Preview")];
	}
	return [parts componentsJoinedByString:@", "];
}

/// What an exception page's Done writes, laid over the chat's record by the
/// store. `mode`, `preview` and `stories` are 1 on, 2 off, 0 left at default;
/// `soundId` nil puts the chat back on its category's sound.
static inline NSDictionary *TGNotificationExceptionChanges(NSInteger mode, NSInteger preview,
		NSInteger stories, NSNumber *soundId) {
	NSMutableDictionary *changes = [NSMutableDictionary dictionary];
	if (mode){
		changes[@"use_default_mute_for"] = @NO;
		changes[@"mute_for"] = @(mode == 2 ? TGNotificationMuteForeverSeconds : 0);
	}
	if (preview){
		changes[@"use_default_show_preview"] = @NO;
		changes[@"show_preview"] = @(preview == 1);
	}
	if (stories){
		changes[@"use_default_mute_stories"] = @NO;
		changes[@"mute_stories"] = @(stories == 2);
	}
	if (soundId){
		changes[@"use_default_sound"] = @NO;
		changes[@"sound_id"] = soundId;
	} else {
		changes[@"use_default_sound"] = @YES;
	}
	return changes;
}

static inline NSString *TGNotificationExceptionDetail(NSDictionary *chat) {
	return TGNotificationExceptionDetailAt(chat, [[NSDate date] timeIntervalSince1970]);
}

/// The value of a sound row. TDLib's sound_id is -1 for the app's default and
/// 0 for no sound; anything else is one of the saved sounds.
static inline NSString *TGNotificationSoundTitle(int64_t soundId, NSArray *savedSounds) {
	if (soundId == 0)
		return TGLocalized(@"None");
	if (soundId == -1)
		return TGLocalized(@"Default");
	for (NSDictionary *sound in savedSounds){
		if ([sound isKindOfClass:NSDictionary.class] && [sound[@"id"] longLongValue] == soundId){
			NSString *title = sound[@"title"];
			return [title isKindOfClass:NSString.class] && title.length
					? title : TGLocalized(@"Custom Sound");
		}
	}
	return TGLocalized(@"Custom Sound");
}

/// The reactions row on Notifications: which of the two sources are on, the
/// way official lists them under the title.
static inline NSString *TGReactionSourcesSummary(NSDictionary *settings) {
	NSMutableArray *parts = [NSMutableArray array];
	NSString *messages = settings[@"message_reaction_source"][@"@type"];
	NSString *stories = settings[@"story_reaction_source"][@"@type"];
	if (![messages isEqualToString:@"reactionNotificationSourceNone"])
		[parts addObject:TGLocalized(@"Messages")];
	if (![stories isEqualToString:@"reactionNotificationSourceNone"])
		[parts addObject:TGLocalized(@"Stories")];
	return [parts componentsJoinedByString:@", "];
}

/// "From My Contacts" or "From Everyone" under a reaction source switch.
static inline NSString *TGReactionSourceText(NSDictionary *source) {
	NSString *type = [source isKindOfClass:NSDictionary.class] ? source[@"@type"] : nil;
	if ([type isEqualToString:@"reactionNotificationSourceNone"])
		return nil;
	return [type isEqualToString:@"reactionNotificationSourceContacts"]
			? TGLocalized(@"From My Contacts") : TGLocalized(@"From Everyone");
}

#pragma mark - proxy status

/// One line on a proxy row. The active proxy speaks about the connection; the
/// saved ones name their type and what the ping said.
static inline NSString *TGProxyRowStatusText(BOOL active, BOOL checking,
											 double pingSeconds,
											 NSString *typeName) {
	NSString *kind = typeName.length ? typeName : @"Proxy";
	NSString *connected = TGLocalizedKey(@"SocksProxySetup_ProxyStatusConnected",
			@"connected");
	NSString *connecting = TGLocalizedKey(@"SocksProxySetup_ProxyStatusConnecting",
			@"connecting");
	if (active){
		if (checking)
			return connecting;
		if (pingSeconds < 0)
			return connected;
		NSString *ping = TGLocalizedFormat(@"%@ ms ping",
				[NSString stringWithFormat:@"%ld",
						(long)llround(pingSeconds * 1000.0)]);
		return [NSString stringWithFormat:@"%@, %@", connected, ping];
	}
	if (checking)
		return [NSString stringWithFormat:@"%@, %@", kind,
				TGLocalized(@"not tested")];
	if (pingSeconds < 0)
		return [NSString stringWithFormat:@"%@, %@", kind,
				TGLocalized(@"unavailable")];
	NSString *ping = TGLocalizedFormat(@"%@ ms ping",
			[NSString stringWithFormat:@"%ld", (long)llround(pingSeconds * 1000.0)]);
	return [NSString stringWithFormat:@"%@, %@", kind, ping];
}

/// The reset-account date uses the app's own scheduled-message formatter, so
/// it follows the selected language instead of the phone's medium/short
/// NSDateFormatter styles.
static inline NSString *TGSettingsDateTimeText(double stamp, NSTimeInterval now) {
	if (stamp <= 0)
		return @"—";
	return TGUIFormatScheduledWhen(stamp, now);
}

/// The account's inactivity lifetime, from the months the menu offers to the
/// days TDLib stores. A year is 365 days and 18 months is 548, so the stored
/// value round-trips through the display mapping below without drifting.
static inline NSInteger TGSettingsAccountTtlDaysForMonths(NSInteger months) {
	switch (months){
		case 1:  return 30;
		case 3:  return 90;
		case 6:  return 180;
		case 12: return 365;
		case 18: return 548;
		case 24: return 730;
		default: return months * 365 / 12;
	}
}

/// The months a stored lifetime came from. 540 and 548 both mean 18 months:
/// older builds wrote 540 and the official client writes 548.
static inline NSInteger TGSettingsAccountTtlMonthsForDays(NSInteger days) {
	switch (days){
		case 30:  return 1;
		case 90:  return 3;
		case 180: return 6;
		case 365: return 12;
		case 540: case 548: return 18;
		case 730: return 24;
		default: return 0;
	}
}

/// The away-for row's value. Until Telegram has answered, zero is unknown
/// rather than Off, so the caller passes whether the answer has arrived.
static inline NSString *TGSettingsAccountTtlLabel(NSInteger days, BOOL loaded) {
	if (!loaded)
		return @"Loading...";
	if (days <= 0)
		return @"Off";
	NSInteger months = TGSettingsAccountTtlMonthsForDays(days);
	if (months == 1)
		return TGLocalizedPluralValue(@"%@ month", @"%@ months", @"1", 1);
	if (months == 12)
		return TGLocalizedPluralValue(@"%@ year", @"%@ years", @"1", 1);
	if (months == 24)
		return TGLocalizedPluralValue(@"%@ year", @"%@ years", @"2", 2);
	if (months > 0)
		return TGLocalizedPluralValue(@"%@ month", @"%@ months",
				[NSString stringWithFormat:@"%ld", (long)months], months);
	return TGLocalizedPluralValue(@"%@ day", @"%@ days",
			[NSString stringWithFormat:@"%ld", (long)days], days);
}

/// The Devices row: the total when there is another session, Add Device when
/// the account has only this one. "1" would claim a session that is not there.
static inline NSString *TGSettingsDevicesValue(NSInteger otherSessions) {
	if (otherSessions <= 0)
		return @"Add Device";
	return [NSString stringWithFormat:@"%ld", (long)(otherSessions + 1)];
}

/// In the proxy list row 0 is the Use Proxy switch and the last row is Add
/// Proxy; only the saved proxies between them can be deleted.
static inline BOOL TGSettingsProxyRowEditable(NSInteger row, NSInteger proxyCount) {
	return row >= 1 && row <= proxyCount;
}

/// A Saved Messages tap waits while the account record is still arriving, but
/// only while the screen is on top and only for a bounded number of attempts.
static inline BOOL TGSettingsSavedMessagesShouldRetry(NSInteger retries,
													  BOOL onScreen) {
	return onScreen && retries < 20;
}

/// A storage category toggles every kind it contains: tapping a partly
/// selected panel selects the rest, tapping a complete one clears it.
static inline void TGSettingsToggleKinds(NSMutableSet *selected, NSArray *kinds) {
	if (!kinds.count)
		return;
	BOOL all = YES;
	for (NSString *kind in kinds)
		if (![selected containsObject:kind]){
			all = NO;
			break;
		}
	if (all)
		for (NSString *kind in kinds)
			[selected removeObject:kind];
	else
		[selected addObjectsFromArray:kinds];
}

/// The bytes the current selection covers. A category is counted once, even
/// when several of its kinds are selected.
static inline long long TGSettingsSelectedBytes(NSArray *categories,
												NSSet *selectedKinds) {
	long long bytes = 0;
	for (NSDictionary *category in categories){
		for (NSString *kind in category[@"kinds"])
			if ([selectedKinds containsObject:kind]){
				bytes += [category[@"bytes"] longLongValue];
				break;
			}
	}
	return bytes;
}

/// A privacy rule value from TDLib ("everybody", "contacts (+4)") as the
/// pack's row label. The count keeps its own template so the exception
/// suffixes translate.
static inline NSString *TGPrivacyLabel(NSString *value) {
	if (!value.length) return @"Loading...";
	NSString *base = value;
	NSInteger count = 0;
	BOOL minus = NO;
	NSRange open = [value rangeOfString:@" ("];
	if (open.location != NSNotFound){
		base = [value substringToIndex:open.location];
		NSString *suffix = [value substringFromIndex:NSMaxRange(open)];
		minus = [suffix hasPrefix:@"-"];
		NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
		NSString *number = [[suffix componentsSeparatedByCharactersInSet:
				[digits invertedSet]] componentsJoinedByString:@""];
		count = number.integerValue;
	}
	NSString *label = base;
	if ([base isEqualToString:@"everybody"]) label = @"Everybody";
	else if ([base isEqualToString:@"contacts"]) label = @"My Contacts";
	else if ([base isEqualToString:@"nobody"]) label = @"Nobody";
	if (!count)
		return label;
	if (minus)
		return TGLocalizedFormat([label stringByAppendingString:@" (-%@)"],
				[NSString stringWithFormat:@"%ld", (long)count]);
	return TGLocalizedFormat([label stringByAppendingString:@" (+%@)"],
			[NSString stringWithFormat:@"%ld", (long)count]);
}

#pragma mark - Appearance

/// The five physical textures the app has always drawn itself, in the order
/// the old wallpaper list showed them. Their ids are stable strings because a
/// grid mixes them with server backgrounds, whose ids are numbers.
static inline NSArray *TGSettingsLocalWallpaperItems(void) {
	return @[
		@{@"id" : @"local:paper-grain", @"title" : @"Paper Grain",
		  @"localWallpaperType" : @(TGWallpaperTypePaperGrain)},
		@{@"id" : @"local:pinstripes", @"title" : @"Pinstripes",
		  @"localWallpaperType" : @(TGWallpaperTypePinstripes)},
		@{@"id" : @"local:classic-linen", @"title" : @"Classic Linen",
		  @"localWallpaperType" : @(TGWallpaperTypeLinen)},
		@{@"id" : @"local:parchment", @"title" : @"Parchment",
		  @"localWallpaperType" : @(TGWallpaperTypeParchment)},
		@{@"id" : @"local:game-center-felt", @"title" : @"Game Center Felt",
		  @"localWallpaperType" : @(TGWallpaperTypeFelt)},
	];
}

/// The wallpaper gallery model: the app's own textures first, then the
/// account's installed backgrounds. The caller puts the active theme's
/// wallpaper in front of this list.
static inline NSArray *TGSettingsWallpaperGridItems(NSArray *localItems,
													NSArray *serverItems) {
	NSMutableArray *items = [NSMutableArray array];
	[items addObjectsFromArray:localItems ?: @[]];
	[items addObjectsFromArray:serverItems ?: @[]];
	return items;
}

/// The sample conversation in ThemeSettingsChatPreviewItem. The four strings
/// are the official pack keys, not the account's own name or an old preview
/// sentence: that is why they translate on a Ukrainian or Russian phone.
static inline NSDictionary *TGSettingsAppearancePreviewTexts(void) {
	return @{
		@"author"   : TGLocalized(@"Zakhar"),
		@"reply"    : TGLocalized(@"Good morning! 👋"),
		@"incoming" : TGLocalized(@"It's almost noon..."),
		@"outgoing" : TGLocalized(@"It's morning in Tokyo 😎"),
	};
}

/// Official section headers are uppercased after the pack lookup, not before:
/// the pack stores "Select Theme" in title case, and ThemePickerController
/// calls .uppercased() on the translated value.
static inline NSString *TGSettingsHeaderText(NSString *english) {
	return [TGLocalized(english) uppercaseString];
}

/// ThemeSettingsController inserts .builtin(.dayClassic) at the front of the
/// chat theme list. The carousel and the Chat Themes grid therefore show one
/// Classic card before the server's emoji themes.
static inline NSDictionary *TGSettingsClassicThemeEntry(void) {
	return @{@"id" : @"classic", @"name" : @"Classic", @"dark" : @NO,
			 @"emoji" : @NO};
}

static inline NSArray *TGSettingsThemesWithClassic(NSArray *themes) {
	NSMutableArray *result = [NSMutableArray arrayWithObject:
			TGSettingsClassicThemeEntry()];
	for (NSDictionary *entry in themes){
		if (![entry isKindOfClass:NSDictionary.class])
			continue;
		if ([entry[@"id"] isEqualToString:@"classic"])
			continue;
		[result addObject:entry];
	}
	return result;
}

/// The Chat Themes page order, matching ThemePickerController: the server's
/// emoji themes are the grid under "Select Theme"; the base themes sit under
/// the preview, because they are what "Create Your Own Theme" edits. Kept as
/// data so the host test can pin the two sections without UIKit.
static inline NSArray *TGSettingsChatThemesModel(NSArray *emojiThemes,
												 NSArray *baseThemes,
												 NSString *currentThemeId) {
	return @[
		@{
			@"kind"   : @"emojiGrid",
			@"header" : @"Select Theme",
			@"themes" : emojiThemes ?: @[],
		},
		@{
			@"kind"    : @"customTheme",
			@"header"  : @"Create Your Own Theme",
			@"themes"  : baseThemes ?: @[],
			@"current" : currentThemeId ?: @"",
		},
	];
}

static inline NSString *TGSettingsAutoNightModeLabel(NSUserDefaults *defaults) {
	return TGSettingsAutoNightMode(defaults) == TGSettingsAutoNightModeScheduled
			? TGLocalized(@"Scheduled") : TGLocalized(@"Disabled");
}

/// A stored minute of day as the phone's own short time ("22:00", "10 PM").
static inline NSString *TGSettingsAutoNightTimeText(NSInteger minutes) {
	if (minutes < 0 || minutes >= 24 * 60)
		minutes = 0;
	NSCalendar *calendar = [NSCalendar currentCalendar];
	NSDateComponents *today = [calendar components:(NSYearCalendarUnit |
			NSMonthCalendarUnit | NSDayCalendarUnit) fromDate:[NSDate date]];
	today.hour = minutes / 60;
	today.minute = minutes % 60;
	today.second = 0;
	NSDate *date = [calendar dateFromComponents:today] ?: [NSDate date];
	return [NSDateFormatter localizedStringFromDate:date
										  dateStyle:NSDateFormatterNoStyle
										  timeStyle:NSDateFormatterShortStyle];
}

/// getInstalledBackgrounds is asked for one side of the theme, but a list can
/// still carry both. Keep the side the caller is drawing; entries without a
/// side are kept rather than silently disappearing from the grid.
static inline NSArray *TGSettingsBackgroundsForDarkTheme(NSArray *backgrounds,
														 BOOL darkTheme) {
	NSMutableArray *kept = [NSMutableArray array];
	for (NSDictionary *background in backgrounds){
		if (![background isKindOfClass:NSDictionary.class])
			continue;
		id side = background[@"isDark"];
		if ([side isKindOfClass:NSNumber.class] &&
			[side boolValue] != darkTheme)
			continue;
		[kept addObject:background];
	}
	return kept;
}

/// The one grid cell with the check, by the rule the chat draws with: a chosen
/// texture or photo first, then Telegram's default, then the theme picture.
/// "isDefault" is not it: TDLib sets it on every stock background.
static inline BOOL TGSettingsBackgroundIsCurrent(NSDictionary *background,
		int64_t currentId, TGWallpaperType chosen) {
	if ([background[@"themeWallpaper"] boolValue])
		return chosen == TGWallpaperTypeNone && currentId == 0;
	NSNumber *localType = background[@"localWallpaperType"];
	if ([localType isKindOfClass:NSNumber.class])
		return chosen == (TGWallpaperType)localType.integerValue;
	return chosen == TGWallpaperTypeNone && currentId != 0
			&& [background[@"id"] longLongValue] == currentId;
}

#endif // TGSETTINGSFORMATTING_H
