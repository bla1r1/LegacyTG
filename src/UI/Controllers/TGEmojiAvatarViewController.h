//
// TGEmojiAvatarViewController.h - an avatar made of an emoji or a sticker on a
// coloured ground.
//
#import <UIKit/UIKit.h>
#import "TGRowsViewController.h"

@interface TGEmojiAvatarViewController : TGGridRowsViewController

/// A TGStickerPhoto string, which the photo setters take as a path, and the
/// picture drawn here to show while it is sent.
@property (nonatomic, copy) void (^onDone)(NSString *photo, UIImage *still);

@end
