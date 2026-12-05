//
// TGReportViewController - official ContentReportScreen: the reasons as rows,
// a narrower list behind a reason, a comment where Telegram wants one. One
// screen for a chat, a message and a story; what is reported is the block.
//
#import "TGPageViewController.h"

/// Sends one step; `answer` gets a TGReportStep or the error text.
typedef void (^TGReportSend)(NSString *optionId, NSString *text,
		void (^answer)(NSDictionary *step, NSString *error));

@interface TGReportViewController : TGPageViewController

/// Asks for the step behind `optionId` (empty for the first) and shows it over
/// `host`. `selectMessages` runs when Telegram wants the messages named: the
/// reason's title and its id.
+ (void)reportWithTitle:(NSString *)title
			   optionId:(NSString *)optionId
				   send:(TGReportSend)send
		 selectMessages:(void (^)(NSString *title, NSString *optionId))selectMessages
				   from:(UIViewController *)host;

@end
