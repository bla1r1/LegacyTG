//
// TGUpdateHandlers.m - one place for every update* branch.
//
#import "TGOptions.h"
#import "TGNativeDict.h"
#import "TGUpdateHandlers.h"
#import "TGErrorText.h"
#import "TGClient.h"
#import "TGClientInternal.h"
#import "TGState.h"
#import "TGTransport.h"
#import "TGUpdateRouter.h"
#import "TGAccountSession.h"
#include "TGUpdateType.h"
#import "TGOptions.h"
#import "TGBase64.h"
#import "TGCall.h"
#import "TGUpdateHandlersSupport.h"

@interface TGClient (TGUpdateHandlerPrivate)
- (void)markSavedMessagesRow;
@end

@interface TGUpdateHandlers (Families)
- (BOOL)handleCoreUpdates:(NSString *)type kind:(TGUpdateType)kind obj:(NSDictionary *)obj;
- (BOOL)handleChatsUpdates:(NSString *)type kind:(TGUpdateType)kind obj:(NSDictionary *)obj;
- (BOOL)handleAccountUpdates:(NSString *)type kind:(TGUpdateType)kind obj:(NSDictionary *)obj;
- (BOOL)handleStoriesUpdates:(NSString *)type kind:(TGUpdateType)kind obj:(NSDictionary *)obj;
- (BOOL)handleNotificationsUpdates:(NSString *)type kind:(TGUpdateType)kind obj:(NSDictionary *)obj;
- (BOOL)handleFilesUpdates:(NSString *)type kind:(TGUpdateType)kind obj:(NSDictionary *)obj;
- (BOOL)handleMiscUpdates:(NSString *)type kind:(TGUpdateType)kind obj:(NSDictionary *)obj;
@end

@implementation TGUpdateHandlers

+ (instancetype)shared {
	static TGUpdateHandlers *handlers = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ handlers = [[TGUpdateHandlers alloc] init]; });
	return handlers;
}

- (void)handleUpdate:(NSDictionary *)obj {

	if ([[TGUpdateRouter shared] deliverResponse:obj])
		return;
	NSString *type = obj[@"@type"];
	// Looked up once. Each of the seven families used to convert the name
	// to UTF-8 and hash it again, for every update.
	const char *typeName = type.UTF8String;
	TGUpdateType kind = typeName ? TGUpdateTypeFor(typeName, strlen(typeName)) : TGUpdateUnknown;

#if TG_DEV
	if ([type hasPrefix:@"updateAuthorization"] || [type hasPrefix:@"authorization"] || [type isEqualToString:@"error"] || [type isEqualToString:@"ok"]) {
		NSLog(@"TGClient: <<< RECV: %@", obj);
	}
#endif

	// Log each response kind once - enough to see what TDLib actually sends
	// without dumping the user's messages into the log.
	static NSMutableSet *seen = nil;
	if (!seen) seen = [NSMutableSet set];
	if (type && ![seen containsObject:type]){
		[seen addObject:type];
		NSLog(@"TGClient: first %@", type);
	}

	// Answer to getMe. updateUser also carries our own record, but the direct
	// reply is the one that always has the phone number.
	if ([type isEqualToString:@"user"] && obj[@"phone_number"]){
		self.client.me = @{
			@"id"         : obj[@"id"] ?: @(0),
			@"first_name" : obj[@"first_name"] ?: @"",
			@"last_name"  : obj[@"last_name"] ?: @"",
			@"username"   : TGUFirstActiveUsername(obj) ?: (obj[@"username"] ?: @""),
			@"phone"      : obj[@"phone_number"] ?: @"",
		};
		// The switcher draws every account with its avatar and caps the list
		// by Premium; me itself keeps its old shape.
		NSDictionary *small = obj[@"profile_photo"][@"small"][@"local"];
		NSMutableDictionary *record = [self.client.me mutableCopy];
		record[@"is_premium"] = obj[@"is_premium"] ?: @NO;
		if ([small[@"is_downloading_completed"] boolValue] && [small[@"path"] length])
			record[@"photo_path"] = small[@"path"];
		// getMe is the first moment the active account's title and phone are
		// both known; the slot list has to carry them so the switcher can
		// name each account.
		[self.client recordActiveAccountFromMe:record];
		// loadChats runs before getMe, so the chat with yourself can arrive
		// before its id is known; re-mark it now that me is here.
		[self.client markSavedMessagesRow];
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGAccountMeChangedNotification object:self.client];
		// No phone number: stderr is a file in Caches and, before iOS 7, a
		// syslog any app can read.
		NSLog(@"TGClient: signed in");
		return;
	}

	if ([self handleCoreUpdates:type kind:kind obj:obj])
		return;
	if ([self handleChatsUpdates:type kind:kind obj:obj])
		return;
	if ([self handleAccountUpdates:type kind:kind obj:obj])
		return;
	if ([self handleStoriesUpdates:type kind:kind obj:obj])
		return;
	if ([self handleNotificationsUpdates:type kind:kind obj:obj])
		return;
	if ([self handleFilesUpdates:type kind:kind obj:obj])
		return;
	if ([self handleMiscUpdates:type kind:kind obj:obj])
		return;

	if ([type isEqualToString:@"error"]){
		NSString *msg = TGErrorTextFromTDError(obj);
#if TG_DEV
		NSLog(@"TGClient: <<< ERROR code=%@ msg=%@ details: %@", obj[@"code"], msg, obj);
#else
		NSLog(@"TGClient: <<< ERROR code=%@ msg=%@", obj[@"code"], msg);
#endif
		// An unclaimed 404 stays quiet, as before - but it no longer says
		// anything about the chat list: loadChats reads its own answer now.
		if ([obj[@"code"] intValue] == 404)
			return;
		NSString *rawMsg = [obj[@"message"] isKindOfClass:NSString.class] ? obj[@"message"] : @"";
		if ([rawMsg rangeOfString:@"setTdlibParameters"].location != NSNotFound)
			return;
		if (self.client.onError)
			self.client.onError(msg);
		return;
	}

}

- (void)handleNativeEvent:(int32_t)typeId requestId:(uint64_t)requestId data:(const void *)data {
	(void)requestId;
	if (!data)
		return;
	switch ((TGNativeTypeId)typeId) {
	case TG_TYPE_updateConnectionState: {
		const TGNative_updateConnectionState *u = (const TGNative_updateConnectionState *)data;
		TGConnectionState state = TGConnectionStateUnknown;
		NSString *text = nil;
		const char *name = "connectionStateUnknown";
		switch (u->state.type_id) {
		case TG_TYPE_connectionStateWaitingForNetwork:
			name = "connectionStateWaitingForNetwork";
			state = TGConnectionStateWaitingForNetwork; text = @"Waiting for network";
			break;
		case TG_TYPE_connectionStateConnecting:
		case TG_TYPE_connectionStateConnectingToProxy:
			name = "connectionStateConnecting";
			state = TGConnectionStateConnecting; text = @"Connecting";
			break;
		case TG_TYPE_connectionStateUpdating:
			name = "connectionStateUpdating";
			state = TGConnectionStateUpdating; text = @"Updating...";
			break;
		case TG_TYPE_connectionStateReady:
			name = "connectionStateReady";
			state = TGConnectionStateReady; text = nil;
			break;
		default:
			break;
		}
		// The bridge has no JSON dump any more; release.sh's emulator smoke and
		// devrun read this line. Connection changes are a few per session.
		NSLog(@"TGClient: <<< CONNECTION: %s", name);
		[self applyConnectionState:state text:text];
		break;
	}
	case TG_TYPE_updateOption: {
		const TGNative_updateOption *u = (const TGNative_updateOption *)data;
		if (!u->name || !u->name[0])
			break;
		switch (u->value.type_id) {
		case TG_TYPE_optionValueBoolean:
			TGOptionSetBoolean(u->name, u->value.as.optionValueBoolean.value != 0);
			break;
		case TG_TYPE_optionValueInteger:
			TGOptionSetInteger(u->name, u->value.as.optionValueInteger.value);
			break;
		case TG_TYPE_optionValueString:
			TGOptionSetString(u->name, u->value.as.optionValueString.value ?: "");
			break;
		default:
			TGOptionClear(u->name);
			break;
		}
		break;
	}
	case TG_TYPE_updateFile: {
		const TGNative_updateFile *u = (const TGNative_updateFile *)data;
		const TGNative_file *f = &u->file;
		NSString *path = (f->local.path && f->local.path[0]) ? @(f->local.path) : nil;
		[self applyFileUpdateId:f->id
		           expectedSize:(double)f->expected_size
		    isDownloadingActive:(f->local.is_downloading_active != 0)
		         downloadedSize:(double)f->local.downloaded_size
		 isDownloadingCompleted:(f->local.is_downloading_completed != 0)
		              localPath:path
		      isUploadingActive:(f->remote.is_uploading_active != 0)
		           uploadedSize:(double)f->remote.uploaded_size
		             legacyFile:nil];
		break;
	}
	case TG_TYPE_updateUnreadMessageCount: {
		const TGNative_updateUnreadMessageCount *u = (const TGNative_updateUnreadMessageCount *)data;
		BOOL mainList = (u->chat_list.type_id == TG_TYPE_NONE ||
		                 u->chat_list.type_id == TG_TYPE_chatListMain);
		[self applyUnreadMessageCount:u->unread_unmuted_count isMainList:mainList];
		break;
	}
	case TG_TYPE_error: {
		const TGNative_error *err = (const TGNative_error *)data;
		NSLog(@"TGClient: <<< ERROR code=%d msg=%s", err->code, err->message ?: "");
		if (err->code == 404)
			break;
		if (err->message && strstr(err->message, "setTdlibParameters") != NULL)
			break;
		if (self.client.onError && err->message)
			self.client.onError(@(err->message));
		break;
	}
	default:
		if ([self handleNativeCoreEvent:(TGNativeTypeId)typeId data:data])
			return;
		if ([self handleNativeFilesEvent:(TGNativeTypeId)typeId data:data])
			return;
		if ([self handleNativeNotificationsEvent:(TGNativeTypeId)typeId data:data])
			return;
		if ([self handleNativeStoriesEvent:(TGNativeTypeId)typeId data:data])
			return;
		if ([self handleNativeAccountEvent:(TGNativeTypeId)typeId data:data])
			return;
		if ([self handleNativeMiscEvent:(TGNativeTypeId)typeId data:data])
			return;
		if ([self handleNativeChatsEvent:(TGNativeTypeId)typeId data:data])
			return;
		NSDictionary *dict = TGNativeObjectToDict((TGNativeTypeId)typeId, data);
		if (dict)
			[self handleUpdate:dict];
		break;
	}
}

@end

// vim:ft=objc
