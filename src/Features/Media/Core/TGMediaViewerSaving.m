#import "TGMediaViewer.h"
#import "TGMediaPlayerView.h"
#import "TGMediaStore.h"
#import "TGMediaStore.h"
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
#import "TGDevShowcase.h"
#import "TGFileInfoViewController.h"
#import "TGForwardPicker.h"
#import "TGMessageLayout.h"
#import "TGMediaViewerInternal.h"
#import "TGPresent.h"
#import "TGWebPageMedia.h"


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

@implementation TGMediaViewer (TGMediaViewerSaving)

#pragma mark - saving

/// The flattened message on screen, or nil past the ends of the album.
- (NSDictionary *)currentItem {
	if (self.index < 0 || self.index >= (NSInteger)self.items.count)
		return nil;
	return self.items[self.index];
}

/// The file behind the page: a document for a video, the largest photo
/// otherwise. Fixture ids are negative and have no file to act on.
- (NSNumber *)currentFileId {
	NSDictionary *m = [self currentItem];
	// A photo carries docId 0: taken first, it hid Save and the stickers' packs.
	NSNumber *fileId = m ? [self fileIdForItem:m] : nil;
	if (![fileId isKindOfClass:NSNumber.class] || fileId.longLongValue <= 0)
		return nil;
	return fileId;
}

- (BOOL)currentHasFile {
	return [self currentItem][@"webFile"] || [self currentFileId];
}

- (void)fileOfItem:(NSDictionary *)item completion:(void (^)(NSString *path))done {
	if ([item[@"devPath"] length]){
		done(item[@"devPath"]);
		return;
	}
	TGWebMediaFile *web = item[@"webFile"];
	if (web){
		[web fetch:done];
		return;
	}
	NSNumber *fileId = [self fileIdForItem:item];
	if (fileId)
		[[TGMediaStore shared] downloadFile:fileId.integerValue completion:done];
	else
		done(nil);
}

/// Holding the picture offers what belongs to the file rather than to the
/// message: a place in the download list their Download Manager reads, and
/// the local copy going away. Both have to name the chat and the message, so
/// the viewer is the only place that has all three.
- (void)mediaHeld:(UILongPressGestureRecognizer *)hold {
	if (hold.state != UIGestureRecognizerStateBegan)
		return;
	NSNumber *fileId = [self currentFileId];
	if (!fileId)
		return;
	NSDictionary *m = [self currentItem];

	NSMutableArray *choices = [NSMutableArray arrayWithObjects:@"Downloads",
							   @"File", nil];
	if ([self canDeleteCurrent])
		[choices addObject:@"Delete"];
	// Media that other stickers were attached to knows which packs they came
	// from; TDLib answers that by the media file's own id.
	if ([m[@"hasStickers"] boolValue])
		[choices addObject:@"Stickers"];

	__weak typeof(self) weakSelf = self;
	[TGPresent showMenu:TGMenuItems(choices, [self canDeleteCurrent] ? 2 : -1) atPoint:[hold locationInView:self.backdrop]
				 inView:self.backdrop onChoice:^(NSInteger index, NSString *title){
		TGMediaViewer *me = weakSelf;
		UIView *host = me.backdrop ?: [UIApplication sharedApplication].keyWindow;
		NSString *what = choices[(NSUInteger)index];
		if ([what isEqualToString:@"Stickers"]){
			[me showStickerPacksOfFile:fileId.integerValue];
			return;
		}
		if ([what isEqualToString:@"File"]){
			// The action sheet must be gone before the info sheet presents.
			dispatch_async(dispatch_get_main_queue(), ^{
				[TGFileInfoViewController presentForFile:fileId.integerValue fromView:host];
			});
			return;
		}
		if ([what isEqualToString:@"Downloads"]){
			[[TGMediaStore shared] addFileToDownloads:fileId.integerValue
											inChat:me.chatId
										   message:[m[@"id"] longLongValue]];
			[TGSnackbar showInView:host text:@"Saved to Files." seconds:2 onCommit:nil];
			return;
		}
		[me deleteCurrentFromDevice];
	}];
}

/// The packs the stickers on this media belong to, with the packs this
/// account does not have offered for install.
- (void)showStickerPacksOfFile:(NSInteger)fileId {
	__weak typeof(self) weakSelf = self;
	[[TGStickerStore shared] attachedStickerSetsOfFile:fileId completion:^(NSArray *sets){
		TGMediaViewer *me = weakSelf;
		UIView *host = me.backdrop ?: [UIApplication sharedApplication].keyWindow;
		NSArray *list = [sets isKindOfClass:NSArray.class] ? sets : @[];
		if (!list.count){
			[TGAlertSheet showMessage:@"An error occurred."
								  title:@"Stickers" inView:host];
			return;
		}
		NSMutableArray *rows = [NSMutableArray array];
		for (NSDictionary *set in list){
			NSString *title = [set[@"title"] length] ? set[@"title"] : @"Stickers";
			NSString *state = [set[@"installed"] boolValue] ? @"" : @"  ·  tap to add";
			[rows addObject:[NSString stringWithFormat:@"%@%@", title, state]];
		}
		[TGPresent showList:rows title:@"Stickers" destructiveIndex:-1
			from:[TGPresent topControllerFrom:nil] onPick:^(NSInteger index){
			NSDictionary *set = list[(NSUInteger)index];
			if ([set[@"installed"] boolValue])
				return;
			[[TGStickerStore shared] setStickerSet:set[@"id"] installed:YES archived:NO];
			[TGSnackbar showInView:host text:@"Stickers Added" seconds:2 onCommit:nil];
		}];
	}];
}

- (void)saveCurrent {
	NSDictionary *item = [self currentItem];
	if (TGViewerItemLocked(item))
		return;
	BOOL isVideo = [item[@"kind"] isEqualToString:@"messageVideo"];
	if (isVideo){
		if (![self currentHasFile])
			return;
		__weak typeof(self) weakSelf = self;
		[self fileOfItem:item completion:^(NSString *path){
			dispatch_async(dispatch_get_main_queue(), ^{
				TGMediaViewer *me = weakSelf;
				if (!me)
					return;
				if (!path.length){
					[TGAlertSheet showMessage:@"An error occurred."
										  title:@"Save" inView:me.backdrop];
					return;
				}
				UISaveVideoAtPathToSavedPhotosAlbum(path, me,
						@selector(video:didFinishSavingWithError:contextInfo:), NULL);
			});
		}];
		return;
	}

	// Save the file on disk, not the screen-fitted decode: the old path wrote
	// a 320-wide copy of a 1080 photo into the camera roll.
	if ([self currentHasFile]){
		__weak typeof(self) weakSelf = self;
		[self fileOfItem:item completion:^(NSString *path){
			dispatch_async(dispatch_get_main_queue(), ^{
				TGMediaViewer *me = weakSelf;
				if (!me)
					return;
				UIImage *image = path.length ? [UIImage imageWithContentsOfFile:path] : nil;
				if (!image){
					[TGAlertSheet showMessage:TGLocalized(@"An error occurred.")
										title:TGLocalized(@"Save") inView:me.backdrop];
					return;
				}
				UIImageWriteToSavedPhotosAlbum(image, me,
						@selector(image:didFinishSavingWithError:contextInfo:), NULL);
			});
		}];
		return;
	}

	UIImage *image = self.originals[@(self.index)];
	if (!image && ![self.placeholderPages containsObject:@(self.index)]){
		UIView *page = self.pages[@(self.index)];
		image = [(UIImageView *)[page viewWithTag:kZoomTag + 1] image];
	}
	if (!image)
		return;
	UIImageWriteToSavedPhotosAlbum(image, self,
			@selector(image:didFinishSavingWithError:contextInfo:), NULL);
}

- (void)video:(NSString *)path didFinishSavingWithError:(NSError *)error
   contextInfo:(void *)contextInfo {
	[TGSnackbar showInView:(self.backdrop ?: [UIApplication sharedApplication].keyWindow)
					  text:(error ? @"An error occurred." : @"Video Saved") seconds:2 onCommit:nil];
}

- (void)image:(UIImage *)image didFinishSavingWithError:(NSError *)error
  contextInfo:(void *)contextInfo {
	// The viewer is an NSObject, not a view: passing it here asked a plain
	// object for its bounds and brought the app down the moment a picture
	// finished saving. Its backdrop is the view on screen.
	[TGSnackbar showInView:(self.backdrop ?: [UIApplication sharedApplication].keyWindow)
					  text:(error ? @"An error occurred." : @"Image Saved") seconds:2 onCommit:nil];
}

- (void)dealloc {
	self.navigationBar.delegate = nil;
	self.pager.delegate = nil;
	[self restoreSource];
	[self.movieTimer invalidate];
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}


@end
