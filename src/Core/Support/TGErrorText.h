#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Maps a TDLib error dictionary (`@{"@type": @"error", @"code": ..., @"message": ...}`)
/// to a user-facing English sentence. Falls back to @"Telegram refused that.".
FOUNDATION_EXPORT NSString *TGErrorTextFromTDError(NSDictionary * _Nullable error);

/// Maps a raw TDLib error message or error code (e.g. @"PHONE_CODE_INVALID",
/// @"Bad Request: CHAT_ADMIN_REQUIRED") to a user-facing English sentence.
/// Falls back to @"Telegram refused that." when empty or an internal code.
FOUNDATION_EXPORT NSString *TGErrorTextFromMessage(NSString * _Nullable message);

/// Maps a TDLib error code and message pair to a user-facing English sentence.
FOUNDATION_EXPORT NSString *TGErrorTextFromCodeAndMessage(NSInteger code, NSString * _Nullable message);

/// The sign-in screens' wording for a TDLib error message: the official
/// Login.* phrase, or Login.UnknownError when there is none. Never TDLib's text.
FOUNDATION_EXPORT NSString *TGLoginErrorTextFromMessage(NSString * _Nullable message);

NS_ASSUME_NONNULL_END
