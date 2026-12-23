//
// TGForwardPicker - Share / Forward sheet aligned with official Telegram-iOS
// ShareScreen (avatar grid, folders, server search, inline forum topics,
// comment input + emoji, Send hold options, Copy Link, Repost to Story,
// video Start-at timestamp).
//
#import <Foundation/Foundation.h>
#import "TGLocalization.h"

/// One "Recent chats" heading; the flat list has no second heading and a live
/// query - or an empty result - has none at all.
static inline NSString *TGForwardPickerSectionHeader(NSString *query,
		NSUInteger matchCount) {
	if (query.length || matchCount == 0)
		return nil;
	return TGLocalized(@"Recent chats");
}

/// Official ShareScreen video timestamp label: "1:23" or "1:02:03".
static inline NSString *TGForwardPickerTimestampText(NSInteger seconds) {
	if (seconds < 0)
		seconds = 0;
	NSInteger h = seconds / 3600;
	NSInteger m = (seconds % 3600) / 60;
	NSInteger s = seconds % 60;
	if (h == 0)
		return [NSString stringWithFormat:@"%ld:%02ld", (long)m, (long)s];
	return [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)h, (long)m, (long)s];
}

/// Official ShareScreen timestamp link suffix: "?t=45", "?t=1m23s", "?t=1h2m3s".
static inline NSString *TGForwardPickerTimestampLinkSuffix(NSInteger seconds) {
	if (seconds <= 0)
		return @"";
	NSInteger h = seconds / 3600;
	NSInteger m = (seconds % 3600) / 60;
	NSInteger s = seconds % 60;
	if (h == 0 && m == 0)
		return [NSString stringWithFormat:@"?t=%ld", (long)seconds];
	NSMutableString *out = [NSMutableString stringWithString:@"?t="];
	if (h > 0) [out appendFormat:@"%ldh", (long)h];
	if (m > 0) [out appendFormat:@"%ldm", (long)m];
	if (s > 0) [out appendFormat:@"%lds", (long)s];
	return out;
}

/// Dynamic header subtitle: "Select Topic" inside a forum, "Select Chats" when
/// empty, or comma-separated recipient names when >= 1 chat is selected.
static inline NSString *TGForwardPickerSubtitle(NSArray *selectedTitles,
		NSString *forumTitle) {
	if (forumTitle.length)
		return TGLocalized(@"Select Topic");
	if (!selectedTitles.count)
		return TGLocalized(@"Select Chats");
	return [selectedTitles componentsJoinedByString:@", "];
}

/// Official ShareScreen peer ordering: Saved Messages first (unless already in
/// it), then recent peers, then main chats, then remote search hits —
/// deduplicated, excluding sourceChatId and read-only broadcast channels, and
/// filtered by folderId and query.
static inline NSArray *TGForwardPickerOrderedChats(NSArray *chats,
		NSArray *recentChats, NSArray *remoteChats,
		int64_t savedId, int64_t sourceChatId,
		NSInteger folderId, NSString *query) {
	NSMutableArray *ordered = [NSMutableArray array];
	NSMutableSet *seen = [NSMutableSet set];
	NSString *q = [query isKindOfClass:NSString.class]
			? [query stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
			: @"";
	NSString *qLow = q.lowercaseString;

	void (^append)(NSDictionary *, BOOL) = ^(NSDictionary *chat, BOOL skipFolderCheck) {
		if (![chat isKindOfClass:NSDictionary.class])
			return;
		NSNumber *cid = chat[@"id"];
		if (![cid isKindOfClass:NSNumber.class])
			return;
		int64_t chatId = cid.longLongValue;
		if (chatId == sourceChatId || [seen containsObject:cid])
			return;
		// Hide read-only broadcast channels where the user cannot post.
		if ([chat[@"isChannel"] boolValue] && [chat[@"canSendMessages"] isEqual:@NO])
			return;
		if (folderId > 0 && !skipFolderCheck) {
			NSArray *fids = chat[@"folderIds"];
			if (![fids isKindOfClass:NSArray.class] || ![fids containsObject:@(folderId)])
				return;
		}
		if (qLow.length) {
			NSString *title = [chat[@"title"] isKindOfClass:NSString.class] ? [chat[@"title"] lowercaseString] : @"";
			NSString *uname = [chat[@"username"] isKindOfClass:NSString.class] ? [chat[@"username"] lowercaseString] : @"";
			if ([title rangeOfString:qLow].location == NSNotFound &&
					[uname rangeOfString:qLow].location == NSNotFound)
				return;
		}
		[seen addObject:cid];
		[ordered addObject:chat];
	};

	// Saved Messages always leads when no folder filter is active (or matches query).
	if (savedId != 0 && savedId != sourceChatId && folderId == 0) {
		for (NSDictionary *chat in chats) {
			if ([chat[@"id"] longLongValue] == savedId || [chat[@"isSaved"] boolValue]) {
				append(chat, YES);
				break;
			}
		}
	}
	if (!qLow.length) {
		for (NSDictionary *chat in recentChats)
			append(chat, NO);
	}
	for (NSDictionary *chat in chats)
		append(chat, NO);
	if (qLow.length) {
		for (NSDictionary *chat in remoteChats)
			append(chat, YES);
	}
	return ordered;
}

#ifndef TGROW_MODELS_ONLY
#import <UIKit/UIKit.h>
#import "TGRowsViewController.h"

@interface TGForwardPicker : TGRowsViewController
@property (nonatomic, copy) void (^onPicked)(int64_t chatId);
/// Set when only some chats will do; the others are not listed.
@property (nonatomic, copy) BOOL (^accepts)(int64_t chatId);
@property (nonatomic, copy) void (^onPickedWithOptions)(int64_t chatId, BOOL hideSenderName, BOOL hideCaptions);
@property (nonatomic, copy) void (^onPickedWithOptionsAndTopic)(int64_t chatId, int64_t topicId, BOOL hideSenderName, BOOL hideCaptions);
/// Full ShareScreen callback: carries silent flag and optional comment text.
@property (nonatomic, copy) void (^onSend)(int64_t chatId, int64_t topicId, BOOL hideSenderName, BOOL hideCaptions, BOOL silent, NSString *comment);
/// When set, shows the "Repost to Story" tile first in the peer grid.
@property (nonatomic, copy) void (^onRepostToStory)(void);

@property (nonatomic, assign) BOOL hideSenderName;
@property (nonatomic, assign) BOOL hideCaptions;
@property (nonatomic, assign) BOOL hasMediaCaption;
/// The chat the messages came from; excluded as a destination.
@property (nonatomic, assign) int64_t sourceChatId;
/// Optional message id used to fetch a public link for Copy Link / Share.
@property (nonatomic, assign) int64_t sourceMessageId;
/// Optional pre-resolved public link or text for Copy Link / external Share.
@property (nonatomic, copy) NSString *shareLink;
/// Optional playback position (seconds) for videos -> shows "Start at 0:XX".
@property (nonatomic, assign) NSInteger videoTimestamp;
@end
#endif
