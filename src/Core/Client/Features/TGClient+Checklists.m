#import "TGClient+Checklists.h"
#import "TGClientInternal.h"
#import "TGClient+FeatureSupport.h"

@implementation TGClient (Checklists)

#pragma mark - checklists

- (void)checklistForMessage:(int64_t)messageId
                     inChat:(int64_t)chatId
                 completion:(void (^)(NSDictionary *, NSString *))completion {
	__weak typeof(self) weakSelf = self;
	[self request:@{
		@"@type"      : @"getMessage",
		@"chat_id"    : @(chatId),
		@"message_id" : @(messageId),
	} completion:^(NSDictionary *message){
		if (!TGFeatureOK(message)){
			if (completion)
				completion(nil, TGFeatureErrorText(message));
			return;
		}
		NSDictionary *content = TGFeatureDict(message[@"content"]);
		if (![content[@"@type"] isEqualToString:@"messageChecklist"]){
			if (completion)
				completion(nil, @"That message has no checklist.");
			return;
		}
		NSDictionary *list = TGFeatureDict(content[@"checklist"]);
		NSMutableArray *tasks = [NSMutableArray array];
		for (NSDictionary *task in TGFeatureArray(list[@"tasks"])){
			id completedBy = task[@"completed_by"];
			BOOL done = completedBy && ![completedBy isKindOfClass:NSNull.class];
			[tasks addObject:@{
				@"id"   : task[@"id"] ?: @(0),
				@"text" : TGFeatureDict(task[@"text"])[@"text"] ?: @"",
				@"done" : @(done),
			}];
		}
		NSDictionary *checklist = @{
			@"title"            : TGFeatureDict(list[@"title"])[@"text"] ?: @"",
			@"tasks"            : tasks,
			@"canAddTasks"      : list[@"can_add_tasks"] ?: @NO,
			@"canMarkTasks"     : list[@"can_mark_tasks_as_done"] ?: @NO,
			@"othersCanAddTasks": list[@"others_can_add_tasks"] ?: @NO,
			@"othersCanMarkTasks": list[@"others_can_mark_tasks_as_done"] ?: @NO,
		};
		weakSelf.checklistCache[@(messageId)] = checklist;
		if (completion)
			completion(checklist, nil);
	}];
}

- (void)editMessageChecklist:(int64_t)messageId
                      inChat:(int64_t)chatId
                       title:(NSString *)title
                       tasks:(NSArray *)tasks
                othersCanAdd:(BOOL)othersCanAdd
              othersCanMark:(BOOL)othersCanMark
                  completion:(void (^)(BOOL, NSString *))completion {
	[self request:@{
		@"@type"      : @"editMessageChecklist",
		@"chat_id"    : @(chatId),
		@"message_id" : @(messageId),
		@"reply_markup": [NSNull null],
		@"checklist"  : [TGClient inputChecklistWithTitle:title
													tasks:tasks
											 othersCanAdd:othersCanAdd
											othersCanMark:othersCanMark],
	} completion:^(NSDictionary *result){
		BOOL ok = TGFeatureOK(result);
		if (ok)
			[self.checklistCache removeObjectForKey:@(messageId)];
		if (completion)
			completion(ok, ok ? nil : TGFeatureErrorText(result));
	}];
}

- (void)addChecklistTasks:(NSArray *)tasks
                toMessage:(int64_t)messageId
                   inChat:(int64_t)chatId
               completion:(void (^)(BOOL, NSString *))completion {
	NSMutableArray *input = [NSMutableArray array];
	for (NSDictionary *task in tasks){
		NSString *text = TGFeatureString(task[@"text"]);
		if (!text.length)
			continue;
		[input addObject:@{
			@"@type" : @"inputChecklistTask",
			@"id"    : @([task[@"id"] integerValue]),
			@"text"  : TGFormattedText(text),
		}];
	}
	if (!input.count){
		if (completion)
			completion(NO, @"No task to add.");
		return;
	}
	[self request:@{
		@"@type"      : @"addChecklistTasks",
		@"chat_id"    : @(chatId),
		@"message_id" : @(messageId),
		@"tasks"      : input,
	} completion:^(NSDictionary *result){
		BOOL ok = TGFeatureOK(result);
		if (ok)
			[self.checklistCache removeObjectForKey:@(messageId)];
		if (completion)
			completion(ok, ok ? nil : TGFeatureErrorText(result));
	}];
}

- (void)markChecklistTasksAsDone:(NSArray *)doneTaskIds
                    notDoneTaskIds:(NSArray *)notDoneTaskIds
                         onMessage:(int64_t)messageId
                            inChat:(int64_t)chatId
                        completion:(void (^)(BOOL, NSString *))completion {
	[self request:@{
		@"@type"                    : @"markChecklistTasksAsDone",
		@"chat_id"                  : @(chatId),
		@"message_id"               : @(messageId),
		@"marked_as_done_task_ids"  : doneTaskIds ?: @[],
		@"marked_as_not_done_task_ids": notDoneTaskIds ?: @[],
	} completion:^(NSDictionary *result){
		BOOL ok = TGFeatureOK(result);
		if (ok)
			[self.checklistCache removeObjectForKey:@(messageId)];
		if (completion)
			completion(ok, ok ? nil : TGFeatureErrorText(result));
	}];
}

- (void)sendChecklist:(NSString *)title
                tasks:(NSArray *)tasks
               toChat:(int64_t)chatId
           completion:(void (^)(BOOL, NSString *))completion {
	NSMutableArray *input = [NSMutableArray array];
	for (NSDictionary *task in tasks){
		NSString *text = TGFeatureString(task[@"text"]);
		if (!text.length)
			continue;
		[input addObject:@{
			@"@type" : @"inputChecklistTask",
			@"id"    : @(0),
			@"text"  : TGFormattedText(text),
		}];
	}
	if (!title.length || !input.count){
		if (completion)
			completion(NO, @"A checklist needs a title and a task.");
		return;
	}
	[self request:@{
		@"@type"                : @"sendMessage",
		@"chat_id"              : @(chatId),
		@"input_message_content": @{
			@"@type"     : @"inputMessageChecklist",
			@"checklist" : [TGClient inputChecklistWithTitle:title
													  tasks:input
											   othersCanAdd:YES
											  othersCanMark:YES],
		},
	} completion:^(NSDictionary *result){
		BOOL ok = TGFeatureOK(result);
		if (completion)
			completion(ok, ok ? nil : TGFeatureErrorText(result));
	}];
}

- (void)sendPoll:(NSDictionary *)draft
          toChat:(int64_t)chatId
      completion:(void (^)(BOOL, NSString *))completion {
	NSDictionary *content = TGInputMessagePoll(draft);
	if (!content){
		if (completion)
			completion(NO, @"Enter a question");
		return;
	}
	[self request:@{@"@type" : @"sendMessage", @"chat_id" : @(chatId),
					@"input_message_content" : content}
	   completion:^(NSDictionary *result){
		BOOL ok = TGFeatureOK(result);
		if (completion)
			completion(ok, ok ? nil : TGFeatureErrorText(result));
	}];
}

@end

/// The poll's or an option's media from the New Poll screen: {kind, path,
/// width, height, duration} for photo, video and document, {kind, latitude,
/// longitude} for location. NSNull when there is none.
id TGInputPollMedia(NSDictionary *media) {
	if (![media isKindOfClass:NSDictionary.class])
		return [NSNull null];
	NSString *kind = TGFeatureString(media[@"kind"]);
	if ([kind isEqualToString:@"location"])
		return @{@"@type" : @"inputPollMediaLocation",
				 @"location" : @{@"@type" : @"location", @"latitude" : media[@"latitude"] ?: @0,
								 @"longitude" : media[@"longitude"] ?: @0, @"horizontal_accuracy" : @0}};
	NSString *path = TGFeatureString(media[@"path"]);
	if (!path.length)
		return [NSNull null];
	NSDictionary *file = @{@"@type" : @"inputFileLocal", @"path" : path};
	NSNumber *width = @([media[@"width"] intValue]), *height = @([media[@"height"] intValue]);
	if ([kind isEqualToString:@"video"])
		return @{@"@type" : @"inputPollMediaVideo",
				 @"video" : @{@"@type" : @"inputVideo", @"video" : file, @"thumbnail" : [NSNull null],
							  @"cover" : [NSNull null], @"start_timestamp" : @0, @"added_sticker_file_ids" : @[],
							  @"duration" : @([media[@"duration"] intValue]), @"width" : width, @"height" : height,
							  @"supports_streaming" : @YES}};
	if ([kind isEqualToString:@"document"])
		return @{@"@type" : @"inputPollMediaDocument",
				 @"document" : @{@"@type" : @"inputDocument", @"document" : file, @"thumbnail" : [NSNull null],
								 @"disable_content_type_detection" : @NO}};
	return @{@"@type" : @"inputPollMediaPhoto",
			 @"photo" : @{@"@type" : @"inputPhoto", @"photo" : file, @"thumbnail" : [NSNull null],
						  @"video" : [NSNull null], @"added_sticker_file_ids" : @[],
						  @"width" : width, @"height" : height}};
}

NSDictionary *TGInputMessagePoll(NSDictionary *draft) {
	NSString *question = [TGFeatureString(draft[@"question"])
			stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
	NSMutableArray *options = [NSMutableArray array];
	for (id text in draft[@"options"]){
		// An option is its text, or {text, media} when it carries a picture.
		NSString *option = [TGFeatureString([text isKindOfClass:NSDictionary.class] ? text[@"text"] : text)
				stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
		if (option.length)
			[options addObject:@{@"@type" : @"inputPollOption", @"text" : TGFormattedText(option),
								 @"media" : TGInputPollMedia([text isKindOfClass:NSDictionary.class] ? text[@"media"] : nil)}];
	}
	if (!question.length || !options.count)
		return nil;
	BOOL quiz = [draft[@"quiz"] boolValue];
	NSDictionary *type = quiz
		? @{@"@type" : @"inputPollTypeQuiz", @"correct_option_ids" : draft[@"correct"] ?: @[],
			@"explanation" : TGFormattedText(TGFeatureString(draft[@"explanation"]) ?: @""),
			@"explanation_media" : [NSNull null]}
		: @{@"@type" : @"inputPollTypeRegular",
			@"allow_adding_options" : @([draft[@"addingOptions"] boolValue])};
	return @{
		@"@type"                     : @"inputMessagePoll",
		@"question"                  : TGFormattedText(question),
		@"options"                   : options,
		@"description"               : TGFormattedText(TGFeatureString(draft[@"description"]) ?: @""),
		@"media"                     : TGInputPollMedia(draft[@"media"]),
		@"is_anonymous"              : @([draft[@"anonymous"] boolValue]),
		@"allows_multiple_answers"   : @([draft[@"multiple"] boolValue]),
		@"allows_revoting"           : @([draft[@"revoting"] boolValue]),
		@"members_only"              : @([draft[@"membersOnly"] boolValue]),
		@"country_codes"             : [draft[@"countryCodes"] isKindOfClass:NSArray.class] ? draft[@"countryCodes"] : @[],
		@"shuffle_options"           : @([draft[@"shuffle"] boolValue]),
		@"hide_results_until_closes" : @([draft[@"hideResults"] boolValue]),
		@"type"                      : type,
		@"open_period"               : @([draft[@"openPeriod"] intValue]),
		@"close_date"                : @([draft[@"closeDate"] intValue]),
		@"is_closed"                 : @NO,
	};
}
