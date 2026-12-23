//
// TGMessageCard - what a card bubble shows, built from a flattened message
// row. One card draws invoices, gifts, giveaways and their winners, games,
// shared chats and users, group calls and stories, so they look alike and
// cost one view in the chat cell.
//
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

typedef NS_ENUM(NSInteger, TGMessageCardAction) {
	TGMessageCardActionNone = 0,
	TGMessageCardActionPay,          ///< open the invoice
	TGMessageCardActionOpenChat,     ///< actionTargetId is a chat id
	TGMessageCardActionOpenUser,     ///< actionTargetId is a user id
	TGMessageCardActionJoinCall,     ///< actionTargetId is a group call id
	TGMessageCardActionPlayGame,
	TGMessageCardActionOpenStory,    ///< actionTargetId is the story id, actionChatId the poster
	TGMessageCardActionOpenGiveaway, ///< actionTargetId is the giveaway message id
	TGMessageCardActionViewGift,
	TGMessageCardActionOpenCommunity,
	TGMessageCardActionOpenWidget,   ///< the message's HTML widget
	TGMessageCardActionAcceptSuggestion, ///< set the suggested photo or birthday on your profile
	TGMessageCardActionViewWallpaper, ///< actionTargetId is the message that set it
};

@interface TGMessageCard : NSObject
/// The small accent line on top: "Giveaway", "Gift", "Invoice", "Video chat".
@property (nonatomic, copy) NSString *kicker;
/// The bold line. Never empty for a card that exists.
@property (nonatomic, copy) NSString *title;
/// Up to four detail lines in reading order, six on a centred card; empty
/// array for none.
@property (nonatomic, copy) NSArray *lines;
/// Chats or people named by a small button each, two in a row: a giveaway's
/// channels, its winners. They stand under the first `chipsAfterLine` lines.
@property (nonatomic, copy) NSArray *chipIds;
@property (nonatomic, assign) NSUInteger chipsAfterLine;
/// A TDLib file id to show as the card's picture, or 0 for none.
@property (nonatomic, assign) int64_t imageFileId;
/// Optional animated sticker file id (e.g. gift / upgradedGift artwork).
@property (nonatomic, assign) int64_t stickerFileId;
/// Width over height of that picture; 1 for stickers and avatars.
@property (nonatomic, assign) CGFloat imageAspect;
/// Draw the picture as a circle (people, chats).
@property (nonatomic, assign) BOOL imageIsRound;
/// 0xRRGGBB filling the picture's place when there is no file (a
/// colour wallpaper), or -1.
@property (nonatomic, assign) int64_t imageColour;
/// The button under the lines, or nil for none ("Pay $4.99", "Join", "Play").
@property (nonatomic, copy) NSString *buttonTitle;
@property (nonatomic, assign) TGMessageCardAction action;
@property (nonatomic, assign) int64_t actionTargetId;
@property (nonatomic, assign) int64_t actionChatId;
/// Emoji status ID next to the title (e.g. for shared user cards).
@property (nonatomic, assign) int64_t titleStatusEmojiId;
/// Official draws it as a service message, centred on the service plate:
/// the round picture on top, the text centred, a pill button (gifts, a
/// suggested photo or birthday, a new wallpaper). No kicker.
@property (nonatomic, assign) BOOL plate;
/// Laid out as the plate, but inside an ordinary bubble with its
/// full-width button (official's giveaway).
@property (nonatomic, assign) BOOL centred;
/// The picture spans the card at its own aspect, tall or wide (a story).
@property (nonatomic, assign) BOOL imageWide;
@end

/// The card for a flattened message row (TGFlattenMessage output, with the
/// "invoice", "gift", "upgradedGift", "giveaway", "giveawayWinners",
/// "game", "sharedUsers", "sharedChat", "groupCall", "story" keys, and
/// "peerName", the other person a gift or suggestion names), or nil when
/// the row is no card. Foundation only: safe off the main thread.
FOUNDATION_EXPORT TGMessageCard *TGMessageCardForRow(NSDictionary *row);
