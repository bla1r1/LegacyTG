//
// TGMessageStore+DirectMessages.m - a channel's direct messages: its topics
// and what an administrator sends or clears in one.
//
#import "TGMessageStore.h"
#import "TGClient.h"

@implementation TGMessageStore (DirectMessages)

- (void)deleteDirectMessagesChatTopicHistory:(int64_t)topicId inChat:(int64_t)chatId completion:(void (^)(BOOL ok,
                                                       NSString *error))completion {
	[[TGClient shared] deleteDirectMessagesChatTopicHistory:topicId inChat:chatId completion:completion];
}

- (void)deleteDirectMessagesChatTopicMessages:(int64_t)topicId inChat:(int64_t)chatId minDate:(NSInteger)minDate maxDate:(NSInteger)maxDate completion:(void (^)(BOOL ok,
                                                       NSString *error))completion {
	[[TGClient shared] deleteDirectMessagesChatTopicMessages:topicId inChat:chatId minDate:minDate maxDate:maxDate completion:completion];
}

- (void)loadDirectMessagesChatTopicsInChat:(int64_t)chatId limit:(NSInteger)limit completion:(void (^)(BOOL ok,
                                                     NSString *error))completion {
	[[TGClient shared] loadDirectMessagesChatTopicsInChat:chatId limit:limit completion:completion];
}

- (void)readAllDirectMessagesChatTopicReactions:(int64_t)topicId inChat:(int64_t)chatId completion:(void (^)(BOOL ok,
                                                          NSString *error))completion {
	[[TGClient shared] readAllDirectMessagesChatTopicReactions:topicId inChat:chatId completion:completion];
}

- (void)setDirectMessagesChatTopic:(int64_t)topicId inChat:(int64_t)chatId markedAsUnread:(BOOL)markedAsUnread completion:(void (^)(BOOL ok,
                                             NSString *error))completion {
	[[TGClient shared] setDirectMessagesChatTopic:topicId inChat:chatId markedAsUnread:markedAsUnread completion:completion];
}

- (void)unpinAllDirectMessagesChatTopicMessages:(int64_t)topicId inChat:(int64_t)chatId completion:(void (^)(BOOL ok,
                                                          NSString *error))completion {
	[[TGClient shared] unpinAllDirectMessagesChatTopicMessages:topicId inChat:chatId completion:completion];
}

- (void)sendText:(NSString *)text toDirectMessagesTopic:(int64_t)topicId inChat:(int64_t)chatId
		   offer:(NSDictionary *)offer completion:(void (^)(NSString *))completion {
	NSMutableDictionary *ask = [@{
		@"@type" : @"sendMessage",
		@"chat_id" : @(chatId),
		@"topic_id" : @{@"@type" : @"messageTopicDirectMessages", @"direct_messages_chat_topic_id" : @(topicId)},
		@"input_message_content" : @{@"@type" : @"inputMessageText",
			@"text" : @{@"@type" : @"formattedText", @"text" : text ?: @""}},
	} mutableCopy];
	if (offer) {
		NSMutableDictionary *options = [[TGClient messageSendOptionsSilent:NO schedulingState:nil] mutableCopy];
		options[@"suggested_post_info"] = offer;
		ask[@"options"] = options;
	}
	[[TGClient shared] request:ask completion:^(NSDictionary *result){
		if (completion)
			completion([result[@"@type"] isEqualToString:@"error"] ? result[@"message"] ?: @"An error occurred." : nil);
	}];
}

@end
