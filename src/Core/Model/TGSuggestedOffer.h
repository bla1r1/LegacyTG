//
// TGSuggestedOffer.h - what a person offers a channel for publishing their
// post: a price and a moment. It travels as TDLib's inputSuggestedPostInfo,
// in the draft and in the send options alike.
//
#import <Foundation/Foundation.h>

/// `stars` 0 offers the post for free; `date` 0 leaves the moment to the channel.
FOUNDATION_EXPORT NSDictionary *TGSuggestedOffer(int64_t stars, int64_t date);
FOUNDATION_EXPORT int64_t TGSuggestedOfferStars(NSDictionary *offer);
/// The second line of the strip over the composer (official
/// ChatInputMessageAccessoryPanel, .suggestPost).
FOUNDATION_EXPORT NSString *TGSuggestedOfferLine(NSDictionary *offer);
/// "Anytime", or the day and the hour.
FOUNDATION_EXPORT NSString *TGSuggestedOfferTime(NSDictionary *offer);
