//
// TGMessageEntityTools.h - local text quote search and Markdown v1 entity parsing.
//
#import <Foundation/Foundation.h>

/// Finds the UTF-16 offset of `quote` in `text` closest to `position`,
/// matching TDLib's `MessageQuote::search_quote`. Returns -1 when not found.
FOUNDATION_EXPORT NSInteger TGSearchQuotePosition(NSString *quote,
                                                  NSString *text,
                                                  NSInteger position);

/// Parses Telegram Markdown v1 (*bold*, _italic_, `code`, ```pre```, [text](url))
/// into a TDLib `formattedText` dictionary without calling `td_json_client_execute`.
/// Unclosed markup falls back to plain literal text, matching `TGFormattedText`.
FOUNDATION_EXPORT NSDictionary *TGParseMarkdownV1(NSString *text);
