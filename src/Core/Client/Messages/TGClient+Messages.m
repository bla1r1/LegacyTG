#import "TGClient+Messages.h"
#import "TGErrorText.h"
#import "TGClient+MessagesInternal.h"
#import "TGClientInternal.h"

static NSDictionary *TGSendOptionsWithEffect(NSDictionary *sendOptions, NSDictionary *options);

/// A lone dice emoji goes out as a dice, as in official
/// (ChatControllerNode.sendCurrentMessage). Telegram refuses a dice in a
/// secret chat, so there it stays text.
static NSDictionary *TGTextOrDiceContent(TGClient *client, int64_t chatId, NSDictionary *formattedText) {
	NSString *text = [formattedText[@"text"] isKindOfClass:NSString.class] ? formattedText[@"text"] : @"";
	// Keyboards add U+FE0F to a ball; Telegram's list has it without.
	NSString *emoji = [[text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
			stringByReplacingOccurrencesOfString:@"\uFE0F" withString:@""];
	if (emoji.length && [client.diceEmojis containsObject:emoji] &&
			![formattedText[@"entities"] count] && ![client.chatsById[@(chatId)][@"isSecret"] boolValue])
		return @{@"@type" : @"inputMessageDice", @"emoji" : emoji, @"clear_draft" : @YES};
	return @{@"@type" : @"inputMessageText", @"text" : formattedText};
}

@implementation TGClient (Messages)

#pragma mark - messages

/// Presses a callback button. The bot answers with a line to show
/// ("text", as an alert when "alert"), a link to open ("url"), or nothing.
- (void)pressCallbackButton:(NSDictionary *)button
					 inChat:(int64_t)chatId
				  messageId:(int64_t)messageId
				 completion:(void (^)(NSString *text, BOOL alert, NSString *url,
									  NSString *error))completion {
	[self request:@{@"@type" : @"getCallbackQueryAnswer",
					@"chat_id" : @(chatId),
					@"message_id" : @(messageId),
					// A game button asks for the game's page, not for data.
					@"payload" : [button[@"gameShortName"] length]
						? @{@"@type" : @"callbackQueryPayloadGame",
							@"game_short_name" : button[@"gameShortName"]}
						: [button[@"password"] length]
						? @{@"@type" : @"callbackQueryPayloadDataWithPassword",
							@"password" : button[@"password"], @"data" : button[@"data"] ?: @""}
						: @{@"@type" : @"callbackQueryPayloadData",
							@"data" : button[@"data"] ?: @""}}
	   completion:^(NSDictionary *answer){
		if (!completion)
			return;
		if (![answer[@"@type"] isEqualToString:@"callbackQueryAnswer"]) {
			NSString *message = answer[@"message"];
			completion(nil, NO, nil, message.length ? message : @"The bot did not answer.");
			return;
		}
		completion(answer[@"text"], [answer[@"show_alert"] boolValue], answer[@"url"], nil);
	}];
}

/// A login button signs the user into the bot's site. Telegram either hands
/// the link back at once ("url") or wants the user to agree first
/// ("confirmDomain"), after which confirmLoginButton: fetches the link.
- (void)loginURLForButton:(NSDictionary *)button
				   inChat:(int64_t)chatId
				messageId:(int64_t)messageId
			   completion:(void (^)(NSString *url, NSString *confirmDomain,
									NSString *error))completion {
	[self request:@{@"@type" : @"getLoginUrlInfo",
					@"chat_id" : @(chatId),
					@"message_id" : @(messageId),
					@"button_id" : button[@"buttonId"] ?: @0}
	   completion:^(NSDictionary *info){
		if (!completion)
			return;
		NSString *t = info[@"@type"];
		if ([t isEqualToString:@"loginUrlInfoOpen"])
			completion(info[@"url"], nil, nil);
		else if ([t isEqualToString:@"loginUrlInfoRequestConfirmation"])
			completion(nil, info[@"domain"] ?: info[@"url"], nil);
		else
			// No login on offer: the button's plain address still opens.
			completion(button[@"url"], nil, nil);
	}];
}

- (void)confirmLoginButton:(NSDictionary *)button
					inChat:(int64_t)chatId
				 messageId:(int64_t)messageId
				completion:(void (^)(NSString *url, NSString *error))completion {
	[self request:@{@"@type" : @"getLoginUrl",
					@"chat_id" : @(chatId),
					@"message_id" : @(messageId),
					@"button_id" : button[@"buttonId"] ?: @0,
					@"allow_write_access" : @NO}
	   completion:^(NSDictionary *result){
		if (!completion)
			return;
		NSString *url = result[@"url"];
		completion(url.length ? url : nil, url.length ? nil : (TGErrorTextFromTDError(result)));
	}];
}

/// The keyboard a bot left on this chat, or nil. The chat names the message
/// that carries it; it is fetched once and kept on the chat record.
- (void)replyKeyboardForChat:(int64_t)chatId completion:(void (^)(NSDictionary *keyboard))completion {
	NSMutableDictionary *chat = self.chatsById[@(chatId)];
	id kept = chat[@"replyKeyboard"];
	if (kept) {
		if (completion) completion([kept isKindOfClass:NSDictionary.class] ? kept : nil);
		return;
	}
	int64_t messageId = [chat[@"replyMarkupMessageId"] longLongValue];
	if (!messageId) {
		if (completion) completion(nil);
		return;
	}
	[self request:@{@"@type" : @"getMessage", @"chat_id" : @(chatId), @"message_id" : @(messageId)}
	   completion:^(NSDictionary *m){
		if (![m[@"@type"] isEqualToString:@"message"]) {
			if (completion) completion(nil);
			return;
		}
		NSDictionary *keyboard = TGChatKeyboardOfMessage(m);
		self.chatsById[@(chatId)][@"replyKeyboard"] = keyboard ?: [NSNull null];
		if (completion) completion(keyboard);
	}];
}

/// The comments under a channel post live in its discussion group, as a
/// thread there. TDLib answers with that group's chat id and the thread id,
/// which is what a chat screen opens with; `error` is set instead when the
/// post has no comments to open.
- (void)commentThreadForChat:(int64_t)chatId
				   messageId:(int64_t)messageId
				  completion:(void (^)(int64_t discussionChatId, int64_t threadId,
									   NSString *error))completion {
	[self request:@{@"@type" : @"getMessageThread",
					@"chat_id" : @(chatId),
					@"message_id" : @(messageId)}
	   completion:^(NSDictionary *result){
		if (!completion)
			return;
		int64_t discussion = [result[@"chat_id"] longLongValue];
		int64_t thread = [result[@"message_thread_id"] longLongValue];
		if (![result[@"@type"] isEqualToString:@"messageThreadInfo"] || !discussion || !thread) {
			NSString *message = result[@"message"];
			completion(0, 0, message.length ? message : @"These comments cannot be opened.");
			return;
		}
		completion(discussion, thread, nil);
	}];
}

- (void)searchMessages:(NSString *)query completion:(void (^)(NSArray *))completion {
	__weak typeof(self) weakSelf = self;
	[self request:@{
		@"@type"  : @"searchMessages",
		@"query"  : query ?: @"",
		@"limit"  : @(50),
		@"offset" : @"",
	} completion:^(NSDictionary *result){
		TGClient *me = weakSelf;
		NSMutableArray *out = [NSMutableArray array];
		for (NSDictionary *m in result[@"messages"]){
			NSMutableDictionary *flat = [TGFlattenMessage(m) mutableCopy];
			if (!flat) continue;
			int64_t chatId = [m[@"chat_id"] longLongValue];
			flat[@"chatId"] = @(chatId);
			flat[@"chatTitle"] = [me titleForChat:chatId] ?: @"";
			[out addObject:flat];
		}
		if (completion) completion(out);
	}];
}

- (void)searchInChat:(int64_t)chatId query:(NSString *)query
          completion:(void (^)(NSArray *))completion {
	[self searchInChat:chatId query:query filter:nil senderUserId:0 completion:completion];
}

- (void)searchInChat:(int64_t)chatId
               query:(NSString *)query
              filter:(NSString *)filterType
        senderUserId:(int64_t)senderUserId
          completion:(void (^)(NSArray *))completion {
	[self searchInChat:chatId query:query filter:filterType senderUserId:senderUserId
			   topicId:0 completion:completion];
}

- (void)searchInChat:(int64_t)chatId
               query:(NSString *)query
              filter:(NSString *)filterType
        senderUserId:(int64_t)senderUserId
             topicId:(int64_t)topicId
          completion:(void (^)(NSArray *))completion {
	// A secret chat answers its own spelling: searchChatMessages refuses
	// a non-empty query there, searchSecretMessages is the one TDLib takes.
	NSDictionary *info = self.chatsById[@(chatId)];
	BOOL secret = [info[@"isSecret"] boolValue];
	NSMutableDictionary *req = [@{
		@"@type"           : secret ? @"searchSecretMessages"
									: @"searchChatMessages",
		@"chat_id"         : @(chatId),
		@"query"           : query ?: @"",
		@"offset"          : secret ? @"" : @(0),
		@"limit"           : @(50),
	} mutableCopy];
	if (filterType.length)
		req[@"filter"] = @{@"@type" : filterType};
	if (!secret && senderUserId != 0)
		req[@"sender_id"] = @{@"@type" : @"messageSenderUser", @"user_id" : @(senderUserId)};
	if (!secret && topicId > 0)
		req[@"topic_id"] = @{@"@type" : @"messageTopicForum", @"forum_topic_id" : @(topicId)};
	__weak typeof(self) weakSelf = self;
	[self request:req completion:^(NSDictionary *result){
		TGClient *me = weakSelf;
		(void)me;
		NSMutableArray *out = [NSMutableArray array];
		for (NSDictionary *m in result[@"messages"]){
			NSDictionary *flat = TGFlattenMessage(m);
			if (flat) [out addObject:flat];
		}
		if (completion) completion(out);
	}];
}

/// Title of a chat we already know about, for search results that name it.
- (NSString *)titleForChat:(int64_t)chatId {
	for (NSDictionary *c in self.chats)
		if ([c[@"id"] longLongValue] == chatId)
			return c[@"title"];
	for (NSDictionary *c in self.archivedChats)
		if ([c[@"id"] longLongValue] == chatId)
			return c[@"title"];
	// A chat met through a link is in neither list.
	return self.chatsById[@(chatId)][@"title"];
}

- (void)sendText:(NSString *)text toChat:(int64_t)chatId {
	[self sendText:text toChat:chatId thread:0];
}

- (void)sendText:(NSString *)text toChat:(int64_t)chatId thread:(int64_t)threadId {
	[self sendText:text toChat:chatId thread:threadId replyTo:0];
}

- (void)sendText:(NSString *)text toChat:(int64_t)chatId
          thread:(int64_t)threadId replyTo:(int64_t)replyToId {
	NSMutableDictionary *request = [@{
		@"@type"                : @"sendMessage",
		@"chat_id"              : @(chatId),
		@"topic_id"    : TGMessageTopicForThread(self, chatId, threadId),
		// The markup the user typed is read here rather than sent as
		// literal asterisks.
		@"input_message_content": TGTextOrDiceContent(self, chatId, TGFormattedText(text)),
	} mutableCopy];

	if (replyToId != 0)
		request[@"reply_to"] = @{@"@type" : @"inputMessageReplyToMessage",
								 @"message_id" : @(replyToId)};

	[self send:request];
}

/// The same send held back: at a date, or the moment the other side is next
/// online. TDLib carries it as a scheduling state on the request itself, and
/// echoes back a message that is pending rather than sent.
- (void)sendText:(NSString *)text toChat:(int64_t)chatId
           thread:(int64_t)threadId replyTo:(int64_t)replyToId
        scheduled:(NSDictionary *)schedulingState {
	[self sendText:text toChat:chatId thread:threadId replyTo:replyToId
		 scheduled:schedulingState completion:nil];
}

- (void)sendText:(NSString *)text toChat:(int64_t)chatId
           thread:(int64_t)threadId replyTo:(int64_t)replyToId
        scheduled:(NSDictionary *)schedulingState
      completion:(void (^)(NSDictionary *message))completion {
	[self sendText:text toChat:chatId thread:threadId replyTo:replyToId
		 scheduled:schedulingState options:nil completion:completion];
}

- (void)sendText:(NSString *)text toChat:(int64_t)chatId
           thread:(int64_t)threadId replyTo:(int64_t)replyToId
        scheduled:(NSDictionary *)schedulingState
          options:(NSDictionary *)options
      completion:(void (^)(NSDictionary *message))completion {
	NSMutableDictionary *request = [@{
		@"@type"                : @"sendMessage",
		@"chat_id"              : @(chatId),
		@"topic_id"    : TGMessageTopicForThread(self, chatId, threadId),
		@"input_message_content": TGTextOrDiceContent(
				self, chatId, @{@"@type" : @"formattedText", @"text" : text ?: @""}),
	} mutableCopy];

	if (replyToId != 0){
		NSMutableDictionary *replyTo = [@{@"@type" : @"inputMessageReplyToMessage",
										  @"message_id" : @(replyToId)} mutableCopy];
		NSString *quote = options[@"quote"];
		if ([quote isKindOfClass:[NSString class]] && quote.length){
			NSNumber *pos = [options[@"quotePosition"] isKindOfClass:[NSNumber class]]
					? options[@"quotePosition"] : @0;
			NSArray *qEntities = [options[@"quoteEntities"] isKindOfClass:[NSArray class]]
					? options[@"quoteEntities"] : @[];
			replyTo[@"quote"] = @{
				@"@type" : @"inputTextQuote",
				@"text" : @{@"@type" : @"formattedText", @"text" : quote, @"entities" : qEntities},
				@"position" : pos
			};
		}
		request[@"reply_to"] = replyTo;
	}
	if (schedulingState[@"@type"])
		request[@"scheduling_state"] = schedulingState;
	NSDictionary *sendOptions = options[@"@type"] ? options
			: (schedulingState[@"@type"]
					? [TGClient messageSendOptionsSilent:NO schedulingState:schedulingState]
					: nil);
	sendOptions = TGSendOptionsWithEffect(sendOptions, options);
	if (sendOptions[@"@type"])
		request[@"options"] = sendOptions;

	if (!completion){
		[self send:request];
		return;
	}
	[self request:request completion:^(NSDictionary *result){
		completion([result[@"@type"] isEqualToString:@"message"] ? result : nil);
	}];
}

/// The composer's "Add an animated effect" choice rides in `options` as
/// effectId (with disable_notification beside it) and becomes
/// messageSendOptions.effect_id. "suggestedPost" is the offer a post to a
/// channel's direct messages goes with.
static NSDictionary *TGSendOptionsWithEffect(NSDictionary *sendOptions, NSDictionary *options) {
	int64_t effectId = [options[@"effectId"] longLongValue];
	NSDictionary *offer = [options[@"suggestedPost"] isKindOfClass:NSDictionary.class] ? options[@"suggestedPost"] : nil;
	if (effectId <= 0 && !offer)
		return sendOptions;
	NSMutableDictionary *out = [(sendOptions[@"@type"] ? sendOptions
			: [TGClient messageSendOptionsSilent:[options[@"disable_notification"] boolValue]
								 schedulingState:nil]) mutableCopy];
	out[@"effect_id"] = @(effectId);
	if (offer)
		out[@"suggested_post_info"] = offer;
	return out;
}

/// At a wall-clock date. The date is int32 seconds, which is what the
/// request carries.
+ (NSDictionary *)scheduledAtDate:(NSTimeInterval)date {
	return [self scheduledAtDate:date repeatPeriod:0];
}

+ (NSDictionary *)scheduledAtDate:(NSTimeInterval)date repeatPeriod:(NSInteger)seconds {
	return @{@"@type"     : @"messageSchedulingStateSendAtDate",
			 @"send_date" : @((long long)date),
			 @"repeat_period" : @(MAX(0, seconds))};
}

/// messageSendOptions has no optional members in this schema, so every field
/// is written. `scheduling_state` is null for send-now, which is TDLib's own
/// spelling, and a state for a held-back message.
+ (NSDictionary *)messageSendOptionsSilent:(BOOL)silent
						   schedulingState:(NSDictionary *)schedulingState {
	id schedule = schedulingState[@"@type"] ? schedulingState : [NSNull null];
	return @{
		@"@type"            : @"messageSendOptions",
		@"suggested_post_info" : [NSNull null],
		@"disable_notification" : @(silent),
		@"from_background"      : @NO,
		@"protect_content"      : @NO,
		@"allow_paid_broadcast" : @NO,
		@"paid_message_star_count" : @0,
		@"update_order_of_installed_sticker_sets" : @NO,
		@"scheduling_state"     : schedule,
		@"effect_id"            : @0,
		@"sending_id"           : @0,
		@"only_preview"         : @NO,
	};
}

/// The moment the other side is next seen. Private chats only; TDLib
/// refuses it anywhere else, and the error is the answer.
+ (NSDictionary *)scheduledWhenOnline {
	return @{@"@type" : @"messageSchedulingStateSendWhenOnline"};
}

/// What a chat has waiting. The answer is a message list flattened exactly
/// as the history is, so the same rows draw from both.
- (void)scheduledMessagesInChat:(int64_t)chatId
					 completion:(void (^)(NSArray *messages))completion {
	[self request:@{@"@type" : @"getChatScheduledMessages", @"chat_id" : @(chatId)}
	   completion:^(NSDictionary *result){
		NSMutableArray *out = [NSMutableArray array];
		for (NSDictionary *m in result[@"messages"]){
			NSMutableDictionary *flat = [TGFlattenMessage(m) mutableCopy];
			if (!flat)
				continue;
			// A waiting message has no date of its own (0): the time it goes
			// out, and how often it repeats, are in its scheduling state.
			NSDictionary *state = [m[@"scheduling_state"] isKindOfClass:NSDictionary.class]
					? m[@"scheduling_state"] : nil;
			if (state[@"send_date"])
				flat[@"date"] = state[@"send_date"];
			flat[@"repeatPeriod"] = state[@"repeat_period"] ?: @0;
			flat[@"whenOnline"] = @([state[@"@type"] isEqualToString:@"messageSchedulingStateSendWhenOnline"]);
			// A video Telegram is still converting: it has a send_date and no
			// repeat_period, and goes out once the conversion is done.
			flat[@"whenVideoProcessed"] = @([state[@"@type"]
					isEqualToString:@"messageSchedulingStateSendWhenVideoProcessed"]);
			[out addObject:flat];
		}
		if (completion) completion(out);
	}];
}

/// A scheduling state can change while there is nothing to send yet: null
/// sends it now - TDLib's own meaning of the field - and a state moves it.
- (NSDictionary *)markdownParsed:(NSDictionary *)formattedText {
	if (![formattedText isKindOfClass:[NSDictionary class]])
		return formattedText;
	NSDictionary *parsed = [self executeSynchronously:@{
		@"@type" : @"parseMarkdown",
		@"text"  : formattedText,
	}];
	if ([parsed isKindOfClass:[NSDictionary class]] && [parsed[@"@type"] isEqualToString:@"formattedText"])
		return parsed;
	return formattedText;
}

- (NSDictionary *)markdownForEditing:(NSDictionary *)formattedText {
	if (![formattedText isKindOfClass:[NSDictionary class]])
		return formattedText;
	NSDictionary *result = [self executeSynchronously:@{
		@"@type" : @"getMarkdownText",
		@"text"  : formattedText,
	}];
	if ([result isKindOfClass:[NSDictionary class]] && [result[@"@type"] isEqualToString:@"formattedText"])
		return result;
	return formattedText;
}

- (void)sendFormattedText:(NSDictionary *)formattedText toChat:(int64_t)chatId
				   thread:(int64_t)threadId replyTo:(int64_t)replyToId {
	[self sendFormattedText:formattedText toChat:chatId thread:threadId
					replyTo:replyToId schedulingState:nil completion:nil];
}

- (void)sendFormattedText:(NSDictionary *)formattedText toChat:(int64_t)chatId
				   thread:(int64_t)threadId replyTo:(int64_t)replyToId
		  schedulingState:(NSDictionary *)schedulingState
			   completion:(void (^)(NSDictionary *message))completion {
	[self sendFormattedText:formattedText toChat:chatId thread:threadId
					replyTo:replyToId schedulingState:schedulingState
					options:nil completion:completion];
}

- (void)sendFormattedText:(NSDictionary *)formattedText toChat:(int64_t)chatId
				   thread:(int64_t)threadId replyTo:(int64_t)replyToId
		  schedulingState:(NSDictionary *)schedulingState
				  options:(NSDictionary *)options
			   completion:(void (^)(NSDictionary *message))completion {
	NSDictionary *empty = @{@"@type" : @"formattedText", @"text" : @"", @"entities" : @[]};
	NSDictionary *textPayload = [formattedText isKindOfClass:[NSDictionary class]] ? formattedText : empty;

	NSMutableDictionary *request = [@{
		@"@type"                : @"sendMessage",
		@"chat_id"              : @(chatId),
		@"topic_id"    : TGMessageTopicForThread(self, chatId, threadId),
		@"input_message_content": TGTextOrDiceContent(self, chatId, textPayload),
	} mutableCopy];

	if (replyToId != 0){
		NSMutableDictionary *replyTo = [@{@"@type" : @"inputMessageReplyToMessage",
										  @"message_id" : @(replyToId)} mutableCopy];
		NSString *quote = options[@"quote"];
		if ([quote isKindOfClass:[NSString class]] && quote.length){
			NSNumber *pos = [options[@"quotePosition"] isKindOfClass:[NSNumber class]]
					? options[@"quotePosition"] : @0;
			NSArray *qEntities = [options[@"quoteEntities"] isKindOfClass:[NSArray class]]
					? options[@"quoteEntities"] : @[];
			replyTo[@"quote"] = @{
				@"@type" : @"inputTextQuote",
				@"text" : @{@"@type" : @"formattedText", @"text" : quote, @"entities" : qEntities},
				@"position" : pos
			};
		}
		if ([options[@"replyOptionId"] isKindOfClass:NSString.class])
			replyTo[@"poll_option_id"] = options[@"replyOptionId"];
		// A message of another chat is answered by naming that chat too.
		NSNumber *from = [options[@"replyChatId"] isKindOfClass:NSNumber.class] ? options[@"replyChatId"] : nil;
		if (from.longLongValue && from.longLongValue != chatId) {
			replyTo[@"@type"] = @"inputMessageReplyToExternalMessage";
			replyTo[@"chat_id"] = from;
		}
		request[@"reply_to"] = replyTo;
	}
	if (schedulingState[@"@type"])
		request[@"scheduling_state"] = schedulingState;
	NSDictionary *sendOptions = options[@"@type"] ? options
			: (schedulingState[@"@type"]
					? [TGClient messageSendOptionsSilent:NO schedulingState:schedulingState]
					: nil);
	sendOptions = TGSendOptionsWithEffect(sendOptions, options);
	if (sendOptions[@"@type"])
		request[@"options"] = sendOptions;

	if (!completion){
		[self send:request];
		return;
	}
	[self request:request completion:^(NSDictionary *result){
		completion([result[@"@type"] isEqualToString:@"message"] ? result : nil);
	}];
}

/// The edit replaces the whole content, so the preview options the message
/// was sent with (off, above the text, small) go back with it; without them
/// Telegram puts the default preview on.
- (void)editMessage:(int64_t)messageId inChat:(int64_t)chatId formattedText:(NSDictionary *)formattedText {
	NSDictionary *empty = @{@"@type" : @"formattedText", @"text" : @"", @"entities" : @[]};
	NSDictionary *textPayload = [formattedText isKindOfClass:[NSDictionary class]] ? formattedText : empty;

	__weak typeof(self) weakSelf = self;
	[self request:@{@"@type" : @"getMessage", @"chat_id" : @(chatId), @"message_id" : @(messageId)}
	   completion:^(NSDictionary *message){
		NSMutableDictionary *content = [@{
			@"@type" : @"inputMessageText",
			@"text"  : textPayload,
		} mutableCopy];
		NSDictionary *held = [message[@"content"] isKindOfClass:NSDictionary.class] ? message[@"content"] : nil;
		if ([held[@"link_preview_options"] isKindOfClass:NSDictionary.class])
			content[@"link_preview_options"] = held[@"link_preview_options"];
		[weakSelf send:@{
			@"@type"                : @"editMessageText",
			@"chat_id"              : @(chatId),
			@"message_id"           : @(messageId),
			@"input_message_content": content,
		}];
	}];
}

- (void)editMessage:(int64_t)messageId inChat:(int64_t)chatId text:(NSString *)text {
	[self editMessage:messageId inChat:chatId formattedText:TGFormattedText(text)];
}

/// The caption under a picture, a video or a file. A separate request from
/// editing text, which is why only text could be edited before.
/// Replaces the picture itself, keeping the message where it is in the
/// history. The caption travels with it: editMessageMedia takes the whole
/// content, so leaving the caption out would clear it.
/// Several pictures as one message. Their own client sends up to ten; the
/// album is one request, so the pictures arrive together rather than as a
/// run of separate messages that happen to be next to each other.
///
/// Only the first picture carries the caption - TDLib refuses an album where
/// more than one does.
- (void)recentStickersWithCompletion:(void (^)(NSArray *))completion {
	[self request:@{@"@type" : @"getRecentStickers", @"is_attached" : @NO}
	   completion:^(NSDictionary *result){
		NSMutableArray *out = [NSMutableArray array];
		for (NSDictionary *sticker in result[@"stickers"]){
			NSDictionary *info = TGStickerInfo(sticker);
			if (info)
				[out addObject:info];
		}
		if (completion) completion(out);
	}];
}

/// A place that keeps changing, for `seconds` more. The send is answered
/// with the message itself, whose id is what every later edit answers
/// through - the one misstep here is a fire-and-forget send, which leaves
/// the live location orphaned, editable by nobody.
/// The moving pin, moved again, for `seconds` more of its period - and 0 is
/// the stop that takes it off the map. Without the id the edit is refused,
/// because a pin nobody can move is a lie on the map.
@end
