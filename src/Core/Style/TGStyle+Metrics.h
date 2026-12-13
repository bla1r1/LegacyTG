//
// TGStyle+Metrics.h
// Component dimensions, padding scales, corner radii and layout metrics.
//
#import <UIKit/UIKit.h>
#include <math.h>
#import "TGStyle+Decorations.h"
#import "TGStyle+Typography.h"

#ifdef __cplusplus
extern "C" {
#endif

#pragma mark - the spacing scale

/// 2. A hairline gap: a title over its text, cells in a collage.
static const CGFloat TGMetricPadTiny           = 2.0f;
/// 4. Inside something small: a pill, a badge, a stamp.
static const CGFloat TGMetricPadSmall          = 4.0f;
/// 8. The default. Reach for this one first.
static const CGFloat TGMetricPad               = 8.0f;
/// 10. A list row's own inset, which sits in from the screen's gutter.
static const CGFloat TGMetricPadMedium         = 10.0f;
/// 16. A card's inner inset, a wide margin.
static const CGFloat TGMetricPadLarge          = 16.0f;
/// 20. The roomiest step: a screen that is mostly empty, a login form.
static const CGFloat TGMetricPadWide           = 20.0f;

/// Extra padding horizontally when measuring text bounds (2 pt).
static const CGFloat TGMetricTextPadH          = TGMetricPadTiny;
/// Measuring allowance for CoreText rounding.
static const CGFloat TGMetricTextPadV          = 1.0f;

/// Standard master column width on iPad in Master-Detail split (320 pt).
static const CGFloat TGMetricPadMasterWidth    = 320.0f;

/// The list column of the iPad split, as official splitMasterWidth: a third
/// of the screen, never under 320 pt (a phone-width list) or over half.
/// Portrait 768 gives 320, landscape 1024 gives 341. A container too narrow
/// for two columns (the first layout runs at phone size) is all list: half
/// of 320 laid the bar out at 160 pt and left the title off centre.
static inline CGFloat TGMetricPadMasterWidthForWidth(CGFloat width) {
	if (width < 2.0f * TGMetricPadMasterWidth)
		return width;
	CGFloat third = floorf(width / 3.0f);
	return MIN(MAX(TGMetricPadMasterWidth, third), floorf(width / 2.0f));
}

/// Returns YES if running on an iPad.
static inline BOOL TGIsPad(void) {
#if TARGET_OS_IPHONE
	return UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad;
#else
	return NO;
#endif
}

#pragma mark - metrics

/// Standard navigation bar height.
static const CGFloat TGMetricNavigationBarHeight = 44.0f;
/// Standard tab bar height.
static const CGFloat TGMetricTabBarHeight        = 49.0f;

/// One row of a list or a settings group.
static const CGFloat TGMetricRow        = 44.0f;
/// A row showing somebody: their picture, their name, and a line under it.
static const CGFloat TGMetricPersonRow  = 56.0f;
/// A device under Devices: its app, then two lines of model, place and time
/// (official ItemListRecentSessionItem has three lines too).
static const CGFloat TGMetricSessionRow = 72.0f;
/// Settings profile row height.
static const CGFloat TGMetricSettingsProfileRow = 196.0f;
/// A Telegram Business feature row: a 29 pt icon tile, the feature name and
/// its one-line description, as the official business presentation draws it.
static const CGFloat TGMetricBusinessRow = 60.0f;
/// Settings theme preview row height.
static const CGFloat TGMetricSettingsPreviewRow = 108.0f;
/// Theme carousel: ThemeCarouselItem draws 82 x 108 cards in a 133 pt row,
/// with two small bubbles and an accent chip inside each card.
static const CGFloat TGMetricThemeCardW          = 82.0f;
static const CGFloat TGMetricThemeCardH          = 108.0f;
static const CGFloat TGMetricThemeCardRow        = 133.0f;
static const CGFloat TGMetricThemeCardBubbleW    = 54.0f;
static const CGFloat TGMetricThemeCardBubbleH    = 22.0f;
static const CGFloat TGMetricThemeCardBubbleGap  = 6.0f;
static const CGFloat TGMetricThemeCardEmojiH     = 18.0f;
static const CGFloat TGMetricThemeCardNameH      = 11.0f;
/// Chat Themes' emoji grid: ThemeSettingsController lays three cards per row.
static const NSInteger TGMetricThemeGridColumns   = 3;
static const CGFloat TGMetricThemeGridGap        = 8.0f;

/// The Chat Wallpapers grid: a 3-column grid of installed backgrounds. The
/// picture is baked at 80 px; the cell is taller than it is wide, as in the
/// official gallery.
static const CGFloat TGMetricBackgroundThumbSide = 80.0f;
static const CGFloat TGMetricBackgroundGridGap   = 8.0f;
static const CGFloat TGMetricBackgroundGridAspect = 1.18f;
static const CGFloat TGMetricBackgroundGridRow   = 116.0f;
static const NSInteger TGMetricBackgroundGridColumns = 3;

/// The shared picture grid. A cell holds one line of square tiles; the inset
/// is inside the card, the gap is between two tiles, and the table margin is
/// what a grouped cell loses on each side before the first tile.
static const CGFloat TGMetricGridInset        = TGMetricPadMedium;
static const CGFloat TGMetricGridGap          = TGMetricPadSmall;
static const CGFloat TGMetricGridTableMargin  = TGMetricPadWide;
static const NSInteger TGMetricGridMaxColumns = 8;
/// The emoji status picker keeps six tiles across on the narrowest phone.
static const NSInteger TGMetricEmojiStatusGridColumns = 6;
/// Profile avatar photos row height.
static const CGFloat TGMetricProfilePhotoRow    = 180.0f;
/// Profile avatar photo square side in photos viewer.
static const CGFloat TGMetricProfilePhotoSide   = 100.0f;
/// Edit profile avatar header row height.
static const CGFloat TGMetricEditProfileHeaderRow = 126.0f;
/// Search lens icon side in search bars.
static const CGFloat TGMetricSearchIconSize     = 15.0f;
/// Button height for small toolbar buttons (e.g. selection edit toolbar).
static const CGFloat TGMetricButtonHeightSmall  = 36.0f;
/// Selection edit toolbar action button width (140 pt).
static const CGFloat TGMetricEditToolbarButtonWidth = 140.0f;
/// Offline map card width.
static const CGFloat TGMetricMapCardWidth       = 220.0f;
/// Offline map card height.
static const CGFloat TGMetricMapCardHeight      = 130.0f;
/// A service card in the chat - a gift, a suggested photo, a wallpaper -
/// as official draws it centred (ChatMessageGiftBubbleContentNode and its
/// siblings): 220 pt wide, a 100 pt picture on top, a 34 pt pill button.
static const CGFloat TGMetricServiceCardWidth   = 220.0f;
static const CGFloat TGMetricServiceCardPicture = 100.0f;
static const CGFloat TGMetricServiceCardButton  = 34.0f;
/// Space left and right of the button's title (38 pt in all).
static const CGFloat TGMetricServiceCardButtonPad = 19.0f;
/// Top and side inset of the card's content.
static const CGFloat TGMetricServiceCardInset   = 13.0f;
/// The picture on a list row - chats, contacts, search, the forward picker.
static const CGFloat TGMetricListAvatar = 40.0f;
/// A two-line title in the navigation bar (chat, forum): wide enough for a
/// name, narrow enough to leave a bar slot on each side of a 320 pt screen.
static const CGFloat TGMetricBarTitleWidth = 140.0f;
/// A peer's avatar on the bar: official's 42 of a 56 header, scaled to 44.
static const CGFloat TGMetricBarAvatar = 37.0f;
/// Text from the side of the screen (UIKit's own separator inset).
static const CGFloat TGMetricGutter     = 15.0f;
/// The gap around a card floating over a dimmed screen.
static const CGFloat TGMetricCardMargin = TGMetricPad;

#pragma mark - corner radii

/// 0. Sharp corner.
static const CGFloat TGMetricCornerNone          = 0.0f;
/// 3. Fine corners on artwork, thumbnails, tiny status markers.
static const CGFloat TGMetricCornerSmall         = 3.0f;
/// 6. Medium corners on toast notifications, thumbnails, input plates.
static const CGFloat TGMetricCornerMedium        = 6.0f;
/// 8. Standard interactive controls: text inputs, action buttons, HUDs, dialog boxes.
static const CGFloat TGMetricCornerControl       = 8.0f;
/// 12. Floating sheets, alert cards, dialogs, popup menus (iOS 6 + Modern Telegram).
static const CGFloat TGMetricCornerCard          = 12.0f;
/// 16. Soft rounded message bubble in modern flat mode.
static const CGFloat TGMetricCornerBubbleFlat    = 16.0f;
/// 10. Softly rounded message bubble in iOS 6 skeuomorphic mode.
static const CGFloat TGMetricCornerBubbleSkeuo   = 10.0f;
/// 5. Joined message bubble corner where runs meet.
static const CGFloat TGMetricCornerBubbleJoined  = 5.0f;
/// 24. Official's centred service card (gift, suggested photo, wallpaper).
static const CGFloat TGMetricCornerServiceCard   = 24.0f;

#pragma mark - circular and pill corner tokens

/// Call screen avatar square side (120 pt).
static const CGFloat TGMetricCallAvatarSide      = 120.0f;
/// Round call action button square side (60 pt).
static const CGFloat TGMetricCallButtonSide      = 60.0f;
static const CGFloat TGMetricCallEmojiTop        = 26.0f;
static const CGFloat TGMetricCallEmojiHeight     = 30.0f;
static const CGFloat TGMetricCallNameHeight      = TGMetricLineHero;
static const CGFloat TGMetricCallStatusHeight    = TGMetricLineBody;
static const CGFloat TGMetricCallTogglesBottom   = 150.0f;
static const CGFloat TGMetricCallLabelGap        = 65.0f;
static const CGFloat TGMetricCallLabelWidth      = 80.0f;
static const CGFloat TGMetricCallLabelHeight     = 15.0f;
/// The bar a minimised call leaves: the status bar's own row, as the system's
/// in-call bar is, so nothing under it moves or is covered.
static const CGFloat TGMetricCallBarHeight       = 20.0f;
static const CGFloat TGMetricCallKeyCardWidth    = 280.0f;
static const CGFloat TGMetricCallKeyCardHeight   = 220.0f;
static const CGFloat TGMetricCallKeyGlyphSize    = 34.0f;
/// The card that shows the four emoji, and the width of the QR screen's
/// "Enter a Link" button.
static const CGFloat TGMetricCallKeyCardBody     = TGMetricLineBody * 3.0f;
static const CGFloat TGMetricQRManualWidth       = 120.0f;
/// A forum topic row: a coloured icon, two lines and the unread badge on the
/// right. Taller than a person row because the second line is a preview.
static const CGFloat TGMetricTopicRow            = 72.0f;
static const CGFloat TGMetricTopicIcon           = 44.0f;

#pragma mark - menu and sheet metrics

static const CGFloat TGMetricMenuWidth      = 188.0f;
static const CGFloat TGMetricMenuRow        = 44.0f;
/// The read/reaction line at the top of a message menu: its row height and
/// the glyph that opens the existing viewers screen.
static const CGFloat TGMetricMenuReadHeaderHeight = 44.0f;
static const CGFloat TGMetricMenuReadGlyphSide    = 18.0f;
/// The forward/share sheet: its two-line title box and its destination row.
static const CGFloat TGMetricShareTitleWidth = 160.0f;
static const CGFloat TGMetricShareRow        = 60.0f;
static const CGFloat TGMetricActionRow      = 50.0f;
static const CGFloat TGMetricButtonHeight   = 48.0f;
static const CGFloat TGMetricChatRow        = 76.0f;

#pragma mark - message bubble metrics

static const CGFloat TGMetricBubblePadH         = TGMetricPadMedium;
static const CGFloat TGMetricBubblePadV         = TGMetricPad;
static const CGFloat TGMetricGroupAvatarSide    = 28.0f;
static const CGFloat TGMetricImageMax           = 200.0f;
static const CGFloat TGMetricPollRow            = 30.0f;
/// A reaction chip under a bubble: the pill, the mini avatar of a single
/// reactor, and the space between the avatar and the emoji.
static const CGFloat TGMetricReactionChipHeight = 22.0f;
static const CGFloat TGMetricReactionChipAvatar = 16.0f;
static const CGFloat TGMetricReactionChipGap    = TGMetricPadSmall;
static const CGFloat TGMetricReactionChipInset  = TGMetricPadSmall;
static const CGFloat TGMetricReactionChipTop    = TGMetricPadTiny;
static const CGFloat TGMetricComposeBannerTextMarginRight = 66.0f;
static const CGFloat TGMetricPinnedBannerTextPadRight = 24.0f;

#pragma mark - input and picker metrics

static const CGFloat TGMetricPickerHeight       = 216.0f;
static const CGFloat TGMetricJumpSide           = 40.0f;
static const CGFloat TGMetricReplyPull          = 56.0f;
static const CGFloat TGMetricFolderTabRow       = 40.0f;
/// The row a search field takes above the pane it filters (Files, Music, Links).
static const CGFloat TGMetricSearchBarHeight    = TGMetricRow;
static const CGFloat TGMetricActionTile         = 52.0f;
/// A profile header button: equal widths across the row, 8 pt apart
/// (PeerInfoHeaderNode's buttonSize and buttonSpacing).
static const CGFloat TGMetricProfileButton      = 58.0f;
static const CGFloat TGMetricProfileButtonGap   = 8.0f;
static const CGFloat TGMetricProfileAvatar      = 80.0f;
/// The picture at the top of a profile and of Settings (PeerInfoHeaderNode's
/// avatarSize); edit screens keep the smaller one above their fields.
static const CGFloat TGMetricProfileHeaderAvatar = 100.0f;

#pragma mark - viewer and panel metrics

/// What a wrapped row title leaves free on its right.
static const CGFloat TGMetricRowAccessoryRoom   = 62.0f;

/// The media viewer, as official lays it out: name and date in the middle of the
/// top bar; caption, scrubber, album strip and buttons on one plate below.
static const CGFloat TGMetricViewerTopBar       = 44.0f;
static const CGFloat TGMetricViewerButtons      = 44.0f;
static const CGFloat TGMetricViewerScrubber     = 34.0f;
static const CGFloat TGMetricViewerClock        = 46.0f;
static const CGFloat TGMetricViewerCaptionMax   = 80.0f;
static const CGFloat TGMetricViewerSideButton   = 80.0f;
static const CGFloat TGMetricViewerIcon         = 24.0f;
static const CGFloat TGMetricViewerPlay         = 64.0f;
static const CGFloat TGMetricViewerSeek         = 44.0f;
static const CGFloat TGMetricViewerSeekGap      = 28.0f;
static const CGFloat TGMetricViewerTrack        = 3.0f;
static const CGFloat TGMetricViewerKnob         = 12.0f;
/// iOS 6's knob has a rim and a shadow to show.
static const CGFloat TGMetricViewerMetalKnob    = 18.0f;
/// An album's strip: narrow slices, the open one widened.
static const CGFloat TGMetricViewerThumbW       = 18.0f;
static const CGFloat TGMetricViewerThumbOpenW   = 44.0f;
static const CGFloat TGMetricViewerThumbH       = 30.0f;
static const CGFloat TGMetricViewerThumbGap     = 2.0f;

/// Search's scope row: All, Chats, Messages, Media, Links, Files, Music, Voice.
static const CGFloat TGMetricSearchScopeRow     = 42.0f;
static const CGFloat TGMetricSearchScopeHeight  = 28.0f;
static const CGFloat TGMetricSearchScopeGap     = 6.0f;

/// The file sheet's icon and its hero block.
static const CGFloat TGMetricFileInfoIcon       = 52.0f;
static const CGFloat TGMetricFileInfoHero       = 96.0f;

/// A sticker preview square in a pack's grid.
static const CGFloat TGMetricStickerPreviewCell = 72.0f;
static const CGFloat TGMetricStickerPreviewGap  = 6.0f;
static const CGFloat TGMetricEmojiPanelHeight   = 216.0f;
static const CGFloat TGMetricEmojiStripHeight   = 38.0f;
static const CGFloat TGMetricEmojiTabsHeight    = 36.0f;
static const CGFloat TGMetricEmojiCell          = 40.0f;
static const CGFloat TGMetricEmojiHeader        = 22.0f;
static const CGFloat TGMetricMediaStripHeader   = 38.0f;

#pragma mark - table section metrics

static const CGFloat TGMetricSectionFooterRoot   = 38.0f;

static const CGFloat TGMetricToastBottomOffset = 70.0f;
static const CGFloat TGMetricStoryCaptionBottomOffset = 76.0f;
static const CGFloat TGMetricStoryCaptionHeight       = 60.0f;

#pragma mark - stories

/// The strip at the top of the chat list: one bubble, its ring and its name.
static const CGFloat TGMetricStoryStripRow      = 112.0f;
static const CGFloat TGMetricStoryStripTop      = 6.0f;
static const CGFloat TGMetricStoryBubble         = 68.0f;
static const CGFloat TGMetricStoryAvatar         = 58.0f;
static const CGFloat TGMetricStoryRing           = 3.0f;
static const CGFloat TGMetricStoryBubbleGap      = 10.0f;
static const CGFloat TGMetricStoryLabelHeight    = 16.0f;
static const CGFloat TGMetricStoryLabelTopGap    = 4.0f;
static const CGFloat TGMetricStoryThumb          = 54.0f;
static const CGFloat TGMetricStoryListRow        = 64.0f;
/// The viewer's segmented progress bars, close button and reaction rail.
static const CGFloat TGMetricStoryProgressTop    = 6.0f;
static const CGFloat TGMetricStoryProgressHeight = 3.0f;
static const CGFloat TGMetricStoryProgressGap    = 3.0f;
static const CGFloat TGMetricStoryCloseSide      = 32.0f;
static const CGFloat TGMetricStoryCloseInset     = 10.0f;
/// The author's round picture in the viewer's header.
static const CGFloat TGMetricStoryHeaderAvatar   = 34.0f;
static const CGFloat TGMetricStoryHeaderGap      = 8.0f;
/// The two shades that keep the white header and caption readable on a bright
/// story. They are gradients, not plates, as Telegram's viewer has them.
static const CGFloat TGMetricStoryShadeTop       = 118.0f;
static const CGFloat TGMetricStoryShadeBottom    = 190.0f;
static const CGFloat TGMetricStoryReactionRow    = 44.0f;
static const CGFloat TGMetricStoryReactionButton = 36.0f;
static const CGFloat TGMetricStoryReactionGap    = 6.0f;
static const CGFloat TGMetricStoryViewerNameHeight = 18.0f;
static const CGFloat TGMetricStoryViewerNameTop  = 14.0f;
static const CGFloat TGMetricStoryViewerBottom   = 18.0f;
static const CGFloat TGMetricStoryInputHeight    = 110.0f;

#pragma mark - popup, sheet, and alert tokens

static const CGFloat TGMetricMenuGlyph          = 22.0f;
static const CGFloat TGMetricMenuInset          = TGMetricPadLarge;
static const CGFloat TGMetricAlertPad           = TGMetricPadLarge;
static const CGFloat TGMetricAlertTextGap       = TGMetricPad;
static const CGFloat TGMetricAlertFieldTop      = TGMetricPad;
static const CGFloat TGMetricAttachStrip        = 100.0f;
static const CGFloat TGMetricAttachThumb        = 86.0f;
/// The pinned-message strip's media thumbnail (ChatPinnedMessageTitlePanelNode).
static const CGFloat TGMetricPinnedThumb        = 36.0f;
static const CGFloat TGMetricCloseSide          = 30.0f;
static const CGFloat TGMetricGiftAvatar         = 22.0f;
static const CGFloat TGMetricGiftStar           = 15.0f;
static const CGFloat TGMetricSnackbarInset      = TGMetricPad;
static const CGFloat TGMetricSnackbarRing       = 22.0f;
static const CGFloat TGMetricImageHintBottomOffset = 34.0f;

#pragma mark - media and collage layout

static const CGFloat TGMetricScreenWidth        = 320.0f;
static const CGFloat TGMetricCollageWidth       = 220.0f;
static const CGFloat TGMetricCollageGap         = TGMetricPadTiny;
static const CGFloat TGMetricCollageHeightDual  = 135.0f;
static const CGFloat TGMetricCollageTopHeight   = 120.0f;
static const CGFloat TGMetricCollageBottomHeight= 88.0f;
static const CGFloat TGMetricCollageQuadHeight  = 104.0f;
static const CGFloat TGMetricQuoteForwardLine   = TGMetricLineBody;
static const CGFloat TGMetricSenderLineHeight   = TGMetricLineCaption;
static const CGFloat TGMetricSelectionShift     = 34.0f;
/// The selection bar's icon-only action disc, and the glyph inside it.
static const CGFloat TGMetricSelectionActionSide     = 40.0f;
static const CGFloat TGMetricSelectionActionGlyphSide = 20.0f;
static const CGFloat TGMetricLoginQRSize        = 180.0f;
/// The paper plane and the wordmark above the phone step. 56 is the size
/// Telegram's splash logo settles at on a 320 pt screen.
static const CGFloat TGMetricLoginBrandLogo     = 56.0f;
static const CGFloat TGMetricLoginBrandLabel    = TGMetricLineTitle;
static const CGFloat TGMetricLoginCountryLine   = TGMetricLineSubhead;

static const CGFloat TGMetricStackTop   = TGMetricPadLarge;
static const CGFloat TGMetricStackStep  = TGMetricPadMedium;  // 8 left the field touching the button
static const CGFloat TGMetricStackGroup = 20.0f;
static const CGFloat TGMetricLoginSubtitleHeight = TGMetricLineSubhead + TGMetricLineSubhead;
static const CGFloat TGMetricLoginPrefixWidth    = 56.0f;
static const CGFloat TGMetricLoginLinkHeight     = 30.0f;
/// A bot's inline button under its message, and the space between two.
static const CGFloat TGMetricBotButtonHeight     = 32.0f;
static const CGFloat TGMetricBotButtonGap        = 4.0f;
/// One key of a bot's reply keyboard (its pitch, gap included), and the
/// system keyboard's portrait height, which a keyboard not sized to its keys
/// fills and any keyboard scrolls past.
static const CGFloat TGMetricBotKeyHeight        = 40.0f;
static const CGFloat TGMetricBotKeyboardHeight   = 216.0f;
/// How many bot commands the "/" list shows before it scrolls.
static const CGFloat TGMetricBotCommandRowsShown = 4.0f;
static const CGFloat TGMetricStackQRTop          = 64.0f;
static const CGFloat TGMetricUploadPhotoSide     = 640.0f;
/// Telegram's square for a static sticker and for a sticker set thumbnail.
static const CGFloat TGMetricStickerSide         = 512.0f;
static const CGFloat TGMetricTextMeasureHeight   = 10000.0f;
static const CGFloat TGMetricAttachTick         = 18.0f;
static const CGFloat TGMetricTicksWidth         = 15.0f;
static const CGFloat TGMetricTicksHeight        = 9.0f;
/// The check disc over the chosen wallpaper tile (official progressDiameter).
static const CGFloat TGMetricGridSelectedMark   = 50.0f;
static const CGFloat TGMetricUnreadDotSide      = 7.0f;

static const CGFloat TGMetricBubbleTitleHeight  = 19.0f;
static const CGFloat TGMetricBubbleDetailHeight = TGMetricLineCaption;
static const CGFloat TGMetricBubbleTitleTop     = TGMetricPadTiny;
static const CGFloat TGMetricBubbleDetailTop    = 23.0f;
static const CGFloat TGMetricBubbleDiscColumn   = 24.0f;
static const CGFloat TGMetricStampHeight        = 12.0f;
static const CGFloat TGMetricStampBottomInset   = 17.0f;
static const CGFloat TGMetricStampTicksRoom     = 18.0f;
static const CGFloat TGMetricPollDotSide        = 16.0f;
static const CGFloat TGMetricCallControlSide    = 34.0f;
static const CGFloat TGMetricCallGlyphSide      = 28.0f;
/// Official VideoChatScreen: every round control, the microphone included,
/// is 56 pt with at most 33 pt between; the room they take at the bottom; a
/// video tile is at most 180 pt high; the camera preview's white button.
static const CGFloat TGMetricGroupCallButton    = 56.0f;
static const CGFloat TGMetricGroupCallGapMax    = 33.0f;
static const CGFloat TGMetricGroupCallControls  = 130.0f;
static const CGFloat TGMetricGroupCallVideo     = 180.0f;
static const CGFloat TGMetricGroupCallAvatar    = 64.0f;

static const CGFloat TGMetricPlayerThumbSide    = 8.0f;
static const CGFloat TGMetricRecordDotSide      = 9.0f;
static const CGFloat TGMetricRecordHaloSide     = 60.0f;
/// 43 keeps the badge centred where the 20 pt one sat at 42.
static const CGFloat TGMetricChatBadgeTop       = 43.0f;
static const CGFloat TGMetricFolderPillInset    = TGMetricPadSmall;
/// How far a Motion wallpaper follows the tilt (official WallpaperGalleryItem).
static const CGFloat TGMetricWallpaperMotion    = 16.0f;
static const CGFloat TGMetricHistoryPageAroundPinned = 40.0f;
static const CGFloat TGMetricHistoryTopGate          = 100.0f;
/// A body taller than this is drawn ahead even while the table moves: on
/// the main thread a 1050 pt post (3.8 MB at 2x) took one 2.3 s frame.
static const CGFloat TGMetricTextHoldMaxHeight       = 480.0f;
static const CGFloat TGMetricFloatingDateHeight = 22.0f;
static const CGFloat TGMetricVoicePillWidth     = 32.0f;
static const CGFloat TGMetricVoicePillHeight    = 62.0f;

#pragma mark - storage chart metrics

static const CGFloat TGMetricStorageRingSide     = 150.0f;
static const CGFloat TGMetricStorageRingWidth    = 26.0f;

#pragma mark - audio and video recording metrics

static const CGFloat TGMetricRoundVideoSide     = 178.0f;
static const CGFloat TGMetricVoiceDragDeadzone  = 25.0f;
static const CGFloat TGMetricVoiceLockDistance  = 35.0f;
static const CGFloat TGMetricVoiceSlideCancelDistance = 45.0f;
static const CGFloat TGMetricVoiceSlideMaxShift = 40.0f;
static const CGFloat TGMetricVoiceLockMaxShift  = 12.0f;
static const CGFloat TGMetricMediaStampCheckPhotoInset = 17.0f;
static const CGFloat TGMetricJumpMarginRight       = TGMetricPad;
static const CGFloat TGMetricJumpMarginBottom      = TGMetricPadMedium;
static const CGFloat TGMetricBadgeOffsetTop        = -9.0f;
static const CGFloat TGMetricFloatingDateTopOffset = TGMetricPad;
static const CGFloat TGMetricMenuActionOffset      = 60.0f;
static const CGFloat TGMetricChatListMenuX         = 120.0f;
static const CGFloat TGMetricChatCellDateGap       = TGMetricPadSmall;
static const CGFloat TGFontMessageBaseSize      = 13.0f;
static const CGFloat TGFontMessageStep          = 2.0f;
/// ThemeSettingsFontSizeItem offers seven positions; the message store keeps
/// the point size, so the page maps between the two rather than storing a step.
static const NSInteger TGMetricMessageSizeSteps = 7;

/// A slider position as the point size TGTheme.messageFontSize stores.
static inline CGFloat TGMessageFontSizeForStep(NSInteger step) {
	if (step < 0)
		step = 0;
	if (step >= TGMetricMessageSizeSteps)
		step = TGMetricMessageSizeSteps - 1;
	return TGFontMessageBaseSize + (CGFloat)step * TGFontMessageStep;
}

/// The slider position for a stored size. A size between two steps belongs to
/// the nearer one, so opening the page never moves the text by itself.
static inline NSInteger TGMessageFontSizeStep(CGFloat size) {
	NSInteger step = (NSInteger)lroundf((size - TGFontMessageBaseSize) / TGFontMessageStep);
	if (step < 0)
		step = 0;
	if (step >= TGMetricMessageSizeSteps)
		step = TGMetricMessageSizeSteps - 1;
	return step;
}
static const CGFloat TGPlaybackSpeedNormal      = 1.0f;
static const CGFloat TGPlaybackSpeedFast        = 1.5f;
static const CGFloat TGPlaybackSpeedDouble      = 2.0f;
static const CGFloat TGMetricZoomMin            = 1.0f;
static const CGFloat TGMetricZoomMax            = 4.0f;
static const CGFloat TGMetricQRViewfinderRatio  = 0.66f;
static const CGFloat TGMetricMediaRatioLandscape = 0.75f;

static const CGFloat TGMetricEmojiArtworkInsetRatio = 0.08f;
static const CGFloat TGMetricEmojiArtworkSizeRatio  = 0.84f;
static const CGFloat TGMetricEmojiArtworkFontInsetRatio = 3.5f;
static const CGFloat TGMetricGIFCellAspect          = 0.80f;
static const CGFloat TGMetricGiftArtRatio         = 0.55f;
static const CGFloat TGMetricGiftArtMaxSide       = 150.0f;
static const CGFloat TGMetricViewerDismissVelocity = 900.0f;
static const CGFloat TGMetricViewerDismissDistance = 110.0f;
static const CGFloat TGMetricViewerFadeDistance    = 420.0f;
static const CGFloat TGMetricViewerMaxFadeRatio    = 0.66f;
static const CGFloat TGDampingReplySwipeSlope      = 1.50f;

#pragma mark - general numeric and scale tokens

static const CGFloat TGMetricZero                  = 0.0f;
static const CGFloat TGMetricScaleFull             = 1.0f;
/// A premium sticker's effect: 0.245 of the sticker's side outward on each
/// side, then 21 pt back toward the bubble (official playEffectAnimation).
static const CGFloat TGMetricStickerEffectGrow     = 0.245f;
static const CGFloat TGMetricStickerEffectPullBack = 21.0f;
/// A sticker photo's sticker fills two thirds of the picture: a sixth of
/// the side in from each edge (official AvatarVideoNode itemSize 0.67).
static const CGFloat TGMetricAvatarStickerInset    = 0.165f;
static const CGFloat TGMetricEpsilon               = 0.10f;
static const CGFloat TGPercentFull                 = 100.0f;
static const CGFloat TGCompressionQualityHigh      = 0.85f;
static const CGFloat TGCompressionQualityStandard  = 0.90f;
static const CGFloat TGMetricBubbleRunGapStart     = TGMetricPadSmall;
static const CGFloat TGMetricBubbleRunGapInner     = 1.0f;
static const CGFloat TGMetricBubbleRowInset        = 3.0f;
static const CGFloat TGMetricVoiceLockMargin       = 20.0f;
static const CGFloat TGPlaybackSpeedThresholdFast  = 1.25f;
static const CGFloat TGPlaybackSpeedThresholdDouble = 1.75f;
static const CGFloat TGPlaybackSpeedStopped        = 0.0f;
static const CGFloat TGMetricZoomDoubleTap         = 2.5f;
static const CGFloat TGFontMessageBaseCap          = 14.0f;
static const CGFloat TGMetricFontSizeDeltaThreshold = 14.0f;

static const CGFloat TGMetricBubbleMaxW         = 246.0f;

/// Proportional factor for chat bubbles on iPad / wide viewports (70% of table width).
static const CGFloat TGMetricBubblePadWidthRatio = 0.70f;

/// Maximum bubble total width for a given table width.
/// On iPhone portrait (tableWidth <= 320 pt), returns 266 pt (~83% of screen).
/// On iPad detail / wide tables, scales proportionally up to 70% of table width.
static inline CGFloat TGMetricBubbleMaxWidthForTableWidth(CGFloat tableWidth) {
	CGFloat baseBubbleMax = TGMetricBubbleMaxW + (TGMetricBubblePadH * 2.0f); // 266.0f
	if (tableWidth <= TGMetricPadMasterWidth) {
		return baseBubbleMax;
	}
	CGFloat proportional = floorf(tableWidth * TGMetricBubblePadWidthRatio);
	return MAX(baseBubbleMax, proportional);
}

/// Maximum inner content width (cards, polls, checklists, buttons, media) for a given table width.
/// On iPhone portrait, returns 246 pt (TGMetricBubbleMaxW).
/// On iPad detail / wide tables, returns bubble max width minus bubble padding.
static inline CGFloat TGMetricBubbleMaxContentWidthForTableWidth(CGFloat tableWidth) {
	return TGMetricBubbleMaxWidthForTableWidth(tableWidth) - (TGMetricBubblePadH * 2.0f);
}

/// Text wrap width for a given table width.
/// On iPhone portrait, returns 226 pt (TGMetricBubbleMaxW - 2 * TGMetricBubblePadH).
/// On iPad detail / wide tables, returns content max width.
static inline CGFloat TGMetricBubbleTextWidthForTableWidth(CGFloat tableWidth) {
	if (tableWidth <= TGMetricPadMasterWidth) {
		return TGMetricBubbleMaxW - (TGMetricBubblePadH * 2.0f); // 226.0f
	}
	return TGMetricBubbleMaxContentWidthForTableWidth(tableWidth);
}

static const CGFloat TGMetricBubbleTailHeight   = 13.0f;
static const CGFloat TGMetricBubbleTailWidth    = 6.0f;
static const CGFloat TGMetricChatAvatar         = 60.0f;
static const CGFloat TGMetricFileDisc           = 44.0f;
static const CGFloat TGMetricFilePreview        = 74.0f;
/// A file in a message has official's two shapes: the disc with the text
/// beside it, or a larger picture when the file has a preview.
static inline CGFloat TGFileRowHeight(BOOL hasPreview) {
	return hasPreview ? TGMetricFilePreview : TGMetricFileDisc;
}
static inline CGFloat TGFileRowTextX(BOOL hasPreview) {
	return TGFileRowHeight(hasPreview) + (hasPreview ? TGMetricPadMedium : TGMetricPad);
}
static const CGFloat TGMetricInputBarHeight     = 48.0f;
/// The composer grows like official's input panel: one line keeps the old
/// capsule height, each further line adds one body line, and it stops at
/// twelve lines before the text view scrolls (ChatTextInputPanelNode,
/// calculateTextFieldMetrics' min(12, …) cap).
static const CGFloat TGMetricComposerFieldMinHeight =
		TGMetricInputBarHeight - TGMetricPad - TGMetricPad;
static const CGFloat TGMetricComposerFieldInsetV =
		(TGMetricComposerFieldMinHeight - TGMetricLineBody) / 2.0f;
/// The field's own left edge, after the paperclip and its air. The bar keeps
/// this at one line and at twelve so the field grows upward, not sideways.
static const CGFloat TGMetricComposerFieldLeft   = 40.0f;
/// Air between the field and the round send/mic control on its right.
static const CGFloat TGMetricComposerSendInset   = 6.0f;
/// The field's top and bottom inset inside the bar.
static const CGFloat TGMetricComposerBarInsetV   = TGMetricPad;
static const NSInteger TGMetricComposerMaxLines   = 12;
/// Official fades the AI button in once the non-empty field reaches 3 lines.
static const NSInteger TGMetricComposerAIMinLines = 3;
static const CGFloat TGMetricPlayerArt          = 36.0f;
static const CGFloat TGMetricPlayerBarHeight    = 48.0f;
static const CGFloat TGMetricSendSide           = 36.0f;
static const CGFloat TGMetricStrokeFine         = 1.4f;
static const CGFloat TGMetricTrackArt           = 44.0f;
static const CGFloat TGMetricTrackDisc          = 28.0f;
static const CGFloat TGMetricTrackRow           = 60.0f;
static const CGFloat TGMetricTrackContent       = 200.0f;

#pragma mark - iOS 6 Reimagined player and chrome metrics

static const CGFloat TGMetricPlayerModalArtSide    = 190.0f;
static const CGFloat TGMetricPlayerModalButtonMain = 58.0f;
static const CGFloat TGMetricPlayerModalButtonSide = 44.0f;
static const CGFloat TGMetricPlayerModalSliderH   = 28.0f;
static const CGFloat TGMetricEmptyIconSide         = 64.0f;
/// The picture at the top of a page header (TGPageHeaderView) when the page
/// has no art of its own size: the same side as an empty state's icon.
static const CGFloat TGMetricPageArtSide           = 64.0f;
static const CGFloat TGMetricEmptyButtonWidth      = 160.0f;
static const CGFloat TGMetricConnectionBannerH     = 28.0f;
static const CGFloat TGMetricSegmentedHeight       = 30.0f;

#pragma mark - iOS 6 Reimagined UI Component metrics

static const CGFloat TGMetricButtonSmallH          = 28.0f;
static const CGFloat TGMetricButtonMediumH         = 36.0f;
static const CGFloat TGMetricButtonLargeH          = 44.0f;
static const CGFloat TGMetricSwitchW               = 51.0f;
/// UISwitch before iOS 7, with its ON/OFF lettering.
static const CGFloat TGMetricSwitchWLegacy         = 79.0f;
/// A grouped table's side inset before iOS 7.
static const CGFloat TGMetricGroupedInsetLegacy    = 10.0f;
/// The tile TGIcons draws for a settings row.
static const CGFloat TGMetricRowIconSide           = 29.0f;
static const CGFloat TGMetricSwitchH               = 31.0f;
static const CGFloat TGMetricSwitchThumbD          = 27.0f;
static const CGFloat TGMetricSliderH               = 28.0f;
static const CGFloat TGMetricSliderThumbD          = 22.0f;
static const CGFloat TGMetricSliderTrackH          = 6.0f;
static const CGFloat TGMetricTextFieldH            = 36.0f;
/// A form field row: the prefix column of an inline address ("t.me/"), the
/// growing multiline floor, and the width reserved for the official counter.
static const CGFloat TGMetricFieldPrefixWidth      = 42.0f;
static const CGFloat TGMetricFieldCounterWidth     = 30.0f;
static const CGFloat TGMetricFieldMultilineMinHeight = TGMetricRow * 2.0f;
static const CGFloat TGMetricBadgeH                = 18.0f;
/// Every badge is one badge: the chat row's and the jump button's are the
/// control's height, so the three cannot drift to 18, 18 and 20 again.
static const CGFloat TGMetricJumpBadgeHeight       = TGMetricBadgeH;
static const CGFloat TGMetricChatBadgeHeight       = TGMetricBadgeH;
static const CGFloat TGMetricTabBarH               = 49.0f;

#ifdef __cplusplus
}
#endif
