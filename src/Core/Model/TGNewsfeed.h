//
// TGNewsfeed.h - what the News pages read out of TDLib's newsfeed objects.
//
// No UIKit and no requests: the update handler, TGChatListStore and the host
// tests share it.
//
#import <Foundation/Foundation.h>

/// Whether this account gets News at all: Telegram has switched it on and,
/// while it asks for Premium, the account has it. Read from the server's
/// options; TGNewsfeedOfferedChangedNotification says when to ask again.
FOUNDATION_EXPORT BOOL TGNewsfeedIsOffered(void);

/// newsfeedSettings as the News pages read it: "excludeArchived", "folderIds"
/// (empty: every channel), "forYou" (the tab left open), "expanded",
/// "translateTo" (empty: off) and "doNotTranslate". Nil for anything else.
FOUNDATION_EXPORT NSDictionary *TGNewsfeedSettingsFromTD(NSDictionary *settings);

/// The posts of a newsfeedRecommendations, one message for each: an album
/// stands as the message that carries its caption. The interest categories
/// that come between the posts are left out.
FOUNDATION_EXPORT NSArray *TGNewsfeedRecommendedMessages(NSDictionary *recommendations);

/// Chat ids of a newsfeedHiddenChats, in the server's order.
FOUNDATION_EXPORT NSArray *TGNewsfeedHiddenChatIds(NSDictionary *hidden);

/// The text or caption of a post; empty when it has none.
FOUNDATION_EXPORT NSString *TGNewsfeedMessageText(NSDictionary *message);

/// Tells one post of the feed from another: message ids repeat between chats.
FOUNDATION_EXPORT NSString *TGNewsfeedMessageKey(NSDictionary *message);

/// "pt" for "pt-BR": the settings, the packs and the recognizer name regions
/// differently, and only the language matters here.
FOUNDATION_EXPORT NSString *TGNewsfeedBaseLanguage(NSString *code);

/// What to say when a News request was refused.
FOUNDATION_EXPORT NSString *TGNewsfeedErrorText(NSString *error);

/// The language a text is written in ("en", "pt"), or nil when it is not clear.
FOUNDATION_EXPORT NSString *TGNewsfeedTextLanguage(NSString *text);

/// The posts to translate, split into requests of at most 20 posts and 32000
/// characters. Left out: posts with no text, those in the target language or
/// in one the user asked not to translate, and the keys in `done`.
FOUNDATION_EXPORT NSArray *TGNewsfeedTranslationBatches(NSArray *messages,
		NSDictionary *settings, NSSet *done);

/// The folders the Added tab can read, "id", "title" and "count" of channels.
/// A folder with no channel would add nothing, so it is offered only while it
/// is switched on.
FOUNDATION_EXPORT NSArray *TGNewsfeedSourceFolders(NSArray *folders, NSArray *chats,
		NSArray *selectedIds);
