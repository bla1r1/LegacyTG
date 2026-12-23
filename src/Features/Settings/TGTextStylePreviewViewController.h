#import "TGRowsViewController.h"

/// The page a t.me/aistyle link opens: what a writing style does to a sentence,
/// and Add Style.
@interface TGTextStylePreviewViewController : TGRowsViewController
/// `style` is a row of TGTextStylesStore.
- (instancetype)initWithStyle:(NSDictionary *)style;
@end
