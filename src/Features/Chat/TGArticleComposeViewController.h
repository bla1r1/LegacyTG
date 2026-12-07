//
// TGArticleComposeViewController - official's Article editor from the attach
// menu: one editing surface where each paragraph takes a style (Heading,
// Text, Quote, Pullquote, Code, Formula, Table, the three lists), photos and
// videos sit between paragraphs, and the whole is sent as one rich message.
//
#import "TGViewController.h"

@interface TGArticleComposeViewController : TGViewController
- (instancetype)initWithChatId:(int64_t)chatId;
@end
