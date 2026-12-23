//
// TGPollPresentation.m - the words and marks a poll shows.
//
// Every value read here may be NSNull or a JSON string, so the readers below
// never trust the class they are handed.
//
#import "TGPollPresentation.h"
#import "TGLocalization.h"
#import "TGUIFormat.h"

static long long TGPollLongLong(id value) {
	if ([value isKindOfClass:NSNumber.class] || [value isKindOfClass:NSString.class])
		return [value longLongValue];
	return 0;
}

static BOOL TGPollBool(id value) {
	if ([value isKindOfClass:NSNumber.class] || [value isKindOfClass:NSString.class])
		return [value boolValue];
	return NO;
}

static NSArray *TGPollOptions(NSDictionary *poll) {
	id options = [poll isKindOfClass:NSDictionary.class] ? poll[@"options"] : nil;
	return [options isKindOfClass:NSArray.class] ? options : @[];
}

static NSDictionary *TGPollOptionAt(NSDictionary *poll, NSUInteger index) {
	NSArray *options = TGPollOptions(poll);
	if (index >= options.count)
		return nil;
	id option = options[index];
	return [option isKindOfClass:NSDictionary.class] ? option : nil;
}

static BOOL TGPollOptionChosen(NSDictionary *option) {
	return TGPollBool(option[@"isChosen"]);
}

static BOOL TGPollAnyChosen(NSDictionary *poll) {
	for (NSDictionary *option in TGPollOptions(poll))
		if (TGPollOptionChosen(option))
			return YES;
	return NO;
}

NSString *TGPollOptionText(NSDictionary *option) {
	if (![option isKindOfClass:NSDictionary.class])
		return @"";
	id text = option[@"text"];
	if ([text isKindOfClass:NSString.class])
		return text;
	if ([text isKindOfClass:NSDictionary.class]) {
		id inner = text[@"text"];
		return [inner isKindOfClass:NSString.class] ? inner : @"";
	}
	return @"";
}

NSString *TGPollKindLine(NSDictionary *poll) {
	if (![poll isKindOfClass:NSDictionary.class])
		return @"Poll";
	if (TGPollBool(poll[@"isClosed"]))
		return @"Final results";
	BOOL anonymous = TGPollBool(poll[@"isAnonymous"]);
	if (TGPollBool(poll[@"isQuiz"]))
		return anonymous ? @"Anonymous Quiz" : @"Quiz";
	return anonymous ? @"Anonymous Poll" : @"Poll";
}

NSString *TGPollVotesLine(NSDictionary *poll) {
	long long count = [poll isKindOfClass:NSDictionary.class]
			? TGPollLongLong(poll[@"totalVoterCount"]) : 0;
	if (count < 0)
		count = 0;
	BOOL quiz = [poll isKindOfClass:NSDictionary.class] && TGPollBool(poll[@"isQuiz"]);
	NSString *value = [NSString stringWithFormat:@"%lld", count];
	if (quiz) {
		if (count == 0)
			return @"Nobody answered yet";
		return TGLocalizedFormat(@"%@ answered", value);
	}
	if (count == 0)
		return @"No votes";
	return TGLocalizedPluralValue(@"%@ vote", @"%@ votes", value, (NSInteger)count);
}

NSString *TGPollClosesLine(NSDictionary *poll, NSTimeInterval now) {
	if (![poll isKindOfClass:NSDictionary.class])
		return nil;
	if (TGPollBool(poll[@"isClosed"]))
		return nil;
	NSTimeInterval closeDate = (NSTimeInterval)TGPollLongLong(poll[@"closeDate"]);
	if (closeDate <= 0 || closeDate <= now)
		return nil;

	long long left = (long long)(closeDate - now);
	if (left < 0)
		left = 0;
	if (left >= 86400) {
		long long days = left / 86400;
		return TGLocalizedPluralValue(@"ends in %@ day", @"ends in %@ days",
				[NSString stringWithFormat:@"%lld", days], (NSInteger)days);
	}
	long long hours = left / 3600;
	long long minutes = (left % 3600) / 60;
	long long seconds = left % 60;
	NSString *clock = hours > 0
			? [NSString stringWithFormat:@"%lld:%02lld:%02lld", hours, minutes, seconds]
			: [NSString stringWithFormat:@"%lld:%02lld", minutes, seconds];
	return TGLocalizedFormat(@"ends in %@", clock);
}

/// A poll not yet sent or only scheduled cannot be voted in, but has no
/// tally to show either.
static BOOL TGPollRestrictedWithResults(NSDictionary *poll) {
	id type = poll[@"voteRestriction"];
	if (![type isKindOfClass:NSString.class] || ![type length])
		return NO;
	return ![type isEqualToString:@"pollVoteRestrictionReasonYetUnsent"] &&
			![type isEqualToString:@"pollVoteRestrictionReasonScheduled"];
}

BOOL TGPollShowsResults(NSDictionary *poll) {
	if (![poll isKindOfClass:NSDictionary.class])
		return NO;
	id see = poll[@"canSeeResults"];
	if (see && !TGPollBool(see))
		return NO;
	if (TGPollBool(poll[@"isClosed"]))
		return YES;
	return TGPollAnyChosen(poll) || TGPollRestrictedWithResults(poll);
}

BOOL TGPollCanVote(NSDictionary *poll) {
	if (![poll isKindOfClass:NSDictionary.class])
		return NO;
	if (TGPollBool(poll[@"isClosed"]) || TGPollAnyChosen(poll))
		return NO;
	id type = poll[@"voteRestriction"];
	return !([type isKindOfClass:NSString.class] && [type length]);
}

NSString *TGPollRefusalText(NSDictionary *poll, NSString *chatTitle, BOOL isMember) {
	NSString *why = [poll isKindOfClass:NSDictionary.class] ? poll[@"voteRestriction"] : nil;
	if (![why isKindOfClass:NSString.class] || TGPollBool(poll[@"isClosed"]))
		return nil;
	NSString *text = nil;
	if ([why isEqualToString:@"pollVoteRestrictionReasonCountryRestricted"]){
		NSArray *codes = [poll[@"countryCodes"] isKindOfClass:NSArray.class] ? poll[@"countryCodes"] : @[];
		NSMutableString *countries = [NSMutableString string];
		[codes enumerateObjectsUsingBlock:^(NSString *code, NSUInteger i, BOOL *stop){
			if (i)
				[countries appendString:i + 1 == codes.count ? TGLocalized(@" and ") : @", "];
			// FT is the code of an anonymous Fragment number.
			[countries appendString:[code isEqualToString:@"FT"] ? @"Fragment"
					: [[NSLocale currentLocale] displayNameForKey:NSLocaleCountryCode value:code] ?: code];
		}];
		if (!countries.length)
			return nil;
		text = TGPollBool(poll[@"membersOnly"])
				? TGLocalizedFormat(@"Only subscribers of **%@** from %@ can vote.", chatTitle ?: @"", countries)
				: TGLocalizedFormat(@"Only users from %@ can vote.", countries);
	} else if ([why isEqualToString:@"pollVoteRestrictionReasonMembershipRequired"]){
		text = isMember
				? TGLocalized(@"Only subscribers who joined more than **24 hours** ago can vote.")
				: TGLocalizedFormat(@"Only subscribers of **%@** can vote.", chatTitle ?: @"");
	}
	return [text stringByReplacingOccurrencesOfString:@"**" withString:@""];
}

NSUInteger TGPollDisplayIndex(NSDictionary *poll, NSUInteger row) {
	NSArray *order = [poll isKindOfClass:NSDictionary.class] ? poll[@"displayOrder"] : nil;
	NSUInteger count = TGPollOptions(poll).count;
	if (![order isKindOfClass:NSArray.class] || order.count != count || row >= count)
		return row;
	long long index = TGPollLongLong(order[row]);
	return (index >= 0 && (NSUInteger)index < count) ? (NSUInteger)index : row;
}

TGPollMark TGPollMarkForOption(NSDictionary *poll, NSUInteger index) {
	NSDictionary *option = TGPollOptionAt(poll, index);
	if (!option)
		return TGPollMarkNone;
	// Results kept back: only this account's own answer is marked.
	if (!TGPollShowsResults(poll))
		return TGPollOptionChosen(option) ? TGPollMarkChosen : TGPollMarkNone;

	BOOL chosen = TGPollOptionChosen(option);
	if (TGPollBool(poll[@"isQuiz"])) {
		long long correct = TGPollLongLong(poll[@"correctOption"]);
		if (correct >= 0 && (long long)index == correct)
			return TGPollMarkCorrect;
		return chosen ? TGPollMarkWrong : TGPollMarkNone;
	}
	return chosen ? TGPollMarkChosen : TGPollMarkNone;
}

NSArray *TGPollVoteIndexes(NSIndexSet *pending) {
	if (![pending isKindOfClass:NSIndexSet.class] || !pending.count)
		return @[];
	NSMutableArray *indexes = [NSMutableArray array];
	[pending enumerateIndexesUsingBlock:^(NSUInteger index, BOOL *stop) {
		[indexes addObject:@(index)];
	}];
	return indexes;
}

BOOL TGPollCanRetract(NSDictionary *poll) {
	if (![poll isKindOfClass:NSDictionary.class])
		return NO;
	if (TGPollBool(poll[@"isClosed"]) || TGPollBool(poll[@"isQuiz"]))
		return NO;
	if (!TGPollBool(poll[@"allowsRevoting"]))
		return NO;
	return TGPollAnyChosen(poll);
}

BOOL TGPollCanAddOption(NSDictionary *poll) {
	if (![poll isKindOfClass:NSDictionary.class])
		return NO;
	return TGPollBool(poll[@"canAddOption"]) && !TGPollBool(poll[@"isClosed"]);
}

NSString *TGPollAddOptionText(NSString *typed) {
	if (![typed isKindOfClass:NSString.class])
		return @"";
	NSCharacterSet *blank = [NSCharacterSet whitespaceAndNewlineCharacterSet];
	NSString *clean = [typed stringByTrimmingCharactersInSet:blank];
	static const NSUInteger kLimit = 100;
	if (clean.length <= kLimit)
		return clean;
	// Stop before the composed character that would cross the limit, so an
	// emoji is never cut in half.
	NSUInteger end = 0;
	while (end < clean.length) {
		NSUInteger next = NSMaxRange([clean rangeOfComposedCharacterSequenceAtIndex:end]);
		if (next > kLimit)
			break;
		end = next;
	}
	return [[clean substringToIndex:end] stringByTrimmingCharactersInSet:blank];
}

NSArray *TGPollVotesAfterToggle(NSDictionary *poll, NSInteger index) {
	NSArray *options = [poll isKindOfClass:NSDictionary.class] ? poll[@"options"] : nil;
	id refusal = poll[@"voteRestriction"];
	if (index < 0 || index >= (NSInteger)options.count || TGPollBool(poll[@"isClosed"]) ||
			([refusal isKindOfClass:NSString.class] && [refusal length]))
		return nil;
	if (TGPollAnyChosen(poll) && (TGPollBool(poll[@"isQuiz"]) || !TGPollBool(poll[@"allowsRevoting"])))
		return nil;
	NSMutableArray *votes = [NSMutableArray array];
	[options enumerateObjectsUsingBlock:^(NSDictionary *option, NSUInteger i, BOOL *stop){
		if (TGPollBool(option[@"isChosen"]))
			[votes addObject:@(i)];
	}];
	if ([votes containsObject:@(index)]) {
		[votes removeObject:@(index)];
		return votes;
	}
	if (!TGPollBool(poll[@"allowsMultiple"]))
		[votes removeAllObjects];
	[votes addObject:@(index)];
	return votes;
}

NSString *TGPollOptionAddedText(NSDictionary *option, int64_t myId, NSString *(^nameOf)(NSDictionary *sender)) {
	NSDictionary *author = [option[@"author"] isKindOfClass:NSDictionary.class] ? option[@"author"] : nil;
	NSTimeInterval date = [option[@"addition_date"] doubleValue];
	if (!author || date <= 0)
		return nil;
	NSDate *when = [NSDate dateWithTimeIntervalSince1970:date];
	NSString *time = TGAppDate(date, NSDateFormatterNoStyle, NSDateFormatterShortStyle) ?: @"";
	NSDateComponents *day = [[NSDateComponents alloc] init];
	day.day = -1;
	NSCalendar *calendar = [NSCalendar currentCalendar];
	BOOL (^sameDay)(NSDate *) = ^BOOL(NSDate *other){
		NSUInteger units = NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit;
		return [[calendar components:units fromDate:when] isEqual:[calendar components:units fromDate:other]];
	};
	NSDate *now = [NSDate date];
	BOOL today = sameDay(now);
	BOOL yesterday = !today && sameDay([calendar dateByAddingComponents:day toDate:now options:0]);
	NSString *full = today || yesterday ? time
			: TGAppDate(date, NSDateFormatterMediumStyle, NSDateFormatterNoStyle) ?: @"";
	if (myId && [author[@"user_id"] longLongValue] == myId)
		return today ? TGLocalizedFormat(@"Added by you today at %1$@", full)
				: yesterday ? TGLocalizedFormat(@"Added by you yesterday at %1$@", full)
				: TGLocalizedFormat(@"Added by you %1$@", full);
	NSString *name = nameOf ? nameOf(author) : nil;
	if (!name.length)
		return nil;
	return today ? TGLocalizedFormat(@"Added by %1$@ today at %2$@", name, full)
			: yesterday ? TGLocalizedFormat(@"Added by %1$@ yesterday at %2$@", name, full)
			: TGLocalizedFormat(@"Added by %1$@ %2$@", name, full);
}
