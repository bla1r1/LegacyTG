//
// TGScheduledViewController - what a chat has waiting to be sent.
//
#import <Foundation/Foundation.h>
#import "TGLocalization.h"
#import "TGUIFormat.h"

/// The two lines of one waiting message: the text (or its official fallback)
/// and the day, clock and relative span in the shared format.
static inline NSString *TGScheduledRowDetail(NSTimeInterval stamp,
		NSTimeInterval now) {
	NSString *when = TGUIFormatScheduledWhen(stamp, now);
	NSString *until = TGUIFormatScheduledRelative(stamp, now);
	return when.length
			? (until.length ? [NSString stringWithFormat:@"%@  ·  %@", when, until]
					: when)
			: until;
}

/// Message.RepeatPeriod.*, nil for a message sent once.
static inline NSString *TGScheduledRepeatText(NSInteger seconds) {
	NSString *text = @{@86400 : @"daily", @(7 * 86400) : @"weekly", @(14 * 86400) : @"biweekly",
			@(30 * 86400) : @"monthly", @(91 * 86400) : @"every 3 months",
			@(182 * 86400) : @"every 6 months", @(365 * 86400) : @"yearly"}[@(seconds)];
	return text ? TGLocalized(text) : nil;
}

static inline NSArray *TGScheduledRowModels(NSArray *messages,
		NSTimeInterval now) {
	NSMutableArray *rows = [NSMutableArray arrayWithCapacity:messages.count];
	for (NSDictionary *message in messages){
		NSString *text = message[@"text"];
		// A video Telegram is still converting waits on the conversion, not
		// on a clock or on the member coming online.
		NSString *detail;
		if ([message[@"whenVideoProcessed"] boolValue])
			detail = TGLocalized(@"The video will be published once converted and optimized.");
		else if ([message[@"whenOnline"] boolValue])
			detail = TGLocalized(@"Scheduled until online");
		else
			detail = TGScheduledRowDetail([message[@"date"] doubleValue], now);
		NSString *repeat = TGScheduledRepeatText([message[@"repeatPeriod"] integerValue]);
		[rows addObject:@{
			@"title" : text.length ? text : TGLocalized(@"Message"),
			@"detail" : repeat ? [NSString stringWithFormat:@"%@  ·  %@", detail, repeat] : detail,
		}];
	}
	return rows;
}

#ifndef TGROW_MODELS_ONLY
#import <UIKit/UIKit.h>
#import "TGRowsViewController.h"

@interface TGScheduledViewController : TGRowsViewController

@property (nonatomic, assign) int64_t chatId;
@property (nonatomic, copy)   NSString *chatTitle;

@end
#endif
