//
// TGRichComposer - official's Article editor (Attachment.Article) turned into
// inputRichMessage. A block is @{kind, text}: heading, text, quote, pullquote,
// code, bullet, numbered, checklist, table, formula, divider, and photo or
// video with {path, width, height, duration}, its text the caption. A list
// block holds one item per line, a table one row per line with cells split by
// "|", the first row the header. Inside a line ** __ ~~ || and backticks mark
// bold, italic, strikethrough, spoiler and code, $...$ a formula and
// [text](url) a link.
//
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSDictionary *TGRichTextFromMarkup(NSString *line);
FOUNDATION_EXPORT NSDictionary *TGInputRichMessageFromBlocks(NSArray *blocks);
/// The editor's paragraphs ({kind, text, ...} one per line) as blocks:
/// neighbouring lines of one list, quote, code or table join into one block.
FOUNDATION_EXPORT NSArray *TGRichBlocksFromParagraphs(NSArray *paragraphs);
