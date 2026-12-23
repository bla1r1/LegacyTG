//
// TGChatPollOptionMenu.m - holding one answer of a poll (official
// ChatControllerOpenPollContextMenu): vote, reply to it, copy, link, remove.
//
#import "TGChatViewControllerInternal.h"
#import "TGAlertSheet.h"
#import "TGLocalization.h"
#import "TGMessageStore.h"
#import "TGPollPresentation.h"
#import "TGProfileStore.h"
#import "TGSnackbar.h"

@implementation TGChatViewController (TGChatPollOptionMenu)

/// The answer under the finger, NSNotFound beside them all.
- (NSInteger)pollOptionAtPoint:(CGPoint)point inRow:(NSIndexPath *)path {
	UIView *cell = [self.table cellForRowAtIndexPath:path];
	UIView *view = [cell hitTest:[self.table convertPoint:point toView:cell] withEvent:nil];
	for (; view && view != cell; view = view.superview)
		if (view.tag >= 0x9100 && view.tag < 0x9200 && [view isKindOfClass:UIButton.class])
			return view.tag - 0x9100;
	return NSNotFound;
}

- (BOOL)showPollOptionMenuAtPoint:(CGPoint)point inRow:(NSIndexPath *)path {
	NSInteger index = [self pollOptionAtPoint:point inRow:path];
	if (index == NSNotFound || path.row >= (NSInteger)self.messages.count)
		return NO;
	return [self showMenuOfPollOption:index inMessage:self.messages[(NSUInteger)path.row]];
}

- (BOOL)showMenuOfPollOption:(NSInteger)index inMessage:(NSDictionary *)m {
	NSDictionary *poll = [m[@"poll"] isKindOfClass:NSDictionary.class] ? m[@"poll"] : nil;
	NSArray *options = [m[@"pollOptions"] isKindOfClass:NSArray.class] ? m[@"pollOptions"] : @[];
	int64_t messageId = [m[@"id"] longLongValue];
	if (!poll || index < 0 || index >= (NSInteger)options.count || messageId <= 0 || [m[@"sending"] boolValue])
		return NO;
	int64_t chatId = self.chatId;
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] messagePropertiesForChat:chatId messageId:messageId completion:^(NSDictionary *allowed){
		dispatch_async(dispatch_get_main_queue(), ^{
			[weakSelf showMenuOfPollOption:options[(NSUInteger)index] index:index poll:poll message:m allowed:allowed];
		});
	}];
	return YES;
}

- (void)showMenuOfPollOption:(NSDictionary *)option index:(NSInteger)index poll:(NSDictionary *)poll
					 message:(NSDictionary *)m allowed:(NSDictionary *)allowed {
	int64_t messageId = [m[@"id"] longLongValue], chatId = self.chatId;
	int64_t myId = [[TGProfileStore shared].me[@"id"] longLongValue];
	NSString *optionId = [option[@"id"] isKindOfClass:NSString.class] ? option[@"id"] : @"";
	NSString *text = TGPollOptionText([poll[@"options"] objectAtIndex:(NSUInteger)index]);
	__weak typeof(self) weakSelf = self;
	NSMutableArray *titles = [NSMutableArray array];
	NSMutableArray *actions = [NSMutableArray array];
	void (^add)(NSString *, void (^)(void)) = ^(NSString *title, void (^run)(void)){
		[titles addObject:title];
		[actions addObject:[run copy]];
	};

	NSArray *votes = TGPollVotesAfterToggle(poll, index);
	if (votes)
		add(TGLocalized([option[@"is_chosen"] boolValue] ? @"Retract Vote" : @"Vote"), ^{
			[[TGMessageStore shared] votePoll:messageId inChat:chatId options:votes];
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [weakSelf reload]; });
		});
	if ([allowed[@"can_be_replied"] boolValue] && optionId.length)
		add(TGLocalized(@"Reply to Option"), ^{
			TGChatViewController *me = weakSelf;
			me.replyToId = messageId;
			me.replyToChatId = 0;
			me.editingId = 0;
			me.replyQuoteText = nil;
			me.replyOptionId = optionId;
			[me showComposeBanner:[m[@"outgoing"] boolValue] ? TGLocalized(@"You")
					: ([[TGMessageStore shared] nameForUserId:[m[@"senderId"] longLongValue]] ?: me.chatTitle ?: @"")
						 subtitle:text];
			[me.input becomeFirstResponder];
		});
	if ([allowed[@"can_be_copied"] boolValue])
		add(TGLocalized(@"Copy"), ^{
			[UIPasteboard generalPasteboard].string = text;
			[TGSnackbar showInView:weakSelf.view text:TGLocalized(@"Text copied to clipboard") seconds:2 onCommit:nil];
		});
	if ([allowed[@"can_get_link"] boolValue] && optionId.length)
		add(TGLocalized(@"Copy Link"), ^{
			[[TGMessageStore shared] linkToMessage:messageId inChat:chatId pollOption:optionId completion:^(NSString *link){
				dispatch_async(dispatch_get_main_queue(), ^{
					if (link.length)
						[UIPasteboard generalPasteboard].string = link;
					[TGSnackbar showInView:weakSelf.view text:TGLocalized(link.length ? @"Link copied to clipboard" : @"An error occurred.")
								   seconds:2 onCommit:nil];
				});
			}];
		});
	NSInteger remove = -1;
	NSString *added = TGPollOptionAddedText(option, myId, ^NSString *(NSDictionary *sender){
		return [sender[@"user_id"] longLongValue] ? [[TGMessageStore shared] nameForUserId:[sender[@"user_id"] longLongValue]]
				: [[TGMessageStore shared] titleForChat:[sender[@"chat_id"] longLongValue]];
	});
	// Who may remove an answer is the server's rule; the refusal is shown.
	BOOL own = [m[@"outgoing"] boolValue] || [option[@"author"][@"user_id"] longLongValue] == myId;
	if (added && own && ![poll[@"isClosed"] boolValue] && optionId.length) {
		remove = (NSInteger)titles.count;
		add(TGLocalized(@"Remove"), ^{
			[[TGMessageStore shared] deletePollOption:optionId ofMessage:messageId inChat:chatId completion:^(BOOL ok){
				if (!ok && weakSelf)
					[TGAlertSheet showMessage:TGLocalized(@"An error occurred.") title:nil inView:weakSelf.view];
			}];
		});
	}
	if (titles.count)
		[TGAlertSheet showChoices:titles title:text message:added destructiveIndex:remove inView:self.view
						 onChoice:^(NSInteger picked){
			if (picked >= 0 && picked < (NSInteger)actions.count)
				((void (^)(void))actions[(NSUInteger)picked])();
		}];
}

@end
