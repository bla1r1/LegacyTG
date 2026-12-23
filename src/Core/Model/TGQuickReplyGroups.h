//
// TGQuickReplyGroups - the messages of one quick reply with each album put
// together: arrays of the rows loadQuickReplyMessagesForShortcut gives.
//
#import <Foundation/Foundation.h>

static inline NSArray *TGQuickReplyGroups(NSArray *messages) {
	NSMutableArray *groups = [NSMutableArray array];
	for (NSDictionary *message in messages) {
		long long album = [message[@"albumId"] longLongValue];
		NSMutableArray *last = groups.lastObject;
		if (album && [last[0][@"albumId"] longLongValue] == album)
			[last addObject:message];
		else
			[groups addObject:[NSMutableArray arrayWithObject:message]];
	}
	return groups;
}
