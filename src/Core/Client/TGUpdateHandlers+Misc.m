//
// TGUpdateHandlers+Misc.m - one family of update* branches.
//
#import "TGUpdateHandlers.h"
#import "TGUpdateHandlersSupport.h"
#import "TGStatusText.h"
#import "TGClient.h"
#import "TGClientInternal.h"

NSString *const TGCallUpdateNotification = @"TGCallUpdateNotification";
NSString *const TGFileDownloadedNotification = @"TGFileDownloadedNotification";
NSString *const TGFileUploadProgressNotification = @"TGFileUploadProgressNotification";
NSString *const TGFileGenerationUpdateNotification = @"TGFileGenerationUpdateNotification";
#import "TGState.h"
#import "TGTransport.h"
#import "TGUpdateRouter.h"
#import "TGAccountSession.h"
#import "TGOptions.h"
#import "TGBase64.h"
#import "TGCall.h"
#import "TGNewsfeed.h"
#include "TGUpdateType.h"

@interface TGClient (TGUpdateHandlerPrivate)
- (void)markSavedMessagesRow;
@end

/// updateFile comes once per network chunk: dozens a second for one file,
/// several files at a time. A progress bar needs ten a second. A step is
/// passed on when 100 ms have gone by since the last one told, when the
/// fraction moved by 5 %, when it reached the end, or when it went backwards
/// (a restart). Completion is not progress and never comes through here.
///
/// A fixed table on the main queue: no boxing, no dictionary. The file that
/// was told longest ago gives up its slot.
enum { kProgressSlots = 16 };
typedef struct {
	NSInteger fileId;
	double at;
	float fraction;
} TGProgressMark;
static TGProgressMark sDownloadMarks[kProgressSlots];
static TGProgressMark sUploadMarks[kProgressSlots];

static BOOL TGProgressWorthTelling(TGProgressMark *marks, NSInteger fileId, float fraction) {
	double now = CFAbsoluteTimeGetCurrent();
	TGProgressMark *slot = NULL;
	TGProgressMark *oldest = &marks[0];
	for (int i = 0; i < kProgressSlots; i++){
		if (marks[i].fileId == fileId){
			slot = &marks[i];
			break;
		}
		if (marks[i].at < oldest->at)
			oldest = &marks[i];
	}
	if (!slot){
		slot = oldest;
		slot->fileId = fileId;
		slot->at = 0;
		slot->fraction = -1.0f;
	}
	BOOL soon = (now - slot->at) < 0.1;
	BOOL smallStep = fraction >= slot->fraction && (fraction - slot->fraction) < 0.05f;
	if (soon && smallStep && fraction < 1.0f)
		return NO;
	slot->at = now;
	slot->fraction = fraction;
	return YES;
}

@implementation TGUpdateHandlers (Misc)

- (void)applyFileUpdateId:(NSInteger)fid
             expectedSize:(double)expected
      isDownloadingActive:(BOOL)dlActive
           downloadedSize:(double)got
   isDownloadingCompleted:(BOOL)dlDone
                localPath:(NSString *)path
        isUploadingActive:(BOOL)ulActive
             uploadedSize:(double)uploaded
               legacyFile:(NSDictionary *)file {
	if (self.client.onFileProgress && dlActive){
		if (expected > 0){
			float fraction = (float)(got / expected);
			if (TGProgressWorthTelling(sDownloadMarks, fid, fraction))
				self.client.onFileProgress(fid, fraction);
		}
	}
	if (ulActive){
		float fraction = expected > 0 ? (float)(uploaded / expected) : 0.0f;
		// Nothing below is allocated for a step nobody would see.
		if (TGProgressWorthTelling(sUploadMarks, fid, fraction)){
			if (self.client.onFileUploadProgress && expected > 0)
				self.client.onFileUploadProgress(fid, fraction);
			NSDictionary *filePayload = file ?: @{
				@"id" : @(fid),
				@"expected_size" : @((int64_t)expected),
				@"remote" : @{
					@"is_uploading_active" : @YES,
					@"uploaded_size" : @((int64_t)uploaded)
				}
			};
			[[NSNotificationCenter defaultCenter]
					postNotificationName:TGFileUploadProgressNotification object:self
								  userInfo:@{@"fileId" : @(fid), @"file" : filePayload,
											 @"fraction" : @(fraction), @"name" : path.lastPathComponent ?: @""}];
			if (expected > 0)
				[self.client noteUploadProgress:fid fraction:fraction];
		}
	}
	if (dlDone && path.length){
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFileDownloadedNotification
							  object:self
							userInfo:@{@"fileId" : @(fid), @"path" : path}];
	}
}

- (BOOL)handleMiscUpdates:(NSString *)type kind:(TGUpdateType)kind obj:(NSDictionary *)obj {
	switch (kind){
	case TGUpdateFile: {
		NSDictionary *file = obj[@"file"];
		NSDictionary *local = file[@"local"];
		NSDictionary *remote = file[@"remote"];
		[self applyFileUpdateId:[file[@"id"] integerValue]
		           expectedSize:[file[@"expected_size"] doubleValue]
		    isDownloadingActive:[local[@"is_downloading_active"] boolValue]
		         downloadedSize:[local[@"downloaded_size"] doubleValue]
		 isDownloadingCompleted:[local[@"is_downloading_completed"] boolValue]
		              localPath:local[@"path"]
		      isUploadingActive:[remote[@"is_uploading_active"] boolValue]
		           uploadedSize:[remote[@"uploaded_size"] doubleValue]
		             legacyFile:file];
		return YES;
	}

	case TGUpdateFileGenerationStart: {
		// TDLib asks the app to produce a file. +Files owns the pending
		// request, writes the parts and finishes the generation.
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFileGenerationUpdateNotification object:self
						  userInfo:@{@"update" : obj}];
		return YES;
	}

	case TGUpdateFileGenerationStop: {
		// The generation is no longer needed: drop the pending blocks so a
		// screen waiting on it learns it stopped rather than hangs.
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFileGenerationUpdateNotification object:self
						  userInfo:@{@"update" : obj}];
		return YES;
	}

	case TGUpdateSpeechRecognitionTrial: {
		NSNumber *left = obj[@"left_count"];
		if ([left isKindOfClass:NSNumber.class])
			self.client.speechTrialLeftValue = left;
		self.client.speechTrialWeekly = [obj[@"weekly_count"] integerValue];
		self.client.speechTrialResetDate = [obj[@"next_reset_date"] doubleValue];
		return YES;
	}

	case TGUpdateChatAction: {
		// TDLib names the action; the client turns it into the phrase every
		// other client shows.
		NSString *kind = obj[@"action"][@"@type"];
		NSString *phrase = nil;
		if ([kind isEqualToString:@"chatActionTyping"])
			phrase = @"typing...";
		else if ([kind isEqualToString:@"chatActionRecordingVoiceNote"])
			phrase = @"recording audio...";
		else if ([kind isEqualToString:@"chatActionRecordingVideoNote"] ||
				 [kind isEqualToString:@"chatActionRecordingVideo"])
			phrase = @"recording video...";
		else if ([kind isEqualToString:@"chatActionUploadingPhoto"])
			phrase = @"sending a photo...";
		else if ([kind isEqualToString:@"chatActionUploadingVideo"])
			phrase = @"sending a video...";
		else if ([kind isEqualToString:@"chatActionChoosingSticker"])
			phrase = @"choosing a sticker...";
		else if ([kind isEqualToString:@"chatActionStartPlayingGame"])
			phrase = @"playing a game...";
		else if ([kind hasPrefix:@"chatActionUploading"])
			phrase = @"sending a file...";
		// chatActionCancel and anything unknown clear it.
		int64_t actingChat = [obj[@"chat_id"] longLongValue];
		int64_t actor = [obj[@"sender_id"][@"user_id"] longLongValue];
		NSMutableDictionary *acting = self.client.chatsById[@(actingChat)];
		// A group says who is typing; a private chat does not need to name the
		// only other person in it. Your own action is not shown to you.
		if (phrase && actor && [acting[@"isGroup"] boolValue] &&
				actor != [self.client.me[@"id"] longLongValue]){
			NSString *name = [self.client nameForUserId:actor];
			if (name.length)
				phrase = [NSString stringWithFormat:@"%@: %@", name, phrase];
		}
		// The chat list shows this in place of the preview, so it has to live
		// on the chat rather than only reach whichever chat is open.
		if (acting){
			acting[@"action"] = phrase ?: @"";
			[self.client markChatRowDirty:actingChat];
		}
		NSDictionary *topicId = [obj[@"topic_id"] isKindOfClass:NSDictionary.class] ? obj[@"topic_id"] : nil;
		int64_t topic = [(topicId[@"forum_topic_id"] ?: topicId[@"message_thread_id"]) longLongValue];
		[self.client tellChat:actingChat action:phrase topic:topic];
		return YES;
	}

	// Whether a supergroup is a forum is a property of the supergroup, not of
	// the chat, and it arrives in an update of its own. Chats already built
	// from that supergroup have to be told.
	case TGUpdateSupergroup: {
		NSDictionary *group = obj[@"supergroup"];
		NSNumber *groupId = group[@"id"];
		if (!groupId)
			return YES;
		BOOL isForum = [group[@"is_forum"] boolValue];
		NSNumber *ring = @(TGUStoryRing(group[@"active_story_state"]));
		BOOL forumSame = [self.client.forumSupergroups[groupId] boolValue] == isForum &&
				self.client.forumSupergroups[groupId];
		self.client.forumSupergroups[groupId] = @(isForum);

		for (NSMutableDictionary *chat in self.client.chatsById.allValues){
			if (![chat[@"supergroupId"] isEqual:groupId])
				continue;
			if (forumSame && [chat[@"storyRing"] isEqual:ring])
				continue;
			chat[@"isForum"] = @(isForum);
			chat[@"storyRing"] = ring;
			[self.client markChatRowDirty:[chat[@"id"] longLongValue]];
		}
		return YES;
	}

	// A private chat's id is the user's id, so presence lands straight on the
	// chat the list is drawing.
	case TGUpdateUserStatus: {
		int64_t userId = [obj[@"user_id"] longLongValue];
		if (self.client.rawUsersById[@(userId)] && [obj[@"status"] isKindOfClass:NSDictionary.class]){
			NSMutableDictionary *cachedUser = [self.client.rawUsersById[@(userId)] mutableCopy];
			cachedUser[@"status"] = obj[@"status"];
			self.client.rawUsersById[@(userId)] = cachedUser;
		}
		NSMutableDictionary *chat = self.client.chatsById[obj[@"user_id"]];
		// Presence screens (chat header, profile status) hear this even when
		// the user sits in no loaded chat.
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGUserStatusChangedNotification
							  object:nil
							userInfo:@{@"userId" : @(userId)}];
		if (!chat)
			return YES;
		NSTimeInterval now = [NSDate date].timeIntervalSince1970;
		BOOL online = TGUserStatusOnlineAt(obj[@"status"], now);
		NSTimeInterval expires = online ? [obj[@"status"][@"expires"] doubleValue] : 0;
		chat[@"onlineUntil"] = @(expires);
		// TDLib says nothing when the online time runs out, so the dot would
		// stay lit until the next status: one check at the expiry instead.
		if (expires > now){
			TGClient *client = self.client;
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((expires - now + 1) * NSEC_PER_SEC)),
					dispatch_get_main_queue(), ^{
				NSMutableDictionary *row = client.chatsById[@(userId)];
				if (![row[@"onlineUntil"] isEqual:@(expires)] || ![row[@"isOnline"] boolValue])
					return;
				row[@"isOnline"] = @NO;
				[client markChatRowDirty:userId];
			});
		}
		if ([chat[@"isOnline"] boolValue] == online)
			return YES;
		chat[@"isOnline"] = @(online);
		[self.client markChatRowDirty:userId];
		return YES;
	}

	case TGUpdateChatActionBar: {
		// The bar over a chat nobody knows follows the update, not only the
		// fetch; whichever chat is open hears the notification and redraws.
		int64_t chatId = [obj[@"chat_id"] longLongValue];
		NSMutableDictionary *row = self.client.chatsById[@(chatId)];
		if (row){
			[self.client mergeActionBar:obj[@"action_bar"] intoChatRow:row];
			[self.client markChatRowDirty:chatId];
		}
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGChatActionBarChangedNotification
							  object:@(chatId)];
		return YES;
	}

	case TGUpdateChatBusinessBotManageBar: {
		// The bar a Business bot keeps over a chat it answers in: same
		// redraw path as the action bar.
		int64_t chatId = [obj[@"chat_id"] longLongValue];
		NSMutableDictionary *row = self.client.chatsById[@(chatId)];
		if (row){
			[row removeObjectForKey:@"businessBot"];
			[row addEntriesFromDictionary:TGBusinessBotBarFields(obj[@"business_bot_manage_bar"])];
			[self.client markChatRowDirty:chatId];
		}
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGChatActionBarChangedNotification
							  object:@(chatId)];
		return YES;
	}

	case TGUpdateChatFolders: {
		NSMutableArray *out = [NSMutableArray array];
		for (NSDictionary *f in obj[@"chat_folders"]){
			NSString *title = TGUFolderTitle(f);
			// A raw dump only when tdlib's nested naming defeats us again -
			// the syslog line then tells the exact key it moved to.
#if TG_DEV
			if (!title.length)
				NSLog(@"TGClient: B3 chat_folders raw: %@", f);
#endif
			[out addObject:@{@"id" : @(f[@"id"] ? [f[@"id"] longLongValue] : 0),
							 @"title" : title}];
		}
		self.client.mainListPosition = [obj[@"main_chat_list_position"] integerValue];
		self.client.folderTagsEnabled = [obj[@"are_tags_enabled"] boolValue];
		self.client.folders = out;
		NSLog(@"TGClient: %lu folders", (unsigned long)out.count);
		// The chat list learns the pill strip and the All chats merge from
		// this update too; silently returning left both stale until the
		// user wandered into a folder and back. The call site is main.
		[self.client chatsChanged];
		return YES;
	}
	case TGUpdateGroupCall:
		[[NSNotificationCenter defaultCenter]
			postNotificationName:TGCallUpdateNotification object:self
						  userInfo:@{@"update" : obj}];
		return YES;
	case TGUpdateGroupCallParticipant:
		[[NSNotificationCenter defaultCenter]
			postNotificationName:TGCallUpdateNotification object:self
						  userInfo:@{@"update" : obj}];
		return YES;
	case TGUpdateGroupCallParticipants:
		[[NSNotificationCenter defaultCenter]
			postNotificationName:TGCallUpdateNotification object:self
						  userInfo:@{@"update" : obj}];
		return YES;
	case TGUpdateNewGroupCallMessage:
		[[NSNotificationCenter defaultCenter]
			postNotificationName:TGCallUpdateNotification object:self
						  userInfo:@{@"update" : obj}];
		return YES;
	case TGUpdateGroupCallMessagesDeleted:
		[[NSNotificationCenter defaultCenter]
			postNotificationName:TGCallUpdateNotification object:self
						  userInfo:@{@"update" : obj}];
		return YES;
	case TGUpdateGroupCallMessageSendFailed:
		[[NSNotificationCenter defaultCenter]
			postNotificationName:TGCallUpdateNotification object:self
						  userInfo:@{@"update" : obj}];
		return YES;
	case TGUpdateDirectMessagesChatTopic:
		[self.client applyDirectMessagesChatTopic:obj[@"topic"]];
		return YES;
	case TGUpdateTextCompositionStyles:
		[self.client applyTextCompositionStylesUpdate:obj];
		return YES;
	// Other settings, other channels in the feed: the open News page asks again.
	case TGUpdateNewsfeedSettings:
	case TGUpdateNewsfeedReadPosition: {
		NSMutableDictionary *info = [NSMutableDictionary dictionary];
		if ([obj[@"read_position"] isKindOfClass:NSDictionary.class])
			info[@"readPosition"] = obj[@"read_position"];
		NSDictionary *settings = TGNewsfeedSettingsFromTD(obj[@"settings"]);
		if (settings){
			self.client.newsfeedSettingsValue = settings;
			info[@"settings"] = settings;
		}
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGNewsfeedChangedNotification
							  object:self.client
							userInfo:info];
		return YES;
	}
	case TGUpdateStakeDiceState:
		[self.client applyStakeDiceStateUpdate:obj];
		return YES;
	case TGUpdateChatEmojiStatus: {
		// The badge on a chat: keep it on the row, and tell an open profile.
		[self.client applyChatUpdate:obj];
		NSNumber *chatId = obj[@"chat_id"];
		if (chatId)
			[[NSNotificationCenter defaultCenter]
					postNotificationName:TGFullInfoChangedNotification object:self
								userInfo:@{@"kind" : @"chat", @"id" : chatId}];
		return YES;
	}
	case TGUpdateUnreadChatCount: {
		NSLog(@"TGClient: %@ total=%@ list=%@", type, obj[@"total_count"],
				obj[@"chat_list"][@"@type"]);
		return YES;
	}
	default:
		// Not claimed: "error" has to fall through to handleUpdate's error
		// branch. Claiming everything here swallowed every unclaimed TDLib
		// error, and the login spinner waited forever on a wrong number (B40).
		break;
	}
	if ([type isEqualToString:@"updateFileDownloads"]) {
		self.client.fileDownloadsTotalSizeValue = [obj[@"total_size"] longLongValue];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:@"TGFileDownloadsUpdatedNotification" object:self
							userInfo:@{@"totalSize" : @(self.client.fileDownloadsTotalSizeValue),
									   @"totalCount" : @([obj[@"total_count"] integerValue]),
									   @"downloadedSize" : @([obj[@"downloaded_size"] longLongValue])}];
		return YES;
	}
	if ([type isEqualToString:@"updateChatBoost"]) {
		NSDictionary *boost = [obj[@"boost"] isKindOfClass:NSDictionary.class] ? obj[@"boost"] : @{};
		int64_t chatId = [obj[@"chat_id"] longLongValue];
		if (chatId && boost.count) {
			[[NSNotificationCenter defaultCenter]
					postNotificationName:@"TGChatBoostUpdatedNotification" object:self
								userInfo:@{@"chatId" : @(chatId), @"boost" : boost}];
		}
		return YES;
	}
	if ([type isEqualToString:@"updateGroupCallVerificationState"]) {
		(void)[obj[@"generation"] integerValue];
		[[NSNotificationCenter defaultCenter]
			postNotificationName:TGCallUpdateNotification object:self
						  userInfo:@{@"update" : obj}];
		return YES;
	}
	if ([type isEqualToString:@"updateGroupCallMessageLevels"] ||
			[type isEqualToString:@"updateLiveStoryTopDonors"] ||
			[type isEqualToString:@"updateNewGroupCallPaidReaction"]) {
		[[NSNotificationCenter defaultCenter]
			postNotificationName:TGCallUpdateNotification object:self
						  userInfo:@{@"update" : obj}];
		return YES;
	}
	return NO;
}

- (BOOL)handleNativeMiscEvent:(TGNativeTypeId)typeId data:(const void *)data {
	switch (typeId) {
	case TG_TYPE_updateSpeechRecognitionTrial: {
		const TGNative_updateSpeechRecognitionTrial *u =
				(const TGNative_updateSpeechRecognitionTrial *)data;
		self.client.speechTrialLeftValue = @(u->left_count);
		self.client.speechTrialWeekly = u->weekly_count;
		self.client.speechTrialResetDate = (double)u->next_reset_date;
		return YES;
	}
	case TG_TYPE_updateChatAction: {
		const TGNative_updateChatAction *u = (const TGNative_updateChatAction *)data;
		NSString *phrase = nil;
		switch (u->action.type_id) {
		case TG_TYPE_chatActionTyping:
			phrase = @"typing...";
			break;
		case TG_TYPE_chatActionRecordingVoiceNote:
			phrase = @"recording audio...";
			break;
		case TG_TYPE_chatActionRecordingVideoNote:
		case TG_TYPE_chatActionRecordingVideo:
			phrase = @"recording video...";
			break;
		case TG_TYPE_chatActionUploadingPhoto:
			phrase = @"sending a photo...";
			break;
		case TG_TYPE_chatActionUploadingVideo:
			phrase = @"sending a video...";
			break;
		case TG_TYPE_chatActionChoosingSticker:
			phrase = @"choosing a sticker...";
			break;
		case TG_TYPE_chatActionStartPlayingGame:
			phrase = @"playing a game...";
			break;
		case TG_TYPE_chatActionUploadingVoiceNote:
		case TG_TYPE_chatActionUploadingDocument:
		case TG_TYPE_chatActionUploadingVideoNote:
			phrase = @"sending a file...";
			break;
		default:
			break;
		}
		int64_t actingChat = u->chat_id;
		int64_t actor = (u->sender_id.type_id == TG_TYPE_messageSenderUser)
				? u->sender_id.as.messageSenderUser.user_id : 0;
		NSMutableDictionary *acting = self.client.chatsById[@(actingChat)];
		if (phrase && actor && [acting[@"isGroup"] boolValue] &&
				actor != [self.client.me[@"id"] longLongValue]) {
			NSString *name = [self.client nameForUserId:actor];
			if (name.length)
				phrase = [NSString stringWithFormat:@"%@: %@", name, phrase];
		}
		if (acting) {
			acting[@"action"] = phrase ?: @"";
			[self.client markChatRowDirty:actingChat];
		}
		int64_t topic = u->topic_id.type_id == TG_TYPE_messageTopicForum
				? u->topic_id.as.messageTopicForum.forum_topic_id
				: u->topic_id.type_id == TG_TYPE_messageTopicThread
				? u->topic_id.as.messageTopicThread.message_thread_id : 0;
		[self.client tellChat:actingChat action:phrase topic:topic];
		return YES;
	}
	case TG_TYPE_updateSupergroup: {
		const TGNative_updateSupergroup *u = (const TGNative_updateSupergroup *)data;
		NSNumber *groupId = @(u->supergroup.id);
		BOOL isForum = (u->supergroup.is_forum != 0);
		NSInteger ringVal = 0;
		switch (u->supergroup.active_story_state.type_id) {
		case TG_TYPE_activeStoryStateRead:
			ringVal = 1;
			break;
		case TG_TYPE_activeStoryStateUnread:
		case TG_TYPE_activeStoryStateLive:
			ringVal = 2;
			break;
		default:
			break;
		}
		NSNumber *ring = @(ringVal);
		BOOL forumSame = [self.client.forumSupergroups[groupId] boolValue] == isForum &&
				self.client.forumSupergroups[groupId];
		self.client.forumSupergroups[groupId] = @(isForum);
		for (NSMutableDictionary *chat in self.client.chatsById.allValues) {
			if (![chat[@"supergroupId"] isEqual:groupId])
				continue;
			if (forumSame && [chat[@"storyRing"] isEqual:ring])
				continue;
			chat[@"isForum"] = @(isForum);
			chat[@"storyRing"] = ring;
			[self.client markChatRowDirty:[chat[@"id"] longLongValue]];
		}
		return YES;
	}
	case TG_TYPE_updateChatFolders: {
		const TGNative_updateChatFolders *u = (const TGNative_updateChatFolders *)data;
		NSMutableArray *out = [NSMutableArray arrayWithCapacity:u->chat_folders_count];
		for (size_t i = 0; i < u->chat_folders_count; ++i) {
			const TGNative_chatFolderInfo *f = &u->chat_folders[i];
			NSString *title = (f->name.text.text && f->name.text.text[0]) ? @(f->name.text.text) : @"";
			[out addObject:@{@"id" : @(f->id), @"title" : title}];
		}
		self.client.mainListPosition = u->main_chat_list_position;
		self.client.folderTagsEnabled = u->are_tags_enabled != 0;
		self.client.folders = out;
		NSLog(@"TGClient: %lu folders", (unsigned long)out.count);
		[self.client chatsChanged];
		return YES;
	}
	case TG_TYPE_updateUnreadChatCount: {
		const TGNative_updateUnreadChatCount *u = (const TGNative_updateUnreadChatCount *)data;
		NSLog(@"TGClient: updateUnreadChatCount total=%d list=%d", u->total_count, u->chat_list.type_id);
		return YES;
	}
	case TG_TYPE_updateFileGenerationStart: {
		const TGNative_updateFileGenerationStart *u = (const TGNative_updateFileGenerationStart *)data;
		NSDictionary *upd = @{
			@"@type" : @"updateFileGenerationStart",
			@"generation_id" : @(u->generation_id),
			@"original_path" : (u->original_path && u->original_path[0]) ? @(u->original_path) : @"",
			@"destination_path" : (u->destination_path && u->destination_path[0]) ? @(u->destination_path) : @"",
			@"conversion" : (u->conversion && u->conversion[0]) ? @(u->conversion) : @"",
		};
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFileGenerationUpdateNotification object:self
							userInfo:@{@"update" : upd}];
		return YES;
	}
	case TG_TYPE_updateFileGenerationStop: {
		const TGNative_updateFileGenerationStop *u = (const TGNative_updateFileGenerationStop *)data;
		NSDictionary *upd = @{
			@"@type" : @"updateFileGenerationStop",
			@"generation_id" : @(u->generation_id),
		};
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFileGenerationUpdateNotification object:self
							userInfo:@{@"update" : upd}];
		return YES;
	}
	case TG_TYPE_updateStakeDiceState: {
		const TGNative_updateStakeDiceState *u = (const TGNative_updateStakeDiceState *)data;
		NSMutableArray *suggested = [NSMutableArray arrayWithCapacity:u->state.suggested_stake_gram_amounts_count];
		for (size_t i = 0; i < u->state.suggested_stake_gram_amounts_count; ++i)
			[suggested addObject:@(u->state.suggested_stake_gram_amounts[i])];
		NSMutableArray *prizes = [NSMutableArray arrayWithCapacity:u->state.prize_per_mille_count];
		for (size_t i = 0; i < u->state.prize_per_mille_count; ++i)
			[prizes addObject:@(u->state.prize_per_mille[i])];
		self.client.stakeDiceStateValue = @{
			@"stateHash" : (u->state.state_hash && u->state.state_hash[0]) ? @(u->state.state_hash) : @"",
			@"stakeAmount" : @(u->state.stake_gram_amount),
			@"suggestedAmounts" : suggested,
			@"currentStreak" : @(u->state.current_streak),
			@"prizePerMille" : prizes,
			@"streakPrizePerMille" : @(u->state.streak_prize_per_mille),
		};
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGStakeDiceStateChangedNotification object:self.client];
		return YES;
	}
	case TG_TYPE_updateTextCompositionStyles: {
		const TGNative_updateTextCompositionStyles *u = (const TGNative_updateTextCompositionStyles *)data;
		NSMutableArray *rows = [NSMutableArray arrayWithCapacity:u->styles_count];
		for (size_t i = 0; i < u->styles_count; ++i) {
			const TGNative_textCompositionStyle *s = &u->styles[i];
			[rows addObject:@{
				@"name" : (s->name && s->name[0]) ? @(s->name) : @"",
				@"customEmojiId" : @(s->custom_emoji_id),
				@"title" : (s->title && s->title[0]) ? @(s->title) : @"",
			}];
		}
		self.client.textCompositionStylesValue = rows;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGTextCompositionStylesChangedNotification object:self.client];
		return YES;
	}
	case TG_TYPE_updateGroupCallMessagesDeleted: {
		const TGNative_updateGroupCallMessagesDeleted *u =
				(const TGNative_updateGroupCallMessagesDeleted *)data;
		NSMutableArray *mids = [NSMutableArray arrayWithCapacity:u->message_ids_count];
		for (size_t i = 0; i < u->message_ids_count; ++i)
			[mids addObject:@(u->message_ids[i])];
		NSDictionary *upd = @{
			@"@type" : @"updateGroupCallMessagesDeleted",
			@"group_call_id" : @(u->group_call_id),
			@"message_ids" : mids,
		};
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGCallUpdateNotification object:self
							userInfo:@{@"update" : upd}];
		return YES;
	}
	case TG_TYPE_updateGroupCallMessageSendFailed: {
		const TGNative_updateGroupCallMessageSendFailed *u =
				(const TGNative_updateGroupCallMessageSendFailed *)data;
		NSDictionary *upd = @{
			@"@type" : @"updateGroupCallMessageSendFailed",
			@"group_call_id" : @(u->group_call_id),
			@"message_id" : @(u->message_id),
			@"error" : @{
				@"code" : @(u->error.code),
				@"message" : (u->error.message && u->error.message[0]) ? @(u->error.message) : @"",
			},
		};
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGCallUpdateNotification object:self
							userInfo:@{@"update" : upd}];
		return YES;
	}
	case TG_TYPE_updateChatEmojiStatus: {
		const TGNative_updateChatEmojiStatus *u = (const TGNative_updateChatEmojiStatus *)data;
		NSMutableDictionary *info = [self ensureChatRowForId:u->chat_id];
		if (info) {
			if (u->emoji_status.type.type_id == TG_TYPE_emojiStatusTypeCustomEmoji) {
				int64_t cid = u->emoji_status.type.as.emojiStatusTypeCustomEmoji.custom_emoji_id;
				info[@"emojiStatusId"] = @(cid);
			} else if (u->emoji_status.type.type_id == TG_TYPE_emojiStatusTypeUpgradedGift) {
				int64_t cid = u->emoji_status.type.as.emojiStatusTypeUpgradedGift.model_custom_emoji_id;
				info[@"emojiStatusId"] = @(cid);
			} else {
				[info removeObjectForKey:@"emojiStatus"];
				[info removeObjectForKey:@"emojiStatusId"];
			}
		}
		[self finishChatRowUpdate:u->chat_id];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFullInfoChangedNotification object:self
							userInfo:@{@"kind" : @"chat", @"id" : @(u->chat_id)}];
		return YES;
	}
	case TG_TYPE_updateUserStatus: {
		const TGNative_updateUserStatus *u = (const TGNative_updateUserStatus *)data;
		int64_t userId = u->user_id;
		NSDictionary *cached = self.client.rawUsersById[@(userId)];
		if (cached) {
			NSMutableDictionary *cachedUser = [cached mutableCopy];
			switch (u->status.type_id) {
			case TG_TYPE_userStatusOnline:
				cachedUser[@"status"] = @{@"@type" : @"userStatusOnline",
				                          @"expires" : @(u->status.as.userStatusOnline.expires)};
				break;
			case TG_TYPE_userStatusOffline:
				cachedUser[@"status"] = @{@"@type" : @"userStatusOffline",
				                          @"was_online" : @(u->status.as.userStatusOffline.was_online)};
				break;
			case TG_TYPE_userStatusRecently:
				cachedUser[@"status"] = @{@"@type" : @"userStatusRecently",
				                          @"by_my_privacy_settings" : @(u->status.as.userStatusRecently.by_my_privacy_settings != 0)};
				break;
			case TG_TYPE_userStatusLastWeek:
				cachedUser[@"status"] = @{@"@type" : @"userStatusLastWeek",
				                          @"by_my_privacy_settings" : @(u->status.as.userStatusLastWeek.by_my_privacy_settings != 0)};
				break;
			case TG_TYPE_userStatusLastMonth:
				cachedUser[@"status"] = @{@"@type" : @"userStatusLastMonth",
				                          @"by_my_privacy_settings" : @(u->status.as.userStatusLastMonth.by_my_privacy_settings != 0)};
				break;
			default:
				cachedUser[@"status"] = @{@"@type" : @"userStatusEmpty"};
				break;
			}
			self.client.rawUsersById[@(userId)] = cachedUser;
		}
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGUserStatusChangedNotification
							  object:nil
							userInfo:@{@"userId" : @(userId)}];
		NSMutableDictionary *chat = self.client.chatsById[@(userId)];
		if (!chat)
			return YES;
		NSTimeInterval now = [NSDate date].timeIntervalSince1970;
		BOOL online = (u->status.type_id == TG_TYPE_userStatusOnline &&
		               (double)u->status.as.userStatusOnline.expires > now);
		NSTimeInterval expires = online ? (double)u->status.as.userStatusOnline.expires : 0;
		chat[@"onlineUntil"] = @(expires);
		if (expires > now) {
			TGClient *client = self.client;
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((expires - now + 1) * NSEC_PER_SEC)),
					dispatch_get_main_queue(), ^{
				NSMutableDictionary *row = client.chatsById[@(userId)];
				if (![row[@"onlineUntil"] isEqual:@(expires)] || ![row[@"isOnline"] boolValue])
					return;
				row[@"isOnline"] = @NO;
				[client markChatRowDirty:userId];
			});
		}
		if ([chat[@"isOnline"] boolValue] == online)
			return YES;
		chat[@"isOnline"] = @(online);
		[self.client markChatRowDirty:userId];
		return YES;
	}
	default:
		return NO;
	}
}

@end

// vim:ft=objc
