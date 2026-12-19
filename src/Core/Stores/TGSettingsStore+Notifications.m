#import "TGSettingsStore.h"
#import "TGClientInternal.h"
#import "TGStatusText.h"
#import "TGGiftFlatten.h"
#import "TGClient+AccountSettings.h"
#import "TGClient+AccountSupport.h"


/// TDLib names the three scopes; the app names them shortly.
static NSString *TGScopeType(NSString *scope) {
	if ([scope isEqualToString:@"groups"])   return @"notificationSettingsScopeGroupChats";
	if ([scope isEqualToString:@"channels"]) return @"notificationSettingsScopeChannelChats";
	return @"notificationSettingsScopePrivateChats";
}






@implementation TGSettingsStore (Notifications)

#pragma mark - account settings

- (void)notificationsMutedForScope:(NSString *)scope
                        completion:(void (^)(BOOL))completion {
	[[TGClient shared] request:@{
		@"@type" : @"getScopeNotificationSettings",
		@"scope" : @{@"@type" : TGScopeType(scope)},
	} completion:^(NSDictionary *settings){
		// There is no flag: a very large mute_for is how muting is expressed.
		if (completion) completion([settings[@"mute_for"] integerValue] > 0);
	}];
}

/// setScopeNotificationSettings replaces the whole record, so writing one field
/// means reading the rest back first - otherwise muting a scope silently reset
/// its preview setting, and turning previews off unmuted it.
- (void)updateScope:(NSString *)scope
			 change:(NSDictionary *(^)(NSDictionary *current))change
{
	[[TGClient shared] request:@{
		@"@type" : @"getScopeNotificationSettings",
		@"scope" : @{@"@type" : TGScopeType(scope)},
	} completion:^(NSDictionary *current){
		NSMutableDictionary *next = [@{
			@"@type"                : @"scopeNotificationSettings",
			@"mute_for"             : current[@"mute_for"] ?: @(0),
			@"sound_id"             : current[@"sound_id"] ?: @(0),
			@"show_preview"         : current[@"show_preview"] ?: @YES,
			@"use_default_mute_stories" :
					current[@"use_default_mute_stories"] ?: @YES,
			@"mute_stories"         : current[@"mute_stories"] ?: @NO,
			@"story_sound_id"       : current[@"story_sound_id"] ?: @(0),
			@"show_story_poster"    : current[@"show_story_poster"] ?: @YES,
			@"disable_pinned_message_notifications" :
					current[@"disable_pinned_message_notifications"] ?: @NO,
			@"disable_mention_notifications" :
					current[@"disable_mention_notifications"] ?: @NO,
		} mutableCopy];
		[next addEntriesFromDictionary:change(current)];
		[[TGClient shared] send:@{
			@"@type" : @"setScopeNotificationSettings",
			@"scope" : @{@"@type" : TGScopeType(scope)},
			@"notification_settings" : next,
		}];
	}];
}

- (void)setScope:(NSString *)scope muted:(BOOL)muted {
	[self updateScope:scope change:^NSDictionary *(NSDictionary *current){
		return @{@"mute_for" : @(muted ? 365 * 24 * 3600 : 0)};
	}];
}

- (void)notificationPreviewForScope:(NSString *)scope
						 completion:(void (^)(BOOL))completion {
	[[TGClient shared] request:@{
		@"@type" : @"getScopeNotificationSettings",
		@"scope" : @{@"@type" : TGScopeType(scope)},
	} completion:^(NSDictionary *settings){
		if (completion) completion([settings[@"show_preview"] boolValue]);
	}];
}

- (void)setScope:(NSString *)scope showPreview:(BOOL)show {
	[self updateScope:scope change:^NSDictionary *(NSDictionary *current){
		return @{@"show_preview" : @(show)};
	}];
}

- (void)notificationSoundIdForScope:(NSString *)scope
						 completion:(void (^)(int64_t soundId))completion {
	[[TGClient shared] request:@{
		@"@type" : @"getScopeNotificationSettings",
		@"scope" : @{@"@type" : TGScopeType(scope)},
	} completion:^(NSDictionary *settings){
		if (completion) completion([settings[@"sound_id"] longLongValue]);
	}];
}

- (void)setScope:(NSString *)scope soundId:(int64_t)soundId {
	[self updateScope:scope change:^NSDictionary *(NSDictionary *current){
		return @{@"sound_id" : @(soundId)};
	}];
}

static NSString *const TGBackgroundKeepAliveKey = @"TGBackgroundKeepAliveEnabled";
static NSString *const TGUseBackgroundDaemonKey = @"TGUseBackgroundDaemon";

- (BOOL)keepAliveEnabled {
	return [[NSUserDefaults standardUserDefaults] boolForKey:TGBackgroundKeepAliveKey];
}

- (void)setKeepAliveEnabled:(BOOL)enabled {
	[[NSUserDefaults standardUserDefaults] setBool:enabled forKey:TGBackgroundKeepAliveKey];
	[[NSUserDefaults standardUserDefaults] synchronize];
}

- (BOOL)useBackgroundDaemon {
	return [[NSUserDefaults standardUserDefaults] boolForKey:TGUseBackgroundDaemonKey];
}

- (void)setUseBackgroundDaemon:(BOOL)enabled {
	[[NSUserDefaults standardUserDefaults] setBool:enabled forKey:TGUseBackgroundDaemonKey];
	[[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)resetAllNotificationSettings {
	[[TGClient shared] send:@{@"@type" : @"resetAllNotificationSettings"}];
}


#pragma mark - chat exceptions

NSDictionary *TGChatNotificationSettingsMerged(NSDictionary *current, NSDictionary *changes) {
	if (![current isKindOfClass:NSDictionary.class])
		current = @{};
	NSDictionary *defaults = @{
		@"use_default_mute_for" : @YES, @"mute_for" : @0,
		@"use_default_sound" : @YES, @"sound_id" : @(-1),
		@"use_default_show_preview" : @YES, @"show_preview" : @YES,
		@"use_default_mute_stories" : @YES, @"mute_stories" : @NO,
		@"use_default_story_sound" : @YES, @"story_sound_id" : @(-1),
		@"use_default_show_story_poster" : @YES, @"show_story_poster" : @YES,
		@"use_default_disable_pinned_message_notifications" : @YES,
		@"disable_pinned_message_notifications" : @NO,
		@"use_default_disable_mention_notifications" : @YES,
		@"disable_mention_notifications" : @NO,
	};
	NSMutableDictionary *next = [NSMutableDictionary dictionary];
	for (NSString *key in defaults)
		next[key] = current[key] ?: defaults[key];
	[next addEntriesFromDictionary:changes ?: @{}];
	next[@"@type"] = @"chatNotificationSettings";
	return next;
}

/// setChatNotificationSettings replaces the whole record, so a change made on
/// the exception page is laid over what the chat already has.
- (void)updateChat:(int64_t)chatId notificationSettings:(NSDictionary *)changes {
	NSDictionary *current = [TGClient shared].chatsById[@(chatId)][@"notificationSettings"];
	[[TGClient shared] send:@{
		@"@type" : @"setChatNotificationSettings",
		@"chat_id" : @(chatId),
		@"notification_settings" : TGChatNotificationSettingsMerged(current, changes),
	}];
}

/// Official's Remove from Exceptions: every pair goes back to its default.
- (void)removeChatFromNotificationExceptions:(int64_t)chatId {
	[self updateChat:chatId notificationSettings:@{
		@"use_default_mute_for" : @YES, @"use_default_sound" : @YES,
		@"use_default_show_preview" : @YES, @"use_default_mute_stories" : @YES,
		@"use_default_story_sound" : @YES, @"use_default_show_story_poster" : @YES,
		@"use_default_disable_pinned_message_notifications" : @YES,
		@"use_default_disable_mention_notifications" : @YES,
	}];
}

#pragma mark - reaction sources

- (void)setReactionSource:(NSString *)sourceType forStories:(BOOL)stories
			   completion:(void (^)(BOOL ok))completion {
	NSDictionary *current = [TGClient shared].reactionNotificationSettingsValue ?: @{};
	NSDictionary *all = @{@"@type" : @"reactionNotificationSourceAll"};
	NSMutableDictionary *next = [@{
		@"@type" : @"reactionNotificationSettings",
		@"message_reaction_source" : current[@"message_reaction_source"] ?: all,
		@"story_reaction_source" : current[@"story_reaction_source"] ?: all,
		@"poll_vote_source" : current[@"poll_vote_source"] ?: all,
		@"sound_id" : current[@"sound_id"] ?: @(-1),
		@"show_preview" : current[@"show_preview"] ?: @YES,
	} mutableCopy];
	next[stories ? @"story_reaction_source" : @"message_reaction_source"] = @{@"@type" : sourceType};
	[self writeReactionSettings:next completion:completion];
}

- (void)setReactionShowPreview:(BOOL)show completion:(void (^)(BOOL ok))completion {
	NSMutableDictionary *next = [([TGClient shared].reactionNotificationSettingsValue ?: @{}) mutableCopy];
	next[@"@type"] = @"reactionNotificationSettings";
	next[@"show_preview"] = @(show);
	[self writeReactionSettings:next completion:completion];
}

- (void)setReactionSoundId:(int64_t)soundId completion:(void (^)(BOOL ok))completion {
	NSMutableDictionary *next = [([TGClient shared].reactionNotificationSettingsValue ?: @{}) mutableCopy];
	next[@"@type"] = @"reactionNotificationSettings";
	next[@"sound_id"] = @(soundId);
	[self writeReactionSettings:next completion:completion];
}

- (void)writeReactionSettings:(NSDictionary *)next completion:(void (^)(BOOL ok))completion {
	NSDictionary *all = @{@"@type" : @"reactionNotificationSourceAll"};
	NSMutableDictionary *full = [next mutableCopy];
	for (NSString *key in @[@"message_reaction_source", @"story_reaction_source", @"poll_vote_source"])
		if (!full[key]) full[key] = all;
	if (!full[@"sound_id"]) full[@"sound_id"] = @(-1);
	if (!full[@"show_preview"]) full[@"show_preview"] = @YES;
	[[TGClient shared] request:@{@"@type" : @"setReactionNotificationSettings",
					@"notification_settings" : full}
	   completion:^(NSDictionary *result){
		BOOL ok = ![result[@"@type"] isEqualToString:@"error"];
		if (ok){
			[TGClient shared].reactionNotificationSettingsValue = full;
			[[NSNotificationCenter defaultCenter]
					postNotificationName:TGNotificationSettingsChangedNotification object:[TGClient shared]];
		}
		if (completion) completion(ok);
	}];
}

#pragma mark - new contacts

- (void)contactJoinedNotificationsWithCompletion:(void (^)(BOOL on))completion {
	[[TGClient shared] request:@{@"@type" : @"getOption",
			@"name" : @"disable_contact_registered_notifications"}
	   completion:^(NSDictionary *option){
		if (completion) completion(![option[@"value"] boolValue]);
	}];
}

- (void)setContactJoinedNotifications:(BOOL)on {
	[[TGClient shared] send:@{
		@"@type" : @"setOption",
		@"name" : @"disable_contact_registered_notifications",
		@"value" : @{@"@type" : @"optionValueBoolean", @"value" : @(!on)},
	}];
}


@end
