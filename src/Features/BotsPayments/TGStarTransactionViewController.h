#import "TGRowsViewController.h"

/// One Stars transaction, as official's StarsTransactionScreen lays it out.
@interface TGStarTransactionViewController : TGRowsViewController
- (instancetype)initWithTransaction:(NSDictionary *)transaction;
@end
