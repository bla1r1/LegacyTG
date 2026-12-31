// TGClientAccountSlotsTests.m — several accounts on one device, one TDLib
// client at a time. These pin the slot arithmetic and the reset boundary so
// an account's data cannot bleed into another's.
//
// They run in the TGClientTests binary (tests/Makefile), which compiles the
// real TGClient and its categories. Each test works the two defaults keys the
// accounts category owns — TGAccountSlots and TGActiveAccountSlot — and puts
// whatever was there back afterwards, so the host's own preferences survive.
#import "TGTestRunner.h"
#import "TGSettingsPageModels.h"
#import "TGProfileStore.h"
#import "TGStickerStore.h"
#import "TGClient.h"
#import "TGClientInternal.h"
#import "TGStoreTestSupport.h"
#import "TGAccountStore.h"
#import "TGState.h"
#import "TGSendStore.h"
#import <objc/runtime.h>
#define TGROW_MODELS_ONLY
#import "TGAccountsViewController.h"

@interface TGClientAccountSlotsTests : XCTestCase @end

/// A shared client with the in-memory surfaces these tests read back emptied,
/// the way the other client suites start.
static TGClient *SlotsClient(void) {
	TGClient *c = TGClient.shared;
	[c.outbox removeAllObjects];
	[c.pendingRequests removeAllObjects];
	[c.chatsById removeAllObjects];
	[c.usersById removeAllObjects];
	c.me = @{@"id" : @(1001)};
	return c;
}

@implementation TGClientAccountSlotsTests {
	id _savedSlots;
	id _savedActive;
	id _savedCachedMe0;
	id _savedCachedMe1;
}

- (void)setUp {
	[super setUp];
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	_savedSlots = [d objectForKey:@"TGAccountSlots"];
	_savedActive = [d objectForKey:@"TGActiveAccountSlot"];
	_savedCachedMe0 = [d objectForKey:@"TGCachedMe"];
	_savedCachedMe1 = [d objectForKey:@"TGCachedMe-1"];
	[d removeObjectForKey:@"TGAccountSlots"];
	[d removeObjectForKey:@"TGActiveAccountSlot"];
	[d removeObjectForKey:@"TGCachedMe"];
	[d removeObjectForKey:@"TGCachedMe-1"];
}

- (void)tearDown {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	if (_savedSlots)
		[d setObject:_savedSlots forKey:@"TGAccountSlots"];
	else
		[d removeObjectForKey:@"TGAccountSlots"];
	if (_savedActive)
		[d setObject:_savedActive forKey:@"TGActiveAccountSlot"];
	else
		[d removeObjectForKey:@"TGActiveAccountSlot"];
	if (_savedCachedMe0)
		[d setObject:_savedCachedMe0 forKey:@"TGCachedMe"];
	else
		[d removeObjectForKey:@"TGCachedMe"];
	if (_savedCachedMe1)
		[d setObject:_savedCachedMe1 forKey:@"TGCachedMe-1"];
	else
		[d removeObjectForKey:@"TGCachedMe-1"];
	[super tearDown];
}

// ─── database directory ──────────────────────────────────────────────────────

- (void)testDatabaseDirectory_Slot0KeepsTdlibAndSlot2GetsSuffix {
	// Slot 0 keeps the pre-accounts path so an existing install's database
	// is still found; slot N > 0 gets its own directory.
	XCTAssertEqualObjects(TGAccountDatabaseDirectory(@"Documents", 0),
			@"Documents/tdlib");
	XCTAssertEqualObjects(TGAccountDatabaseDirectory(@"Documents", 2),
			@"Documents/tdlib-2");
}

/// Installed to /Applications the app shares /var/mobile/Library with the
/// system, whose account database is Library/Accounts. The session must not
/// land there, and that directory must stay in the backup.
- (void)testDataRoot_LeavesTheSystemAccountsDirectoryAlone {
	NSFileManager *fm = [NSFileManager defaultManager];
	NSString *library = [NSTemporaryDirectory() stringByAppendingPathComponent:
			[NSString stringWithFormat:@"tg-root-%u/Library", arc4random()]];
	NSString *system = [library stringByAppendingPathComponent:@"Accounts"];
	[fm createDirectoryAtPath:system withIntermediateDirectories:YES attributes:nil error:nil];

	NSString *root = TGAccountDataRootInLibrary(library);

	XCTAssertEqualObjects(root, [library stringByAppendingPathComponent:@"LegacyTG"]);
	BOOL isDirectory = NO;
	XCTAssertTrue([fm fileExistsAtPath:root isDirectory:&isDirectory] && isDirectory);
	NSNumber *excluded = nil;
	[[NSURL fileURLWithPath:system isDirectory:YES] getResourceValue:&excluded
			forKey:NSURLIsExcludedFromBackupKey error:nil];
	XCTAssertFalse(excluded.boolValue);
	[[NSURL fileURLWithPath:root isDirectory:YES] getResourceValue:&excluded
			forKey:NSURLIsExcludedFromBackupKey error:nil];
	XCTAssertTrue(excluded.boolValue);
	[fm removeItemAtPath:[library stringByDeletingLastPathComponent] error:nil];
}

/// The database held the session in Documents, which iTunes and iCloud back
/// up. It is moved once; a move that cannot happen keeps the old place, and a
/// database already at the new place is not replaced.
- (void)testDatabaseDirectory_MovesOutOfDocumentsOnce {
	NSFileManager *fm = [NSFileManager defaultManager];
	NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:
			[NSString stringWithFormat:@"tg-move-%u", arc4random()]];
	NSString *oldDir = [tmp stringByAppendingPathComponent:@"Documents/tdlib"];
	NSString *newRoot = [tmp stringByAppendingPathComponent:@"Library/LegacyTG"];
	NSString *newDir = [newRoot stringByAppendingPathComponent:@"tdlib"];
	[fm createDirectoryAtPath:oldDir withIntermediateDirectories:YES attributes:nil error:nil];
	[fm createDirectoryAtPath:newRoot withIntermediateDirectories:YES attributes:nil error:nil];
	[@"old" writeToFile:[oldDir stringByAppendingPathComponent:@"td.binlog"]
			 atomically:YES encoding:NSUTF8StringEncoding error:nil];

	XCTAssertEqualObjects(TGAccountMoveDatabase(oldDir, newDir), newDir);
	XCTAssertFalse([fm fileExistsAtPath:oldDir]);
	XCTAssertEqualObjects([NSString stringWithContentsOfFile:
			[newDir stringByAppendingPathComponent:@"td.binlog"]
			encoding:NSUTF8StringEncoding error:nil], @"old");

	// A fresh install has nothing to move and opens the new place.
	XCTAssertEqualObjects(TGAccountMoveDatabase(oldDir, newDir), newDir);

	// An old build ran again and made Documents/tdlib: the new one is kept.
	[fm createDirectoryAtPath:oldDir withIntermediateDirectories:YES attributes:nil error:nil];
	[@"stale" writeToFile:[oldDir stringByAppendingPathComponent:@"td.binlog"]
			   atomically:YES encoding:NSUTF8StringEncoding error:nil];
	XCTAssertEqualObjects(TGAccountMoveDatabase(oldDir, newDir), newDir);
	XCTAssertEqualObjects([NSString stringWithContentsOfFile:
			[newDir stringByAppendingPathComponent:@"td.binlog"]
			encoding:NSUTF8StringEncoding error:nil], @"old");

	// No parent for the destination: the move fails and the old place is used.
	NSString *nowhere = [tmp stringByAppendingPathComponent:@"missing/parent/tdlib"];
	XCTAssertEqualObjects(TGAccountMoveDatabase(oldDir, nowhere), oldDir);
	XCTAssertTrue([fm fileExistsAtPath:oldDir]);

	[fm removeItemAtPath:tmp error:nil];
}

/// A cache added to TGState and not to its reset is one account's data shown
/// under the next. Every declared property is filled, then reset must leave
/// each one nil or empty - whatever is added later included.
- (void)testStateReset_LeavesNoPropertyBehind {
	TGState *state = [TGState shared];
	unsigned int count = 0;
	objc_property_t *properties = class_copyPropertyList([TGState class], &count);
	XCTAssertGreaterThan(count, (unsigned int)20);
	NSMutableArray *names = [NSMutableArray array];
	for (unsigned int i = 0; i < count; i++){
		NSString *name = @(property_getName(properties[i]));
		NSString *attributes = @(property_getAttributes(properties[i]));
		[names addObject:name];
		if (![attributes hasPrefix:@"T@"]){
			[state setValue:@(1) forKey:name];
			continue;
		}
		id value = [state valueForKey:name];
		if ([attributes rangeOfString:@"Mutable"].location != NSNotFound ||
			[attributes rangeOfString:@"LruCache"].location != NSNotFound){
			XCTAssertNotNil(value);
			if ([value isKindOfClass:NSMutableArray.class])
				[value addObject:@(1)];
			else
				[value setObject:@(1) forKey:@(1)];
		} else if ([attributes rangeOfString:@"NSArray"].location != NSNotFound){
			[state setValue:@[@(1)] forKey:name];
		} else {
			[state setValue:@{@"id" : @(1)} forKey:name];
		}
	}
	free(properties);

	[state reset];

	for (NSString *name in names){
		id value = [state valueForKey:name];
		XCTAssertTrue(value == nil || ([value isKindOfClass:NSNumber.class]
				? [value integerValue] == 0 : [value count] == 0));
	}
}

// ─── addAccount ──────────────────────────────────────────────────────────────

- (void)testAddAccount_NeverReturnsTheActiveSlot {
	[[NSUserDefaults standardUserDefaults] setInteger:0 forKey:@"TGActiveAccountSlot"];
	// An install that signed out of slot 0 leaves an empty list; the active
	// slot still counts as taken, so the new account lands in slot 1.
	NSInteger slot = [TGAccountStore addAccount];
	XCTAssertEqual(slot, 1);

	// The active slot was not in the list, so addAccount recorded it too.
	NSArray *slots = [TGAccountStore accountSlots];
	BOOL has0 = NO, has1 = NO;
	for (NSDictionary *entry in slots){
		NSInteger s = [entry[@"slot"] integerValue];
		if (s == 0) has0 = YES;
		if (s == 1) has1 = YES;
	}
	XCTAssertTrue(has0);
	XCTAssertTrue(has1);
}

- (void)testAddAccount_ReturnsMinusOneWhenAllFourAreTaken {
	[[NSUserDefaults standardUserDefaults] setInteger:0 forKey:@"TGActiveAccountSlot"];
	[[NSUserDefaults standardUserDefaults] setObject:@[
		@{@"slot" : @0}, @{@"slot" : @1}, @{@"slot" : @2}, @{@"slot" : @3},
	] forKey:@"TGAccountSlots"];
	XCTAssertEqual([TGAccountStore addAccount], (NSInteger)-1);
}

// ─── recordActiveAccountFromMe ───────────────────────────────────────────────

- (void)testRecordActiveAccountFromMe_UpdatesOnlyTheActiveSlotRow {
	[[NSUserDefaults standardUserDefaults] setInteger:1 forKey:@"TGActiveAccountSlot"];
	[[NSUserDefaults standardUserDefaults] setObject:@[
		@{@"slot" : @0, @"title" : @"Old0", @"phone" : @"+0"},
		@{@"slot" : @1, @"title" : @"", @"phone" : @""},
		@{@"slot" : @2, @"title" : @"Old2", @"phone" : @"+2"},
	] forKey:@"TGAccountSlots"];

	TGClient *c = SlotsClient();
	[c recordActiveAccountFromMe:
			@{@"first_name" : @"Alice", @"username" : @"alice", @"phone" : @"+100"}];

	NSArray *slots = [TGAccountStore accountSlots];
	for (NSDictionary *entry in slots){
		NSInteger s = [entry[@"slot"] integerValue];
		if (s == 0){
			XCTAssertEqualObjects(entry[@"title"], @"Old0");
			XCTAssertEqualObjects(entry[@"phone"], @"+0");
		} else if (s == 1){
			XCTAssertEqualObjects(entry[@"title"], @"Alice");
			XCTAssertEqualObjects(entry[@"phone"], @"+100");
		} else if (s == 2){
			XCTAssertEqualObjects(entry[@"title"], @"Old2");
			XCTAssertEqualObjects(entry[@"phone"], @"+2");
		}
	}
}

static NSUInteger sDefaultsWrites;

/// Telegram names the account at every launch. The same name again is not
/// written: the write was 50 ms of the main thread on an iPod touch 4.
- (void)testRecordActiveAccountFromMe_WritesOnlyWhatChanged {
	TGClient *c = SlotsClient();
	NSDictionary *me = @{@"id" : @42, @"first_name" : @"Alice", @"username" : @"alice", @"phone" : @"+100"};
	[c recordActiveAccountFromMe:me];

	Method m = class_getInstanceMethod(NSUserDefaults.class, @selector(synchronize));
	IMP real = method_getImplementation(m);
	sDefaultsWrites = 0;
	method_setImplementation(m, imp_implementationWithBlock(^BOOL(id defaults){
		sDefaultsWrites++;
		return ((BOOL (*)(id, SEL))real)(defaults, @selector(synchronize));
	}));
	[c recordActiveAccountFromMe:me];
	NSUInteger again = sDefaultsWrites;
	[c recordActiveAccountFromMe:@{@"id" : @42, @"first_name" : @"Alicia", @"username" : @"alice", @"phone" : @"+100"}];
	NSUInteger renamed = sDefaultsWrites;
	method_setImplementation(m, real);

	XCTAssertEqual(again, (NSUInteger)0);
	XCTAssertTrue(renamed > 0);
	NSInteger active = [TGClient activeAccountSlot];
	for (NSDictionary *entry in [TGAccountStore accountSlots])
		if ([entry[@"slot"] integerValue] == active)
			XCTAssertEqualObjects(entry[@"title"], @"Alicia");
}

// ─── resetStateForAccountSwitch ──────────────────────────────────────────────

- (void)testResetStateForAccountSwitch_EmptiesChatsUsersAndMe {
	TGClient *c = SlotsClient();
	c.chatsById[@1] = [@{@"title" : @"one"} mutableCopy];
	c.chatsById[@2] = [@{@"title" : @"two"} mutableCopy];
	c.usersById[@1] = @"User One";
	c.usersById[@2] = @"User Two";

	[[TGAccountStore shared] resetStateForAccountSwitch];

	XCTAssertNil(c.me);
	XCTAssertEqual(c.chatsById.count, (NSUInteger)0);
	XCTAssertEqual(c.usersById.count, (NSUInteger)0);
}

/// A note still uploading when the account changed was told it failed: the
/// chat that sent it, kept alive by that block, rebuilt its rows on the
/// emptied state and raised "not sent" over a screen leaving the window.
/// TDLib keeps the send in the old account's database and finishes it when
/// that account is back, so the switch drops the waiter without an answer,
/// and the send states of the old account go with it.
- (void)testResetStateForAccountSwitch_DropsSendWaitersWithoutFailingThem {
	TGClient *c = SlotsClient();
	__block NSInteger answers = 0;
	c.noteSendWaiters[@(900)] = [@{@"fileId" : @1, @"fraction" : @0,
			@"completion" : [^(BOOL sent){ (void)sent; answers++; } copy]} mutableCopy];
	[[TGSendStore shared] markSendingMessageId:900 chatId:5];

	[[TGAccountStore shared] resetStateForAccountSwitch];

	XCTAssertEqual(answers, (NSInteger)0);
	XCTAssertEqual(c.noteSendWaiters.count, (NSUInteger)0);
	XCTAssertEqual([[TGSendStore shared] stateForMessageId:900 inChat:5], TGSendStateUnknown);
}

// ─── cachedMe ────────────────────────────────────────────────────────────────

- (void)testCachedMe_RestoresPerSlotAndClearsOnLogout {
	TGClient *c = SlotsClient();
	c.me = nil;
	[[NSUserDefaults standardUserDefaults] setInteger:1 forKey:@"TGActiveAccountSlot"];

	[c recordActiveAccountFromMe:@{
		@"id" : @42, @"first_name" : @"Bob", @"last_name" : @"Smith",
		@"username" : @"bob", @"phone" : @"15550001"
	}];

	c.me = nil;
	[c restoreCachedMe];
	XCTAssertEqual([c.me[@"id"] longLongValue], 42LL);
	XCTAssertEqualObjects(c.me[@"first_name"], @"Bob");
	XCTAssertEqualObjects(c.me[@"username"], @"bob");

	// Slot 0 has no cached me and must not read slot 1's cache.
	c.me = nil;
	[[NSUserDefaults standardUserDefaults] setInteger:0 forKey:@"TGActiveAccountSlot"];
	[c restoreCachedMe];
	XCTAssertNil(c.me);

	// Switching back to slot 1 and clearing removes its cached me.
	[[NSUserDefaults standardUserDefaults] setInteger:1 forKey:@"TGActiveAccountSlot"];
	[c restoreCachedMe];
	XCTAssertEqual([c.me[@"id"] longLongValue], 42LL);
	[c clearCachedMe];
	XCTAssertNil(c.me);
	[c restoreCachedMe];
	XCTAssertNil(c.me);
}

- (void)testGetMe_PostsMeChangedNotification {
	TGClient *c = SlotsClient();
	c.me = nil;
	__block BOOL notified = NO;
	id token = [[NSNotificationCenter defaultCenter]
			addObserverForName:TGAccountMeChangedNotification
						object:c
						 queue:nil
					usingBlock:^(NSNotification *note){
		(void)note;
		notified = YES;
	}];

	[c handleUpdate:@{
		@"@type" : @"user",
		@"id" : @777,
		@"first_name" : @"Eve",
		@"phone_number" : @"15559999",
	}];

	[[NSNotificationCenter defaultCenter] removeObserver:token];
	XCTAssertTrue(notified);
	XCTAssertEqual([c.me[@"id"] longLongValue], 777LL);
}

// ─── switcher: avatar, Premium, unread, limit, log out ──────────────────────

/// Official allows a fourth account only with Premium, a check Telegram's
/// server does not make; the fourth slot is everyone's.
- (void)testSlotLimit_FourWithoutPremium {
	[[NSUserDefaults standardUserDefaults] setInteger:0 forKey:@"TGActiveAccountSlot"];
	[[NSUserDefaults standardUserDefaults] setObject:@[
		@{@"slot" : @0}, @{@"slot" : @1}, @{@"slot" : @2},
	] forKey:@"TGAccountSlots"];
	XCTAssertEqualObjects(TGAccountRowTitles([TGAccountStore accountSlots], 3),
			(@[@"Account", @"Account", @"Account"]));
	XCTAssertEqual([TGAccountStore accountSlotLimit], (NSInteger)4);
	XCTAssertEqual([TGAccountStore addAccount], (NSInteger)3);
	XCTAssertEqual([TGAccountStore addAccount], (NSInteger)-1);
}

/// The switcher was names only: getMe now leaves the avatar path, Premium and
/// the user id in the slot, and the unread total is kept per slot.
- (void)testGetMe_RecordsAvatarPremiumAndUnread {
	TGClient *c = SlotsClient();
	[[NSUserDefaults standardUserDefaults] setInteger:1 forKey:@"TGActiveAccountSlot"];
	[[NSUserDefaults standardUserDefaults] removeObjectForKey:@"TGAccountUnread-1"];
	[c handleUpdate:@{
		@"@type" : @"user", @"id" : @555, @"first_name" : @"Ann",
		@"phone_number" : @"15550005", @"is_premium" : @YES,
		@"profile_photo" : @{@"small" : @{@"local" : @{
			@"path" : @"/tmp/ann.jpg", @"is_downloading_completed" : @YES}}},
	}];
	[c recordActiveAccountUnreadCount:7];

	NSDictionary *slot = [TGAccountStore accountSlots].firstObject;
	XCTAssertEqual([slot[@"slot"] integerValue], (NSInteger)1);
	XCTAssertEqualObjects(slot[@"photo"], @"/tmp/ann.jpg");
	XCTAssertEqualObjects(slot[@"premium"], @YES);
	XCTAssertEqual([slot[@"userId"] longLongValue], 555LL);
	XCTAssertEqual([slot[@"unread"] integerValue], (NSInteger)7);
	// me keeps its old shape.
	XCTAssertNil(c.me[@"photo_path"]);

	// A later getMe before the picture is downloaded keeps the stored path.
	[c handleUpdate:@{@"@type" : @"user", @"id" : @555, @"first_name" : @"Ann",
			@"phone_number" : @"15550005"}];
	XCTAssertEqualObjects([TGAccountStore accountSlots].firstObject[@"photo"], @"/tmp/ann.jpg");
	[[NSUserDefaults standardUserDefaults] removeObjectForKey:@"TGAccountUnread-1"];
}

/// The own record had no is_premium, so a subscriber was a free account to
/// every screen: no Emoji Status, no Telegram Business, custom emoji refused.
- (void)testOwnPremium_ReachesTheScreensAndFollowsAChange {
	TGClient *c = SlotsClient();
	[[NSUserDefaults standardUserDefaults] setInteger:1 forKey:@"TGActiveAccountSlot"];
	NSMutableDictionary *user = [@{@"@type" : @"user", @"id" : @556, @"first_name" : @"Ann",
			@"phone_number" : @"15550006", @"is_premium" : @YES} mutableCopy];
	[c handleUpdate:user];
	XCTAssertTrue([[TGStickerStore shared] accountHasPremium]);
	XCTAssertTrue(TGSettingsShowsEmojiStatusRow([TGProfileStore shared].me));

	// The cached record stands in until getMe answers at the next launch.
	c.me = nil;
	[c restoreCachedMe];
	XCTAssertTrue([[TGStickerStore shared] accountHasPremium]);

	// It ran out, then was bought again: nothing else about the user differs.
	[c handleUpdate:@{@"@type" : @"updateUser", @"user" : [user copy]}];
	__block int posted = 0;
	id token = [[NSNotificationCenter defaultCenter]
			addObserverForName:TGAccountMeChangedNotification object:c queue:nil
					usingBlock:^(NSNotification *note){ posted++; }];
	for (NSNumber *premium in @[@NO, @YES]){
		user[@"is_premium"] = premium;
		[c handleUpdate:@{@"@type" : @"updateUser", @"user" : [user copy]}];
		XCTAssertEqual([[TGStickerStore shared] accountHasPremium], premium.boolValue);
	}
	XCTAssertEqual(posted, 2);
	[[NSNotificationCenter defaultCenter] removeObserver:token];
	[c clearCachedMe];
}

/// After logOut closes the client, the slot leaves the list and the next
/// account becomes the active one instead of the login screen.
- (void)testSignOut_DropsSlotAndMovesToNextAccount {
	[[NSUserDefaults standardUserDefaults] setInteger:1 forKey:@"TGActiveAccountSlot"];
	[[NSUserDefaults standardUserDefaults] setObject:@[
		@{@"slot" : @0, @"title" : @"Zero"}, @{@"slot" : @1, @"title" : @"One"},
	] forKey:@"TGAccountSlots"];
	[[TGAccountStore shared] accountDidSignOut];
	XCTAssertEqualObjects(TGAccountRowTitles([TGAccountStore accountSlots], 3),
			(@[@"Zero", @"Add Account"]));
	XCTAssertEqual([TGAccountStore activeAccountSlot], (NSInteger)0);

	// The last account stays where it is: there is nowhere to move.
	[[TGAccountStore shared] accountDidSignOut];
	XCTAssertEqual([TGAccountStore accountSlots].count, (NSUInteger)0);
	XCTAssertEqual([TGAccountStore activeAccountSlot], (NSInteger)0);
}

/// Log Out on an account that is not running waits for it to be signed in.
- (void)testPendingLogOut_OnlySettlesOnItsOwnSlot {
	[[NSUserDefaults standardUserDefaults] setInteger:0 forKey:@"TGActiveAccountSlot"];
	[[NSUserDefaults standardUserDefaults] setInteger:2 forKey:@"TGPendingLogOutSlot"];
	XCTAssertFalse([[TGAccountStore shared] settlePendingLogOutSignedIn:YES]);
	[[NSUserDefaults standardUserDefaults] setInteger:1 forKey:@"TGActiveAccountSlot"];
	SlotsClient();
	XCTAssertTrue([[TGAccountStore shared] settlePendingLogOutSignedIn:YES]);
	XCTAssertFalse([[TGAccountStore shared] settlePendingLogOutSignedIn:YES]);
	[[NSUserDefaults standardUserDefaults] removeObjectForKey:@"TGPendingLogOutSlot"];
}

@end
