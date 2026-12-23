#import "TGSuggestedOffer.h"
#import "TGLocalization.h"
#import "TGUIFormat.h"

NSDictionary *TGSuggestedOffer(int64_t stars, int64_t date) {
	return @{
		@"@type"     : @"inputSuggestedPostInfo",
		@"price"     : stars > 0 ? (id)@{@"@type" : @"suggestedPostPriceStar", @"star_count" : @(stars)} : [NSNull null],
		@"send_date" : @(MAX((int64_t)0, date)),
	};
}

static NSDictionary *TGOfferPrice(NSDictionary *offer) {
	return [offer[@"price"] isKindOfClass:NSDictionary.class] ? offer[@"price"] : nil;
}

int64_t TGSuggestedOfferStars(NSDictionary *offer) {
	return [TGOfferPrice(offer)[@"star_count"] longLongValue];
}

NSString *TGSuggestedOfferTime(NSDictionary *offer) {
	NSTimeInterval date = [offer[@"send_date"] doubleValue];
	return date > 0 ? TGAppDate(date, NSDateFormatterMediumStyle, NSDateFormatterShortStyle) : TGLocalized(@"Anytime");
}

NSString *TGSuggestedOfferLine(NSDictionary *offer) {
	int64_t stars = TGSuggestedOfferStars(offer), cents = [TGOfferPrice(offer)[@"gram_cent_count"] longLongValue];
	if (stars <= 0 && cents <= 0)
		return TGLocalized(@"Tap to offer a price for publishing");
	// An offer in GRAM is made on another device and kept as it came.
	NSString *price = stars > 0 ? TGLocalizedPlural(@"%d Star", @"%d Stars", (NSInteger)stars)
			: [NSString stringWithFormat:@"%g GRAM", cents / 100.0];
	if ([offer[@"send_date"] longLongValue] <= 0)
		return TGLocalizedFormat(@"%@ for publishing anytime", price);
	return [NSString stringWithFormat:@"%@, %@", price, TGSuggestedOfferTime(offer)];
}
