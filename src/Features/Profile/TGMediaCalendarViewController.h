//
// TGMediaCalendarViewController - official's Show Calendar for shared media:
// the days that have media, by month; a day jumps the grid to it.
//
#import "TGRowsViewController.h"

@interface TGMediaCalendarViewController : TGRowsViewController

- (instancetype)initWithChatId:(int64_t)chatId filter:(NSString *)filter;

/// The picked day's message; the screen pops itself first.
@property (nonatomic, copy) void (^onPickMessage)(int64_t messageId);

@end
