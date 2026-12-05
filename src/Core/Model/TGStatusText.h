#import <Foundation/Foundation.h>

/// The subtitle every line about a user carries. One phrasing core, so the
/// same set of words reaches the chat header, the profile status and any
/// other user row (B4: the formatter here used to know only "today"; anyone
/// seen yesterday or earlier rendered as "last seen a long time ago", and
/// the network state never reached the line at all).
///
/// `status` is the TDLib `user`'s `status` dictionary as it arrives; nil and
/// quiet on a shape it does not know, leaving the caller whatever it had.
/// Returns nil when the receiver's text should keep whatever it has.
FOUNDATION_EXPORT NSString *TGStatusTextFromTDStatus(NSDictionary *status);

/// A counted line with its thousands apart, "9,806,165 subscribers", as official
/// draws every count. `text` is what TGLocalizedPlural made of `count`.
FOUNDATION_EXPORT NSString *TGStatusGroupDigits(NSString *text, NSInteger count);

/// YES when TDLib hid exact last-seen because of the viewer's own privacy
/// (`by_my_privacy_settings` on userStatusRecently / LastWeek / LastMonth).
FOUNDATION_EXPORT BOOL TGStatusHiddenByMyPrivacy(NSDictionary *status);

/// userStatusOnline counts only until its `expires`; TDLib sends no update
/// when that passes, so every reader asks with the clock.
FOUNDATION_EXPORT BOOL TGUserStatusOnlineAt(NSDictionary *status, NSTimeInterval now);

/// The phrase to show over a line while the connection is not `ready`, or
/// nil when they are - the list of network states matches what TGClient
/// maps from updateConnectionState.
FOUNDATION_EXPORT NSString *TGNetworkSubtitleForState(NSInteger state,
													  NSString *text);
