//
// TGMessageCard.m - read flattened message dictionaries into bubble cards.
//
#import "TGMessageCard.h"
#import "TGLocalization.h"
#import "TGUIFormat.h"

FOUNDATION_EXPORT NSString *TGMessageCardPrice(NSString *currency, int64_t amount);

@implementation TGMessageCard

- (instancetype)init {
	self = [super init];
	if (self) {
		_kicker = @"";
		_title = @"";
		_lines = @[];
		_titleStatusEmojiId = 0;
		_imageColour = -1;
	}
	return self;
}

- (void)setKicker:(NSString *)kicker {
	_kicker = kicker ? [kicker copy] : @"";
}

- (void)setTitle:(NSString *)title {
	_title = title ? [title copy] : @"";
}

- (void)setLines:(NSArray *)lines {
	_lines = lines ? [lines copy] : @[];
}

@end

static NSString *TGMCString(id value) {
	if ([value isKindOfClass:[NSString class]])
		return value;
	return @"";
}

static int64_t TGMCInt64(id value) {
	if ([value respondsToSelector:@selector(longLongValue)])
		return [value longLongValue];
	return 0;
}

static BOOL TGMCBool(id value) {
	if ([value respondsToSelector:@selector(boolValue)])
		return [value boolValue];
	return NO;
}

static BOOL TGMCIsZeroDecimalCurrency(NSString *currency) {
	if (![currency isKindOfClass:[NSString class]])
		return NO;
	static NSSet *set = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		set = [[NSSet alloc] initWithObjects:
			@"JPY", @"KRW", @"VND", @"CLP", @"ISK", @"UGX",
			@"PYG", @"XAF", @"XOF", @"KMF", @"GNF", @"RWF",
			@"DJF", @"BIF", @"VUV", @"XPF", nil];
	});
	return [set containsObject:currency];
}

NSString *TGMessageCardPrice(NSString *currency, int64_t amount) {
	NSString *curr = [currency isKindOfClass:[NSString class]] ? currency : @"";
	if ([curr isEqualToString:@"XTR"]) {
		if (amount == 1)
			return @"1 Star";
		return TGLocalizedPluralValue(@"%@ Star", @"%@ Stars", [NSString stringWithFormat:@"%lld", (long long)amount], (NSInteger)amount);
	}
	if (TGMCIsZeroDecimalCurrency(curr)) {
		return [NSString stringWithFormat:@"%lld %@", (long long)amount, curr];
	}
	int64_t major = amount / 100;
	int64_t minor = llabs(amount % 100);
	if ([curr isEqualToString:@"USD"]) {
		return [NSString stringWithFormat:@"$%lld.%02lld", (long long)major, (long long)minor];
	}
	if (curr.length == 0) {
		return [NSString stringWithFormat:@"%lld.%02lld", (long long)major, (long long)minor];
	}
	return [NSString stringWithFormat:@"%lld.%02lld %@", (long long)major, (long long)minor, curr];
}

static NSString *TGMCPrizeLine(int64_t starCount, int64_t premiumMonths, int64_t winnerCount) {
	if (starCount > 0) {
		return (starCount == 1) ? @"1 Star" : TGLocalizedPluralValue(@"%@ Star", @"%@ Stars", [NSString stringWithFormat:@"%lld", (long long)starCount], (NSInteger)starCount);
	}
	if (premiumMonths > 0) {
		NSString *subs = (winnerCount == 1) ? @"1 Telegram Premium subscription"
											: TGLocalizedPluralValue(@"%@ Telegram Premium subscription", @"%@ Telegram Premium subscriptions", [NSString stringWithFormat:@"%lld", (long long)winnerCount], (NSInteger)winnerCount);
		NSString *months = (premiumMonths == 1) ? @"1 month"
												: TGLocalizedPluralValue(@"%@ month", @"%@ months", [NSString stringWithFormat:@"%lld", (long long)premiumMonths], (NSInteger)premiumMonths);
		return [NSString stringWithFormat:@"%@ for %@", subs, months];
	}
	return nil;
}

static NSString *TGMCFormatGiveawayDate(int64_t timestamp) {
	NSDate *date = [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)timestamp];
	NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
	formatter.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
	formatter.dateFormat = @"MMM d, yyyy";
	formatter.timeZone = [NSTimeZone defaultTimeZone];
	return [formatter stringFromDate:date];
}

static NSString *TGMCDurationString(int64_t duration) {
	int64_t h = duration / 3600;
	int64_t m = (duration % 3600) / 60;
	int64_t s = duration % 60;
	if (h > 0) {
		return [NSString stringWithFormat:@"Duration %lld:%02lld:%02lld", (long long)h, (long long)m, (long long)s];
	}
	return [NSString stringWithFormat:@"Duration %lld:%02lld", (long long)m, (long long)s];
}

static NSString *TGMCUserName(id rawUser) {
	if (![rawUser isKindOfClass:[NSDictionary class]])
		return @"Deleted Account";
	NSDictionary *user = (NSDictionary *)rawUser;
	NSString *first = TGMCString(user[@"firstName"]);
	NSString *last = TGMCString(user[@"lastName"]);
	NSString *full;
	if (first.length && last.length)
		full = [NSString stringWithFormat:@"%@ %@", first, last];
	else if (first.length)
		full = first;
	else
		full = last;
	NSString *trimmed = [full stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	return trimmed.length ? trimmed : @"Deleted Account";
}

static NSArray *TGMCCapLines(NSArray *lines) {
	if (lines.count > 4)
		return [lines subarrayWithRange:NSMakeRange(0, 4)];
	return lines ?: @[];
}

/// ponytail: ten names at most, the rest are counted ("and 90 more!"); a
/// hundred winners would be a bubble five screens tall.
static NSArray *TGMCChips(NSArray *ids) {
	return [ids subarrayWithRange:NSMakeRange(0, MIN(ids.count, (NSUInteger)10))];
}

/// ChatMessageGiveawayBubbleContentNode participantsText.
static NSString *TGMCParticipantsLine(BOOL group, BOOL onlyNew, BOOL many) {
	if (onlyNew)
		return many ? (group ? TGLocalized(@"All users who join the groups below after this date:")
							: TGLocalized(@"All users who join the channels below after this date:"))
				: (group ? TGLocalized(@"All users who join this group after this date:")
						: TGLocalized(@"All users who join this channel after this date:"));
	return many ? (group ? TGLocalized(@"All members of the groups below:")
						: TGLocalized(@"All subscribers of the channels below:"))
			: (group ? TGLocalized(@"All members of this group:")
					: TGLocalized(@"All subscribers of this channel:"));
}

/// "from Italy, Spain and France".
static NSString *TGMCCountriesLine(id codes) {
	NSMutableArray *names = [NSMutableArray array];
	for (id code in [codes isKindOfClass:[NSArray class]] ? codes : @[])
		if ([code isKindOfClass:[NSString class]])
			[names addObject:[[NSLocale currentLocale] displayNameForKey:NSLocaleCountryCode value:code] ?: code];
	if (!names.count)
		return nil;
	NSString *last = names.lastObject;
	[names removeLastObject];
	return TGLocalizedFormat(@"from %@", names.count ? [NSString stringWithFormat:@"%@%@%@",
			[names componentsJoinedByString:@", "], TGLocalized(@" and "), last] : last);
}

/// Official's gift title: "Gift from Alice", "Gift for Bob", or "Gift".
static NSString *TGMCGiftTitle(NSDictionary *row) {
	NSString *peer = TGMCString(row[@"peerName"]);
	if (!peer.length)
		return TGLocalized(@"Gift");
	return TGMCBool(row[@"outgoing"]) ? TGLocalizedFormat(@"Gift for %@", peer)
			: TGLocalizedFormat(@"Gift from %@", peer);
}

TGMessageCard *TGMessageCardForRow(NSDictionary *row) {
	if (![row isKindOfClass:[NSDictionary class]])
		return nil;

	int64_t rowId = TGMCInt64(row[@"id"]);

	// 1. invoice that sells paid media; any other invoice, like a game, is
	// official's attached content, drawn as a link preview (TGFlattenMessage).
	id rawInvoice = row[@"invoice"];
	if ([rawInvoice isKindOfClass:[NSDictionary class]] && [rawInvoice count] > 0 &&
			TGMCBool(rawInvoice[@"hasPaidMedia"])) {
		NSDictionary *invoice = (NSDictionary *)rawInvoice;
		TGMessageCard *card = [[TGMessageCard alloc] init];
		card.kicker = TGMCBool(invoice[@"isTest"]) ? @"Test Invoice" : @"Invoice";
		NSString *title = TGMCString(invoice[@"title"]);
		card.title = title.length ? title : @"Invoice";
		NSString *desc = TGMCString(invoice[@"description"]);
		// Paid media in an invoice speaks through its own caption, as a paid
		// media post does (official renders the invoice's extended media with
		// the message text under it).
		NSString *caption = TGMCBool(invoice[@"hasPaidMedia"])
				? TGMCString(invoice[@"paidMediaCaption"]) : @"";
		if (caption.length)
			desc = caption;
		card.lines = desc.length ? @[desc] : @[];
		card.imageFileId = TGMCInt64(invoice[@"photoFileId"]);
		card.imageAspect = 1.0f;
		card.action = TGMessageCardActionPay;
		card.actionTargetId = rowId;

		int64_t receiptMessageId = TGMCInt64(invoice[@"receiptMessageId"]);
		if (receiptMessageId != 0) {
			card.buttonTitle = @"Receipt";
		} else {
			NSString *price = TGMessageCardPrice(TGMCString(invoice[@"currency"]), TGMCInt64(invoice[@"totalAmount"]));
			card.buttonTitle = [NSString stringWithFormat:@"Pay %@", price];
		}
		return card;
	}

	// 2. giveaway
	id rawGiveaway = row[@"giveaway"];
	if ([rawGiveaway isKindOfClass:[NSDictionary class]] && [rawGiveaway count] > 0) {
		NSDictionary *giveaway = (NSDictionary *)rawGiveaway;
		TGMessageCard *card = [[TGMessageCard alloc] init];
		card.centred = YES;   // ChatMessageGiveawayBubbleContentNode
		card.title = TGLocalized(@"Giveaway Prizes");

		NSMutableArray *lines = [NSMutableArray array];
		int64_t winnerCount = TGMCInt64(giveaway[@"winnerCount"]);
		NSString *prize = TGMCPrizeLine(TGMCInt64(giveaway[@"starCount"]), TGMCInt64(giveaway[@"premiumMonths"]), winnerCount);
		if (prize.length)
			[lines addObject:prize];

		NSString *desc = TGMCString(giveaway[@"prizeDescription"]);
		if (desc.length)
			[lines addObject:desc];

		// Who takes part, the chats to join under it, from which countries,
		// then the date: official's order.
		NSMutableArray *chats = [NSMutableArray array];
		int64_t boosted = TGMCInt64(giveaway[@"boostedChatId"]);
		if (boosted) {
			[chats addObject:@(boosted)];
			if ([giveaway[@"additionalChatIds"] isKindOfClass:[NSArray class]])
				[chats addObjectsFromArray:giveaway[@"additionalChatIds"]];
			[lines addObject:TGMCParticipantsLine(TGMCBool(row[@"boostedIsGroup"]),
					TGMCBool(giveaway[@"onlyNewMembers"]), chats.count > 1)];
			card.chipIds = TGMCChips(chats);
			card.chipsAfterLine = lines.count;
			NSString *countries = TGMCCountriesLine(giveaway[@"countryCodes"]);
			if (countries.length)
				[lines addObject:countries];
		}

		int64_t selDate = TGMCInt64(giveaway[@"winnersSelectionDate"]);
		if (selDate > 0) {
			[lines addObject:[NSString stringWithFormat:@"Winners selected on %@", TGMCFormatGiveawayDate(selDate)]];
		}

		card.lines = lines;
		card.imageFileId = TGMCInt64(giveaway[@"stickerFileId"]);
		card.imageAspect = 1.0f;
		card.buttonTitle = @"Learn More";
		card.action = TGMessageCardActionOpenGiveaway;
		card.actionTargetId = rowId;
		return card;
	}

	// 3. giveawayWinners
	id rawWinners = row[@"giveawayWinners"];
	if ([rawWinners isKindOfClass:[NSDictionary class]] && [rawWinners count] > 0) {
		NSDictionary *winners = (NSDictionary *)rawWinners;
		TGMessageCard *card = [[TGMessageCard alloc] init];
		card.centred = YES;
		card.title = TGLocalized(@"Winners Selected!");

		NSMutableArray *lines = [NSMutableArray array];
		int64_t winnerCount = TGMCInt64(winners[@"winnerCount"]);
		[lines addObject:(winnerCount == 1) ? @"1 winner" : [NSString stringWithFormat:@"%lld winners", (long long)winnerCount]];

		NSString *prize = TGMCPrizeLine(TGMCInt64(winners[@"starCount"]), TGMCInt64(winners[@"premiumMonths"]), winnerCount);
		if (prize.length)
			[lines addObject:prize];

		int64_t unclaimed = TGMCInt64(winners[@"unclaimedPrizeCount"]);
		if (unclaimed > 0) {
			[lines addObject:(unclaimed == 1) ? @"1 unclaimed prize" : [NSString stringWithFormat:@"%lld unclaimed prizes", (long long)unclaimed]];
		}

		if (TGMCBool(winners[@"wasRefunded"]))
			[lines addObject:@"The giveaway was refunded"];

		NSArray *people = [winners[@"winnerUserIds"] isKindOfClass:[NSArray class]] ? winners[@"winnerUserIds"] : nil;
		if (people.count) {
			[lines addObject:winnerCount == 1 ? TGLocalized(@"Winner") : TGLocalized(@"Winners")];
			card.chipIds = TGMCChips(people);
			card.chipsAfterLine = lines.count;
			int64_t more = winnerCount - (int64_t)card.chipIds.count;
			if (more > 0)
				[lines addObject:TGLocalizedFormat(@"and %@ more!", @(more))];
		}

		card.lines = lines;
		card.imageFileId = 0;
		card.imageAspect = 0.0f;
		card.buttonTitle = @"Learn More";
		card.action = TGMessageCardActionOpenGiveaway;
		card.actionTargetId = TGMCInt64(winners[@"giveawayMessageId"]);
		return card;
	}

	// 4. gift
	id rawGift = row[@"gift"];
	if ([rawGift isKindOfClass:[NSDictionary class]] && [rawGift count] > 0) {
		NSDictionary *gift = (NSDictionary *)rawGift;
		TGMessageCard *card = [[TGMessageCard alloc] init];
		// Official's centred gift card (ChatMessageGiftBubbleContentNode,
		// .starGift): who it is from or for, the note or what became of
		// the gift, View.
		card.plate = YES;
		card.title = TGMCGiftTitle(row);
		int64_t sellStars = TGMCInt64(gift[@"sellStarCount"]);
		NSString *stars = TGLocalizedPluralValue(@"%@ Star", @"%@ Stars",
				[NSString stringWithFormat:@"%lld", (long long)sellStars], (NSInteger)sellStars);
		NSString *text = TGMCString(gift[@"text"]);
		BOOL incoming = !TGMCBool(row[@"outgoing"]);
		if (!text.length) {
			if (TGMCBool(gift[@"wasUpgraded"]))
				text = TGLocalized(@"This gift was upgraded.");
			else if (incoming && TGMCBool(gift[@"wasConverted"]))
				text = TGLocalizedFormat(@"You converted this gift to %@.", stars);
			else if (incoming && TGMCBool(gift[@"isSaved"]))
				text = sellStars > 0
						? TGLocalizedFormat(@"You are displaying this gift on your page. You can also convert it to %@.", stars)
						: TGLocalized(@"You are displaying this gift on your page.");
			else if (incoming)
				text = sellStars > 0
						? TGLocalizedFormat(@"Display this gift on your page or convert it to %@.", stars)
						: TGLocalized(@"Display this gift on your page.");
		}
		card.lines = text.length ? @[text] : @[];
		int64_t thumbId = TGMCInt64(gift[@"stickerThumbFileId"]);
		int64_t stickerId = TGMCInt64(gift[@"stickerFileId"]);
		card.imageFileId = (thumbId > 0) ? thumbId : stickerId;
		card.stickerFileId = stickerId;
		card.imageAspect = 1.0f;
		card.buttonTitle = TGLocalized(@"View");
		card.action = TGMessageCardActionViewGift;
		card.actionTargetId = TGMCInt64(gift[@"giftId"]);
		return card;
	}

	// 5. upgradedGift
	id rawUpgraded = row[@"upgradedGift"];
	if ([rawUpgraded isKindOfClass:[NSDictionary class]] && [rawUpgraded count] > 0) {
		NSDictionary *upgraded = (NSDictionary *)rawUpgraded;
		TGMessageCard *card = [[TGMessageCard alloc] init];
		card.plate = YES;
		card.title = TGMCGiftTitle(row);

		NSString *title = TGMCString(upgraded[@"title"]);
		int64_t number = TGMCInt64(upgraded[@"number"]);
		NSMutableArray *lines = [NSMutableArray array];
		if (title.length)
			[lines addObject:number ? [NSString stringWithFormat:@"%@ #%lld", title, (long long)number] : title];
		NSString *model = TGMCString(upgraded[@"modelName"]);
		if (model.length)
			[lines addObject:[NSString stringWithFormat:@"Model: %@", model]];
		NSString *symbol = TGMCString(upgraded[@"symbolName"]);
		if (symbol.length)
			[lines addObject:[NSString stringWithFormat:@"Symbol: %@", symbol]];
		NSString *backdrop = TGMCString(upgraded[@"backdropName"]);
		if (backdrop.length)
			[lines addObject:[NSString stringWithFormat:@"Backdrop: %@", backdrop]];

		card.lines = TGMCCapLines(lines);
		int64_t modelStickerId = TGMCInt64(upgraded[@"modelStickerFileId"]);
		card.imageFileId = modelStickerId;
		card.stickerFileId = modelStickerId;
		card.imageAspect = 1.0f;
		card.buttonTitle = TGLocalized(@"View");
		card.action = TGMessageCardActionViewGift;
		card.actionTargetId = rowId;
		return card;
	}

	// 6. a game is attached content, drawn as a link preview (TGFlattenMessage).
	// 7. sharedUsers
	id rawUsers = row[@"sharedUsers"];
	if ([rawUsers isKindOfClass:[NSArray class]] && [rawUsers count] > 0) {
		NSArray *users = (NSArray *)rawUsers;
		TGMessageCard *card = [[TGMessageCard alloc] init];
		if (users.count == 1) {
			card.kicker = @"Shared contact";
			NSDictionary *user = [users[0] isKindOfClass:[NSDictionary class]] ? users[0] : @{};
			card.title = TGMCUserName(user);
			NSString *username = TGMCString(user[@"username"]);
			if (username.length) {
				NSString *handle = [username hasPrefix:@"@"] ? username : [NSString stringWithFormat:@"@%@", username];
				card.lines = @[handle];
			} else {
				card.lines = @[];
			}
			card.imageFileId = TGMCInt64(user[@"photoFileId"]);
			card.imageAspect = 1.0f;
			card.imageIsRound = YES;
			card.buttonTitle = @"Open";
			card.action = TGMessageCardActionOpenUser;
			card.actionTargetId = TGMCInt64(user[@"userId"]);
		} else {
			card.kicker = @"Shared contacts";
			card.title = TGLocalizedPluralValue(@"%@ contact", @"%@ contacts", [NSString stringWithFormat:@"%lu", (unsigned long)users.count], (NSInteger)users.count);
			NSMutableArray *lines = [NSMutableArray array];
			NSUInteger count = MIN((NSUInteger)4, users.count);
			for (NSUInteger i = 0; i < count; i++) {
				[lines addObject:TGMCUserName(users[i])];
			}
			card.lines = lines;
			card.imageFileId = 0;
			card.imageAspect = 0.0f;
			card.imageIsRound = NO;
			card.buttonTitle = @"Open";
			card.action = TGMessageCardActionOpenUser;
			NSDictionary *first = [users[0] isKindOfClass:[NSDictionary class]] ? users[0] : @{};
			card.actionTargetId = TGMCInt64(first[@"userId"]);
		}
		return card;
	}

	// 8. sharedChat
	id rawChat = row[@"sharedChat"];
	if ([rawChat isKindOfClass:[NSDictionary class]] && [rawChat count] > 0) {
		NSDictionary *chat = (NSDictionary *)rawChat;
		TGMessageCard *card = [[TGMessageCard alloc] init];
		card.kicker = @"Shared chat";
		NSString *title = TGMCString(chat[@"title"]);
		card.title = title.length ? title : @"Chat";
		NSString *username = TGMCString(chat[@"username"]);
		if (username.length) {
			NSString *handle = [username hasPrefix:@"@"] ? username : [NSString stringWithFormat:@"@%@", username];
			card.lines = @[handle];
		} else {
			card.lines = @[];
		}
		card.imageFileId = TGMCInt64(chat[@"photoFileId"]);
		card.imageAspect = 1.0f;
		card.imageIsRound = YES;
		card.buttonTitle = @"Open";
		card.action = TGMessageCardActionOpenChat;
		card.actionTargetId = TGMCInt64(chat[@"chatId"]);
		return card;
	}

	// 9. groupCall
	id rawCall = row[@"groupCall"];
	if ([rawCall isKindOfClass:[NSDictionary class]] && [rawCall count] > 0) {
		NSDictionary *call = (NSDictionary *)rawCall;
		TGMessageCard *card = [[TGMessageCard alloc] init];
		card.kicker = TGMCBool(call[@"isVideo"]) ? @"Video chat" : @"Voice chat";
		BOOL isActive = TGMCBool(call[@"isActive"]);
		int64_t startDate = TGMCInt64(call[@"startDate"]);
		if (isActive)
			card.title = @"Ongoing";
		else if (TGMCBool(call[@"wasMissed"]))
			card.title = @"Missed";
		else if (startDate > 0)
			card.title = @"Scheduled";
		else
			card.title = @"Ended";

		int64_t duration = TGMCInt64(call[@"duration"]);
		if (duration > 0) {
			card.lines = @[TGMCDurationString(duration)];
		} else if (!isActive && startDate > 0) {
			NSString *when = TGUIFormatScheduledWhen((NSTimeInterval)startDate, [[NSDate date] timeIntervalSince1970]);
			card.lines = when.length ? @[when] : @[];
		} else {
			card.lines = @[];
		}

		if (isActive) {
			card.buttonTitle = @"Join";
			card.action = TGMessageCardActionJoinCall;
			card.actionTargetId = TGMCInt64(call[@"groupCallId"]);
		} else {
			card.buttonTitle = nil;
			card.action = TGMessageCardActionNone;
			card.actionTargetId = 0;
		}
		return card;
	}

	// 10. story
	id rawStory = row[@"story"];
	if ([rawStory isKindOfClass:[NSDictionary class]] && [rawStory count] > 0) {
		NSDictionary *story = (NSDictionary *)rawStory;
		TGMessageCard *card = [[TGMessageCard alloc] init];
		NSString *poster = TGMCString(row[@"peerName"]);
		int64_t photoId = TGMCInt64(story[@"photoFileId"]);
		if (photoId == 0)
			photoId = TGMCInt64(story[@"thumbFileId"]);
		card.imageFileId = photoId;
		if (TGMCBool(story[@"viaMention"])) {
			// ChatMessageStoryMentionContentNode: a centred card, the story
			// in a circle, View Story.
			card.plate = YES;
			card.imageIsRound = YES;
			card.imageAspect = 1.0f;
			card.lines = @[TGMCBool(row[@"outgoing"]) ? TGLocalizedFormat(@"You mentioned %@\nin a story", poster)
					: TGLocalizedFormat(@"%@ mentioned you\nin a story", poster)];
			card.buttonTitle = TGLocalized(@"View Story");
		} else {
			// A forwarded story: official's forward header over the story
			// itself, and a tap on it plays it.
			card.kicker = TGLocalized(@"Forwarded Story");
			card.lines = poster.length ? @[TGLocalizedFormat(@"From: %@", poster)] : @[];
			card.imageAspect = 0.75f;
			card.imageWide = YES;
		}
		card.action = TGMessageCardActionOpenStory;
		card.actionTargetId = TGMCInt64(story[@"storyId"]);
		card.actionChatId = TGMCInt64(story[@"posterChatId"]);
		return card;
	}

	// 11. community
	NSString *kind = TGMCString(row[@"kind"]);
	NSString *peer = TGMCString(row[@"peerName"]);
	BOOL outgoing = TGMCBool(row[@"outgoing"]);
	// Official's centred card (ChatMessageProfilePhotoSuggestionContentNode):
	// the photo in a circle, the sentence, View Photo.
	if ([kind isEqualToString:@"messageSuggestProfilePhoto"] && TGMCInt64(row[@"suggestedPhotoFileId"]) > 0) {
		TGMessageCard *card = [[TGMessageCard alloc] init];
		card.plate = YES;
		card.lines = @[outgoing ? TGLocalizedFormat(@"You suggested %@ to use this profile photo.", peer)
				: TGLocalizedFormat(@"%@ suggests you to use this profile photo.", peer)];
		card.imageFileId = TGMCInt64(row[@"suggestedPhotoFileId"]);
		card.imageAspect = 1.0f;
		card.imageIsRound = YES;
		card.buttonTitle = TGLocalized(@"View Photo");
		card.action = TGMessageCardActionAcceptSuggestion;
		return card;
	}
	// ChatMessageWallpaperBubbleContentNode: the new wallpaper in a circle;
	// View Wallpaper only for the one who did not set it.
	id rawWallpaper = row[@"wallpaper"];
	if ([kind isEqualToString:@"messageChatSetBackground"] && [rawWallpaper isKindOfClass:NSDictionary.class]) {
		NSDictionary *wallpaper = rawWallpaper;
		TGMessageCard *card = [[TGMessageCard alloc] init];
		card.plate = YES;
		card.lines = @[outgoing ? TGLocalized(@"You set a new wallpaper for this chat")
				: TGLocalizedFormat(@"%1$@ set a new wallpaper for this chat", peer)];
		int64_t thumb = TGMCInt64(wallpaper[@"thumbFileId"]);
		card.imageFileId = thumb > 0 ? thumb : TGMCInt64(wallpaper[@"fileId"]);
		// A colour or gradient wallpaper has no file: official's preview
		// is the colour itself.
		if (card.imageFileId == 0 && wallpaper[@"colour"])
			card.imageColour = TGMCInt64(wallpaper[@"colour"]);
		card.imageAspect = 1.0f;
		card.imageIsRound = YES;
		card.buttonTitle = outgoing ? nil : TGLocalized(@"View Wallpaper");
		card.action = TGMessageCardActionViewWallpaper;
		card.actionTargetId = rowId;
		return card;
	}
	// ChatMessageBirthdateSuggestionContentNode: the sentence, the date
	// under it, View.
	id rawBirthdate = row[@"suggestedBirthdate"];
	if ([kind isEqualToString:@"messageSuggestBirthdate"] && [rawBirthdate isKindOfClass:NSDictionary.class] &&
			TGMCInt64(rawBirthdate[@"day"]) > 0) {
		NSDictionary *bd = rawBirthdate;
		TGMessageCard *card = [[TGMessageCard alloc] init];
		card.plate = YES;
		NSMutableArray *date = [NSMutableArray arrayWithObjects:
				[NSString stringWithFormat:@"%@ %lld", TGLocalized(@"Day"), TGMCInt64(bd[@"day"])],
				[NSString stringWithFormat:@"%@ %lld", TGLocalized(@"Month"), TGMCInt64(bd[@"month"])], nil];
		if (TGMCInt64(bd[@"year"]) > 0)
			[date addObject:[NSString stringWithFormat:@"%@ %lld", TGLocalized(@"Year"), TGMCInt64(bd[@"year"])]];
		card.lines = @[outgoing ? TGLocalizedFormat(@"You suggested %@ to add a date of birth:", peer)
				: TGLocalizedFormat(@"%@ suggests you to add you date of birth:.", peer),
				[date componentsJoinedByString:@"   "]];
		card.buttonTitle = outgoing ? nil : TGLocalized(@"View");
		card.action = TGMessageCardActionAcceptSuggestion;
		return card;
	}
	if ([kind isEqualToString:@"messageWidget"] && TGMCString(row[@"widgetHtml"]).length) {
		TGMessageCard *card = [[TGMessageCard alloc] init];
		card.kicker = @"Widget";
		card.title = TGMCString(row[@"viaBot"]).length ? [@"@" stringByAppendingString:TGMCString(row[@"viaBot"])] : @"Widget";
		// The card hides the bubble text, so the caption is its line.
		card.lines = TGMCString(row[@"text"]).length ? @[TGMCString(row[@"text"])] : @[];
		card.buttonTitle = @"Open";
		card.action = TGMessageCardActionOpenWidget;
		return card;
	}
	if ([kind isEqualToString:@"messageChatAddedToCommunity"]) {
		TGMessageCard *card = [[TGMessageCard alloc] init];
		card.kicker = @"Community";
		NSString *title = @"Chat added to a community";
		id channelPostVal = row[@"channelPost"];
		id isChannelVal = row[@"isChannel"];
		if (channelPostVal != nil || isChannelVal != nil) {
			BOOL isChan = [channelPostVal boolValue] || [isChannelVal boolValue];
			title = isChan ? @"Channel added to a community" : @"Group added to a community";
		}
		card.title = title;
		card.lines = @[];
		int64_t photoId = TGMCInt64(row[@"imageFileId"]);
		if (photoId == 0)
			photoId = TGMCInt64(row[@"photoFileId"]);
		card.imageFileId = photoId;
		card.imageAspect = 1.0f;
		card.imageIsRound = YES;
		card.buttonTitle = @"View";
		card.action = TGMessageCardActionOpenCommunity;
		int64_t commId = TGMCInt64(row[@"communityId"]);
		if (commId == 0)
			commId = TGMCInt64(row[@"community_id"]);
		card.actionTargetId = commId;
		return card;
	}

	return nil;
}
