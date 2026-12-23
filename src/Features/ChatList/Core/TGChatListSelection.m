#import "TGCustomEmojiStore.h"
#import "TGChatViewController.h"
#import "TGGiftAuctionViewController.h"
#import "TGNameWithStatus.h"
#import "TGChatListViewControllerInternal.h"
#import "TGDMTopicsViewController.h"
#import "TGPerf.h"
#import "TGPresent.h"
#import "TGEditProfileViewController.h"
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
#import "TGSettingsViewController.h"
#import "TGSettingsViewControllerInternal.h"
#import "TGStarsViewController.h"
#import "TGiPadSplitViewController.h"
#import "TGiPadSimulator.h"


// Height of the folder pill strip above the chat list (official-style tabs).




@implementation TGChatListViewController (TGChatListSelection)

#pragma mark - selection
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	if (self.editingChats){
		// The table draws the left selection control; a second blue tick on
		// the right was ours, not official.
		[self refreshEditToolbar];
		[self refreshListTitleView];
		return;
	}

	BOOL isPadMode = TGIsPad();
#if TG_DEV
	if ([[TGiPadSimulator shared] isActive]) isPadMode = YES;
#endif
	if (!isPadMode) {
		[tableView deselectRowAtIndexPath:indexPath animated:YES];
	}

	NSArray *header = [self headerRows];
	if (indexPath.row < (NSInteger)header.count){
		if ([header[indexPath.row] isEqualToString:@"notice"])
			[self openNotice];
		else if ([header[indexPath.row] isEqualToString:@"archive"])
			[self openArchive];
		else
			[self openSavedMessages];
		return;
	}

	NSDictionary *c = [self visibleChats][indexPath.row - header.count];
	NSLog(@"open chat: group=%@ forum=%@", c[@"isGroup"], c[@"isForum"] ?: @"(absent)");
	double pushStart = TGPerfNow();
	[self openChatInfo:c];
	// An open that feels instant lands its screen inside two frames; over
	// that the tap reads as nothing happening.
	TGPerfReport("chat open", "push", pushStart, 66.0);
}

/// What official asks over the chats instead of a notice: a login email, then
/// hiding the chats of strangers. Each once a launch.
- (void)askSuggestedQuestion {
	static NSMutableSet *asked = nil;
	if (!asked)
		asked = [NSMutableSet set];
	if (!self.isViewLoaded || !self.view.window || self.presentedViewController)
		return;
	NSArray *rows = [TGChatListStore shared].suggestedActions;
	NSDictionary *email = TGSuggestedAction(rows, @"suggestedActionSetLoginEmailAddress");
	NSDictionary *archive = TGSuggestedAction(rows, @"suggestedActionEnableArchiveAndMuteNewChats");
	NSDictionary *action = email ?: archive;
	if (!action || [asked containsObject:action[@"@type"]])
		return;
	[asked addObject:action[@"@type"]];
	__weak typeof(self) weakSelf = self;
	NSString *text = email
			? TGLocalized(@"You will receive Telegram login codes via email and not SMS. Please enter an email address to which you have access.")
			: [TGLocalized(@"You are receiving lots of new chats from users who are not in your Contact List. Do you want to have such chats **automatically muted** and **archived**?")
					stringByReplacingOccurrencesOfString:@"**" withString:@""];
	[TGAlertSheet showAlertActions:@[TGLocalized(@"Cancel"), email ? TGLocalized(@"Continue") : TGLocalized(@"Go to Settings")]
							 title:email ? TGLocalized(@"Login Email") : TGLocalized(@"Hide new chats?")
						   message:text inView:self.view onAction:^(NSInteger index){
		if (!email || [email[@"can_be_hidden"] boolValue])
			[[TGChatListStore shared] hideSuggestedAction:action];
		if (index == 1)
			[weakSelf openPrivacySettingsThen:^(TGSettingsViewController *settings){
				if (email)
					[settings showLoginEmailFlow];
			}];
	}];
}

- (void)openPrivacySettingsThen:(void (^)(TGSettingsViewController *settings))then {
	TGSettingsViewController *settings = [[TGSettingsViewController alloc] init];
	settings.page = TGSettingsPagePrivacy;
	settings.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:settings animated:YES];
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)),
			dispatch_get_main_queue(), ^{ then(settings); });
}

/// The notice's tap, as official: the password setup, or the Premium
/// subscription page TDLib names.
- (void)openNotice {
	NSDictionary *notice = TGChatListNotice([TGChatListStore shared].suggestedActions);
	if ([notice[@"kind"] isEqualToString:@"setupPassword"]){
		[self openPrivacySettingsThen:^(TGSettingsViewController *settings){ [settings showTwoStepState]; }];
	} else if ([@[@"setupBirthday", @"setupPhoto"] containsObject:notice[@"kind"] ?: @""]){
		[TGPresent openInPlace:[[TGEditProfileViewController alloc] init] from:self];
	} else if ([notice[@"kind"] isEqualToString:@"starsNeeded"]){
		[TGPresent openController:[[TGStarsViewController alloc] initWithStyle:UITableViewStyleGrouped] from:self];
	} else if ([notice[@"kind"] isEqualToString:@"auctions"]){
		[TGPresent openController:[TGGiftAuctionViewController screenForAuctions:notice[@"auctions"]] from:self];
	} else if ([notice[@"url"] length]){
		[TGChatViewController openLink:notice[@"url"] from:self];
	}
}

/// The one place a chat dictionary becomes a screen: the forum check is what
/// decides a topics list from a plain chat, and both push the same way.
- (void)openChatInfo:(NSDictionary *)c {
	int64_t chatId = [c[@"id"] longLongValue];
	NSString *title = c[@"title"];
	BOOL isGroup = [c[@"isGroup"] boolValue];
	BOOL isForum = [c[@"isForum"] boolValue];

#if TG_DEV
	if ([[TGiPadSimulator shared] isActive]) {
		[[TGiPadSplitViewController shared] showChatWithId:chatId
		                                             title:title
		                                           isGroup:isGroup
		                                           isForum:isForum];
		return;
	}
#endif
	if (TGIsPad()) {
		[[TGiPadSplitViewController shared] showChatWithId:chatId
		                                             title:title
		                                           isGroup:isGroup
		                                           isForum:isForum];
		return;
	}

	if (isForum){
		TGTopicsViewController *topics = [[TGTopicsViewController alloc] init];
		topics.chatId = chatId;
		topics.chatTitle = title;
		topics.hidesBottomBarWhenPushed = YES;
		[self.navigationController pushViewController:topics animated:YES];
		return;
	}
	if ([c[@"isMonoforum"] boolValue] || [c[@"isDirectMessages"] boolValue]) {
		TGDMTopicsViewController *dm = [[TGDMTopicsViewController alloc] init];
		dm.chatId = chatId;
		dm.chatTitle = title;
		dm.hidesBottomBarWhenPushed = YES;
		[self.navigationController pushViewController:dm animated:YES];
		return;
	}

	TGChatViewController *vc = [[TGChatViewController alloc] init];
	vc.chatId = chatId;
	vc.chatTitle = title;
	vc.isGroup = isGroup;
	vc.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:vc animated:YES];
}

/// The system's caption is grey on grey over a dark list, which is what
/// this screen had: every other list styles its own.


@end
