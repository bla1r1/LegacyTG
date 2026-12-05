//
// TGEmojiStatusViewController - Telegram's emoji status grid.
//
// The same picker serves three targets: the signed-in account, another user
// (a bot-side call this app still offers and lets Telegram refuse), and a
// chat. The chat lists are narrower, so the screen asks for the chat ones
// when a chat is the target.
//
#import <UIKit/UIKit.h>
#import "TGRowsViewController.h"

typedef NS_ENUM(NSInteger, TGEmojiStatusTarget) {
	TGEmojiStatusTargetSelf = 0,
	TGEmojiStatusTargetUser,
	TGEmojiStatusTargetChat,
};

@interface TGEmojiStatusViewController : TGGridRowsViewController

@property (nonatomic, assign) TGEmojiStatusTarget target;
@property (nonatomic, assign) int64_t userId;
@property (nonatomic, assign) int64_t chatId;
@property (nonatomic, copy)   NSString *subjectTitle;
/// Set, the grid is official's icon picker for the profile cover or for
/// replies (getDefaultBackgroundCustomEmojiStickers): a tap hands the id back,
/// Clear hands back 0, and nothing is written here.
@property (nonatomic, copy)   void (^onPickBackground)(int64_t emojiId);

@end
