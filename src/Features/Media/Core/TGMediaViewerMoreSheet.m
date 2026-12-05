#import "TGMediaViewer.h"
#import "TGMediaPlayerView.h"
#import "TGMediaStore.h"
#import "TGMediaStore.h"
#import "TGMessageStore.h"
#import "TGSendStore.h"
#import "TGProfileStore.h"
#import "TGDevice.h"
#import "TGSoftVideoPlayer.h"
#import "TGStickerStore.h"
#import "TGSnackbar.h"
#import "TGTheme.h"
#import "TGIcons.h"
#import "UIImage+WebP.h"
#import <CoreMedia/CoreMedia.h>
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import "TGStyle.h"
#import "TGAlertSheet.h"
#import "TGLocalization.h"
#import "TGPopupMenu.h"
#import "TGDevShowcase.h"
#import "TGFileInfoViewController.h"
#import "TGForwardPicker.h"
#import "TGMessageLayout.h"
#import "TGMediaViewerInternal.h"
#import "TGPresent.h"
#import "TGPresentRules.h"


// The chrome sits over the picture rather than beside it, which is what makes
// the picture the whole screen. Both strips fade out on a tap and come back on
// the next one, as theirs do.
static const NSInteger kZoomTag = 0x7001;


/// A view whose whole job is to keep the player layer filling it. A CALayer
/// does not autoresize, and this app rotates - the old movie view had its
/// frame set once too, and came out the wrong shape after a turn.


/// Pages come from chats, profiles and galleries; only a chat message says
/// whether it may leave, and only an explicit NO locks it.

// vim:ft=objc

@implementation TGMediaViewer (TGMediaViewerMoreSheet)

#pragma mark - the More sheet

/// The view controller a share sheet or the forward picker presents from.
/// The viewer is not one - it lives in the window directly - so the top of
/// the window's own stack stands in.
- (UIViewController *)hostController {
	UIWindow *window = self.window ?: [UIApplication sharedApplication].keyWindow;
	UIViewController *top = window.rootViewController;
	while (top.presentedViewController)
		top = top.presentedViewController;
	return top;
}

/// Telegram's gallery keeps file actions behind the header's More button, not
/// behind a hold: the hold is the message menu, this is what can be done with
/// the picture itself.
- (void)moreTapped {
	NSDictionary *m = [self currentItem];
	if (!m)
		return;

	// TDLib's can_be_saved is NO in a protected chat and for one-time media:
	// the picture may be looked at, not shared, saved or copied.
	BOOL saveable = !TGViewerItemLocked(m);
	// TGPopupMenu reads each item's title and destructive flag, so the rows
	// are dictionaries - a plain string crashed on item[@"title"].
	NSMutableArray *choices = [NSMutableArray array];
	void (^add)(NSString *, NSString *) = ^(NSString *title, NSString *icon){
		[choices addObject:@{@"title" : title, @"icon" : icon}];
	};
	BOOL video = [m[@"kind"] isEqualToString:@"messageVideo"];
	NSString *save = video ? @"Save Video" : @"Save Image";
	if (saveable){
		if ([self currentFileId])
			add(save, @"download");
		add(@"Share", @"share");
		if ([m[@"text"] length])
			add(@"Copy", @"copy");
	}
	NSString *setMain = TGLocalized(@"Set as Main Photo");
	if (m[@"profilePhotoId"] && self.index > 0)
		add(setMain, @"gallery");
	if ([self canDeleteCurrent])
		[choices addObject:@{@"title" : @"Delete", @"icon" : @"delete", @"destructive" : @YES}];
	if (!choices.count)
		return;

	// An anchored menu, not an action sheet: iOS 6 has no UIContextMenu, so
	// TGPopupMenu supplies the arrow and the card.
	CGRect bar = [self.navigationBar convertRect:self.navigationBar.bounds toView:self.backdrop];
	CGPoint anchor = TGMenuAnchorUnder(TGBarItemFallbackRect(bar, TGBarSideRight));
	__weak typeof(self) weakSelf = self;
	// The header variant builds the drawn callout; the plain one hands the
	// rows to a bottom action sheet, which is not what the More button is.
	[TGPopupMenu showItems:choices atPoint:anchor inView:self.backdrop
				headerView:nil
				  onChoice:^(NSInteger index, NSString *title){
		TGMediaViewer *me = weakSelf;
		if (!me)
			return;
		if ([title isEqualToString:@"Share"])
			[me shareCurrent];
		else if ([title isEqualToString:@"Copy"])
			[me copyCaption];
		else if ([title isEqualToString:save])
			[me saveCurrent];
		else if ([title isEqualToString:@"Delete"])
			[me deleteCurrentFromDevice];
		else if ([title isEqualToString:setMain])
			[me finishProfilePhotoMakingMain:YES];
	}];
}

- (void)shareCurrent {
	if (TGViewerItemLocked([self currentItem]))
		return;
	UIImage *image = self.originals[@(self.index)];
	if (!image && ![self.placeholderPages containsObject:@(self.index)]){
		UIView *page = self.pages[@(self.index)];
		image = [(UIImageView *)[page viewWithTag:kZoomTag + 1] image];
	}
	if (image){
		[self presentShareItems:@[image]];
		return;
	}

	NSNumber *fileId = [self currentFileId];
	if (!fileId){
		[self copyCaption];
		return;
	}
	__weak typeof(self) weakSelf = self;
	[[TGMediaStore shared] downloadFile:fileId.integerValue completion:^(NSString *path){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGMediaViewer *me = weakSelf;
			if (!me)
				return;
			if (!path.length){
				[TGAlertSheet showMessage:@"An error occurred."
									  title:@"Share" inView:me.backdrop];
				return;
			}
			[me presentShareItems:@[[NSURL fileURLWithPath:path]]];
		});
	}];
}

- (void)presentShareItems:(NSArray *)items {
	UIViewController *top = [self hostController];
	if (!top || !items.count)
		return;
	[TGPresent shareItems:items from:top sourceView:nil];
}

- (void)forwardCurrent {
	NSDictionary *m = [self currentItem];
	int64_t messageId = [m[@"id"] longLongValue];
	int64_t fromChat = self.chatId;
	if (!messageId || !fromChat){
		[TGAlertSheet showMessage:@"An error occurred."
							  title:@"Forward" inView:self.backdrop];
		return;
	}
	UIViewController *top = [self hostController];
	if (!top)
		return;

	TGForwardPicker *picker = [[TGForwardPicker alloc] init];
	__weak typeof(self) weakSelf = self;
	picker.onPicked = ^(int64_t toChatId){
		if (!toChatId)
			return;
		[[TGMessageStore shared] forwardMessages:@[@(messageId)]
								  fromChat:fromChat toChat:toChatId];
		TGMediaViewer *me = weakSelf;
		UIView *host = me.backdrop ?: [UIApplication sharedApplication].keyWindow;
		[TGSnackbar showInView:host text:@"Forward" seconds:2 onCommit:nil];
	};
	[TGPresent presentModal:picker kind:TGModalForm from:top];
}

- (void)copyCaption {
	NSString *caption = [self currentItem][@"text"];
	if (!caption.length){
		[TGAlertSheet showMessage:@"An error occurred."
							  title:@"Copy" inView:self.backdrop];
		return;
	}
	[UIPasteboard generalPasteboard].string = caption;
	[TGSnackbar showInView:self.backdrop text:@"Text copied." seconds:2 onCommit:nil];
}

- (void)addCurrentToDownloads {
	NSNumber *fileId = [self currentFileId];
	NSDictionary *m = [self currentItem];
	if (!fileId || !m)
		return;
	[[TGMediaStore shared] addFileToDownloads:fileId.integerValue
								   inChat:self.chatId
								  message:[m[@"id"] longLongValue]];
	[TGSnackbar showInView:self.backdrop text:@"Saved to Files." seconds:2
				  onCommit:nil];
}

- (void)showFileInfo {
	NSNumber *fileId = [self currentFileId];
	if (!fileId)
		return;
	dispatch_async(dispatch_get_main_queue(), ^{
		[TGFileInfoViewController presentForFile:fileId.integerValue
										fromView:self.backdrop];
	});
}

/// A profile photo leaves the viewer once it is deleted or made the main one:
/// the pages are the old order, and the grid and the pager behind re-read it.
- (void)finishProfilePhotoMakingMain:(BOOL)main {
	int64_t photoId = [[self currentItem][@"profilePhotoId"] longLongValue];
	__weak typeof(self) weakSelf = self;
	void (^done)(BOOL) = ^(BOOL ok){
		TGMediaViewer *me = weakSelf;
		if (!ok){
			[TGAlertSheet showMessage:TGLocalized(@"An error occurred.") title:nil inView:me.backdrop];
			return;
		}
		[me dismiss];
	};
	if (main)
		[[TGProfileStore shared] setMainProfilePhoto:photoId completion:done];
	else
		[[TGProfileStore shared] deleteProfilePhoto:photoId completion:done];
}

- (void)deleteCurrentFromDevice {
	NSDictionary *m = [self currentItem];
	if (m[@"profilePhotoId"]){
		__weak typeof(self) weakSelf = self;
		[TGAlertSheet showConfirm:nil title:TGLocalized(@"Delete Photo") action:TGLocalized(@"Delete")
					  destructive:YES inView:self.backdrop onConfirm:^{
			[weakSelf finishProfilePhotoMakingMain:NO];
		}];
		return;
	}
	int64_t messageId = [m[@"id"] longLongValue];
	if (!messageId || !self.chatId)
		return;
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:TGLocalized(@"Delete Message")
						title:nil
					   action:TGLocalized(@"Delete")
				  destructive:YES
					   inView:self.backdrop
					onConfirm:^{
		TGMediaViewer *me = weakSelf;
		if (!me)
			return;
		[[TGSendStore shared] deleteMessages:@[@(messageId)]
								   inChat:me.chatId revoke:YES];
		[TGSnackbar showInView:me.backdrop
						  text:TGLocalized(@"Message Deleted.") seconds:2 onCommit:nil];
	}];
}


@end
