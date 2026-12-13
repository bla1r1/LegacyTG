#ifndef TGPROFILEVIEWCONTROLLERINTERNAL_H
#define TGPROFILEVIEWCONTROLLERINTERNAL_H

#import "TGProfileViewController.h"
#import "TGProfileStore.h"
#import "TGTheme.h"
#import "TGIcons.h"
#import "TGCallViewController.h"
#import "TGPopupMenu.h"
#import "TGForwardPicker.h"
#import "TGStyle.h"
#import "TGStreamingVoicePlayer.h"
#import "TGEditProfileViewController.h"
#import "TGCapabilities.h"

@class TGTabStripRowCell, TGProfilePhotoPager;

@class TGProfileHeaderView;

static const CGFloat kActionTile = TGMetricActionTile;

// ── the profile's own geometry ───────────────────────────────────────────────
// The header stacks a picture, a name and a status line; the lists below it
// carry a thumbnail each. Built out of TGStyle's scales, named here because
// no other screen stacks them this way.

/// The picture's gap from the top of the header, then the name under it, then
/// the status line, then the row of action tiles.
static const CGFloat kAvatarTop     = TGMetricPadLarge;
static const CGFloat kNameTop       = TGMetricPad;
static const CGFloat kStatusTop     = TGMetricPad + TGMetricLineTitle;
static const CGFloat kActionsTop    = TGMetricPad + TGMetricLineTitle + TGMetricLineBody
		+ TGMetricPadMedium;
/// The side inset the header's text keeps, which is its own and not the
/// table's: the labels are centred, so this only stops a long name touching
/// the edge.
static const CGFloat kHeaderTextInset = TGMetricPadMedium;
/// The pill bar that picks a media tab, on a header of its own.
static const CGFloat kMediaTabsRow = TGMetricFolderTabRow;
static const CGFloat kMediaTabs    = TGMetricSearchScopeHeight;
/// A verified badge or an emoji status drawn beside the name, baked as a
/// static image rather than a masked layer on a scrolling header.
static const CGFloat kNameBadge     = TGMetricLineCaption;
/// The saved-music strip under the action plates: one glyph, the track, the
/// artist and a chevron, in a row tall enough to hit on a 3.5" screen.
static const CGFloat kMusicStripHeight = TGMetricRow;
static const CGFloat kMusicStripGlyph  = TGMetricSearchIconSize;
/// A story's thumbnail, and the emoji tile a gift is drawn into.
static const CGFloat kStoryThumb    = TGMetricListAvatar;
static const CGFloat kGiftTile      = TGMetricListAvatar;
static const CGFloat kGiftTileInset = TGMetricBorderWidth;
/// The glyph beside a link in the media list.
static const CGFloat kLinkGlyph     = 24.0f;
/// The "Copied" toast, which is as wide as that word needs and no wider.
static const CGFloat kToastWidth    = 120.0f;
static const CGFloat kToastHeight   = 34.0f;

static const NSInteger kSectionCommunity       = 0;
static const NSInteger kSectionPersonalChannel = 1;
static const NSInteger kSectionDetails         = 2;
static const NSInteger kSectionDanger          = 3;
static const NSInteger kSectionDirectMessages  = 4;
static const NSInteger kSectionStories         = 5;
static const NSInteger kSectionGifts           = 6;
static const NSInteger kSectionMembers         = 7;
static const NSInteger kSectionMedia           = 8;

static const NSInteger kStoryGridCols  = 3;
static const CGFloat   kStoryGridGap   = TGMetricCollageGap;

@class TGGiftPickerViewController;

@interface TGProfileViewController () <TGStreamingVoicePlayerDelegate, UISearchBarDelegate, UIDocumentInteractionControllerDelegate>

@property (nonatomic, strong) UIDocumentInteractionController *docInteractionController;

@property (nonatomic, strong) NSMutableSet *thumbnailsRequested;
@property (nonatomic, assign) int64_t chatId;
@property (nonatomic, assign) int64_t userId;
@property (nonatomic, strong) NSString *name;
@property (nonatomic, strong) NSArray *details;   // label/value pairs
@property (nonatomic, strong) NSArray *photos;    // flattened messages
@property (nonatomic, strong) NSArray *files;
@property (nonatomic, strong) NSArray *voice;
@property (nonatomic, strong) NSArray *links;
@property (nonatomic, strong) NSArray *gifs;
@property (nonatomic, strong) NSArray *polls;
@property (nonatomic, strong) NSArray *botPreviews;
/// The server had no more people than these, whatever the count says.
@property (nonatomic, assign) BOOL membersEnded;
/// The story list whose next page came back with nothing new.
@property (nonatomic, strong) NSArray *endedStoryList;
@property (nonatomic, strong) NSArray *music;     // audio messages (Music tab)
@property (nonatomic, strong) NSArray *groupsInCommon;
@property (nonatomic, strong) NSMutableDictionary *coverImages;
@property (nonatomic, assign) BOOL isLoadingMoreMedia;
/// The categories the bar is showing, in order: each is @{"title", "kind"}.
/// Built fresh on every render by currentMediaTabs.
@property (nonatomic, copy)   NSString *mainMediaKind;
/// The bar search for the Files, Music and Links panes; nil shows everything.
@property (nonatomic, copy)   NSString *mediaSearchQuery;
/// The pane's search field is open. Cancel hides the field and returns the
/// unfiltered list; a tab switch does the same.
@property (nonatomic, assign) BOOL mediaSearchActive;
@property (nonatomic, strong) UISearchBar *mediaSearchBar;
/// Kinds whose page has already been asked for, so a re-selected tab does not
/// re-request its list on every switch (item 8: fetch when opened).
@property (nonatomic, strong) NSMutableSet *loadedMediaKinds;
@property (nonatomic, strong) NSMutableSet *loadingMediaKinds;
/// The total a tab reports, keyed by kind, for the subtitle under the header.
@property (nonatomic, strong) NSMutableDictionary *mediaCounts;
@property (nonatomic, strong) NSArray *members;
@property (nonatomic, strong) NSArray *gifts;
@property (nonatomic, copy) NSString *giftsNextOffset;
@property (nonatomic, strong) NSArray *stories;
@property (nonatomic, strong) NSArray *archivedStories;
/// The first saved track from userFullInfo, shown under the action plates
/// before the full profile-audio page answers.
@property (nonatomic, strong) NSDictionary *firstProfileAudio;
@property (nonatomic, assign) BOOL blocked;
@property (nonatomic, strong) TGProfileHeaderView *headerView;
@property (nonatomic, strong) NSMutableDictionary *mediaImages;
// What the status line would say without the network: the last seen that
// answered, or the member count. The network override for TDLib-not-ready
// lives in statusLabelOwnerChanged (B4).
@property (nonatomic, strong) NSString *restingStatus;
- (void)statusLabelOwnerChanged:(NSNotification *)note;
- (void)updateNavigationItem;
- (void)showQRCodeForValue:(NSString *)value;
- (void)mediaSearchTapped;
/// The pane's search field, created once and re-used across reloads so the
/// keyboard survives a keystroke.
- (UISearchBar *)ensureMediaSearchBar;
@property (nonatomic, assign) BOOL muted;
@property (nonatomic, strong) NSString *phoneNumber;
/// The note kept on this person's profile, and whether a private picture is
/// already set. Both are read back from userFullInfo and change the menu.
@property (nonatomic, copy) NSString *personalNote;
/// Which user action the photo picker is answering: "suggest", "personal".

// Wave 1 additions: what the header and card read from the two profile calls.
@property (nonatomic, assign) NSInteger onlineCount;
@property (nonatomic, assign) NSInteger commonGroupCount;
@property (nonatomic, assign) BOOL isVerified;
@property (nonatomic, assign) BOOL isPremium;
/// The user or chat record the cover is read from on every header build, so a
/// theme change or a late palette needs no second request.
@property (nonatomic, strong) NSDictionary *coverRecord;
@property (nonatomic, assign) int64_t profileBackgroundEmojiId;
@property (nonatomic, strong) UIImage *profileBackgroundEmojiImage;
@property (nonatomic, assign) BOOL isScam;
@property (nonatomic, assign) BOOL isFake;
@property (nonatomic, assign) BOOL isContact;
@property (nonatomic, assign) int64_t directMessagesChatId;
@property (nonatomic, assign) BOOL hasDirectMessages;
@property (nonatomic, assign) BOOL canManageDirectMessages;
@property (nonatomic, assign) int64_t communityId;
@property (nonatomic, copy) NSString *communityName;
@property (nonatomic, copy) NSString *communitySubtitle;
@property (nonatomic, assign) NSInteger personalChannelMemberCount;
@property (nonatomic, copy) NSString *personalChannelPreview;
@property (nonatomic, strong) NSArray *similarChatIds;
@property (nonatomic, strong) NSMutableDictionary *chatAvatars;
@property (nonatomic, strong) NSMutableSet *requestedChatAvatars;
@property (nonatomic, strong) NSMutableDictionary *similarChannelAvatars;
@property (nonatomic, strong) NSMutableSet *similarChannelsRequested;
@property (nonatomic, strong) UIImage *similarChannelsCompositeImage;
@property (nonatomic, assign) BOOL isBot;
/// The status line is "support", "bot" or "N users", never a last seen.
@property (nonatomic, assign) BOOL isSupport;
@property (nonatomic, assign) BOOL isForum;
/// The forum topic this card is about (TGGroupStore forumTopic: record).
@property (nonatomic, copy) NSDictionary *topicInfo;
@property (nonatomic, copy) NSString *topicLink;
@property (nonatomic, assign) BOOL isDeletedUser;
/// Their last seen is approximate because ours is hidden from them.
@property (nonatomic, assign) BOOL statusHiddenByUs;
/// userFullInfo.uses_unofficial_app: the card opens with official's warning.
@property (nonatomic, assign) BOOL usesUnofficialApp;
/// userFullInfo.need_phone_number_privacy_exception: Add to Contacts offers
/// to share this account's number.
@property (nonatomic, assign) BOOL offersPhoneShare;
/// botInfo.affiliate_program: the commission a bot's open program pays.
@property (nonatomic, assign) NSInteger affiliatePermille;
/// The star rating (TGUserRatingFrom) and this account's pending change.
@property (nonatomic, strong) NSDictionary *userRating;
@property (nonatomic, strong) NSDictionary *pendingRating;
@property (nonatomic, assign) int64_t pendingRatingDate;
/// The profile picture's clip on disk and the second it rests on.
@property (nonatomic, copy) NSString *videoAvatarPath;
@property (nonatomic, assign) double videoAvatarFrame;
- (void)loadVideoAvatar:(id)videoAvatar;
/// A photo made from a sticker: its file and its fill's colours.
@property (nonatomic, copy) NSString *stickerAvatarPath;
@property (nonatomic, copy) NSArray *stickerAvatarColours;
- (void)loadStickerAvatar:(id)stickerAvatar;
/// userTypeBot can_join_groups: official offers "Add to Group or Channel".
@property (nonatomic, assign) BOOL botCanJoinGroups;
@property (nonatomic, copy) NSString *botVerification;
@property (nonatomic, assign) BOOL botCanGetRevenueStatistics;
@property (nonatomic, assign) BOOL addedToAttachmentMenu;
@property (nonatomic, strong) NSDictionary *botFlags;
@property (nonatomic, strong) NSArray *botCommands;      // command names
@property (nonatomic, copy) NSString *botPrivacyUrl;
@property (nonatomic, strong) NSDictionary *acceptedGiftTypes;
@property (nonatomic, assign) BOOL botHasMediaPreviews;
@property (nonatomic, assign) BOOL botCanBeEdited;
@property (nonatomic, assign) BOOL openedEdit;
/// Whether the bot may change this account's emoji status; nil for a bot that
/// has not had the right while this screen is open.
@property (nonatomic, strong) NSNumber *botEmojiStatusAccess;
/// The bot that made and runs this one.
@property (nonatomic, assign) int64_t managerBotId;
@property (nonatomic, copy) NSString *managerBotName;
@property (nonatomic, assign) NSInteger administratorCount;
@property (nonatomic, assign) NSInteger requestCount;
@property (nonatomic, assign) BOOL birthdayToday;
/// The card's own text, kept so a late answer (the balance, the secret key)
/// rebuilds the rows without a second full-info request.
@property (nonatomic, copy) NSString *bioText;
@property (nonatomic, copy) NSString *birthdayText;
/// The kinds of the rows a tap unfolded: about, bio, note, businessHours.
@property (nonatomic, strong) NSMutableSet *expandedKinds;
/// The business hours in the owner's zone rather than the reader's.
@property (nonatomic, assign) BOOL hoursTheirZone;
@property (nonatomic, strong) UIImage *businessMapImage;
@property (nonatomic, assign) BOOL hasMainWebApp;
@property (nonatomic, strong) NSData *encryptionKeyHash;
/// TGProfileBalanceText, empty until there is something to show.
@property (nonatomic, copy) NSString *balanceText;
@property (nonatomic, strong) NSDictionary *tonRevenue;
@property (nonatomic, strong) NSDictionary *starsRevenue;
@property (nonatomic, copy) NSArray *groupActiveUsernames;
/// activeStoryRowForChat: while this peer has live stories, nil otherwise.
@property (nonatomic, strong) NSDictionary *activeStories;
/// The Gifts and Stories panes' own strips. Zero is everything; another id
/// shows one collection or album out of the lists beside it.
@property (nonatomic, strong) NSArray *giftCollections;
@property (nonatomic, assign) NSInteger giftCollectionId;
@property (nonatomic, strong) NSArray *collectionGifts;
@property (nonatomic, weak) TGGiftPickerViewController *giftPicker;
@property (nonatomic, copy) NSString *collectionNextOffset;
@property (nonatomic, assign) NSInteger storyAlbumId;
@property (nonatomic, strong) NSArray *albumStories;
@property (nonatomic, assign) int64_t emojiStatusId;
@property (nonatomic, strong) UIImage *emojiStatusImage;
/// verificationStatus.bot_verification_icon_custom_emoji_id, decoded.
@property (nonatomic, strong) UIImage *botVerificationImage;
@property (nonatomic, assign) int64_t botVerificationIconId;
@property (nonatomic, strong) NSArray *storyAlbums;
@property (nonatomic, assign) CGFloat mediaTabsOffset;
/// What the tab strip still waits for; nil once it may be drawn.
@property (nonatomic, strong) NSMutableSet *tabsPending;
/// The strip's second copy, under the bar while the first is scrolled away.
@property (nonatomic, strong) TGTabStripRowCell *pinnedTabs;
/// The header's photos while they are open, and what they show.
@property (nonatomic, strong) TGProfilePhotoPager *photoPager;
@property (nonatomic, strong) NSArray *profilePhotos;
@property (nonatomic, assign) NSInteger mediaFilterIndex;
@property (nonatomic, assign) BOOL mediaSelecting;
@property (nonatomic, strong) NSMutableSet *selectedMediaIds;
@property (nonatomic, strong) UIImage *avatarImage;
@property (nonatomic, strong) NSNumber *avatarFileId;
/// Whether the owner allows calls and video calls; the tiles follow these
/// instead of the device's own codec support.
@property (nonatomic, assign) BOOL canCall;
@property (nonatomic, assign) BOOL canVideoCall;
@property (nonatomic, assign) BOOL hasPrivateCalls;
@property (nonatomic, assign) BOOL hasPerChatBackground;
@property (nonatomic, assign) BOOL canSendGift;
@property (nonatomic, assign) NSInteger boostLevel;
@property (nonatomic, assign) NSInteger myBoostCount;
@property (nonatomic, assign) BOOL hasLinkedChat;
@property (nonatomic, assign) BOOL hasLocation;
@property (nonatomic, assign) BOOL canEnablePaidMessages;
@property (nonatomic, assign) BOOL canEnablePaidReaction;
/// The person's personal channel: "chatId", "title", "photoFileId". nil when
/// none is set.
@property (nonatomic, strong) NSDictionary *personalChannel;
/// The bio's entities, so the wrapped row keeps its links and mentions.
@property (nonatomic, strong) NSArray *bioEntities;
@property (nonatomic, strong) NSArray *noteEntities;
/// The active username, kept apart from the rows so the full-info pass can
/// rebuild the card without a second getUser.
@property (nonatomic, copy) NSString *username;
@property (nonatomic, copy) NSArray *activeUsernames;
/// The names among them bought on Fragment; a tap on one tells its sale.
@property (nonatomic, copy) NSArray *collectibleUsernames;
@property (nonatomic, copy) NSString *businessLocation;
@property (nonatomic, strong) NSDictionary *businessInfo;
/// The voice/round note playing from the Voice tab, and which message id.
@property (nonatomic, strong) TGStreamingVoicePlayer *voicePlayer;
@property (nonatomic, assign) int64_t playingVoiceId;

- (void)buildHeader;
- (NSArray *)headerActions;
- (void)openDirectMessages;
- (void)loadDetails;
- (void)reloadTableDebounced;
- (void)doReloadTable;
- (void)rebuildSections;
- (void)showMemberActionsFor:(NSDictionary *)member;
- (void)applyAvatarImageAtPath:(NSString *)path;
- (void)musicStripTapped;
- (void)handleActionKey:(NSString *)action;
- (void)loadSimilarChannelsAvatars;
- (void)openCommunity;
- (void)openDetailKind:(NSString *)kind;
- (void)openChat:(int64_t)chatId title:(NSString *)title message:(int64_t)messageId;
- (void)openMediaRow:(NSInteger)index;
- (void)copyDetailValue:(NSString *)value;
- (void)setMainTabKind:(NSString *)kind;
- (NSInteger)mediaSectionIndex;
- (void)avatarTapped;
- (void)openAvatarPhotos;
- (void)profilePhotosChanged;
- (void)musicPlayerChanged;

/// The description the group profile's details section reads.
@property (nonatomic, copy) NSString *chatDescription;
/// A group's total member count. The member list is capped at what Telegram
/// returned first, so the header cannot count the rows.
@property (nonatomic, assign) NSInteger memberCount;
/// "owner", "admin", "member" or nil while getChatMember is still running.
/// Used for the same gating Group Settings does: only an administrator's
/// menu offers adding people or deleting the group.
@property (nonatomic, copy) NSString *myStatus;
@property (nonatomic, strong) NSDictionary *myRights;
@property (nonatomic, assign) BOOL canManage;
/// The group's public @name from getSupergroup, nil until that read answers.
/// The info card prints https://t.me/<name>; an empty string means "asked,
/// this group has no public name", so the read is not repeated.
@property (nonatomic, copy) NSString *groupUsername;
@property (nonatomic, assign) BOOL canInvite;
@property (nonatomic, assign) BOOL isGroup;
@property (nonatomic, assign) BOOL isChannel;
@property (nonatomic, strong) NSDictionary *chatPermissions;
@property (nonatomic, assign) int64_t linkedChatId;
/// chat.video_chat.group_call_id, 0 while nothing is on.
@property (nonatomic, assign) int32_t videoChatId;
@property (nonatomic, copy) NSString *linkedChatTitle;
/// The invite link the info card and menu copy; kept apart from the rows so
/// a reload can name it without rebuilding the card.
@property (nonatomic, copy) NSString *inviteLink;

- (void)loadOwnRole;
- (void)updateGroupStatus;
- (BOOL)isOwner;
- (BOOL)isOwnProfile;
- (void)editProfileTapped;
- (void)addStoryTapped;
- (void)leaveChatTapped;
- (void)reloadCommunityRow;
- (void)loadCommunityPhotoOrAvatars;
- (void)openChat:(int64_t)chatId title:(NSString *)title message:(int64_t)messageId;

@end

@interface TGProfileViewController (TGProfileScrolling)

- (void)waitForTabs:(NSArray *)keys;
- (void)tabAnswered:(NSString *)key;
- (void)pinTabsAfterReload;
- (void)collapsePhotos;

@end

@interface TGProfileViewController (Actions)

- (void)showMoreMenuFrom:(UIView *)tile;
- (void)runMoreAction:(NSString *)title;
- (void)addMemberTapped;
- (void)messageTapped;
- (void)addToContactsTapped;

@end

@interface TGProfileViewController (Media)

- (NSDictionary *)giftOwnerSenderId;
- (void)loadMedia;
- (void)fetchAllMediaCounts;
- (void)fetchMediaForKind:(NSString *)kind;
- (void)mediaTabSelected:(NSString *)kind;
- (BOOL)showsSavedMessages;
- (void)reloadOwnStories;
- (void)loadVisibleMediaTabIfNeeded;
- (NSArray *)currentMediaTabs;
- (NSString *)selectedMediaKind;
- (BOOL)selectedTabIsGrid;
- (NSArray *)selectedMediaRows;
- (NSArray *)mediaContentRows;
- (void)openMediaGridItemAtIndex:(NSInteger)index kind:(NSString *)kind;
- (void)openStoryAtIndex:(NSInteger)index;
- (void)handleStoryHoldAtIndex:(NSInteger)index;
- (void)loadMoreMediaForCurrentTab;
- (NSString *)linkDomainForMessage:(NSDictionary *)message;
- (void)fetchEmojiStatusImage:(int64_t)emojiId;
- (void)fetchProfileBackgroundEmojiImage:(int64_t)emojiId;
- (void)fetchBotVerificationImage:(int64_t)emojiId;
- (void)fetchCustomEmojiImage:(int64_t)emojiId done:(void (^)(UIImage *image))done;
- (NSArray *)basicDetailsRows;
- (NSArray *)fullDetailsRowsWithBio:(NSString *)bio birthday:(NSString *)birthday;
- (NSArray *)groupDetailsRows;
- (void)loadTopicInfo;
- (BOOL)topicMuted;
- (void)fetchPersonalChannel:(int64_t)chatId;
- (void)checkAndCompositeSimilarChannelsAvatars;
- (void)loadAvatarForChatId:(int64_t)chatId kind:(NSString *)kind;
- (void)downloadMediaImage:(NSNumber *)fileId;

@end

#endif // TGPROFILEVIEWCONTROLLERINTERNAL_H

/// The card's fields that need more than a tap to copy.
@interface TGProfileViewController (TGProfileFields)
- (void)phoneTapped;
- (void)inviteToBotTapped;
- (void)openMainWebApp;
- (void)openEncryptionKey;
- (UIImage *)encryptionKeyPictureWithSide:(CGFloat)side;
- (void)loadEncryptionKey;
- (void)loadBusinessMap;
- (void)loadBalanceWithTon:(BOOL)ton stars:(BOOL)stars;
- (void)loadActiveStories;
- (void)openActiveStories;
- (void)setBotEmojiStatusAccessOn:(BOOL)on;
- (void)setBotAccess:(NSString *)kind on:(BOOL)on;
- (void)openManagerBot;
- (void)openAdministrators;
- (void)openSubscribers;
- (void)openJoinRequests;
- (void)deleteSourceReaction;
- (void)reportSourceReaction;
- (void)emojiStatusTapped;
- (void)openGift:(NSDictionary *)gift;
- (void)refreshPresence;
- (void)loadForumAvatar;
- (void)hiddenStatusTapped;
- (void)presenceChanged:(NSNotification *)note;
- (void)updateBarTitle;
/// The card again from what the profile already knows.
- (void)rebuildDetails;
@end

@interface TGProfileViewController (GiftCollections)
- (BOOL)managesGifts;
- (void)showGroup:(NSInteger)groupId ofKind:(NSString *)kind;
- (NSDictionary *)giftTileForItem:(NSDictionary *)tile;
- (void)loadGiftCollections;
- (void)createGiftCollectionWithGift:(NSDictionary *)gift;
- (void)addGiftsToCollection:(NSInteger)collectionId;
- (void)giftCollectionHeld:(NSInteger)collectionId;
- (void)giftHeld:(NSDictionary *)gift;
@end
