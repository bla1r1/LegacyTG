//
// TGStoryRepostPanel - whose story a repost repeats, over its caption: the
// author's name and the first words of the original (official
// ForwardInfoPanelComponent, with a plain shade in place of its live blur).
//
#import <UIKit/UIKit.h>

@interface TGStoryRepostPanel : UIButton
/// The flattened story's "repostedFrom": chatId and storyId, or a bare name
/// for an author who hides the account. nil hides the panel.
@property (nonatomic, copy) NSDictionary *origin;
/// The name or the original's words came: place the panel again.
@property (nonatomic, copy) void (^onLoad)(void);
- (void)placeAbove:(CGFloat)bottom left:(CGFloat)left maxWidth:(CGFloat)maxWidth;
@end
