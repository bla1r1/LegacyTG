#import "TGClient+Base.h"

@interface TGClient (ChatReporting)

/// Reporting is a conversation: an empty option id answers with the reasons,
/// and the chosen one goes in the next call. `step` is a TGReportStep.
- (void)reportChat:(int64_t)chatId
		messageIds:(NSArray *)messageIds
		  optionId:(NSString *)optionId
			  text:(NSString *)text
		completion:(void (^)(NSDictionary *step, NSString *error))completion;

/// Dismisses the "Report spam / Add to contacts" bar above a chat from
/// someone this account does not know.
- (void)removeActionBarInChat:(int64_t)chatId;

@end
