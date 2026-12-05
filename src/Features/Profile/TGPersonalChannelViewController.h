//
// TGPersonalChannelViewController.h - Channel: which of the account's channels
// its profile shows.
//
#import <UIKit/UIKit.h>
#import "TGRowsViewController.h"

@interface TGPersonalChannelViewController : TGRowsViewController

/// `chats` as suitablePersonalChatsWithCompletion: answers; 0 for none shown.
- (instancetype)initWithChats:(NSArray *)chats current:(int64_t)current;

/// Set on Telegram; the page has closed.
@property (nonatomic, copy) void (^onChanged)(int64_t chatId);

@end
