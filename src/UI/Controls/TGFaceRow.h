//
// TGFaceRow - up to three small round pictures overlapping by a third: who
// viewed a story, who voted in a poll (official MergedAvatarsNode).
//
#import <UIKit/UIKit.h>

@interface TGFaceRow : UIView
/// How wide the row is for that many people; 0 for none.
+ (CGFloat)widthForCount:(NSUInteger)count side:(CGFloat)side;
/// Shows the first three of `peerIds` and sizes the row to them. The origin
/// stays; an empty list hides the row.
- (void)showPeers:(NSArray *)peerIds side:(CGFloat)side;
@end
