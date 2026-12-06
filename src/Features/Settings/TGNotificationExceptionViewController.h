//
// TGNotificationExceptionViewController.h - one chat's notification exception.
//
// Official NotificationPeerExceptionController: a modal form with Remove from
// Exceptions for an existing one, Always On / Always Off, the message preview
// pair while the chat rings, story notifications for a person, then the sound.
//
#import <UIKit/UIKit.h>
#import "TGRowsViewController.h"
#import "TGSettingsFormatting.h"

@interface TGNotificationExceptionViewController : TGRowsViewController

/// `chat` is a chat row (id, title, isGroup, notificationSettings). `isNew`
/// puts Add on the bar and leaves Remove from Exceptions out.
- (instancetype)initWithChat:(NSDictionary *)chat isNew:(BOOL)isNew
				 savedSounds:(NSArray *)savedSounds;

/// Called after the write or the removal, to reload the list.
@property (nonatomic, copy) void (^onChanged)(void);

@end
