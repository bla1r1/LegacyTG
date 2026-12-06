//
// TGPremiumOptions.h - what the Telegram Premium page lists, read from
// getPremiumState and getPremiumFeatures.
//
// This build cannot buy through the App Store, so a plan is bought the way
// official builds outside it do: its payment_link, which for Premium is a
// /start link to Telegram's Premium bot.
//
#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/// One dictionary a plan, in Telegram's order: "months", "title" (Monthly,
/// Annual, ...), "price" (the whole plan), "perMonth", "discount" (0 for none),
/// "current", and "botUsername" / "startParameter" when the plan's link is a
/// bot start. Takes the premiumState answer as TDLib sends it.
NSArray *TGPremiumPlans(NSDictionary *premiumState);

/// "USD 39.99": amount is in the currency's smallest unit.
NSString *TGPremiumPrice(NSString *currency, long long amount);

/// Official's title for a premiumFeature (the short name TGStarsStore gives:
/// "increasedLimits", "voiceRecognition"); nil for one it has no row for.
NSString *TGPremiumFeatureTitle(NSString *shortName);

#ifdef __cplusplus
}
#endif
