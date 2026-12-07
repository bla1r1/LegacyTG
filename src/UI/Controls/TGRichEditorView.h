//
// TGRichEditorView - official's Article editor surface: one text view where
// each paragraph has a style (heading, text, quote, pullquote, code, formula,
// table, the three lists) and media sits as a paragraph of its own. The style
// is an attribute on the paragraph's text; lists carry their marker as text
// so the reader sees it, and paragraphs strips it again.
//
#import <UIKit/UIKit.h>

@interface TGRichEditorView : UIView

/// The bar over the keyboard: Aa (the style menu), Add Media and Link.
@property (nonatomic, copy) void (^onStyle)(void);
@property (nonatomic, copy) void (^onMedia)(void);
@property (nonatomic, copy) void (^onLink)(NSString *selected);

/// {kind, text} per non-empty paragraph, markers stripped; media paragraphs
/// add the media's own keys (path, width, height, duration).
- (NSArray *)paragraphs;
- (BOOL)isEmpty;
/// The paragraphs the cursor or the selection is in take `kind`.
- (void)setKind:(NSString *)kind;
/// A new paragraph after the cursor: `media` is {kind: photo|video, path, ...}.
- (void)insertMedia:(NSDictionary *)media;
/// Replaces the selection with `text` (Link's [text](url)).
- (void)replaceSelectionWith:(NSString *)text;
- (void)focus;

@end
