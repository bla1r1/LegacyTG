//
// TGCapabilities - runtime device and OS feature capability detection.
//
#import <Foundation/Foundation.h>
#import "TGDevice.h"

/// One capability, so a screen can list them with a reason rather than just
/// hiding things silently.
@interface TGCapability : NSObject
@property (nonatomic, strong) NSString *name;
@property (nonatomic, assign) BOOL available;
@property (nonatomic, strong) NSString *requirement;   ///< what it waits for
@end

@interface TGCapabilities : NSObject

/// iOS version as a number: 7.12 for 7.1.2, 12.4 for 12.4.
+ (double)systemVersion;
/// 64-bit device: iPhone 5s and later.
+ (BOOL)is64Bit;
/// Physical memory in megabytes.
+ (NSUInteger)memoryMB;

/// One TDLib client runs at a time, so a second account costs disk, not memory.
+ (BOOL)canHoldMultipleAccounts;

/// The device could carry a video call: Legacy tier and up (dual-core A5+).
/// The call screen shows its Video button from this.
+ (BOOL)hasVideoCallHardware;
/// Video calls are switched on: the hardware is there and this is a dev
/// build. Release builds say NO until video calls are finished.
+ (BOOL)canEncodeVideoCall;
/// H.264 through VideoToolbox (iOS 8+). Without it video calls use VP8.
+ (BOOL)hasHardwareH264;
/// The longest side, in pixels, the H.264 decoder here plays: 720p on the A4,
/// 1080p to the A8, 4K from the A9. A larger file plays no picture at all.
+ (int)maxVideoSide;

/// Animated .tgs stickers play rather than showing their first frame.
+ (BOOL)canPlayAnimatedStickers;
/// How many animated stickers may play at once on this device.
+ (NSUInteger)maxConcurrentAnimatedStickers;
/// Wallpapers, which cost a full-screen image held in memory.
+ (BOOL)canShowWallpaper;

/// GIFs loop silently inside their bubble. They are small H.264 files, which
/// the A5 decodes in hardware a couple at a time; the A4 and older cannot
/// keep up while the list scrolls, so there a GIF plays on tap.
+ (BOOL)canAutoplayGIFs;
/// A profile picture that is a clip plays it, looped and silent, in the
/// profile header. A 160 px H.264 clip beside a scrolling list is a job for
/// the A7's decoder; older devices keep the still.
+ (BOOL)canPlayVideoAvatars;
/// A premium sticker's effect plays once around it when it first shows: a
/// second, larger animation over the list, which only the Full tier's memory
/// and GPU carry without dropping the scroll.
+ (BOOL)canPlayStickerEffects;
/// How many GIFs may play at once on this device.
+ (NSUInteger)maxConcurrentGIFs;

/// The system's row actions for a swiped chat row, from iOS 8. Earlier systems
/// get the chat list's own swipe.
+ (BOOL)canSwipeRowActions;

/// iOS 6-8 lack TLS 1.2 AES-GCM and ISRG Root X1, so in-app web views route
/// HTTP/HTTPS through our bundled OpenSSL 1.1.1w NSURLProtocol. iOS 9+ uses
/// the system TLS stack directly.
+ (BOOL)usesCustomWebTLS;

/// Rewrites modern CSS (@layer, var(), flex/grid) and ES6+ JS for legacy WebKit.
/// Defaults to YES on iOS 6-8, optional on iOS 9+.
+ (BOOL)webCompatEnabled;
+ (void)setWebCompatEnabled:(BOOL)enabled;

/// YES when our scoped NSURLProtocol should handle in-app web view requests
/// (always on iOS 6-8 for TLS; on iOS 9+ only when Modern JS & CSS is enabled).
+ (BOOL)usesWebProtocol;

/// YES on iOS 6-9 where WebKit lacks native WOFF2 font decoding (unless Web Port is active).
+ (BOOL)needsWoff2Transcode;

/// YES when the lululab.net Web Port tweak (me.lululab.wk) is loaded into this process.
+ (BOOL)hasWebPortLoaded;

/// YES when Web Port is either active in this process or installed via Cydia/dpkg.
+ (BOOL)hasWebPortInstalled;

/// Effective WebKit capability level as iOS major*100+minor (e.g. 601 for stock iOS 6.1,
/// 1205 when Web Port provides a modern WebKit engine on iOS 6-7).
+ (int)effectiveWebKitVersionX100;

/// Helper for unit tests: returns YES if a dyld image path looks like Web Port.
+ (BOOL)isWebPortImagePath:(const char *)path;

/// Emoji the system font can draw. Each iOS knows a later Unicode, and one
/// it does not know renders as nothing at all, so lists are filtered by it.
+ (BOOL)canDrawEmoji:(NSString *)emoji;

/// Power Saving. These say what the user has asked for, not what the device
/// can manage - nothing here turns on what the hardware cannot do, it only
/// turns off what it can. Default on.
+ (BOOL)animatedStickersWanted;
+ (void)setAnimatedStickersWanted:(BOOL)wanted;
+ (BOOL)wallpaperWanted;
+ (void)setWallpaperWanted:(BOOL)wanted;
+ (BOOL)gifAutoplayWanted;
+ (void)setGifAutoplayWanted:(BOOL)wanted;

/// Performance & hardware tuning toggles.
+ (BOOL)databaseEncryptionWanted;
+ (void)setDatabaseEncryptionWanted:(BOOL)wanted;
+ (BOOL)customEmojiWanted;
+ (void)setCustomEmojiWanted:(BOOL)wanted;
+ (BOOL)canRenderCustomEmoji;
+ (BOOL)chatThumbnailsWanted;
+ (void)setChatThumbnailsWanted:(BOOL)wanted;
+ (BOOL)groupAvatarsWanted;
+ (void)setGroupAvatarsWanted:(BOOL)wanted;
+ (BOOL)skeuomorphicChromeWanted;
+ (void)setSkeuomorphicChromeWanted:(BOOL)wanted;
+ (BOOL)pauseUpdatesDuringScrollWanted;
+ (void)setPauseUpdatesDuringScrollWanted:(BOOL)wanted;

/// How many messages to load per pagination step based on hardware tier.
+ (NSInteger)chatHistoryPageLimit;

/// Maximum number of messages kept in memory in active chat stream.
+ (NSUInteger)chatMessageWindowLimit;

/// Every capability with its state, for the Device screen.
+ (NSArray *)all;

@end
