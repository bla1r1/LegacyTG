//
// TGProfileTabs.h - which tabs a profile shows, in the official client's order.
//
#import <Foundation/Foundation.h>

/// The tab kinds, first to last. `ownPublicProfile` is My Profile: what you publish
/// and your archive, without the Saved Messages chat that shares your user id.
/// `mainKind` is the name from main_profile_tab, which moves its tab to the front.
/// `extra` names the tabs only some peers have: "members" of a big group and
/// "previews" of a bot stand before everything, "polls" after the media.
FOUNDATION_EXPORT NSArray *TGProfileTabKinds(BOOL hasStories, BOOL hasGifts, BOOL hasCommonGroups,
		BOOL hasGifs, BOOL ownPublicProfile, NSString *mainKind, NSSet *extra);

/// The kinds without the tabs of shared messages that are known to be empty:
/// `counts` has an answered kind's number, and a kind without one stays.
FOUNDATION_EXPORT NSArray *TGProfileTabsWithContent(NSArray *kinds, NSDictionary *counts);

/// The searchMessagesFilter a tab of shared messages is read with; nil for the
/// tabs that come from somewhere else.
FOUNDATION_EXPORT NSString *TGProfileTabFilter(NSString *kind);

/// The kinds TGProfileTabFilter knows.
FOUNDATION_EXPORT NSArray *TGProfileFilteredTabKinds(void);

/// The tab strip's entries, @{title, kind}, for those kinds; a channel or bot
/// with similar ones gets that tab last, under `similarTitle`.
FOUNDATION_EXPORT NSArray *TGProfileMediaTabs(NSArray *kinds, NSString *similarTitle);

/// The tab to show: the stored one under its current name (td_api's posts are
/// stories, gifs are media until they have a tab), or the first tab once the stored one is gone.
FOUNDATION_EXPORT NSString *TGProfileSelectedTabKind(NSString *stored, NSArray *tabs);

/// Stories and the archive are story tiles.
FOUNDATION_EXPORT BOOL TGProfileTabIsStories(NSString *kind);

/// Media, stories, bot previews, the archive and gifts draw as a grid, the rest as a list.
FOUNDATION_EXPORT BOOL TGProfileTabIsGrid(NSString *kind);

/// Filter media grid items: 0 = All, 1 = Photos only, 2 = Videos only.
FOUNDATION_EXPORT NSArray *TGProfileMediaSplitFilter(NSArray *items, NSInteger filterIndex);

/// Group dated items into @{@"title" : @"December 2026", @"items" : @[...]} sections.
FOUNDATION_EXPORT NSArray *TGProfileGroupItemsByMonth(NSArray *items);

/// getChatMessageCalendar's answer as days, newest first: @{@"date",
/// @"count", @"messageId"} (the day's message the grid jumps to). Empty for
/// anything but a messageCalendar.
FOUNDATION_EXPORT NSArray *TGProfileCalendarDays(NSDictionary *calendar);
