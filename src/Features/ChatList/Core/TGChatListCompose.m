#import "TGCustomEmojiStore.h"
#import "TGNameWithStatus.h"
#import "TGChatListViewControllerInternal.h"
#import "TGLocalization.h"
#import "TGPerf.h"
#import "TGStatusText.h"
#import "TGStyle.h"
#import "TGAlertSheet.h"
#import "TGDateFormat.h"
#import "TGOptions.h"
#import "TGStoryViewerViewController.h"
#import "TGStoryComposerViewController.h"
#import "TGProfileViewController.h"
#import "TGPasscode.h"
#import "TGPasscodeViewController.h"
#import "TGChatListRowGeometry.h"
#import "TGiPadSplitViewController.h"
#import "TGiPadSimulator.h"
#import "TGPageViewController.h"
#import "TGPresent.h"
#import "TGRows.h"
#import "TGGroupStore.h"
#import "TGContactSort.h"


// Height of the folder pill strip above the chat list (official-style tabs).




@implementation TGChatListViewController (TGChatListCompose)

#pragma mark - compose and links
- (void)openSavedMessages {
	int64_t chatId = [[TGChatListStore shared] savedMessagesChatId];
	if (!chatId)
		return;
#if TG_DEV
	if ([[TGiPadSimulator shared] isActive]) {
		[[TGiPadSplitViewController shared] showChatWithId:chatId
		                                             title:TGLocalized(@"Saved Messages")
		                                           isGroup:NO
		                                           isForum:NO];
		return;
	}
#endif
	if (TGIsPad()) {
		[[TGiPadSplitViewController shared] showChatWithId:chatId
		                                             title:TGLocalized(@"Saved Messages")
		                                           isGroup:NO
		                                           isForum:NO];
		return;
	}
	TGChatViewController *vc = [[TGChatViewController alloc] init];
	vc.chatId = chatId;
	vc.chatTitle = TGLocalized(@"Saved Messages");
	vc.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:vc animated:YES];
}

- (void)composeTapped {
	// Official's pencil opens New Message: New Group and New Channel above
	// the contacts, not a menu of the three.
	__weak typeof(self) weakSelf = self;
	TGContactsViewController *contacts = [[TGContactsViewController alloc] init];
	contacts.title = TGLocalized(@"New Message");
	contacts.hidesBottomBarWhenPushed = YES;
	__weak typeof(contacts) weakContacts = contacts;
	contacts.onNewChannel = ^{
		TGChatListViewController *me = weakSelf;
		if (!me) return;
		[me openNewChannelFormFrom:weakContacts];
	};
	[self.navigationController pushViewController:contacts animated:YES];
}

/// Official New Channel form: Channel Name, optional Description, optional
/// Channel Photo, and Create in the navigation bar.
- (void)openNewChannelFormFrom:(UIViewController *)origin {
	__weak typeof(self) weakSelf = self;
	__block NSString *channelName = @"";
	__block NSString *channelDesc = @"";
	__block NSString *photoPath = nil;

	TGPageTemplate *template = [TGPageTemplate templateWithKind:TGPageKindForm];
	template.title = TGLocalized(@"New Channel");
	template.barActionTitle = TGLocalized(@"Create");
	TGPageViewController *form = [[TGPageViewController alloc] initWithTemplate:template];
	form.hidesBottomBarWhenPushed = YES;
	__weak TGPageViewController *weakForm = form;

	NSMutableDictionary *nameField = TGFieldRow(TGLocalized(@"Channel Name"), @"", ^(NSString *text){
		channelName = text ?: @"";
	});
	NSMutableDictionary *descField = TGFieldRow(TGLocalized(@"Description"), @"", ^(NSString *text){
		channelDesc = text ?: @"";
	});
	__block NSMutableDictionary *photoRow = nil;
	photoRow = [TGAddGlyphRow(TGLocalized(@"Set Channel Photo"), @"camera", ^{
		TGPageViewController *shown = weakForm;
		if (!shown) return;
		[TGPresent pickMediaFrom:shown source:TGMediaSourceLibrary videos:NO
					  sourceView:shown.view onPick:^(NSDictionary *info){
			UIImage *img = info[UIImagePickerControllerEditedImage]
					?: info[UIImagePickerControllerOriginalImage];
			if (!img) return;
			NSData *jpeg = UIImageJPEGRepresentation(img, 0.85f);
			if (!jpeg.length) return;
			NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:
					[NSString stringWithFormat:@"tg_chan_%lld.jpg", (long long)[[NSDate date] timeIntervalSince1970]]];
			if ([jpeg writeToFile:tmp atomically:YES]){
				photoPath = tmp;
				photoRow[TGRowDetail] = TGLocalized(@"Selected");
				[weakForm.tableView reloadData];
			}
		}];
	}) mutableCopy];

	form.sections = @[
		TGSection(nil, nil, @[nameField, photoRow]),
		TGSection(nil, TGLocalized(@"You can provide an optional description for your channel."), @[descField]),
	];
	form.onBarAction = ^{
		NSDictionary *input = TGNewChannelSanitizedInput(channelName, channelDesc);
		TGPageViewController *shown = weakForm;
		if (!input){
			[TGAlertSheet showMessage:TGLocalized(@"Channel Name")
								title:TGLocalized(@"New Channel")
							   inView:shown.view ?: weakSelf.view];
			return;
		}
		NSString *title = input[@"title"];
		NSString *desc = input[@"description"];
		[[TGChatListStore shared] createSupergroupNamed:title
											description:desc
											  isChannel:YES
											 completion:^(int64_t chatId){
			TGChatListViewController *me = weakSelf;
			if (!me || !chatId){
				[TGAlertSheet showMessage:TGLocalized(@"An error occurred.")
									title:TGLocalized(@"New Channel")
								   inView:shown.view ?: me.view];
				return;
			}
			if (photoPath.length)
				[[TGGroupStore shared] setCommunityPhoto:chatId path:photoPath completion:nil];
			TGChatViewController *vc = [[TGChatViewController alloc] init];
			vc.chatId = chatId;
			vc.chatTitle = title;
			vc.hidesBottomBarWhenPushed = YES;
			NSMutableArray *stack = [me.navigationController.viewControllers mutableCopy];
			if (shown) [stack removeObject:shown];
			if (origin) [stack removeObject:origin];
			[stack addObject:vc];
			[me.navigationController setViewControllers:stack animated:YES];
		}];
	};
	[TGPresent openController:form from:origin ?: self];
}

/// A pill switch arms this before asking the folder for its chats; the answer
/// replaces the whole table, and that one swap fades. Spending the flag here
/// is what keeps the periodic reloads from crossfading the list too.

@end
