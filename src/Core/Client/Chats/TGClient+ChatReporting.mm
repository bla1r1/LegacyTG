#import "TGReportStep.h"
#import "TGClient+ChatReporting.h"
#import "TGClientInternal.h"
#ifndef typeof
#define typeof __typeof__
#endif


@implementation TGClient (ChatReporting)

#pragma mark - reporting

- (void)reportChat:(int64_t)chatId
		messageIds:(NSArray *)messageIds
		  optionId:(NSString *)optionId
			  text:(NSString *)text
		completion:(void (^)(NSDictionary *step, NSString *error))completion {
	[self request:@{
		@"@type"       : @"reportChat",
		@"chat_id"     : @(chatId),
		@"option_id"   : optionId ?: @"",
		@"message_ids" : messageIds ?: @[],
		@"text"        : text ?: @"",
	} completion:^(NSDictionary *result){
		if (!completion)
			return;
		NSDictionary *step = TGReportStep(result);
		completion(step, step ? nil : ([result[@"message"] length] ? result[@"message"]
				: @"An error occurred."));
	}];
}

/// The "Report spam / Add to contacts" bar above a chat from someone unknown.
- (void)removeActionBarInChat:(int64_t)chatId {
	[self send:@{@"@type" : @"removeChatActionBar", @"chat_id" : @(chatId)}];
}

@end
