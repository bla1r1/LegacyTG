//
// TGDevVideoNote.m - see TGDevVideoNote.h.
//
#import "TGDevVideoNote.h"

#if TG_DEV

#import "TGVideoNoteRecorder.h"
#import "TGVideoNoteViewController.h"
#import "TGChatViewController.h"
#import <QuartzCore/QuartzCore.h>

void TGDevVideoNote(NSString *step, UITabBarController *tabs) {
	static TGVideoNoteViewController *recorder;
	if (step.length > 1){
		TGVideoNoteRecorder *notes = [TGVideoNoteRecorder shared];
		if ([step isEqualToString:@"pause"])
			[notes pause];
		else if ([step isEqualToString:@"resume"])
			[notes resume];
		else if ([step isEqualToString:@"cancel"]){
			[recorder performSelector:NSSelectorFromString(@"cancelTapped")];
			recorder = nil;
		}
		else if ([step isEqualToString:@"stop"]){
			[notes stopWithProgress:nil completion:^(NSString *path, NSTimeInterval seconds){
				NSLog(@"videonote stopped: %@ %.1f s", path.lastPathComponent, seconds);
			}];
			[recorder performSelector:NSSelectorFromString(@"dismiss")];
			recorder = nil;
		}
		return;
	}
	// In a chat this is the chat's own start, so what comes after a
	// cancel or a send can be checked as well. The mode is only set on
	// this controller, not written down as the user's choice.
	UINavigationController *shown = (UINavigationController *)tabs.selectedViewController;
	UIViewController *top = [shown isKindOfClass:UINavigationController.class]
			? shown.topViewController : nil;
	if ([top isKindOfClass:[TGChatViewController class]]){
		[top setValue:@YES forKey:@"videoNoteMode"];
		[top performSelector:NSSelectorFromString(@"recordStart")];
		return;
	}
	if (!tabs || ![[TGVideoNoteRecorder shared] start])
		return;
	UIView *hostView = tabs.view;
	CGRect covered = [hostView convertRect:[UIScreen mainScreen].applicationFrame fromView:nil];
	UIGraphicsBeginImageContextWithOptions(covered.size, YES, 0.0f);
	CGContextTranslateCTM(UIGraphicsGetCurrentContext(), -covered.origin.x, -covered.origin.y);
	[hostView.layer renderInContext:UIGraphicsGetCurrentContext()];
	UIImage *background = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	recorder = [[TGVideoNoteViewController alloc]
			initWithChatId:-7777777LL threadId:0 background:background];
	recorder.overlayFrame = [hostView convertRect:[UIScreen mainScreen].applicationFrame
										 fromView:nil];
	[hostView addSubview:recorder.view];
}

#endif
