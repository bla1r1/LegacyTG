//
// TGTweakLink.h - the app's end of the SpringBoard tweak (extras/tweak).
//
// The tweak keeps this process from being suspended, starts it again when it
// is gone, and draws an incoming call over the lock screen and other apps.
// Without the tweak everything here answers NO and does nothing.
//
#import <Foundation/Foundation.h>

@interface TGTweakLink : NSObject

+ (instancetype)shared;

/// The tweak runs in SpringBoard.
@property (nonatomic, readonly) BOOL installed;
/// The tweak keeps this process running behind other apps.
@property (nonatomic, readonly) BOOL holdsApp;

/// Main queue: `holdsApp` changed.
@property (nonatomic, copy) void (^onHoldChanged)(void);
/// Main queue: the buttons of the tweak's call screen.
@property (nonatomic, copy) void (^onAnswer)(void);
@property (nonatomic, copy) void (^onHangUp)(void);

/// Tells the tweak which process to serve, or that the user turned it off.
- (void)announce:(BOOL)on;

/// Puts the call on the tweak's screen, or brings it up to date. `refused` runs
/// on the main queue when the screen is not up in 1.5 s.
- (void)showCall:(NSDictionary *)call refused:(void (^)(void))refused;
/// Takes the call screen away.
- (void)endCall;
/// Between showCall and endCall.
@property (nonatomic, readonly) BOOL callShown;

@end
