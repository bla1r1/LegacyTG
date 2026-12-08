//
// TGCommunitiesViewController.h - official CommunitiesScreen: Create
// Community, then the communities this account runs, to add a chat to.
// Telegram has no list request beyond the ids, so the rows come from
// updateCommunity.
//
#import "TGRowsViewController.h"

@interface TGCommunitiesViewController : TGRowsViewController

/// The group, channel or bot to add; 0 lists every community (dev hub).
@property (nonatomic, assign) int64_t chatId;
/// "group", "channel" or "bot": the intro sentence official shows.
@property (nonatomic, copy) NSString *chatKind;
/// Runs once the chat joined a community, with its id.
@property (nonatomic, copy) void (^onAdded)(int64_t communityId);

@end
