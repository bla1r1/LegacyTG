//
// TGStatisticsViewController.h - a channel's or a group's statistics:
// the overview numbers, then official's graph sections in its order.
//
#import "TGRowsViewController.h"

@interface TGStatisticsViewController : TGRowsViewController

/// `rows` are the store's answer: number rows ("title", "detail") and graph
/// rows ("title" is the section, "graph" TDLib's StatisticalGraph).
- (instancetype)initWithChatId:(int64_t)chatId rows:(NSArray *)rows;

/// A channel or a group: picks the Boosts wording.
@property (nonatomic, assign) BOOL channel;
/// Shows the chat's boosts instead of its statistics.
- (void)showBoostsTab;

@end
