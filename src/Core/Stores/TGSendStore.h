//
// TGSendStore.h - outbound messages and their send state.
//
// Rebuilt from TGSendStore.mm after an accidental overwrite. The public
// surface is the same: send requests, retry, delete, scheduling, and the
// per-message state table that the failed-send mark reads.
//
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import "TGClientTypes.h"

/// The four states a tracked message can be in. `failed` carries a reason
/// and a retry flag through the notification's userInfo.
typedef NS_ENUM(NSInteger, TGSendState) {
	TGSendStateUnknown = 0,
	TGSendStateSending,
	TGSendStateSent,
	TGSendStateFailed,
};

extern NSString *const TGSendStoreMessageStateChangedNotification;
extern NSString *const TGSendStoreChatIdKey;
extern NSString *const TGSendStoreMessageIdKey;
extern NSString *const TGSendStoreOldMessageIdKey;
extern NSString *const TGSendStoreStateKey;
extern NSString *const TGSendStoreErrorKey;
extern NSString *const TGSendStoreCanRetryKey;

@interface TGSendStore : NSObject

+ (instancetype)shared;

+ (instancetype)shared;
- (instancetype)init;
- (void)sendFormattedText:(NSDictionary *)formattedText
				   toChat:(int64_t)chatId
				   thread:(int64_t)threadId
				  replyTo:(int64_t)replyToId
		  schedulingState:(NSDictionary *)schedulingState;
- (void)sendFormattedText:(NSDictionary *)formattedText
				   toChat:(int64_t)chatId
				   thread:(int64_t)threadId
				  replyTo:(int64_t)replyToId
		  schedulingState:(NSDictionary *)schedulingState
				   silent:(BOOL)silent;
- (void)sendFormattedText:(NSDictionary *)formattedText
				   toChat:(int64_t)chatId
				   thread:(int64_t)threadId
				  replyTo:(int64_t)replyToId
		  schedulingState:(NSDictionary *)schedulingState
				  options:(NSDictionary *)options;
- (void)sendText:(NSString *)text
		  toChat:(int64_t)chatId
		  thread:(int64_t)threadId
		 replyTo:(int64_t)replyToId
 schedulingState:(NSDictionary *)schedulingState;
- (void)sendText:(NSString *)text
		  toChat:(int64_t)chatId
		  thread:(int64_t)threadId
		 replyTo:(int64_t)replyToId
 schedulingState:(NSDictionary *)schedulingState
		   silent:(BOOL)silent;
- (void)sendAnimation:(NSDictionary *)animation toChat:(int64_t)chatId thread:(int64_t)threadId;
- (void)sendAnimation:(NSDictionary *)animation caption:(NSString *)caption
			  toChat:(int64_t)chatId thread:(int64_t)threadId;
- (void)sendInlineQueryResult:(NSString *)resultId
                      queryId:(int64_t)queryId
                       toChat:(int64_t)chatId
                       thread:(int64_t)threadId;
- (void)sendChecklist:(NSString *)title tasks:(NSArray *)tasks
			   toChat:(int64_t)chatId completion:(void (^)(BOOL ok, NSString *error))completion;
/// A new poll from the New Poll screen's draft (TGClient+Checklists.h).
- (void)sendPoll:(NSDictionary *)draft toChat:(int64_t)chatId
	  completion:(void (^)(BOOL ok, NSString *error))completion;
/// An Article from the rich editor: TGInputRichMessageFromBlocks's message.
/// Telegram refuses it without Premium; the error is its sentence.
- (void)sendRichMessage:(NSDictionary *)message toChat:(int64_t)chatId
			 completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)sendContactNamed:(NSString *)name phone:(NSString *)phone toChat:(int64_t)chatId;
/// The user's own contact, with their user_id, for a bot that asked for it.
- (void)sendOwnContactToChat:(int64_t)chatId;
- (void)sendGame:(NSString *)shortName ofBot:(int64_t)botId toChat:(int64_t)chatId;
/// A story as a message of its own, and an answer the poster sees under it.
- (void)forwardStory:(int32_t)storyId ofChat:(int64_t)posterId toChat:(int64_t)chatId;
- (void)sendText:(NSString *)text asReplyToStory:(int32_t)storyId ofChat:(int64_t)posterId;
- (void)sendEphemeralText:(NSString *)text toChat:(int64_t)chatId
			 receiverUserId:(int64_t)receiverUserId
			ephemeralReplyId:(NSInteger)ephemeralReplyId
				 completion:(void (^)(NSDictionary *message, NSString *error))completion;
- (void)sendLiveLocation:(NSInteger)seconds latitude:(double)latitude
			   longitude:(double)longitude toChat:(int64_t)chatId
			  completion:(void (^)(int64_t messageId))completion;
- (void)sendLocation:(double)latitude longitude:(double)longitude toChat:(int64_t)chatId;
/// Photos a channel sells for `stars`; they open once paid for.
- (void)sendPaidPhotosAtPaths:(NSArray *)paths stars:(NSInteger)stars caption:(NSString *)caption
					   toChat:(int64_t)chatId;
/// TDLib's venues around a point, from the bot the server names for it.
- (void)placesNearLatitude:(double)latitude longitude:(double)longitude query:(NSString *)query
					inChat:(int64_t)chatId completion:(void (^)(NSArray *venues))completion;
- (void)sendVenue:(NSDictionary *)venue toChat:(int64_t)chatId thread:(int64_t)threadId;
- (void)sendPhotoAlbumAtPaths:(NSArray *)paths caption:(NSString *)caption
					   toChat:(int64_t)chatId thread:(int64_t)threadId;
- (void)sendPhotoAlbumAtPaths:(NSArray *)paths caption:(NSString *)caption
				   hasSpoiler:(BOOL)hasSpoiler
					   toChat:(int64_t)chatId thread:(int64_t)threadId;
- (void)sendPhotoAtPath:(NSString *)path viewOnce:(BOOL)viewOnce toChat:(int64_t)chatId;
- (void)sendPhotoAtPath:(NSString *)path viewOnce:(BOOL)viewOnce seconds:(NSInteger)seconds
				 toChat:(int64_t)chatId;
- (void)sendQuickReplyShortcutMessages:(NSInteger)shortcutId toChat:(int64_t)chatId
							 sendingId:(int32_t)sendingId
							completion:(void (^)(NSArray *messages, NSString *error))completion;
- (void)sendRichMessageDraft:(NSString *)text toChat:(int64_t)chatId
					 topicId:(int32_t)topicId draftId:(int64_t)draftId
					 canStop:(BOOL)canStop keepOnStop:(BOOL)keepOnStop
				  completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)sendStickerWithFileId:(NSInteger)fileId toChat:(int64_t)chatId thread:(int64_t)threadId;
- (void)sendText:(NSString *)text toChat:(int64_t)chatId thread:(int64_t)threadId;
- (void)sendVideoAtPath:(NSString *)path viewOnce:(BOOL)viewOnce toChat:(int64_t)chatId;
- (void)sendVideoAtPath:(NSString *)path viewOnce:(BOOL)viewOnce seconds:(NSInteger)seconds
				 toChat:(int64_t)chatId;
- (void)sendDocumentAtPath:(NSString *)path caption:(NSString *)caption
					toChat:(int64_t)chatId thread:(int64_t)threadId;
- (void)sendAudioAtPath:(NSString *)path title:(NSString *)title
			  performer:(NSString *)performer duration:(NSInteger)seconds
				caption:(NSString *)caption toChat:(int64_t)chatId thread:(int64_t)threadId;
- (void)sendPhotoAtPath:(NSString *)path toChat:(int64_t)chatId;
- (void)sendVideoAtPath:(NSString *)path toChat:(int64_t)chatId;
- (void)sendVoiceAtPath:(NSString *)path duration:(NSInteger)seconds
				 toChat:(int64_t)chatId thread:(int64_t)threadId viewOnce:(BOOL)viewOnce;
- (void)sendVideoNoteAtPath:(NSString *)path duration:(NSInteger)seconds
					 length:(NSInteger)length toChat:(int64_t)chatId thread:(int64_t)threadId
				   viewOnce:(BOOL)viewOnce;
- (void)sendVideoNoteAtPath:(NSString *)path duration:(NSInteger)seconds
					 length:(NSInteger)length toChat:(int64_t)chatId thread:(int64_t)threadId
				   viewOnce:(BOOL)viewOnce
				   progress:(void (^)(CGFloat progress))progress
				 completion:(void (^)(BOOL sent))completion;
- (void)sendVideoNoteAtPath:(NSString *)path duration:(NSInteger)seconds
					 length:(NSInteger)length toChat:(int64_t)chatId thread:(int64_t)threadId
				   viewOnce:(BOOL)viewOnce thumbnail:(NSString *)thumbnailPath
				   progress:(void (^)(CGFloat progress))progress
				   accepted:(void (^)(int64_t messageId))accepted
				 completion:(void (^)(BOOL sent))completion;
- (void)sendVoiceAtPath:(NSString *)path duration:(NSInteger)seconds
				 toChat:(int64_t)chatId thread:(int64_t)threadId viewOnce:(BOOL)viewOnce
			   progress:(void (^)(CGFloat progress))progress
			   accepted:(void (^)(int64_t messageId))accepted
			 completion:(void (^)(BOOL sent))completion;
- (CGFloat)sendProgressForMessage:(int64_t)messageId;
- (void)cancelSendingMessage:(int64_t)messageId inChat:(int64_t)chatId;
- (void)setSchedulingState:(NSDictionary *)state forMessage:(int64_t)messageId
					inChat:(int64_t)chatId completion:(void (^)(BOOL ok))completion;
- (void)editMessageText:(int64_t)messageId
				 inChat:(int64_t)chatId
		  formattedText:(NSDictionary *)formattedText;
- (void)deleteMessages:(NSArray *)messageIds
				inChat:(int64_t)chatId
				revoke:(BOOL)revoke;
- (void)resendMessages:(NSArray *)messageIds inChat:(int64_t)chatId;
- (void)retryMessageId:(int64_t)messageId inChat:(int64_t)chatId;
/// A retry that pays the chat's current price per message, after the user
/// agreed to it; failed sends that report required_paid_message_star_count.
- (void)retryMessageId:(int64_t)messageId inChat:(int64_t)chatId paidStars:(int64_t)stars;
- (void)markSendingMessageId:(int64_t)messageId chatId:(int64_t)chatId;
- (TGSendState)stateForMessageId:(int64_t)messageId inChat:(int64_t)chatId;
- (NSString *)failureReasonForMessageId:(int64_t)messageId inChat:(int64_t)chatId;
- (BOOL)canRetryMessageId:(int64_t)messageId inChat:(int64_t)chatId;
- (void)adoptMessages:(NSArray *)messages inChat:(int64_t)chatId;
- (void)reset;
- (void)registerPendingMessage:(NSDictionary *)message inChat:(int64_t)chatId;
- (void)clientSendStateChanged:(NSNotification *)note;
- (void)applyFlattenedMessage:(NSDictionary *)message
					   chatId:(int64_t)chatId
				  oldMessageId:(int64_t)oldMessageId
				fallbackError:(NSDictionary *)fallback
					  publish:(BOOL)publish;
- (void)trimFinishedRecords;
- (void)publishState:(TGSendState)state
		   messageId:(int64_t)messageId
		 oldMessageId:(int64_t)oldMessageId
				error:(NSString *)error
			canRetry:(BOOL)canRetry
			  chatId:(int64_t)chatId;
- (NSArray *)attachmentMenuBots;
/// Those of them official offers in this chat.
- (NSArray *)attachmentMenuBotsForChat:(int64_t)chatId;
/// Whether `targets` (a menu bot's or a prepared message's allowUsers,
/// allowBots, allowGroups, allowChannels) covers this chat. `botUserId` is the
/// bot itself: its own chat goes by allowSelf when the bot has one.
- (BOOL)targets:(NSDictionary *)targets ofBot:(int64_t)botUserId coverChat:(int64_t)chatId;
- (void)toggleBotAddedToAttachmentMenu:(int64_t)botUserId
								   add:(BOOL)add
							completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)shareChatWithBotInChat:(int64_t)chatId
					 messageId:(int64_t)messageId
					  buttonId:(int32_t)buttonId
				  sharedChatId:(int64_t)sharedChatId
					 onlyCheck:(BOOL)onlyCheck
					completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)shareUsersWithBotInChat:(int64_t)chatId
					  messageId:(int64_t)messageId
					   buttonId:(int32_t)buttonId
				  sharedUserIds:(NSArray *)sharedUserIds
					  onlyCheck:(BOOL)onlyCheck
					 completion:(void (^)(BOOL ok, NSString *error))completion;

@end
