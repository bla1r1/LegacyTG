//
// TGWebAppViewController.h - a bot's Mini App inside the app, as official's
// WebAppController: its page between a bar (Close or Back, the bot's name,
// More) and the buttons the page asks for at the bottom.
//
// It knows nothing about accounts; TGWebAppLauncher fetches the address and
// gives the blocks.
//
#import "TGViewController.h"

@interface TGWebAppViewController : TGViewController

- (instancetype)initWithTitle:(NSString *)title URL:(NSString *)url;

/// More > Open Bot. Nil leaves the row out.
@property (nonatomic, copy) void (^onOpenBot)(void);
/// A t.me or tg: link the page asked to open, after the app has closed.
@property (nonatomic, copy) void (^onTelegramLink)(NSString *link);
/// What a page opened from a reply keyboard sends to its bot. Nil drops it.
@property (nonatomic, copy) void (^onData)(NSString *data);
/// The page's own calls to Telegram (CloudStorage).
@property (nonatomic, copy) void (^onCustomMethod)(NSString *method, NSString *parameters,
		void (^reply)(NSString *result, NSString *error));
/// Asked before an event is refused: location and biometry. YES when it answers.
@property (nonatomic, copy) BOOL (^onDeviceEvent)(NSString *name, NSDictionary *data, UIView *view,
		void (^reply)(NSString *name, NSDictionary *data));
@property (nonatomic, copy) void (^onClosed)(void);

/// Closes without asking about unsaved changes, then runs `after`.
- (void)closeThen:(void (^)(void))after;

@end
