//
// TGStoryWidgetsView - the reaction and weather widgets that lie over a story;
// the server's picture comes without them.
//
#import <UIKit/UIKit.h>

@interface TGStoryWidgetsView : UIView
/// `areas` are TGStoryAreasFromTD's; the view stands over the picture itself.
- (void)showAreas:(NSArray *)areas;
@end
