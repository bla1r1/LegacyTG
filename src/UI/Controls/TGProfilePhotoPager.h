//
// TGProfilePhotoPager.h - the profile picture opened to the width of the page:
// the peer's photos side by side, with the position in bars along the top.
//
#import <UIKit/UIKit.h>

@interface TGProfilePhotoPager : UIView

/// How many photos there are; one until the list has come.
@property (nonatomic, assign) NSInteger count;
@property (nonatomic, assign, readonly) NSInteger page;
/// Shown on a page until its own picture is ready.
@property (nonatomic, strong) UIImage *placeholder;
/// Asked for the pages at and beside the visible one; the rest are dropped,
/// so a long history holds three decoded photos.
@property (nonatomic, copy) void (^loadImage)(NSInteger page, void (^done)(UIImage *image));
/// A tap in the middle; the outer fifths turn the page.
@property (nonatomic, copy) void (^onOpen)(NSInteger page);

/// The height the photos take at a page width: square up to a phone's width.
+ (CGFloat)heightForWidth:(CGFloat)width;
/// The one animation the header opens and closes the photo with.
+ (void)animate:(void (^)(void))changes;
/// Drops every picture and asks again, for a list that arrived late.
- (void)reload;

@end
