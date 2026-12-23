//
// TGPrepaidGiveawayViewController - who may win, until when and what else, for
// a giveaway that is already paid for (official's CreateGiveawayController in
// its prepaid form).
//
#import "TGRowsViewController.h"

@interface TGPrepaidGiveawayViewController : TGRowsViewController
@property (nonatomic, assign) int64_t chatId;
@property (nonatomic, assign) BOOL channel;
/// An entry of -chatBoostStatus:'s "prepaidGiveaways".
@property (nonatomic, copy) NSDictionary *giveaway;
@property (nonatomic, copy) void (^onStarted)(void);
@end
