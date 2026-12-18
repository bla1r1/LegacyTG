//
// TGRenderedLabel.h - a UILabel whose message text comes as a picture drawn
// by TGTextRender, from the cache when the chat drew it ahead of time.
//
#import <UIKit/UIKit.h>

@interface TGRenderedLabel : UILabel
/// The cache key of this text's picture (message, size, colour, reveal).
/// Nil draws the way UILabel does. Set after the text.
@property (nonatomic, copy) NSString *renderKey;
/// For a short line drawn the way UILabel does (centred, with an ellipsis):
/// the key its picture is kept under, so a row coming back is not drawn
/// again. Says everything the picture depends on. Set with the text.
@property (nonatomic, copy) NSString *labelKey;
/// Draws one centred line ahead, off the main thread, for a label with this
/// `labelKey`. Only a line with emoji, which this app draws itself; UIKit
/// draws the rest. Main thread.
+ (void)prefetchCentredLine:(NSString *)text font:(UIFont *)font colour:(UIColor *)colour
					   size:(CGSize)size labelKey:(NSString *)key;
/// Whether bubbles use this class here: on iOS 6 only, where there is no
/// TextKit and UILabel has the plain drawRect: this class takes over.
+ (BOOL)wanted;
@end
