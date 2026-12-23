//
// TGProfileStore.h - the Profile feature's store surface.
//
#import <Foundation/Foundation.h>
#import "TGClientTypes.h"
#import "TGClientNotifications.h"
#import "TGDownloadPriority.h"

/// The account's photo list changed here (a photo deleted or made the main
/// one): the grid and the profile pager re-read it. No payload.
extern NSString *const TGProfilePhotosChangedNotification;

@interface TGProfileStore : NSObject

- (void)closeFriendsWithCompletion:(void (^)(NSArray *userIds))completion;
- (void)setCloseFriends:(NSArray *)userIds completion:(void (^)(BOOL ok, NSString *error))completion;

+ (instancetype)shared;

@property (nonatomic, readonly) NSDictionary *me;
@property (nonatomic, readonly) NSArray *communities;
@property (nonatomic, readonly) TGConnectionState connectionState;

- (id)accentColourForId:(NSInteger)colourId profile:(BOOL)profile;
/// Every colour of the palette entry, as official's swatch draws it: one to
/// three for a name colour, the profile's palette colours for a profile one.
/// Empty when the id is unknown.
- (NSArray *)accentColoursForId:(NSInteger)colourId profile:(BOOL)profile;

/// What official paints behind a profile header, off a user or chat record:
/// topColour, bottomColour, symbolColour (UIColor) and emojiId (NSNumber). A
/// key is absent when the peer has no such thing. A gift worn as the status
/// decides everything on its own; the chosen profile colour comes second.
- (NSDictionary *)profileCoverForRecord:(NSDictionary *)record dark:(BOOL)dark;

/// getUpgradedGift in the shape a received gift has, for the gift screen: the
/// name is the one a gift worn as the emoji status carries. Nil when unknown.
- (void)giftNamed:(NSString *)name completion:(void (^)(NSDictionary *gift))completion;

/// Whether the channel whose gifts were read last tells its owner of new ones.
@property (nonatomic, assign) BOOL giftNotifications;
/// The gifts in one of the owner's collections; giftsForOwner:offset: is all.
- (void)giftsForOwner:(NSDictionary *)ownerId
		 inCollection:(NSInteger)collectionId
			   offset:(NSString *)offset
		   completion:(void (^)(NSArray *gifts, NSString *nextOffset, NSInteger totalCount))completion;

/// User records of the bots Telegram finds similar to this one.
- (void)similarBotsForBot:(int64_t)botId completion:(void (^)(NSArray *users))completion;
- (void)openSimilarBot:(int64_t)openedBotId fromBot:(int64_t)botId;

/// A story's track ("fileId", "title", "performer", "duration") goes on the
/// own profile, or to Saved Messages.
- (void)saveStoryMusic:(NSDictionary *)music toProfile:(BOOL)toProfile
			completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)addProfileAudioAtPath:(NSString *)path
                        title:(NSString *)title
                    performer:(NSString *)performer
                     duration:(NSInteger)duration
                   completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)archivedStoriesForChat:(int64_t)chatId
					completion:(void (^)(NSArray *))completion;

- (NSArray *)availableAccentColorIds;

- (NSArray *)availableProfileAccentColorIds;

- (void)bioLengthMaxWithCompletion:(void (^)(NSInteger maxLength))completion;

- (NSDictionary *)cachedCommunityFullInfo:(int64_t)communityId;

/// The Stars a message to this user costs (canSendMessageToUserResult
/// UserHasPaidMessages); 0 when it is free or the answer is anything else.
- (void)paidMessageStarsForUser:(int64_t)userId completion:(void (^)(int64_t stars))completion;
/// Both answers at once: the price, and whether only Premium accounts may
/// start a chat with this user. Asked only when the user record hints at
/// either (restricts_new_chats, paid_message_star_count).
- (void)messagingStateForUser:(int64_t)userId
				   completion:(void (^)(int64_t stars, BOOL premiumOnly))completion;
- (void)canSendMessageToUser:(int64_t)userId
				  completion:(void (^)(NSString *result))completion;

- (BOOL)chatIsSavedMessages:(int64_t)chatId;

- (void)chatMember:(int64_t)userId
			 inChat:(int64_t)chatId
		completion:(void (^)(NSDictionary *member))completion;

- (void)chatProfile:(int64_t)chatId completion:(void (^)(NSDictionary *info))completion;

- (void)chatRecordForChat:(int64_t)chatId
			   completion:(void (^)(NSDictionary *chat))completion;

- (void)chatWithViewAsTopics:(int64_t)chatId
				  completion:(void (^)(BOOL viewAsTopics))completion;

- (void)clearHistoryInChat:(int64_t)chatId;

/// How this person's QR card is dressed; nil for the plain one. "top",
/// "bottom", "symbol", "text" are UIColors, "emojis" the pattern - NSString for
/// a plain emoji, NSNumber for a custom one - and "tinted" says it is drawn in
/// the symbol colour, as a collectible's own pattern is.
- (void)qrThemeOfUser:(int64_t)userId completion:(void (^)(NSDictionary *theme))completion;
- (void)clearProfileShareThemeForChat:(int64_t)chatId
						   completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)clearRecentEmojiStatusesWithCompletion:(void (^)(BOOL ok, NSString *error))completion;

- (void)communityFullInfo:(int64_t)communityId
               completion:(void (^)(NSDictionary *info, NSString *error))completion;

- (void)createSecretChatWithUser:(int64_t)userId
					  completion:(void (^)(int64_t chatId))completion;

- (void)customEmojiStickersForIds:(NSArray *)ids
					   completion:(void (^)(NSArray *stickers))completion;

- (void)defaultChatEmojiStatusesWithCompletion:(void (^)(NSArray *emojiIds))completion;

- (void)defaultEmojiStatusesWithCompletion:(void (^)(NSArray *emojiIds))completion;

- (void)deleteChat:(int64_t)chatId;

- (void)deleteChatForEveryone:(int64_t)chatId completion:(void (^)(NSString *error))completion;

- (void)deleteProfilePhoto:(int64_t)photoId
				completion:(void (^)(BOOL ok))completion;

/// An older photo of the account made the main one again (inputChatPhotoPrevious).
- (void)setMainProfilePhoto:(int64_t)photoId completion:(void (^)(BOOL ok))completion;

- (void)deleteStory:(int32_t)storyId
		   fromChat:(int64_t)chatId
		 completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)disallowedChatEmojiStatusesWithCompletion:(void (^)(NSArray *emojiIds))completion;

- (void)downloadFile:(NSInteger)fileId completion:(void (^)(NSString *path))completion;

/// The sticker a TGStickerAvatarFrom photo is made of, on disk, with its
/// format ("tgs", "webm", "webp"); nil when the set no longer has it.
- (void)avatarSticker:(NSDictionary *)stickerAvatar
		   completion:(void (^)(NSString *path, NSString *format))completion;

- (void)downloadFile:(NSInteger)fileId priority:(NSInteger)priority completion:(void (^)(NSString *path))completion;

- (int64_t)emojiStatusIdForUser:(int64_t)userId;

- (void)giftsForOwner:(NSDictionary *)ownerId
			   offset:(NSString *)offset
		   completion:(void (^)(NSArray *gifts, NSString *nextOffset, NSInteger totalCount))completion;

- (void)groupsInCommonWithUser:(int64_t)userId
					completion:(void (^)(NSArray *chats))completion;

- (void)historyForChat:(int64_t)chatId
                 limit:(NSInteger)limit
            completion:(void (^)(NSArray *messages))completion;

- (BOOL)isChatMuted:(int64_t)chatId;

- (void)isProfileAudioFileId:(NSInteger)fileId
                  completion:(void (^)(BOOL isProfileAudio,
                                       NSString *error))completion;

- (void)logOut;

- (void)mediaInChat:(int64_t)chatId filter:(NSString *)filter
         completion:(void (^)(NSArray *messages))completion;

- (void)mediaInChat:(int64_t)chatId filter:(NSString *)filter
      fromMessageId:(int64_t)fromMessageId limit:(NSInteger)limit
         completion:(void (^)(NSArray *messages))completion;

/// Media from one message down: the day the calendar picked and older.
- (void)mediaInChat:(int64_t)chatId filter:(NSString *)filter
    aroundMessageId:(int64_t)messageId
         completion:(void (^)(NSArray *messages))completion;

/// The days that have media, newest first (TGProfileCalendarDays); the next
/// page starts from the last day's messageId.
- (void)mediaCalendarInChat:(int64_t)chatId filter:(NSString *)filter
              fromMessageId:(int64_t)fromMessageId
                 completion:(void (^)(NSArray *days))completion;

- (void)memberCountForChat:(int64_t)chatId completion:(void (^)(NSInteger count))completion;

- (void)membersOfChat:(int64_t)chatId completion:(void (^)(NSArray *members))completion;

/// The next page starts at the count already held; TDLib gives 200 at most.
- (void)membersOfChat:(int64_t)chatId offset:(NSInteger)offset limit:(NSInteger)limit
		   completion:(void (^)(NSArray *members))completion;

/// A bot's media previews as TGMediaViewer items.
- (void)mediaPreviewsOfBot:(int64_t)botId completion:(void (^)(NSArray *items))completion;

/// Stories kept on the page older than `storyId`, newest first.
- (void)storiesForChat:(int64_t)chatId after:(int64_t)storyId
			completion:(void (^)(NSArray *stories))completion;

- (void)messageCountInChat:(int64_t)chatId
					filter:(NSString *)filterType
				completion:(void (^)(NSInteger count))completion;
/// Several filters in one request, the numbers in the same order; nil when refused.
- (void)messageCountsInChat:(int64_t)chatId topic:(int64_t)topicId filters:(NSArray *)filterTypes
				 completion:(void (^)(NSArray *counts))completion;
/// The same for one forum topic (Topic Info's shared media); 0 = whole chat.
- (void)messageCountInChat:(int64_t)chatId topic:(int64_t)topicId
					filter:(NSString *)filterType
				completion:(void (^)(NSInteger count))completion;
- (void)mediaInChat:(int64_t)chatId topic:(int64_t)topicId filter:(NSString *)filter
	  fromMessageId:(int64_t)fromMessageId offset:(NSInteger)offset limit:(NSInteger)limit
		 completion:(void (^)(NSArray *messages))completion;

- (void)myAccentColoursWithCompletion:(void (^)(NSInteger accentId,
											   NSInteger profileAccentId,
											   int64_t backgroundEmojiId,
											   int64_t profileBackgroundEmojiId))completion;

- (void)myBirthdayWithCompletion:(void (^)(NSInteger day, NSInteger month,
                                           NSInteger year))completion;

- (void)myMainProfileTabWithCompletion:(void (^)(NSString *tab))completion;

- (void)myUserLink:(void (^)(NSString *link))completion;

- (void)openSimilarChat:(int64_t)openedChatId fromChat:(int64_t)chatId;

- (NSNumber *)photoFileIdForUserId:(int64_t)userId;

- (void)privacyRule:(NSString *)setting
         completion:(void (^)(NSString *value))completion;

- (void)privateChatWithUser:(int64_t)userId completion:(void (^)(int64_t chatId))completion;

- (void)profileAudiosForUser:(int64_t)userId
                      offset:(NSInteger)offset
                       limit:(NSInteger)limit
                  completion:(void (^)(NSArray *audios, NSInteger total,
                                       NSString *error))completion;

- (void)profileShareThemeBackdropsWithCompletion:(void (^)(NSArray *backdrops,
														  NSString *error))completion;

- (void)recentEmojiStatusesWithCompletion:(void (^)(NSArray *statuses))completion;

- (void)removeContactWithUserId:(int64_t)userId completion:(void (^)(BOOL ok))completion;

- (void)removeProfileAudioFileId:(NSInteger)fileId
                     completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)reportChat:(int64_t)chatId
		messageIds:(NSArray *)messageIds
		  optionId:(NSString *)optionId
			  text:(NSString *)text
		completion:(void (^)(NSDictionary *step, NSString *error))completion;

- (void)request:(NSDictionary *)request completion:(void (^)(NSDictionary *result))completion;

- (int64_t)savedMessagesChatId;

- (void)sendText:(NSString *)text toChat:(int64_t)chatId;

/// The name colour and the icons behind replies, both as the colour page has them.
- (void)setAccountAccentColor:(NSInteger)accentId backgroundEmojiId:(int64_t)emojiId
				   completion:(void (^)(BOOL ok, NSString *error))completion;
/// The profile colour and the cover pattern; -1 takes the colour off.
- (void)setAccountProfileAccentColor:(NSInteger)accentId backgroundEmojiId:(int64_t)emojiId
						  completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)setAccountAccentColorPreservingBackgroundEmoji:(NSInteger)accentId
											completion:(void (^)(BOOL ok,
																 NSString *error))completion;

- (void)setAccountProfileAccentColorPreservingBackgroundEmoji:(NSInteger)accentId
												   completion:(void (^)(BOOL ok,
																		 NSString *error))completion;

- (void)setBio:(NSString *)bio
	completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)setBirthdayDay:(NSInteger)day month:(NSInteger)month year:(NSInteger)year
			completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)setChat:(int64_t)chatId autoDeleteSeconds:(NSInteger)seconds;

- (void)setChat:(int64_t)chatId muted:(BOOL)muted;

- (void)setChatEmojiStatus:(int64_t)customEmojiId
            expirationDate:(NSInteger)expirationDate
                    inChat:(int64_t)chatId
                completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)setChatViewAsTopics:(int64_t)chatId
			   viewAsTopics:(BOOL)viewAsTopics
				 completion:(void (^)(BOOL ok))completion;

- (void)setEmojiStatus:(int64_t)customEmojiId
        expirationDate:(NSInteger)expirationDate
            completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)setMainProfileTab:(NSString *)tab
			   completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)setName:(NSString *)firstName
			last:(NSString *)lastName
	  completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)setPersonalChat:(int64_t)chatId completion:(void (^)(BOOL ok))completion;

- (void)setPersonalProfilePhotoAtPath:(NSString *)path
							  forUser:(int64_t)userId
						   completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)setPrivacyRule:(NSString *)setting to:(NSString *)value;
- (void)setPrivacyRule:(NSString *)setting to:(NSString *)value
			completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)setProfileAudioFileId:(NSInteger)fileId
                  afterFileId:(NSInteger)afterFileId
                   completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)setProfilePhotoAtPath:(NSString *)path completion:(void (^)(BOOL ok))completion;

/// Our public photo (userFullInfo.public_photo): what people the photo
/// privacy rule hides the real one from see instead. Its id, or 0 for none.
- (void)publicPhotoIdWithCompletion:(void (^)(int64_t photoId))completion;
- (void)setPublicPhotoAtPath:(NSString *)path completion:(void (^)(BOOL ok))completion;
- (void)removePublicPhoto:(int64_t)photoId completion:(void (^)(BOOL ok))completion;

- (void)setProfileShareThemeForChat:(int64_t)chatId
						 backdropId:(NSInteger)backdropId
						 completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)setProfileShareThemeForChat:(int64_t)chatId
							   gift:(NSString *)receivedGiftId
						 completion:(void (^)(BOOL ok, NSString *error))completion;
/// The upgraded gifts `userId` holds, flattened.
- (void)collectiblesOfUser:(int64_t)userId completion:(void (^)(NSArray *gifts, NSString *error))completion;

- (void)setSupergroupMainProfileTab:(NSString *)tab
							 inChat:(int64_t)chatId
						 completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)setUser:(int64_t)userId blocked:(BOOL)blocked completion:(void (^)(BOOL ok))completion;

- (void)setUserEmojiStatus:(int64_t)customEmojiId
            expirationDate:(NSInteger)expirationDate
                   forUser:(int64_t)userId
                completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)setUserNote:(NSString *)note
			forUser:(int64_t)userId
		 completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)similarChatsForChat:(int64_t)chatId
				 completion:(void (^)(NSArray *chats, NSInteger total))completion;

- (void)storiesForChat:(int64_t)chatId completion:(void (^)(NSArray *stories))completion;

- (void)suggestBirthdateDay:(NSInteger)day
					  month:(NSInteger)month
					   year:(NSInteger)year
					 forUser:(int64_t)userId
				  completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)suggestProfilePhotoAtPath:(NSString *)path
						  forUser:(int64_t)userId
					   completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)suitablePersonalChatsWithCompletion:(void (^)(NSArray *chats))completion;

- (void)supergroupSettingsForChat:(int64_t)chatId
						completion:(void (^)(NSDictionary *settings))completion;

- (void)themedChatEmojiStatusesWithCompletion:(void (^)(NSArray *emojiIds))completion;

- (void)themedEmojiStatusesWithCompletion:(void (^)(NSArray *emojiIds))completion;

- (NSString *)titleForChat:(int64_t)chatId;

- (void)toggleStory:(int32_t)storyId
			 fromChat:(int64_t)chatId
	  postedToChatPage:(BOOL)posted
		  completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)userInfo:(int64_t)userId completion:(void (^)(NSDictionary *user))completion;

- (BOOL)userIsBot:(int64_t)userId;

- (void)userProfile:(int64_t)userId completion:(void (^)(NSDictionary *info))completion;

/// The photos of a person (userId) or of a group or channel (chatId, with
/// userId 0), in the order the profile pages them: "photoId" (to delete it
/// by), "fileId" (the smallest size, for a grid tile), "bigFileId" (the
/// largest, for the full-screen viewer) and "date". nil when Telegram refused.
- (void)photosOfUser:(int64_t)userId chat:(int64_t)chatId
		  completion:(void (^)(NSArray *photos))completion;

/// "Last seen" as a date rather than a phrase, and the switch that shows it.
- (void)readDatePrivacySettingsWithCompletion:(void (^)(BOOL shown))completion;
- (void)setReadDateShown:(BOOL)shown
			  completion:(void (^)(BOOL ok, NSString *error))completion;

/// Contacts whose birthday is close enough to surface on the profile.
- (NSArray *)contactCloseBirthdayUsers;

/// How many contacts have a birthday nearby, and hides them from the profile.
- (void)hideContactCloseBirthdaysWithCompletion:(void (^)(BOOL ok,
														 NSString *error))completion;

/// Telegram's support account, resolved to a user record for the support page.
- (void)supportUserWithCompletion:(void (^)(NSDictionary *user,
											NSString *error))completion;

/// The two accent colours this account has selected. -1 is the profile's
/// "none", which is a real value Telegram sends.
- (void)myAccentColorsWithCompletion:(void (^)(NSInteger accentId,
											   NSInteger profileAccentId))completion;

@end
