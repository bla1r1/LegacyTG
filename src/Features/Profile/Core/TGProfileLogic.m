#import "TGProfileLogic.h"
#import "TGStatusText.h"
#import "TGContactsStore.h"
#import "TGServiceMessageText.h"
#import "TGRows.h"
#import "TGBadge.h"
#import "TGLocalization.h"
#import "TGUIFormat.h"
#import "TGGroupLogic.h"

static NSString *TGProfileTrimmed(NSString *text) {
	if (![text isKindOfClass:NSString.class])
		return nil;
	return [text stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

NSString *TGProfileShortLinkText(NSString *link) {
	NSString *text = TGProfileTrimmed(link);
	if (!text.length)
		return nil;

	NSString *rest = text;
	NSString *lower = text.lowercaseString;
	NSRange scheme = [text rangeOfString:@"://"];
	if (scheme.location != NSNotFound){
		NSString *name = [[text substringToIndex:scheme.location] lowercaseString];
		rest = [text substringFromIndex:NSMaxRange(scheme)];
		// tg://resolve?domain=name is the share format the older clients
		// hand out; the card prints the t.me address everyone can read.
		if ([name isEqualToString:@"tg"] && [rest hasPrefix:@"resolve"]){
			NSRange domain = [rest rangeOfString:@"domain="];
			if (domain.location != NSNotFound){
				NSString *username = [rest substringFromIndex:NSMaxRange(domain)];
				username = [username componentsSeparatedByString:@"&"].firstObject;
				if (username.length)
					return [@"https://t.me/" stringByAppendingString:username];
			}
		}
	}

	if ([rest.lowercaseString hasPrefix:@"www."])
		rest = [rest substringFromIndex:4];

	BOOL hadScheme = (scheme.location != NSNotFound);
	BOOL telegramHost = NO;
	NSArray *hosts = @[@"t.me/", @"telegram.me/", @"telegram.dog/", @"telegram.org/"];
	for (NSString *host in hosts){
		if ([rest.lowercaseString hasPrefix:host]){
			rest = [rest substringFromIndex:host.length];
			telegramHost = YES;
			break;
		}
	}
	if (hadScheme && !telegramHost)
		return text;

	while ([rest hasPrefix:@"/"])
		rest = [rest substringFromIndex:1];
	if ([rest hasPrefix:@"@"])
		rest = [rest substringFromIndex:1];
	if (!rest.length)
		return nil;
	return [@"https://t.me/" stringByAppendingString:rest];
}

/// "09:00 – 18:00", "open 24 hours" or "closed" for one day of a week of
/// minute ranges counted from Monday 00:00 (dayBusinessHoursText).
static NSString *TGBusinessDayText(NSArray *intervals, NSInteger day) {
	NSInteger dayStart = day * 1440, dayEnd = dayStart + 1440;
	NSMutableArray *parts = [NSMutableArray array];
	for (NSDictionary *range in intervals){
		NSInteger start = [range[@"start_minute"] integerValue], end = [range[@"end_minute"] integerValue];
		if (end <= dayStart || start >= dayEnd)
			continue;
		if (start <= dayStart && end >= dayEnd)
			return TGLocalized(@"open 24 hours");
		NSInteger a = MAX(start, dayStart) % 1440, b = MIN(end, dayEnd) % 1440;
		[parts addObject:[NSString stringWithFormat:@"%02ld:%02ld – %02ld:%02ld",
				(long)(a / 60), (long)(a % 60), (long)(b / 60), (long)(b % 60)]];
	}
	return parts.count ? [parts componentsJoinedByString:@", "] : TGLocalized(@"closed");
}

/// Wall clock of `when` in a zone `offset` seconds east of GMT.
static struct tm TGBusinessClock(NSTimeInterval when, NSInteger offset) {
	time_t shifted = (time_t)when + offset;
	struct tm parts;
	gmtime_r(&shifted, &parts);
	return parts;
}

static NSArray *TGBusinessIntervals(NSDictionary *businessInfo, NSString *key) {
	NSDictionary *hours = [businessInfo[key] isKindOfClass:NSDictionary.class] ? businessInfo[key] : nil;
	return [hours[@"opening_hours"] isKindOfClass:NSArray.class] ? hours[@"opening_hours"] : nil;
}

NSDictionary *TGBusinessHoursRow(NSDictionary *businessInfo, NSTimeInterval now, BOOL theirZone) {
	if (![businessInfo isKindOfClass:NSDictionary.class])
		return nil;
	NSArray *mine = TGBusinessIntervals(businessInfo, @"local_opening_hours");
	NSArray *theirs = TGBusinessIntervals(businessInfo, @"opening_hours");
	NSTimeZone *zone = [NSTimeZone localTimeZone];
	if (theirZone && theirs.count){
		NSString *name = businessInfo[@"opening_hours"][@"time_zone_id"];
		zone = ([name isKindOfClass:NSString.class] ? [NSTimeZone timeZoneWithName:name] : nil) ?: zone;
	}
	NSInteger offset = [zone secondsFromGMTForDate:[NSDate dateWithTimeIntervalSince1970:now]];
	NSArray *intervals = theirZone && theirs.count ? theirs : mine;
	if (!intervals.count)
		return nil;
	static NSString *const names[] = {@"Monday", @"Tuesday", @"Wednesday", @"Thursday",
			@"Friday", @"Saturday", @"Sunday"};
	NSMutableArray *week = [NSMutableArray arrayWithCapacity:7];
	for (NSInteger day = 0; day < 7; day++)
		[week addObject:[NSString stringWithFormat:@"%@: %@", TGLocalized(names[day]),
				TGBusinessDayText(intervals, day)]];
	// Each list is written in its own zone; today is that zone's weekday.
	struct tm parts = TGBusinessClock(now, offset);
	NSInteger today = (parts.tm_wday + 6) % 7;
	NSInteger closeIn = [businessInfo[@"next_close_in"] integerValue];
	NSInteger openIn = [businessInfo[@"next_open_in"] integerValue];
	BOOL open = closeIn > 0 && (openIn <= 0 || closeIn < openIn);
	NSString *detail = TGBusinessDayText(intervals, today);
	if (!open && openIn > 0){
		NSInteger minutes = (openIn + 59) / 60;
		if (minutes < 60)
			detail = TGLocalizedPlural(@"Opens in one minute", @"Opens in %d minutes", minutes);
		else if (minutes < 6 * 60)
			detail = TGLocalizedPlural(@"Opens in one hour", @"Opens in %d hours", minutes / 60);
		else {
			struct tm at = TGBusinessClock(now + openIn, offset);
			NSString *clock = [NSString stringWithFormat:@"%02d:%02d", at.tm_hour, at.tm_min];
			NSInteger days = (at.tm_yday - parts.tm_yday + 366) % 366;
			if (days == 0)
				detail = TGLocalizedFormat(@"Opens today at %@", clock);
			else if (days == 1)
				detail = TGLocalizedFormat(@"Opens tomorrow at %@", clock);
			else
				detail = TGLocalizedPlural(@"Opens in 1 day", @"Opens in %d days", days);
		}
	}
	NSString *status = open ? TGLocalized(@"Open") : TGLocalized(@"Closed");
	NSMutableDictionary *row = [@{@"kind" : @"businessHours", @"label" : TGLocalized(@"business hours"),
			 @"value" : [NSString stringWithFormat:@"%@ · %@", status, detail],
			 @"open" : @(open), @"week" : [week componentsJoinedByString:@"\n"]} mutableCopy];
	// The switch names the zone on screen, and only exists between two.
	if (theirs.count && mine.count && ![theirs isEqualToArray:mine])
		row[@"zoneTitle"] = theirZone
				? TGLocalizedKey(@"PeerInfo.BusinessHours.TimezoneSwitchBusiness", @"local time")
				: TGLocalizedKey(@"PeerInfo.BusinessHours.TimezoneSwitchMy", @"my time");
	return row;
}

/// The pack's footer ends a placeholder with a bare "%" ("%2$@% of"), which
/// a printf-style format would read as a conversion; the values go in by
/// name instead.
static NSString *TGProfileAffiliateFooter(NSString *name, NSInteger permille) {
	NSString *text = TGLocalized(@"Share a link to %1$@ with your friends and and earn %2$@% of their spending there.");
	text = [text stringByReplacingOccurrencesOfString:@"%1$@" withString:name];
	return [text stringByReplacingOccurrencesOfString:@"%2$@" withString:TGProfilePermilleText(permille)];
}

/// The other active names on a line under the first, as official's "also @a,
/// @b" (Profile.AdditionalUsernames); nil when there is only one.
static NSString *TGProfileAlsoUsernames(id usernames, NSString *main) {
	NSMutableArray *others = [NSMutableArray array];
	if ([usernames isKindOfClass:NSArray.class])
		for (id value in usernames)
			if ([value isKindOfClass:NSString.class] && [value length] && ![value isEqualToString:main])
				[others addObject:[@"@" stringByAppendingString:value]];
	return others.count ? TGLocalizedFormat(@"also %@", [others componentsJoinedByString:@", "]) : nil;
}

/// What stands in place of About on a reported account
/// (PeerInfoProfileItems.swift); fake is asked before scam, as official does.
static NSString *TGProfileWarningText(NSDictionary *info, NSString *peer) {
	if ([info[@"isFake"] boolValue])
		return TGLocalized(@"⚠️ Warning: Many users reported that this account impersonates a famous person or organization.");
	if (![info[@"isScam"] boolValue])
		return nil;
	if ([peer isEqualToString:@"channel"])
		return TGLocalized(@"⚠️ Warning: Many users reported this channel as a scam. Please be careful, especially if it asks you for money.");
	if ([peer isEqualToString:@"group"])
		return TGLocalized(@"⚠️ Warning: Many users reported this group as a scam. Please be careful, especially if it asks you for money.");
	return TGLocalized(@"⚠️ Warning: Many users reported this user as a scam. Please be careful, especially if it asks you for money.");
}

BOOL TGProfileOwnsFullInfo(NSDictionary *info, int64_t chatId, int64_t userId) {
	NSString *kind = info[@"kind"];
	int64_t peer = [info[@"id"] longLongValue];
	if (!peer)
		return NO;
	if ([kind isEqualToString:@"chat"])
		return chatId == peer;
	if ([kind isEqualToString:@"user"])
		return userId == peer;
	if (userId)
		return NO;
	return chatId == ([kind isEqualToString:@"supergroup"] ? -1000000000000LL - peer : -peer);
}

/// 12.5 stays 12.5 and 1000 stays 1000: official prints no trailing zeros.
static NSString *TGProfileTrimmedAmount(double value) {
	NSString *text = [NSString stringWithFormat:@"%.2f", value];
	while ([text hasSuffix:@"0"])
		text = [text substringToIndex:text.length - 1];
	return [text hasSuffix:@"."] ? [text substringToIndex:text.length - 1] : text;
}

BOOL TGProfilePhoneIsAnonymous(NSString *phone) {
	return [TGStripPhoneFormatting(phone) hasPrefix:@"+888"] ||
			[TGStripPhoneFormatting(phone) hasPrefix:@"888"];
}

NSString *TGProfileBareUsername(NSString *value) {
	NSString *bare = [value isKindOfClass:NSString.class] ? value : @"";
	for (NSString *prefix in @[@"https://", @"http://", @"t.me/", @"@"])
		if ([bare hasPrefix:prefix])
			bare = [bare substringFromIndex:prefix.length];
	return bare;
}

NSString *TGProfileCollectibleUsernameText(NSString *username, NSDictionary *info) {
	NSString *name = [username hasPrefix:@"@"] ? username : [@"@" stringByAppendingString:username ?: @""];
	NSString *date = TGAppDate([info[@"purchaseDate"] doubleValue], NSDateFormatterMediumStyle,
			NSDateFormatterNoStyle) ?: @"";
	NSString *crypto = [NSString stringWithFormat:@"~%@ %@",
			TGProfileTrimmedAmount([info[@"cryptocurrencyAmount"] doubleValue] / 1e9),
			[info[@"cryptocurrency"] length] ? info[@"cryptocurrency"] : @"TON"];
	NSString *money = [NSString stringWithFormat:@"%@ %@",
			TGProfileTrimmedAmount([info[@"amount"] doubleValue] / 100.0), info[@"currency"] ?: @""];
	return TGLocalizedFormat(@"The username %1$@ was acquired on %2$@ on %3$@ for %4$@ (%5$@).",
			name, TGLocalized(@"Fragment"), date, crypto,
			[money stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]);
}

NSString *TGProfileStatusGiftName(NSDictionary *record) {
	NSDictionary *status = [record[@"emoji_status"] isKindOfClass:NSDictionary.class]
			? record[@"emoji_status"] : nil;
	NSDictionary *type = [status[@"type"] isKindOfClass:NSDictionary.class] ? status[@"type"] : nil;
	if (![type[@"@type"] isEqualToString:@"emojiStatusTypeUpgradedGift"])
		return nil;
	return TGProfileTrimmed(type[@"gift_name"]);
}

static NSString *TGProfileTonBalance(NSDictionary *ton) {
	return [ton[@"totalAmount"] longLongValue] > 0
			? TGServiceTon([ton[@"balanceAmount"] longLongValue]) : nil;
}

static NSString *TGProfileStarsBalance(NSDictionary *stars) {
	return [stars[@"total"] longLongValue] > 0
			? [NSString stringWithFormat:@"%lld ★", [stars[@"current"] longLongValue]] : nil;
}

NSString *TGProfileBalanceText(NSDictionary *ton, NSDictionary *stars) {
	NSMutableArray *parts = [NSMutableArray array];
	NSString *tonText = TGProfileTonBalance(ton), *starsText = TGProfileStarsBalance(stars);
	if (tonText)
		[parts addObject:tonText];
	if (starsText)
		[parts addObject:starsText];
	return [parts componentsJoinedByString:@"  "];
}

/// The pack's footers carry their link as markdown; the row is one tap
/// target, so only the words stay.
static NSString *TGProfilePlainFooter(NSString *text) {
	NSRegularExpression *link = [NSRegularExpression regularExpressionWithPattern:
			@"\\[([^\\]]*)\\]\\([^)]*\\)" options:0 error:NULL];
	return [link stringByReplacingMatchesInString:text options:0
			range:NSMakeRange(0, text.length) withTemplate:@"$1"];
}

static NSDictionary *TGProfileDict(id value) {
	return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

NSString *TGProfileCollapsedText(NSString *text, NSString *more, BOOL (^fits)(NSString *candidate)) {
	if (!text.length || fits(text))
		return nil;
	NSString *tail = [@"… " stringByAppendingString:more ?: @""];
	NSUInteger low = 0, high = text.length;
	while (low < high){
		NSUInteger middle = (low + high + 1) / 2;
		if (fits([[text substringToIndex:middle] stringByAppendingString:tail]))
			low = middle;
		else
			high = middle - 1;
	}
	// Not through the middle of an emoji.
	if (low < text.length)
		low = [text rangeOfComposedCharacterSequenceAtIndex:low].location;
	return [TGProfileTrimmed([text substringToIndex:low]) stringByAppendingString:tail];
}

NSArray *TGProfileCallDetails(NSArray *calls) {
	NSMutableArray *rows = [NSMutableArray array];
	for (NSDictionary *call in calls){
		if (![call isKindOfClass:NSDictionary.class])
			continue;
		BOOL missed = [call[@"missed"] boolValue], outgoing = [call[@"outgoing"] boolValue];
		NSString *title = missed ? (outgoing ? @"Cancelled Call" : @"Missed Call")
				: (outgoing ? @"Outgoing Call" : @"Incoming Call");
		[rows addObject:@{@"kind" : @"call", @"section" : @"calls", @"label" : title,
				@"value" : TGAppDate([call[@"date"] doubleValue], NSDateFormatterMediumStyle,
						NSDateFormatterShortStyle) ?: @"",
				@"badge" : (missed ? nil : TGProfileDurationText(call[@"duration"])) ?: @""}];
	}
	return rows;
}

NSArray *TGProfileUserInfoRows(NSDictionary *info) {
	if (![info isKindOfClass:NSDictionary.class])
		return @[];
	NSMutableArray *rows = [NSMutableArray array];

	// Official's first info section (PeerInfoProfileItems.swift, .unofficial):
	// someone on an unofficial client is a security risk to write to.
	if ([info[@"unofficialApp"] boolValue]){
		[rows addObject:@{
			@"kind"  : @"unofficial",
			@"label" : @"",
			@"value" : TGLocalizedFormat(@"%@ uses an unofficial Telegram client – messages to this user may be less secure.",
					TGProfileTrimmed(info[@"name"]) ?: @""),
		}];
	}

	NSString *phone = TGProfileTrimmed(info[@"phoneNumber"]);
	if (phone.length){
		[rows addObject:@{
			@"kind"  : @"phone",
			@"label" : TGProfilePhoneIsAnonymous(phone) ? @"anonymous number" : @"Mobile",
			@"value" : TGFormatPhoneNumber([phone hasPrefix:@"+"] ? phone : [@"+" stringByAppendingString:phone]),
		}];
	}

	NSArray *activeUsernames = [info[@"activeUsernames"] isKindOfClass:NSArray.class]
			? info[@"activeUsernames"] : @[];
	NSString *mainUsername = TGProfileTrimmed(info[@"username"]);
	if ([mainUsername hasPrefix:@"@"])
		mainUsername = [mainUsername substringFromIndex:1];
	if (!mainUsername.length)
		for (id value in activeUsernames)
			if ([value isKindOfClass:NSString.class] && [value length]){
				mainUsername = value;
				break;
			}
	// One Username row; the official item puts extra usernames under the
	// same value, not in rows of their own.
	if (mainUsername.length){
		NSMutableDictionary *row = [@{
			@"kind"  : @"username",
			@"label" : @"Username",
			@"value" : [@"@" stringByAppendingString:mainUsername],
		} mutableCopy];
		NSString *also = TGProfileAlsoUsernames(activeUsernames, mainUsername);
		if (also)
			row[@"also"] = also;
		[rows addObject:row];
	}

	NSString *birthday = TGProfileTrimmed(info[@"birthday"]);
	if (birthday.length){
		[rows addObject:@{
			@"kind"  : @"birthday",
			@"label" : [info[@"birthdayToday"] boolValue] ? @"birthday today" : @"Birthday",
			@"value" : birthday,
		}];
	}

	BOOL isOwnProfile = [info[@"isOwnProfile"] boolValue];
	BOOL isBot = [info[@"isBot"] boolValue];
	// A scam or fake account puts its warning where About would be.
	NSString *warning = TGProfileWarningText(info, @"user");
	if (warning)
		[rows addObject:@{@"kind" : @"warning", @"label" : @"", @"value" : warning}];

	NSString *bio = TGProfileTrimmed(info[@"bio"]);
	if (bio.length && !warning){
		[rows addObject:@{
			@"kind"  : @"bio",
			@"label" : (isOwnProfile ? @"About" : @"Bio"),
			@"value" : bio,
		}];
	}

	NSString *note = TGProfileTrimmed(info[@"note"]);
	if (note.length){
		[rows addObject:@{
			@"kind"  : @"note",
			@"label" : [NSString stringWithFormat:@"%@ · %@",
					TGLocalizedKey(@"PeerInfo.Notes", @"notes"),
					TGLocalizedKey(@"PeerInfo.NotesInfo", @"only visible to you")],
			@"rawLabel" : @YES,
			@"value" : note,
		}];
	}

	// A bot's main Mini App: official's button under About
	// (PeerInfo.OpenAppButton).
	BOOL hasWebApp = isBot && !warning && [info[@"hasMainWebApp"] boolValue];
	if (hasWebApp)
		[rows addObject:@{@"kind" : @"openApp", @"label" : @"", @"value" : @"Open App"}];
	BOOL editableBot = isBot && [info[@"botCanBeEdited"] boolValue];
	if (hasWebApp || (editableBot && !warning && (bio.length || note.length)))
		[rows addObject:@{@"kind" : @"appFooter", @"label" : @"", @"value" : TGProfilePlainFooter(editableBot
				? TGLocalizedKey(@"PeerInfo.AppFooterAdmin", @"By publishing this mini app, you agree to the [Telegram Terms of Service for Developers](https://telegram.org/privacy).")
				: TGLocalizedKey(@"PeerInfo.AppFooter", @"By launching this mini app, you agree to the [Terms of Service for Mini Apps](https://telegram.org/privacy)."))}];

	NSDictionary *hours = TGBusinessHoursRow(info[@"businessInfo"], [[NSDate date] timeIntervalSince1970],
			[info[@"hoursTheirZone"] boolValue]);
	if (hours)
		[rows addObject:hours];

	NSString *location = TGProfileTrimmed(info[@"businessLocation"]);
	if (location.length){
		[rows addObject:@{
			@"kind"  : @"businessLocation",
			@"label" : @"Location",
			@"value" : location,
		}];
	}

	// The owner's way into Edit, where official has it: the profile, not "…".
	if (editableBot)
		[rows addObject:@{@"kind" : @"botSettings", @"label" : @"", @"value" : @"Bot Settings", @"opens" : @YES}];
	// TDLib lets the owner invite, and the owner is who can edit.
	if (editableBot)
		[rows addObject:@{@"kind" : @"inviteToBot", @"label" : @"", @"value" : @"Invite to Bot"}];
	if (isBot && !editableBot)
		[rows addObject:@{@"kind" : @"botReport", @"label" : @"", @"value" : @"Report"}];
	// Official: a verified bot shows the verifier's line, any other bot
	// that works in groups offers to be added to one.
	NSString *verification = TGProfileTrimmed(info[@"botVerification"]);
	if (isBot && verification.length)
		[rows addObject:@{@"kind" : @"verification", @"label" : @"", @"value" : verification}];
	else if (isBot && [info[@"botCanJoinGroups"] boolValue]){
		[rows addObject:@{@"kind" : @"addBotToChat", @"label" : @"", @"value" : @"Add to Group or Channel"}];
		NSString *manager = TGProfileTrimmed(info[@"managerBotName"]);
		[rows addObject:manager.length
				? @{@"kind" : @"managedBy", @"label" : @"", @"value" : TGProfilePlainFooter(
						TGLocalizedFormat(@"Created and managed by [@%@]()", manager))}
				: @{@"kind" : @"addBotInfo", @"label" : @"",
						@"value" : TGLocalizedKey(@"Bot.AddToChatInfo", @"This bot is able to manage a group or channel.")}];
	}
	// A bot has a row per currency; a channel keeps both on one.
	NSString *ton = isBot ? TGProfileTonBalance(TGProfileDict(info[@"tonRevenue"])) : nil;
	if (ton)
		[rows addObject:@{@"kind" : @"balanceTon", @"section" : @"balance", @"opens" : @YES,
				@"value" : TGLocalizedKey(@"PeerInfo.BotBalance.Ton", @"Ton"), @"badge" : ton}];
	NSString *stars = isBot ? TGProfileStarsBalance(TGProfileDict(info[@"starsRevenue"])) : nil;
	if (stars)
		[rows addObject:@{@"kind" : @"balanceStars", @"section" : @"balance", @"opens" : @YES,
				@"value" : TGLocalizedKey(@"PeerInfo.BotBalance.Stars", @"Stars"), @"badge" : stars}];
	// Present (on or off) only for a bot that has had the right.
	if (isBot && [info[@"botEmojiStatusAccess"] isKindOfClass:NSNumber.class])
		[rows addObject:@{@"kind" : @"emojiStatusAccess", @"section" : @"permissions",
				@"value" : @"Emoji Status", @"on" : info[@"botEmojiStatusAccess"]}];
	// These two are kept on this phone, for an app that has asked here.
	if (isBot && [info[@"botLocationAccess"] isKindOfClass:NSNumber.class])
		[rows addObject:@{@"kind" : @"locationAccess", @"section" : @"permissions",
				@"value" : @"Geolocation", @"on" : info[@"botLocationAccess"]}];
	if (isBot && [info[@"botBiometryAccess"] isKindOfClass:NSNumber.class])
		[rows addObject:@{@"kind" : @"biometryAccess", @"section" : @"permissions",
				@"value" : @"Biometry", @"on" : info[@"botBiometryAccess"]}];
	NSDictionary *botFlags = [info[@"botFlags"] isKindOfClass:NSDictionary.class] ? info[@"botFlags"] : nil;
	if (isBot && [botFlags[@"canBeAddedToAttachmentMenu"] boolValue]) {
		BOOL added = [info[@"addedToAttachmentMenu"] boolValue];
		[rows addObject:@{@"kind" : @"attachmentMenu", @"label" : @"",
				@"value" : TGLocalized(added ? @"Remove from Attachment Menu" : @"Add to Attachment Menu")}];
	}
	NSDictionary *giftTypes = [info[@"acceptedGiftTypes"] isKindOfClass:NSDictionary.class]
			? info[@"acceptedGiftTypes"] : nil;
	if (giftTypes.count && [info[@"canSendGift"] boolValue]) {
		NSMutableArray *parts = [NSMutableArray array];
		if ([giftTypes[@"unlimitedGifts"] boolValue]) [parts addObject:@"Unlimited"];
		if ([giftTypes[@"limitedGifts"] boolValue]) [parts addObject:@"Limited"];
		if ([giftTypes[@"upgradedGifts"] boolValue]) [parts addObject:@"Upgraded"];
		if ([giftTypes[@"premiumSubscription"] boolValue]) [parts addObject:@"Premium"];
		if ([giftTypes[@"giftsFromChannels"] boolValue]) [parts addObject:@"Channels"];
		if (parts.count)
			[rows addObject:@{@"kind" : @"acceptedGifts", @"label" : TGLocalized(@"Accepted Gifts"),
					@"value" : [parts componentsJoinedByString:@", "]}];
	}

	// A bot with an open affiliate program offers it, with the commission
	// (PeerInfoProfileItems.swift, InfoSection.botAffiliateProgram).
	NSInteger permille = [info[@"affiliatePermille"] integerValue];
	if (isBot && permille > 0){
		NSString *percent = [TGProfilePermilleText(permille) stringByAppendingString:@"%"];
		[rows addObject:@{@"kind" : @"affiliate", @"label" : @"",
				@"value" : TGLocalized(@"Affiliate Program"), @"badge" : percent}];
		[rows addObject:@{@"kind" : @"affiliateInfo", @"label" : @"",
				@"value" : TGProfileAffiliateFooter(TGProfileTrimmed(info[@"name"]) ?: @"", permille)}];
	}

	BOOL isContact = [info[@"isContact"] boolValue];
	if (!isContact && !isOwnProfile && !isBot){
		[rows addObject:@{@"kind" : @"addContact", @"label" : @"",
				@"value" : @"Add to Contacts"}];
		// A stranger's card ends with Block User; a contact keeps it in More.
		if (![info[@"fromReaction"] boolValue])
			[rows addObject:@{@"kind" : @"block", @"label" : @"",
					@"value" : ([info[@"blocked"] boolValue] ? @"Unblock" : @"Block User")}];
	}
	// Opened from a message's reactions, the card answers for the reaction.
	if ([info[@"fromReaction"] boolValue] && !isOwnProfile){
		if ([info[@"canDeleteReaction"] boolValue])
			[rows addObject:@{@"kind" : @"deleteReaction", @"label" : @"", @"value" : @"Delete Reaction"}];
		[rows addObject:@{@"kind" : @"reportReaction", @"label" : @"", @"value" : @"Ban and Report"}];
	}
	if ([info[@"hasEncryptionKey"] boolValue])
		[rows addObject:@{@"kind" : @"encryptionKey", @"label" : @"", @"value" : @"Encryption Key"}];
	return rows;
}

NSArray *TGProfileGroupInfoRows(NSDictionary *info) {
	if (![info isKindOfClass:NSDictionary.class])
		return @[];
	NSMutableArray *rows = [NSMutableArray array];

	NSString *username = TGProfileTrimmed(info[@"username"]);
	if ([username hasPrefix:@"@"])
		username = [username substringFromIndex:1];
	NSString *link = username.length
			? TGProfileShortLinkText(username)
			: TGProfileShortLinkText(info[@"inviteLink"]);
	if (link.length){
		NSMutableDictionary *row = [@{
			@"kind"  : @"invite",
			@"label" : @"Link",
			@"value" : link,
		} mutableCopy];
		NSString *also = username.length
				? TGProfileAlsoUsernames(info[@"activeUsernames"], username) : nil;
		if (also)
			row[@"also"] = also;
		[rows addObject:row];
	}

	NSString *warning = TGProfileWarningText(info,
			[info[@"isChannel"] boolValue] ? @"channel" : @"group");
	if (warning)
		[rows addObject:@{@"kind" : @"warning", @"label" : @"", @"value" : warning}];

	NSString *description = info[@"description"];
	if (!warning && [description isKindOfClass:NSString.class] && description.length){
		[rows addObject:@{
			@"kind"  : @"about",
			@"label" : @"Description",
			@"value" : description,
		}];
	}

	NSString *verification = TGProfileTrimmed(info[@"botVerification"]);
	if (verification.length)
		[rows addObject:@{@"kind" : @"verification", @"label" : @"", @"value" : verification}];

	NSInteger boostLevel = [info[@"boostLevel"] integerValue];
	if (boostLevel > 0)
		[rows addObject:@{@"kind" : @"boosts", @"label" : TGLocalized(@"Boosts"),
				@"value" : [NSString stringWithFormat:@"Level %ld", (long)boostLevel]}];
	NSString *balance = TGProfileTrimmed(info[@"balance"]);
	BOOL canManage = [info[@"canManage"] boolValue];
	BOOL isChannel = [info[@"isChannel"] boolValue];
	// A channel's administrators get their rows in one section of their own:
	// who runs it, who reads it, who is waiting, what it earned, its settings.
	// A group has only the last two, and they close its card.
	NSString *section = isChannel && canManage ? @"management" : @"";
	void (^add)(NSString *, NSString *, NSString *) = ^(NSString *kind, NSString *title, NSString *badge){
		[rows addObject:@{@"kind" : kind, @"section" : section, @"opens" : @YES, @"value" : title, @"badge" : badge}];
	};
	if (isChannel && canManage && [info[@"canRestrict"] boolValue]){
		void (^addCount)(NSString *, NSString *, NSInteger) = ^(NSString *kind, NSString *title, NSInteger count){
			add(kind, title, count > 0 ? [NSNumberFormatter localizedStringFromNumber:@(count)
					numberStyle:NSNumberFormatterDecimalStyle] : @"");
		};
		addCount(@"administrators", @"Administrators", [info[@"administratorCount"] integerValue]);
		addCount(@"subscribers", @"Subscribers", [info[@"memberCount"] integerValue]);
		if ([info[@"requestCount"] integerValue] > 0)
			addCount(@"joinRequests", @"Member Requests", [info[@"requestCount"] integerValue]);
	}
	if (balance.length)
		add(@"botRevenue", @"Balance", balance);
	if (canManage)
		add(@"settings", isChannel ? @"Channel Settings" : @"Group Settings", @"");
	return rows;
}

NSString *TGProfileRowGlyphName(NSString *kind) {
	(void)kind;
	return nil;
}

NSString *TGProfileDisplayName(NSDictionary *user, NSString *phone) {
	NSString *first = TGProfileTrimmed(user[@"first_name"]) ?: @"";
	NSString *last = TGProfileTrimmed(user[@"last_name"]) ?: @"";
	NSString *name;
	if (first.length && last.length)
		name = [NSString stringWithFormat:@"%@ %@", first, last];
	else
		name = first.length ? first : last;
	NSString *trimmed = TGProfileTrimmed(name);
	if (trimmed.length)
		return trimmed;
	NSString *number = TGProfileTrimmed(phone);
	if (!number.length)
		number = TGProfileTrimmed(user[@"phone_number"]);
	if (!number.length)
		return @"";
	return [number hasPrefix:@"+"] ? number : [@"+" stringByAppendingString:number];
}

BOOL TGProfileMediaKindSupportsSearch(NSString *kind) {
	return [kind isEqualToString:@"files"] || [kind isEqualToString:@"music"] ||
			[kind isEqualToString:@"links"];
}

BOOL TGProfileKindUnfolds(NSString *kind) {
	return [kind isEqualToString:@"about"] || [kind isEqualToString:@"bio"] || [kind isEqualToString:@"note"];
}

NSArray *TGProfileBotMoreTitles(NSArray *commands, BOOL hasPrivacyUrl) {
	NSMutableArray *titles = [NSMutableArray array];
	BOOL privacyCommand = [commands containsObject:@"privacy"];
	if (hasPrivacyUrl || !privacyCommand)
		[titles addObject:@"Privacy Policy"];
	for (NSString *command in commands){
		if ([command isEqual:@"settings"])
			[titles addObject:@"Settings"];
		else if ([command isEqual:@"help"])
			[titles addObject:@"Help"];
		else if ([command isEqual:@"privacy"] && ![titles containsObject:@"Privacy Policy"])
			[titles addObject:@"Privacy Policy"];
	}
	return titles;
}

BOOL TGProfileKindIsFooter(NSString *kind) {
	return [kind isEqualToString:@"appFooter"] || [kind isEqualToString:@"addBotInfo"] ||
			[kind isEqualToString:@"managedBy"];
}

static BOOL TGProfileValueIsAccountText(NSString *kind) {
	static NSSet *kinds = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		kinds = [NSSet setWithObjects:@"phone", @"username", @"birthday",
				@"invite", @"link", @"bio", @"note", @"about",
				@"businessLocation", nil];
	});
	return [kinds containsObject:kind ?: @""];
}

NSDictionary *TGProfileInfoRowModel(NSDictionary *detail) {
	if (![detail isKindOfClass:NSDictionary.class])
		return nil;
	NSString *kind = detail[@"kind"] ?: @"";
	NSString *label = detail[@"label"] ?: @"";
	NSString *value = detail[@"value"] ?: @"";
	// The rows of the sections round the card are the table's ordinary ones.
	if ([detail[@"opens"] boolValue] || detail[@"on"]){
		NSString *trailing = [detail[@"badge"] length] ? detail[@"badge"] : nil;
		NSMutableDictionary *plain = [(detail[@"on"] ? TGSwitchRow(value, [detail[@"on"] boolValue], nil)
				: TGOpenRow(value, trailing, nil)) mutableCopy];
		plain[@"profileKind"] = kind;
		return plain;
	}
	NSMutableDictionary *row = [TGSubtitleRow(label.length ? label : value,
			label.length ? value : nil, nil) mutableCopy];
	row[@"profileKind"] = kind;
	// Official card: label small above, value at body size; the value is the
	// accent colour unless it is prose (bio, about, note).
	if (label.length){
		row[TGRowLabelAbove] = @YES;
		if (!TGProfileKindUnfolds(kind))
			row[TGRowDetailAccent] = @YES;
	}
	if ([kind isEqualToString:@"settings"])
		row[TGRowOpens] = @YES;
	// The official hours row unfolds into the week under it.
	if ([detail[@"expanded"] boolValue] && [detail[@"week"] length]){
		row[TGRowDetail] = [NSString stringWithFormat:@"%@\n%@", value, detail[@"week"]];
		row[TGRowDetailLines] = @16;   // seven days, a split day wraps
		row[TGRowRawDetail] = @YES;
		if ([detail[@"zoneTitle"] length])
			row[TGRowAccessoryTitle] = detail[@"zoneTitle"];
	}
	if ([detail[@"rawLabel"] boolValue])
		row[TGRowRawTitle] = @YES;
	// The affiliate row carries its commission at the trailing edge, as
	// official's labelBadge does.
	if ([detail[@"badge"] isKindOfClass:NSString.class] && [detail[@"badge"] length])
		row[TGRowAccessory] = detail[@"badge"];
	if ([kind isEqualToString:@"unofficial"] || [kind isEqualToString:@"affiliate"] ||
			[kind isEqualToString:@"affiliateInfo"] || [kind isEqualToString:@"warning"] ||
			TGProfileKindIsFooter(kind)){
		row[TGRowRawTitle] = @YES;
		row[TGRowTitleLines] = @0;
	}
	// A footer is a label with no value under it: small and grey.
	if (TGProfileKindIsFooter(kind))
		row[TGRowLabelAbove] = @YES;
	// The screen cuts prose to four lines itself, so "more" can end the last.
	if (TGProfileKindUnfolds(kind))
		row[TGRowDetailLines] = @100;
	if (TGProfileValueIsAccountText(kind)){
		if (label.length)
			row[TGRowRawDetail] = @YES;
		else
			row[TGRowRawTitle] = @YES;
	}
	return row;
}

NSDictionary *TGProfileMemberRowModel(NSDictionary *member,
									  int64_t statusEmojiId) {
	if (![member isKindOfClass:NSDictionary.class])
		return nil;
	int64_t userId = [member[@"id"] longLongValue];
	NSString *name = [member[@"name"] isKindOfClass:NSString.class]
			? [member[@"name"] stringByTrimmingCharactersInSet:
					[NSCharacterSet whitespaceAndNewlineCharacterSet]] : nil;
	NSString *botAccess = [member[@"botAccess"] isKindOfClass:NSString.class] ? member[@"botAccess"] : @"";
	NSString *subtitle = [botAccess isEqualToString:@"reads"] ? TGLocalized(@"has access to messages")
			: [botAccess isEqualToString:@"noReads"] ? TGLocalized(@"has no access to messages") : nil;
	NSMutableDictionary *row = [TGPeerRow(@(userId), name ?: @"", subtitle, nil)
			mutableCopy];
	row[TGRowAvatarUser] = @YES;
	row[TGRowAccessory] = TGRowAccessoryDisclosure;
	if (statusEmojiId > 0)
		row[TGRowStatusEmojiId] = @(statusEmojiId);
	TGApplyMemberTag(row, member);
	return row;
}

NSMutableDictionary *TGProfileMediaTabRowModel(NSArray *tabs,
		NSString *selectedKind) {
	NSArray *safeTabs = [tabs isKindOfClass:NSArray.class] ? tabs : @[];
	NSString *selected = [selectedKind isKindOfClass:NSString.class]
			? selectedKind : nil;
	if (!selected.length && safeTabs.count)
		selected = safeTabs[0][@"kind"];
	return TGTabStripRow(safeTabs, selected, nil);
}

NSArray *TGProfileGridRowModels(NSArray *items, NSInteger columns,
		NSDictionary *(^tileForIndex)(NSInteger index),
		void (^tap)(NSInteger index)) {
	if (![items isKindOfClass:NSArray.class])
		return @[];
	NSInteger width = MAX((NSInteger)1, columns);
	NSMutableArray *rows = [NSMutableArray array];
	for (NSInteger start = 0; start < (NSInteger)items.count;
			start += width){
		NSInteger end = MIN(start + width, (NSInteger)items.count);
		NSMutableArray *tiles = [NSMutableArray arrayWithCapacity:
				(NSUInteger)(end - start)];
		for (NSInteger index = start; index < end; index++){
			NSDictionary *tile = tileForIndex ? tileForIndex(index) : nil;
			[tiles addObject:[tile isKindOfClass:NSDictionary.class]
					? tile : @{}];
		}
		NSInteger blockStart = start;
		NSMutableDictionary *row = TGGridRow(tiles, width,
				^(NSInteger localIndex){
			if (tap)
				tap(blockStart + localIndex);
		});
		[rows addObject:row];
	}
	return rows;
}

static id TGProfileFixtureHandler(NSDictionary *fixture, NSString *key) {
	NSDictionary *handlers = fixture[@"handlers"];
	return [handlers isKindOfClass:NSDictionary.class] ? handlers[key] : nil;
}

static void TGProfileAttachFixtureTap(NSMutableDictionary *row,
		NSDictionary *fixture, NSString *key, id argument) {
	id handler = TGProfileFixtureHandler(fixture, key);
	if (!handler)
		return;
	void (^tap)(id) = handler;
	row[TGRowTap] = ^{ tap(argument); };
}

BOOL TGProfileMembersAreTab(NSInteger memberCount) {
	return memberCount > 50;
}

NSArray *TGProfileMemberRows(NSArray *members, void (^add)(void), void (^open)(NSNumber *index)) {
	NSMutableArray *rows = [NSMutableArray arrayWithCapacity:members.count + 1];
	if (add)
		[rows addObject:TGAddRow(TGLocalizedKey(@"GroupInfo.AddParticipant", @"Add Member"), add)];
	for (NSUInteger index = 0; index < members.count; index++){
		NSDictionary *member = members[index];
		NSMutableDictionary *row = [TGProfileMemberRowModel(member,
				[member[@"statusEmojiId"] longLongValue]) mutableCopy];
		if (!row)
			continue;
		row[@"profileMember"] = member;
		if (open)
			row[TGRowTap] = ^{ open(@(index)); };
		[rows addObject:row];
	}
	return rows;
}

NSArray *TGProfileSectionsForFixture(NSDictionary *fixture) {
	if (![fixture isKindOfClass:NSDictionary.class])
		return @[];
	NSMutableArray *sections = [NSMutableArray array];
	NSArray *allDetails = [fixture[@"details"] isKindOfClass:NSArray.class] ? fixture[@"details"] : @[];
	// A detail without a section belongs to the card itself.
	void (^addDetails)(NSString *, NSString *) = ^(NSString *name, NSString *header){
		NSMutableArray *rows = [NSMutableArray array];
		for (NSDictionary *detail in allDetails){
			if (![detail isKindOfClass:NSDictionary.class] ||
					![(detail[@"section"] ?: @"") isEqualToString:name])
				continue;
			NSMutableDictionary *row = [TGProfileInfoRowModel(detail) mutableCopy];
			row[@"profileDetail"] = detail;
			if (!detail[@"on"] && ![name isEqualToString:@"calls"])
				TGProfileAttachFixtureTap(row, fixture, @"detail", detail[@"kind"] ?: @"");
			[rows addObject:row];
		}
		if (rows.count)
			[sections addObject:TGSection(header, nil, rows)];
	};

	NSDictionary *community = [fixture[@"community"]
			isKindOfClass:NSDictionary.class] ? fixture[@"community"] : nil;
	if ([community[@"id"] longLongValue] != 0){
		NSMutableDictionary *row = TGPeerRow(community[@"id"],
				community[@"title"] ?: TGLocalized(@"Community"),
				community[@"subtitle"], nil);
		row[TGRowAvatarUser] = @YES;
		row[TGRowAccessory] = TGRowAccessoryDisclosure;
		if (community[@"avatar"])
			row[TGRowAvatarImage] = community[@"avatar"];
		TGProfileAttachFixtureTap(row, fixture, @"community", nil);
		[sections addObject:TGSection(nil, nil, @[row])];
	}

	addDetails(@"calls", nil);

	NSDictionary *channel = [fixture[@"personalChannel"]
			isKindOfClass:NSDictionary.class] ? fixture[@"personalChannel"] : nil;
	if ([channel[@"chatId"] longLongValue] != 0){
		NSMutableDictionary *row = TGPeerRow(channel[@"chatId"],
				channel[@"title"] ?: TGLocalized(@"Channel"),
				channel[@"subtitle"], nil);
		row[TGRowAccessory] = TGRowAccessoryDisclosure;
		if (channel[@"avatar"])
			row[TGRowAvatarImage] = channel[@"avatar"];
		TGProfileAttachFixtureTap(row, fixture, @"channel", nil);
		[sections addObject:TGSection(TGLocalized(@"Channel"), nil, @[row])];
	}

	addDetails(@"", nil);
	addDetails(@"balance", TGLocalizedKey(@"PeerInfo.BotBalance.Title", @"BALANCE"));
	addDetails(@"permissions", TGLocalizedKey(@"PeerInfo.Permissions.Title", @"ALLOW ACCESS TO"));

	addDetails(@"management", nil);

	// A channel's readers have their own page, a big group's people a tab.
	NSArray *members = [fixture[@"members"] isKindOfClass:NSArray.class]
			? fixture[@"members"] : @[];
	NSInteger count = [fixture[@"memberCount"] integerValue];
	if (count <= 0)
		count = (NSInteger)members.count;
	if (members.count && ![fixture[@"isChannel"] boolValue] && !TGProfileMembersAreTab(count)){
		NSString *header = TGLocalizedPlural(@"%d member", @"%d members", count);
		[sections addObject:TGSection(header, nil, TGProfileMemberRows(members,
				TGProfileFixtureHandler(fixture, @"addMember"), TGProfileFixtureHandler(fixture, @"member")))];
	}

	NSArray *tabs = [fixture[@"mediaTabs"] isKindOfClass:NSArray.class]
			? fixture[@"mediaTabs"] : @[];
	if (tabs.count){
		NSMutableDictionary *strip = TGProfileMediaTabRowModel(tabs,
				fixture[@"mediaKind"]);
		id tabTap = TGProfileFixtureHandler(fixture, @"mediaTab");
		if (tabTap)
			strip[TGRowTabStripTap] = tabTap;
		id tabHold = TGProfileFixtureHandler(fixture, @"mediaTabHold");
		if (tabHold)
			strip[TGRowTabStripHold] = tabHold;
		if (fixture[@"tabStripOffset"])
			strip[TGRowTabStripOffset] = fixture[@"tabStripOffset"];
		NSMutableArray *rows = [NSMutableArray arrayWithObject:strip];
		NSArray *content = [fixture[@"mediaRows"] isKindOfClass:NSArray.class]
				? fixture[@"mediaRows"] : @[];
		[rows addObjectsFromArray:content];
		[sections addObject:TGSection(nil, nil, rows)];
	}

	return sections;
}

NSArray *TGProfileMediaRowsMatchingQuery(NSArray *rows, NSString *query,
										 NSString *kind) {
	if (![rows isKindOfClass:NSArray.class])
		return @[];
	if (!TGProfileMediaKindSupportsSearch(kind))
		return rows;
	NSString *needle = [TGProfileTrimmed(query) lowercaseString];
	if (!needle.length)
		return rows;
	NSMutableArray *matches = [NSMutableArray array];
	for (NSDictionary *row in rows){
		if (![row isKindOfClass:NSDictionary.class])
			continue;
		NSString *text = row[@"docName"] ?: row[@"audioTitle"] ?: row[@"text"] ?: @"";
		NSString *performer = row[@"audioPerformer"] ?: @"";
		if (![text isKindOfClass:NSString.class]) text = @"";
		if (![performer isKindOfClass:NSString.class]) performer = @"";
		if ([text.lowercaseString rangeOfString:needle].location != NSNotFound ||
				[performer.lowercaseString rangeOfString:needle].location != NSNotFound)
			[matches addObject:row];
	}
	return matches;
}

NSURL *TGProfileFirstURL(NSString *text, NSArray *entities) {
	if (![entities isKindOfClass:NSArray.class])
		return nil;
	for (NSDictionary *entity in entities){
		NSDictionary *type = entity[@"type"];
		NSString *name = [type isKindOfClass:NSDictionary.class] ? type[@"@type"] : nil;
		NSString *url = nil;
		if ([name isEqualToString:@"textEntityTypeTextUrl"])
			url = type[@"url"];
		else if ([name isEqualToString:@"textEntityTypeUrl"]){
			NSInteger offset = [entity[@"offset"] integerValue], length = [entity[@"length"] integerValue];
			if (length > 0 && (NSUInteger)(offset + length) <= text.length)
				url = [text substringWithRange:NSMakeRange((NSUInteger)offset, (NSUInteger)length)];
		}
		if (!url.length)
			continue;
		NSURL *parsed = [NSURL URLWithString:url];
		return parsed.scheme.length ? parsed
				: [NSURL URLWithString:[@"https://" stringByAppendingString:url]];
	}
	return nil;
}

NSString *TGProfileDurationText(NSNumber *seconds) {
	return [seconds integerValue] > 0 ? TGUIFormatCallDuration([seconds integerValue]) : nil;
}

NSArray *TGGiftCollectionTabs(NSArray *collections, BOOL canEdit) {
	NSMutableArray *tabs = [NSMutableArray arrayWithObject:@{@"title" : @"All Gifts", @"kind" : @"0"}];
	for (NSDictionary *collection in collections)
		if (canEdit || [collection[@"giftCount"] integerValue] > 0)
			[tabs addObject:@{@"title" : collection[@"name"] ?: @"",
					@"kind" : [collection[@"id"] stringValue] ?: @"0"}];
	if (canEdit)
		[tabs addObject:@{@"title" : @"Add Collection", @"kind" : @"add"}];
	return tabs.count > 1 ? tabs : nil;
}

NSArray *TGStoryAlbumTabs(NSArray *albums) {
	NSMutableArray *tabs = [NSMutableArray arrayWithObject:@{@"title" : @"All Stories", @"kind" : @"0"}];
	for (NSDictionary *album in albums)
		[tabs addObject:@{@"title" : album[@"name"] ?: @"",
				@"kind" : [album[@"albumId"] stringValue] ?: @"0"}];
	return tabs.count > 1 ? tabs : nil;
}

NSString *TGGiftCollectionName(NSString *text, NSInteger limit) {
	NSString *name = [text stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if ((NSInteger)name.length <= limit)
		return name ?: @"";
	NSRange last = [name rangeOfComposedCharacterSequenceAtIndex:(NSUInteger)limit];
	return [name substringToIndex:last.location];
}

NSArray *TGGiftsOutsideCollection(NSArray *gifts, NSInteger collectionId) {
	NSMutableArray *outside = [NSMutableArray array];
	for (NSDictionary *gift in gifts)
		if ([gift[@"receivedGiftId"] length] && ![gift[@"collectionIds"] containsObject:@(collectionId)])
			[outside addObject:gift];
	return outside;
}

NSArray *TGProfileArrayMoving(NSArray *array, NSInteger from, NSInteger to) {
	NSInteger count = (NSInteger)array.count;
	if (from < 0 || to < 0 || from >= count || to >= count)
		return array;
	NSMutableArray *moved = [array mutableCopy];
	id item = moved[(NSUInteger)from];
	[moved removeObjectAtIndex:(NSUInteger)from];
	[moved insertObject:item atIndex:(NSUInteger)to];
	return moved;
}

NSString *TGProfilePrivacyLine(NSString *field, NSString *rule) {
	BOOL bio = [field isEqualToString:@"bio"];
	if ([rule isEqualToString:@"everybody"])
		return bio ? @"Everyone can see your bio. [Change >]()"
				: @"Everyone can see your birthday. [Change >]()";
	if ([rule isEqualToString:@"contacts"])
		return bio ? @"Only your contacts can see your bio. [Change >]()"
				: @"Only your contacts can see your birthday. [Change >]()";
	if ([rule isEqualToString:@"nobody"])
		return bio ? @"Nobody can see your bio. [Change >]()"
				: @"Nobody can see your birthday. [Change >]()";
	return bio ? @"A few words about you." : nil;
}

NSString *TGProfileBirthdayFieldText(NSInteger day, NSInteger month, NSInteger year) {
	if (day <= 0)
		return nil;
	static NSArray *months = nil;
	if (!months) months = @[@"", @"January", @"February", @"March", @"April",
			@"May", @"June", @"July", @"August", @"September", @"October",
			@"November", @"December"];
	NSString *name = (month > 0 && month < 13) ? months[(NSUInteger)month] : @"";
	if (year > 0){
		NSString *key = [name stringByAppendingString:@" %1$@, %2$@"];
		return TGLocalizedFormat(key,
				[NSString stringWithFormat:@"%ld", (long)day],
				[NSString stringWithFormat:@"%ld", (long)year]);
	}
	NSString *key = [name stringByAppendingString:@" %@"];
	return TGLocalizedFormat(key, [NSString stringWithFormat:@"%ld", (long)day]);
}

NSString *TGProfilePhotoDateText(double date, NSString *language) {
	return TGUIFormatDate(date, NSDateFormatterMediumStyle, NSDateFormatterNoStyle,
			language) ?: TGLocalized(@"Profile Photos");
}

NSString *TGProfileUserName(NSDictionary *user) {
	if (!user) return @"";
	NSString *first = user[@"first_name"] ?: @"";
	NSString *last = user[@"last_name"] ?: @"";
	if (first.length && last.length)
		return [NSString stringWithFormat:@"%@ %@", first, last];
	return first.length ? first : last;
}

NSString *TGProfileFixedStatus(NSDictionary *user) {
	if (![user isKindOfClass:NSDictionary.class])
		return nil;
	if ([user[@"is_support"] boolValue])
		return TGLocalized(@"support");
	NSDictionary *type = [user[@"type"] isKindOfClass:NSDictionary.class] ? user[@"type"] : nil;
	if ([type[@"@type"] isEqualToString:@"userTypeDeleted"])
		return @"";
	if (![type[@"@type"] isEqualToString:@"userTypeBot"])
		return nil;
	NSInteger users = [type[@"active_user_count"] integerValue];
	if (users > 0)
		return TGStatusGroupDigits(TGLocalizedPlural(@"1 user", @"%d users", users), users);
	return TGLocalized(@"bot");
}

NSArray *TGAffiliateCommissionChoices(NSInteger active) {
	NSMutableArray *out = [NSMutableArray array];
	for (NSNumber *stop in @[@10, @50, @100, @150, @200, @250, @300, @400, @500, @600, @700, @800, @900]){
		if (active > 0 && active < stop.integerValue && ![out containsObject:@(active)])
			[out addObject:@(active)];
		if (stop.integerValue >= active)
			[out addObject:stop];
	}
	if (!out.count && active > 0)
		[out addObject:@(active)];
	return out;
}

NSArray *TGAffiliateDurationChoices(NSInteger active, BOOL running) {
	if (running && active == 0)
		return @[@0];
	NSMutableArray *out = [NSMutableArray array];
	for (NSNumber *stop in @[@1, @3, @6, @12, @24, @36])
		if (!running || stop.integerValue >= active)
			[out addObject:stop];
	[out addObject:@0];
	return out;
}

NSString *TGAffiliateDurationText(NSInteger months) {
	if (months <= 0)
		return TGLocalized(@"Lifetime");
	if (months % 12 == 0)
		return TGLocalizedPlural(@"%d year", @"%d years", months / 12);
	return TGLocalizedPlural(@"%d month", @"%d months", months);
}

NSString *TGProfilePermilleText(NSInteger permille) {
	if (permille % 10 == 0)
		return [NSString stringWithFormat:@"%ld", (long)(permille / 10)];
	return [NSString stringWithFormat:@"%.1f", (double)permille / 10.0];
}

NSArray *TGProfilePhotoViewerItems(NSArray *photos, int64_t userId, BOOL own) {
	NSMutableArray *items = [NSMutableArray array];
	for (NSDictionary *photo in photos){
		NSNumber *small = photo[@"fileId"];
		if (![small isKindOfClass:NSNumber.class])
			continue;
		NSMutableDictionary *item = [@{@"kind" : @"messagePhoto", @"photoId" : small,
				@"bigPhotoId" : photo[@"bigFileId"] ?: small,
				@"date" : photo[@"date"] ?: @0, @"senderId" : @(userId),
				@"text" : @""} mutableCopy];
		// Our own photos can be deleted or made the main one from the viewer.
		if (own && photo[@"photoId"])
			item[@"profilePhotoId"] = photo[@"photoId"];
		[items addObject:item];
	}
	return items;
}

BOOL TGProfileIsSupergroup(int64_t chatId) {
	return chatId < -1000000000000LL;
}

NSArray *TGProfileUserTiles(NSDictionary *flags) {
	BOOL (^is)(NSString *) = ^BOOL(NSString *key){ return [flags[key] boolValue]; };
	BOOL calls = is(@"canCall") && !is(@"isBot") && !is(@"isSupport") && !is(@"isDeleted");
	NSMutableArray *keys = [NSMutableArray array];
	if (!is(@"inChat"))
		[keys addObject:@"message"];
	if (calls)
		[keys addObject:@"call"];
	if (calls && is(@"canVideo"))
		[keys addObject:@"video"];
	[keys addObject:@"mute"];
	if (is(@"inChat"))
		[keys addObject:@"search"];
	if (is(@"isBot") && !is(@"blocked"))
		[keys addObject:@"stop"];
	if (!is(@"isSupport"))
		[keys addObject:@"more"];
	return keys;
}

NSDictionary *TGProfileNameMarks(NSDictionary *flags) {
	BOOL verified = [flags[@"isVerified"] boolValue];
	NSString *tag = [flags[@"isFake"] boolValue] ? @"Fake" : [flags[@"isScam"] boolValue] ? @"Scam" : nil;
	BOOL status = !tag && [flags[@"hasStatus"] boolValue];
	NSMutableDictionary *marks = [@{@"verified" : @(verified), @"status" : @(status),
			@"premium" : @(!tag && !status && !verified && [flags[@"isPremium"] boolValue])} mutableCopy];
	if (tag && !verified)
		marks[@"tag"] = tag;
	return marks;
}

NSArray *TGProfileChatTiles(NSDictionary *flags) {
	BOOL (^is)(NSString *) = ^BOOL(NSString *key){ return [flags[key] boolValue]; };
	BOOL message = is(@"isChannel") && is(@"hasDirect") && !is(@"managesDirect");
	NSMutableArray *keys = [NSMutableArray array];
	if (is(@"hasVideoChat") || is(@"canStartVideoChat"))
		[keys addObject:@"voice"];
	if (message)
		[keys addObject:@"message"];
	[keys addObject:@"mute"];
	if (!message && is(@"isChannel") && is(@"hasDiscussion"))
		[keys addObject:@"discuss"];
	if (is(@"canSearch"))
		[keys addObject:@"search"];
	if (is(@"isSupergroup") && is(@"isMember") && !is(@"canManage"))
		[keys addObject:@"leave"];
	[keys addObject:@"more"];
	if (keys.count > 5 && [keys containsObject:@"discuss"])
		[keys removeObject:@"search"];
	if (keys.count > 5)
		[keys removeObject:@"leave"];
	return keys;
}

NSArray *TGProfileTopicInfoRows(NSString *link) {
	NSString *shown = TGProfileShortLinkText(link);
	if (!shown.length)
		return @[];
	return @[@{@"kind" : @"invite", @"label" : @"Link", @"value" : shown}];
}
