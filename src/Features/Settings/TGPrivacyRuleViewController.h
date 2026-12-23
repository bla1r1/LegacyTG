//
// TGPrivacyRuleViewController.h - detail screen for a privacy rule with exception lists.
//
#ifndef TGPRIVACYRULEVIEWCONTROLLER_H
#define TGPRIVACYRULEVIEWCONTROLLER_H

#import <Foundation/Foundation.h>
#import "TGLocalization.h"

static inline NSArray *TGPrivacyRuleOptionKeys(void) {
	return @[@"everybody", @"contacts", @"nobody"];
}

static inline NSArray *TGPrivacyRuleOptionTitles(void) {
	return @[TGLocalized(@"Everybody"), TGLocalized(@"My Contacts"),
			TGLocalized(@"Nobody")];
}

/// The user type official offers in this rule's Always Allow, as the TDLib
/// rule for it, or nil: Premium users may invite, Mini Apps may send gifts.
static inline NSString *TGPrivacyExceptionCategory(NSString *setting) {
	if ([setting isEqualToString:@"AllowChatInvites"])
		return @"userPrivacySettingRuleAllowPremiumUsers";
	return [setting isEqualToString:@"AutosaveGifts"] ? @"userPrivacySettingRuleAllowBots" : nil;
}

static inline NSString *TGPrivacyExceptionCategoryTitle(NSString *setting) {
	return [setting isEqualToString:@"AutosaveGifts"] ? TGLocalized(@"Mini Apps") : TGLocalized(@"Premium Users");
}

/// The count on Always Allow / Never Allow. "Never" is the official word for
/// an empty exception list, not a zero.
/// `category` is the user type ticked with them, or nil.
static inline NSString *TGPrivacyExceptionDetail(NSUInteger count, NSString *category) {
	if (category)
		return count ? [NSString stringWithFormat:@"%@ +%lu", category, (unsigned long)count] : category;
	if (!count)
		return TGLocalized(@"Never");
	return TGLocalizedPlural(@"%d user", @"%d users", (NSInteger)count);
}

/// Every row title on the page: the three rule choices, then the two lists.
static inline NSArray *TGPrivacyRuleRowTitles(NSString *ruleType,
		NSUInteger allowCount, NSUInteger restrictCount) {
	(void)ruleType;
	(void)allowCount;
	(void)restrictCount;
	NSMutableArray *titles = [NSMutableArray array];
	[titles addObjectsFromArray:TGPrivacyRuleOptionTitles()];
	[titles addObject:TGLocalized(@"Always Allow")];
	[titles addObject:TGLocalized(@"Never Allow")];
	return titles;
}

#ifndef TGROW_MODELS_ONLY
#import <UIKit/UIKit.h>
#import "TGRowsViewController.h"

@interface TGPrivacyRuleViewController : TGRowsViewController

- (instancetype)initWithSetting:(NSString *)setting title:(NSString *)title;

@property (nonatomic, copy) void (^onChanged)(NSString *setting, NSString *ruleType);

@end
#endif

#endif // TGPRIVACYRULEVIEWCONTROLLER_H
