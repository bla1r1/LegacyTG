#import "TGAppActivity.h"
#import "TGGhostMode.h"
#import "TGClientInternal.h"
#import "TGTransport.h"
#import "TGNativeDict_Decls_Payments.h"
#import "TGUpdateRouter.h"
#import "TGAccountSession.h"
#import "TGState.h"
#import "TGUpdateHandlers.h"
#import "TGBase64.h"
#import "TGDatabaseKey.h"
#import "TGPasscode.h"
#import "TGCapabilities.h"
#import "TGOptions.h"
#import "TGMessageEntityTools.h"
#import "TGCall.h"
#include "TGUpdateType.h"
#include <dlfcn.h>
#include "api_id.h"

/// The saved-chat row rule lives beside mergeChat in TGClient+Chats.mm.
@interface TGClient (SavedMessagesRow)
- (void)markSavedMessagesRow;
@end

/// The plain string a folder is named with. tdlib nests the name two levels
/// deep: chatFolderInfo.name is a chatFolderName whose "text" is itself a
/// formattedText, and only THAT "text" is the string. The old chain stopped
/// one level short (B3 - every folder parsed as an empty string), and the
/// pill strip had three nameless tabs to show for it.
NSString *TGPlainTitle(id value){
	while ([value isKindOfClass:NSDictionary.class])
		value = value[@"text"];
	return [value isKindOfClass:NSString.class] ? value : nil;
}

NSString *const TGChatReadOutboxChangedNotification = @"TGChatReadOutboxChangedNotification";
NSString *const TGMessageSendStateChangedNotification = @"TGMessageSendStateChangedNotification";
NSString *const TGChatsChangedNotification = @"TGChatsChangedNotification";
NSString *const TGChatReplyMarkupChangedNotification = @"TGChatReplyMarkupChangedNotification";
NSString *const TGConnectionStateChangedNotification = @"TGConnectionStateChangedNotification";
NSString *const TGUserStatusChangedNotification = @"TGUserStatusChangedNotification";
NSString *const TGInAppNotificationReceivedNotification = @"TGInAppNotificationReceivedNotification";
NSString *const TGUnreadTotalChangedNotification = @"TGUnreadTotalChangedNotification";
NSString *const TGDownloadsChangedNotification = @"TGDownloadsChangedNotification";
NSString *const TGFullInfoChangedNotification = @"TGFullInfoChangedNotification";
NSString *const TGStickerListsChangedNotification = @"TGStickerListsChangedNotification";
NSString *const TGChatMembersChangedNotification = @"TGChatMembersChangedNotification";
NSString *const TGSiteLoginRequestedNotification = @"TGSiteLoginRequestedNotification";
NSString *const TGWebAppMessageSentNotification = @"TGWebAppMessageSentNotification";
NSString *const TGJoinRequestAnsweredNotification = @"TGJoinRequestAnsweredNotification";
NSString *const TGNotificationSettingsChangedNotification = @"TGNotificationSettingsChangedNotification";
NSString *const TGForumTopicsChangedNotification = @"TGForumTopicsChangedNotification";
NSString *const TGTextCompositionStylesChangedNotification = @"TGTextCompositionStylesChangedNotification";
NSString *const TGDirectMessagesTopicsChangedNotification = @"TGDirectMessagesTopicsChangedNotification";
NSString *const TGStakeDiceStateChangedNotification = @"TGStakeDiceStateChangedNotification";
NSString *const TGApplicationVerificationRequiredNotification = @"TGApplicationVerificationRequiredNotification";
NSString *const TGChatActionBarChangedNotification = @"TGChatActionBarChangedNotification";
NSString *const TGSpeedLimitNotification = @"TGSpeedLimitNotification";
NSString *const TGSavedTopicsChangedNotification = @"TGSavedTopicsChangedNotification";
NSString *const TGServiceNotificationReceivedNotification = @"TGServiceNotificationReceivedNotification";
NSString *const TGTermsOfServiceReceivedNotification = @"TGTermsOfServiceReceivedNotification";
NSString *const TGPrivacyRulesChangedNotification = @"TGPrivacyRulesChangedNotification";
NSString *const TGSessionsChangedNotification = @"TGSessionsChangedNotification";
NSString *const TGAccentColorsChangedNotification = @"TGAccentColorsChangedNotification";
NSString *const TGContactCloseBirthdaysChangedNotification = @"TGContactCloseBirthdaysChangedNotification";
NSString *const TGAccountStatusChangedNotification = @"TGAccountStatusChangedNotification";
NSString *const TGAppearanceDefaultsChangedNotification = @"TGAppearanceDefaultsChangedNotification";
NSString *const TGMessageEffectsChangedNotification = @"TGMessageEffectsChangedNotification";
NSString *const TGChatDraftStoppedNotification = @"TGChatDraftStoppedNotification";
NSString *const TGPendingAnswerNotification = @"TGPendingAnswerNotification";
NSString *const TGChatVideoPublishedNotification = @"TGChatVideoPublishedNotification";
NSString *const TGActiveNotificationsChangedNotification = @"TGActiveNotificationsChangedNotification";
NSString *const TGAutosaveSettingsChangedNotification = @"TGAutosaveSettingsChangedNotification";
NSString *const TGLanguagePackStringsChangedNotification = @"TGLanguagePackStringsChangedNotification";
NSString *const TGCommunitiesChangedNotification = @"TGCommunitiesChangedNotification";
NSString *const TGNewsfeedChangedNotification = @"TGNewsfeedChangedNotification";
NSString *const TGNewsfeedOfferedChangedNotification = @"TGNewsfeedOfferedChangedNotification";
NSString *const TGStoriesChangedNotification = @"TGStoriesChangedNotification";
NSString *const TGStoryPostFinishedNotification = @"TGStoryPostFinishedNotification";
NSString *const TGChatRevenueChangedNotification = @"TGChatRevenueChangedNotification";
NSString *const TGStarRevenueChangedNotification = @"TGStarRevenueChangedNotification";
NSString *const TGGiftAuctionChangedNotification = @"TGGiftAuctionChangedNotification";
NSString *const TGQuickRepliesChangedNotification = @"TGQuickRepliesChangedNotification";
NSString *const TGSuggestedActionsChangedNotification = @"TGSuggestedActionsChangedNotification";
NSString *const TGAccountMeChangedNotification = @"TGAccountMeChangedNotification";

@implementation TGChatListener
@end

@implementation TGClient


- (TGAuthState)authState { return [TGAccountSession shared].authState; }
- (void)setAuthState:(TGAuthState)value { [TGAccountSession shared].authState = value; }
- (NSTimeInterval)readyAt { return [TGAccountSession shared].readyAt; }
- (void)setReadyAt:(NSTimeInterval)value { [TGAccountSession shared].readyAt = value; }
- (NSString *)registrationTermsText { return [TGAccountSession shared].registrationTermsText; }
- (void)setRegistrationTermsText:(NSString *)value { [TGAccountSession shared].registrationTermsText = value; }
- (NSDictionary *)codeInfo { return [TGAccountSession shared].codeInfo; }
- (void)setCodeInfo:(NSDictionary *)value { [TGAccountSession shared].codeInfo = value; }
- (NSDictionary *)loginPasswordInfo { return [TGAccountSession shared].loginPasswordInfo; }
- (void)setLoginPasswordInfo:(NSDictionary *)value { [TGAccountSession shared].loginPasswordInfo = value; }
- (NSDictionary *)emailCodeInfo { return [TGAccountSession shared].emailCodeInfo; }
- (NSDictionary *)paidSignIn { return [TGAccountSession shared].paidSignIn; }
- (void)setPaidSignIn:(NSDictionary *)value { [TGAccountSession shared].paidSignIn = value; }
- (void)setEmailCodeInfo:(NSDictionary *)value { [TGAccountSession shared].emailCodeInfo = value; }
- (NSString *)qrCodeLink { return [TGAccountSession shared].qrCodeLink; }
- (void)setQrCodeLink:(NSString *)value { [TGAccountSession shared].qrCodeLink = value; }
- (NSString *)pendingPhoneNumber { return [TGAccountSession shared].pendingPhoneNumber; }
- (void)setPendingPhoneNumber:(NSString *)value { [TGAccountSession shared].pendingPhoneNumber = value; }
- (NSDictionary *)recaptchaVerificationRequestValue { return [TGAccountSession shared].recaptchaVerificationRequestValue; }
- (void)setRecaptchaVerificationRequestValue:(NSDictionary *)value { [TGAccountSession shared].recaptchaVerificationRequestValue = value; }
- (BOOL)pausing { return [TGAccountSession shared].pausing; }
- (void)setPausing:(BOOL)value { [TGAccountSession shared].pausing = value; }
- (BOOL)paused { return [TGAccountSession shared].paused; }
- (void)setPaused:(BOOL)value { [TGAccountSession shared].paused = value; }
- (BOOL)resumeWanted { return [TGAccountSession shared].resumeWanted; }
- (void)setResumeWanted:(BOOL)value { [TGAccountSession shared].resumeWanted = value; }
- (void (^)(void))pauseDone { return [TGAccountSession shared].pauseDone; }
- (void)setPauseDone:(void (^)(void))value { [TGAccountSession shared].pauseDone = value; }

- (TGUpdateCoalescer *)updateCoalescer { return [TGUpdateRouter shared].coalescer; }
- (BOOL)batchingUpdates { return [TGUpdateRouter shared].batchingUpdates; }
- (void)setBatchingUpdates:(BOOL)value { [TGUpdateRouter shared].batchingUpdates = value; }
- (BOOL)chatsNeedRebuild { return [TGUpdateRouter shared].chatsNeedRebuild; }
- (void)setChatsNeedRebuild:(BOOL)value { [TGUpdateRouter shared].chatsNeedRebuild = value; }
- (NSMutableDictionary *)chatsById { return [TGState shared].chatsById; }
- (void)setChatsById:(NSMutableDictionary *)value { [TGState shared].chatsById = value; }
- (NSMutableDictionary *)usersById { return [TGState shared].usersById; }
- (void)setUsersById:(NSMutableDictionary *)value { [TGState shared].usersById = value; }
- (TGObjectLruCache *)rawUsersById { return [TGState shared].rawUsersById; }
- (void)setRawUsersById:(TGObjectLruCache *)value { [TGState shared].rawUsersById = value; }
- (NSMutableDictionary *)userPhotosById { return [TGState shared].userPhotosById; }
- (void)setUserPhotosById:(NSMutableDictionary *)value { [TGState shared].userPhotosById = value; }
- (NSMutableDictionary *)forumSupergroups { return [TGState shared].forumSupergroups; }
- (void)setForumSupergroups:(NSMutableDictionary *)value { [TGState shared].forumSupergroups = value; }
- (NSArray *)archivedChats { return [TGState shared].archivedChats; }
- (void)setArchivedChats:(NSArray *)value { [TGState shared].archivedChats = value; }
- (NSMutableDictionary *)savedTopicsById { return [TGState shared].savedTopicsById; }
- (void)setSavedTopicsById:(NSMutableDictionary *)value { [TGState shared].savedTopicsById = value; }
- (NSArray *)folders { return [TGState shared].folders; }
- (void)setFolders:(NSArray *)value { [TGState shared].folders = value; }
- (NSInteger)mainListPosition { return [TGState shared].mainListPosition; }
- (void)setMainListPosition:(NSInteger)value { [TGState shared].mainListPosition = value; }
- (BOOL)folderTagsEnabled { return [TGState shared].folderTagsEnabled; }
- (void)setFolderTagsEnabled:(BOOL)value { [TGState shared].folderTagsEnabled = value; }
- (NSDictionary *)archiveSettings { return [TGState shared].archiveSettings; }
- (void)setArchiveSettings:(NSDictionary *)value { [TGState shared].archiveSettings = value; }
- (NSArray *)chats { return [TGState shared].chats; }
- (void)setChats:(NSArray *)value { [TGState shared].chats = value; }
- (NSDictionary *)me { return [TGState shared].me; }
- (void)setMe:(NSDictionary *)value { [TGState shared].me = value; }
- (NSArray *)accentColorIds { return [TGState shared].accentColorIds; }
- (void)setAccentColorIds:(NSArray *)value { [TGState shared].accentColorIds = value; }
- (NSArray *)profileAccentColorIds { return [TGState shared].profileAccentColorIds; }
- (void)setProfileAccentColorIds:(NSArray *)value { [TGState shared].profileAccentColorIds = value; }
- (NSArray *)accentColors { return [TGState shared].accentColors; }
- (void)setAccentColors:(NSArray *)value { [TGState shared].accentColors = value; }
- (NSArray *)profileAccentColors { return [TGState shared].profileAccentColors; }
- (void)setProfileAccentColors:(NSArray *)value { [TGState shared].profileAccentColors = value; }
- (NSDictionary *)savedTagLabels { return [TGState shared].savedTagLabels; }
- (void)setSavedTagLabels:(NSDictionary *)value { [TGState shared].savedTagLabels = value; }
- (NSMutableDictionary *)userSubscriptionsById { return [TGState shared].userSubscriptionsById; }
- (void)setUserSubscriptionsById:(NSMutableDictionary *)value { [TGState shared].userSubscriptionsById = value; }
- (NSMutableDictionary *)noteSendWaiters { return [TGState shared].noteSendWaiters; }
- (void)setNoteSendWaiters:(NSMutableDictionary *)value { [TGState shared].noteSendWaiters = value; }
- (NSMutableDictionary *)communitiesById { return [TGState shared].communitiesById; }
- (void)setCommunitiesById:(NSMutableDictionary *)value { [TGState shared].communitiesById = value; }
- (NSMutableArray *)communityOrder { return [TGState shared].communityOrder; }
- (void)setCommunityOrder:(NSMutableArray *)value { [TGState shared].communityOrder = value; }
- (NSMutableDictionary *)communityFullInfoById { return [TGState shared].communityFullInfoById; }
- (void)setCommunityFullInfoById:(NSMutableDictionary *)value { [TGState shared].communityFullInfoById = value; }
- (NSMutableDictionary *)quickReplyShortcutsById { return [TGState shared].quickReplyShortcutsById; }
- (void)setQuickReplyShortcutsById:(NSMutableDictionary *)value { [TGState shared].quickReplyShortcutsById = value; }
- (NSMutableArray *)quickReplyShortcutOrder { return [TGState shared].quickReplyShortcutOrder; }
- (void)setQuickReplyShortcutOrder:(NSMutableArray *)value { [TGState shared].quickReplyShortcutOrder = value; }
- (NSMutableDictionary *)quickReplyMessagesByShortcut { return [TGState shared].quickReplyMessagesByShortcut; }
- (void)setQuickReplyMessagesByShortcut:(NSMutableDictionary *)value { [TGState shared].quickReplyMessagesByShortcut = value; }
- (NSMutableDictionary *)directMessagesTopicsByChat { return [TGState shared].directMessagesTopicsByChat; }
- (void)setDirectMessagesTopicsByChat:(NSMutableDictionary *)value { [TGState shared].directMessagesTopicsByChat = value; }
- (NSMutableDictionary *)checklistCache { return [TGState shared].checklistCache; }
- (void)setChecklistCache:(NSMutableDictionary *)value { [TGState shared].checklistCache = value; }
- (NSMutableDictionary *)chatRevenueAmountByChat { return [TGState shared].chatRevenueAmountByChat; }
- (void)setChatRevenueAmountByChat:(NSMutableDictionary *)value { [TGState shared].chatRevenueAmountByChat = value; }
- (NSMutableDictionary *)starRevenueStatusByOwner { return [TGState shared].starRevenueStatusByOwner; }
- (void)setStarRevenueStatusByOwner:(NSMutableDictionary *)value { [TGState shared].starRevenueStatusByOwner = value; }

- (NSMutableArray *)outbox { return [TGTransport shared].outbox; }
- (NSMutableDictionary *)pendingRequests { return [TGTransport shared].pendingRequests; }
- (BOOL)available { return [TGTransport shared].available; }
- (BOOL)running { return [TGTransport shared].running; }

- (void)chatsChanged {
	if (self.onChatsChanged)
		self.onChatsChanged();
	[[NSNotificationCenter defaultCenter] postNotificationName:TGChatsChangedNotification object:nil];
}

- (NSUInteger)chatsCached {
	return self.chatsById.count;
}

/// The update's emoji, or nil while it has not arrived; the picker keeps its
/// own order then.
- (NSString *)defaultReactionEmoji {
	return self.reactionDefaultEmoji;
}

/// "gif" is the provider every client ships with, and the one the update
/// starts from until Telegram names another.
- (NSString *)animationSearchProvider {
	return self.gifSearchProvider ?: @"gif";
}

- (NSArray *)animationSearchEmojis {
	return self.gifSearchEmojis ?: @[];
}

// The public account-status surface reads the records handleUpdate keeps.
// Each one is nil or empty until its update arrives, never a made-up default:
// the Settings rows have to distinguish "Telegram says none" from "not told".
- (NSDictionary *)freezeState {
	return self.freezeStateValue;
}

- (NSDictionary *)ageVerificationParameters {
	return self.ageVerificationParametersValue;
}

- (NSDictionary *)recaptchaVerificationRequest {
	return self.recaptchaVerificationRequestValue;
}

- (NSDictionary *)subscriptionForUserId:(int64_t)userId {
	id row = self.userSubscriptionsById[@(userId)];
	return [row isKindOfClass:NSDictionary.class] ? row : nil;
}

- (NSArray *)availableMessageEffectIds {
	return self.reactionMessageEffectIds ?: @[];
}

- (NSArray *)availableStickerEffectIds {
	return self.stickerMessageEffectIds ?: @[];
}

- (NSDictionary *)defaultBackground {
	return self.defaultBackgroundValue;
}

- (NSArray *)emojiChatThemes {
	return self.emojiChatThemesValue ?: @[];
}

- (NSDictionary *)stoppedMessageDraft {
	return self.stoppedMessageDraftValue;
}

- (NSDictionary *)publishedVideo {
	return self.publishedVideoValue;
}

// The Saved Messages topics, array-shaped the way the screen reads them:
// pinned rows first, the rest newest activity on top.
- (NSArray *)savedTopics {
	NSMutableArray *out = [NSMutableArray array];
	for (NSDictionary *row in self.savedTopicsById.allValues)
		[out addObject:row];
	return [out sortedArrayUsingComparator:^NSComparisonResult(id a, id b){
		BOOL pa = [a[@"pinned"] boolValue], pb = [b[@"pinned"] boolValue];
		if (pa != pb)
			return pa ? NSOrderedAscending : NSOrderedDescending;
		id da = a[@"date"], db = b[@"date"];
		long long ta = da ? [da longLongValue] : 0;
		long long tb = db ? [db longLongValue] : 0;
		if (tb > ta)
			return NSOrderedAscending;
		if (tb < ta)
			return NSOrderedDescending;
		return NSOrderedSame;
	}];
}

+ (instancetype)shared {
	static TGClient *s = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		s = [[TGClient alloc] init];
		__weak TGClient *weakClient = s;
		[TGUpdateRouter shared].onUpdate = ^(NSDictionary *obj){
			[weakClient handleUpdate:obj];
		};
		[TGUpdateRouter shared].onChatsRebuilt = ^{
			[weakClient rebuildChats];
		};
		[TGUpdateRouter shared].onMessagesChanged = ^(int64_t chatId, NSSet *messageIds){
			[weakClient tellChat:chatId changed:messageIds];
		};
		[TGAccountSession shared].isRunning = ^BOOL{
			return weakClient.running;
		};
		[TGAccountSession shared].onCloseRequested = ^{
			[weakClient send:@{@"@type" : @"close"}];
		};
		[TGAccountSession shared].onRestartRequested = ^{
			TGClient *client = weakClient;
			// A new TDLib instance sends chat positions only for lists asked
			// for again.
			client.chatListComplete = NO;
			client.loadChatsAttempts = 0;
			dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
				[client start];
			});
		};
	});
	return s;
}

#pragma mark - lifecycle

- (BOOL)start {
	if ([TGTransport shared].running)
		return [TGTransport shared].available;

	TGTransport *transport = [TGTransport shared];
	__weak TGClient *weakSelf = self;
	transport.onAnswer = ^(NSDictionary *answer){
		[[TGUpdateRouter shared] routeBatch:@[answer]];
	};
	transport.onUpdates = ^(void (^work)(void), BOOL urgent){
		[[TGUpdateRouter shared] routeUpdates:work urgent:urgent];
	};
	transport.onUpdate = ^(NSDictionary *update){
		[weakSelf handleUpdate:update];
	};
	transport.onNativeEvent = ^(int32_t typeId, uint64_t requestId, const void *data){
		[weakSelf handleNativeEvent:typeId requestId:requestId data:data];
	};
	transport.onClosed = ^{
		[weakSelf clientClosed];
	};
	if (![transport start])
		return NO;

	// The single-threaded ClientManager creates its scheduler lazily, on the
	// first request - without this nothing ever runs and no update arrives.
	if (transport.useNativeBridge) {
		TGNative_fn_getAuthorizationState fn = {};
		[transport sendNativeFn:TG_FN_getAuthorizationState bytes:&fn length:sizeof(fn) completion:nil];
	} else {
		[self send:@{@"@type" : @"getAuthorizationState"}];
	}
	return YES;
}

- (void)applyRuntimeOptions {
	TGTransport *transport = [TGTransport shared];
	if (transport.useNativeBridge) {
		TGNative_fn_setOption opt1 = {};
		opt1.name = "localization_target";
		opt1.value.type_id = TG_TYPE_optionValueString;
		opt1.value.as.optionValueString.value = "ios";
		[transport sendNativeFn:TG_FN_setOption bytes:&opt1 length:sizeof(opt1) completion:nil];

		TGNative_fn_setOption opt2 = {};
		opt2.name = "disable_animated_emoji";
		opt2.value.type_id = TG_TYPE_optionValueBoolean;
		opt2.value.as.optionValueBoolean.value = ![TGCapabilities customEmojiWanted] ? 1 : 0;
		[transport sendNativeFn:TG_FN_setOption bytes:&opt2 length:sizeof(opt2) completion:nil];
		return;
	}
	// TDLib refuses every language-pack call until a localization target is
	// named, and this client's only target is the one iOS packs carry.
	[self send:@{@"@type" : @"setOption",
				@"name" : @"localization_target",
				@"value" : @{@"@type" : @"optionValueString", @"value" : @"ios"}}];
	// Skip animated emoji pack sync and custom-emoji maps on tiers where
	// custom emoji rendering is disabled.
	[self send:@{@"@type" : @"setOption",
				@"name" : @"disable_animated_emoji",
				@"value" : @{@"@type" : @"optionValueBoolean",
							 @"value" : @(![TGCapabilities customEmojiWanted])}}];
}



#pragma mark - background

- (void)pauseForBackground:(void (^)(void))done {
	[[TGAccountSession shared] pauseForBackground:done];
}



- (void)resumeFromBackground {
	[[TGAccountSession shared] resumeFromBackground];
}

- (void)trimMemory {
	[[TGTransport shared] trimMemory];
}



- (void)clientClosed {
	[[TGAccountSession shared] clientClosed];
}



#pragma mark - chat listeners

/// Screens come and go on the main queue, and so do updates: no lock.
static NSMutableArray *sChatListeners;

- (void)addChatListener:(TGChatListener *)listener {
	if (!listener)
		return;
	if (!sChatListeners)
		sChatListeners = [NSMutableArray array];
	if (![sChatListeners containsObject:listener])
		[sChatListeners addObject:listener];
}

- (void)removeChatListener:(TGChatListener *)listener {
	if (listener)
		[sChatListeners removeObjectIdenticalTo:listener];
}

- (BOOL)hasListenerForChat:(int64_t)chatId {
	for (TGChatListener *listener in sChatListeners)
		if (listener.chatId == chatId)
			return YES;
	return NO;
}

- (void)tellChat:(int64_t)chatId message:(NSDictionary *)message deletedId:(int64_t)deletedId {
	if (self.onMessage)
		self.onMessage(chatId, message, deletedId);
	if (!sChatListeners.count)
		return;
	// A copy: a listener may take itself off the list from inside its block.
	for (TGChatListener *listener in [sChatListeners copy])
		if (listener.chatId == chatId && listener.onMessage &&
				(!message || !listener.topicId || listener.topicId == [message[@"topicId"] longLongValue]))
			listener.onMessage(message, deletedId);
}

- (void)tellChat:(int64_t)chatId changed:(NSSet *)messageIds {
	if (self.onMessage)
		self.onMessage(chatId, nil, 0);
	for (TGChatListener *listener in [sChatListeners copy])
		if (listener.chatId == chatId && listener.onChanged)
			listener.onChanged(messageIds);
}

- (void)tellChat:(int64_t)chatId changedMessage:(int64_t)messageId {
	if (self.onMessage || [self hasListenerForChat:chatId])
		[self tellChat:chatId changed:[NSSet setWithObject:@(messageId)]];
}

- (void)tellChat:(int64_t)chatId action:(NSString *)action topic:(int64_t)topicId {
	if (self.onChatAction)
		self.onChatAction(chatId, action);
	if (!sChatListeners.count)
		return;
	// Someone typing in one topic is not typing in the topic you have open.
	for (TGChatListener *listener in [sChatListeners copy])
		if (listener.chatId == chatId && listener.onChatAction &&
				(!listener.topicId || listener.topicId == topicId))
			listener.onChatAction(action);
}

- (void)tellSecretChat:(NSInteger)secretChatId state:(NSString *)state {
	if (self.onSecretChat)
		self.onSecretChat(secretChatId, state);
	if (!sChatListeners.count)
		return;
	for (TGChatListener *listener in [sChatListeners copy])
		if (listener.onSecretChat)
			listener.onSecretChat(secretChatId, state);
}

#pragma mark - sending

// The single-threaded ClientManager requires send and receive on the SAME
// thread: sending from elsewhere while the receive loop holds the scheduler
// guard aborts on `Scheduler.cpp:126 Check !scheduler_->has_guard_ failed`.
// So callers only enqueue here, and the receive thread does the sending.
- (void)send:(NSDictionary *)request {
	[[TGTransport shared] send:request];
}



/// Runs on the receive thread only.
- (void)requestPages:(NSDictionary *)request listKey:(NSString *)listKey cap:(NSUInteger)cap
		  completion:(void (^)(NSDictionary *))completion {
	[self requestPages:request listKey:listKey cap:cap held:@[] completion:completion];
}

- (void)requestPages:(NSDictionary *)request listKey:(NSString *)listKey cap:(NSUInteger)cap
				held:(NSArray *)held completion:(void (^)(NSDictionary *))completion {
	__weak typeof(self) weakSelf = self;
	[self request:request completion:^(NSDictionary *page){
		NSArray *items = [page[listKey] isKindOfClass:NSArray.class] ? page[listKey] : nil;
		if (!items) {
			if (completion) completion(held.count ? @{listKey : held} : page);
			return;
		}
		NSArray *all = [held arrayByAddingObjectsFromArray:items];
		NSString *next = [page[@"next_offset"] isKindOfClass:NSString.class] ? page[@"next_offset"] : @"";
		if (!next.length || !items.count || all.count >= cap || !weakSelf) {
			NSMutableDictionary *joined = [page mutableCopy];
			joined[listKey] = all;
			if (completion) completion(joined);
			return;
		}
		NSMutableDictionary *again = [request mutableCopy];
		again[@"offset"] = next;
		[weakSelf requestPages:again listKey:listKey cap:cap held:all completion:completion];
	}];
}

- (void)request:(NSDictionary *)request completion:(void (^)(NSDictionary *))completion {
	[[TGTransport shared] request:request completion:completion];
}



/// The synchronous half of td_api: a few functions answer on the spot, with
/// no client and no round trip. nil when the dylib has no execute symbol,
/// which is also how the host tests see it.
- (NSDictionary *)executeSynchronously:(NSDictionary *)request {
	return [[TGTransport shared] executeSynchronously:request];
}



/// What goes into an inputMessageText. Bold, italic, code and links are
/// written the way Telegram Desktop writes them - *bold*, _italic_, `code` -
/// and parsed locally with TGParseMarkdownV1, because a UITextField on this OS
/// has no way to mark up a selection and executeSynchronously adds JSON work.
///
/// Markup that does not pair up is left alone: a lone asterisk is an
/// asterisk.
NSDictionary *TGFormattedText(NSString *text) {
	return TGParseMarkdownV1(text);
}

#pragma mark - updates

- (void)handleUpdate:(NSDictionary *)obj {
	if ([[TGUpdateRouter shared] deliverResponse:obj])
		return;
	[TGUpdateHandlers shared].client = self;
	[[TGUpdateHandlers shared] handleUpdate:obj];
}

- (void)handleNativeEvent:(int32_t)typeId requestId:(uint64_t)requestId data:(const void *)data {
	[TGUpdateHandlers shared].client = self;
	[[TGUpdateHandlers shared] handleNativeEvent:typeId requestId:requestId data:data];
}

/// With no coalescer the rebuild stays immediate, so nothing silently waits
/// on a main-queue timer that may never fire.
- (void)markChatRowDirty:(int64_t)chatId {
	if (self.updateCoalescer)
		[self.updateCoalescer markChatDirty:chatId];
	else
		[self rebuildChats];
}

- (void)finishAuthState:(TGAuthState)s {
	self.authState = s;
	if (s == TGAuthStateReady){
		self.readyAt = [NSDate date].timeIntervalSince1970;
		[self loadChats];
		if ([TGTransport shared].useNativeBridge) {
			TGNative_fn_getMe gm = {};
			[[TGTransport shared] sendNativeFn:TG_FN_getMe bytes:&gm length:sizeof(gm) completion:nil];
		} else {
			[self send:@{@"@type" : @"getMe"}];
		}
		if ([TGCapabilities databaseEncryptionWanted])
			[self encryptDatabaseIfNeeded];
		else
			[self decryptDatabaseIfNeeded];
		[self optimizeStorageIfNeeded];
		if (!TGAppInBackground())
			[self send:TGOnlineOptionRequest(YES)];
	}
	if (s == TGAuthStateWaitPhoneNumber){
		[self clearCachedMe];
		[self flushPendingPhoneNumber];
	}
	if (self.onAuthState)
		self.onAuthState(s);
}

- (void)handleNativeAuthState:(const TGNative_AuthorizationState *)state {
	if (!state)
		return;
	TGAuthState s = TGAuthStateUnknown;
	switch (state->type_id) {
	case TG_TYPE_authorizationStateWaitTdlibParameters:
		NSLog(@"TGClient: <<< AUTH STATE: authorizationStateWaitTdlibParameters");
		[self sendTdlibParameters];
		return;
	case TG_TYPE_authorizationStateWaitPhoneNumber:
		NSLog(@"TGClient: <<< AUTH STATE: authorizationStateWaitPhoneNumber");
		s = TGAuthStateWaitPhoneNumber;
		break;
	case TG_TYPE_authorizationStateWaitCode: {
		NSLog(@"TGClient: <<< AUTH STATE: authorizationStateWaitCode");
		s = TGAuthStateWaitCode;
		const TGNative_authenticationCodeInfo *ci = &state->as.authorizationStateWaitCode.code_info;
		self.codeInfo = @{
			@"phone_number" : (ci->phone_number && ci->phone_number[0]) ? @(ci->phone_number) : @"",
			@"timeout" : @(ci->timeout),
		};
		break;
	}
	case TG_TYPE_authorizationStateWaitPassword: {
		NSLog(@"TGClient: <<< AUTH STATE: authorizationStateWaitPassword");
		s = TGAuthStateWaitPassword;
		const TGNative_authorizationStateWaitPassword *wp = &state->as.authorizationStateWaitPassword;
		self.loginPasswordInfo = @{
			@"@type" : @"authorizationStateWaitPassword",
			@"password_hint" : (wp->password_hint && wp->password_hint[0]) ? @(wp->password_hint) : @"",
			@"has_recovery_email_address" : @(wp->has_recovery_email_address != 0),
			@"has_passport_data" : @(wp->has_passport_data != 0),
			@"recovery_email_address_pattern" : (wp->recovery_email_address_pattern && wp->recovery_email_address_pattern[0])
					? @(wp->recovery_email_address_pattern) : @"",
		};
		break;
	}
	case TG_TYPE_authorizationStateWaitEmailAddress:
		NSLog(@"TGClient: <<< AUTH STATE: authorizationStateWaitEmailAddress");
		s = TGAuthStateWaitEmailAddress;
		break;
	case TG_TYPE_authorizationStateWaitEmailCode: {
		NSLog(@"TGClient: <<< AUTH STATE: authorizationStateWaitEmailCode");
		s = TGAuthStateWaitEmailCode;
		const TGNative_authorizationStateWaitEmailCode *we = &state->as.authorizationStateWaitEmailCode;
		self.emailCodeInfo = @{
			@"@type" : @"authorizationStateWaitEmailCode",
			@"allow_apple_id" : @(we->allow_apple_id != 0),
			@"allow_google_id" : @(we->allow_google_id != 0),
			@"code_info" : @{
				@"email_address_pattern" : (we->code_info.email_address_pattern && we->code_info.email_address_pattern[0])
						? @(we->code_info.email_address_pattern) : @"",
				@"length" : @(we->code_info.length),
			},
		};
		break;
	}
	case TG_TYPE_authorizationStateWaitPremiumPurchase:
		NSLog(@"TGClient: <<< AUTH STATE: authorizationStateWaitPremiumPurchase");
		s = TGAuthStateWaitPremiumPurchase;
		self.paidSignIn = TGNativeDictFrom_authorizationStateWaitPremiumPurchase(&state->as.authorizationStateWaitPremiumPurchase);
		break;
	case TG_TYPE_authorizationStateWaitRegistration: {
		NSLog(@"TGClient: <<< AUTH STATE: authorizationStateWaitRegistration");
		s = TGAuthStateWaitRegistration;
		const char *txt = state->as.authorizationStateWaitRegistration.terms_of_service.text.text;
		self.registrationTermsText = (txt && txt[0]) ? @(txt) : @"";
		break;
	}
	case TG_TYPE_authorizationStateWaitOtherDeviceConfirmation: {
		NSLog(@"TGClient: <<< AUTH STATE: authorizationStateWaitOtherDeviceConfirmation");
		s = TGAuthStateWaitOtherDeviceConfirmation;
		const char *lnk = state->as.authorizationStateWaitOtherDeviceConfirmation.link;
		self.qrCodeLink = (lnk && lnk[0]) ? @(lnk) : @"";
		break;
	}
	case TG_TYPE_authorizationStateReady:
		NSLog(@"TGClient: <<< AUTH STATE: authorizationStateReady");
		s = TGAuthStateReady;
		break;
	case TG_TYPE_authorizationStateLoggingOut:
		NSLog(@"TGClient: <<< AUTH STATE: authorizationStateLoggingOut");
		s = TGAuthStateLoggingOut;
		break;
	case TG_TYPE_authorizationStateClosed:
		NSLog(@"TGClient: <<< AUTH STATE: authorizationStateClosed");
		[[TGTransport shared] markClosed];
		if (self.pausing)
			return;
		s = TGAuthStateClosed;
		break;
	default:
		return;
	}
	[self finishAuthState:s];
}

- (void)handleAuthState:(NSDictionary *)state {
	NSString *type = state[@"@type"];
	// The type only. The body carries the phone number, the password hint,
	// the email pattern and the QR login token, and stderr is a file in
	// Caches (and, before iOS 7, a syslog any app can read).
	NSLog(@"TGClient: <<< AUTH STATE: %@", type);

	TGAuthState s = TGAuthStateUnknown;

	if ([type isEqualToString:@"authorizationStateWaitTdlibParameters"]){
		[self sendTdlibParameters];
		return;                       // not a user-visible state
	} else if ([type isEqualToString:@"authorizationStateWaitPhoneNumber"]){
		s = TGAuthStateWaitPhoneNumber;
	} else if ([type isEqualToString:@"authorizationStateWaitCode"]){
		s = TGAuthStateWaitCode;
		self.codeInfo = state[@"code_info"];
	} else if ([type isEqualToString:@"authorizationStateWaitPassword"]){
		s = TGAuthStateWaitPassword;
		self.loginPasswordInfo = state;
	} else if ([type isEqualToString:@"authorizationStateWaitEmailAddress"]){
		// These two fell through to "not a user-visible state": a number
		// Telegram wants an email for sat on the phone step for good.
		s = TGAuthStateWaitEmailAddress;
	} else if ([type isEqualToString:@"authorizationStateWaitEmailCode"]){
		s = TGAuthStateWaitEmailCode;
		self.emailCodeInfo = state;
	} else if ([type isEqualToString:@"authorizationStateWaitPremiumPurchase"]){
		s = TGAuthStateWaitPremiumPurchase;
		self.paidSignIn = state;
	} else if ([type isEqualToString:@"authorizationStateWaitRegistration"]){
		s = TGAuthStateWaitRegistration;
		// The terms come with the state and nowhere else; a screen that has
		// to show them before making an account cannot ask for them later.
		self.registrationTermsText = state[@"terms_of_service"][@"text"][@"text"];
	} else if ([type isEqualToString:@"authorizationStateWaitOtherDeviceConfirmation"]){
		s = TGAuthStateWaitOtherDeviceConfirmation;
		self.qrCodeLink = state[@"link"];
	} else if ([type isEqualToString:@"authorizationStateReady"]){
		s = TGAuthStateReady;
	} else if ([type isEqualToString:@"authorizationStateLoggingOut"]){
		s = TGAuthStateLoggingOut;
	} else if ([type isEqualToString:@"authorizationStateClosed"]){
		[[TGTransport shared] markClosed];
		if (self.pausing)
			return;                   // our own close for the background
		s = TGAuthStateClosed;
	} else {
		return;                       // encryption-key states etc.
	}

	[self finishAuthState:s];
}

- (void)sendTdlibParameters {
	// Each account's database lives in its own directory so switching never
	// opens another account's files. The directories sit outside Documents,
	// out of the backup; one an older build left there is moved first. This
	// runs on WaitTdlibParameters, before TDLib has opened anything.
	NSString *db = TGAccountResolvedDatabaseDirectory([TGClient activeAccountSlot]);

	if ([TGPasscode hasPasscode] && [TGPasscode isLocked]){
		NSLog(@"TGClient: passcode locked, the database waits for unlock");
		[[NSNotificationCenter defaultCenter] removeObserver:self
				name:TGPasscodeDidUnlockNotification object:nil];
		[[NSNotificationCenter defaultCenter] addObserver:self
				selector:@selector(passcodeDidUnlock:)
					name:TGPasscodeDidUnlockNotification object:nil];
		return;
	}

	// Before the first unlock after a boot (a keep-alive launch) the keychain
	// cannot be read; the empty key would only earn a 401 and leave TDLib
	// stuck. The database waits for the unlock instead.
	if (![TGDatabaseKey keyStateKnown]){
		NSLog(@"TGClient: keychain locked, the database waits for the first unlock");
		[[NSNotificationCenter defaultCenter] removeObserver:self
				name:UIApplicationProtectedDataDidBecomeAvailable object:nil];
		[[NSNotificationCenter defaultCenter] addObserver:self
				selector:@selector(protectedDataBecameAvailable:)
					name:UIApplicationProtectedDataDidBecomeAvailable object:nil];
		return;
	}

	// Every database is encrypted by default on Legacy+; the key sits in the keychain.
	// On Vintage (or if encryption is turned off), we only use a key if an existing
	// database was already encrypted, so it opens without 401 and decrypts once ready.
	NSData *databaseKey = nil;
	if ([TGCapabilities databaseEncryptionWanted])
		databaseKey = [TGDatabaseKey ensureKey];
	else
		databaseKey = [TGDatabaseKey currentKey];
	[self sendTdlibParametersWithDirectory:db key:databaseKey];
}

- (void)protectedDataBecameAvailable:(NSNotification *)note {
	[[NSNotificationCenter defaultCenter] removeObserver:self
			name:UIApplicationProtectedDataDidBecomeAvailable object:nil];
	[self sendTdlibParameters];
}

- (void)passcodeDidUnlock:(NSNotification *)note {
	[[NSNotificationCenter defaultCenter] removeObserver:self
			name:TGPasscodeDidUnlockNotification object:nil];
	[self sendTdlibParameters];
}

- (void)sendTdlibParametersWithDirectory:(NSString *)db key:(NSData *)databaseKey {
	int apiId = TGApiId();
	char apiHash[TG_API_HASH_LEN + 1];
	TGApiHash(apiHash);
	UIDevice *dev = [UIDevice currentDevice];
	self.databaseOpenedWithoutKey = !databaseKey.length;

	[self request:@{
		@"@type"                  : @"setTdlibParameters",
		@"database_directory"     : db,
		@"files_directory"        : [db stringByAppendingPathComponent:@"files"],
		@"database_encryption_key": TGBase64Encode(databaseKey),
		@"use_message_database"   : @NO,
		// Chat/user/supergroup metadata stays in TDLib: A/B bench on iPod touch 4
		// (1 Dec 2026) confirmed @NO regresses Contacts scroll (4% -> 32% dropped),
		// cold chat history wait (4.25s -> 7.90s, 5% -> 9% dropped) and dirty RAM
		// (59.4 -> 63.2 MB) because TDLib re-fetches dialogs/users from the network.
		@"use_chat_info_database" : @YES,
		@"use_file_database"      : @YES,
		@"use_secret_chats"       : @YES,
		@"api_id"                 : @(apiId),
		@"api_hash"               : [NSString stringWithUTF8String:apiHash],
		@"system_language_code"   : @"en",
		@"device_model"           : dev.model ?: @"iPhone",
		@"system_version"         : dev.systemVersion ?: @"7.1.2",
		// What the other sessions list shows for this one: the real version,
		// not a constant that said 1.0 through every release.
		@"application_version"    : [[NSBundle mainBundle]
				objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"1.0",
	} completion:^(NSDictionary *result){
		if (databaseKey.length && [result[@"@type"] isEqualToString:@"error"] &&
			[result[@"code"] intValue] == 401){
			NSLog(@"TGClient: database key refused, opening an unencrypted database");
			[self sendTdlibParametersWithDirectory:db key:nil];
			return;
		}
		if (![result[@"@type"] isEqualToString:@"error"]) {
			[self applyRuntimeOptions];
		}
	}];
}

/// An unencrypted database from an older build gets the keychain key. If the
/// re-key fails, the next launch opens it unencrypted again and retries.
- (void)encryptDatabaseIfNeeded {
	if (![TGCapabilities databaseEncryptionWanted])
		return;
	NSData *key = self.databaseOpenedWithoutKey ? [TGDatabaseKey currentKey] : nil;
	if (!key.length)
		return;
	[self request:@{@"@type" : @"setDatabaseEncryptionKey",
					@"new_encryption_key" : TGBase64Encode(key)}
	   completion:^(NSDictionary *result){
		BOOL ok = ![result[@"@type"] isEqualToString:@"error"];
		if (ok)
			self.databaseOpenedWithoutKey = NO;
		NSLog(@"TGClient: database encryption %@", ok ? @"on" : result[@"message"]);
	}];
}

/// Decrypts the database if encryption was disabled (e.g. Vintage tier to avoid
/// software AES overhead, or user preference).
- (void)decryptDatabaseIfNeeded {
	if ([TGCapabilities databaseEncryptionWanted])
		return;
	NSData *key = [TGDatabaseKey currentKey];
	if (!key.length)
		return;
	NSLog(@"TGClient: decrypting database for Vintage/performance");
	[self request:@{@"@type" : @"setDatabaseEncryptionKey",
					@"new_encryption_key" : @""}
	   completion:^(NSDictionary *result){
		BOOL ok = ![result[@"@type"] isEqualToString:@"error"];
		if (ok){
			[TGDatabaseKey storeKey:nil error:NULL];
			self.databaseOpenedWithoutKey = YES;
		}
		NSLog(@"TGClient: database decryption %@", ok ? @"succeeded" : result[@"message"]);
	}];
}

/// Runs TDLib storage optimization and SQLite memory trimming periodically.
- (void)optimizeStorageIfNeeded {
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	NSTimeInterval last = [defaults doubleForKey:@"TGLastStorageOptimizationTime"];
	NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
	if (last > 0 && (now - last) < (3 * 86400))
		return;
	[defaults setDouble:now forKey:@"TGLastStorageOptimizationTime"];
	[defaults synchronize];

	NSLog(@"TGClient: running storage and database optimization");
	[self send:@{
		@"@type" : @"optimizeStorage",
		@"size"  : @(-1),
		@"count" : @(-1),
		@"ttl"   : @([TGDevice tier] <= TGDeviceTierVintage ? (3 * 86400) : (14 * 86400)),
		@"chat_limit" : @(0)
	}];
	[[TGTransport shared] trimMemory];
}

- (void)handleInAppNotificationForNewMessage:(NSDictionary *)m {
	if (!m || [m[@"is_outgoing"] boolValue])
		return;
	if (self.authState != TGAuthStateReady)
		return;
	NSTimeInterval msgDate = [m[@"date"] doubleValue];
	if (self.readyAt > 0 && msgDate < (self.readyAt - 15.0))
		return;
	NSNumber *chatIdNum = m[@"chat_id"];
	if (!chatIdNum)
		return;
	int64_t chatId = [chatIdNum longLongValue];
	if ([self isChatMuted:chatId])
		return;
#if TG_DEV
	NSLog(@"[TGClient] notify for chat %lld msg %lld", chatId, [m[@"id"] longLongValue]);
#endif
	[[NSNotificationCenter defaultCenter]
			postNotificationName:TGInAppNotificationReceivedNotification
						  object:self
						userInfo:@{@"message" : m, @"chatId" : chatIdNum}];
}

@end
