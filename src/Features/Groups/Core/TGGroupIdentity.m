#import "TGGroupSettingsViewController.h"
#import "TGTheme.h"
#import "TGStyle.h"
#import "TGAlertSheet.h"
#import "TGSnackbar.h"
#import "TGContactsViewController.h"
#import "TGChatToolsViewController.h"
#import "TGGroupMemberActions.h"
#import "TGMemberCell.h"
#import "TGProfileViewController.h"
#import "TGIcons.h"
#import "TGGroupCallViewController.h"
#import "TGVideoChatSetupViewController.h"
#import "TGAntiSpamViewController.h"
#import "TGGroupSettingsViewController.h"
#import "TGGroupSwitch.h"
#import "TGGroupSettingsViewControllerInternal.h"
#import "TGGroupStore.h"
#import "TGProfileStore.h"
#import "TGPresent.h"
#import "TGRows.h"
#import "TGAvatarPicker.h"



//
// TGGroupSettingsViewController.m - one screen for everything a group is.
//
// The group profile's More menu used to grow one row per setting: Photo,
// Name, Description, Invite Link, Permissions, Sign Messages, Join to Send,
// All History, Welcome Messages, Direct Messages, Import, Send as, Clear by
// Date, Chat Tools. Each row asked the server what it sat on and answered
// with a sheet. A settings screen can show the value, group the rows by what
// they change, and leave the profile menu for the things a profile does.
//
// The chat id is the only thing the caller passes. Every action here names
// that id directly, so nothing is routed through the profile controller
// behind this screen.
//

/// The rows a section can hold. A switch draws a UISwitch, a member row a
/// face, and everything else a value with a chevron.
typedef NS_ENUM(NSInteger, TGGroupRowKind) {
	TGGroupRowInfo = 0,
	TGGroupRowAction,
	TGGroupRowSwitch,
	TGGroupRowUsername,
	TGGroupRowMember,
};

/// A switch that names the setting it changes, so a reload can rebuild rows
/// without an index pointing at the wrong one.





@implementation TGGroupSettingsViewController (TGGroupIdentity)

#pragma mark - identity

- (void)openGroupCall {
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] chatRecordForChat:self.chatId completion:^(NSDictionary *chat){
		TGGroupSettingsViewController *me = weakSelf;
		if (!me)
			return;
		int32_t callId = [chat[@"video_chat"][@"group_call_id"] intValue];
		TGGroupCallViewController *screen = [[TGGroupCallViewController alloc]
				initWithChatId:me.chatId groupCallId:callId];
		screen.hidesBottomBarWhenPushed = YES;
		[me.navigationController pushViewController:screen animated:YES];
	}];
}

- (void)openVideoChatSetup {
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] chatRecordForChat:self.chatId completion:^(NSDictionary *chat){
		TGGroupSettingsViewController *me = weakSelf;
		if (!me)
			return;
		int32_t callId = [chat[@"video_chat"][@"group_call_id"] intValue];
		TGVideoChatSetupViewController *screen = [[TGVideoChatSetupViewController alloc]
				initWithChatId:me.chatId groupCallId:callId];
		screen.hidesBottomBarWhenPushed = YES;
		[me.navigationController pushViewController:screen animated:YES];
	}];
}

/// Whoever may change the info gets official's edit form: the picture, the name
/// and the description on top, saved by Done.
- (BOOL)editsIdentity {
	return self.canManage && self.canChangeInfo;
}

- (NSArray *)identitySections:(NSString *)photoTitle name:(NSString *)nameTitle {
	__weak typeof(self) weakSelf = self;
	NSMutableDictionary *photo = TGRow(TGKindPhoto, @"");
	photo[TGRowImage] = self.pickedPhoto ?: [TGIcons avatarWithInitials:
			[TGIcons initialsForTitle:self.chatTitle ?: @""] size:TGMetricProfileAvatar
														   colourId:self.chatId];
	photo[TGRowBusy] = @(self.pickedPhoto != nil);
	photo[TGRowAccessoryTitle] = photoTitle;
	photo[TGRowAccessoryTap] = ^{ [weakSelf editPhoto]; };
	NSDictionary *chatPhoto = [self.chat[@"photo"] isKindOfClass:NSDictionary.class]
			? self.chat[@"photo"] : nil;
	NSInteger fileId = [chatPhoto[@"small"][@"id"] integerValue];
	if (fileId && !self.pickedPhoto)
		photo[TGRowImageLoader] = ^(UIImageView *view){
			[[TGProfileStore shared] downloadFile:fileId priority:TGDownloadPriorityAvatar
									   completion:^(NSString *path){
				[TGIcons loadImageAtPath:path into:view];
			}];
		};
	NSMutableDictionary *name = TGFieldRow(nameTitle, self.editedName ?: self.chatTitle,
			^(NSString *text){ weakSelf.editedName = text; });
	name[TGRowFieldIdentifier] = @"name";
	name[TGRowFieldMaxLength] = @128;
	NSMutableArray *rows = [@[name] mutableCopy];
	if ([self isSupergroupChat] || [self isChannelChat]){
		NSMutableDictionary *about = TGMultilineFieldRow(@"Description",
				self.editedDescription ?: self.descriptionText,
				^(NSString *text){ weakSelf.editedDescription = text; });
		about[TGRowFieldIdentifier] = @"about";
		about[TGRowFieldMaxLength] = @255;
		[rows addObject:about];
	}
	return @[TGSection(nil, nil, @[photo]), TGSection(nil, nil, rows)];
}

- (void)closeForm {
	[TGPresent closeInPlace:self];
}

/// Only what was touched is sent; the form stays open with the refusal if
/// Telegram does not take it.
- (void)saveIdentity {
	[self.view endEditing:YES];
	NSString *name = [self.editedName stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (self.editedName && !name.length){
		[self focusFieldWithIdentifier:@"name"];
		return;
	}
	__weak typeof(self) weakSelf = self;
	void (^description)(void) = ^{
		TGGroupSettingsViewController *me = weakSelf;
		NSString *text = me.editedDescription;
		if (!text || [text isEqualToString:me.descriptionText ?: @""]){
			[me closeForm];
			return;
		}
		[[TGGroupStore shared] setChat:me.chatId description:text
							completion:^(BOOL ok){ [weakSelf identitySaved:ok then:^{ [weakSelf closeForm]; }]; }];
	};
	self.savingIdentity = YES;
	[self updateEditButton];
	if (!name || [name isEqualToString:self.chatTitle ?: @""]){
		description();
		return;
	}
	[[TGGroupStore shared] setChat:self.chatId title:name
						completion:^(BOOL ok){ [weakSelf identitySaved:ok then:description]; }];
}

- (void)identitySaved:(BOOL)ok then:(void (^)(void))next {
	if (ok){
		next();
		return;
	}
	self.savingIdentity = NO;
	[self updateEditButton];
	[TGAlertSheet showMessage:@"An error occurred." title:nil inView:[self alertHost]];
}

- (void)editPhoto {
	__weak typeof(self) weakSelf = self;
	[TGAvatarPicker pickFrom:self sourceView:nil onRemove:nil onPick:^(NSString *path, UIImage *still){
		TGGroupSettingsViewController *me = weakSelf;
		if (!me)
			return;
		me.pickedPhoto = still;   // shown while it uploads
		me.uploadingPhoto = path;
		[me rebuild];
		[[TGGroupStore shared] setChat:me.chatId photoAtPath:path completion:^(BOOL ok){
			TGGroupSettingsViewController *me = weakSelf;
			me.pickedPhoto = nil;
			me.uploadingPhoto = nil;
			if (ok)
				me.hasPhoto = YES;
			[me rebuild];
			if (!ok){
				[TGAlertSheet showMessage:@"An error occurred."
									title:@"Set Group Photo" inView:[me alertHost]];
				return;
			}
			[TGSnackbar showInView:me.view text:@"Group photo updated"
						   seconds:2 onCommit:nil];
		}];
	}];
}

- (void)chooseMainTab {
	NSArray *names = @[@"posts", @"media", @"files", @"links", @"music",
					   @"voice", @"gifs"];
	NSArray *titles = @[@"Posts", @"Media", @"Files", @"Links", @"Music",
						@"Voice", @"GIFs"];
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:titles title:@"Set as Main Tab" destructiveIndex:-1
					   inView:[self alertHost] onChoice:^(NSInteger index){
		NSString *tab = names[(NSUInteger)index];
		[[TGProfileStore shared] setSupergroupMainProfileTab:tab inChat:weakSelf.chatId
				completion:^(BOOL ok, NSString *error){
			TGGroupSettingsViewController *me = weakSelf;
			if (!ok){
				[me showRefusal:error title:@"Set as Main Tab"];
				return;
			}
			NSMutableDictionary *changed = [me.settings mutableCopy];
			changed[@"mainTab"] = tab;
			me.settings = changed;
			[me rebuild];
		}];
	}];
}

- (void)confirmUpgrade {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:@"To go over the limit and get additional features, upgrade to a supergroup:"
						 title:@"Upgrade to supergroup"
						action:@"Upgrade"
				   destructive:NO
						inView:[self alertHost]
					 onConfirm:^{
		[[TGGroupStore shared] upgradeGroupToSupergroup:weakSelf.chatId
										 completion:^(int64_t newChatId){
			TGGroupSettingsViewController *me = weakSelf;
			if (!newChatId){
				[TGAlertSheet showMessage:@"An error occurred."
										  title:@"Upgrade" inView:[me alertHost]];
				return;
			}
			UINavigationController *nav = me.navigationController;
			[nav popToRootViewControllerAnimated:YES];
			[TGAlertSheet showMessage:@"This group was upgraded to a supergroup"
								  title:@"Upgrade to supergroup"
								 inView:(nav.view ?: me.view)];
		}];
	}];
}


@end
