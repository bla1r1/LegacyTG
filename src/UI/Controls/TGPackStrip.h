//
// TGPackStrip.h - the row of pack icons over an emoji grid: one per pack,
// the current one lit, a tap jumps to it. Official's background icon picker
// has it over one long feed, as the emoji and sticker panels do.
//
#import <UIKit/UIKit.h>

@interface TGPackStrip : UIView

/// One custom emoji id (NSNumber) per pack: its picture is the pack's icon.
@property (nonatomic, copy) NSArray *emojiIds;
/// Template emoji come black; they are drawn in this colour when set.
@property (nonatomic, strong) UIColor *tint;
@property (nonatomic, assign) NSInteger selectedIndex;
@property (nonatomic, copy) void (^onPick)(NSInteger index);

@end
