//
// TGBackgroundKeeper.h - ultra-light silent audio loop keeping TDLib awake in background.
//
#import <Foundation/Foundation.h>

@interface TGBackgroundKeeper : NSObject

+ (instancetype)shared;

@property (nonatomic, readonly, getter=isRunning) BOOL running;

/// The silent loop was cut off while it was wanted (a phone call, an alarm):
/// iOS suspends the app next, so TDLib has to let go of its database.
@property (nonatomic, copy) void (^onLost)(void);
/// The interruption ended and the loop plays again.
@property (nonatomic, copy) void (^onRestored)(void);

- (BOOL)start;
- (void)stop;

@end
