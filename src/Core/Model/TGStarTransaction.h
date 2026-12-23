//
// TGStarTransaction.h - what the page of one Stars transaction says.
//
// Official's StarsTransactionScreen: a title, the amount, a line of text and a
// table (who, what for, commission, id, date).
//
#import <Foundation/Foundation.h>

/// `transaction` is TDLib's starTransaction. Answers "title", "text",
/// "starCount" and "table": rows of "title" with one of "value", "sender"
/// (messageSenderUser / messageSenderChat), or "messageId" of "chatId" (0 for
/// a post of the account itself).
FOUNDATION_EXPORT NSDictionary *TGStarTransactionPage(NSDictionary *transaction);
