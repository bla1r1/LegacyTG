//
// TGUpdateHandlers+Notifications.m - one family of update* branches.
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
#include "TGUpdateType.h"

@interface TGClient (TGUpdateHandlerPrivate)
- (void)markSavedMessagesRow;
@end

@implementation TGUpdateHandlers (Notifications)

- (BOOL)handleNotificationsUpdates:(NSString *)type kind:(TGUpdateType)kind obj:(NSDictionary *)obj {
	switch (kind){
	case TGUpdateAutosaveSettings: {
		// One scope, here or on another client. The exception list is not in
		// this update, so the page re-reads the whole record.
		[self.client applyAutosaveSettingsUpdate:obj];
		return YES;
	}
	case TGUpdateLanguagePackStrings: {
		// The strings that changed, not a whole pack. The Language page
		// re-reads the pack record and any string list it already showed.
		[self.client applyLanguagePackStringsUpdate:obj];
		return YES;
	}
	case TGUpdateMessageContainsUnreadPollVotes: {
		// The badge on a poll whose votes you have not looked at. Same storm
		// risk as a reaction count, same window.
		if (self.client.updateCoalescer)
			[self.client.updateCoalescer markMessageDirty:[obj[@"message_id"] longLongValue]
											inChat:[obj[@"chat_id"] longLongValue]];
		return YES;
	}
	case TGUpdateScopeNotificationSettings:
	case TGUpdateChatDefaultDisableNotification:
	case TGUpdateReactionNotificationSettings:
	case TGUpdateSavedNotificationSounds: {
		// The settings page re-reads all three scopes and the sounds list;
		// nothing finer is carried for it to read piecemeal.
		if ([type isEqualToString:@"updateScopeNotificationSettings"]){
			NSString *scopeType = obj[@"scope"][@"@type"];
			NSNumber *muteFor = obj[@"notification_settings"][@"mute_for"];
			if ([scopeType isKindOfClass:NSString.class] && [muteFor isKindOfClass:NSNumber.class]){
				if (!self.client.scopeMuteByType)
					self.client.scopeMuteByType = [NSMutableDictionary dictionary];
				self.client.scopeMuteByType[scopeType] = muteFor;
			}
		}
		if ([type isEqualToString:@"updateReactionNotificationSettings"]){
			NSDictionary *settings = obj[@"notification_settings"];
			if ([settings isKindOfClass:NSDictionary.class])
				self.client.reactionNotificationSettingsValue = settings;
		}
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGNotificationSettingsChangedNotification object:self];
		if ([type isEqualToString:@"updateChatDefaultDisableNotification"])
			[self.client applyChatUpdate:obj];
		return YES;
	}
	case TGUpdateForumTopic:
	case TGUpdateForumTopicInfo:
	case TGUpdateTopicMessageCount: {
		// updateForumTopicInfo nests the chat one level down, in the info.
		NSNumber *chatId = obj[@"chat_id"] ?: obj[@"info"][@"chat_id"];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGForumTopicsChangedNotification object:self
							userInfo:chatId ? @{@"chatId" : chatId} : nil];
		return YES;
	}
	case TGUpdateMessageMentionRead:
	case TGUpdateMessageUnreadReactions: {
		// Both carry the chat's new counter and the message that caused it:
		// the row's badge comes from the counter, the open chat has to drop
		// the mark on that one message.
		[self.client applyChatUpdate:obj];
		[self.client tellChat:[obj[@"chat_id"] longLongValue] message:nil deletedId:0];
		return YES;
	}
	case TGUpdateMessageEdited:
	case TGUpdateMessageIsPinned:
	case TGUpdateMessageContentOpened: {
		// An edit date, a pin flag, a played voice note: the fields are on
		// the message, so the open chat re-reads it the way a content change
		// already does. Nothing to merge into the chat row.
		[self.client tellChat:[obj[@"chat_id"] longLongValue] message:nil deletedId:0];
		[[TGUpdateRouter shared] noteMessagesChangedInChat:[obj[@"chat_id"] longLongValue]];
		return YES;
	}
	case TGUpdateMessageFactCheck:
	case TGUpdateMessageEphemeralContent:
	case TGUpdateMessageSuggestedPostInfo: {
		// A fact check, a bot's ephemeral half or a suggested-post offer is
		// another field on the message. The open chat re-reads that message;
		// the tools sheet then sees the same flags the server just changed.
		[self.client tellChat:[obj[@"chat_id"] longLongValue] message:nil deletedId:0];
		[[TGUpdateRouter shared] noteMessagesChangedInChat:[obj[@"chat_id"] longLongValue]];
		return YES;
	}
	case TGUpdateMessageInteractionInfo: {
		// Reaction totals and a channel's view count live on the message and
		// were frozen at whatever the history fetch said, while this client
		// can already put a reaction on. Coalesced, not acted on per update.
		if (self.client.updateCoalescer)
			[self.client.updateCoalescer markMessageDirty:[obj[@"message_id"] longLongValue]
											inChat:[obj[@"chat_id"] longLongValue]];
		[[TGUpdateRouter shared] noteMessagesChangedInChat:[obj[@"chat_id"] longLongValue]];
		return YES;
	}
	case TGUpdateInstalledStickerSets:
	case TGUpdateTrendingStickerSets:
	case TGUpdateRecentStickers:
	case TGUpdateFavoriteStickers:
	case TGUpdateSavedAnimations:
	case TGUpdateStickerSet: {
		// Six lists, one notification: the panel asks for whichever tab it is
		// showing, so there is nothing finer to tell it.
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGStickerListsChangedNotification object:self];
		return YES;
	}
	case TGUpdateChatPendingJoinRequests: {
		NSNumber *chatId = obj[@"chat_id"];
		NSMutableDictionary *chat = chatId ? self.client.chatsById[chatId] : nil;
		id pending = obj[@"pending_join_requests"];
		if (chat)
			chat[@"joinRequestCount"] = [pending isKindOfClass:NSDictionary.class] ? (pending[@"total_count"] ?: @0) : @0;
		if (chatId)
			[[NSNotificationCenter defaultCenter]
					postNotificationName:TGChatMembersChangedNotification object:self
								userInfo:@{@"chatId" : chatId}];
		return YES;
	}
	case TGUpdateChatMember:
	case TGUpdateNewChatJoinRequest:
	case TGUpdateChatJoinResult: {
		// updateChatJoinResult is the answer to our own join request, sent
		// the way the other three are: the chat's members sheet re-reads.
		NSNumber *chatId = obj[@"chat_id"];
		if (!chatId)
			return YES;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGChatMembersChangedNotification object:self
							userInfo:@{@"chatId" : chatId}];
		return YES;
	}
	case TGUpdateWebAppMessageSent:
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGWebAppMessageSentNotification object:self
							userInfo:@{@"launchId" : @([obj[@"web_app_launch_id"] longLongValue])}];
		return YES;

	default:
		break;
	}
	return NO;
}

- (BOOL)handleNativeNotificationsEvent:(TGNativeTypeId)typeId data:(const void *)data {
	switch (typeId) {
	case TG_TYPE_updateMessageContainsUnreadPollVotes: {
		const TGNative_updateMessageContainsUnreadPollVotes *u =
				(const TGNative_updateMessageContainsUnreadPollVotes *)data;
		if (self.client.updateCoalescer)
			[self.client.updateCoalescer markMessageDirty:u->message_id inChat:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateScopeNotificationSettings: {
		const TGNative_updateScopeNotificationSettings *u =
				(const TGNative_updateScopeNotificationSettings *)data;
		NSString *scopeType = nil;
		switch (u->scope.type_id) {
		case TG_TYPE_notificationSettingsScopePrivateChats:
			scopeType = @"notificationSettingsScopePrivateChats";
			break;
		case TG_TYPE_notificationSettingsScopeGroupChats:
			scopeType = @"notificationSettingsScopeGroupChats";
			break;
		case TG_TYPE_notificationSettingsScopeChannelChats:
			scopeType = @"notificationSettingsScopeChannelChats";
			break;
		default:
			break;
		}
		if (scopeType) {
			if (!self.client.scopeMuteByType)
				self.client.scopeMuteByType = [NSMutableDictionary dictionary];
			self.client.scopeMuteByType[scopeType] = @(u->notification_settings.mute_for);
		}
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGNotificationSettingsChangedNotification object:self];
		return YES;
	}
	case TG_TYPE_updateSavedNotificationSounds:
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGNotificationSettingsChangedNotification object:self];
		return YES;
	case TG_TYPE_updateReactionNotificationSettings: {
		const TGNative_updateReactionNotificationSettings *u =
				(const TGNative_updateReactionNotificationSettings *)data;
		self.client.reactionNotificationSettingsValue = @{
			@"sound_id" : @(u->notification_settings.sound_id),
			@"show_preview" : @(u->notification_settings.show_preview != 0),
		};
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGNotificationSettingsChangedNotification object:self];
		return YES;
	}
	case TG_TYPE_updateLanguagePackStrings: {
		const TGNative_updateLanguagePackStrings *u =
				(const TGNative_updateLanguagePackStrings *)data;
		if (u->language_pack_id && u->language_pack_id[0]) {
			[[NSNotificationCenter defaultCenter]
					postNotificationName:TGLanguagePackStringsChangedNotification
								  object:self.client
								userInfo:@{@"packId" : @(u->language_pack_id)}];
		}
		return YES;
	}
	case TG_TYPE_updateAutosaveSettings: {
		const TGNative_updateAutosaveSettings *u = (const TGNative_updateAutosaveSettings *)data;
		NSString *scope = nil;
		switch (u->scope.type_id) {
		case TG_TYPE_autosaveSettingsScopeGroupChats:   scope = @"groups"; break;
		case TG_TYPE_autosaveSettingsScopeChannelChats: scope = @"channels"; break;
		case TG_TYPE_autosaveSettingsScopePrivateChats: scope = @"private"; break;
		default: break;
		}
		if (scope) {
			NSMutableDictionary *scopes = [self.client.autosaveSettingsByScope mutableCopy]
					?: [NSMutableDictionary dictionary];
			scopes[scope] = @{
				@"photos" : @(u->settings.autosave_photos != 0),
				@"videos" : @(u->settings.autosave_videos != 0),
				@"maxVideoFileSize" : @(u->settings.max_video_file_size),
			};
			self.client.autosaveSettingsByScope = scopes;
		}
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGNotificationSettingsChangedNotification object:self.client];
		return YES;
	}
	case TG_TYPE_updateChatDefaultDisableNotification: {
		const TGNative_updateChatDefaultDisableNotification *u =
				(const TGNative_updateChatDefaultDisableNotification *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info)
			info[@"defaultSilent"] = @(u->default_disable_notification != 0);
		[self finishChatRowUpdate:u->chat_id];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGNotificationSettingsChangedNotification object:self];
		return YES;
	}
	case TG_TYPE_updateMessageMentionRead: {
		const TGNative_updateMessageMentionRead *u =
				(const TGNative_updateMessageMentionRead *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info)
			info[@"unreadMentions"] = @(u->unread_mention_count);
		[self finishChatRowUpdate:u->chat_id];
		[self.client tellChat:u->chat_id message:nil deletedId:0];
		return YES;
	}
	case TG_TYPE_updateMessageUnreadReactions: {
		const TGNative_updateMessageUnreadReactions *u =
				(const TGNative_updateMessageUnreadReactions *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info)
			info[@"unreadReactions"] = @(u->unread_reaction_count);
		[self finishChatRowUpdate:u->chat_id];
		[self.client tellChat:u->chat_id message:nil deletedId:0];
		return YES;
	}
	case TG_TYPE_updateForumTopic: {
		const TGNative_updateForumTopic *u = (const TGNative_updateForumTopic *)data;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGForumTopicsChangedNotification object:self
							userInfo:@{@"chatId" : @(u->chat_id)}];
		return YES;
	}
	case TG_TYPE_updateForumTopicInfo: {
		const TGNative_updateForumTopicInfo *u = (const TGNative_updateForumTopicInfo *)data;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGForumTopicsChangedNotification object:self
							userInfo:@{@"chatId" : @(u->info.chat_id)}];
		return YES;
	}
	case TG_TYPE_updateTopicMessageCount: {
		const TGNative_updateTopicMessageCount *u = (const TGNative_updateTopicMessageCount *)data;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGForumTopicsChangedNotification object:self
							userInfo:@{@"chatId" : @(u->chat_id)}];
		return YES;
	}
	case TG_TYPE_updateMessageEdited: {
		const TGNative_updateMessageEdited *u = (const TGNative_updateMessageEdited *)data;
		[self.client tellChat:u->chat_id message:nil deletedId:0];
		[[TGUpdateRouter shared] noteMessagesChangedInChat:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateMessageIsPinned: {
		const TGNative_updateMessageIsPinned *u = (const TGNative_updateMessageIsPinned *)data;
		[self.client tellChat:u->chat_id message:nil deletedId:0];
		[[TGUpdateRouter shared] noteMessagesChangedInChat:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateMessageContentOpened: {
		const TGNative_updateMessageContentOpened *u = (const TGNative_updateMessageContentOpened *)data;
		[self.client tellChat:u->chat_id message:nil deletedId:0];
		[[TGUpdateRouter shared] noteMessagesChangedInChat:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateMessageFactCheck: {
		const TGNative_updateMessageFactCheck *u = (const TGNative_updateMessageFactCheck *)data;
		[self.client tellChat:u->chat_id message:nil deletedId:0];
		[[TGUpdateRouter shared] noteMessagesChangedInChat:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateMessageSuggestedPostInfo: {
		const TGNative_updateMessageSuggestedPostInfo *u = (const TGNative_updateMessageSuggestedPostInfo *)data;
		[self.client tellChat:u->chat_id message:nil deletedId:0];
		[[TGUpdateRouter shared] noteMessagesChangedInChat:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateMessageEphemeralContent: {
		const TGNative_updateMessageEphemeralContent *u = (const TGNative_updateMessageEphemeralContent *)data;
		[self.client tellChat:u->chat_id message:nil deletedId:0];
		[[TGUpdateRouter shared] noteMessagesChangedInChat:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateMessageInteractionInfo: {
		const TGNative_updateMessageInteractionInfo *u = (const TGNative_updateMessageInteractionInfo *)data;
		if (self.client.updateCoalescer)
			[self.client.updateCoalescer markMessageDirty:u->message_id inChat:u->chat_id];
		[[TGUpdateRouter shared] noteMessagesChangedInChat:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateInstalledStickerSets:
	case TG_TYPE_updateTrendingStickerSets:
	case TG_TYPE_updateRecentStickers:
	case TG_TYPE_updateFavoriteStickers:
	case TG_TYPE_updateSavedAnimations:
	case TG_TYPE_updateStickerSet:
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGStickerListsChangedNotification object:self];
		return YES;
	case TG_TYPE_updateChatPendingJoinRequests: {
		const TGNative_updateChatPendingJoinRequests *u = (const TGNative_updateChatPendingJoinRequests *)data;
		NSNumber *chatId = @(u->chat_id);
		NSMutableDictionary *chat = self.client.chatsById[chatId];
		if (chat)
			chat[@"joinRequestCount"] = @(u->pending_join_requests.total_count);
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGChatMembersChangedNotification object:self
							userInfo:@{@"chatId" : chatId}];
		return YES;
	}
	case TG_TYPE_updateChatMember: {
		const TGNative_updateChatMember *u = (const TGNative_updateChatMember *)data;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGChatMembersChangedNotification object:self
							userInfo:@{@"chatId" : @(u->chat_id)}];
		return YES;
	}
	case TG_TYPE_updateNewChatJoinRequest: {
		const TGNative_updateNewChatJoinRequest *u = (const TGNative_updateNewChatJoinRequest *)data;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGChatMembersChangedNotification object:self
							userInfo:@{@"chatId" : @(u->chat_id)}];
		return YES;
	}
	case TG_TYPE_updateChatJoinResult: {
		const TGNative_updateChatJoinResult *u = (const TGNative_updateChatJoinResult *)data;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGChatMembersChangedNotification object:self
							userInfo:@{@"chatId" : @(u->chat_id)}];
		return YES;
	}
	case TG_TYPE_updateWebAppMessageSent: {
		const TGNative_updateWebAppMessageSent *u = (const TGNative_updateWebAppMessageSent *)data;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGWebAppMessageSentNotification object:self
							userInfo:@{@"launchId" : @(u->web_app_launch_id)}];
		return YES;
	}
	default:
		return NO;
	}
}

@end

// vim:ft=objc
