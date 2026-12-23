//
// TGGiftViewController+Actions.h - what the gift page can do with its gift:
// the ⋯ menu and the buttons under the table (official GiftViewScreen).
//
#import "TGGiftViewController.h"

/// A gift was given away, upgraded, burnt or hidden: profiles read theirs again.
FOUNDATION_EXPORT NSString *const TGGiftsChangedNotification;
FOUNDATION_EXPORT void TGGiftsChanged(void);

/// Official copy with a day in place of its "%@", bold marks dropped.
FOUNDATION_EXPORT NSString *TGGiftDayText(NSString *text, NSTimeInterval date);
/// YES when the gift cannot be crafted yet, after saying from which day.
FOUNDATION_EXPORT BOOL TGGiftCraftWaits(NSDictionary *gift, UIViewController *page);

@interface TGGiftViewController (Actions)
/// The footer of the table: shown on the profile or not, with the link that
/// changes it. Nil for a gift that is not the reader's.
- (NSString *)visibilityText;
- (void)toggleVisibility;
/// The buttons under the table.
- (NSArray *)ownerRows;
/// Puts the ⋯ button up when the gift has a menu.
- (void)updateMoreButton;
@end
