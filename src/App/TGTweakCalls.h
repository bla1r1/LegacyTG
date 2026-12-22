//
// TGTweakCalls.h - incoming calls on the SpringBoard tweak's screen.
//
#import <Foundation/Foundation.h>

/// Announces the app to the tweak and takes its buttons. Once per launch.
FOUNDATION_EXPORT void TGTweakCallsStart(void);
/// The tweak is on and keeps the app running behind others.
FOUNDATION_EXPORT BOOL TGTweakHoldsApp(void);
/// Shows the ringing call over the lock screen or another app. NO when there is
/// no tweak; `refused` runs when there is one and its screen did not come up.
FOUNDATION_EXPORT BOOL TGTweakShowRingingCall(void (^refused)(void));
