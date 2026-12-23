#import "TGStatChart.h"
#import "TGLocalization.h"

NSDictionary *TGStatChartParse(NSString *json) {
	if (![json isKindOfClass:NSString.class] || !json.length)
		return nil;
	id root = [NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding]
											  options:0 error:NULL];
	if (![root isKindOfClass:NSDictionary.class])
		return nil;
	NSArray *columns = [root[@"columns"] isKindOfClass:NSArray.class] ? root[@"columns"] : nil;
	NSDictionary *names = [root[@"names"] isKindOfClass:NSDictionary.class] ? root[@"names"] : nil;
	NSDictionary *colours = [root[@"colors"] isKindOfClass:NSDictionary.class] ? root[@"colors"] : nil;
	NSDictionary *types = [root[@"types"] isKindOfClass:NSDictionary.class] ? root[@"types"] : nil;
	NSArray *x = nil;
	NSMutableArray *series = [NSMutableArray array];
	for (NSArray *column in columns){
		if (![column isKindOfClass:NSArray.class] || column.count < 2 ||
			![column[0] isKindOfClass:NSString.class])
			continue;
		NSString *key = column[0];
		NSArray *values = [column subarrayWithRange:NSMakeRange(1, column.count - 1)];
		if ([types[key] isEqual:@"x"] || [key isEqualToString:@"x"]){
			x = values;
			continue;
		}
		[series addObject:@{@"name" : names[key] ?: key,
							@"colour" : colours[key] ?: @"#3497ED",
							@"type" : types[key] ?: @"line",
							@"values" : values}];
	}
	if (!x.count || !series.count)
		return nil;
	return @{@"x" : x, @"series" : series};
}

double TGStatChartMax(NSDictionary *chart) {
	double top = 1;
	for (NSDictionary *s in chart[@"series"])
		for (NSNumber *v in s[@"values"])
			if ([v isKindOfClass:NSNumber.class])
				top = MAX(top, v.doubleValue);
	return top;
}

NSArray *TGBoostOverview(NSDictionary *status, BOOL channel) {
	NSInteger count = [status[@"boostCount"] integerValue], next = [status[@"nextLevelBoostCount"] integerValue];
	NSString *(^number)(NSInteger) = ^NSString *(NSInteger n){ return [NSString stringWithFormat:@"%ld", (long)n]; };
	return @[
		@[@"Level", number([status[@"level"] integerValue])],
		@[channel ? @"Premium Subscribers" : @"Premium Members", [NSString stringWithFormat:@"~%@ (%.2f%%)",
				number([status[@"premiumMemberCount"] integerValue]), [status[@"premiumMemberPercentage"] doubleValue]]],
		@[@"Existing Boosts", number(count)],
		@[@"Boosts to Level Up", number(MAX(0, next - count))],
	];
}

NSDictionary *TGBoostRow(NSDictionary *boost, NSString *name, NSString *until) {
	NSString *source = boost[@"source"];
	BOOL giveaway = [source isEqualToString:@"giveaway"], gift = [source isEqualToString:@"giftCode"];
	NSInteger stars = [boost[@"starCount"] integerValue];
	NSString *title = [boost[@"unclaimed"] boolValue] ? TGLocalized(@"Unclaimed")
			: name.length ? name
			: giveaway && stars > 0 ? TGLocalizedPluralValue(@"%@ Star", @"%@ Stars", [NSString stringWithFormat:@"%ld", (long)stars], stars)
			: giveaway ? TGLocalized(@"To Be Distributed") : nil;
	if (!title)
		return nil;
	if ([boost[@"count"] integerValue] > 1)
		title = [title stringByAppendingFormat:@" ×%@", boost[@"count"]];
	if (!until.length)
		return @{@"title" : title, @"detail" : @""};
	if (!giveaway && !gift)
		return @{@"title" : title, @"detail" : TGLocalizedFormat(@"Boost expires on %@", until)};
	NSString *what = TGLocalized(giveaway ? @"Giveaway" : @"Gift");
	if (stars > 0)
		return @{@"title" : title, @"detail" : [NSString stringWithFormat:@"%@ • %@", what, until]};
	NSInteger months = (NSInteger)lround(([boost[@"expirationDate"] doubleValue] - [boost[@"startDate"] doubleValue]) / (86400.0 * 30.0));
	return @{@"title" : title, @"detail" : [NSString stringWithFormat:@"%@ • %@ • %@", what,
			TGLocalizedFormat(@"%@m", @(months)), until]};
}

NSDictionary *TGPrepaidGiveawayRow(NSDictionary *giveaway) {
	NSDictionary *prize = [giveaway[@"prize"] isKindOfClass:NSDictionary.class] ? giveaway[@"prize"] : nil;
	NSInteger winners = [giveaway[@"winner_count"] integerValue];
	NSInteger stars = [prize[@"star_count"] integerValue];
	NSString *many = [NSString stringWithFormat:@"%ld", (long)winners];
	if (stars > 0)
		return @{@"title" : TGLocalizedPluralValue(@"%@ Star", @"%@ Stars",
						[NSString stringWithFormat:@"%ld", (long)stars], stars),
				 @"detail" : TGLocalizedPluralValue(@"for %@ winner", @"among %@ winners", many, winners)};
	return @{@"title" : TGLocalizedPluralValue(@"%@ Telegram Premium", @"%@ Telegram Premiums", many, winners),
			 @"detail" : TGLocalizedFormat(@"%@-month subscriptions",
					[NSString stringWithFormat:@"%ld", (long)[prize[@"month_count"] integerValue]])};
}
