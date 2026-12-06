//
// TGAccountsViewController - the accounts on this phone: avatar, name,
// unread badge, the active one ticked; a tap switches, a swipe logs out,
// Add Account while the list is under its limit.
//
#ifndef TGACCOUNTSVIEWCONTROLLER_H
#define TGACCOUNTSVIEWCONTROLLER_H

#import <Foundation/Foundation.h>

/// The name a slot is listed under: its title, its phone while getMe has not
/// named it, "Account" for a slot that never signed in.
static inline NSString *TGAccountSlotTitle(NSDictionary *slot) {
	if ([slot[@"title"] length])
		return slot[@"title"];
	return [slot[@"phone"] length] ? slot[@"phone"] : @"Account";
}

/// Every row title in list order, Add Account last while `limit` allows one
/// more (four accounts).
static inline NSArray *TGAccountRowTitles(NSArray *slots, NSInteger limit) {
	NSMutableArray *titles = [NSMutableArray array];
	for (NSDictionary *slot in slots)
		[titles addObject:TGAccountSlotTitle(slot)];
	if ((NSInteger)slots.count < limit)
		[titles addObject:@"Add Account"];
	return titles;
}

#ifndef TGROW_MODELS_ONLY
#import "TGRowsViewController.h"

@interface TGAccountsViewController : TGRowsViewController

/// The account rows as official's Settings lists them (PeerInfoSettingsItems):
/// avatar, name, Premium star, unread badge; a tap switches, a swipe logs out
/// after the Log out? question asked in `host`, Add Account last while there
/// is room. `withActive` adds the running account, ticked. `done` runs after
/// a switch, an added slot or a log out.
+ (NSArray *)accountRowsWithActive:(BOOL)withActive host:(UIViewController *)host
							  done:(void (^)(void))done;

@end
#endif

#endif // TGACCOUNTSVIEWCONTROLLER_H
