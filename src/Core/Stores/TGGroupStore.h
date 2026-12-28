//
// TGGroupStore.h - the group screens' boundary to TDLib.
//
// Members, invites, forum topics, permissions, usernames, communities,
// welcomes and message import all live here; the group screens never import
// TGClient.h. The request bodies are in the TGGroupStore+*.m files.
//
#import <Foundation/Foundation.h>
#import "TGClientTypes.h"

/// The status word a member record names: owner, administrator, member,
/// restricted, banned or left.
/// Whether Promote / Dismiss Admin is offered on a member. A supergroup
/// leaves it to the admin's rights; in a basic group an admin who is not
/// the owner may only promote someone they invited (official's
/// legacyGroupMember invitedBy check).
FOUNDATION_EXPORT BOOL TGGroupMemberCanBePromoted(int64_t chatId, BOOL iAmOwner, BOOL theyAreAdmin,
		int64_t inviterId, int64_t myId);

FOUNDATION_EXPORT NSString *TGGroupMemberStatusName(NSDictionary *status);

/// The lines of the card in front of an invite link: "count", "mark" (scam or
/// fake), "note" (admins have to approve) and "button".
FOUNDATION_EXPORT NSDictionary *TGInviteCardTexts(NSDictionary *card);

@interface TGGroupStore : NSObject

+ (instancetype)shared;

- (void)forumTopicsForChat:(int64_t)chatId completion:(void (^)(NSArray *))completion;
/// The list this account last saw for the forum, from disk, or nil. TDLib
/// asks the server for topics every time (7 s on a cold iPod touch 4), so
/// the list opens on this and the answer replaces it.
- (NSArray *)savedForumTopicsForChat:(int64_t)chatId;

/// The offsets of the page after `result` (a TDLib forumTopics), or nil when
/// it was the last: a page shorter than `pageSize` or zero next offsets.
FOUNDATION_EXPORT NSDictionary *TGForumTopicsNextOffset(NSDictionary *result, NSInteger pageSize);
- (void)toggleGeneralForumTopicHidden:(BOOL)hidden
                               inChat:(int64_t)chatId
                           completion:(void (^)(BOOL, NSString *))completion;
- (void)createForumTopicInChat:(int64_t)chatId
						  name:(NSString *)name
				   iconColour:(NSInteger)colour
				  iconEmojiId:(int64_t)iconEmojiId
				   completion:(void (^)(int64_t threadId, NSString *name))completion;
- (void)forumTopicDefaultIconsWithCompletion:(void (^)(NSArray *))completion;
- (void)toggleForumTopic:(int64_t)threadId inChat:(int64_t)chatId pinned:(BOOL)pinned;
- (void)toggleForumTopic:(int64_t)threadId inChat:(int64_t)chatId closed:(BOOL)closed;
- (void)deleteForumTopic:(int64_t)threadId inChat:(int64_t)chatId;
- (void)setForumTopicIcon:(int64_t)iconEmojiId
				 threadId:(int64_t)threadId
				   inChat:(int64_t)chatId
			   completion:(void (^)(BOOL ok))completion;
- (void)renameForumTopic:(int64_t)threadId
				   inChat:(int64_t)chatId
					 name:(NSString *)name
			 iconEmojiId:(int64_t)iconEmojiId
			  completion:(void (^)(BOOL ok))completion;
- (void)readAllForumTopicMentionsInChat:(int64_t)chatId
                                  topic:(int64_t)threadId
                             completion:(void (^)(BOOL, NSString *))completion;
- (void)readAllForumTopicPollVotesInChat:(int64_t)chatId
                                   topic:(int64_t)threadId
                              completion:(void (^)(BOOL, NSString *))completion;
- (void)readAllForumTopicReactionsInChat:(int64_t)chatId
                                  topic:(int64_t)threadId
                             completion:(void (^)(BOOL))completion;
- (void)forumTopic:(int64_t)threadId
            inChat:(int64_t)chatId
        completion:(void (^)(NSDictionary *))completion;
- (void)forumTopicLinkForTopic:(int64_t)threadId
                         inChat:(int64_t)chatId
                     completion:(void (^)(NSString *))completion;
- (void)setForumTopicNotificationSettings:(NSDictionary *)settings
                                    topic:(int64_t)threadId
                                   inChat:(int64_t)chatId
                               completion:(void (^)(BOOL, NSString *))completion;
- (void)setPinnedForumTopics:(NSArray *)topicIds
                      inChat:(int64_t)chatId
                  completion:(void (^)(BOOL, NSString *))completion;
- (void)antiSpamFalsePositiveCandidatesForChat:(int64_t)chatId
									completion:(void (^)(NSArray *, NSString *))completion;
- (void)reportAntiSpamFalsePositiveInChat:(int64_t)chatId
								messageId:(int64_t)messageId
							   completion:(void (^)(BOOL, NSString *))completion;
- (void)setDefaultChannelAdministratorRightsPreset:(NSString *)preset
										completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)setDefaultGroupAdministratorRightsPreset:(NSString *)preset
									  completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)setCommunityName:(int64_t)communityId
                    name:(NSString *)name
              completion:(void (^)(BOOL, NSString *))completion;
- (void)setCommunityPermissions:(int64_t)communityId
                  canEditChatList:(BOOL)canEditChatList
                      completion:(void (^)(BOOL, NSString *))completion;
- (void)setCommunityPhoto:(int64_t)communityId
                     path:(NSString *)path
               completion:(void (^)(BOOL, NSString *))completion;
- (void)deleteCommunity:(int64_t)communityId
             completion:(void (^)(BOOL, NSString *))completion;
- (void)suitableCommunityChatsWithCompletion:(void (^)(NSArray *chatIds, NSString *error))completion;
- (void)communityAdministrators:(int64_t)communityId
                     completion:(void (^)(NSArray *admins, NSString *error))completion;
- (void)communityBannedMembers:(int64_t)communityId
                         query:(NSString *)query
                        offset:(int32_t)offset
                         limit:(int32_t)limit
                    completion:(void (^)(NSArray *members, NSString *error))completion;
- (void)communityAddChatRequests:(int64_t)communityId
                          offset:(NSString *)offset
                           limit:(int32_t)limit
                      completion:(void (^)(NSArray *requests, NSString *error))completion;
- (void)processCommunityAddChatRequest:(int64_t)communityId
                                chatId:(int64_t)chatId
                               approve:(BOOL)approve
                            completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)processCommunityAddChatRequests:(int64_t)communityId
                                approve:(BOOL)approve
                             completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)setCommunity:(int64_t)communityId
      chatsCollapsed:(BOOL)collapsed
          completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)setCommunity:(int64_t)communityId
               muted:(BOOL)muted
          completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)setCommunity:(int64_t)communityId
              userId:(int64_t)userId
              banned:(BOOL)banned
          completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)setCommunity:(int64_t)communityId
              userId:(int64_t)userId
         adminRights:(NSDictionary *)rights
          completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)communityMemberChats:(int64_t)communityId
                      userId:(int64_t)userId
                  completion:(void (^)(NSArray *chatIds, NSString *error))completion;
/// What a group calls its people, user id -> {"role", "tag"}: its owner and
/// administrators, and in a basic group every member with a tag (a
/// supergroup's plain members carry theirs on the message). nil on an error.
- (void)ranksOfChat:(int64_t)chatId completion:(void (^)(NSDictionary *ranks))completion;
/// The last answer for this chat, so a chat opened again draws tags at once.
- (NSDictionary *)cachedRanksOfChat:(int64_t)chatId;
- (void)administratorsOfChat:(int64_t)chatId
				  completion:(void (^)(NSArray *admins))completion;
- (void)setMember:(int64_t)userId
		   inChat:(int64_t)chatId
		   status:(NSString *)status
	   completion:(void (^)(BOOL ok))completion;
- (void)setAdminRights:(NSDictionary *)rights
		   customTitle:(NSString *)customTitle
			   forUser:(int64_t)userId
				inChat:(int64_t)chatId
			completion:(void (^)(BOOL ok, NSString *error))completion;
/// A bot link's answer: with `rights` the bot becomes an admin, without them a
/// member; `parameter` goes to it as /start. nil error is success.
- (void)addBot:(int64_t)botId toChat:(int64_t)chatId parameter:(NSString *)parameter
		rights:(NSDictionary *)rights completion:(void (^)(NSString *error))completion;
- (void)bannedMembersOfChat:(int64_t)chatId
				 completion:(void (^)(NSArray *members))completion;
/// The group's own chatPermissions and whether it is a forum, from getChat.
- (void)permissionsOfChat:(int64_t)chatId
			   completion:(void (^)(NSDictionary *permissions, BOOL forum))completion;
/// Official's exceptions: members restricted below the group's permissions.
- (void)restrictedMembersOfChat:(int64_t)chatId
					 completion:(void (^)(NSArray *members))completion;
/// The group's own chatPermissions, every flag as given.
- (void)setChatPermissions:(NSDictionary *)permissions
					inChat:(int64_t)chatId
				completion:(void (^)(BOOL ok, NSString *error))completion;
/// chatMemberStatusRestricted: what this member may still do, until a unix
/// time (0 is forever).
- (void)restrictMember:(int64_t)userId
				inChat:(int64_t)chatId
		   permissions:(NSDictionary *)permissions
				 until:(int32_t)until
			completion:(void (^)(BOOL ok, NSString *error))completion;
/// nil allows every reaction, an empty list none, else exactly these emoji.
/// maxCount is how many different reactions a post may carry, kept to 1...11.
- (void)setAvailableReactions:(NSArray *)emojis
					 maxCount:(NSInteger)maxCount
					   inChat:(int64_t)chatId
				   completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)setSlowModeDelay:(NSInteger)seconds
				  inChat:(int64_t)chatId
			  completion:(void (^)(BOOL ok, NSString *error))completion;
/// The boost count a user needs to bypass the group's restrictions, 0 for off.
- (void)setUnrestrictBoostCount:(NSInteger)count
						 inChat:(int64_t)chatId
					 completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)deleteChatMessagesBySender:(NSDictionary *)sender
							inChat:(int64_t)chatId
							revoke:(BOOL)revoke;
- (void)banMember:(int64_t)userId
		   inChat:(int64_t)chatId
   revokeMessages:(BOOL)revokeMessages
	   completion:(void (^)(BOOL ok))completion;
- (void)canTransferOwnershipWithCompletion:
		(void (^)(NSString *result, NSInteger retryAfter,
				  NSString *error))completion;
- (void)hasPasswordWithCompletion:(void (^)(BOOL, NSString *))completion;
- (void)transferOwnershipOfChat:(int64_t)chatId
						 toUser:(int64_t)userId
					   password:(NSString *)password
					 completion:(void (^)(BOOL ok))completion;
/// addCommunityChat / removeCommunityChat; the error is the server's.
- (void)addChat:(int64_t)chatId toCommunity:(int64_t)communityId
		 hidden:(BOOL)hidden completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)removeChat:(int64_t)chatId fromCommunity:(int64_t)communityId
		completion:(void (^)(BOOL ok, NSString *error))completion;
/// getJoinedCommunities: the ids; each community arrives as updateCommunity.
- (void)joinedCommunitiesWithCompletion:(void (^)(NSArray *communityIds))completion;
- (void)createCommunity:(NSString *)name
                 chatId:(int64_t)chatId
                 hidden:(BOOL)hidden
             completion:(void (^)(int64_t, NSString *))completion;
- (void)reorderSupergroupActiveUsernames:(NSArray *)usernames
								  inChat:(int64_t)chatId
							  completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)setChatPermissionsFromPreset:(NSString *)preset
							   inChat:(int64_t)chatId
						  completion:(void (^)(BOOL ok))completion;
- (void)convertSupergroupToBroadcastInChat:(int64_t)chatId
								completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)welcomeMessagesOfChat:(int64_t)chatId
				   completion:(void (^)(NSArray *welcomes))completion;
- (void)clearAllWelcomeMessagesInChat:(int64_t)chatId;
- (void)deleteWelcomeMessage:(int64_t)messageId inChat:(int64_t)chatId;
- (void)addWelcomeMessageToChat:(int64_t)chatId
						   text:(NSString *)text
					 completion:(void (^)(BOOL ok))completion;
- (void)setWelcomeMessage:(int64_t)messageId
				   inChat:(int64_t)chatId
					 text:(NSString *)text
			   completion:(void (^)(BOOL ok))completion;
- (void)searchMembersInChat:(int64_t)chatId
					  query:(NSString *)query
				 completion:(void (^)(NSArray *members))completion;
- (void)availableMessageSendersInChat:(int64_t)chatId
						   completion:(void (^)(NSArray *senders))completion;
- (void)setMessageSender:(NSDictionary *)sender
				  inChat:(int64_t)chatId
			  completion:(void (^)(BOOL ok))completion;
- (void)setDirectMessagesEnabled:(BOOL)enabled
					   paidStars:(NSInteger)paidStars
						  inChat:(int64_t)chatId
					  completion:(void (^)(BOOL ok))completion;
- (void)deleteChatMessagesByDate:(int64_t)chatId
						 minDate:(NSInteger)minDate
						 maxDate:(NSInteger)maxDate
						  revoke:(BOOL)revoke;
- (void)setSupergroupCustomEmojiStickerSet:(int64_t)setId
									inChat:(int64_t)chatId
								completion:(void (^)(BOOL))completion;
- (void)setSupergroupStickerSet:(int64_t)setId
						inChat:(int64_t)chatId
					completion:(void (^)(BOOL))completion;
- (void)messageFileTypeForHead:(NSString *)head
					completion:(void (^)(NSDictionary *fileType))completion;
- (void)importConfirmationTextForChat:(int64_t)chatId
						   completion:(void (^)(NSString *text))completion;
- (void)importMessagesFromFile:(NSString *)path
				 attachedFiles:(NSArray *)attachedPaths
					  intoChat:(int64_t)chatId
					completion:(void (^)(BOOL ok))completion;
- (void)inviteLinksForChat:(int64_t)chatId
				completion:(void (^)(NSArray *links))completion;
- (void)createInviteLinkForChat:(int64_t)chatId
						   name:(NSString *)name
					memberLimit:(NSInteger)memberLimit
					 completion:(void (^)(NSString *link))completion;
- (void)editSubscriptionInviteLink:(NSString *)link
							inChat:(int64_t)chatId
							  name:(NSString *)name
						completion:(void (^)(BOOL ok))completion;
- (void)editInviteLink:(NSString *)link
				inChat:(int64_t)chatId
				  name:(NSString *)name
			expiration:(NSInteger)expiration
		   memberLimit:(NSInteger)memberLimit
		   joinRequest:(BOOL)joinRequest
			completion:(void (^)(BOOL ok))completion;
- (void)deleteRevokedInviteLink:(NSString *)link
						 inChat:(int64_t)chatId
					 completion:(void (^)(BOOL ok))completion;
- (void)replacePrimaryInviteLinkForChat:(int64_t)chatId
							 completion:(void (^)(NSString *link))completion;
- (void)revokeInviteLink:(NSString *)link
				  inChat:(int64_t)chatId
			  completion:(void (^)(BOOL ok))completion;
- (void)membersOfInviteLink:(NSString *)link
					 inChat:(int64_t)chatId
				 completion:(void (^)(NSArray *members))completion;
- (void)inviteLinkCountsForChat:(int64_t)chatId
					 completion:(void (^)(NSArray *counts))completion;
- (void)createSubscriptionInviteLink:(int64_t)chatId
								name:(NSString *)name
							   stars:(NSInteger)stars
							  period:(NSInteger)period
						  completion:(void (^)(NSString *link))completion;
- (void)deleteAllRevokedInviteLinks:(int64_t)chatId
							creator:(int64_t)creatorId
						 completion:(void (^)(BOOL ok))completion;
- (void)supergroupSettingsForChat:(int64_t)chatId
						completion:(void (^)(NSDictionary *settings))completion;
- (void)supergroupFlagsForChat:(int64_t)chatId
					completion:(void (^)(BOOL signMessages, BOOL joinToSend,
										 BOOL allHistory, BOOL ok))completion;
- (void)setChat:(int64_t)chatId
		  title:(NSString *)title
	 completion:(void (^)(BOOL ok))completion;
- (void)setChat:(int64_t)chatId
	description:(NSString *)description
	 completion:(void (^)(BOOL ok))completion;
- (void)setChat:(int64_t)chatId
	photoAtPath:(NSString *)path
	 completion:(void (^)(BOOL ok))completion;
- (void)upgradeGroupToSupergroup:(int64_t)chatId
					  completion:(void (^)(int64_t newChatId))completion;
- (void)toggleSupergroupUsernameIsActive:(NSString *)username
								  inChat:(int64_t)chatId
								isActive:(BOOL)isActive
							  completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)setChatSignMessages:(int64_t)chatId
						 on:(BOOL)on
				 completion:(void (^)(BOOL ok))completion;
- (void)setChatJoinToSendMessages:(int64_t)chatId
							   on:(BOOL)on
					   completion:(void (^)(BOOL ok))completion;
- (void)setSupergroupAllHistoryAvailable:(int64_t)chatId
									  on:(BOOL)on
							  completion:(void (^)(BOOL ok))completion;
- (void)setChat:(int64_t)chatId
	aggressiveAntiSpam:(BOOL)on
			 completion:(void (^)(BOOL, NSString *))completion;
- (void)aggressiveAntiSpamForChat:(int64_t)chatId
					   completion:(void (^)(BOOL on, BOOL canToggle,
											NSString *error))completion;
/// What is behind an invite link before joining it: "title", "about",
/// "members", "memberIds", "isChannel", "needsRequest", "photoId", "colourId",
/// "verified", "scam", "fake" and "chatId" (set when the chat can be opened
/// without joining). Nil with the reason when the link is dead.
- (void)checkInviteLink:(NSString *)link
			 completion:(void (^)(NSDictionary *card, NSString *error))completion;
- (void)joinChatByInviteLink:(NSString *)inviteLink
				  completion:(void (^)(int64_t chatId, BOOL requestSent, NSString *error))completion;
/// With a guard bot on the chat, `guard` gets its Mini App to open.
- (void)joinChatByInviteLink:(NSString *)inviteLink
					   guard:(void (^)(int64_t botId, NSString *url))guard
				  completion:(void (^)(int64_t chatId, BOOL requestSent, NSString *error))completion;
- (void)setSupergroupHiddenMembersInChat:(int64_t)chatId
									 on:(BOOL)on
							 completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)setSupergroupForumInChat:(int64_t)chatId
							  on:(BOOL)on
					  completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)setSupergroupJoinByRequestInChat:(int64_t)chatId
									 on:(BOOL)on
						   guardBotUserId:(int64_t)guardBotUserId
							 completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)setSupergroupAutomaticTranslationInChat:(int64_t)chatId
											 on:(BOOL)on
									 completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)deleteChat:(int64_t)chatId;

/// Joins or leaves, and nothing else: the history stays.
- (void)setChat:(int64_t)chatId joined:(BOOL)joined;
- (void)deleteChatForEveryone:(int64_t)chatId completion:(void (^)(NSString *error))completion;
- (void)setSupergroupUsername:(NSString *)username
					   inChat:(int64_t)chatId
				   completion:(void (^)(BOOL ok, NSString *error))completion;
- (void)disableAllSupergroupUsernamesInChat:(int64_t)chatId
								 completion:(void (^)(BOOL ok, NSString *error))completion;

- (void)setMemberTag:(NSString *)tag
			  forUser:(int64_t)userId
			   inChat:(int64_t)chatId
		   completion:(void (^)(BOOL ok))completion;

- (void)inviteLink:(NSString *)link
			inChat:(int64_t)chatId
		completion:(void (^)(NSDictionary *info))completion;

/// Seconds until slow mode lets this account post again in a supergroup
/// (getSupergroup is_slow_mode_enabled, getSupergroupFullInfo
/// slow_mode_delay_expires_in); 0 when it may post now or slow mode is off.
- (void)slowModeWaitForChat:(int64_t)chatId completion:(void (^)(double seconds))completion;

@end
