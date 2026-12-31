//
// TGClient+Accounts.m
//
#import "TGClient+Accounts.h"
#import "TGClientInternal.h"
#import "TGTransport.h"
#import "TGOptions.h"

NSString *const TGAccountDidSwitchNotification = @"TGAccountDidSwitchNotification";

/// The defaults key the slot list is stored under.
static NSString *const TGAccountSlotsKey = @"TGAccountSlots";
/// The defaults key the active slot is stored under. Absent reads as 0, which
/// is the pre-accounts session an existing install already has.
static NSString *const TGActiveAccountSlotKey = @"TGActiveAccountSlot";
/// The highest slot count any account list can reach: four, with Premium.
static const NSInteger TGAccountSlotMax = 4;

/// The private setter TGClient+Auth owns; resetting an account clears the
/// push identity the old account registered.
@interface TGClient (AuthPrivate)
- (void)setPushReceiverId:(int64_t)receiverId;
@end

/// The per-slot defaults key of the last unread total the account reported.
/// Only the active slot runs TDLib, so the others show what they had.
static NSString *const TGAccountUnreadKey = @"TGAccountUnread";

/// The defaults are a file, and writing it held main for 50 ms at every launch
/// of an iPod touch 4: Telegram mostly names the account already stored.
static void TGStoreIfChanged(id value, NSString *key) {
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	if ([[defaults objectForKey:key] isEqual:value])
		return;
	[defaults setObject:value forKey:key];
	[defaults synchronize];
}

static void TGStoreAccountSlots(NSArray *slots) {
	TGStoreIfChanged(slots, TGAccountSlotsKey);
}

NSString *TGAccountDatabaseDirectory(NSString *documents, NSInteger slot) {
	if (slot <= 0)
		return [documents stringByAppendingPathComponent:@"tdlib"];
	return [documents stringByAppendingPathComponent:
			[NSString stringWithFormat:@"tdlib-%ld", (long)slot]];
}

/// Every file under the data root is locked until the phone is first
/// unlocked after a boot: databases, the binlog, downloaded media, secret
/// chat files. iOS 7 gives new files their directory's class; iOS 6 does not,
/// so the walk runs on every launch, off the main thread, and touches only
/// files that are not in the class yet.
static void TGAccountProtectData(NSString *root) {
#if TARGET_OS_IPHONE
	NSString *const protection = NSFileProtectionCompleteUntilFirstUserAuthentication;
	NSDictionary *attributes = @{NSFileProtectionKey : protection};
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0), ^{
		NSFileManager *fm = [NSFileManager new];
		NSUInteger changed = 0, failed = 0;
		[fm setAttributes:attributes ofItemAtPath:root error:NULL];
		NSDirectoryEnumerator *walk = [fm enumeratorAtPath:root];
		for (NSString *relative in walk){
			@autoreleasepool {
				if ([walk.fileAttributes[NSFileProtectionKey] isEqualToString:protection])
					continue;
				NSString *path = [root stringByAppendingPathComponent:relative];
				if ([fm setAttributes:attributes ofItemAtPath:path error:NULL])
					changed++;
				else
					failed++;
			}
		}
		if (changed || failed)
			NSLog(@"TGClient: data protection set on %lu files, %lu refused",
					(unsigned long)changed, (unsigned long)failed);
	});
#endif
}

NSString *TGAccountDataRootInLibrary(NSString *library) {
	if (!library.length)
		return nil;
	// Not `Library/Accounts`: installed to /Applications the app has no
	// container, Library is /var/mobile/Library, and that name is the
	// system's own account database (Accounts3.sqlite). The backup flag
	// below would have taken it out of the device backup.
	NSString *path = [library stringByAppendingPathComponent:@"LegacyTG"];
	NSError *error = nil;
	if (![[NSFileManager defaultManager] createDirectoryAtPath:path
			withIntermediateDirectories:YES attributes:nil error:&error]){
		NSLog(@"TGClient: cannot create %@: %@", path, error);
		return nil;
	}
	// The flag is inherited by everything inside: one call covers every
	// slot's database and its files directory.
	if (![[NSURL fileURLWithPath:path isDirectory:YES] setResourceValue:@YES
			forKey:NSURLIsExcludedFromBackupKey error:&error])
		NSLog(@"TGClient: cannot exclude %@ from backup: %@", path, error);
	TGAccountProtectData(path);
	return path;
}

NSString *TGAccountDataRoot(void) {
	static NSString *root = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		root = TGAccountDataRootInLibrary([NSSearchPathForDirectoriesInDomains(
				NSLibraryDirectory, NSUserDomainMask, YES) firstObject]);
	});
	return root;
}

NSString *TGAccountMoveDatabase(NSString *oldDirectory, NSString *newDirectory) {
	if (!newDirectory.length)
		return oldDirectory;
	NSFileManager *fm = [NSFileManager defaultManager];
	if (!oldDirectory.length || ![fm fileExistsAtPath:oldDirectory])
		return newDirectory;
	// Both exist only after a downgrade and a second upgrade. The new place
	// wins and the old copy is left alone: which one is fresher cannot be
	// told from here, and deleting a session is not this function's call.
	if ([fm fileExistsAtPath:newDirectory])
		return newDirectory;
	// Same volume, so this is a rename: all of it moves or none of it does.
	NSError *error = nil;
	if (![fm moveItemAtPath:oldDirectory toPath:newDirectory error:&error]){
		NSLog(@"TGClient: database stays at %@: %@", oldDirectory, error);
		return oldDirectory;
	}
	return newDirectory;
}

NSString *TGAccountResolvedDatabaseDirectory(NSInteger slot) {
	NSString *documents = [NSSearchPathForDirectoriesInDomains(
			NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
	NSString *old = TGAccountDatabaseDirectory(documents, slot);
	NSString *root = TGAccountDataRoot();
	if (!root)
		return old;
	return TGAccountMoveDatabase(old, TGAccountDatabaseDirectory(root, slot));
}

NSString *TGAccountDefaultsKey(NSString *base) {
	NSInteger slot = [TGClient activeAccountSlot];
	if (slot <= 0)
		return base;
	return [base stringByAppendingFormat:@"-%ld", (long)slot];
}

@implementation TGClient (Accounts)

+ (NSInteger)activeAccountSlot {
	NSInteger slot = [[NSUserDefaults standardUserDefaults]
			integerForKey:TGActiveAccountSlotKey];
	if (slot < 0 || slot >= TGAccountSlotMax)
		return 0;
	return slot;
}

+ (NSArray *)accountSlots {
	NSArray *raw = [[NSUserDefaults standardUserDefaults]
			arrayForKey:TGAccountSlotsKey];
	if (![raw isKindOfClass:NSArray.class])
		return @[];
	NSMutableArray *out = [NSMutableArray arrayWithCapacity:raw.count];
	for (id entry in raw){
		if (![entry isKindOfClass:NSDictionary.class])
			continue;
		NSNumber *slot = entry[@"slot"];
		if (![slot isKindOfClass:NSNumber.class])
			continue;
		NSString *title = [entry[@"title"] isKindOfClass:NSString.class]
				? entry[@"title"] : @"";
		NSString *phone = [entry[@"phone"] isKindOfClass:NSString.class]
				? entry[@"phone"] : @"";
		NSString *photo = [entry[@"photo"] isKindOfClass:NSString.class]
				? entry[@"photo"] : @"";
		NSNumber *userId = [entry[@"userId"] isKindOfClass:NSNumber.class]
				? entry[@"userId"] : @0;
		NSString *unreadKey = slot.integerValue <= 0 ? TGAccountUnreadKey
				: [NSString stringWithFormat:@"%@-%ld", TGAccountUnreadKey, (long)slot.integerValue];
		[out addObject:@{@"slot" : slot, @"title" : title, @"phone" : phone,
				@"photo" : photo, @"userId" : userId,
				@"premium" : @([entry[@"premium"] boolValue]),
				@"unread" : @([[NSUserDefaults standardUserDefaults] integerForKey:unreadKey])}];
	}
	return out;
}

NSInteger TGAccountSlotLimit(void) {
	return 4;
}

- (void)recordActiveAccountUnreadCount:(NSInteger)count {
	// Once per change: the update repeats the same total often.
	NSString *key = TGAccountDefaultsKey(TGAccountUnreadKey);
	if ([[NSUserDefaults standardUserDefaults] integerForKey:key] != count)
		[[NSUserDefaults standardUserDefaults] setInteger:count forKey:key];
}

- (void)forgetActiveAccountSlot {
	NSInteger slot = [TGClient activeAccountSlot];
	NSMutableArray *slots = [NSMutableArray array];
	for (NSDictionary *entry in [TGClient accountSlots])
		if ([entry[@"slot"] integerValue] != slot)
			[slots addObject:@{@"slot" : entry[@"slot"], @"title" : entry[@"title"],
					@"phone" : entry[@"phone"], @"photo" : entry[@"photo"],
					@"userId" : entry[@"userId"], @"premium" : entry[@"premium"]}];
	TGStoreAccountSlots(slots);
	[[NSUserDefaults standardUserDefaults] removeObjectForKey:TGAccountDefaultsKey(TGAccountUnreadKey)];
}

- (void)recordActiveAccountFromMe:(NSDictionary *)me {
	if (![me isKindOfClass:NSDictionary.class])
		return;
	NSInteger slot = [TGClient activeAccountSlot];
	NSString *firstName = [me[@"first_name"] isKindOfClass:NSString.class]
			? me[@"first_name"] : @"";
	NSString *username = [me[@"username"] isKindOfClass:NSString.class]
			? me[@"username"] : @"";
	NSString *phone = [me[@"phone"] isKindOfClass:NSString.class]
			? me[@"phone"] : @"";
	// The name the switcher shows, falling back to what the record carries
	// while Telegram has not sent a name yet.
	NSString *title = firstName.length ? firstName
			: (username.length ? username : phone);

	// The avatar is a file in this slot's own TDLib directory, which stays on
	// disk while the account is switched away; a path not yet downloaded
	// keeps the one stored before.
	NSString *photo = [me[@"photo_path"] isKindOfClass:NSString.class]
			? me[@"photo_path"] : @"";
	BOOL premium = [me[@"is_premium"] boolValue];
	NSNumber *userIdValue = @([me[@"id"] longLongValue]);

	NSArray *existing = [TGClient accountSlots];
	NSMutableArray *slots = [NSMutableArray arrayWithCapacity:existing.count + 1];
	BOOL found = NO;
	for (NSDictionary *entry in existing){
		NSMutableDictionary *row = [entry mutableCopy];
		[row removeObjectForKey:@"unread"];
		if ([row[@"slot"] integerValue] == slot){
			row[@"title"] = title ?: @"";
			row[@"phone"] = phone ?: @"";
			row[@"premium"] = @(premium);
			row[@"userId"] = userIdValue;
			if (photo.length)
				row[@"photo"] = photo;
			found = YES;
		}
		[slots addObject:row];
	}
	if (!found)
		[slots addObject:@{@"slot" : @(slot), @"title" : title ?: @"",
						   @"phone" : phone ?: @"", @"photo" : photo,
						   @"userId" : userIdValue, @"premium" : @(premium)}];
	TGStoreAccountSlots(slots);

	int64_t userId = [me[@"id"] longLongValue];
	if (userId != 0){
		NSString *lastName = [me[@"last_name"] isKindOfClass:NSString.class]
				? me[@"last_name"] : @"";
		NSDictionary *cached = @{
			@"id"         : @(userId),
			@"first_name" : firstName,
			@"last_name"  : lastName,
			@"username"   : username,
			@"phone"      : phone,
			@"is_premium" : @(premium),
		};
		TGStoreIfChanged(cached, TGAccountDefaultsKey(@"TGCachedMe"));
	}
}

- (void)restoreCachedMe {
	if ([self.me[@"id"] longLongValue] != 0)
		return;
	NSDictionary *cached = [[NSUserDefaults standardUserDefaults]
			dictionaryForKey:TGAccountDefaultsKey(@"TGCachedMe")];
	if ([cached isKindOfClass:NSDictionary.class] && [cached[@"id"] longLongValue] != 0)
		self.me = cached;
}

- (void)clearCachedMe {
	[[NSUserDefaults standardUserDefaults] removeObjectForKey:TGAccountDefaultsKey(@"TGCachedMe")];
	[[NSUserDefaults standardUserDefaults] synchronize];
	self.me = nil;
}

@end
