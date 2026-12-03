//
// TGUpdateHandlers+Stories.m - one family of update* branches.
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

@implementation TGUpdateHandlers (Stories)

- (BOOL)handleStoriesUpdates:(NSString *)type kind:(TGUpdateType)kind obj:(NSDictionary *)obj {
	switch (kind){
	case TGUpdateChatActiveStories: {
		[self.client applyChatActiveStoriesUpdate:obj];
		return YES;
	}
	case TGUpdateStory:
		[self.client applyStoryUpdate:obj];
		return YES;
	case TGUpdateStoryDeleted:
		[self.client applyStoryDeletedUpdate:obj];
		return YES;
	case TGUpdateStoryPostSucceeded:
	case TGUpdateStoryPostFailed:
		[self.client applyStoryPostUpdate:obj];
		return YES;
	case TGUpdateStoryListChatCount:
		[self.client applyStoryListChatCountUpdate:obj];
		return YES;
	case TGUpdateStoryStealthMode:
		[self.client applyStoryStealthModeUpdate:obj];
		return YES;
	case TGUpdateOwnedStarCount:
		[self.client applyOwnedStarCountUpdate:obj];
		return YES;
	case TGUpdateChatRevenueAmount:
		[self.client applyChatRevenueAmountUpdate:obj];
		return YES;
	case TGUpdateStarRevenueStatus:
		[self.client applyStarRevenueStatusUpdate:obj];
		return YES;
	case TGUpdateVideoPublished: {
		// A scheduled video went live. It is a message change plus a chat-list
		// change (the preview and order move), so both windows are nudged; the
		// open chat also gets the id to re-read that one message.
		if (!obj[@"chat_id"] || !obj[@"message_id"])
			return YES;
		NSNumber *chatId = @([obj[@"chat_id"] longLongValue]);
		NSNumber *messageId = @([obj[@"message_id"] longLongValue]);
		NSDictionary *state = @{
			@"chat_id"    : chatId,
			@"message_id" : messageId,
		};
		self.client.publishedVideoValue = state;
		if (self.client.updateCoalescer)
			[self.client.updateCoalescer markMessageDirty:[messageId longLongValue]
											inChat:[chatId longLongValue]];
		[self.client markChatRowDirty:[chatId longLongValue]];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGChatVideoPublishedNotification object:self
							userInfo:state];
		return YES;
	}

	case TGUpdateCommunity:
		[self.client applyCommunityUpdate:obj];
		return YES;
	case TGUpdateCommunityFullInfo:
		[self.client applyCommunityFullInfoUpdate:obj];
		return YES;
	case TGUpdateQuickReplyShortcut:
		[self.client applyQuickReplyShortcutUpdate:obj];
		return YES;
	case TGUpdateQuickReplyShortcutDeleted:
		[self.client applyQuickReplyShortcutDeleted:obj];
		return YES;
	case TGUpdateQuickReplyShortcuts:
		[self.client applyQuickReplyShortcutsUpdate:obj];
		return YES;
	case TGUpdateQuickReplyShortcutMessages:
		[self.client applyQuickReplyShortcutMessagesUpdate:obj];
		return YES;
	case TGUpdateSuggestedActions:
		[self.client applySuggestedActionsUpdate:obj];
		return YES;

	// TDLib's local notification list. The page that removes entries reads
	// this copy, because no request re-reads what updateActiveNotifications
	// sent.
	case TGUpdateActiveNotifications:
	case TGUpdateNotification:
	case TGUpdateNotificationGroup:
		[self.client applyActiveNotificationUpdate:obj];
		return YES;
	case TGUpdateHavePendingNotifications: {
		// TDLib is still fetching or delaying notifications. The screen keeps
		// a spinner up until both flags are off rather than calling the list
		// final while rows are still on the way.
		[self.client applyHavePendingNotificationsUpdate:obj];
		return YES;
	}

	default:
		break;
	}
	return NO;
}

- (BOOL)handleNativeStoriesEvent:(TGNativeTypeId)typeId data:(const void *)data {
	switch (typeId) {
	case TG_TYPE_updateVideoPublished: {
		const TGNative_updateVideoPublished *u = (const TGNative_updateVideoPublished *)data;
		NSDictionary *state = @{
			@"chat_id"    : @(u->chat_id),
			@"message_id" : @(u->message_id),
		};
		self.client.publishedVideoValue = state;
		if (self.client.updateCoalescer)
			[self.client.updateCoalescer markMessageDirty:u->message_id inChat:u->chat_id];
		[self.client markChatRowDirty:u->chat_id];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGChatVideoPublishedNotification object:self
							userInfo:state];
		return YES;
	}
	case TG_TYPE_updateStoryListChatCount: {
		const TGNative_updateStoryListChatCount *u = (const TGNative_updateStoryListChatCount *)data;
		if (u->story_list.type_id == TG_TYPE_storyListArchive)
			self.client.storyArchiveListChatCount = u->chat_count;
		else if (u->story_list.type_id == TG_TYPE_storyListMain)
			self.client.storyMainListChatCount = u->chat_count;
		return YES;
	}
	case TG_TYPE_updateStoryStealthMode: {
		const TGNative_updateStoryStealthMode *u = (const TGNative_updateStoryStealthMode *)data;
		self.client.storyStealthModeValue = @{
			@"activeUntilDate"   : @(u->active_until_date),
			@"cooldownUntilDate" : @(u->cooldown_until_date),
		};
		return YES;
	}
	case TG_TYPE_updateOwnedStarCount: {
		const TGNative_updateOwnedStarCount *u = (const TGNative_updateOwnedStarCount *)data;
		self.client.ownedStarCountValue = u->star_amount.star_count;
		return YES;
	}
	case TG_TYPE_updateQuickReplyShortcutDeleted: {
		const TGNative_updateQuickReplyShortcutDeleted *u =
				(const TGNative_updateQuickReplyShortcutDeleted *)data;
		NSNumber *ident = @(u->shortcut_id);
		[self.client.quickReplyShortcutsById removeObjectForKey:ident];
		[self.client.quickReplyShortcutOrder removeObject:ident];
		[self.client.quickReplyMessagesByShortcut removeObjectForKey:ident];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGQuickRepliesChangedNotification object:nil];
		return YES;
	}
	case TG_TYPE_updateHavePendingNotifications: {
		const TGNative_updateHavePendingNotifications *u =
				(const TGNative_updateHavePendingNotifications *)data;
		self.client.haveDelayedNotifications = (u->have_delayed_notifications != 0);
		self.client.haveUnreceivedNotifications = (u->have_unreceived_notifications != 0);
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGActiveNotificationsChangedNotification
							  object:self.client
							userInfo:@{@"pending" : @(self.client.havePendingNotifications)}];
		return YES;
	}
	case TG_TYPE_updateStoryDeleted: {
		const TGNative_updateStoryDeleted *u = (const TGNative_updateStoryDeleted *)data;
		if (!u->story_poster_chat_id)
			return YES;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGStoriesChangedNotification object:self.client
							userInfo:@{@"chatId" : @(u->story_poster_chat_id),
									   @"deletedStoryId" : @(u->story_id)}];
		return YES;
	}
	case TG_TYPE_updateQuickReplyShortcuts: {
		const TGNative_updateQuickReplyShortcuts *u =
				(const TGNative_updateQuickReplyShortcuts *)data;
		if (!self.client.quickReplyShortcutOrder)
			self.client.quickReplyShortcutOrder = [NSMutableArray array];
		[self.client.quickReplyShortcutOrder removeAllObjects];
		for (size_t i = 0; i < u->shortcut_ids_count; ++i)
			[self.client.quickReplyShortcutOrder addObject:@(u->shortcut_ids[i])];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGQuickRepliesChangedNotification object:nil];
		return YES;
	}
	case TG_TYPE_updateChatRevenueAmount: {
		const TGNative_updateChatRevenueAmount *u = (const TGNative_updateChatRevenueAmount *)data;
		if (!u->chat_id)
			return YES;
		if (!self.client.chatRevenueAmountByChat)
			self.client.chatRevenueAmountByChat = [NSMutableDictionary dictionary];
		self.client.chatRevenueAmountByChat[@(u->chat_id)] = @{
			@"cryptocurrency" : (u->revenue_amount.cryptocurrency && u->revenue_amount.cryptocurrency[0])
					? @(u->revenue_amount.cryptocurrency) : @"",
			@"total_amount" : @(u->revenue_amount.total_amount),
			@"balance_amount" : @(u->revenue_amount.balance_amount),
			@"available_amount" : @(u->revenue_amount.available_amount),
			@"withdrawal_enabled" : @(u->revenue_amount.withdrawal_enabled != 0),
		};
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGChatRevenueChangedNotification object:self.client
							userInfo:@{@"chatId" : @(u->chat_id)}];
		return YES;
	}
	case TG_TYPE_updateStarRevenueStatus: {
		const TGNative_updateStarRevenueStatus *u = (const TGNative_updateStarRevenueStatus *)data;
		BOOL isChat = (u->owner_id.type_id == TG_TYPE_messageSenderChat);
		NSString *kind = isChat ? @"chat" : @"user";
		int64_t ownerId = isChat ? u->owner_id.as.messageSenderChat.chat_id
		                         : u->owner_id.as.messageSenderUser.user_id;
		if (!ownerId)
			return YES;
		if (!self.client.starRevenueStatusByOwner)
			self.client.starRevenueStatusByOwner = [NSMutableDictionary dictionary];
		self.client.starRevenueStatusByOwner[[NSString stringWithFormat:@"%@:%lld", kind, ownerId]] = @{
			@"withdrawal_enabled" : @(u->status.withdrawal_enabled != 0),
			@"next_withdrawal_in" : @(u->status.next_withdrawal_in),
			@"total_amount" : @{@"star_count" : @(u->status.total_amount.star_count)},
			@"current_amount" : @{@"star_count" : @(u->status.current_amount.star_count)},
			@"available_amount" : @{@"star_count" : @(u->status.available_amount.star_count)},
		};
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGStarRevenueChangedNotification object:self.client
							userInfo:@{@"ownerKind" : kind, @"ownerId" : @(ownerId)}];
		return YES;
	}
	default:
		return NO;
	}
}

@end

// vim:ft=objc
