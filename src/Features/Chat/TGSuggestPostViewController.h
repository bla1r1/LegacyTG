//
// TGSuggestPostViewController.h - the terms of a post offered to a channel in
// its direct messages: how many Stars and when (official StarsWithdrawalScreen,
// .suggestedPost).
//
#import "TGRowsViewController.h"

@interface TGSuggestPostViewController : TGRowsViewController
/// inputSuggestedPostInfo to start from, and the channel it is offered to.
@property (nonatomic, copy) NSDictionary *offer;
@property (nonatomic, copy) NSString *channelTitle;
@property (nonatomic, copy) void (^onOffer)(NSDictionary *offer);
@end
