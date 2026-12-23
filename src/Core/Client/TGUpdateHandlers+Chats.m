//
// TGUpdateHandlers+Chats.m - one family of update* branches.
//
#import "TGUpdateHandlers.h"
#import "TGUpdateHandlersSupport.h"
#import "TGClient.h"
#import "TGClientInternal.h"
#import "TGState.h"
#import "TGTransport.h"
#import "TGUpdateRouter.h"
#import "TGAccountSession.h"
#import "TGOptions.h"
#import "TGBase64.h"
#import "TGCall.h"
#import "TGMessageFlatten.h"
#import "TGNativeDict.h"
#include "TGUpdateType.h"

@interface TGClient (TGUpdateHandlerPrivate)
- (void)markSavedMessagesRow;
@end

@implementation TGUpdateHandlers (Chats)

- (void)applyUnreadMessageCount:(NSInteger)count isMainList:(BOOL)mainList {
	if (!mainList)
		return;
	[self.client recordActiveAccountUnreadCount:count];
	[[NSNotificationCenter defaultCenter]
			postNotificationName:TGUnreadTotalChangedNotification object:self
						userInfo:@{@"count" : @(count)}];
}

- (BOOL)handleChatsUpdates:(NSString *)type kind:(TGUpdateType)kind obj:(NSDictionary *)obj {
	switch (kind){
	case TGUpdateNewChat: {
		[self.client mergeChat:obj[@"chat"]];
		return YES;
	}
	case TGUpdateChatReplyMarkup: {
		// A bot's keyboard arrived on a chat or was taken off it. The message
		// rides along whole, so the keyboard is read from it here.
		NSNumber *chatId = obj[@"chat_id"];
		NSMutableDictionary *chat = chatId ? [self ensureChatRowForId:[chatId longLongValue]] : nil;
		NSDictionary *message = [obj[@"reply_markup_message"] isKindOfClass:NSDictionary.class]
				? obj[@"reply_markup_message"] : nil;
		if (chat) {
			chat[@"replyMarkupMessageId"] = message[@"id"] ?: @0;
			chat[@"replyKeyboard"] = TGChatKeyboardOfMessage(message)
					?: [NSNull null];
		}
		if (chatId)
			[[NSNotificationCenter defaultCenter]
					postNotificationName:TGChatReplyMarkupChangedNotification
								  object:nil userInfo:@{@"chatId" : chatId}];
		return YES;
	}
	case TGUpdateChatLastMessage:
	case TGUpdateChatPosition:
	case TGUpdateChatTitle:
	case TGUpdateChatPhoto:
	case TGUpdateChatDraftMessage:
	case TGUpdateChatIsMarkedAsUnread:
	case TGUpdateChatIsMarkedAsSpam:
	case TGUpdateChatUnreadMentionCount:
	case TGUpdateChatUnreadReactionCount:
	case TGUpdateChatReadInbox:
	case TGUpdateChatReadOutbox:
	case TGUpdateChatUnreadPollVoteCount:
	case TGUpdateChatAddedToList:
	case TGUpdateChatRemovedFromList:
	case TGUpdateChatNotificationSettings: {
		[self.client applyChatUpdate:obj];
		return YES;
	}
	case TGUpdateChatPermissions:
	case TGUpdateChatMessageAutoDeleteTime:
	case TGUpdateChatOnlineMemberCount:
	case TGUpdateChatVideoChat: {
		// Group-level facts the profile shows. They are chat fields, not full
		// info, so they are merged here and the screen is told the same way a
		// full record tells it.
		[self.client applyChatUpdate:obj];
		NSNumber *chatId = obj[@"chat_id"];
		if (chatId)
			[[NSNotificationCenter defaultCenter]
					postNotificationName:TGFullInfoChangedNotification object:self
								userInfo:@{@"kind" : @"chat", @"id" : chatId}];
		return YES;
	}
	// Chat fields nothing draws yet - block list, protected content, the
	// scheduled bar, view-as-topics, translation, reactions, theme, accent
	// colours, send-as, welcome messages, background. Merged into the row so
	// the screen that starts reading one is already fed, and told the same
	// way the group facts are told: an open profile re-reads.
	case TGUpdateChatBlockList:
	case TGUpdateChatHasProtectedContent:
	case TGUpdateChatTextCompositionParameters:
	case TGUpdateChatHasScheduledMessages:
	case TGUpdateChatViewAsTopics:
	case TGUpdateChatIsTranslatable:
	case TGUpdateChatHasWelcomeMessages:
	case TGUpdateChatAvailableReactions:
	case TGUpdateChatTheme:
	case TGUpdateChatAccentColors:
	case TGUpdateChatMessageSender:
	case TGUpdateChatWelcomeMessages:
	case TGUpdateChatBackground: {
		[self.client applyChatUpdate:obj];
		NSNumber *chatId = obj[@"chat_id"];
		if (chatId)
			[[NSNotificationCenter defaultCenter]
					postNotificationName:TGFullInfoChangedNotification object:self
								userInfo:@{@"kind" : @"chat", @"id" : chatId}];
		return YES;
	}
	case TGUpdateMessageReaction:
	case TGUpdateMessageReactions:
	case TGUpdateMessageLiveLocationViewed:
	case TGUpdateAnimatedEmojiMessageClicked: {
		// Who reacted, who watched, what was tapped: all fields of the
		// message, so the open chat re-reads it - coalesced, the way a crowd
		// reacting to a channel post stays one nudge per chat.
		if (self.client.updateCoalescer)
			[self.client.updateCoalescer markMessageDirty:[obj[@"message_id"] longLongValue]
											inChat:[obj[@"chat_id"] longLongValue]];
		[[TGUpdateRouter shared] noteMessagesChangedInChat:[obj[@"chat_id"] longLongValue]];
		return YES;
	}
	case TGUpdateActiveLiveLocationMessages: {
		// The list of running live locations moved; every rider nudges its
		// own chat, the same shape a content change arrives in.
		for (NSDictionary *m in obj[@"messages"]){
			if (self.client.updateCoalescer)
				[self.client.updateCoalescer markMessageDirty:[m[@"message_id"] longLongValue]
												inChat:[m[@"chat_id"] longLongValue]];
		}
		return YES;
	}
	case TGUpdateUnreadMessageCount: {
		// The one global counter in the app: the badge. The update fires per
		// chat list, and only the main list's total is the badge's number -
		// a folder's slice shrinking it would be a lie. A missing or null
		// chat_list is the main list; zero in the field is a real count and
		// goes out as one.
		id list = obj[@"chat_list"];
		BOOL mainList = !list || [list isKindOfClass:[NSNull class]];
		if (!mainList && [list isKindOfClass:NSDictionary.class])
			mainList = [list[@"@type"] isEqualToString:@"chatListMain"];
		[self applyUnreadMessageCount:[obj[@"unread_unmuted_count"] integerValue] isMainList:mainList];
		return YES;
	}
	case TGUpdateSavedMessagesTopic:
	case TGUpdateSavedMessagesTopicCount:
	case TGUpdateSavedMessagesTags: {
		// The whole chat's tag labels name the tag chips under messages
		// (official ChatMessageReactionsFooterContentNode savedMessageTags).
		if (kind == TGUpdateSavedMessagesTags && ![obj[@"saved_messages_topic_id"] longLongValue]) {
			NSDictionary *tags = [obj[@"tags"] isKindOfClass:NSDictionary.class] ? obj[@"tags"] : nil;
			self.client.savedTagLabels = TGSavedTagLabels(tags[@"tags"]);
		}
		// A Saved Messages topic arrived, moved, or got a label: asked for by
		// loadSavedMessagesTopics, changing while the topics screen is open.
		// The tags update patches the row the tag belonged to.
		NSDictionary *topic = obj[@"topic"];
		// The topic's own draft (savedMessagesTopic.draft_message) fills the
		// composer when the topic opens.
		if (kind == TGUpdateSavedMessagesTopic && [topic isKindOfClass:NSDictionary.class] &&
				[topic[@"id"] longLongValue])
			[self.client rememberDraft:TGDraftMessageText(topic[@"draft_message"])
								inChat:[self.client.me[@"id"] longLongValue]
								thread:[topic[@"id"] longLongValue]];
		NSString *topicId = [topic[@"id"] isKindOfClass:NSString.class] ?
				topic[@"id"] : [@(topic[@"id"] ? [topic[@"id"] longLongValue] : 0) stringValue];
		if (topicId && !self.client.savedTopicsById)
			self.client.savedTopicsById = [NSMutableDictionary dictionary];
		if (topicId && self.client.savedTopicsById){
			NSMutableDictionary *row = self.client.savedTopicsById[topicId] ?:
					[NSMutableDictionary dictionary];
			row[@"id"] = @(topicId.length ? [topicId longLongValue] : 0);
			NSString *type = topic[@"type"][@"@type"] ?: @"";
			NSString *title = @"Forwarded from";
			if ([type isEqualToString:@"savedMessagesTopicTypeMyNotes"])
				title = @"My Notes";
			else if ([type isEqualToString:@"savedMessagesTopicTypeAuthorHidden"])
				title = @"Author Hidden";
			else if ([type isEqualToString:@"savedMessagesTopicTypeSavedFromChat"]){
				NSString *chatTitle = [[TGClient shared] titleForChat:
						[topic[@"type"][@"chat_id"] longLongValue]];
				title = chatTitle.length ? chatTitle : @"Chat";
			}
			row[@"title"] = title;
			NSString *text = TGFlattenMessage(topic[@"last_message"])[@"text"];
			row[@"text"] = text ?: @"";
			if (topic[@"date"] && topic[@"date"] != [NSNull null])
				row[@"date"] = topic[@"date"];
			row[@"pinned"] = topic[@"is_pinned"];
			row[@"order"] = topic[@"order"];
			self.client.savedTopicsById[topicId] = row;
		}
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGSavedTopicsChangedNotification object:self];
		return YES;
	}
	// Three that used to sit in the marker block and now have somewhere to go.

	default:
		break;
	}
	return NO;
}

- (NSMutableDictionary *)ensureChatRowForId:(int64_t)chatId {
	if (chatId == 0)
		return nil;
	NSNumber *key = @(chatId);
	NSMutableDictionary *info = self.client.chatsById[key];
	if (!info) {
		info = [NSMutableDictionary dictionary];
		info[@"id"] = key;
		self.client.chatsById[key] = info;
	}
	return info;
}

- (void)finishChatRowUpdate:(int64_t)chatId {
	if (chatId == 0)
		return;
	if (self.client.updateCoalescer) {
		[self.client.updateCoalescer markChatDirty:chatId];
		[self.client.updateCoalescer markOrderDirty];
	}
	[self.client rebuildChats];
}

- (BOOL)handleNativeChatsEvent:(TGNativeTypeId)typeId data:(const void *)data {
	switch (typeId) {
	case TG_TYPE_updateChatTitle: {
		const TGNative_updateChatTitle *u = (const TGNative_updateChatTitle *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info && u->title)
			info[@"title"] = @(u->title);
		[self finishChatRowUpdate:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateChatPhoto: {
		const TGNative_updateChatPhoto *u = (const TGNative_updateChatPhoto *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info) {
			if (u->photo.small.id > 0)
				info[@"photoFileId"] = @(u->photo.small.id);
			else
				[info removeObjectForKey:@"photoFileId"];
		}
		[self finishChatRowUpdate:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateChatIsMarkedAsUnread: {
		const TGNative_updateChatIsMarkedAsUnread *u = (const TGNative_updateChatIsMarkedAsUnread *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info)
			info[@"markedUnread"] = @(u->is_marked_as_unread != 0);
		[self finishChatRowUpdate:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateChatIsMarkedAsSpam: {
		const TGNative_updateChatIsMarkedAsSpam *u = (const TGNative_updateChatIsMarkedAsSpam *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info)
			info[@"markedAsSpam"] = @(u->is_marked_as_spam != 0);
		[self finishChatRowUpdate:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateChatReadInbox: {
		const TGNative_updateChatReadInbox *u = (const TGNative_updateChatReadInbox *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info) {
			info[@"unread"] = @(u->unread_count);
			info[@"readInbox"] = @(u->last_read_inbox_message_id);
		}
		[self finishChatRowUpdate:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateChatReadOutbox: {
		const TGNative_updateChatReadOutbox *u = (const TGNative_updateChatReadOutbox *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info)
			info[@"readOutbox"] = @(u->last_read_outbox_message_id);
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGChatReadOutboxChangedNotification
							  object:self.client
							userInfo:@{@"chatId" : @(u->chat_id)}];
		[self finishChatRowUpdate:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateChatPosition: {
		const TGNative_updateChatPosition *u = (const TGNative_updateChatPosition *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info) {
			if (u->position.list.type_id == TG_TYPE_chatListArchive) {
				info[@"archiveOrder"] = @(u->position.order);
			} else if (u->position.list.type_id == TG_TYPE_chatListMain) {
				info[@"order"] = @(u->position.order);
				info[@"isPinned"] = @(u->position.is_pinned != 0);
				info[@"archiveOrder"] = @0;
			}
		}
		[self finishChatRowUpdate:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateChatRemovedFromList: {
		const TGNative_updateChatRemovedFromList *u = (const TGNative_updateChatRemovedFromList *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info) {
			if (u->chat_list.type_id == TG_TYPE_chatListArchive)
				info[@"archiveOrder"] = @0;
			else if (u->chat_list.type_id == TG_TYPE_chatListMain)
				info[@"order"] = @0;
		}
		[self finishChatRowUpdate:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateChatAddedToList: {
		const TGNative_updateChatAddedToList *u = (const TGNative_updateChatAddedToList *)data;
		[self ensureChatRowForId:u->chat_id];
		[self finishChatRowUpdate:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateChatUnreadMentionCount: {
		const TGNative_updateChatUnreadMentionCount *u = (const TGNative_updateChatUnreadMentionCount *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info)
			info[@"unreadMentions"] = @(u->unread_mention_count);
		[self finishChatRowUpdate:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateChatUnreadReactionCount: {
		const TGNative_updateChatUnreadReactionCount *u = (const TGNative_updateChatUnreadReactionCount *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info)
			info[@"unreadReactions"] = @(u->unread_reaction_count);
		[self finishChatRowUpdate:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateChatUnreadPollVoteCount: {
		const TGNative_updateChatUnreadPollVoteCount *u = (const TGNative_updateChatUnreadPollVoteCount *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info)
			info[@"unreadPollVotes"] = @(u->unread_poll_vote_count);
		[self finishChatRowUpdate:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateChatMessageAutoDeleteTime: {
		const TGNative_updateChatMessageAutoDeleteTime *u = (const TGNative_updateChatMessageAutoDeleteTime *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info)
			info[@"autoDeleteTime"] = @(u->message_auto_delete_time);
		[self finishChatRowUpdate:u->chat_id];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFullInfoChangedNotification object:self
							userInfo:@{@"kind" : @"chat", @"id" : @(u->chat_id)}];
		return YES;
	}
	case TG_TYPE_updateChatOnlineMemberCount: {
		const TGNative_updateChatOnlineMemberCount *u = (const TGNative_updateChatOnlineMemberCount *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info)
			info[@"onlineMembers"] = @(u->online_member_count);
		[self finishChatRowUpdate:u->chat_id];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFullInfoChangedNotification object:self
							userInfo:@{@"kind" : @"chat", @"id" : @(u->chat_id)}];
		return YES;
	}
	case TG_TYPE_updateChatHasProtectedContent: {
		const TGNative_updateChatHasProtectedContent *u = (const TGNative_updateChatHasProtectedContent *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info)
			info[@"hasProtectedContent"] = @(u->has_protected_content != 0);
		[self finishChatRowUpdate:u->chat_id];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFullInfoChangedNotification object:self
							userInfo:@{@"kind" : @"chat", @"id" : @(u->chat_id)}];
		return YES;
	}
	case TG_TYPE_updateChatHasScheduledMessages: {
		const TGNative_updateChatHasScheduledMessages *u = (const TGNative_updateChatHasScheduledMessages *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info)
			info[@"hasScheduledMessages"] = @(u->has_scheduled_messages != 0);
		[self finishChatRowUpdate:u->chat_id];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFullInfoChangedNotification object:self
							userInfo:@{@"kind" : @"chat", @"id" : @(u->chat_id)}];
		return YES;
	}
	case TG_TYPE_updateChatViewAsTopics: {
		const TGNative_updateChatViewAsTopics *u = (const TGNative_updateChatViewAsTopics *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info)
			info[@"viewAsTopics"] = @(u->view_as_topics != 0);
		[self finishChatRowUpdate:u->chat_id];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFullInfoChangedNotification object:self
							userInfo:@{@"kind" : @"chat", @"id" : @(u->chat_id)}];
		return YES;
	}
	case TG_TYPE_updateChatIsTranslatable: {
		const TGNative_updateChatIsTranslatable *u = (const TGNative_updateChatIsTranslatable *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info)
			info[@"isTranslatable"] = @(u->is_translatable != 0);
		[self finishChatRowUpdate:u->chat_id];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFullInfoChangedNotification object:self
							userInfo:@{@"kind" : @"chat", @"id" : @(u->chat_id)}];
		return YES;
	}
	case TG_TYPE_updateChatHasWelcomeMessages: {
		const TGNative_updateChatHasWelcomeMessages *u = (const TGNative_updateChatHasWelcomeMessages *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info)
			info[@"hasWelcomeMessages"] = @(u->has_welcome_messages != 0);
		[self finishChatRowUpdate:u->chat_id];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFullInfoChangedNotification object:self
							userInfo:@{@"kind" : @"chat", @"id" : @(u->chat_id)}];
		return YES;
	}
	case TG_TYPE_updateMessageReaction: {
		const TGNative_updateMessageReaction *u = (const TGNative_updateMessageReaction *)data;
		if (self.client.updateCoalescer)
			[self.client.updateCoalescer markMessageDirty:u->message_id inChat:u->chat_id];
		[[TGUpdateRouter shared] noteMessagesChangedInChat:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateMessageReactions: {
		const TGNative_updateMessageReactions *u = (const TGNative_updateMessageReactions *)data;
		if (self.client.updateCoalescer)
			[self.client.updateCoalescer markMessageDirty:u->message_id inChat:u->chat_id];
		[[TGUpdateRouter shared] noteMessagesChangedInChat:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateMessageLiveLocationViewed: {
		const TGNative_updateMessageLiveLocationViewed *u =
				(const TGNative_updateMessageLiveLocationViewed *)data;
		if (self.client.updateCoalescer)
			[self.client.updateCoalescer markMessageDirty:u->message_id inChat:u->chat_id];
		[[TGUpdateRouter shared] noteMessagesChangedInChat:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateAnimatedEmojiMessageClicked: {
		const TGNative_updateAnimatedEmojiMessageClicked *u =
				(const TGNative_updateAnimatedEmojiMessageClicked *)data;
		if (self.client.updateCoalescer)
			[self.client.updateCoalescer markMessageDirty:u->message_id inChat:u->chat_id];
		[[TGUpdateRouter shared] noteMessagesChangedInChat:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateActiveLiveLocationMessages: {
		const TGNative_updateActiveLiveLocationMessages *u =
				(const TGNative_updateActiveLiveLocationMessages *)data;
		for (size_t i = 0; i < u->messages_count; ++i) {
			if (self.client.updateCoalescer)
				[self.client.updateCoalescer markMessageDirty:u->messages[i].id
													   inChat:u->messages[i].chat_id];
		}
		return YES;
	}
	case TG_TYPE_updateChatAccentColors: {
		const TGNative_updateChatAccentColors *u = (const TGNative_updateChatAccentColors *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info)
			info[@"accentColorId"] = @(u->accent_color_id);
		[self finishChatRowUpdate:u->chat_id];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFullInfoChangedNotification object:self
							userInfo:@{@"kind" : @"chat", @"id" : @(u->chat_id)}];
		return YES;
	}
	case TG_TYPE_updateChatNotificationSettings: {
		const TGNative_updateChatNotificationSettings *u =
				(const TGNative_updateChatNotificationSettings *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info) {
			info[@"isMuted"] = @(u->notification_settings.mute_for > 0);
			// setChat:muted: rebuilds the whole record from this copy; a stale
			// one put back the sound, story and mention fields the user changed.
			NSDictionary *settings =
					TGNativeDictFrom_chatNotificationSettings(&u->notification_settings);
			if (settings)
				info[@"notificationSettings"] = settings;
		}
		[self finishChatRowUpdate:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateChatBlockList: {
		const TGNative_updateChatBlockList *u = (const TGNative_updateChatBlockList *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info) {
			if (u->block_list.type_id == TG_TYPE_blockListMain)
				info[@"blockList"] = @{@"@type" : @"blockListMain"};
			else if (u->block_list.type_id == TG_TYPE_blockListStories)
				info[@"blockList"] = @{@"@type" : @"blockListStories"};
			else
				[info removeObjectForKey:@"blockList"];
		}
		[self finishChatRowUpdate:u->chat_id];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFullInfoChangedNotification object:self
							userInfo:@{@"kind" : @"chat", @"id" : @(u->chat_id)}];
		return YES;
	}
	case TG_TYPE_updateChatVideoChat: {
		const TGNative_updateChatVideoChat *u = (const TGNative_updateChatVideoChat *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info) {
			if (u->video_chat.group_call_id > 0) {
				NSDictionary *as = TGNativeDictFrom_MessageSender(&u->video_chat.default_participant_id);
				info[@"videoChat"] = @{
					@"default_participant_id" : as ?: @{},
					@"group_call_id" : @(u->video_chat.group_call_id),
					@"has_participants" : @(u->video_chat.has_participants != 0),
				};
			} else {
				[info removeObjectForKey:@"videoChat"];
			}
		}
		[self finishChatRowUpdate:u->chat_id];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFullInfoChangedNotification object:self
							userInfo:@{@"kind" : @"chat", @"id" : @(u->chat_id)}];
		return YES;
	}
	case TG_TYPE_updateChatPermissions: {
		const TGNative_updateChatPermissions *u = (const TGNative_updateChatPermissions *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info) {
			const TGNative_chatPermissions *p = &u->permissions;
			info[@"permissions"] = @{
				@"can_send_basic_messages" : @(p->can_send_basic_messages != 0),
				@"can_send_audios"         : @(p->can_send_audios != 0),
				@"can_send_documents"      : @(p->can_send_documents != 0),
				@"can_send_photos"         : @(p->can_send_photos != 0),
				@"can_send_videos"         : @(p->can_send_videos != 0),
				@"can_send_video_notes"    : @(p->can_send_video_notes != 0),
				@"can_send_voice_notes"    : @(p->can_send_voice_notes != 0),
				@"can_send_polls"          : @(p->can_send_polls != 0),
				@"can_send_other_messages" : @(p->can_send_other_messages != 0),
				@"can_add_link_previews"   : @(p->can_add_link_previews != 0),
				@"can_change_info"         : @(p->can_change_info != 0),
				@"can_invite_users"        : @(p->can_invite_users != 0),
				@"can_pin_messages"        : @(p->can_pin_messages != 0),
				@"can_create_topics"       : @(p->can_create_topics != 0),
			};
		}
		[self finishChatRowUpdate:u->chat_id];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFullInfoChangedNotification object:self
							userInfo:@{@"kind" : @"chat", @"id" : @(u->chat_id)}];
		return YES;
	}
	case TG_TYPE_updateChatMessageSender: {
		const TGNative_updateChatMessageSender *u = (const TGNative_updateChatMessageSender *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info) {
			if (u->message_sender_id.type_id == TG_TYPE_messageSenderUser) {
				info[@"messageSender"] = @{@"@type" : @"messageSenderUser",
				                           @"user_id" : @(u->message_sender_id.as.messageSenderUser.user_id)};
			} else if (u->message_sender_id.type_id == TG_TYPE_messageSenderChat) {
				info[@"messageSender"] = @{@"@type" : @"messageSenderChat",
				                           @"chat_id" : @(u->message_sender_id.as.messageSenderChat.chat_id)};
			} else {
				[info removeObjectForKey:@"messageSender"];
			}
		}
		[self finishChatRowUpdate:u->chat_id];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFullInfoChangedNotification object:self
							userInfo:@{@"kind" : @"chat", @"id" : @(u->chat_id)}];
		return YES;
	}
	case TG_TYPE_updateChatTheme: {
		const TGNative_updateChatTheme *u = (const TGNative_updateChatTheme *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info) {
			if (u->theme.type_id == TG_TYPE_chatThemeEmoji && u->theme.as.chatThemeEmoji.name) {
				info[@"chatTheme"] = @{@"@type" : @"chatThemeEmoji",
				                       @"name" : @(u->theme.as.chatThemeEmoji.name)};
			} else if (u->theme.type_id == TG_TYPE_chatThemeGift) {
				info[@"chatTheme"] = TGNativeDictFrom_chatThemeGift(&u->theme.as.chatThemeGift) ?: @{};
			} else {
				[info removeObjectForKey:@"chatTheme"];
			}
		}
		[self finishChatRowUpdate:u->chat_id];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFullInfoChangedNotification object:self
							userInfo:@{@"kind" : @"chat", @"id" : @(u->chat_id)}];
		return YES;
	}
	case TG_TYPE_updateChatBackground: {
		const TGNative_updateChatBackground *u = (const TGNative_updateChatBackground *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info) {
			if (u->background.background.id != 0) {
				NSDictionary *bgDict = TGNativeObjectToDict(TG_TYPE_chatBackground, &u->background);
				info[@"chatBackground"] = bgDict ?: @{@"dark_theme_dimming" : @(u->background.dark_theme_dimming)};
			} else {
				[info removeObjectForKey:@"chatBackground"];
			}
		}
		[self finishChatRowUpdate:u->chat_id];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFullInfoChangedNotification object:self
							userInfo:@{@"kind" : @"chat", @"id" : @(u->chat_id)}];
		return YES;
	}
	case TG_TYPE_updateChatAvailableReactions: {
		const TGNative_updateChatAvailableReactions *u = (const TGNative_updateChatAvailableReactions *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info) {
			if (u->available_reactions.type_id == TG_TYPE_chatAvailableReactionsAll) {
				info[@"availableReactions"] = @{@"@type" : @"chatAvailableReactionsAll",
				                                @"max_reaction_count" : @(u->available_reactions.as.chatAvailableReactionsAll.max_reaction_count)};
			} else if (u->available_reactions.type_id == TG_TYPE_chatAvailableReactionsSome) {
				info[@"availableReactions"] = @{@"@type" : @"chatAvailableReactionsSome",
				                                @"max_reaction_count" : @(u->available_reactions.as.chatAvailableReactionsSome.max_reaction_count)};
			} else {
				[info removeObjectForKey:@"availableReactions"];
			}
		}
		[self finishChatRowUpdate:u->chat_id];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFullInfoChangedNotification object:self
							userInfo:@{@"kind" : @"chat", @"id" : @(u->chat_id)}];
		return YES;
	}
	case TG_TYPE_updateSavedMessagesTopicCount:
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGSavedTopicsChangedNotification object:self];
		return YES;
	default:
		return NO;
	}
}

@end

// vim:ft=objc
