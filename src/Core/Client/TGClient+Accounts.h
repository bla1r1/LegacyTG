//
// TGClient+Accounts.h - several accounts on one device, one TDLib client at a
// time. Each account owns a slot whose TDLib database lives in its own
// directory, so nothing one account holds is ever read from or written to
// another's. Only the active account runs, so a second account costs disk,
// not memory.
//
#import "TGClient+Base.h"

/// The TDLib database directory for `slot`, under `documents`. Slot 0 keeps
/// the pre-accounts path `Documents/tdlib`; slot N > 0 is `Documents/tdlib-N`.
/// A plain C function so the sendTdlibParameters half of TGClient.m can build
/// the path without routing through the category.
FOUNDATION_EXPORT NSString *TGAccountDatabaseDirectory(NSString *documents, NSInteger slot);

/// Where the databases live now: `Library/LegacyTG`, created on first use and
/// marked NSURLIsExcludedFromBackupKey. `Documents` goes into every iTunes
/// and iCloud backup, and td.binlog holds the session's auth key. nil when
/// the directory cannot be made.
FOUNDATION_EXPORT NSString *TGAccountDataRoot(void);
/// The same for a given Library directory; the directory is the app's own,
/// never one the system keeps there.
FOUNDATION_EXPORT NSString *TGAccountDataRootInLibrary(NSString *library);

/// Moves a database an older build left at `oldDirectory` to `newDirectory`.
/// Returns the directory to open: the new one, or the old one when the move
/// failed, so a bad move never shows a signed-in user the login screen. A
/// database already at the new place is never overwritten.
FOUNDATION_EXPORT NSString *TGAccountMoveDatabase(NSString *oldDirectory, NSString *newDirectory);

/// The directory TDLib opens for `slot`, after moving it out of Documents if
/// it was still there. Call before setTdlibParameters, never while a client
/// has the database open.
FOUNDATION_EXPORT NSString *TGAccountResolvedDatabaseDirectory(NSInteger slot);

/// A per-account NSUserDefaults key: `base` for slot 0 (an update keeps the
/// name it always had) and `base-N` for slot N > 0, so one account's saved
/// value is never read as another's. Device-wide prefs (theme, ghost mode,
/// power saving, language) do not go through here.
FOUNDATION_EXPORT NSString *TGAccountDefaultsKey(NSString *base);

/// How many accounts the list may hold: four for everyone. Official stops a
/// free account at three (maximumNumberOfAccounts), but only in the client;
/// Telegram does not check it, and a limit only a client keeps is not kept
/// here (CLAUDE.md, Premium).
FOUNDATION_EXPORT NSInteger TGAccountSlotLimit(void);

@interface TGClient (Accounts)

/// The slot whose TDLib database is in use. Defaults to 0, the pre-accounts
/// session.
+ (NSInteger)activeAccountSlot;

/// The known accounts in slot order. Each entry is @{@"slot", @"title",
/// @"phone", @"photo" (avatar file path or empty), @"userId", @"premium",
/// @"unread" (the last total the account reported)}; title and phone stay
/// empty until that account's getMe answers.
+ (NSArray *)accountSlots;

/// Keeps the active account's unread total for the switcher's badge.
- (void)recordActiveAccountUnreadCount:(NSInteger)count;

/// Drops the active slot from the list, after it logged out.
- (void)forgetActiveAccountSlot;

/// Adds a new account in the next free slot (0, 1 or 2) and returns that
/// slot, or -1 when all three are taken. The new slot is not made active.
/// Makes `slot` the running account: pauses (closing TDLib safely), then sets
/// the active slot, clears the per-account state and resumes, so the next
/// client asks for parameters again with the new slot's directory.
/// Clears every in-memory value that belongs to one account - chats, users,
/// folders, unread totals, me, the auth state, pending requests, the outbox
/// and the rest - so the account that resumes starts clean.
/// Records the active account's title and phone in accountSlots, and caches
/// `me` per slot so Settings renders the signed-in account before getMe returns.
- (void)recordActiveAccountFromMe:(NSDictionary *)me;

/// Restores the active slot's cached `me` dictionary into `self.me` if `me`
/// is not already populated.
- (void)restoreCachedMe;

/// Removes the active slot's cached `me` dictionary and clears `self.me`.
- (void)clearCachedMe;

@end
