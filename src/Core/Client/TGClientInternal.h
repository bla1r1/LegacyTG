#import "TGClient.h"
#import "TGNativeBridge.h"
#import "TGUpdateBatcher.hpp"
#import "TGImageLruCache.h"

/// Raw TDLib user records held in memory. 1000 is far more than any screen
/// shows and still a hard ceiling - see the 16 MB cache budget in CLAUDE.md.
#define TGRawUserCacheCap 1000
#import <UIKit/UIKit.h>


#ifdef __cplusplus
extern "C" {
#endif

/// A TDLib sticker in the shape the panel uses; nil without a file.
NSDictionary *TGStickerInfo(NSDictionary *sticker);

/// One profileAudio object flattened for a row: "fileId", "title",
/// "performer", "duration", "fileName", "mimeType", "albumCoverId". Nil when
/// the object names no audio file. Shared by the profile list and the header
/// strip so both draw the same shape from `first_profile_audio`.
NSDictionary *TGProfileAudioRow(NSDictionary *audio);

/// The birthday a profile row shows, or nil for none. "Birthday today" when
/// `now` lands on the day and month, otherwise "March 5" or, with a year,
/// "March 5, 1990 (34 years old)". `now` is a parameter so a host test can
/// pin today instead of depending on the wall clock.
NSString *TGProfileBirthdayText(NSInteger day, NSInteger month, NSInteger year, NSDate *now);
BOOL TGProfileBirthdayIsToday(NSInteger day, NSInteger month, NSDate *now);

/// The first active username of a raw TDLib user, or nil. TDLib sends an
/// empty active_usernames array for an account with no username, so a bare
/// `[0]` subscript raises and must never be written at a call site.
NSString *TGFirstUsername(NSDictionary *user);

/// Appends one search page to an existing list, dropping a message id that is
/// already there. TDLib starts a search at the message named in
/// from_message_id, so the last row of the current page comes back first.
NSArray *TGMediaPageAppending(NSArray *existing, NSArray *more);

#ifdef __cplusplus
}
#endif

/// The MessageTopic a chat view's threadId names: a Saved Messages topic, a
/// forum topic or a message thread; NSNull for the whole chat. Requests take
/// it as topic_id - TDLib drops a message_thread_id key.
FOUNDATION_EXPORT id TGMessageTopicForThread(TGClient *client, int64_t chatId, int64_t threadId);
/// draftMessage with draftMessageContentText, as setChatDraftMessage takes it.
FOUNDATION_EXPORT NSDictionary *TGDraftMessageObject(NSString *text, int64_t replyToId);
/// The text of a draftMessage's draftMessageContentText; "" otherwise.
FOUNDATION_EXPORT NSString *TGDraftMessageText(NSDictionary *draftMessage);
/// Its inputSuggestedPostInfo; nil when the draft offers nothing.
FOUNDATION_EXPORT NSDictionary *TGDraftMessageOffer(NSDictionary *draftMessage);

@interface TGClient ()
/// td_json_client_execute, for the handful of td_api functions that answer
/// without a round trip. Null when the dylib is missing the symbol, which
/// every caller has to survive.
/// The terms Telegram sent with the registration state, kept for the screen
/// that has to show them before an account is made.
@property (nonatomic, copy) NSString *registrationTermsText;
@property (nonatomic, assign) TGAuthState authState;
@property (nonatomic, assign) NSTimeInterval readyAt;
/// The database opened only with the empty key: an install from before
/// encryption was the default. Re-keyed once the account is ready.
@property (nonatomic, assign) BOOL databaseOpenedWithoutKey;
@property (nonatomic, readonly) BOOL running;
/// The background close: asked for, finished, and a return that came first.
@property (nonatomic, assign) BOOL pausing;
@property (nonatomic, assign) BOOL paused;
@property (nonatomic, assign) BOOL resumeWanted;
@property (nonatomic, copy)   void (^pauseDone)(void);
- (void)clientClosed;
@property (nonatomic, copy)   NSString *pendingPhoneNumber;
/// Tells the chat list (onChatsChanged) and every other listener
/// (TGChatsChangedNotification). Main thread.
- (void)chatsChanged;
@property (nonatomic, strong) NSMutableDictionary *chatsById;   // id -> mutable info
@property (nonatomic, strong) NSMutableDictionary *usersById;   // id -> display name
/// Bounded at TGRawUserCacheCap: every user the session has ever seen used
/// to stay here, and a busy account meets tens of thousands of them.
@property (nonatomic, strong) TGObjectLruCache *rawUsersById; // id -> raw user dict
@property (nonatomic, strong) NSMutableDictionary *userPhotosById; // id -> photo file id
@property (nonatomic, strong) NSMutableDictionary *forumSupergroups;
@property (nonatomic, strong) NSArray *archivedChats;
@property (nonatomic, strong) NSMutableDictionary *savedTopicsById; // topic id -> row
/// The reaction Telegram names as the default, when updateDefaultReactionType
/// has said; the picker leads with it.
@property (nonatomic, copy) NSString *reactionDefaultEmoji;
/// The emoji keyboard's dice, when updateDiceEmojis has said; a lone one of
/// these sends as a dice instead of text.
@property (nonatomic, copy) NSArray *diceEmojis;
/// The whole reactionNotificationSettings record Telegram last sent. The
/// public surface reads it; the setter rebuilds it so one switch does not
/// clear the sources this screen does not show.
@property (nonatomic, copy) NSDictionary *reactionNotificationSettingsValue;
@property (nonatomic, strong) NSMutableDictionary *scopeMuteByType;
/// Free voice transcriptions left this week (updateSpeechRecognitionTrial);
/// nil until TDLib says.
@property (nonatomic, strong) NSNumber *speechTrialLeftValue;
@property (nonatomic, assign) NSInteger speechTrialWeekly;
@property (nonatomic, assign) NSTimeInterval speechTrialResetDate;
/// TDLib's local notification groups, as updateActiveNotifications and the
/// two incremental updates shape them. Each group keeps its notifications
/// sorted by id; the Active Notifications screen draws this and only asks the
/// server again on first open or after its own removal.
@property (nonatomic, copy) NSArray *activeNotificationGroupRows;
/// updateHavePendingNotifications: TDLib is still fetching or delaying
/// notifications, so the list is incomplete and the screen shows a spinner.
@property (nonatomic, assign) BOOL haveDelayedNotifications;
@property (nonatomic, assign) BOOL haveUnreceivedNotifications;
/// The last autosaveSettings scope update, keyed by "private", "groups" and
/// "channels". Exceptions are not carried by updateAutosaveSettings; the
/// screen re-reads getAutosaveSettings for those.
@property (nonatomic, strong) NSMutableDictionary *autosaveSettingsByScope;
/// The last strings updateLanguagePackStrings carried for each pack. A later
/// update may be partial, so this is the last change, not a complete pack.
@property (nonatomic, copy) NSDictionary *languagePackStringsByPack;
/// The GIF provider and the emoji it suggests, from
/// updateAnimationSearchParameters. "gif" is the bot every client ships with.
@property (nonatomic, copy) NSString *gifSearchProvider;
@property (nonatomic, strong) NSArray *gifSearchEmojis;
@property (nonatomic, strong) NSArray *folders;
@property (nonatomic, assign) NSInteger mainListPosition;
@property (nonatomic, assign) BOOL folderTagsEnabled;
@property (nonatomic, strong) NSDictionary *archiveSettings;
@property (nonatomic, strong) NSArray *chats;
@property (nonatomic, assign) BOOL batchingUpdates;
@property (nonatomic, assign) BOOL chatsNeedRebuild;
@property (nonatomic, readonly) TGUpdateCoalescer *updateCoalescer;
@property (nonatomic, readonly) NSMutableArray *outbox;
@property (nonatomic, readonly) NSMutableDictionary *pendingRequests;
/// Wakes the idle receive thread as soon as there is something to send.
@property (nonatomic, assign) NSUInteger chatsAtLastLoad;
@property (nonatomic, assign) BOOL chatListComplete;
@property (nonatomic, assign) NSUInteger loadChatsAttempts;
@property (nonatomic, strong) NSDictionary *me;
/// Accent ids Telegram says this account may pick. 0-6 are guaranteed by the
/// schema and fill in until updateAccentColors arrives; the profile list has
/// the same rule.
@property (nonatomic, strong) NSArray *accentColorIds;
@property (nonatomic, strong) NSArray *profileAccentColorIds;
/// The full accentColor / profileAccentColor records (id plus the light/dark
/// RGB arrays) behind those ids, so a swatch can be drawn from the server's
/// colours instead of a name list.
@property (nonatomic, strong) NSArray *accentColors;
@property (nonatomic, strong) NSArray *profileAccentColors;
/// Saved Messages tag labels of the whole chat, by TGSavedTagKey.
@property (nonatomic, strong) NSDictionary *savedTagLabels;
/// Contacts with a birthday nearby, from updateContactCloseBirthdays. The
/// privacy page shows the count and hideContactCloseBirthdays empties it.
@property (nonatomic, strong) NSArray *contactCloseBirthdays;
/// Telegram's own account facts, kept whole rather than reduced to the one
/// line each Settings row shows: the sheet behind the row reads the reason,
/// the dates and the action the update named. Nil until that update arrives.
@property (nonatomic, copy) NSDictionary *freezeStateValue;
@property (nonatomic, copy) NSDictionary *ageVerificationParametersValue;
@property (nonatomic, copy) NSDictionary *recaptchaVerificationRequestValue;
/// Subscriptions are per user; the signed-in account is the one the Privacy
/// page draws, but the update names whoever it is about.
@property (nonatomic, strong) NSMutableDictionary *userSubscriptionsById;
/// The two effect lists from updateAvailableMessageEffects. The effect sheet
/// reads them live, so a list that changes while the menu is open is the one
/// the next hold shows.
@property (nonatomic, strong) NSArray *reactionMessageEffectIds;
@property (nonatomic, strong) NSArray *stickerMessageEffectIds;
/// The default background record (for_dark_theme plus the background object)
/// and the emoji chat themes, both read by Appearance.
@property (nonatomic, copy) NSDictionary *defaultBackgroundValue;
@property (nonatomic, strong) NSArray *emojiChatThemesValue;
/// The last draft stop and the last auto-published video, kept so a screen
/// that opens after the notification can still say what happened.
@property (nonatomic, copy) NSDictionary *stoppedMessageDraftValue;
@property (nonatomic, copy) NSDictionary *publishedVideoValue;
/// Voice and round notes being sent, by pending message id: the file being
/// uploaded, the last fraction, and the blocks waiting to hear about it.
@property (nonatomic, strong) NSMutableDictionary *noteSendWaiters;
- (void)noteUploadProgress:(NSInteger)fileId fraction:(float)fraction;
- (void)noteSendFinished:(int64_t)messageId sent:(BOOL)sent;
/// The story strip's chat counts per list, and the stealth window Telegram
/// last reported. The stories menu reads both from the client.
@property (nonatomic, assign) NSInteger storyMainListChatCount;
@property (nonatomic, assign) NSInteger storyArchiveListChatCount;
@property (nonatomic, copy) NSDictionary *storyStealthModeValue;
/// Star facts that only arrive as updates: the account's own balance, one
/// chat's revenue amount and one owner's revenue status. The revenue screens
/// ask for the same numbers, so each keeps its own notification.
@property (nonatomic, assign) int64_t ownedStarCountValue;
@property (nonatomic, strong) NSMutableDictionary *chatRevenueAmountByChat;
@property (nonatomic, strong) NSMutableDictionary *starRevenueStatusByOwner;
@property (nonatomic, strong) NSArray *attachmentMenuBotsValue;
@property (nonatomic, assign) int64_t fileDownloadsTotalSizeValue;
@property (nonatomic, strong) NSArray *allowedBotUsernameSuffixesValue;
@property (nonatomic, strong) NSDictionary *defaultPaidReactionTypeValue;
@property (nonatomic, strong) NSArray *activeGiftAuctionsValue;
/// Text composition styles arrive whole in updateTextCompositionStyles and
/// change only through the seven calls in TGClient+TextStyles. The manager
/// and the composer read this one list.
@property (nonatomic, strong) NSArray *textCompositionStylesValue;
/// updateNewsfeedSettings, flattened by TGNewsfeedSettingsFromTD. TDLib sends
/// it at sign-in and on each change and has no request that reads it again.
@property (nonatomic, copy) NSDictionary *newsfeedSettingsValue;
/// DM topics per chat and per topic id. loadDirectMessagesChatTopics answers
/// only OK; the rows stream in through updateDirectMessagesChatTopic.
@property (nonatomic, strong) NSMutableDictionary *directMessagesTopicsByChat;
/// The last stake dice state. The state hash expires, so the panel reads the
/// latest one before it offers a roll.
@property (nonatomic, copy) NSDictionary *stakeDiceStateValue;
/// updateActiveNotifications and its two incremental shapes, flattened for
/// the Active Notifications page. It is the only copy: TDLib has no request
/// that re-reads it.
@property (nonatomic, strong) NSArray *activeNotificationGroupsValue;
/// Communities, quick replies and suggested actions arrive as updates with
/// no listing request behind them; the Communities, QuickReplies and
/// SuggestedPosts categories fill these and the screens
/// read them. The order arrays keep Telegram's order, which a dictionary
/// cannot.
@property (nonatomic, strong) NSMutableDictionary *communitiesById;
@property (nonatomic, strong) NSMutableArray *communityOrder;
@property (nonatomic, strong) NSMutableDictionary *communityFullInfoById;
@property (nonatomic, strong) NSMutableDictionary *quickReplyShortcutsById;
@property (nonatomic, strong) NSMutableArray *quickReplyShortcutOrder;
@property (nonatomic, strong) NSMutableDictionary *quickReplyMessagesByShortcut;
/// The last SuggestedAction rows, merged from updateSuggestedActions.
@property (nonatomic, copy) NSArray *suggestedActionsValue;
/// The checklist a message read last returned, keyed by message id. A write
/// drops its entry so the editor asks again rather than drawing a stale box.
@property (nonatomic, strong) NSMutableDictionary *checklistCache;
@property (nonatomic, assign) TGConnectionState connectionState;
@property (nonatomic, strong) NSDictionary *codeInfo;
@property (nonatomic, strong) NSDictionary *loginPasswordInfo;
@property (nonatomic, strong) NSDictionary *emailCodeInfo;
@property (nonatomic, strong) NSDictionary *paidSignIn;
/// The join request a guard bot's Mini App is open for.
@property (nonatomic, assign) int64_t guardQueryId;
@property (nonatomic, copy)   NSString *qrCodeLink;

// Internal methods shared across categories
- (void)request:(NSDictionary *)request completion:(void (^)(NSDictionary *))completion;
- (void)handleUpdate:(NSDictionary *)obj;
- (void)handleNativeEvent:(int32_t)typeId requestId:(uint64_t)requestId data:(const void *)data;
- (void)handleAuthState:(NSDictionary *)state;
- (void)handleNativeAuthState:(const TGNative_AuthorizationState *)state;
- (void)applyRuntimeOptions;
- (void)sendTdlibParameters;
- (void)flushPendingPhoneNumber;
// The download waiter table lives in C++ behind its own mutex (see
// TGDownloadStore.mm); these are the only ways in.
/// The preliminary-upload/generation records keyed by original path. Cleared
/// on an account switch: the file ids they track belong to the old client.
/// A TDLib generation request. The file-generation flow lives in +Files,
/// because the reply is sent with writeGeneratedFilePart and the pending
/// request is the record it finishes.
/// Upload progress on a file this client is generating; forwarded to the
/// pending generation's progress block.

// The download watchdog timeout, 45 s in production; the host tests shrink
// it so the timer fires inside a test runtime.
extern double TGFileWaiterTimeoutSeconds;
FOUNDATION_EXPORT NSString *const TGFileDownloadedNotification;
FOUNDATION_EXPORT NSString *const TGFileGenerationUpdateNotification;
FOUNDATION_EXPORT NSString *const TGCallUpdateNotification;
- (void)cacheProfilePhoto:(NSDictionary *)user;
- (void)mergeChat:(NSDictionary *)chat;
- (void)applyChatUpdate:(NSDictionary *)update;
- (void)rebuildChats;
- (void)applyHavePendingNotificationsUpdate:(NSDictionary *)update;
/// updateAutosaveSettings carries one scope, never the exception list; the
/// page re-reads the whole record. Kept in TGClient+Account where the
/// getAutosaveSettings flattening lives.
- (void)applyAutosaveSettingsUpdate:(NSDictionary *)update;
/// updateLanguagePackStrings carries the strings that changed, not a whole
/// pack. Kept in TGClient+Language beside getLanguagePackStrings.
- (void)applyLanguagePackStringsUpdate:(NSDictionary *)update;
/// A channel direct messages topic arrived or moved. Kept beside the list
/// call in TGClient+DirectMessages so the row shape and the update agree.
- (void)applyDirectMessagesChatTopic:(NSDictionary *)topic;
/// updateTextCompositionStyles carries the whole list; replacing it is the
/// only merge Telegram defines.
- (void)applyTextCompositionStylesUpdate:(NSDictionary *)update;
/// updateStakeDiceState carries the state a roll must quote.
- (void)applyStakeDiceStateUpdate:(NSDictionary *)update;
/// The communities, quick replies and suggested actions have no list request.
/// The Communities, QuickReplies and SuggestedPosts categories own the
/// caches these fill.
- (void)applyCommunityUpdate:(NSDictionary *)update;
- (void)applyCommunityFullInfoUpdate:(NSDictionary *)update;
- (void)applyQuickReplyShortcutUpdate:(NSDictionary *)update;
- (void)applyQuickReplyShortcutDeleted:(NSDictionary *)update;
- (void)applyQuickReplyShortcutsUpdate:(NSDictionary *)update;
- (void)applyQuickReplyShortcutMessagesUpdate:(NSDictionary *)update;
- (void)applySuggestedActionsUpdate:(NSDictionary *)update;
/// updateChatActiveStories: the strip row for one chat. Kept in
/// TGClient+StoriesFeed beside the per-chat read it replaces.
- (void)applyChatActiveStoriesUpdate:(NSDictionary *)update;
/// The story updates: one story changed or went away, a post finished, the
/// strip count moved, and the stealth window changed. Kept in
/// TGClient+StoriesFeed so the row and viewer notifications use one shape.
- (void)applyStoryUpdate:(NSDictionary *)update;
- (void)applyStoryDeletedUpdate:(NSDictionary *)update;
- (void)applyStoryPostUpdate:(NSDictionary *)update;
- (void)applyStoryListChatCountUpdate:(NSDictionary *)update;
- (void)applyStoryStealthModeUpdate:(NSDictionary *)update;
/// Star balances and revenue. Kept in TGClient+Revenue beside the requests
/// the Stars screen already makes for the same numbers.
- (void)applyOwnedStarCountUpdate:(NSDictionary *)update;
- (void)applyChatRevenueAmountUpdate:(NSDictionary *)update;
- (void)applyStarRevenueStatusUpdate:(NSDictionary *)update;
/// One field on one chat row changed, so the list is stale but nothing is
/// waiting on it this instant. Updates that arrive in floods - a typing
/// storm, the presence burst at login, a forum flag landing on twenty chats
/// at once - go through here instead of rebuilding per event.
- (void)markChatRowDirty:(int64_t)chatId;
- (NSString *)previewForLastMessage:(NSDictionary *)last inChat:(NSMutableDictionary *)info;
- (void)handleInAppNotificationForNewMessage:(NSDictionary *)m;

@end

/// The local notification list's three update shapes, in one place because
/// they all end by posting the same notification. A category rather than the
/// class extension, because the implementation lives in TGClient+Notifications.
@interface TGClient (NotificationsInternal)
- (void)applyActiveNotificationUpdate:(NSDictionary *)update;
@end

#ifdef __cplusplus
extern "C" {
#endif

// Common helpers shared between TGClient and categories
NSDictionary *TGFlattenMessage(NSDictionary *m);
NSDictionary *TGFlattenStory(NSDictionary *story);
NSDictionary *TGBotPreviewItem(NSDictionary *preview);
NSNumber *TGPlayableVideoFileId(NSDictionary *video, NSArray *alternatives, int maxSide,
								NSNumber **fallback);
/// Vintage's software decoder: 720 pixels on the long side, square frames
/// included. Takes the largest H.264 copy inside that, or the original.
/// `width`/`height` receive the chosen file's size.
NSNumber *TGPlayableVideoFileIdVintage(NSDictionary *video, NSArray *alternatives,
									   NSNumber **fallback, int *width, int *height);
NSDictionary *TGFlattenReplyMarkup(NSDictionary *markup);
/// The keyboard a bot left on a chat, from the message that carries it, with
/// that message's id as "messageId": a key's answer and a forced reply go to it.
NSDictionary *TGChatKeyboardOfMessage(NSDictionary *message);
/// Why a failed send cannot just be retried: "stars" (the chat's price went
/// up, the retry has to pay it), "sender" (only another identity may send
/// it), or empty when resendMessages will do.
NSString *TGFailedSendBlocker(NSDictionary *sendingState);
/// A chat's action bar as the chat row carries it: actionBarKind,
/// actionBarCanUnarchive, a join request's actionBarText and
/// actionBarRequestDate, and the new contact's actionBarAccount
/// (registrationMonth/Year, country, nameChanged, photoChanged).
NSDictionary *TGActionBarFields(NSDictionary *bar);
/// chat.business_bot_manage_bar as the chat row's "businessBot": botId,
/// paused, canReply, manageUrl. Empty when no bot manages the chat.
NSDictionary *TGBusinessBotBarFields(NSDictionary *bar);
NSString *TGMessagePreview(NSDictionary *message);
NSString *TGKnownMessagePreview(NSDictionary *message);
NSString *TGServicePreview(NSDictionary *message);
NSArray *TGPreviewCustomEmoji(NSString *previewText, NSString *messageText, NSArray *entities);
NSString *TGRichMessageText(NSDictionary *content);
NSString *TGPhraseFromTypeName(NSString *ctype);
NSString *TGReactionSummary(NSDictionary *m);

/// Unwraps whatever nesting a title arrived in - a plain string, a
/// chatFolderName, a formattedText - down to the string. nil when there is
/// none. Shared because the folder writing half builds these back up.
NSString *TGPlainTitle(id value);

/// stickerSetInfo entries down to "id", "title" and "cover".
NSArray *TGFlattenStickerSets(NSArray *sets);

/// A formattedText for `text`, with Bold, Italic, Code and the rest read out
/// of the markup the user typed. Falls back to the text as written when the
/// parse is unavailable or the markup does not pair up.
NSDictionary *TGFormattedText(NSString *text);

/// The emoji of your own reaction on a message, or nil.
NSString *TGMyReactionEmoji(NSDictionary *m);
int64_t TGOrderInList(NSArray *positions, NSString *listType);
BOOL TGPinnedInMain(NSArray *positions);
int64_t TGMainListOrder(NSArray *positions);
int64_t TGArchiveOrder(NSArray *positions);

#ifdef __cplusplus
}
#endif
