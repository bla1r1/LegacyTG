//
// TGUpdateHandlers+Files.m - one family of update* branches.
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
#import "TGNewsfeed.h"
#import "TGBase64.h"
#import "TGCall.h"
#include "TGUpdateType.h"

@interface TGClient (TGUpdateHandlerPrivate)
- (void)markSavedMessagesRow;
@end

@implementation TGUpdateHandlers (Files)

- (void)noteOptionChangedFromOffered:(BOOL)wasOffered {
	if (TGNewsfeedIsOffered() != wasOffered)
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGNewsfeedOfferedChangedNotification object:nil];
}

- (void)applyConnectionState:(TGConnectionState)state text:(NSString *)text {
	self.client.connectionState = state;
	if (self.client.onConnectionState)
		self.client.onConnectionState(state, text);
	[[NSNotificationCenter defaultCenter]
			postNotificationName:TGConnectionStateChangedNotification
						  object:nil
						userInfo:@{@"state" : @(state),
								   @"text"  : text ?: @""}];
}

- (BOOL)handleFilesUpdates:(NSString *)type kind:(TGUpdateType)kind obj:(NSDictionary *)obj {
	switch (kind){
	case TGUpdateFileAddedToDownloads:
	case TGUpdateFileDownload:
	case TGUpdateFileDownloads:
	case TGUpdateSpeedLimitNotification:
		// Official's tooltip in the chat that is loading: which way the
		// speed is capped.
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGSpeedLimitNotification object:self
							userInfo:@{@"upload" : obj[@"is_upload"] ?: @NO}];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGDownloadsChangedNotification object:self];
		return YES;
	case TGUpdateFileRemovedFromDownloads: {
		// Settings > Downloads is the one screen built from a single
		// searchFileDownloads answer, so it had no way of noticing a download
		// that finished, paused or was removed from another device.
		// updateFile carries the bytes; the list membership is only here.
		// The speed limit rides along: throttled progress is a change the
		// rows should re-read too.
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGDownloadsChangedNotification object:self];
		return YES;
	}
	case TGUpdateUserFullInfo:
	case TGUpdateBasicGroup:
	case TGUpdateBasicGroupFullInfo:
	case TGUpdateSupergroupFullInfo: {
		// Bios, member counts and admin rights live in the full record, which
		// is fetched per screen and never refreshed. updateSupergroup was
		// handled, none of the full infos were - so a bio edited elsewhere
		// needed the profile closed and reopened.
		NSString *kind = @"user";
		NSNumber *peerId = obj[@"user_id"];
		if (!peerId){
			peerId = obj[@"basic_group_id"] ?: obj[@"basic_group"][@"id"];
			kind = @"basicGroup";
		}
		if (!peerId){
			peerId = obj[@"supergroup_id"];
			kind = @"supergroup";
		}
		if (!peerId)
			return YES;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFullInfoChangedNotification object:self
							userInfo:@{@"kind" : kind, @"id" : peerId}];
		return YES;
	}
	case TGUpdateOption: {
		// Limits, flags and the server clock. Kept in the C++ store rather
		// than answered once by getOption and never corrected.
		NSString *name = obj[@"name"];
		NSDictionary *value = obj[@"value"];
		if (!name.length || ![value isKindOfClass:NSDictionary.class])
			return YES;
		NSString *kind = value[@"@type"];
		const char *key = name.UTF8String;
		BOOL offered = TGNewsfeedIsOffered();
		if ([kind isEqualToString:@"optionValueBoolean"]){
			TGOptionSetBoolean(key, [value[@"value"] boolValue]);
		} else if ([kind isEqualToString:@"optionValueInteger"]){
			// int64 comes over JSON as a string; both shapes answer this.
			TGOptionSetInteger(key, [value[@"value"] longLongValue]);
		} else if ([kind isEqualToString:@"optionValueString"]){
			TGOptionSetString(key, [value[@"value"] UTF8String]);
		} else {
			TGOptionClear(key);
		}
		[self noteOptionChangedFromOffered:offered];
		return YES;
	}
	case TGUpdateConnectionState: {
		NSString *st = obj[@"state"][@"@type"];
		NSLog(@"TGClient: connection %@", st);

		TGConnectionState state = TGConnectionStateUnknown;
		NSString *text = nil;
		if ([st isEqualToString:@"connectionStateWaitingForNetwork"]){
			state = TGConnectionStateWaitingForNetwork; text = @"Waiting for network";
		} else if ([st isEqualToString:@"connectionStateConnecting"] ||
				   [st isEqualToString:@"connectionStateConnectingToProxy"]){
			state = TGConnectionStateConnecting; text = @"Connecting";
		} else if ([st isEqualToString:@"connectionStateUpdating"]){
			state = TGConnectionStateUpdating; text = @"Updating...";
		} else if ([st isEqualToString:@"connectionStateReady"]){
			state = TGConnectionStateReady; text = nil;
		}

		[self applyConnectionState:state text:text];
		return YES;
	}
	// The state of a secret chat - whether the other device has answered
	// the exchange yet - is the one thing its header has to breathe.
	case TGUpdateSecretChat: {
		NSDictionary *sc = obj[@"secret_chat"];
		NSString *st = sc[@"state"][@"@type"] ?: @"";
		NSString *word = @"pending";
		if ([st isEqualToString:@"secretChatStatePending"])      word = @"pending";
		else if ([st isEqualToString:@"secretChatStateReady"])   word = @"ready";
		else if ([st isEqualToString:@"secretChatStateClosed"])  word = @"closed";
		else                                                     word = @"unknown";
		[self.client tellSecretChat:[sc[@"id"] integerValue] state:word];
		return YES;
	}

	case TGUpdateNewCallSignalingData: {
		NSData *data = TGBase64Decode(obj[@"data"]);
#if TG_DEV
		NSLog(@"TGClient: <<< updateNewCallSignalingData call_id=%@ len=%lu", obj[@"call_id"], (unsigned long)data.length);
#endif
		[[TGCall shared] handleSignalingData:data];
		return YES;
	}

	case TGUpdateCall: {
#if TG_DEV
		NSLog(@"TGClient: <<< updateCall: %@", obj[@"call"]);
#endif
		// TDLib signals the call; TGCall owns the audio.
		[[TGCall shared] handleUpdate:obj[@"call"]];
		return YES;
	}

	default:
		break;
	}
	return NO;
}

- (BOOL)handleNativeFilesEvent:(TGNativeTypeId)typeId data:(const void *)data {
	switch (typeId) {
	case TG_TYPE_updateSpeedLimitNotification: {
		const TGNative_updateSpeedLimitNotification *u = (const TGNative_updateSpeedLimitNotification *)data;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGSpeedLimitNotification object:self
							userInfo:@{@"upload" : @(u->is_upload != 0)}];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGDownloadsChangedNotification object:self];
		return YES;
	}
	case TG_TYPE_updateFileAddedToDownloads:
	case TG_TYPE_updateFileDownload:
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGSpeedLimitNotification object:self
							userInfo:@{@"upload" : @NO}];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGDownloadsChangedNotification object:self];
		return YES;
	case TG_TYPE_updateFileDownloads: {
		const TGNative_updateFileDownloads *u = (const TGNative_updateFileDownloads *)data;
		self.client.fileDownloadsTotalSizeValue = u->total_size;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGSpeedLimitNotification object:self
							userInfo:@{@"upload" : @NO}];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGDownloadsChangedNotification object:self];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:@"TGFileDownloadsUpdatedNotification" object:self
							userInfo:@{@"totalSize" : @(u->total_size),
									   @"totalCount" : @(u->total_count),
									   @"downloadedSize" : @(u->downloaded_size)}];
		return YES;
	}
	case TG_TYPE_updateFileRemovedFromDownloads:
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGDownloadsChangedNotification object:self];
		return YES;
	case TG_TYPE_updateUserFullInfo: {
		const TGNative_updateUserFullInfo *u = (const TGNative_updateUserFullInfo *)data;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFullInfoChangedNotification object:self
							userInfo:@{@"kind" : @"user", @"id" : @(u->user_id)}];
		return YES;
	}
	case TG_TYPE_updateBasicGroup: {
		const TGNative_updateBasicGroup *u = (const TGNative_updateBasicGroup *)data;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFullInfoChangedNotification object:self
							userInfo:@{@"kind" : @"basicGroup", @"id" : @(u->basic_group.id)}];
		return YES;
	}
	case TG_TYPE_updateBasicGroupFullInfo: {
		const TGNative_updateBasicGroupFullInfo *u = (const TGNative_updateBasicGroupFullInfo *)data;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFullInfoChangedNotification object:self
							userInfo:@{@"kind" : @"basicGroup", @"id" : @(u->basic_group_id)}];
		return YES;
	}
	case TG_TYPE_updateSupergroupFullInfo: {
		const TGNative_updateSupergroupFullInfo *u = (const TGNative_updateSupergroupFullInfo *)data;
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGFullInfoChangedNotification object:self
							userInfo:@{@"kind" : @"supergroup", @"id" : @(u->supergroup_id)}];
		return YES;
	}
	case TG_TYPE_updateSecretChat: {
		const TGNative_updateSecretChat *u = (const TGNative_updateSecretChat *)data;
		NSString *word = @"unknown";
		switch (u->secret_chat.state.type_id) {
		case TG_TYPE_secretChatStatePending: word = @"pending"; break;
		case TG_TYPE_secretChatStateReady:   word = @"ready"; break;
		case TG_TYPE_secretChatStateClosed:  word = @"closed"; break;
		default: break;
		}
		[self.client tellSecretChat:(NSInteger)u->secret_chat.id state:word];
		return YES;
	}
	case TG_TYPE_updateNewCallSignalingData: {
		const TGNative_updateNewCallSignalingData *u =
				(const TGNative_updateNewCallSignalingData *)data;
		NSData *sigData = (u->data.data && u->data.len > 0)
				? [NSData dataWithBytes:u->data.data length:u->data.len]
				: [NSData data];
		[[TGCall shared] handleSignalingData:sigData];
		return YES;
	}
	default:
		return NO;
	}
}

@end

// vim:ft=objc
