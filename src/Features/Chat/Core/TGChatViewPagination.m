#import "TGPerf.h"
#import "TGPerformLater.h"
#import "TGChatViewController.h"
#import "TGMessageStore.h"
#import "TGTheme.h"
#import "TGIcons.h"
#import "TGForwardPicker.h"
#import "TGVoiceRecorder.h"
#import "TGProfileViewController.h"
#import "TGThemeFile.h"
#import "TGCapabilities.h"
#import "TGTextRender.h"
#import "TGCustomEmojiStore.h"
#import "TGChatCellLogic.h"
#import "TGDevice.h"
#import <AddressBookUI/AddressBookUI.h>
#import <CoreLocation/CoreLocation.h>
#import <AssetsLibrary/AssetsLibrary.h>
#import <MobileCoreServices/MobileCoreServices.h>
#import <QuartzCore/QuartzCore.h>
#import <MediaPlayer/MediaPlayer.h>
#import <MapKit/MapKit.h>
#import <AVFoundation/AVFoundation.h>
#import "TGVoiceDecoder.h"
#import "TGEmojiData.h"
#import "TGCustomEmojiStore.h"
#import "UIImage+WebP.h"
#import "TGLottieView.h"
#import "TGDevShowcase.h"
#import "TGCallViewController.h"
#import "TGPopupMenu.h"
#import "TGSnackbar.h"
#import "TGMediaViewer.h"
#import "TGPollPresentation.h"
#import "TGChecklistPresentation.h"
#import "TGGiftViewController.h"
#import "TGStoryViewerViewController.h"
#import "TGCommunityViewController.h"
#import "TGMusicPlayer.h"
#import "TGDevShowcase.h"
#import "TGMessageLayout.h"
#import "TGMessageModel.h"
#import "TGBubbleCell.h"
#import "TGChatViewControllerInternal.h"
#import "TGMessageStreamStore.h"
#import "TGChatPageCache.h"
#import "TGStyle.h"
#import "TGAlertSheet.h"
#import "TGDMTopicsViewController.h"
#import "TGPresent.h"

#if TG_DEV
#endif



#pragma mark - controller


@implementation TGChatViewController (TGChatViewPagination)

#pragma mark - pagination & scroll

/// The stop callbacks live in TGChatViewController+Chrome; this file only sees
/// the scroll events. Debouncing here means the check runs once the table has
/// actually settled, whether it stopped after a drag or after deceleration.
- (void)scheduleGifAutoplayAfterScrolling {
	if ([TGDevice tier] != TGDeviceTierVintage)
		return;
	// While the table is moving, a sticker that has not been built yet waits:
	// its raster would fight the scroll for the one core. Cleared below once
	// the scroll settles, then the rows that showed the emoji load for real.
	[TGLottieView setBuildsDeferred:YES];
	for (UITableViewCell *visibleCell in self.table.visibleCells) {
		if (![visibleCell isKindOfClass:TGBubbleCell.class])
			continue;
		TGBubbleCell *bubble = (TGBubbleCell *)visibleCell;
		if (bubble.lottieIfMade.isPlaying) {
			[bubble.lottieIfMade stop];
		}
	}
	TGPerformLater(self, @selector(resumeGifAutoplayAfterScrolling), TGAnimationDurationNormal, nil);
}

/// One GIF at most on Vintage, and only the row nearest the middle of the
/// table. Everything else stops so the one core is not decoding two videos.
- (void)resumeGifAutoplayAfterScrolling {
	if ([TGDevice tier] != TGDeviceTierVintage)
		return;
	// A frame that held the main thread past the delay looked like a stop
	// and let every held sticker build loose mid-scroll.
	if (![self tableStillOrRetry:@selector(resumeGifAutoplayAfterScrolling)])
		return;

	// The scroll has settled: let deferred sticker builds run and redraw the
	// rows that had shown the emoji placeholder while the table moved.
	[TGLottieView setBuildsDeferred:NO];
	[self reloadTableDebounced];

	NSArray *visible = [self.table indexPathsForVisibleRows];
	NSIndexPath *nearest = nil;
	CGFloat best = CGFLOAT_MAX;
	CGFloat middle = CGRectGetMidY(self.table.bounds);
	for (NSIndexPath *path in visible) {
		if (path.row >= (NSInteger)self.messages.count)
			continue;
		CGRect row = [self.table rectForRowAtIndexPath:path];
		CGFloat distance = fabs(CGRectGetMidY(row) - middle);
		if (!nearest || distance < best) {
			nearest = path;
			best = distance;
		}
		TGBubbleCell *c = (TGBubbleCell *)[self.table cellForRowAtIndexPath:path];
		if ([c isKindOfClass:TGBubbleCell.class] && !c.lottieIfMade.hidden && c.lottieIfMade.loaded) {
			NSString *animPath = self.lottiePaths[self.messages[path.row][@"docId"]];
			if (animPath) {
				[self playOnce:c.lottie path:animPath settled:YES];
			}
		}
	}
	if (!nearest)
		return;

	TGBubbleCell *target = (TGBubbleCell *)[self.table cellForRowAtIndexPath:nearest];
	if (![target isKindOfClass:TGBubbleCell.class])
		return;

	for (UITableViewCell *visibleCell in self.table.visibleCells) {
		if (![visibleCell isKindOfClass:TGBubbleCell.class] || visibleCell == target)
			continue;
		TGBubbleCell *bubble = (TGBubbleCell *)visibleCell;
		if (!bubble.isPlayingLoop)
			continue;
		[bubble stopLoopingVideo];
		NSIndexPath *path = [self.table indexPathForCell:bubble];
		if (!path || path.row >= (NSInteger)self.messages.count)
			continue;
		// A stopped GIF goes back to showing its play mark.
		if ([self.messages[path.row][@"kind"] isEqualToString:@"messageAnimation"]) {
			bubble.disc.hidden = NO;
			bubble.disc.image = [TGIcons mediaDiscOfSide:kGifDisc playing:NO];
			[bubble settleHiddenViews];
		}
	}

	[self startGifIfWantedIn:target message:self.messages[nearest.row]
			layout:[self layoutForMessage:self.messages[nearest.row] atRow:nearest.row]];
}

- (void)tableTapped:(UITapGestureRecognizer *)gesture {
	// The playing circle is a subview of the table, and with a recognizer of its
	// own it lost to this one: a tap could not pause the note.
	UIView *circle = [self.table viewWithTag:0xF119];
	if (circle && CGRectContainsPoint(circle.frame, [gesture locationInView:self.table])){
		[self togglePlayback];
		return;
	}
	[self hideStickerPanel];
	[self.input resignFirstResponder];
}

- (void)releaseBackgroundWhenStill {
	double wait = TGChatRedrawDelay(CACurrentMediaTime(), self.lastScrollTime);
	if (wait > 0) {
		[self performSelector:@selector(releaseBackgroundWhenStill) withObject:nil
				   afterDelay:wait inModes:@[ NSRunLoopCommonModes ]];
		return;
	}
	self.backgroundHeld = NO;
	[[TGCustomEmojiStore shared] setDecodesHeld:NO];
	[[TGMessageStore shared] setUpdatesHeld:NO];
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
	if (scrollView == self.table) {
		// The reader takes the chat from here: the bottom hold lets go.
		self.anchorToBottom = NO;
		[self hideStickerPanel];
		[self.input resignFirstResponder];
	}
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
	if (scrollView == self.table) {
		self.lastScrollTime = CACurrentMediaTime();
		// Moved a screen up without a finger (a jump, the bench): not held.
		if (self.anchorToBottom && scrollView.contentOffset.y < scrollView.contentSize.height +
				scrollView.contentInset.bottom - TGDoubled(scrollView.bounds.size.height))
			self.anchorToBottom = NO;
		if (!self.backgroundHeld) {
			// Emoji decodes and store updates wait for scroll to settle, while
			// TGTextRenderQueue keeps running at LOW priority so prefetched
			// body bitmaps are ready before their rows hit displayLayer:.
			self.backgroundHeld = YES;
			[[TGCustomEmojiStore shared] setDecodesHeld:YES];
			if ([TGCapabilities pauseUpdatesDuringScrollWanted])
				[[TGMessageStore shared] setUpdatesHeld:YES];
			[self performSelector:@selector(releaseBackgroundWhenStill) withObject:nil
					   afterDelay:TGChatRedrawSettleSeconds inModes:@[ NSRunLoopCommonModes ]];
		}
		[self chromeDidScroll];
		[self scheduleGifAutoplayAfterScrolling];
	}
	if (scrollView != self.table || !self.messages.count)
		return;

	// Older: the stream owns the request, the "is there more" flag and the
	// duplicate filter; the table only keeps its offset around the insert.
	// Over the saved page the real one is on its way with the older messages;
	// asking for them too measured a page twice mid-scroll.
	if (scrollView.contentOffset.y < (CGFloat)TGMetricHistoryTopGate && !self.pageFromCache &&
		!self.streamStore.loadingOlder && !self.streamStore.reachedStart){
		__weak typeof(self) weakScroll = self;
		NSInteger pageLimit = [TGCapabilities chatHistoryPageLimit];
		[self.streamStore loadOlderInChat:self.chatId thread:self.threadId limit:pageLimit completion:^(BOOL added){
			TGChatViewController *me = weakScroll;
			if (!me || !added)
				return;
			NSUInteger windowLimit = [TGCapabilities chatMessageWindowLimit];
			[me.streamStore trimNewerToLimit:windowLimit];
			NSArray *raw = [me.streamStore messages];
			[me measureTextsOf:raw then:^{
				TGChatViewController *again = weakScroll;
				if (!again)
					return;
				[again reloadKeepingPlace:^{
					again.rawMessages = [again.streamStore messages];
					again.messages = [again groupedMessagesFromMessages:again.rawMessages];
				}];
				[again fetchMissingImages];
			}];
		}];
	}

	// Newer: same deal at the bottom edge.
	CGFloat distanceFromBottom = scrollView.contentSize.height -
			(scrollView.contentOffset.y + scrollView.bounds.size.height);
	if (distanceFromBottom < (CGFloat)TGMetricHistoryTopGate &&
		!self.streamStore.loadingNewer && !self.streamStore.reachedEnd)
		[self loadNewerThen:nil];
}

- (void)loadNewestPage {
	__weak typeof(self) weakSelf = self;
	double chatStart = TGPerfNow();
	int64_t threadId = self.threadId;
	int64_t account = [[TGMessageStore shared].me[@"id"] longLongValue];
	self.historyArrived = NO;
	self.pageLoading = YES;
	NSInteger pageLimit = [TGCapabilities chatHistoryPageLimit];
	[[TGMessageStore shared] historyForChat:self.chatId thread:self.threadId limit:pageLimit completion:^(NSArray *loaded){
		TGPerfReport("chat load", "history wait", chatStart, 300.0);
		TGChatViewController *me = weakSelf;
		if (!me)
			return;
		me.historyArrived = YES;
		if (!threadId && loaded.count)
			[TGChatPageCache savePage:loaded chat:me.chatId account:account];
		if (!me.pageFromCache && CACurrentMediaTime() >= me.pushAnimatingUntil) {
			[me applyHistoryPage:loaded cached:NO];
			return;
		}
		// The saved page is up: a reader may already be scrolling it, and a
		// reload under a moving table cost a 500 ms frame on the iPod.
		me.pendingHistoryPage = loaded;
		[me applyPendingHistoryPage];
	}];
}

/// `then` runs once newer rows are on screen, and not at all if there are none.
- (void)loadNewerThen:(dispatch_block_t)then {
	if (self.streamStore.loadingNewer || self.streamStore.reachedEnd)
		return;
	__weak typeof(self) weakSelf = self;
	NSInteger pageLimit = [TGCapabilities chatHistoryPageLimit];
	[self.streamStore loadNewerInChat:self.chatId thread:self.threadId limit:pageLimit completion:^(BOOL added){
		TGChatViewController *me = weakSelf;
		if (!me)
			return;
		if (!added) {
			// One arrived while the page was asked for: it is in the next.
			if (me.streamStore.missingNewer)
				[me loadNewerThen:then];
			return;
		}
		NSUInteger windowLimit = [TGCapabilities chatMessageWindowLimit];
		BOOL trimmedOlder = [me.streamStore trimOlderToLimit:windowLimit] > 0;
		[me measureTextsOf:[me.streamStore messages] then:^{
			TGChatViewController *again = weakSelf;
			if (!again)
				return;
			dispatch_block_t change = ^{
				again.rawMessages = [again.streamStore messages];
				again.messages = [again groupedMessagesFromMessages:again.rawMessages];
			};
			if (trimmedOlder) {
				[again reloadKeepingPlace:change];
			} else {
				change();
				[again.table reloadData];
			}
			[again fetchMissingImages];
			if (then)
				then();
		}];
	}];
}

- (void)loadPageAround:(int64_t)messageId then:(void (^)(BOOL found))then {
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] historyForChat:self.chatId
									 thread:self.threadId
							aroundMessageId:messageId
									  limit:(NSInteger)TGMetricHistoryPageAroundPinned
								 completion:^(NSArray *messages){
		TGChatViewController *me = weakSelf;
		if (!me)
			return;
		if (!messages.count ||
				(me.threadId && ![[messages valueForKey:@"id"] containsObject:@(messageId)])) {
			then(NO);
			return;
		}
		[me.streamStore resetWithMessages:messages];
		me.streamStore.missingNewer = YES;
		me.rawMessages = [me.streamStore messages];
		me.messages = [me groupedMessagesFromMessages:me.rawMessages];
		[me.table reloadData];
		then([me scrollToMessageId:messageId]);
	}];
}

- (void)openWholeChatAt:(int64_t)messageId gone:(dispatch_block_t)gone {
	if (!self.threadId) {
		gone();
		return;
	}
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] messagesInChat:self.chatId messageIds:@[@(messageId)] completion:^(NSArray *found){
		TGChatViewController *me = weakSelf;
		if (!me)
			return;
		if (![found.firstObject isKindOfClass:NSDictionary.class]) {
			gone();
			return;
		}
		TGChatViewController *chat = [[TGChatViewController alloc] init];
		chat.chatId = me.chatId;
		chat.chatTitle = [[TGMessageStore shared] titleForChat:me.chatId];
		chat.isGroup = me.isGroup;
		chat.initialMessageId = messageId;
		chat.hidesBottomBarWhenPushed = YES;
		[me.navigationController pushViewController:chat animated:YES];
	}];
}

#pragma mark - what changes under the reader

- (void)reloadKeepingPlace:(dispatch_block_t)change {
	UITableView *table = self.table;
	CGFloat offset = table.contentOffset.y, height = table.contentSize.height;
	// By the rows on screen and not by the change of contentSize: rows join at
	// the top as others are trimmed off the bottom. Every one on screen is
	// noted, because the first may be the one that goes.
	NSMutableArray *anchors = [NSMutableArray array];
	for (NSIndexPath *path in table.indexPathsForVisibleRows) {
		int64_t messageId = path.row < (NSInteger)self.messages.count
				? TGMsgId(self.messages[(NSUInteger)path.row]) : 0;
		if (messageId > 0)
			[anchors addObject:@[@(messageId), @(offset - [table rectForRowAtIndexPath:path].origin.y)]];
	}
	change();
	[UIView setAnimationsEnabled:NO];
	[table reloadData];
	[table layoutIfNeeded];
	NSMutableDictionary *rowsById = [NSMutableDictionary dictionaryWithCapacity:self.messages.count];
	for (NSUInteger row = 0; row < self.messages.count; row++)
		if (self.messages[row][@"id"])
			rowsById[self.messages[row][@"id"]] = @(row);
	CGFloat target = offset + table.contentSize.height - height;
	for (NSArray *anchor in anchors) {
		NSNumber *row = rowsById[anchor[0]];
		if (!row)
			continue;
		target = [table rectForRowAtIndexPath:[NSIndexPath indexPathForRow:row.integerValue inSection:0]].origin.y +
				[anchor[1] floatValue];
		break;
	}
	UIEdgeInsets inset = table.contentInset;
	CGFloat top = -inset.top;
	CGFloat bottom = MAX(top, table.contentSize.height + inset.bottom - table.bounds.size.height);
	table.contentOffset = CGPointMake(0, MIN(MAX(top, target), bottom));
	[UIView setAnimationsEnabled:YES];
}

- (BOOL)isAtBottom {
	UITableView *table = self.table;
	return table.contentOffset.y >= table.contentSize.height + table.contentInset.bottom - table.bounds.size.height - 1;
}

- (void)messagesChanged:(NSSet *)messageIds {
	if (!self.changedIds)
		self.changedIds = [NSMutableSet set];
	[self.changedIds unionSet:messageIds ?: [NSSet set]];
	if (self.changedIds.count)
		TGPerformLater(self, @selector(readChangedWhenStill), 0.1, nil);
}

- (void)readChangedWhenStill {
	// A page is on its way and may be older than the change: asked again
	// once that page is on screen (applyHistoryPage:cached:).
	if (self.pageLoading || ![self tableStillOrRetry:@selector(readChangedWhenStill)])
		return;
	// A mention read here is such a change. A topic's counters come with an
	// update of its own (forumTopicChanged:).
	if (!self.threadId)
		[self refreshUnreadJumps];
	NSMutableArray *ids = [NSMutableArray array];
	for (NSNumber *messageId in self.changedIds)
		if ([self.streamStore containsMessageId:messageId.longLongValue])
			[ids addObject:messageId];
	[self.changedIds removeAllObjects];
	if (!ids.count)
		return;
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] messagesInChat:self.chatId messageIds:ids completion:^(NSArray *fresh){
		TGChatViewController *me = weakSelf;
		if (!me)
			return;
		if (!me.staleRowIds)
			me.staleRowIds = [NSMutableSet set];
		[me.staleRowIds unionSet:[me.streamStore replaceMessages:fresh forIds:ids]];
		if (me.staleRowIds.count)
			[me showStreamWhenStill];
	}];
}

/// The stream's messages as the table's rows, with new layouts for those read
/// again. Only they are measured, so this stays on the main thread.
- (void)showStreamWhenStill {
	if (![self tableStillOrRetry:@selector(showStreamWhenStill)])
		return;
	NSArray *raw = [self.streamStore messages];
	NSArray *rows = [self groupedMessagesFromMessages:raw];
	if (!self.staleRowIds.count && [rows isEqualToArray:self.messages])
		return;
	for (NSDictionary *row in rows)
		for (NSDictionary *part in row[@"albumMessages"] ?: @[row])
			if (part[@"id"] && [self.staleRowIds containsObject:part[@"id"]])
				[self.layoutCache removeLayoutForMessageId:TGMsgId(row)];
	[self.staleRowIds removeAllObjects];
	BOOL atBottom = [self isAtBottom];
	[self reloadKeepingPlace:^{
		self.rawMessages = raw;
		self.messages = rows;
	}];
	if (atBottom)
		[self scrollToBottomAnimated:NO];
	[self fetchMissingImages];
}

- (void)refreshRowsOnScreen {
	NSMutableSet *ids = [NSMutableSet set];
	for (NSIndexPath *path in self.table.indexPathsForVisibleRows) {
		if (path.row >= (NSInteger)self.messages.count)
			continue;
		NSDictionary *row = self.messages[(NSUInteger)path.row];
		// A note still uploading is this screen's own row; TDLib has no such id.
		for (NSDictionary *part in row[@"albumMessages"] ?: @[row])
			if (TGMsgId(part) > 0 && ![part[@"localNote"] boolValue])
				[ids addObject:part[@"id"]];
	}
	// Rows taken off the screen alone come back: a delete that was undone.
	[self showStreamWhenStill];
	[self messagesChanged:ids];
}

/// After a lost connection TDLib may pass on only the last of many messages.
/// Put under the rows that were there it would hide the ones between.
- (void)connectionChanged:(NSNotification *)note {
	if (self.pageLoading)
		return;
	self.streamStore.missingNewer = YES;
	if ([TGMessageStore shared].connectionState != TGConnectionStateReady)
		return;
	if (!self.streamStore.count)
		[self loadNewestPage];
	else if ([self isNearBottom])
		[self loadNewerThen:nil];
}

- (void)arrivedPastTheRows:(NSDictionary *)message {
	BOOL mine = [message[@"outgoing"] boolValue];
	if (![self isNearBottom] || self.streamStore.loadingNewer) {
		if (mine)
			[self loadNewestPage];
		else
			[self noteArrivedWhileAway];
		return;
	}
	__weak typeof(self) weakSelf = self;
	[self loadNewerThen:^{
		// More than a page came: the reader stays at the first of them.
		if (!weakSelf.streamStore.missingNewer)
			[weakSelf scrollToBottomAnimated:YES];
		else if (mine)
			[weakSelf loadNewestPage];
	}];
}

+ (void)openCommunity:(int64_t)communityId
		 navigation:(UINavigationController *)navigation
			 inView:(UIView *)view {
	if (!communityId || !navigation)
		return;
#if TG_DEV
	NSDictionary *community = nil;
	for (NSDictionary *c in [TGMessageStore shared].communities)
		if ([c[@"id"] longLongValue] == communityId)
			community = c;
	TGCommunityViewController *screen = [[TGCommunityViewController alloc]
			initWithCommunity:community ?: @{@"id" : @(communityId), @"name" : @"Community"}];
	screen.hidesBottomBarWhenPushed = YES;
	[navigation pushViewController:screen animated:YES];
#else
	// The community screen is an admin harness; a reader needs its chats.
	__weak UINavigationController *weakNav = navigation;
	__weak UIView *weakView = view;
	[[TGMessageStore shared] communityFullInfo:communityId completion:^(NSDictionary *info, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			UIView *host = weakView;
			if (!host)
				return;
			NSMutableArray *chats = [NSMutableArray array];
			for (NSDictionary *chat in info[@"chats"]){
				if ([chat isKindOfClass:NSDictionary.class] && ![chat[@"hidden"] boolValue] &&
					[chat[@"chatId"] longLongValue] != 0)
					[chats addObject:chat];
			}
			if (!chats.count){
				[TGAlertSheet showMessage:@"This community has no chats you can open."
									title:@"Community" inView:host];
				return;
			}
			NSMutableArray *titles = [NSMutableArray array];
			for (NSDictionary *chat in chats){
				NSString *title = chat[@"title"];
				if (!title.length)
					title = [[TGMessageStore shared] titleForChat:[chat[@"chatId"] longLongValue]];
				[titles addObject:title.length ? title : @"Chat"];
			}
			[TGPresent showList:titles title:@"Community" destructiveIndex:-1
			from:[TGPresent topControllerFrom:nil] onPick:^(NSInteger index){
				TGChatViewController *chat = [[TGChatViewController alloc] init];
				chat.chatId = [chats[(NSUInteger)index][@"chatId"] longLongValue];
				chat.chatTitle = titles[(NSUInteger)index];
				chat.hidesBottomBarWhenPushed = YES;
				[weakNav pushViewController:chat animated:YES];
			}];
		});
	}];
#endif
}

@end
