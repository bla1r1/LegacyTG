//
// TGPremiumOptions.m
//
#import "TGPremiumOptions.h"
#import "TGLocalization.h"

NSString *TGPremiumPrice(NSString *currency, long long amount) {
	return [NSString stringWithFormat:@"%@ %.2f", currency.length ? currency : @"", amount / 100.0];
}

static NSString *TGPremiumPlanTitle(NSInteger months) {
	switch (months){
		case 1:  return TGLocalized(@"Monthly");
		case 6:  return TGLocalized(@"Semiannual");
		case 12: return TGLocalized(@"Annual");
		case 24: return TGLocalized(@"2 Years");
		default: return TGLocalizedPlural(@"%d month", @"%d months", months);
	}
}

NSArray *TGPremiumPlans(NSDictionary *premiumState) {
	NSArray *options = [premiumState isKindOfClass:NSDictionary.class]
			? premiumState[@"payment_options"] : nil;
	if (![options isKindOfClass:NSArray.class])
		return @[];
	NSMutableArray *plans = [NSMutableArray array];
	for (NSDictionary *entry in options){
		NSDictionary *option = [entry isKindOfClass:NSDictionary.class] ? entry[@"payment_option"] : nil;
		if (![option isKindOfClass:NSDictionary.class])
			continue;
		NSInteger months = [option[@"month_count"] integerValue];
		long long amount = [option[@"amount"] longLongValue];
		if (months <= 0 || amount <= 0)
			continue;
		NSString *currency = option[@"currency"];
		NSMutableDictionary *plan = [@{
			@"months" : @(months),
			@"title" : TGPremiumPlanTitle(months),
			@"price" : TGPremiumPrice(currency, amount),
			@"perMonth" : TGLocalizedFormat(@"%@/month", TGPremiumPrice(currency, amount / months)),
			@"discount" : @([option[@"discount_percentage"] integerValue]),
			@"current" : @([entry[@"is_current"] boolValue]),
			@"isUpgrade" : @([entry[@"is_upgrade"] boolValue]),
		} mutableCopy];
		NSDictionary *link = [option[@"payment_link"] isKindOfClass:NSDictionary.class]
				? option[@"payment_link"] : nil;
		if ([link[@"@type"] isEqualToString:@"internalLinkTypeBotStart"] &&
				[link[@"bot_username"] length]){
			plan[@"botUsername"] = link[@"bot_username"];
			plan[@"startParameter"] = [link[@"start_parameter"] isKindOfClass:NSString.class]
					? link[@"start_parameter"] : @"";
		}
		[plans addObject:plan];
	}
	return plans;
}

NSString *TGPremiumFeatureTitle(NSString *shortName) {
	static NSDictionary *titles;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		titles = @{
			@"increasedLimits" : @"Doubled Limits",
			@"increasedUploadFileSize" : @"4 GB Upload Size",
			@"improvedDownloadSpeed" : @"Faster Download Speed",
			@"voiceRecognition" : @"Voice-to-Text Conversion",
			@"disabledAds" : @"No Ads",
			@"uniqueReactions" : @"Infinite Reactions",
			@"uniqueStickers" : @"Premium Stickers",
			@"customEmoji" : @"Animated Emoji",
			@"advancedChatManagement" : @"Advanced Chat Management",
			@"profileBadge" : @"Profile Badge",
			@"emojiStatus" : @"Emoji Status",
			@"animatedProfilePhoto" : @"Animated Profile Pictures",
			@"appIcons" : @"Telegram App Icon",
			@"realTimeChatTranslation" : @"Real-Time Translation",
			@"upgradedStories" : @"Upgraded Stories",
			@"accentColor" : @"Name and Profile Colors",
			@"backgroundForBoth" : @"Wallpapers for Both Sides",
			@"savedMessagesTags" : @"Tags for Messages",
			@"messagePrivacy" : @"Message Privacy",
			@"lastSeenTimes" : @"Last Seen Times",
			@"business" : @"Telegram Business",
			@"messageEffects" : @"Message Effects",
			@"checklists" : @"Checklists",
			@"paidMessages" : @"Paid Messages",
			@"protectPrivateChatContent" : @"Disable Sharing",
		};
	});
	NSString *title = shortName ? titles[shortName] : nil;
	return title ? TGLocalized(title) : nil;
}
