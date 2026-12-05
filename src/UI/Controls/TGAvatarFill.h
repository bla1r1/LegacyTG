//
// TGAvatarFill.h - the coloured discs: the ground under an emoji or sticker
// avatar, and the swatches beside "Your Color".
//
#import <UIKit/UIKit.h>

/// The fill in a circle on a clear square: one colour, or the colours top to
/// bottom. `colours` are 0xRRGGBB numbers.
UIImage *TGAvatarFillImage(CGFloat side, NSArray *colours);

/// One disc a UIColor, each lapping over the one before it; nil for none.
UIImage *TGColourDiscsImage(NSArray *colours);

/// The grounds official's avatar editor offers, four 0xRRGGBB colours each.
NSArray *TGAvatarBackgrounds(void);
