//
// TGAffiliateSetupViewController.h - official AffiliateProgramSetupScreen:
// the bot owner's commission and duration, and the join list an affiliate
// (this account, a bot or a channel) picks programs from.
//
#import "TGRowsViewController.h"

@interface TGAffiliateSetupViewController : TGRowsViewController

@property (nonatomic, assign) int64_t botUserId;
/// botInfo.affiliate_program as TDLib gave it; nil when none is running.
@property (nonatomic, copy) NSDictionary *program;

@end

@interface TGAffiliateJoinViewController : TGRowsViewController

/// "user", "bot" or "channel": who earns the commission.
@property (nonatomic, copy) NSString *kind;
@property (nonatomic, assign) int64_t botUserId;
@property (nonatomic, assign) int64_t chatId;

@end
