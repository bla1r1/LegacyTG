//
// TGMessageStore.h - the whole message surface a Chat screen may ask for.
//
// The store is the line between the chat UI and TGClient. Screens call it;
// TGClient stays behind it. The declarations below mirror the client
// methods the Chat feature actually uses, so a screen never imports a
// TGClient header. Forwarding lives in TGMessageStore.m.
//
#import <Foundation/Foundation.h>
#import "TGClientTypes.h"
#import "TGDownloadPriority.h"
#import "TGClientNotifications.h"

/// Coalesced (100 ms) "messages in these chats changed" batch. userInfo
/// "chatIds" is an NSArray of NSNumber chat ids.
FOUNDATION_EXPORT NSString *const TGMessageStoreChangedNotification;

/// TDLib's botCommands sets flattened into one list, in order.
FOUNDATION_EXPORT NSArray *TGBotCommandRows(NSArray *sets);

@interface TGMessageStore : NSObject

+ (instancetype)shared;

/// The two scheduling records a held Send uses. A repeat period of zero
/// sends once; otherwise TDLib re-sends it every that many seconds.
+ (NSDictionary *)scheduledAtDate:(NSTimeInterval)date;
+ (NSDictionary *)scheduledAtDate:(NSTimeInterval)date repeatPeriod:(NSInteger)seconds;
+ (NSDictionary *)scheduledWhenOnline;

@property (nonatomic, readonly) TGConnectionState connectionState;
@property (nonatomic, readonly) NSArray *chats;
@property (nonatomic, readonly) NSArray *folders;
@property (nonatomic, readonly) NSArray *communities;
@property (nonatomic, readonly) NSArray *savedTopics;
@property (nonatomic, readonly) NSArray *quickReplyShortcuts;
@property (nonatomic, readonly) NSDictionary *me;
@property (nonatomic, readonly, copy) NSArray *availableMessageEffectIds;
@property (nonatomic, readonly, copy) NSArray *availableStickerEffectIds;
@property (nonatomic, readonly) NSString *defaultReactionEmoji;
/// A chat screen's live feed: new, changed and deleted messages of `chatId`,
/// who is typing there, and secret-chat state. Any number of screens can
/// listen at once, each to its own chat; the token goes to
/// removeChatListener: when the screen leaves.
- (id)addListenerForChat:(int64_t)chatId
				  thread:(int64_t)threadId
			   onMessage:(void (^)(NSDictionary *message, int64_t deletedId))onMessage
			   onChanged:(void (^)(NSSet *messageIds))onChanged
			onChatAction:(void (^)(NSString *action))onChatAction
			onSecretChat:(void (^)(NSInteger secretChatId, NSString *state))onSecretChat;
- (void)removeChatListener:(id)token;

/// One slot each, for the host tests. A screen uses addListenerForChat:.
@property (nonatomic, copy) void (^onMessage)(int64_t chatId, NSDictionary *message, int64_t deletedId);
@property (nonatomic, copy) void (^onChatAction)(int64_t chatId, NSString *action);
@property (nonatomic, copy) void (^onSecretChat)(NSInteger secretChatId, NSString *state);
@property (nonatomic, copy) void (^onFileProgress)(NSInteger fileId, float progress);

- (void)addChat:(int64_t)chatId toList:(NSDictionary *)list
	 completion:(void (^)(BOOL ok))completion;

- (void)addChecklistTasks:(NSArray *)tasks
                toMessage:(int64_t)messageId
                   inChat:(int64_t)chatId
               completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)addPollOption:(NSString *)text
            toMessage:(int64_t)messageId
                 inChat:(int64_t)chatId
            completion:(void (^)(BOOL ok))completion;

- (void)addQuickReplyShortcutMessage:(NSString *)shortcutName
                                text:(NSString *)text
                          completion:(void (^)(NSDictionary *message, NSString *error))completion;

- (void)addQuickReplyShortcutMessageAlbum:(NSString *)shortcutName
                                    texts:(NSArray *)texts
                               completion:(void (^)(NSArray *messages, NSString *error))completion;

- (void)addedReactionsOfMessage:(int64_t)messageId
						 inChat:(int64_t)chatId
				   reactionType:(NSDictionary *)reactionType
						 offset:(NSString *)offset
					 completion:(void (^)(NSArray *rows, NSString *next))completion;

- (void)approveSuggestedPost:(int64_t)messageId
                      inChat:(int64_t)chatId
                    sendDate:(NSInteger)sendDate
                  completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)authorOfMessage:(int64_t)messageId
				inChat:(int64_t)chatId
			 completion:(void (^)(NSDictionary *user))completion;

- (void)availableReactionsForMessage:(int64_t)messageId
							  inChat:(int64_t)chatId
						  completion:(void (^)(NSArray *emojis))completion;

- (void)blockSenderOfMessage:(int64_t)messageId
			  deleteMessages:(BOOL)deleteMessages
				  reportSpam:(BOOL)reportSpam;

- (void)blockUserWithUserId:(int64_t)userId;

- (void)calendarJumpForChat:(int64_t)chatId
					 endDate:(NSInteger)end
				  completion:(void (^)(int64_t messageId, NSInteger total))completion;

- (void)canSendInChat:(int64_t)chatId completion:(void (^)(BOOL canSend, BOOL isChannel))completion;

- (void)cancelDownloadOfFile:(NSInteger)fileId onlyIfPending:(BOOL)onlyIfPending;



- (void)cancelTypingInChat:(int64_t)chatId thread:(int64_t)threadId;

- (BOOL)chatIsSavedMessages:(int64_t)chatId;

- (void)chatKindForChat:(int64_t)chatId
             completion:(void (^)(NSDictionary *kind))completion;

- (void)chatListsForChat:(int64_t)chatId
			  completion:(void (^)(NSArray *lists))completion;

- (void)chatProfile:(int64_t)chatId completion:(void (^)(NSDictionary *info))completion;

- (void)chatRecordForChat:(int64_t)chatId
			   completion:(void (^)(NSDictionary *chat))completion;

- (void)chatStatisticsForChat:(int64_t)chatId
				   completion:(void (^)(NSArray *rows, NSString *kind))completion;

- (void)chatWithUsername:(NSString *)username
              completion:(void (^)(int64_t chatId, NSString *title))completion;

- (void)checkQuickReplyShortcutName:(NSString *)name
                         completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)checklistForMessage:(int64_t)messageId
                     inChat:(int64_t)chatId
                 completion:(void (^)(NSDictionary *checklist, NSString *error))completion;

- (void)clearHistoryInChat:(int64_t)chatId;
- (void)clearHistoryInChat:(int64_t)chatId revoke:(BOOL)revoke;

- (void)clearReplyMarkupOfMessage:(int64_t)messageId
						   inChat:(int64_t)chatId
					   completion:(void (^)(BOOL ok))completion;

- (void)clearSavedTopicMessagesBefore:(int64_t)topicId
							 minDate:(NSInteger)minDate
							 maxDate:(NSInteger)maxDate;

- (void)clickAnimatedEmojiMessage:(int64_t)messageId
						   inChat:(int64_t)chatId
					   completion:(void (^)(NSString *emoji))completion;

- (void)closeChat:(int64_t)chatId;

- (void)closeSecretChat:(NSInteger)secretChatId;
/// A secret chat's "took a screenshot" line for the other side (iOS 7+).
- (void)sendScreenshotTakenInChat:(int64_t)chatId messageIds:(NSArray *)messageIds;

- (void)commentThreadForChat:(int64_t)chatId
				   messageId:(int64_t)messageId
				  completion:(void (^)(int64_t discussionChatId, int64_t threadId,
									   NSString *error))completion;

- (void)communityFullInfo:(int64_t)communityId
               completion:(void (^)(NSDictionary *info, NSString *error))completion;

- (void)composeTextWithAi:(NSString *)text
         translateTo:(NSString *)languageCode
               style:(NSString *)styleName
           addEmojis:(BOOL)addEmojis
          completion:(void (^)(NSString *text, NSString *error))completion;

- (void)confirmLoginButton:(NSDictionary *)button
					inChat:(int64_t)chatId
				 messageId:(int64_t)messageId
				completion:(void (^)(NSString *url, NSString *error))completion;

- (void)currentWeatherAtLatitude:(double)latitude
					   longitude:(double)longitude
					  completion:(void (^)(NSDictionary *weather,
										   NSString *error))completion;

- (void)declineSuggestedPost:(int64_t)messageId
                      inChat:(int64_t)chatId
                     comment:(NSString *)comment
                  completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)defaultChatPhotoEmojiStickersWithCompletion:
		(void (^)(NSArray *stickers))completion;

- (void)deleteAllReactionsOfSender:(NSDictionary *)sender inChat:(int64_t)chatId;

- (void)deleteChatBackground:(int64_t)chatId restorePrevious:(BOOL)restore;

- (void)deleteDirectMessagesChatTopicHistory:(int64_t)topicId
                                      inChat:(int64_t)chatId
                                  completion:(void (^)(BOOL ok,
                                                       NSString *error))completion;

- (void)deleteDirectMessagesChatTopicMessages:(int64_t)topicId
                                       inChat:(int64_t)chatId
                                     minDate:(NSInteger)minDate
                                     maxDate:(NSInteger)maxDate
                                  completion:(void (^)(BOOL ok,
                                                       NSString *error))completion;

- (void)deleteEphemeralMessage:(NSInteger)ephemeralMessageId
                      receiver:(int64_t)receiverUserId
                        inChat:(int64_t)chatId
                    completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)deleteMessageEphemeralContent:(int64_t)messageId
                              inChat:(int64_t)chatId
                          completion:(void (^)(BOOL ok,
                                               NSString *error))completion;



- (void)deletePollOption:(NSString *)optionId
               ofMessage:(int64_t)messageId
                  inChat:(int64_t)chatId
              completion:(void (^)(BOOL ok))completion;

- (void)deleteQuickReplyShortcut:(NSInteger)shortcutId
                      completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)deleteQuickReplyShortcutMessages:(NSArray *)messageIds
                              shortcutId:(NSInteger)shortcutId
                              completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)deleteReactionsOfSender:(NSDictionary *)sender
					  ofMessage:(int64_t)messageId
						 inChat:(int64_t)chatId;

- (void)deleteSavedTopicHistory:(int64_t)topicId;

- (void)directMessagesChatTopic:(int64_t)topicId
                         inChat:(int64_t)chatId
                     completion:(void (^)(NSDictionary *topic,
                                          NSString *error))completion;

- (void)directMessagesChatTopicHistory:(int64_t)topicId
                                inChat:(int64_t)chatId
                         fromMessageId:(int64_t)fromMessageId
                                offset:(NSInteger)offset
                                 limit:(NSInteger)limit
                            completion:(void (^)(NSArray *messages,
                                                 NSString *error))completion;

- (void)directMessagesChatTopicMessageByDate:(int64_t)topicId
                                      inChat:(int64_t)chatId
                                        date:(NSInteger)date
                                  completion:(void (^)(NSDictionary *message,
                                                       NSString *error))completion;

- (NSArray *)directMessagesChatTopicsForChat:(int64_t)chatId;

- (void)dismissReplyMarkupInChat:(int64_t)chatId;

- (void)downloadFile:(NSInteger)fileId completion:(void (^)(NSString *path))completion;

- (void)downloadFile:(NSInteger)fileId priority:(NSInteger)priority completion:(void (^)(NSString *path))completion;

- (NSString *)draftForChat:(int64_t)chatId;
/// What the draft offers the channel for its post; nil for none.
- (NSDictionary *)draftOfferForChat:(int64_t)chatId;
/// A topic's or thread's own draft (the chat's when threadId is 0); load asks
/// TDLib for it, the getter answers from what is known.
- (NSString *)draftForChat:(int64_t)chatId thread:(int64_t)threadId;
- (void)loadDraftForChat:(int64_t)chatId thread:(int64_t)threadId
			  completion:(void (^)(NSString *draft))completion;

- (void)editCaption:(NSString *)caption
		  ofMessage:(int64_t)messageId
			 inChat:(int64_t)chatId
		 completion:(void (^)(BOOL ok))completion;

- (void)editEphemeralMessage:(NSInteger)ephemeralMessageId
                        text:(NSString *)text
                    receiver:(int64_t)receiverUserId
                      inChat:(int64_t)chatId
                  completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)editEphemeralMessageCaption:(NSInteger)ephemeralMessageId
                            caption:(NSString *)caption
                           receiver:(int64_t)receiverUserId
                             inChat:(int64_t)chatId
                         completion:(void (^)(BOOL ok,
                                              NSString *error))completion;

- (void)editLiveLocationOfMessage:(int64_t)messageId
						   inChat:(int64_t)chatId
						 latitude:(double)latitude
						longitude:(double)longitude
					   livePeriod:(NSInteger)seconds
					   completion:(void (^)(BOOL ok))completion;

- (void)editMessageChecklist:(int64_t)messageId
                      inChat:(int64_t)chatId
                       title:(NSString *)title
                       tasks:(NSArray *)tasks
                othersCanAdd:(BOOL)othersCanAdd
              othersCanMark:(BOOL)othersCanMark
                  completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)editPhotoAtPath:(NSString *)path
				caption:(NSString *)caption
			  ofMessage:(int64_t)messageId
				 inChat:(int64_t)chatId
			 completion:(void (^)(BOOL ok))completion;

- (void)editQuickReplyMessage:(int64_t)messageId
                   shortcutId:(NSInteger)shortcutId
                         text:(NSString *)text
                   completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)embeddingCodeOfMessage:(int64_t)messageId
						inChat:(int64_t)chatId
						 album:(BOOL)album
					completion:(void (^)(NSString *code))completion;

- (int64_t)emojiStatusIdForChat:(int64_t)chatId;

- (int64_t)emojiStatusIdForUser:(int64_t)userId;

- (void)ensureUserName:(int64_t)userId completion:(void (^)(void))completion;

- (void)externalLinkForURL:(NSString *)url
		   allowWriteAccess:(BOOL)allowWriteAccess
				completion:(void (^)(NSString *link))completion;

- (void)externalLinkInfoForURL:(NSString *)url
					completion:(void (^)(NSDictionary *info))completion;

- (void)fixTextWithAi:(NSString *)text
           completion:(void (^)(NSString *text, NSString *diff, NSString *error))completion;

- (void)forwardMessages:(NSArray *)messageIds
               fromChat:(int64_t)fromChatId
                 toChat:(int64_t)toChatId;

- (void)forwardMessages:(NSArray *)messageIds
               fromChat:(int64_t)fromChatId
                 toChat:(int64_t)toChatId
               sendCopy:(BOOL)sendCopy
          removeCaption:(BOOL)removeCaption;

- (void)forwardMessages:(NSArray *)messageIds
               fromChat:(int64_t)fromChatId
                 toChat:(int64_t)toChatId
                topicId:(int64_t)topicId
               sendCopy:(BOOL)sendCopy
          removeCaption:(BOOL)removeCaption;
- (void)forwardMessages:(NSArray *)messageIds
               fromChat:(int64_t)fromChatId
                 toChat:(int64_t)toChatId
                topicId:(int64_t)topicId
               sendCopy:(BOOL)sendCopy
          removeCaption:(BOOL)removeCaption
                 silent:(BOOL)silent
        schedulingState:(NSDictionary *)schedulingState;

- (void)gameHighScoresForChat:(int64_t)chatId
					  message:(int64_t)messageId
						 user:(int64_t)userId
				   completion:(void (^)(NSArray *scores,
										NSString *error))completion;

- (void)getFullRichMessage:(int64_t)messageId
                    inChat:(int64_t)chatId
                completion:(void (^)(NSString *text, NSDictionary *message, NSString *error))completion;

- (void)giveawayInfoForChat:(int64_t)chatId
					message:(int64_t)messageId
				 completion:(void (^)(NSDictionary *info, NSString *error))completion;

- (void)groupFullInfoForChat:(int64_t)chatId
				  completion:(void (^)(NSDictionary *info))completion;

/// The id of the chat's newest message as the client knows it, 0 if unknown.
- (int64_t)lastMessageIdInChat:(int64_t)chatId;

/// The page a message is in the middle of. `threadId` here and below is a chat
/// screen's: a forum topic, a comments thread, a Saved Messages topic, or 0
/// for the whole chat.
- (void)historyForChat:(int64_t)chatId
                thread:(int64_t)threadId
       aroundMessageId:(int64_t)messageId
                 limit:(NSInteger)limit
            completion:(void (^)(NSArray *messages))completion;

- (void)historyForChat:(int64_t)chatId
         fromMessageId:(int64_t)fromMessageId
                 limit:(NSInteger)limit
            completion:(void (^)(NSArray *messages))completion;

- (void)historyForChat:(int64_t)chatId
                thread:(int64_t)threadId
                 limit:(NSInteger)limit
            completion:(void (^)(NSArray *messages))completion;

/// Offset 0 is the page before `fromMessageId`, -limit the one after it.
- (void)historyForChat:(int64_t)chatId
                thread:(int64_t)threadId
         fromMessageId:(int64_t)fromMessageId
                offset:(NSInteger)offset
                 limit:(NSInteger)limit
            completion:(void (^)(NSArray *messages))completion;

- (void)inlineGameHighScores:(NSString *)inlineMessageId
						 user:(int64_t)userId
				   completion:(void (^)(NSArray *scores,
										NSString *error))completion;

- (void)instantViewForURL:(NSString *)url
				onlyLocal:(BOOL)onlyLocal
			   completion:(void (^)(NSDictionary *view))completion;

- (void)internalLinkForType:(NSDictionary *)type
					   http:(BOOL)http
				 completion:(void (^)(NSString *link))completion;

- (void)internalLinkKind:(NSString *)link
			  completion:(void (^)(NSString *kind, NSString *value))completion;

/// TDLib's InternalLinkType for a t.me or tg:// link as it answers, nil on
/// an error; TGInternalLinkRoute reads it.
- (void)internalLinkType:(NSString *)link
			  completion:(void (^)(NSDictionary *type))completion;

- (BOOL)isChatMuted:(int64_t)chatId;

- (void)isUserBlocked:(int64_t)userId completion:(void (^)(BOOL blocked))completion;

/// `guard` gets the Mini App of the bot that decides on joins to this chat.
- (void)joinChat:(int64_t)chatId guard:(void (^)(int64_t botId, NSString *url))guard
	  completion:(void (^)(BOOL ok, BOOL requestSent))completion;

- (void)joinRequestsForChat:(int64_t)chatId
				 completion:(void (^)(NSArray *requests))completion;

- (void)labelSavedTag:(NSDictionary *)tag label:(NSString *)label;

/// Up to where this account has read, and (outbox) been read. A forum topic
/// has its own marks; any other thread takes the chat's.
- (int64_t)lastReadInChat:(int64_t)chatId thread:(int64_t)threadId outbox:(BOOL)outbox;

- (void)linkPreviewForText:(NSString *)text
				completion:(void (^)(NSDictionary *preview))completion;

/// The link to one answer of a poll.
- (void)linkToMessage:(int64_t)messageId inChat:(int64_t)chatId pollOption:(NSString *)optionId
		   completion:(void (^)(NSString *link))completion;
- (void)linkToMessage:(int64_t)messageId
			   inChat:(int64_t)chatId
		   completion:(void (^)(NSString *link))completion;

- (void)loadDirectMessagesChatTopicsInChat:(int64_t)chatId
                                     limit:(NSInteger)limit
                                completion:(void (^)(BOOL ok,
                                                     NSString *error))completion;

- (void)loadQuickReplyMessagesForShortcut:(NSInteger)shortcutId
                               completion:(void (^)(NSArray *messages))completion;

- (void)loadQuickReplyShortcutsWithCompletion:
        (void (^)(NSArray *shortcuts))completion;

- (void)loadSavedMessagesTopics;

- (void)localMessageWithId:(int64_t)messageId
					inChat:(int64_t)chatId
				completion:(void (^)(NSDictionary *message))completion;

- (void)loginURLForButton:(NSDictionary *)button
				   inChat:(int64_t)chatId
				messageId:(int64_t)messageId
			   completion:(void (^)(NSString *url, NSString *confirmDomain,
									NSString *error))completion;

- (void)mapThumbnailForLatitude:(double)latitude
					  longitude:(double)longitude
						  width:(NSInteger)width
						 height:(NSInteger)height
						 inChat:(int64_t)chatId
					 completion:(void (^)(NSString *path))completion;

- (void)markChecklistTask:(int64_t)taskId done:(BOOL)done inMessage:(int64_t)messageId chat:(int64_t)chatId;

- (void)markChecklistTasksAsDone:(NSArray *)doneTaskIds
                    notDoneTaskIds:(NSArray *)notDoneTaskIds
                         onMessage:(int64_t)messageId
                            inChat:(int64_t)chatId
                        completion:(void (^)(BOOL ok, NSString *error))completion;

/// The "/" commands a chat's bots offer, as rows of command, description
/// and botId: a bot's own (userFullInfo.bot_info) in a private chat, every
/// member bot's (bot_commands) in a group. Empty for a channel.
- (void)botCommandsForChat:(int64_t)chatId completion:(void (^)(NSArray *commands))completion;
/// A bot chat's menu button (botInfo.menu_button): its text and the Mini App
/// address it opens. Nil text when the bot has none or the chat is no bot.
- (void)botMenuButtonForChat:(int64_t)chatId completion:(void (^)(NSString *text, NSString *url))completion;

/// Free voice transcriptions left this week for an account without
/// Premium; -1 when unknown or unlimited.
- (NSInteger)freeTranscriptionsLeft;

/// This week's free transcriptions and when they come back
/// (updateSpeechRecognitionTrial weekly_count, next_reset_date).
- (NSInteger)freeTranscriptionsWeekly;
- (NSTimeInterval)freeTranscriptionsResetDate;

/// A statistics graph TDLib answered with a token (statisticalGraphAsync):
/// its chart JSON, or the error to show in its place.
- (void)statisticalGraph:(NSString *)token inChat:(int64_t)chatId
			  completion:(void (^)(NSString *json, NSString *error))completion;

/// A secret chat's key hash (secretChat.key_hash, decoded) for the
/// encryption key picture; nil when TDLib has none yet.
- (void)secretChatKeyHash:(NSInteger)secretChatId completion:(void (^)(NSData *keyHash))completion;

/// The Business bot bar's two actions: pause or resume the bot in this
/// chat, or take it out of the chat altogether.
- (void)setBusinessBotPaused:(BOOL)paused inChat:(int64_t)chatId;
- (void)removeBusinessBotFromChat:(int64_t)chatId;

/// The unread mention, reaction and poll vote counters, for the jump buttons:
/// the chat's, or a forum topic's own. A comments thread and a Saved Messages
/// topic have none and answer zeros.
- (void)unreadJumpCountsForChat:(int64_t)chatId
						 thread:(int64_t)threadId
					   completion:(void (^)(NSInteger mentions, NSInteger reactions,
											NSInteger pollVotes))completion;

/// The oldest message matching a search filter such as
/// searchMessagesFilterUnreadReaction; 0 when none.
- (void)oldestUnreadMessageInChat:(int64_t)chatId
						   thread:(int64_t)threadId
						   filter:(NSString *)filter
					   completion:(void (^)(int64_t messageId))completion;

- (void)markRead:(NSArray *)messageIds inChat:(int64_t)chatId;

- (NSDictionary *)markdownForEditing:(NSDictionary *)formattedText;

- (NSDictionary *)markdownParsed:(NSDictionary *)formattedText;

/// The last message sent by then, of the topic when there is one.
- (void)messageAtDate:(NSTimeInterval)date inChat:(int64_t)chatId thread:(int64_t)threadId
		   completion:(void (^)(NSDictionary *message))completion;

- (void)messageCountInChat:(int64_t)chatId
					filter:(NSString *)filterType
				completion:(void (^)(NSInteger count))completion;
- (void)messageCountInChat:(int64_t)chatId
					thread:(int64_t)threadId
				completion:(void (^)(NSInteger count))completion;

- (void)messageEffectWithId:(int64_t)effectId
				 completion:(void (^)(NSDictionary *effect))completion;

- (void)messageLinkInfo:(NSString *)link
			 completion:(void (^)(int64_t chatId, int64_t messageId, int32_t seconds))completion;

- (void)messagePropertiesForChat:(int64_t)chatId
					   messageId:(int64_t)messageId
					  completion:(void (^)(NSDictionary *properties))completion;

- (void)messagesInChat:(int64_t)chatId
			messageIds:(NSArray *)messageIds
			completion:(void (^)(NSArray *messages))completion;

- (id)nameColourForUser:(int64_t)userId;

- (NSString *)nameForUserId:(int64_t)userId;

- (void)openChat:(int64_t)chatId;

- (void)openContentOfMessage:(int64_t)messageId inChat:(int64_t)chatId;

- (void)ownerAfterLeavingChat:(int64_t)chatId
				   completion:(void (^)(NSDictionary *user))completion;

- (void)parseMarkdownText:(NSString *)text
			   completion:(void (^)(NSDictionary *formatted))completion;

- (void)pinMessage:(int64_t)messageId inChat:(int64_t)chatId notify:(BOOL)notify;

- (void)pinnedMessageForChat:(int64_t)chatId
                  completion:(void (^)(NSDictionary *message))completion;

- (void)pinnedMessagesForChat:(int64_t)chatId
                       thread:(int64_t)threadId
                   completion:(void (^)(NSArray *messages))completion;

- (void)queryInlineBot:(NSString *)botUsername
                 query:(NSString *)query
                inChat:(int64_t)chatId
            completion:(void (^)(NSArray *results, int64_t queryId))completion;

- (void)queryInlineBot:(NSString *)botUsername
                 query:(NSString *)query
                inChat:(int64_t)chatId
                offset:(NSString *)offset
        fullCompletion:(void (^)(NSArray *results, int64_t queryId, NSDictionary *button, NSString *nextOffset, int64_t botUserId))completion;

- (void)recentInlineBots:(void (^)(NSArray *bots))completion;

- (void)openBot:(int64_t)botUserId
 startParameter:(NSString *)parameter
     completion:(void (^)(int64_t chatId))completion;

- (void)pollVoteStatisticsOfMessage:(int64_t)messageId
							 inChat:(int64_t)chatId
						 completion:(void (^)(NSDictionary *graph))completion;

- (void)pollVotersOfOption:(NSInteger)optionIndex
                ofMessage:(int64_t)messageId
                     inChat:(int64_t)chatId
                completion:(void (^)(NSArray *voters, BOOL end))completion;

- (void)positionOfMessage:(int64_t)messageId
				   inChat:(int64_t)chatId
				   thread:(int64_t)threadId
			   completion:(void (^)(NSInteger position))completion;

- (void)pressCallbackButton:(NSDictionary *)button
					 inChat:(int64_t)chatId
				  messageId:(int64_t)messageId
				 completion:(void (^)(NSString *text, BOOL alert, NSString *url,
									  NSString *error))completion;

- (void)privateChatWithUser:(int64_t)userId completion:(void (^)(int64_t chatId))completion;

- (void)processAllJoinRequests:(int64_t)chatId
						  link:(NSString *)link
					   approve:(BOOL)approve
					completion:(void (^)(BOOL ok))completion;

- (void)processJoinRequest:(int64_t)userId inChat:(int64_t)chatId approve:(BOOL)approve;

- (void)publicForwardsOfMessage:(int64_t)messageId
						 inChat:(int64_t)chatId
					 completion:(void (^)(NSArray *messages))completion;

- (void)publicMessagesByTag:(NSString *)tag
					 offset:(NSString *)offset
				completion:(void (^)(NSArray *messages, NSString *next))completion;

- (void)rateSpeechInChat:(int64_t)chatId
				 message:(int64_t)messageId
					isGood:(BOOL)isGood
			  completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)reactTo:(int64_t)messageId inChat:(int64_t)chatId emoji:(NSString *)emoji;

- (void)readAllChatPollVotes:(int64_t)chatId;

- (void)readAllDirectMessagesChatTopicReactions:(int64_t)topicId
                                         inChat:(int64_t)chatId
                                     completion:(void (^)(BOOL ok,
                                                          NSString *error))completion;

- (void)readAllMentionsAndReactionsInChat:(int64_t)chatId;

- (void)readDateOfMessage:(int64_t)messageId
				   inChat:(int64_t)chatId
			   completion:(void (^)(NSTimeInterval date, NSString *reason))completion;

- (void)readdQuickReplyShortcutMessages:(NSArray *)messageIds
                           shortcutName:(NSString *)shortcutName
                             completion:(void (^)(NSArray *messages, NSString *error))completion;

- (void)recentLocationsInChat:(int64_t)chatId
				   completion:(void (^)(NSArray *messages))completion;

- (void)recognizeSpeechInChat:(int64_t)chatId
					  message:(int64_t)messageId
				   completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)recommendedChatsWithCompletion:(void (^)(NSArray *chats))completion;

- (void)removeActionBarInChat:(int64_t)chatId;

- (void)removeReaction:(NSString *)emoji
		   fromMessage:(int64_t)messageId
				inChat:(int64_t)chatId;

- (void)reorderQuickReplyShortcuts:(NSArray *)shortcutIds
                        completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)repliedMessageTo:(int64_t)messageId
				  inChat:(int64_t)chatId
			  completion:(void (^)(NSDictionary *message))completion;

- (void)replyKeyboardForChat:(int64_t)chatId completion:(void (^)(NSDictionary *keyboard))completion;

- (void)reportChat:(int64_t)chatId
		messageIds:(NSArray *)messageIds
		  optionId:(NSString *)optionId
			  text:(NSString *)text
		completion:(void (^)(NSDictionary *step, NSString *error))completion;

- (void)reportChatPhotoInChat:(int64_t)chatId
					   reason:(NSString *)reason
					   detail:(NSString *)detail
				   completion:(void (^)(BOOL ok))completion;

- (void)reportReactionBySender:(NSDictionary *)sender
					 ofMessage:(int64_t)messageId
						 inChat:(int64_t)chatId
					 completion:(void (^)(BOOL ok))completion;

- (void)reportSpamMessages:(NSArray *)messageIds
				    inChat:(int64_t)chatId
				completion:(void (^)(BOOL ok))completion;

- (void)reportViewOfMessage:(int64_t)messageId
					 inChat:(int64_t)chatId
				timeInViewMs:(NSInteger)timeInViewMs
		  activeTimeInViewMs:(NSInteger)activeTimeInViewMs
				 heightRatio:(NSInteger)heightPerMille
			   seenRangeRatio:(NSInteger)seenPerMille
				 completion:(void (^)(BOOL ok))completion;

- (void)request:(NSDictionary *)request completion:(void (^)(NSDictionary *result))completion;

- (int64_t)savedMessagesChatId;

- (void)savedTopicMessageAtDate:(int64_t)topicId
						 date:(NSInteger)date
					completion:(void (^)(NSDictionary *message))completion;

- (void)savedTopicsTags:(int64_t)topicId
			 completion:(void (^)(NSArray *tags))completion;

- (void)scheduledMessagesInChat:(int64_t)chatId
                     completion:(void (^)(NSArray *messages))completion;

- (void)searchInChat:(int64_t)chatId query:(NSString *)query
          completion:(void (^)(NSArray *messages))completion;
- (void)searchInChat:(int64_t)chatId
               query:(NSString *)query
              filter:(NSString *)filterType
        senderUserId:(int64_t)senderUserId
          completion:(void (^)(NSArray *messages))completion;
- (void)searchInChat:(int64_t)chatId
               query:(NSString *)query
              filter:(NSString *)filterType
        senderUserId:(int64_t)senderUserId
             topicId:(int64_t)topicId
          completion:(void (^)(NSArray *messages))completion;

- (void)searchQuote:(NSString *)quote
			 inText:(NSString *)text
		   position:(NSInteger)position
		 completion:(void (^)(NSInteger position, BOOL found))completion;

- (void)searchSavedMessagesInTopic:(int64_t)topicId
							 query:(NSString *)query
							 tag:(NSDictionary *)tag
							  from:(int64_t)fromMessageId
					completion:(void (^)(NSArray *found, int64_t next))completion;

- (void)searchUserByToken:(NSString *)token
			   completion:(void (^)(NSDictionary *user, NSString *error))completion;

- (void)secretChatIdForChat:(int64_t)chatId
				 completion:(void (^)(NSInteger secretChatId, int64_t userId))completion;

- (void)secretChatState:(NSInteger)secretChatId
			 completion:(void (^)(NSString *state, BOOL outgoing))completion;



























- (void)sendTypingToChat:(int64_t)chatId thread:(int64_t)threadId;







- (void)setAvailableReactionsForChat:(int64_t)chatId
								mode:(NSString *)mode
						  completion:(void (^)(BOOL ok))completion;

- (void)setChat:(int64_t)chatId muted:(BOOL)muted;

- (void)setChatAccentColour:(int64_t)chatId colourId:(NSInteger)colourId;

- (void)setChatBackground:(int64_t)chatId
				imagePath:(NSString *)imagePath
				   colour:(NSInteger)colour
			  onlyForSelf:(BOOL)onlyForSelf
			   completion:(void (^)(BOOL ok))completion;

/// The preview's choice: "path" or "backgroundId", "type", "blurred",
/// "moving", "dimming". `onlyForSelf` NO applies it for both sides.
- (void)setChatBackground:(int64_t)chatId
				wallpaper:(NSDictionary *)wallpaper
			  onlyForSelf:(BOOL)onlyForSelf
			   completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)setChatProfileAccentColour:(int64_t)chatId colourId:(NSInteger)colourId;

- (void)setChatTheme:(int64_t)chatId name:(NSString *)name
		  completion:(void (^)(BOOL ok))completion;

- (void)setClientNote:(NSString *)note forChat:(int64_t)chatId
		   completion:(void (^)(BOOL ok))completion;

- (void)setDefaultReactionEmoji:(NSString *)emoji
                     completion:(void (^)(BOOL ok))completion;

- (void)setDirectMessagesChatTopic:(int64_t)topicId
                            inChat:(int64_t)chatId
                  markedAsUnread:(BOOL)markedAsUnread
                        completion:(void (^)(BOOL ok,
                                             NSString *error))completion;

- (void)setDiscussionGroup:(int64_t)discussionChatId
				   forChat:(int64_t)chatId
				completion:(void (^)(BOOL ok))completion;

- (void)setDraft:(NSString *)text
		  inChat:(int64_t)chatId
		  thread:(int64_t)threadId
		 replyTo:(int64_t)replyToId;
/// `offer` (inputSuggestedPostInfo) stays with the draft of a suggested post.
- (void)setDraft:(NSString *)text
		  inChat:(int64_t)chatId
		  thread:(int64_t)threadId
		 replyTo:(int64_t)replyToId
		   offer:(NSDictionary *)offer;

- (void)setEmojiPhotoForChat:(int64_t)chatId
				customEmojiId:(int64_t)customEmojiId
					   colour:(NSInteger)colour
				   completion:(void (^)(BOOL ok))completion;

- (void)setGameScoreForChat:(int64_t)chatId
					message:(int64_t)messageId
					 user:(int64_t)userId
					  score:(int32_t)score
					  force:(BOOL)force
			 editMessage:(BOOL)editMessage
				 completion:(void (^)(NSDictionary *message,
									  NSString *error))completion;

- (void)setInlineGameScore:(NSString *)inlineMessageId
					  user:(int64_t)userId
					 score:(int32_t)score
					 force:(BOOL)force
			   editMessage:(BOOL)editMessage
				completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)setLocationAddress:(NSString *)address
				   forChat:(int64_t)chatId
				completion:(void (^)(BOOL ok))completion;

- (void)setMessageFactCheck:(int64_t)messageId
                     inChat:(int64_t)chatId
                       text:(NSString *)text
                 completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)setPinnedSavedTopics:(NSArray *)topicIds;

- (void)setQuickReplyShortcutName:(NSInteger)shortcutId
                             name:(NSString *)name
                       completion:(void (^)(BOOL ok, NSString *error))completion;



- (void)setSlowModeDelayForChat:(int64_t)chatId
						seconds:(NSInteger)seconds
					 completion:(void (^)(BOOL ok))completion;

- (void)setSticker:(NSInteger)fileId favourite:(BOOL)favourite;

- (void)setStickerSet:(id)setId installed:(BOOL)installed archived:(BOOL)archived;

- (void)setUser:(int64_t)userId blocked:(BOOL)blocked;
- (void)setUser:(int64_t)userId blocked:(BOOL)blocked completion:(void (^)(BOOL ok))completion;

- (void)sharePhoneNumberWithUser:(int64_t)userId;

- (void)sparsePositionsInChat:(int64_t)chatId
				fromMessageId:(int64_t)fromMessageId
					   thread:(int64_t)threadId
						limit:(NSInteger)limit
				   completion:(void (^)(NSArray *messageIds))completion;

- (void)stakeDiceStateWithCompletion:(void (^)(NSDictionary *state,
                                              NSString *error))completion;

- (void)statisticsOfMessage:(int64_t)messageId
					 inChat:(int64_t)chatId
				 completion:(void (^)(NSDictionary *statistics))completion;

- (void)statusForUser:(int64_t)userId completion:(void (^)(NSString *status))completion;

- (void)stickerSetByShortName:(NSString *)shortName
				   completion:(void (^)(NSDictionary *set))completion;

- (void)stopPoll:(int64_t)messageId inChat:(int64_t)chatId;

/// A channel met through a link or a search: known to TDLib, in neither list,
/// so not one you follow.
- (BOOL)isUnfollowedChannel:(int64_t)chatId;

/// `offer` (TGSuggestedOffer) suggests the text as a post; nil just sends it.
- (void)sendText:(NSString *)text toDirectMessagesTopic:(int64_t)topicId inChat:(int64_t)chatId
		   offer:(NSDictionary *)offer completion:(void (^)(NSString *error))completion;

- (void)suggestedPostForMessage:(int64_t)messageId
                         inChat:(int64_t)chatId
                     completion:(void (^)(NSDictionary *post, NSString *error))completion;

- (void)suitableDiscussionChatsWithCompletion:(void (^)(NSArray *chats))completion;

- (void)summarizeMessage:(int64_t)messageId
                  inChat:(int64_t)chatId
             translateTo:(NSString *)languageCode
                    tone:(NSString *)tone
              completion:(void (^)(NSString *text, NSString *error))completion;

- (void)textEntitiesInText:(NSString *)text
				completion:(void (^)(NSArray *entities))completion;

- (NSString *)titleForChat:(int64_t)chatId;

- (void)toggleDefaultSilentForChat:(int64_t)chatId on:(BOOL)on;

- (void)toggleProtectedContentForChat:(int64_t)chatId
								   on:(BOOL)on
						   completion:(void (^)(BOOL ok))completion;

- (void)toggleSavedTopicPinned:(int64_t)topicId pinned:(BOOL)pinned;

- (void)toggleTranslatableForChat:(int64_t)chatId on:(BOOL)on;

- (void)topChatsWithCompletion:(void (^)(NSArray *chats))completion;

- (void)translateMessage:(int64_t)messageId
				  inChat:(int64_t)chatId
				 toCode:(NSString *)languageCode
			  completion:(void (^)(NSString *text))completion;

- (void)translateMessageRichMessage:(int64_t)messageId
                             inChat:(int64_t)chatId
                             toCode:(NSString *)languageCode
                               tone:(NSString *)tone
                         completion:(void (^)(NSString *text, NSString *error))completion;

- (void)translateText:(NSString *)text
	   toLanguageCode:(NSString *)languageCode
				 tone:(NSString *)tone
		   completion:(void (^)(NSString *text))completion;

- (void)unpinAllDirectMessagesChatTopicMessages:(int64_t)topicId
                                         inChat:(int64_t)chatId
                                     completion:(void (^)(BOOL ok,
                                                          NSString *error))completion;

- (void)unpinAllMessagesInChat:(int64_t)chatId thread:(int64_t)threadId;

- (void)unpinMessage:(int64_t)messageId inChat:(int64_t)chatId;

- (void)userForPhone:(NSString *)phone completion:(void (^)(NSDictionary *user))completion;

- (void)userInfo:(int64_t)userId completion:(void (^)(NSDictionary *user))completion;

- (void)viewersOfMessage:(int64_t)messageId
				  inChat:(int64_t)chatId
			  completion:(void (^)(NSArray *viewers))completion;

- (void)votePoll:(int64_t)messageId inChat:(int64_t)chatId options:(NSArray *)optionIds;


- (void)setUpdatesHeld:(BOOL)held;

@end
