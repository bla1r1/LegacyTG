// TGClientReceiveLoopTests.m — the receive thread has to rest when TDLib is idle.
//
// The single-threaded ClientManager ignores td_json_client_receive's timeout, so
// a loop that only retries burns the one core of an A4 whenever nothing happens.
#import "TGTestRunner.h"
#import "TGClient.h"
#import "TGClientInternal.h"
#import "TGTransport.h"
#import "TGUpdateHandlers.h"
#import "TGOptions.h"
#import "TGJson.h"
#import "TGNativeDict.h"
#import "TGNativeFuncPack.h"
#import "TGUpdateRouter.h"
#import "TGAccountStore.h"
#include <libkern/OSAtomic.h>
#include <mach/mach_time.h>

@interface TGTransport (FakeTDLib)
- (void)setTg_event_free:(tg_td_event_free_fn)fn;
@end

@interface TGClientReceiveLoopTests : XCTestCase @end

static volatile int32_t recvCalls;

static int countingRecv(double timeout, TGNativeEvent *out_event) {
	(void)timeout;
	(void)out_event;
	OSAtomicIncrement32(&recvCalls);
	return 0;
}

@implementation TGClientReceiveLoopTests

- (void)testIdleLoopDoesNotSpin {
	TGTransport *transport = TGTransport.shared;
	recvCalls = 0;
	[transport testSetNativeReceive:countingRecv running:YES available:NO];
	[NSThread detachNewThreadSelector:@selector(receiveLoop) toTarget:transport withObject:nil];
	[NSThread sleepForTimeInterval:0.2];
	[transport testStop];
	[NSThread sleepForTimeInterval:0.05];

	// 0.2 s at 20 ms is 10 rounds; a spinning loop makes millions.
	XCTAssertTrue(recvCalls < 30, "the idle loop polled too often");
}

static volatile int32_t insideRecv;

static int slowRecv(double timeout, TGNativeEvent *out_event) {
	(void)timeout;
	(void)out_event;
	OSAtomicIncrement32(&insideRecv);
	usleep(60000);
	OSAtomicDecrement32(&insideRecv);
	return 0;
}

// exit() frees TDLib's manager: no thread may be inside a receive by then.
- (void)testStopReceiving_WaitsForTheThreadToLeaveTDLib {
	TGTransport *transport = TGTransport.shared;
	[transport testSetNativeReceive:slowRecv running:YES available:NO];
	[NSThread detachNewThreadSelector:@selector(receiveLoop) toTarget:transport withObject:nil];
	while (!insideRecv)
		usleep(1000);
	XCTAssertFalse([transport stopReceivingWithin:0.001]);
	XCTAssertTrue([transport stopReceivingWithin:1.0]);
	XCTAssertEqual(insideRecv, 0);
}

/// A libtdjson.dylib left over from an older bridge was loaded anyway and
/// segfaulted in TGNativeDictFrom_* on the first update.
- (void)testNativeBridge_RefusesDylibFromAnotherLayout {
	XCTAssertTrue(TGNativeLayoutMatches(TG_NATIVE_LAYOUT_HASH));
	XCTAssertFalse(TGNativeLayoutMatches(0));   // a dylib without tg_td_layout_hash
	XCTAssertFalse(TGNativeLayoutMatches(TG_NATIVE_LAYOUT_HASH ^ 1u));
}

/// These names reach the request through a variable or a ternary; the bridge
/// generator once packed only literal @"@type" : @"name" pairs, so they were
/// never sent and the status picker stayed empty.
- (void)testNativeBridge_PacksFunctionsNamedAtRunTime {
	for (NSString *name in @[@"getThemedEmojiStatuses", @"getDefaultEmojiStatuses",
			@"getDefaultChatEmojiStatuses", @"getThemedChatEmojiStatuses",
			@"getDisallowedChatEmojiStatuses"]){
		TGNativePackArena *arena = [[TGNativePackArena alloc] init];
		int32_t fnId = 0;
		const void *args = NULL;
		XCTAssertTrue(TGNativePackFunctionFromDict(@{@"@type" : name}, &fnId, &args, arena), "packs %@", name);
	}
	TGNativePackArena *arena = [[TGNativePackArena alloc] init];
	int32_t fnId = 0;
	const void *args = NULL;
	XCTAssertTrue(TGNativePackFunctionFromDict(@{@"@type" : @"addFavoriteSticker",
			@"sticker" : @{@"@type" : @"inputFileId", @"id" : @7}}, &fnId, &args, arena), "packs addFavoriteSticker");
}

- (void)testNativeBridge_ConnectionStateAndOptionAndUnread {
	TGClient *client = [TGClient shared];
	TGNative_updateConnectionState conn = {};
	conn.state.type_id = TG_TYPE_connectionStateReady;
	[client handleNativeEvent:TG_TYPE_updateConnectionState requestId:0 data:&conn];
	XCTAssertEqual(client.connectionState, TGConnectionStateReady, "native connectionStateReady");

	TGNative_updateOption opt = {};
	opt.name = "message_text_length_max";
	opt.value.type_id = TG_TYPE_optionValueInteger;
	opt.value.as.optionValueInteger.value = 4096;
	[client handleNativeEvent:TG_TYPE_updateOption requestId:0 data:&opt];
	XCTAssertEqual(TGOptionInteger("message_text_length_max", 0), 4096, "native updateOption");

	__block NSInteger unreadSeen = -1;
	id token = [[NSNotificationCenter defaultCenter]
			addObserverForName:TGUnreadTotalChangedNotification
						object:nil
						 queue:nil
					usingBlock:^(NSNotification *note) {
		unreadSeen = [note.userInfo[@"count"] integerValue];
	}];
	TGNative_updateUnreadMessageCount unread = {};
	unread.chat_list.type_id = TG_TYPE_chatListMain;
	unread.unread_unmuted_count = 7;
	[client handleNativeEvent:TG_TYPE_updateUnreadMessageCount requestId:0 data:&unread];
	[[NSNotificationCenter defaultCenter] removeObserver:token];
	XCTAssertEqual(unreadSeen, 7, "native updateUnreadMessageCount");
}

- (void)testNativeBridge_FileDownloadProgressAndCompletion {
	TGClient *client = [TGClient shared];
	__block float seenFraction = -1.0f;
	__block NSInteger seenFid = 0;
	client.onFileProgress = ^(NSInteger fileId, float fraction) {
		seenFid = fileId;
		seenFraction = fraction;
	};
	__block NSString *donePath = nil;
	id token = [[NSNotificationCenter defaultCenter]
			addObserverForName:TGFileDownloadedNotification
						object:nil
						 queue:nil
					usingBlock:^(NSNotification *note) {
		if ([note.userInfo[@"fileId"] integerValue] == 4242)
			donePath = note.userInfo[@"path"];
	}];

	TGNative_updateFile uf = {0};
	uf.file.id = 4242;
	uf.file.expected_size = 1000;
	uf.file.local.is_downloading_active = 1;
	uf.file.local.downloaded_size = 500;
	[client handleNativeEvent:TG_TYPE_updateFile requestId:0 data:&uf];
	XCTAssertEqual(seenFid, 4242, "native file progress id");
	XCTAssertTrue(seenFraction > 0.49f && seenFraction < 0.51f, "native file progress fraction");

	uf.file.local.is_downloading_active = 0;
	uf.file.local.is_downloading_completed = 1;
	uf.file.local.downloaded_size = 1000;
	uf.file.local.path = "/tmp/native_test.bin";
	[client handleNativeEvent:TG_TYPE_updateFile requestId:0 data:&uf];
	[[NSNotificationCenter defaultCenter] removeObserver:token];
	client.onFileProgress = nil;
	XCTAssertEqualObjects(donePath, @"/tmp/native_test.bin", "native file downloaded path");
}

- (void)testNativeBridge_FilesNotificationsStoriesAccountUpdates {
	TGClient *client = [TGClient shared];

	// Files: updateUserFullInfo
	__block NSDictionary *fullInfo = nil;
	id fullTok = [[NSNotificationCenter defaultCenter]
			addObserverForName:TGFullInfoChangedNotification
						object:nil
						 queue:nil
					usingBlock:^(NSNotification *note) {
		fullInfo = note.userInfo;
	}];
	TGNative_updateUserFullInfo ufi = {};
	ufi.user_id = 987654;
	[client handleNativeEvent:TG_TYPE_updateUserFullInfo requestId:0 data:&ufi];
	[[NSNotificationCenter defaultCenter] removeObserver:fullTok];
	XCTAssertEqualObjects(fullInfo[@"kind"], @"user", "native updateUserFullInfo kind");
	XCTAssertEqualObjects(fullInfo[@"id"], @(987654), "native updateUserFullInfo id");

	// Notifications: updateScopeNotificationSettings
	TGNative_updateScopeNotificationSettings scope = {};
	scope.scope.type_id = TG_TYPE_notificationSettingsScopeGroupChats;
	scope.notification_settings.mute_for = 3600;
	[client handleNativeEvent:TG_TYPE_updateScopeNotificationSettings requestId:0 data:&scope];
	XCTAssertEqualObjects(client.scopeMuteByType[@"notificationSettingsScopeGroupChats"], @(3600),
			"native updateScopeNotificationSettings");

	// Stories: updateVideoPublished
	TGNative_updateVideoPublished vp = {};
	vp.chat_id = 112233;
	vp.message_id = 445566;
	[client handleNativeEvent:TG_TYPE_updateVideoPublished requestId:0 data:&vp];
	XCTAssertEqualObjects(client.publishedVideoValue[@"chat_id"], @(112233), "native updateVideoPublished chat");
	XCTAssertEqualObjects(client.publishedVideoValue[@"message_id"], @(445566), "native updateVideoPublished msg");

	// Account: updateFreezeState + updateAvailableMessageEffects
	TGNative_updateFreezeState fs = {};
	fs.is_frozen = 1;
	fs.freezing_date = 1700000000;
	fs.appeal_link = "https://t.me/spambot";
	[client handleNativeEvent:TG_TYPE_updateFreezeState requestId:0 data:&fs];
	XCTAssertEqualObjects(client.freezeStateValue[@"is_frozen"], @YES, "native updateFreezeState");
	XCTAssertEqualObjects(client.freezeStateValue[@"appeal_link"], @"https://t.me/spambot", "native freeze appeal");

	int64_t rxIds[] = {101, 202};
	TGNative_updateAvailableMessageEffects fx = {};
	fx.reaction_effect_ids = rxIds;
	fx.reaction_effect_ids_count = 2;
	[client handleNativeEvent:TG_TYPE_updateAvailableMessageEffects requestId:0 data:&fx];
	XCTAssertEqual((int)client.reactionMessageEffectIds.count, 2, "native updateAvailableMessageEffects");
	XCTAssertEqualObjects(client.reactionMessageEffectIds[1], @(202), "native effect id 202");
}

- (void)testNativeBridge_ProfileAccentColorsKeepTheThemePalettes {
	TGClient *client = [TGClient shared];
	int32_t background[] = {0x102030, 0x405060};
	TGNative_profileAccentColor colour = {};
	colour.id = 5;
	colour.light_theme_colors.background_colors = background;
	colour.light_theme_colors.background_colors_count = 2;
	TGNative_updateProfileAccentColors u = {};
	u.colors = &colour;
	u.colors_count = 1;
	[client handleNativeEvent:TG_TYPE_updateProfileAccentColors requestId:0 data:&u];
	NSDictionary *entry = [client.profileAccentColors lastObject];
	XCTAssertEqualObjects(entry[@"light_theme_colors"][@"background_colors"],
			(@[@(0x102030), @(0x405060)]), "the cover reads the palette from here");
	XCTAssertEqualObjects(entry[@"backgroundColors"], (@[@(0x102030), @(0x405060)]));
}

- (void)testNativeBridge_MiscAndChatsUpdates {
	TGClient *client = [TGClient shared];

	// Misc: updateChatAction
	client.chatsById[@(777)] = [@{@"id" : @(777), @"isGroup" : @NO} mutableCopy];
	__block NSString *seenAction = nil;
	client.onChatAction = ^(int64_t chatId, NSString *phrase) {
		if (chatId == 777)
			seenAction = phrase;
	};
	TGNative_updateChatAction ca = {};
	ca.chat_id = 777;
	ca.action.type_id = TG_TYPE_chatActionTyping;
	[client handleNativeEvent:TG_TYPE_updateChatAction requestId:0 data:&ca];
	client.onChatAction = nil;
	XCTAssertEqualObjects(seenAction, @"typing...", "native updateChatAction");
	XCTAssertEqualObjects(client.chatsById[@(777)][@"action"], @"typing...", "native chat row action");

	// Misc: updateChatFolders
	TGNative_chatFolderInfo folders[2] = {};
	folders[0].id = 10;
	folders[0].name.text.text = "Work";
	folders[1].id = 20;
	folders[1].name.text.text = "News";
	TGNative_updateChatFolders cf = {};
	cf.main_chat_list_position = 1;
	cf.are_tags_enabled = 1;
	cf.chat_folders = folders;
	cf.chat_folders_count = 2;
	[client handleNativeEvent:TG_TYPE_updateChatFolders requestId:0 data:&cf];
	XCTAssertEqual((int)client.folders.count, 2, "native updateChatFolders count");
	XCTAssertEqual((int)client.mainListPosition, 1);
	XCTAssertTrue(client.folderTagsEnabled);
	XCTAssertEqualObjects(client.folders[0][@"title"], @"Work", "native folder 0 title");

	// Misc: updateFileDownloads
	TGNative_updateFileDownloads fd = {};
	fd.total_size = 5000;
	fd.total_count = 3;
	fd.downloaded_size = 2500;
	[client handleNativeEvent:TG_TYPE_updateFileDownloads requestId:0 data:&fd];
	XCTAssertEqual(client.fileDownloadsTotalSizeValue, (int64_t)5000, "native updateFileDownloads");

	// Misc: updateSupergroup
	client.chatsById[@(-100555)] = [@{@"id" : @(-100555), @"supergroupId" : @(555)} mutableCopy];
	TGNative_updateSupergroup sg = {};
	sg.supergroup.id = 555;
	sg.supergroup.is_forum = 1;
	sg.supergroup.active_story_state.type_id = TG_TYPE_activeStoryStateUnread;
	[client handleNativeEvent:TG_TYPE_updateSupergroup requestId:0 data:&sg];
	XCTAssertEqualObjects(client.forumSupergroups[@(555)], @YES, "native updateSupergroup is_forum");
	XCTAssertEqualObjects(client.chatsById[@(-100555)][@"storyRing"], @(2), "native updateSupergroup storyRing");

	// Chats: updateMessageReactions
	TGNative_updateMessageReactions mr = {};
	mr.chat_id = 777;
	mr.message_id = 888;
	[client handleNativeEvent:TG_TYPE_updateMessageReactions requestId:0 data:&mr];
}

- (void)testNativeBridge_ChatFieldsAndDeleteUpdates {
	TGClient *client = [TGClient shared];
	int64_t cid = 990011;

	TGNative_updateChatTitle ct = {};
	ct.chat_id = cid;
	ct.title = "Native Chat";
	[client handleNativeEvent:TG_TYPE_updateChatTitle requestId:0 data:&ct];
	XCTAssertEqualObjects(client.chatsById[@(cid)][@"title"], @"Native Chat", "native updateChatTitle");

	TGNative_updateChatReadInbox ri = {};
	ri.chat_id = cid;
	ri.unread_count = 4;
	ri.last_read_inbox_message_id = 12345;
	[client handleNativeEvent:TG_TYPE_updateChatReadInbox requestId:0 data:&ri];
	XCTAssertEqualObjects(client.chatsById[@(cid)][@"unread"], @(4), "native updateChatReadInbox unread");
	XCTAssertEqualObjects(client.chatsById[@(cid)][@"readInbox"], @(12345), "native updateChatReadInbox id");

	TGNative_updateChatPosition cp = {};
	cp.chat_id = cid;
	cp.position.list.type_id = TG_TYPE_chatListMain;
	cp.position.order = 999999;
	cp.position.is_pinned = 1;
	[client handleNativeEvent:TG_TYPE_updateChatPosition requestId:0 data:&cp];
	XCTAssertEqualObjects(client.chatsById[@(cid)][@"order"], @(999999), "native updateChatPosition order");
	XCTAssertEqualObjects(client.chatsById[@(cid)][@"isPinned"], @YES, "native updateChatPosition pinned");

	TGNative_updateChatRemovedFromList cr = {};
	cr.chat_id = cid;
	cr.chat_list.type_id = TG_TYPE_chatListMain;
	[client handleNativeEvent:TG_TYPE_updateChatRemovedFromList requestId:0 data:&cr];
	XCTAssertEqualObjects(client.chatsById[@(cid)][@"order"], @(0), "native updateChatRemovedFromList");

	int64_t delIds[] = {10, 20};
	TGNative_updateDeleteMessages dm = {};
	dm.chat_id = cid;
	dm.message_ids = delIds;
	dm.message_ids_count = 2;
	dm.is_permanent = 1;
	[client handleNativeEvent:TG_TYPE_updateDeleteMessages requestId:0 data:&dm];
}

- (void)testNativeBridge_BenchmarkJsonVsCABI {
	TGClient *client = [TGClient shared];
	const int N = 10000;

	const char *jsonFile = "{\"@type\":\"updateFile\",\"file\":{\"id\":42,\"expected_size\":10000,\"local\":{\"is_downloading_active\":true,\"downloaded_size\":5000,\"is_downloading_completed\":false,\"path\":\"\"},\"remote\":{\"is_uploading_active\":false,\"uploaded_size\":0}}}";
	const char *jsonAction = "{\"@type\":\"updateChatAction\",\"chat_id\":777,\"sender_id\":{\"@type\":\"messageSenderUser\",\"user_id\":1},\"action\":{\"@type\":\"chatActionTyping\"}}";
	const char *jsonOption = "{\"@type\":\"updateOption\",\"name\":\"message_text_length_max\",\"value\":{\"@type\":\"optionValueInteger\",\"value\":\"4096\"}}";
	const char *jsonInbox = "{\"@type\":\"updateChatReadInbox\",\"chat_id\":990011,\"last_read_inbox_message_id\":12345,\"unread_count\":3}";
	size_t lenFile = strlen(jsonFile), lenAction = strlen(jsonAction), lenOption = strlen(jsonOption), lenInbox = strlen(jsonInbox);

	TGNative_updateFile uf = {};
	uf.file.id = 42;
	uf.file.expected_size = 10000;
	uf.file.local.is_downloading_active = 1;
	uf.file.local.downloaded_size = 5000;
	TGNative_updateChatAction ca = {};
	ca.chat_id = 777;
	ca.action.type_id = TG_TYPE_chatActionTyping;
	TGNative_updateOption opt = {};
	opt.name = "message_text_length_max";
	opt.value.type_id = TG_TYPE_optionValueInteger;
	opt.value.as.optionValueInteger.value = 4096;
	TGNative_updateChatReadInbox ri = {};
	ri.chat_id = 990011;
	ri.last_read_inbox_message_id = 12345;
	ri.unread_count = 3;

	mach_timebase_info_data_t tb;
	mach_timebase_info(&tb);

	uint64_t t0 = mach_absolute_time();
	for (int i = 0; i < N; ++i) {
		@autoreleasepool {
			NSDictionary *d0 = TGJsonParseUpdate(jsonFile, lenFile, nil);
			[client handleUpdate:d0];
			NSDictionary *d1 = TGJsonParseUpdate(jsonAction, lenAction, nil);
			[client handleUpdate:d1];
			NSDictionary *d2 = TGJsonParseUpdate(jsonOption, lenOption, nil);
			[client handleUpdate:d2];
			NSDictionary *d3 = TGJsonParseUpdate(jsonInbox, lenInbox, nil);
			[client handleUpdate:d3];
		}
	}
	uint64_t t1 = mach_absolute_time();

	uint64_t t2 = mach_absolute_time();
	for (int i = 0; i < N; ++i) {
		@autoreleasepool {
			[client handleNativeEvent:TG_TYPE_updateFile requestId:0 data:&uf];
			[client handleNativeEvent:TG_TYPE_updateChatAction requestId:0 data:&ca];
			[client handleNativeEvent:TG_TYPE_updateOption requestId:0 data:&opt];
			[client handleNativeEvent:TG_TYPE_updateChatReadInbox requestId:0 data:&ri];
		}
	}
	uint64_t t3 = mach_absolute_time();

	double jsonMs = (double)(t1 - t0) * tb.numer / tb.denom / 1e6;
	double cabiMs = (double)(t3 - t2) * tb.numer / tb.denom / 1e6;
	NSLog(@"[BENCH] 40000 updates (10000x4): JSON+NSDict=%.2f ms, C-ABI=%.2f ms (%.2fx faster)",
			jsonMs, cabiMs, cabiMs > 0 ? (jsonMs / cabiMs) : 0.0);
	XCTAssertTrue(cabiMs < jsonMs, "C-ABI should be faster than JSON+NSDictionary");
}

- (void)testNativeBridge_UserStatusStoriesServiceAndChatSettings {
	TGClient *client = [TGClient shared];

	// updateUserStatus (online)
	int64_t uid = 556677;
	client.chatsById[@(uid)] = [@{@"id" : @(uid)} mutableCopy];
	TGNative_updateUserStatus us = {};
	us.user_id = uid;
	us.status.type_id = TG_TYPE_userStatusOnline;
	us.status.as.userStatusOnline.expires = (int32_t)([NSDate date].timeIntervalSince1970 + 300);
	[client handleNativeEvent:TG_TYPE_updateUserStatus requestId:0 data:&us];
	XCTAssertEqualObjects(client.chatsById[@(uid)][@"isOnline"], @YES, "native updateUserStatus online");

	// updateOwnedStarCount + updateStoryStealthMode + updateHavePendingNotifications
	TGNative_updateOwnedStarCount osc = {};
	osc.star_amount.star_count = 777;
	[client handleNativeEvent:TG_TYPE_updateOwnedStarCount requestId:0 data:&osc];
	XCTAssertEqual(client.ownedStarCountValue, (int64_t)777, "native updateOwnedStarCount");

	TGNative_updateStoryStealthMode ssm = {};
	ssm.active_until_date = 111;
	ssm.cooldown_until_date = 222;
	[client handleNativeEvent:TG_TYPE_updateStoryStealthMode requestId:0 data:&ssm];
	XCTAssertEqualObjects(client.storyStealthModeValue[@"activeUntilDate"], @(111), "native stealth active");

	TGNative_updateHavePendingNotifications hpn = {};
	hpn.have_delayed_notifications = 1;
	[client handleNativeEvent:TG_TYPE_updateHavePendingNotifications requestId:0 data:&hpn];
	XCTAssertTrue(client.haveDelayedNotifications, "native updateHavePendingNotifications");

	// updateServiceNotification
	__block NSString *svcText = nil;
	id svcTok = [[NSNotificationCenter defaultCenter]
			addObserverForName:TGServiceNotificationReceivedNotification
						object:nil
						 queue:nil
					usingBlock:^(NSNotification *note) {
		svcText = note.userInfo[@"text"];
	}];
	TGNative_updateServiceNotification sn = {};
	sn.type = "AUTH_KEY_DROP";
	sn.content.type_id = TG_TYPE_messageText;
	sn.content.as.messageText.text.text = "Hello from Telegram";
	[client handleNativeEvent:TG_TYPE_updateServiceNotification requestId:0 data:&sn];
	[[NSNotificationCenter defaultCenter] removeObserver:svcTok];
	XCTAssertEqualObjects(svcText, @"Hello from Telegram", "native updateServiceNotification");

	// updateChatAccentColors + updateChatNotificationSettings
	TGNative_updateChatAccentColors cac = {};
	cac.chat_id = uid;
	cac.accent_color_id = 5;
	[client handleNativeEvent:TG_TYPE_updateChatAccentColors requestId:0 data:&cac];
	XCTAssertEqualObjects(client.chatsById[@(uid)][@"accentColorId"], @(5), "native updateChatAccentColors");

	TGNative_updateChatNotificationSettings cns = {};
	cns.chat_id = uid;
	cns.notification_settings.mute_for = 86400;
	cns.notification_settings.sound_id = 42;
	cns.notification_settings.mute_stories = 1;
	cns.notification_settings.disable_pinned_message_notifications = 1;
	cns.notification_settings.disable_mention_notifications = 1;
	[client handleNativeEvent:TG_TYPE_updateChatNotificationSettings requestId:0 data:&cns];
	XCTAssertEqualObjects(client.chatsById[@(uid)][@"isMuted"], @YES, "native updateChatNotificationSettings");
	// The next mute rebuilds the record from this copy, so it must be the whole one.
	NSDictionary *stored = client.chatsById[@(uid)][@"notificationSettings"];
	XCTAssertEqualObjects(stored[@"sound_id"], @(42), "native record keeps sound");
	XCTAssertEqualObjects(stored[@"mute_stories"], @YES, "native record keeps story mute");
	XCTAssertEqualObjects(stored[@"disable_pinned_message_notifications"], @YES, "native record keeps pinned flag");
	XCTAssertEqualObjects(stored[@"disable_mention_notifications"], @YES, "native record keeps mention flag");
}

- (void)testNativeBridge_Batch3AccentAutosaveStoryChatDetails {
	TGClient *client = [TGClient shared];
	int64_t cid = 778899;

	// Accent colors
	int32_t avail[] = {10, 11};
	TGNative_updateAccentColors ac = {};
	ac.available_accent_color_ids = avail;
	ac.available_accent_color_ids_count = 2;
	[client handleNativeEvent:TG_TYPE_updateAccentColors requestId:0 data:&ac];
	XCTAssertEqual((int)client.accentColorIds.count, 2, "native updateAccentColors ids");

	// Autosave settings
	TGNative_updateAutosaveSettings as = {};
	as.scope.type_id = TG_TYPE_autosaveSettingsScopeGroupChats;
	as.settings.autosave_photos = 1;
	as.settings.max_video_file_size = 2048;
	[client handleNativeEvent:TG_TYPE_updateAutosaveSettings requestId:0 data:&as];
	XCTAssertEqualObjects(client.autosaveSettingsByScope[@"groups"][@"photos"], @YES, "native autosave");

	// Chat block list + video chat + emoji status + permissions
	TGNative_updateChatBlockList bl = {};
	bl.chat_id = cid;
	bl.block_list.type_id = TG_TYPE_blockListMain;
	[client handleNativeEvent:TG_TYPE_updateChatBlockList requestId:0 data:&bl];
	XCTAssertEqualObjects(client.chatsById[@(cid)][@"blockList"][@"@type"], @"blockListMain", "native blockList");

	TGNative_updateChatVideoChat vc = {};
	vc.chat_id = cid;
	vc.video_chat.group_call_id = 333;
	vc.video_chat.has_participants = 1;
	[client handleNativeEvent:TG_TYPE_updateChatVideoChat requestId:0 data:&vc];
	XCTAssertEqualObjects(client.chatsById[@(cid)][@"videoChat"][@"group_call_id"], @(333), "native videoChat");

	TGNative_updateChatEmojiStatus es = {};
	es.chat_id = cid;
	es.emoji_status.type.type_id = TG_TYPE_emojiStatusTypeCustomEmoji;
	es.emoji_status.type.as.emojiStatusTypeCustomEmoji.custom_emoji_id = 999888777LL;
	[client handleNativeEvent:TG_TYPE_updateChatEmojiStatus requestId:0 data:&es];
	XCTAssertEqualObjects(client.chatsById[@(cid)][@"emojiStatusId"], @(999888777LL), "native emojiStatus");

	// Quick reply shortcuts
	int32_t scIds[] = {5, 9};
	TGNative_updateQuickReplyShortcuts qrs = {};
	qrs.shortcut_ids = scIds;
	qrs.shortcut_ids_count = 2;
	[client handleNativeEvent:TG_TYPE_updateQuickReplyShortcuts requestId:0 data:&qrs];
	XCTAssertEqual((int)client.quickReplyShortcutOrder.count, 2, "native quickReplyShortcuts");
}

- (void)testNativeBridge_FinalBatchThemesRevenueDiceStyles {
	TGClient *client = [TGClient shared];
	int64_t cid = 334455;

	// Chat theme + message sender
	TGNative_updateChatTheme ct = {};
	ct.chat_id = cid;
	ct.theme.type_id = TG_TYPE_chatThemeEmoji;
	ct.theme.as.chatThemeEmoji.name = "🔥";
	[client handleNativeEvent:TG_TYPE_updateChatTheme requestId:0 data:&ct];
	XCTAssertEqualObjects(client.chatsById[@(cid)][@"chatTheme"][@"name"], @"🔥", "native chatTheme");

	TGNative_updateChatMessageSender cms = {};
	cms.chat_id = cid;
	cms.message_sender_id.type_id = TG_TYPE_messageSenderUser;
	cms.message_sender_id.as.messageSenderUser.user_id = 42;
	[client handleNativeEvent:TG_TYPE_updateChatMessageSender requestId:0 data:&cms];
	XCTAssertEqualObjects(client.chatsById[@(cid)][@"messageSender"][@"user_id"], @(42), "native chatMessageSender");

	// Reaction notification settings
	TGNative_updateReactionNotificationSettings rns = {};
	rns.notification_settings.sound_id = 77;
	rns.notification_settings.show_preview = 1;
	[client handleNativeEvent:TG_TYPE_updateReactionNotificationSettings requestId:0 data:&rns];
	XCTAssertEqualObjects(client.reactionNotificationSettingsValue[@"sound_id"], @(77), "native reactionNotifSettings");

	// Stake dice state + text composition styles
	TGNative_updateStakeDiceState sds = {};
	sds.state.state_hash = "abc";
	sds.state.stake_gram_amount = 1000;
	sds.state.current_streak = 2;
	[client handleNativeEvent:TG_TYPE_updateStakeDiceState requestId:0 data:&sds];
	XCTAssertEqualObjects(client.stakeDiceStateValue[@"stateHash"], @"abc", "native stakeDiceState");

	TGNative_textCompositionStyle st = {};
	st.name = "formal";
	st.custom_emoji_id = 555;
	st.title = "Formal";
	TGNative_updateTextCompositionStyles tcs = {};
	tcs.styles = &st;
	tcs.styles_count = 1;
	NSArray *prevStyles = client.textCompositionStylesValue;
	[client handleNativeEvent:TG_TYPE_updateTextCompositionStyles requestId:0 data:&tcs];
	XCTAssertEqualObjects(client.textCompositionStylesValue[0][@"name"], @"formal", "native textCompositionStyles");
	client.textCompositionStylesValue = prevStyles;

	// Revenue
	TGNative_updateChatRevenueAmount cra = {};
	cra.chat_id = cid;
	cra.revenue_amount.cryptocurrency = "TON";
	cra.revenue_amount.total_amount = 500;
	[client handleNativeEvent:TG_TYPE_updateChatRevenueAmount requestId:0 data:&cra];
	XCTAssertEqualObjects(client.chatRevenueAmountByChat[@(cid)][@"cryptocurrency"], @"TON", "native chatRevenue");

	TGNative_updateStarRevenueStatus srs = {};
	srs.owner_id.type_id = TG_TYPE_messageSenderUser;
	srs.owner_id.as.messageSenderUser.user_id = 88;
	srs.status.withdrawal_enabled = 1;
	srs.status.total_amount.star_count = 1234;
	[client handleNativeEvent:TG_TYPE_updateStarRevenueStatus requestId:0 data:&srs];
	XCTAssertEqualObjects(client.starRevenueStatusByOwner[@"user:88"][@"total_amount"][@"star_count"], @(1234),
			"native starRevenueStatus");
}

- (void)testNativeBridge_AuthorizationState {
	TGClient *client = [TGClient shared];
	TGAuthState prev = client.authState;

	TGNative_updateAuthorizationState auth = {};
	auth.authorization_state.type_id = TG_TYPE_authorizationStateWaitPassword;
	auth.authorization_state.as.authorizationStateWaitPassword.password_hint = "myhint";
	auth.authorization_state.as.authorizationStateWaitPassword.has_recovery_email_address = 1;
	[client handleNativeEvent:TG_TYPE_updateAuthorizationState requestId:0 data:&auth];
	XCTAssertEqual(client.authState, TGAuthStateWaitPassword, "native authStateWaitPassword");
	XCTAssertEqualObjects(client.loginPasswordInfo[@"password_hint"], @"myhint", "native password hint");

	auth.authorization_state.type_id = TG_TYPE_authorizationStateWaitOtherDeviceConfirmation;
	auth.authorization_state.as.authorizationStateWaitOtherDeviceConfirmation.link = "tg://login?token=abc";
	[client handleNativeEvent:TG_TYPE_updateAuthorizationState requestId:0 data:&auth];
	XCTAssertEqual(client.authState, TGAuthStateWaitOtherDeviceConfirmation, "native authStateQR");
	XCTAssertEqualObjects(client.qrCodeLink, @"tg://login?token=abc", "native qrCodeLink");

	client.authState = prev;
}

- (void)testNativeBridge_TreeUpdatesViaTGNativeDict {
	TGClient *client = [TGClient shared];

	// updateUser -> populates usersById and rawUsersById
	TGNative_updateUser uu = {};
	uu.user.id = 808080;
	uu.user.first_name = "Alice";
	uu.user.last_name = "Native";
	[client handleNativeEvent:TG_TYPE_updateUser requestId:0 data:&uu];
	XCTAssertEqualObjects(client.usersById[@(808080)], @"Alice Native", "native updateUser name");

	// updateNewChat -> populates chatsById
	TGNative_updateNewChat unc = {};
	unc.chat.id = 909090;
	unc.chat.title = "Native Room";
	unc.chat.type.type_id = TG_TYPE_chatTypePrivate;
	unc.chat.type.as.chatTypePrivate.user_id = 808080;
	[client handleNativeEvent:TG_TYPE_updateNewChat requestId:0 data:&unc];
	XCTAssertEqualObjects(client.chatsById[@(909090)][@"title"], @"Native Room", "native updateNewChat title");

	// updateNewMessage -> updates chat preview and fires onMessage
	__block NSDictionary *heardMsg = nil;
	client.onMessage = ^(int64_t chatId, NSDictionary *msg, int64_t threadId) {
		(void)threadId;
		if (chatId == 909090)
			heardMsg = msg;
	};
	TGNative_updateNewMessage unm = {};
	unm.message.id = 1001;
	unm.message.chat_id = 909090;
	unm.message.date = 1700000001;
	unm.message.content.type_id = TG_TYPE_messageText;
	unm.message.content.as.messageText.text.text = "Hello C-ABI";
	[client handleNativeEvent:TG_TYPE_updateNewMessage requestId:0 data:&unm];
	client.onMessage = nil;
	XCTAssertEqualObjects(heardMsg[@"text"], @"Hello C-ABI", "native updateNewMessage text");
}

- (void)testNativeBridge_FunctionPackAndResponseDictRoundtrip {
	TGNativePackArena *arena = [[TGNativePackArena alloc] init];
	int32_t fnId = 0;
	const void *args = NULL;
	NSDictionary *req = @{
		@"@type" : @"sendMessage",
		@"chat_id" : @(123456),
		@"input_message_content" : @{
			@"@type" : @"inputMessageText",
			@"text" : @{
				@"@type" : @"formattedText",
				@"text" : @"Packed via C-ABI",
			},
			@"clear_draft" : @YES,
		},
	};
	XCTAssertTrue(TGNativePackFunctionFromDict(req, &fnId, &args, arena), "packs sendMessage");
	XCTAssertEqual(fnId, TG_FN_sendMessage, "fnId is TG_FN_sendMessage");
	const TGNative_fn_sendMessage *sm = (const TGNative_fn_sendMessage *)args;
	XCTAssertEqual(sm->chat_id, (int64_t)123456, "chat_id packed");
	XCTAssertEqual(sm->input_message_content.type_id, TG_TYPE_inputMessageText, "union type_id packed");
	XCTAssertTrue(sm->input_message_content.as.inputMessageText.clear_draft != 0, "bool packed");
	XCTAssertTrue(strcmp(sm->input_message_content.as.inputMessageText.text.text, "Packed via C-ABI") == 0, "text packed");

	NSDictionary *photoReq = @{
		@"@type" : @"sendMessage",
		@"chat_id" : @(123456),
		@"input_message_content" : @{
			@"@type" : @"inputMessagePhoto",
			@"photo" : @{
				@"@type" : @"inputPhoto",
				@"photo" : @{@"@type" : @"inputFileLocal", @"path" : @"/tmp/test.jpg"},
			},
			@"self_destruct_type" : [NSNull null],
		},
	};
	TGNativePackArena *photoArena = [[TGNativePackArena alloc] init];
	int32_t photoFnId = 0;
	const void *photoArgs = NULL;
	XCTAssertTrue(TGNativePackFunctionFromDict(photoReq, &photoFnId, &photoArgs, photoArena), "packs sendMessage photo");
	XCTAssertEqual(photoFnId, TG_FN_sendMessage, "photo fnId is TG_FN_sendMessage");
	const TGNative_fn_sendMessage *pm = (const TGNative_fn_sendMessage *)photoArgs;
	XCTAssertEqual(pm->input_message_content.type_id, TG_TYPE_inputMessagePhoto, "photo union type_id packed");
	XCTAssertEqual(pm->input_message_content.as.inputMessagePhoto.photo.photo.type_id, TG_TYPE_inputFileLocal, "inputFileLocal packed");

	TGNative_ok ok = {};
	NSDictionary *okDict = TGNativeObjectToDict(TG_TYPE_ok, &ok);
	XCTAssertEqualObjects(okDict[@"@type"], @"ok", "TGNativeObjectToDict handles ok");

	TGNative_error err = {};
	err.code = 420;
	err.message = "FLOOD_WAIT_5";
	NSDictionary *errDict = TGNativeObjectToDict(TG_TYPE_error, &err);
	XCTAssertEqualObjects(errDict[@"@type"], @"error", "TGNativeObjectToDict handles error");
	XCTAssertEqualObjects(errDict[@"code"], @(420), "error code");
	XCTAssertEqualObjects(errDict[@"message"], @"FLOOD_WAIT_5", "error message");
}

// ──────────────────────────────────────────────────────────────────────────────
#pragma mark - what one drained batch does to the main thread

enum { kFedMax = 64 };
static TGNativeEvent fedEvents[kFedMax];
static volatile int32_t fedCount, fedNext, freedCount, freedOnMain;

static int feedRecv(double timeout, TGNativeEvent *out_event) {
	(void)timeout;
	if (fedNext >= fedCount)
		return 0;
	*out_event = fedEvents[fedNext];
	OSAtomicIncrement32Barrier(&fedNext);
	return 1;
}

static void feedFree(TGNativeEvent *event) {
	(void)event;
	OSAtomicIncrement32Barrier(&freedCount);
	if ([NSThread isMainThread])
		OSAtomicIncrement32Barrier(&freedOnMain);
}

static void spinMain(NSTimeInterval seconds) {
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

/// TDLib hands these over in one go, through the real receive loop. The main
/// queue has not run yet when this returns.
static void feed(const TGNativeEvent *events, int32_t count) {
	TGTransport *transport = TGTransport.shared;
	memcpy(fedEvents, events, sizeof(TGNativeEvent) * (size_t)count);
	fedNext = freedCount = freedOnMain = 0;
	fedCount = count;
	[transport testSetNativeReceive:feedRecv running:YES available:NO];
	[NSThread detachNewThreadSelector:@selector(receiveLoop) toTarget:transport withObject:nil];
	while (fedNext < count)
		usleep(1000);
	[transport stopReceivingWithin:1.0];
}

/// 20 chats, and one read mark for each, as a busy account gets them.
static TGClient *clientWithReadMarks(TGNativeEvent *events, TGNative_updateChatReadInbox *marks, int32_t count) {
	TGClient *client = [TGClient shared];
	[client start];   // no libtdjson here: it only connects the transport to the client
	TGTransport.shared.onClosed = nil;
	[TGTransport.shared setTg_event_free:feedFree];
	[[TGUpdateRouter shared] reset];
	client.onArchiveChanged = nil;
	[client.chatsById removeAllObjects];
	for (int32_t i = 0; i < count; i++){
		client.chatsById[@(i + 1)] = [@{@"id" : @(i + 1), @"text" : @"hi", @"order" : @(100 + i),
				@"unread" : @0} mutableCopy];
		marks[i].chat_id = i + 1;
		marks[i].unread_count = 3;
		events[i].type_id = TG_TYPE_updateChatReadInbox;
		events[i].data = &marks[i];
	}
	return client;
}

// Each event rebuilt and re-sorted every chat: 64 times for one batch.
- (void)testNativeBatch_RebuildsTheChatListOnce {
	TGNativeEvent events[20] = {};
	static TGNative_updateChatReadInbox marks[20];
	TGClient *client = clientWithReadMarks(events, marks, 20);
	__block int rebuilt = 0;
	client.onChatsChanged = ^{ rebuilt++; };
	feed(events, 20);
	spinMain(0.3);
	client.onChatsChanged = nil;
	XCTAssertEqual(rebuilt, 1, "20 events, one rebuild");
	XCTAssertEqual((NSInteger)client.chats.count, (NSInteger)20);
	XCTAssertEqualObjects(client.chatsById[@7][@"unread"], @3);
	XCTAssertEqual(freedCount, 20, "TDLib's memory goes back");
}

// "Pause Updates on Scroll" held nothing: typed events went past the router.
- (void)testNativeBatch_WaitsWhileAListScrolls {
	TGNativeEvent events[21] = {};
	static TGNative_updateChatReadInbox marks[20];
	TGClient *client = clientWithReadMarks(events, marks, 20);
	TGNative_ok ok = {};
	events[20].type_id = TG_TYPE_ok;
	events[20].request_id = 9001;
	events[20].data = &ok;
	__block NSDictionary *answer = nil;
	[[TGTransport.shared valueForKey:@"nativeExtraById"] setObject:@"asked" forKey:@9001];
	TGTransport.shared.pendingRequests[@"asked"] = ^(NSDictionary *reply){ answer = reply; };

	__block int rebuilt = 0;
	client.onChatsChanged = ^{ rebuilt++; };
	[[TGUpdateRouter shared] setUpdatesHeld:YES];
	feed(events, 21);
	spinMain(0.3);
	XCTAssertEqualObjects(client.chatsById[@7][@"unread"], @0, "held");
	XCTAssertEqual(rebuilt, 0);
	XCTAssertEqualObjects(answer[@"@type"], @"ok", "an answer somebody waits for is not held");

	[[TGUpdateRouter shared] setUpdatesHeld:NO];
	spinMain(0.3);
	client.onChatsChanged = nil;
	XCTAssertEqualObjects(client.chatsById[@7][@"unread"], @3, "and nothing is lost");
	XCTAssertEqual(rebuilt, 1);
	XCTAssertEqual(freedCount, 21);
}

// A ringing or connecting call cannot wait for a finger to leave the list,
// and it finds everything that came before it already in place.
- (void)testNativeBatch_CallSignallingIsNotHeld {
	TGNativeEvent events[21] = {};
	static TGNative_updateChatReadInbox marks[20];
	TGClient *client = clientWithReadMarks(events, marks, 20);
	[[TGUpdateRouter shared] setUpdatesHeld:YES];
	feed(events, 20);
	spinMain(0.05);
	XCTAssertEqualObjects(client.chatsById[@7][@"unread"], @0);

	static TGNative_updateNewCallSignalingData signal;
	TGNativeEvent call = {};
	call.type_id = TG_TYPE_updateNewCallSignalingData;
	call.data = &signal;
	feed(&call, 1);
	spinMain(0.05);
	XCTAssertEqualObjects(client.chatsById[@7][@"unread"], @3, "older updates went first");
	XCTAssertEqual(freedCount, 21, "the held ones and the call");
	[[TGUpdateRouter shared] setUpdatesHeld:NO];
}

// The next account must not get the last one's updates, nor keep their memory.
- (void)testNativeBatch_AccountSwitchDropsWhatWasHeld {
	TGNativeEvent events[20] = {};
	static TGNative_updateChatReadInbox marks[20];
	TGClient *client = clientWithReadMarks(events, marks, 20);
	[[TGUpdateRouter shared] setUpdatesHeld:YES];
	feed(events, 20);
	@autoreleasepool {
		spinMain(0.05);
		[[TGAccountStore shared] resetStateForAccountSwitch];
	}
	XCTAssertEqual(freedCount, 20, "dropped, and freed");
	client.chatsById[@7] = [@{@"id" : @7, @"unread" : @0} mutableCopy];
	[[TGUpdateRouter shared] setUpdatesHeld:NO];
	XCTAssertEqualObjects(client.chatsById[@7][@"unread"], @0);
}

// Building a 120-sticker set's dictionaries is 7336 objects; on the main
// thread that was a dropped frame per answer.
- (void)testNativeBatch_AnswersAreReadOffTheMainThread {
	TGNativeEvent events[2] = {};
	static TGNative_updateChatReadInbox marks[1];
	clientWithReadMarks(events, marks, 0);
	TGNative_ok ok = {};
	events[0].type_id = TG_TYPE_ok;
	events[0].request_id = 9002;
	events[0].data = &ok;
	__block BOOL answered = NO;
	[[TGTransport.shared valueForKey:@"nativeExtraById"] setObject:@"asked" forKey:@9002];
	TGTransport.shared.pendingRequests[@"asked"] = ^(NSDictionary *reply){ answered = [NSThread isMainThread]; };
	static TGNative_updateNewChat fresh;
	fresh.chat.id = 501;
	fresh.chat.title = "New";
	events[1].type_id = TG_TYPE_updateNewChat;
	events[1].data = &fresh;
	feed(events, 2);
	spinMain(0.05);
	XCTAssertTrue(answered, "the answer itself arrives on main");
	XCTAssertEqualObjects([TGClient shared].chatsById[@501][@"title"], @"New");
	XCTAssertEqual(freedCount, 2);
	XCTAssertEqual(freedOnMain, 0, "both were read before main saw them");
}

@end
