#import "TGClientInternal.h"
#import "TGStyle.h"

@implementation TGClient (Profile)

#pragma mark - the private note

#pragma mark - close friends

#pragma mark - read-date privacy

#pragma mark - suggestions

#pragma mark - the main profile tab

#pragma mark - birthdays and support

#pragma mark - accent colours

#pragma mark - the sharing theme

- (UIColor *)nameColourForUser:(int64_t)userId {
	NSDictionary *raw = self.rawUsersById[@(userId)];
	NSDictionary *gift = [raw[@"upgraded_gift_colors"] isKindOfClass:NSDictionary.class]
			? raw[@"upgraded_gift_colors"] : nil;
	if (gift) {
		NSNumber *rgb = gift[@"light_theme_accent_color"] ?: gift[@"dark_theme_accent_color"];
		if ([rgb isKindOfClass:NSNumber.class])
			return TGColourFromRGB([rgb unsignedIntValue]);
	}
	NSNumber *accent = raw[@"accent_color_id"];
	UIColor *chosen = [accent isKindOfClass:NSNumber.class]
			? TGColourAccentName(accent.integerValue, self.accentColors, NO) : nil;
	return chosen ?: TGColourPeerName(userId, NO);
}

@end
