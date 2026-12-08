//
// TGBackgroundsViewController.h - Settings > Appearance > Telegram Backgrounds.
//
#import <UIKit/UIKit.h>
#import "TGRowsViewController.h"

/// Chat Wallpapers: Set a Color, Choose from Photos, then the account's
/// installed backgrounds in the shared square-tile grid.
@interface TGBackgroundsViewController : TGGridRowsViewController

/// Set: official's Choose Wallpaper for one private chat (profile More >
/// Change Wallpaper). The preview then offers Apply for Me and Apply for Me
/// and `peerName`.
@property (nonatomic, assign) int64_t chatId;
@property (nonatomic, copy) NSString *peerName;
/// A group or channel: one Apply Wallpaper, for every member.
@property (nonatomic, assign) BOOL forEveryone;
/// The chat has its own wallpaper, so Remove Wallpaper is offered.
@property (nonatomic, assign) BOOL chatHasWallpaper;

@end
