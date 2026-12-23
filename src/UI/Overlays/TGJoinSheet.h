//
// TGJoinSheet.h - what is behind an invite link, shown before joining it
// (official JoinLinkPreviewController).
//
#import <UIKit/UIKit.h>
#import "TGSheet.h"

@interface TGJoinSheet : TGSheet

/// Asks Telegram about `link` and shows the card over `host`. `opened` runs
/// with the chat to open: at once when this account is already in it, after
/// the button otherwise. A join request and a dead link only say so.
+ (void)openLink:(NSString *)link
		  inView:(UIView *)host
		  opened:(void (^)(int64_t chatId, NSString *title))opened;
/// The same; a chat whose guard bot must approve the join hands `guarded`
/// the bot's Mini App to open, and a link that costs Stars every month hands
/// `paid` its card instead of showing it (official opens the Stars form).
+ (void)openLink:(NSString *)link
		  inView:(UIView *)host
		  opened:(void (^)(int64_t chatId, NSString *title))opened
		 guarded:(void (^)(int64_t botId, NSString *url))guarded
			paid:(void (^)(NSDictionary *card))paid;

/// The card itself, from what TGGroupStore -checkInviteLink: answered.
+ (void)showCard:(NSDictionary *)card
			link:(NSString *)link
		  inView:(UIView *)host
		  opened:(void (^)(int64_t chatId, NSString *title))opened;

@end
