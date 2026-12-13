//
// TGProfileViewController - user/chat profile, media overview, and actions.
//
#import <UIKit/UIKit.h>
#import "TGRowsViewController.h"

@interface TGProfileViewController : TGGridRowsViewController

/// Search lives here rather than in the navigation bar, where the avatar is -
/// the same place Telegram keeps it.
@property (nonatomic, copy) void (^onSearchTapped)(void);
/// The tab to open on, or nil for the first one.
@property (nonatomic, copy) NSString *storedMediaKind;
/// "Jump to Date" in the More menu; the chat behind opens its date picker.
@property (nonatomic, copy) void (^onJumpToDateTapped)(void);
/// Opened from the Calls list: that person's calls, as the list holds them,
/// shown over the card.
@property (nonatomic, copy) NSArray *callMessages;
/// Opened from a message's reactions: @{chatId, messageId, canDelete}. The card
/// then offers to delete or report the reaction instead of blocking.
@property (nonatomic, copy) NSDictionary *sourceReaction;

/// Topic Info (official PeerInfoScreen for a forum thread): the topic's icon
/// and name over "in <group>", Mute/Search/More, its link and the media
/// shared in that topic only. Zero is the whole chat.
@property (nonatomic, assign) int64_t topicId;

- (instancetype)initWithChatId:(int64_t)chatId
                      userId:(int64_t)userId
                       title:(NSString *)title;

@end
