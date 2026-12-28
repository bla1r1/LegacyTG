//
// TGUpdateHandlers+Core.m - one family of update* branches.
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
#import "TGLocalization.h"
#include "TGUpdateType.h"

@interface TGClient (TGUpdateHandlerPrivate)
- (void)markSavedMessagesRow;
@end

@implementation TGUpdateHandlers (Core)

/// A new name or picture shows at once where it is drawn: our own in Settings
/// and Edit (client.me), anyone's in an open profile. Before, both waited for
/// a reopen or the next launch.
- (void)noteUserChanged:(NSDictionary *)u {
	NSNumber *userId = u[@"id"];
	// First, so the avatar cache has dropped the old face before Settings
	// redraws from the notification below.
	[[NSNotificationCenter defaultCenter]
			postNotificationName:TGFullInfoChangedNotification object:self
						userInfo:@{@"kind" : @"user", @"id" : userId}];
	NSDictionary *me = self.client.me;
	if (me && [me[@"id"] isEqual:userId]){
		NSMutableDictionary *now = [me mutableCopy];
		now[@"first_name"] = u[@"first_name"] ?: @"";
		now[@"last_name"] = u[@"last_name"] ?: @"";
		now[@"username"] = TGUFirstActiveUsername(u) ?: @"";
		if ([u[@"phone_number"] length])
			now[@"phone"] = u[@"phone_number"];
		self.client.me = now;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGAccountMeChangedNotification object:self.client];
	}
}

- (BOOL)handleCoreUpdates:(NSString *)type kind:(TGUpdateType)kind obj:(NSDictionary *)obj {
	switch (kind){

	case TGUpdateAuthorizationState: {
		[self.client handleAuthState:obj[@"authorization_state"]];
		return YES;
	}
	case TGUpdateUser: {
		NSDictionary *u = obj[@"user"];
		BOOL looksChanged = TGUUserLooksChanged(u[@"id"] ? self.client.rawUsersById[u[@"id"]] : nil, u);
		if (u[@"id"]){
			if (!self.client.rawUsersById)
				self.client.rawUsersById = [[TGObjectLruCache alloc] initWithCapacity:TGRawUserCacheCap];
			self.client.rawUsersById[u[@"id"]] = u;
		}
		BOOL isDeleted = [u[@"type"][@"@type"] isEqualToString:@"userTypeDeleted"];
		NSString *name = nil;
		if (isDeleted) {
			name = TGLocalized(@"Deleted Account");
		} else {
			name = [[NSString stringWithFormat:@"%@ %@",
					u[@"first_name"] ?: @"", u[@"last_name"] ?: @""]
					stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
			if (!name.length)
				name = TGUFirstActiveUsername(u) ?: @"";
		}
		if (u[@"id"] && name.length)
			self.client.usersById[u[@"id"]] = name;
		[self.client cacheProfilePhoto:u];
		if (!u[@"profile_photo"][@"small"][@"id"] && u[@"id"])
			[self.client.userPhotosById removeObjectForKey:u[@"id"]];   // a removed picture
		NSMutableDictionary *privateChat = u[@"id"] ? self.client.chatsById[u[@"id"]] : nil;
		BOOL dirty = NO;
		if (privateChat) {
			if (isDeleted) {
				if (![privateChat[@"isDeleted"] boolValue] ||
					![privateChat[@"title"] isEqualToString:name]) {
					privateChat[@"isDeleted"] = @YES;
					privateChat[@"title"] = name;
					dirty = YES;
				}
			} else if ([privateChat[@"isDeleted"] boolValue]) {
				[privateChat removeObjectForKey:@"isDeleted"];
				if (name.length)
					privateChat[@"title"] = name;
				dirty = YES;
			} else if (name.length && ![privateChat[@"title"] isEqualToString:name]
					&& [u[@"id"] longLongValue] != [self.client savedMessagesChatId]) {
				privateChat[@"title"] = name;   // renamed, or a contact's name set
				dirty = YES;
			}
		}
		NSNumber *ring = @(TGUStoryRing(u[@"active_story_state"]));
		if (privateChat && ![privateChat[@"storyRing"] isEqual:ring]){
			privateChat[@"storyRing"] = ring;
			dirty = YES;
		}
		if (dirty)
			[self.client markChatRowDirty:[u[@"id"] longLongValue]];
		if (u[@"id"] && self.client.updateCoalescer) {
			[self.client.updateCoalescer markUserDirty:[u[@"id"] longLongValue]];
		}
		if (looksChanged && u[@"id"])
			[self noteUserChanged:u];
		return YES;
	}

	// Live message updates - without these a chat only refreshes when reopened.
	case TGUpdateNewMessage: {
		NSDictionary *m = obj[@"message"];
		if (m[@"chat_id"]){
			NSNumber *chatId = m[@"chat_id"];
			NSMutableDictionary *info = self.client.chatsById[chatId];
			if (info){
				info[@"text"] = [self.client previewForLastMessage:m inChat:info];
				info[@"date"] = m[@"date"] ?: @(0);
				info[@"lastId"] = m[@"id"] ?: @(0);
				info[@"lastOutgoing"] = @([m[@"is_outgoing"] boolValue]);
				if (self.client.updateCoalescer) {
					[self.client.updateCoalescer markChatDirty:[chatId longLongValue]];
					[self.client.updateCoalescer markOrderDirty];
				}
			}
		}
		if (m){
			// Flattening is the expensive half of a new message. It is done
			// for a chat somebody has open, not for every chat that speaks
			// while one is.
			int64_t heardIn = [m[@"chat_id"] longLongValue];
			if (self.client.onMessage || [self.client hasListenerForChat:heardIn])
				[self.client tellChat:heardIn message:TGFlattenMessage(m) deletedId:0];
		}
		if (m[@"chat_id"])
			[[TGUpdateRouter shared] noteMessagesChangedInChat:[m[@"chat_id"] longLongValue]];
		[self.client handleInAppNotificationForNewMessage:m];
		return YES;
	}
	case TGUpdatePendingMessage: {
		int64_t chatId = [obj[@"chat_id"] longLongValue];
		if (!chatId || ![obj[@"content"] isKindOfClass:NSDictionary.class] ||
				![self.client hasListenerForChat:chatId])
			return YES;
		// The row is not a message yet. An id above every real one keeps it
		// last, and a new one each time keeps a cached layout from outliving
		// the text it measured.
		static int64_t sequence = 0;
		NSMutableDictionary *flat = [TGFlattenMessage(@{
			@"@type"     : @"message",
			@"id"        : @((1LL << 52) + ++sequence),
			@"chat_id"   : @(chatId),
			@"sender_id" : @{@"@type" : @"messageSenderUser", @"user_id" : @(chatId)},
			@"date"      : @((NSInteger)[NSDate date].timeIntervalSince1970),
			@"content"   : obj[@"content"],
		}) mutableCopy];
		if (!flat)
			return YES;
		flat[@"pendingAnswer"] = @YES;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGPendingAnswerNotification object:self userInfo:@{
			@"chat_id"        : @(chatId),
			@"forum_topic_id" : @([obj[@"forum_topic_id"] longLongValue]),
			@"draft_id"       : @([obj[@"draft_id"] longLongValue]),
			@"can_stop"       : @([obj[@"can_stop"] boolValue]),
			@"keep_on_stop"   : @([obj[@"keep_on_stop"] boolValue]),
			@"message"        : flat,
		}];
		return YES;
	}
	case TGUpdateMessageSendSucceeded:
	case TGUpdateMessageSendFailed: {
		// The echo we showed carries a temporary id, larger than any real one,
		// and a pending sending_state. The server's id arrives only here, so
		// without this branch the bubble keeps its clock and every later
		// request about it (reply, delete, read) names an id that is gone.
		// A failed send keeps the old id and comes back with the failed flag.
		NSDictionary *m = obj[@"message"];
		int64_t oldId  = [obj[@"old_message_id"] longLongValue];
		BOOL sent = [obj[@"@type"] isEqualToString:@"updateMessageSendSucceeded"];
		[self.client noteSendFinished:oldId sent:sent];
		if (!m)
			return YES;
		int64_t chatId = [m[@"chat_id"] longLongValue];
		NSDictionary *flat = TGFlattenMessage(m);
		if (oldId)
			[self.client tellChat:chatId message:nil deletedId:oldId];
		[self.client tellChat:chatId message:flat deletedId:0];
		// The send store keeps its own table; it hears the same update here
		// rather than taking the chat's single onMessage slot.
		NSMutableDictionary *info = [@{
			@"chatId"       : @(chatId),
			@"message"      : flat,
			@"oldMessageId" : @(oldId),
			@"succeeded"    : @(sent),
		} mutableCopy];
		if ([obj[@"error"] isKindOfClass:NSDictionary.class])
			info[@"error"] = obj[@"error"];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGMessageSendStateChangedNotification
							  object:self userInfo:info];
		[[TGUpdateRouter shared] noteMessagesChangedInChat:chatId];
		return YES;
	}
	case TGUpdateMessageContent: {
		// Content changed in place (a photo finished uploading, a text edited).
		[self.client tellChat:[obj[@"chat_id"] longLongValue] changedMessage:[obj[@"message_id"] longLongValue]];
		[[TGUpdateRouter shared] noteMessagesChangedInChat:[obj[@"chat_id"] longLongValue]];
		return YES;
	}
	case TGUpdateDeleteMessages: {
		if ([obj[@"is_permanent"] boolValue]){
			int64_t chatId = [obj[@"chat_id"] longLongValue];
			for (NSNumber *mid in obj[@"message_ids"]){
				// Deleted while uploading: nothing left to wait for, and the
				// sender did it, so it is not a failure to report.
				[self.client noteSendFinished:[mid longLongValue] sent:YES];
				[self.client tellChat:chatId message:nil deletedId:[mid longLongValue]];
			}
			[[TGUpdateRouter shared] noteMessagesChangedInChat:chatId];
		}
		return YES;
	}

	default:
		break;
	}
	return NO;
}

- (BOOL)handleNativeCoreEvent:(TGNativeTypeId)typeId data:(const void *)data {
	switch (typeId) {
	case TG_TYPE_updateAuthorizationState: {
		const TGNative_updateAuthorizationState *u = (const TGNative_updateAuthorizationState *)data;
		[self.client handleNativeAuthState:&u->authorization_state];
		return YES;
	}
	case TG_TYPE_updateMessageContent: {
		const TGNative_updateMessageContent *u = (const TGNative_updateMessageContent *)data;
		[self.client tellChat:u->chat_id changedMessage:u->message_id];
		[[TGUpdateRouter shared] noteMessagesChangedInChat:u->chat_id];
		return YES;
	}
	case TG_TYPE_updateDeleteMessages: {
		const TGNative_updateDeleteMessages *u = (const TGNative_updateDeleteMessages *)data;
		if (u->is_permanent) {
			for (size_t i = 0; i < u->message_ids_count; ++i) {
				int64_t mid = u->message_ids[i];
				[self.client noteSendFinished:mid sent:YES];
				[self.client tellChat:u->chat_id message:nil deletedId:mid];
			}
			[[TGUpdateRouter shared] noteMessagesChangedInChat:u->chat_id];
		}
		return YES;
	}
	default:
		return NO;
	}
}

@end

// vim:ft=objc
