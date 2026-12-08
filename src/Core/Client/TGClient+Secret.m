//
// TGClient+Secret.m - secret chats.
//
// The encryption is TDLib's, not this app's: a secret chat is a chat like any
// other once it exists, with its own id and the same message stream. What was
// missing was the three requests that make one, read its state and close it.
//
#import "TGClientInternal.h"

/// A secret chat's state as one word, for a header that has to say whether
/// the other side has turned up yet.
static NSString *TGSecretStateName(NSString *type) {
	if ([type isEqualToString:@"secretChatStatePending"]) return @"pending";
	if ([type isEqualToString:@"secretChatStateReady"])   return @"ready";
	if ([type isEqualToString:@"secretChatStateClosed"])  return @"closed";
	return @"unknown";
}

@implementation TGClient (Secret)

/// Starts one with someone. The chat exists at once but stays "pending" until
/// their device comes online and answers the key exchange - nothing can be
/// sent before that, and the screen has to say so rather than look broken.
/// The state of one, by the secret chat's own id - which is not the chat id.
/// A chat's type carries it: chatTypeSecret{secret_chat_id, user_id}.
- (void)secretChatState:(NSInteger)secretChatId
			 completion:(void (^)(NSString *state, BOOL outgoing))completion {
	[self request:@{@"@type" : @"getSecretChat",
					@"secret_chat_id" : @(secretChatId)}
	   completion:^(NSDictionary *result){
		if (!completion)
			return;
		if (![result[@"@type"] isEqualToString:@"secretChat"]){
			completion(@"unknown", NO);
			return;
		}
		completion(TGSecretStateName(result[@"state"][@"@type"]),
				   [result[@"is_outbound"] boolValue]);
	}];
}

/// Closing one is final: the key is gone and the chat cannot be reopened.
/// iOS 7 tells the app about a screenshot; the other side sees "took a
/// screenshot". iOS 6 has no such notice, so a secret chat there cannot.
- (void)sendScreenshotTakenInChat:(int64_t)chatId messageIds:(NSArray *)messageIds {
	// TDLib sends the notice when the messages on screen are viewed with the
	// screenshot source; there is no separate call.
	if (!messageIds.count)
		return;
	[self send:@{@"@type" : @"viewMessages",
				 @"chat_id" : @(chatId),
				 @"message_ids" : messageIds,
				 @"source" : @{@"@type" : @"messageSourceScreenshot"},
				 @"force_read" : @NO}];
}

- (void)closeSecretChat:(NSInteger)secretChatId {
	[self send:@{@"@type" : @"closeSecretChat",
				 @"secret_chat_id" : @(secretChatId)}];
}

/// The secret chat id behind a chat, or 0 if that chat is not a secret one.
/// Every other secret-chat call takes this rather than the chat id.
- (void)secretChatIdForChat:(int64_t)chatId
				 completion:(void (^)(NSInteger secretChatId, int64_t userId))completion {
	[self request:@{@"@type" : @"getChat", @"chat_id" : @(chatId)}
	   completion:^(NSDictionary *chat){
		if (!completion)
			return;
		NSDictionary *type = chat[@"type"];
		if (![type[@"@type"] isEqualToString:@"chatTypeSecret"]){
			completion(0, 0);
			return;
		}
		completion([type[@"secret_chat_id"] integerValue], [type[@"user_id"] longLongValue]);
	}];
}

@end

// vim:ft=objc
