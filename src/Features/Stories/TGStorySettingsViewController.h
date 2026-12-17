//
// TGStorySettingsViewController - the chats whose story notifications differ
// from the account default, and the per-chat switch the server reports.
//
#import <Foundation/Foundation.h>

/// One exception's row, without its tap.
static inline NSMutableDictionary *TGStoryExceptionRow(NSDictionary *chat) {
	NSMutableDictionary *row = [@{
		@"title" : chat[@"title"] ?: @"Chat",
		@"opens" : @YES,
	} mutableCopy];
	if ([chat[@"muteStories"] boolValue])
		row[@"detail"] = @"Notifications are muted.";
	return row;
}

#ifndef TGROW_MODELS_ONLY
#import <UIKit/UIKit.h>
#import "TGRowsViewController.h"

@interface TGStorySettingsViewController : TGRowsViewController
@end
#endif
