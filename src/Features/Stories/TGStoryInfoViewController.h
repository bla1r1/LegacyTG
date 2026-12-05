//
// TGStoryInfoViewController - who saw, reacted to or forwarded a story, its
// statistics.
//
#import <UIKit/UIKit.h>
#import "TGRowsViewController.h"

@interface TGStoryInfoViewController : TGRowsViewController

/// YES when the viewer adds this controller as a bottom panel over the story
/// instead of presenting it full screen.
@property (nonatomic, assign) BOOL overlayPanel;

- (instancetype)initWithChatId:(int64_t)chatId
					   storyId:(int32_t)storyId
						 story:(NSDictionary *)story;

+ (void)reportStory:(int32_t)storyId ofChat:(int64_t)chatId from:(UIViewController *)host;

@end
