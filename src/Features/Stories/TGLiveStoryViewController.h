//
// TGLiveStoryViewController - full-screen live story viewer and broadcaster.
//
#import <UIKit/UIKit.h>

@interface TGLiveStoryViewController : UIViewController

/// `groupCallId` 0 opens in pre-broadcast camera preview mode; a nonzero id
/// joins and plays an existing live story.
- (instancetype)initWithChatId:(int64_t)chatId groupCallId:(int32_t)groupCallId;

@end
