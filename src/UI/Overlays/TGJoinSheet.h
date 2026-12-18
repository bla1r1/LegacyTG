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

/// The card itself, from what TGGroupStore -checkInviteLink: answered.
+ (void)showCard:(NSDictionary *)card
			link:(NSString *)link
		  inView:(UIView *)host
		  opened:(void (^)(int64_t chatId, NSString *title))opened;

@end
