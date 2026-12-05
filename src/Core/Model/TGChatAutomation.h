//
// TGChatAutomation.h - the bot that answers for the account: a td_api
// businessConnectedBot kept as it came, so what a page does not show is sent
// back unchanged.
//
#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/// A bot nobody configured yet: every one-to-one chat, replies only.
NSDictionary *TGAutomationDefault(void);

/// The record with one value of `part` ("recipients", "rights" or nil for the
/// record itself) changed.
NSDictionary *TGAutomationChanged(NSDictionary *bot, NSString *part, NSString *key, id value);

/// "All 1-to-1 Chats Except..." or "Only Selected Chats". The chats and kinds
/// chosen for one mean the opposite in the other, so both start empty.
NSDictionary *TGAutomationWithExclude(NSDictionary *bot, BOOL exclude);

/// The sections of rights in official's order: "title" and "rows" of @[key, title].
NSArray *TGAutomationRights(void);

/// How many of a section's rights are given.
NSInteger TGAutomationRightsOn(NSDictionary *bot, NSArray *rows);

/// What to warn of before a right is given, official's words with %@ for the
/// bot; nil when the right needs no warning.
NSString *TGAutomationWarning(NSString *right);

/// "@name", "t.me/name" and "https://t.me/name?x" as "name"; nil when what is
/// left cannot be a username.
NSString *TGUsernameFromText(NSString *text);

#ifdef __cplusplus
}
#endif
