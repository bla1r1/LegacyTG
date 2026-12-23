//
// TGInstantEmbeds.h - what an Instant View page shows between its paragraphs:
// a picture, a table, the author of an embedded post. The page's text keeps
// empty lines under each and lays the view over them.
//
#import <UIKit/UIKit.h>

@interface TGInstantEmbed : UIView
/// What a tap at `point` (this view's coordinates) does; nil for nothing here.
- (NSString *)actionAtPoint:(CGPoint)point;
/// Pictures are held only near the screen: a long article has more of them
/// than 256 MB can.
- (void)setNear:(BOOL)near;
@end

/// `item` is a flattened photo, video or GIF message.
FOUNDATION_EXPORT TGInstantEmbed *TGInstantPicture(NSDictionary *item, CGFloat width, NSString *action);
/// pageBlockTable. `text` gives a cell's words, `action` the action under a
/// character of them.
FOUNDATION_EXPORT TGInstantEmbed *TGInstantTable(NSDictionary *block, CGFloat width,
		NSAttributedString *(^text)(NSDictionary *cell), NSString *actionAttribute);
/// The head of an embedded post: photo, name and date.
FOUNDATION_EXPORT TGInstantEmbed *TGInstantAuthor(NSNumber *photoId, NSString *name, NSString *date, CGFloat width);
