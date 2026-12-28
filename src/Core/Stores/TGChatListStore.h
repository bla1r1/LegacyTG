//
// TGChatListStore.h - the chat list's data and its row facts.
//
// Views ask this store for the chats, folders, archive and the M24 preview
// facts (kind, thumbnail file, reaction/poll/folder badge). The client caches
// stay behind it.
//
#import <Foundation/Foundation.h>
#import "TGClientTypes.h"
#import "TGClientNotifications.h"

/// Posted when the list, the archive, the folders or the unread total changed.
extern NSString *const TGChatListStoreChangedNotification;
/// userInfo[TGChatListStoreArchiveKey] is @YES when it was the archive list
/// that changed; absent for the main list.
extern NSString *const TGChatListStoreArchiveKey;
/// The connection state moved. userInfo: TGChatListStoreStateKey (NSNumber,
/// TGConnectionState) and TGChatListStoreTextKey (the line to show, or @"").
extern NSString *const TGChatListStoreConnectionChangedNotification;
extern NSString *const TGChatListStoreStateKey;
extern NSString *const TGChatListStoreTextKey;

/// Posted on the main queue when a preview thumbnail finished downloading.
/// userInfo "fileId" is the NSNumber that was asked for.
extern NSString *const TGChatListPreviewImageLoadedNotification;

@interface TGChatListStore : NSObject

+ (instancetype)shared;

/// The account slot the snapshot file is named after.
+ (NSInteger)activeAccountSlot;

@property (nonatomic, readonly) NSArray *chats;
@property (nonatomic, readonly) NSArray *archivedChats;
@property (nonatomic, readonly) NSArray *folders;
/// How many folders stand before All Chats; a Premium account can move it.
@property (nonatomic, readonly) NSInteger mainListPosition;
@property (nonatomic, readonly) BOOL folderTagsEnabled;
@property (nonatomic, readonly) NSUInteger chatsCached;
@property (nonatomic, readonly) int64_t savedMessagesChatId;
@property (nonatomic, readonly) NSDictionary *me;
@property (nonatomic, readonly) NSInteger unreadTotal;
/// TDLib's suggested actions as {title, action} rows; the list's notice comes
/// from these. Changes post TGSuggestedActionsChangedNotification.
@property (nonatomic, readonly) NSArray *suggestedActions;
/// Where Telegram suggests topping up for expiring subscriptions, asks how many
/// Stars are missing; the row then carries "missingStars" and "subscription".
- (void)countMissingStars;
/// The notice's close button: hideSuggestedAction.
- (void)hideSuggestedAction:(NSDictionary *)action;

/// The screen's handlers. The store owns the client's single callback slots
/// and calls these from them, so two list screens cannot overwrite each other.
/// One slot each, kept for the host tests. The Archive is a second chat list
/// screen: it took these slots and the main list stopped updating once it
/// had been opened. Screens observe the notifications above.
@property (nonatomic, copy) void (^onChatsChanged)(void);
@property (nonatomic, copy) void (^onArchiveChanged)(void);
@property (nonatomic, copy) void (^onConnectionState)(TGConnectionState state, NSString *text);

- (void)loadChats;
- (void)chatsInFolder:(NSInteger)folderId completion:(void (^)(NSArray *chats))completion;
- (BOOL)chatIsSavedMessages:(int64_t)chatId;
- (NSString *)titleForChat:(int64_t)chatId;

#pragma mark - chat actions

- (void)setPinnedChatIds:(NSArray *)chatIds;
- (void)setChat:(int64_t)chatId pinned:(BOOL)pinned;
- (void)setChat:(int64_t)chatId muted:(BOOL)muted;
- (void)setChat:(int64_t)chatId archived:(BOOL)archived;
- (void)setChat:(int64_t)chatId markedUnread:(BOOL)unread;
- (void)markChatAsNotSpam:(int64_t)chatId completion:(void (^)(BOOL ok))completion;
- (void)deleteChat:(int64_t)chatId;
- (void)deleteChatForEveryone:(int64_t)chatId completion:(void (^)(NSString *error))completion;
- (void)createSupergroupNamed:(NSString *)title description:(NSString *)description
					isChannel:(BOOL)isChannel completion:(void (^)(int64_t chatId))completion;
- (void)reorderFoldersToLocalIds:(NSArray *)order mainListAt:(NSInteger)mainIndex;
- (void)markRead:(NSArray *)messageIds inChat:(int64_t)chatId;

/// The in-chat search from the list's pull-down; the store is the seam the
/// list uses for it too.
- (void)searchMessages:(NSString *)query completion:(void (^)(NSArray *messages))completion;

#pragma mark - stories

- (void)activeStoryRowsForList:(NSString *)list completion:(void (^)(NSArray *rows))completion;
- (void)setActiveStoriesList:(NSString *)list forChat:(int64_t)chatId
				  completion:(void (^)(BOOL ok, NSString *error))completion;

#pragma mark - M24 row facts

- (NSString *)previewKindForChat:(NSDictionary *)chat;
- (NSNumber *)previewFileIdForChat:(NSDictionary *)chat;
/// Folder names + reaction summary + poll count, one compact trailing badge.
- (NSString *)trailingBadgeForChat:(NSDictionary *)chat;
- (NSString *)folderTagForChat:(NSDictionary *)chat;
- (NSInteger)unreadReactionsForChat:(NSDictionary *)chat;
- (NSInteger)unreadPollVotesForChat:(NSDictionary *)chat;
/// 1..99, then "99+"; empty for zero.
- (NSString *)compactBadgeTextForCount:(NSInteger)count;

/// A preview thumbnail already decoded, or nil until it lands.
- (id)cachedPreviewImageForFileId:(NSNumber *)fileId;
/// Ask for one; the image notification follows on the main queue.
- (void)loadPreviewImageForFileId:(NSNumber *)fileId;

/// Drops decoded in-memory preview thumbnails to reduce RAM footprint in background.
- (void)clearMemoryCaches;

/// Pauses TDLib update dispatching to the main queue during scrolling.
- (void)setUpdatesHeld:(BOOL)held;

/// Per-chat background object from TDLib (`chat.background`), or nil when the
/// chat uses the account default wallpaper.
/// The chat's own wallpaper, else the one of the theme set for the chat.
- (NSDictionary *)chatBackgroundForChat:(int64_t)chatId dark:(BOOL)dark;

#pragma mark - newsfeed (TDLib 1.8.73)

- (void)newsfeedFromPosition:(NSDictionary *)position
            fromReadPosition:(BOOL)fromRead
                      offset:(int32_t)offset
                       limit:(int32_t)limit
                  completion:(void (^)(NSArray *messages, NSString *error))completion;
- (void)readNewsfeedAtPosition:(NSDictionary *)position
                    completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)recommendedNewsfeedWithLimit:(int32_t)limit
                             refresh:(BOOL)refresh
                          completion:(void (^)(NSArray *messages, NSString *error))completion;
- (void)searchRecommendedNewsfeed:(NSString *)query
                            limit:(int32_t)limit
                       completion:(void (^)(NSArray *messages, NSString *error))completion;
- (void)newsfeedInterestCategoriesWithCompletion:(void (^)(NSArray *categories, NSArray *selectedIds, NSString *error))completion;
- (void)setNewsfeedInterestCategoryIds:(NSArray *)categoryIds
                            completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)setNewsfeedMessageInterest:(BOOL)interesting
                            chatId:(int64_t)chatId
                         messageId:(int64_t)messageId
                        completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)sendNewsfeedEvent:(NSString *)actionType
                   chatId:(int64_t)chatId
                messageId:(int64_t)messageId
               durationMs:(int32_t)durationMs
               completion:(void (^)(BOOL ok))completion;
- (void)setChat:(int64_t)chatId hiddenFromChatLists:(BOOL)hidden
     completion:(void (^)(BOOL ok, NSString *error))completion;

/// The account's News settings, keys as in TGNewsfeedSettingsFromTD; nil until
/// TDLib has sent them. The setters below change them at once, tell with
/// TGNewsfeedChangedNotification and go back when the server refuses.
- (NSDictionary *)newsfeedSettings;
/// What the Added tab reads. No folder: every channel.
- (void)setNewsfeedFolderIds:(NSArray *)folderIds
			 excludeArchived:(BOOL)excludeArchived
				  completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)setNewsfeedForYouSelected:(BOOL)selected
					   completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)setNewsfeedExpanded:(BOOL)expanded
				 completion:(void (^)(BOOL ok, NSString *error))completion;
/// For You in another language; an empty code turns it off.
- (void)setNewsfeedTranslateTo:(NSString *)languageCode
				doNotTranslate:(NSArray *)languageCodes
					completion:(void (^)(BOOL ok, NSString *error))completion;
/// Channels hidden from For You, 50 at a time; `next` is empty on the last page.
- (void)newsfeedHiddenChatsFromOffset:(NSString *)offset
						   completion:(void (^)(NSArray *chatIds, NSString *next, NSString *error))completion;
- (void)setNewsfeedChat:(int64_t)chatId hidden:(BOOL)hidden
			 completion:(void (^)(BOOL ok, NSString *error))completion;
/// One batch of TGNewsfeedTranslationBatches. The texts come by
/// TGNewsfeedMessageKey; a post that was not translated is not among them.
- (void)translateNewsfeedMessages:(NSArray *)messages
							   to:(NSString *)languageCode
					   completion:(void (^)(NSDictionary *texts))completion;

@end
