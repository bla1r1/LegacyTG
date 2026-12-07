//
// TGMessageFlatten.h - the raw TDLib message to the row the chat draws.
//
#import <Foundation/Foundation.h>

/// Flatten a TDLib message into the dictionary cells, actions and the send
/// store read. The implementation stays with TGMessageFlatten.m.
FOUNDATION_EXPORT NSDictionary *TGFlattenMessage(NSDictionary *message);
/// A rich message's preview: text, entities, the first picture, inlineRows,
/// and the raw "blocks" with "isFull" for the reader. TGRichMessageFlatten.m.
FOUNDATION_EXPORT NSDictionary *TGRichMessageFlatten(NSDictionary *content);
FOUNDATION_EXPORT NSString *TGRichMessageText(NSDictionary *content);
/// The row with official's AI Summary block in place of its text.
FOUNDATION_EXPORT NSDictionary *TGSummarizedRow(NSDictionary *row, NSString *summary);
/// A rich row as the bubble shows it: ending in "Show more" while it is a
/// part, or the whole page once getFullRichMessage gave fullMessage.
FOUNDATION_EXPORT NSDictionary *TGRichShownRow(NSDictionary *row, NSDictionary *fullMessage);
/// One inline keyboard button as the chat draws it (text, kind, style, icon).
FOUNDATION_EXPORT NSDictionary *TGFlattenInlineButton(NSDictionary *button);
/// An inlineButton, whose title is RichText, as the same row button.
FOUNDATION_EXPORT NSDictionary *TGFlattenRichButton(NSDictionary *button);

/// "videoChatStarted" -> "Video chat started": the words for a TDLib type
/// this client has no sentence for yet.
NSString *TGPhraseFromTypeName(NSString *ctype);

/// A ReactionType as one string: the emoji, or "custom:<id>".
FOUNDATION_EXPORT NSString *TGSavedTagKey(NSDictionary *reactionType);

/// The non-empty labels of savedMessagesTags.tags, by TGSavedTagKey.
FOUNDATION_EXPORT NSDictionary *TGSavedTagLabels(NSArray *tags);
