//
// TGProfileHeaderView.h - the profile page header: picture, name, status and
// the row of action tiles, with the saved-music strip underneath.
//
// A profile screen hands it a model and three blocks; it never builds a label
// or a tile itself. The same header is what My Profile and a peer's profile
// show, so the two cannot drift.
//
#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

extern NSString *const TGProfileHeaderName;
extern NSString *const TGProfileHeaderAvatar;      // UIImage
extern NSString *const TGProfileHeaderInitials;    // NSString fallback picture
extern NSString *const TGProfileHeaderColourId;    // NSNumber avatar colour id
extern NSString *const TGProfileHeaderEmojiStatusId; // NSNumber
extern NSString *const TGProfileHeaderEmojiStatusImage; // UIImage, rendered beside the name on iOS 6
extern NSString *const TGProfileHeaderVerified;    // NSNumber BOOL
extern NSString *const TGProfileHeaderPremium;     // NSNumber BOOL
extern NSString *const TGProfileHeaderTag;         // NSString, the red "Scam" or "Fake" plate after the name
extern NSString *const TGProfileHeaderBotVerification; // UIImage, a verifier bot's mark before the name
extern NSString *const TGProfileHeaderCoverTopColour;    // UIColor, the cover gradient's top
/// A symbol's shape in one colour. Symbols arrive white or black depending on
/// the pack, so only their alpha is kept.
extern UIImage *TGSolidTintImage(UIImage *image, UIColor *tint);

extern NSString *const TGProfileHeaderCoverBottomColour; // UIColor, its bottom; both or neither
extern NSString *const TGProfileHeaderCoverSymbolColour; // UIColor pattern tint, absent = darkens the cover
extern NSString *const TGProfileHeaderCoverEmoji;  // UIImage pattern on the profile cover
extern NSString *const TGProfileHeaderGifts;       // NSArray<UIImage *> pinned gifts around avatar
extern NSString *const TGProfileHeaderStoryRing;   // NSArray of NSNumber BOOL, one arc a story, YES = unseen; absent without stories
extern NSString *const TGProfileHeaderForum;       // NSNumber BOOL, a forum's picture is a rounded square
extern NSString *const TGProfileHeaderStatus;      // NSString
extern NSString *const TGProfileHeaderStatusColour; // UIColor
extern NSString *const TGProfileHeaderActions;     // NSArray of tile dicts
extern NSString *const TGProfileHeaderActionTitle; // NSString
extern NSString *const TGProfileHeaderActionGlyph; // NSString menu glyph
extern NSString *const TGProfileHeaderActionKey;   // NSString routing key
extern NSString *const TGProfileHeaderMusic;       // NSDictionary or nil
extern NSString *const TGProfileHeaderMusicTitle;
extern NSString *const TGProfileHeaderMusicPerformer;
extern NSString *const TGProfileHeaderLevel;       // NSNumber star rating level, or absent
extern NSString *const TGProfileHeaderPhotoPager;  // TGProfilePhotoPager while the picture is opened, or absent

#ifdef __cplusplus
}
#endif

@interface TGProfileHeaderView : UIView

@property (nonatomic, copy) void (^avatarTap)(void);
/// A hold on the picture, for what the tap gives up to live stories.
@property (nonatomic, copy) void (^avatarHold)(void);
/// Set before configureWithModel: when the mark after the name leads somewhere.
@property (nonatomic, copy) void (^emojiStatusTap)(void);
@property (nonatomic, copy) void (^actionTap)(NSString *key);
/// The tile the last actionTap came from, for a menu to hang from it.
@property (nonatomic, weak, readonly) UIView *lastTappedTile;
@property (nonatomic, copy) void (^musicTap)(void);
/// The star rating's level badge after the status line.
@property (nonatomic, copy) void (^levelTap)(void);
/// A pinned gift beside the picture, by its place in TGProfileHeaderGifts.
@property (nonatomic, copy) void (^giftTap)(NSInteger index);
/// The "when?" plate after the status; it stands there while this is set.
@property (nonatomic, copy) void (^hiddenStatusTap)(void);
/// Where the name ends, for the bar to take the name over once it scrolls off.
@property (nonatomic, readonly) CGFloat nameBottom;

/// The status line is updated in place on presence changes, without a rebuild.
@property (nonatomic, copy) NSString *statusText;
@property (nonatomic, strong) UIColor *statusColour;
@property (nonatomic, strong) UIImage *avatarImage;

/// The corner of a picture `side` points wide: half of it, or a quarter for a
/// forum (PeerInfoHeaderNode avatarCornerRadius).
+ (CGFloat)avatarRadiusForSide:(CGFloat)side forum:(BOOL)forum;

/// The header height for a width and model. Pure, so a screen can size the
/// table header before the view exists.
+ (CGFloat)heightForWidth:(CGFloat)width model:(NSDictionary *)model;

- (void)configureWithModel:(NSDictionary *)model;

/// Plays a profile picture's clip over the still, silent and looped, from
/// `seconds` (the frame the picture rests on).
- (void)playAvatarVideoAtPath:(NSString *)path from:(double)seconds;

/// Plays a sticker photo: its fill's colours (0xRRGGBB, top to bottom) in the
/// circle, the sticker looping at two thirds of the picture over it.
- (void)playAvatarSticker:(NSString *)path colours:(NSArray *)colours;

@end

// vim:ft=objc
