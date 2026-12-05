//
// TGProfileScrolling.m - what the profile does as it scrolls: the opened photo
// in the header, and the tab strip that stays under the bar.
//
#import "TGProfileViewControllerInternal.h"
#import "TGProfileStore.h"
#import "TGProfileHeaderView.h"
#import "TGProfilePhotoPager.h"
#import "TGProfileLogic.h"
#import "TGTabStripRowCell.h"
#import "TGMediaViewer.h"
#import "TGTheme.h"
#import "TGStyle.h"
#import "TGIcons.h"
#import "TGRows.h"

/// A pull or a push this far opens or closes the photo.
static const CGFloat kPhotoDrag = 44.0f;
/// Tabs wait this long for an answer that does not come.
static const NSTimeInterval kTabsWait = 3.0;

@implementation TGProfileViewController (TGProfileScrolling)

#pragma mark - the photo in the header

/// Official opens live stories from the ringed picture; the photos stay a
/// hold away.
- (void)avatarTapped {
	if (self.activeStories)
		[self openActiveStories];
	else
		[self openAvatarPhotos];
}

- (void)openAvatarPhotos {
	if (self.photoPager)
		return;
	if (self.avatarImage)
		[self expandPhotos];
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] photosOfUser:self.userId chat:self.chatId
							   completion:^(NSArray *photos){
		TGProfileViewController *me = weakSelf;
		if (!me || !photos.count)
			return;
		me.profilePhotos = photos;
		if (!me.photoPager)
			[me expandPhotos];
		me.photoPager.count = (NSInteger)photos.count;
		[me.photoPager reload];
	}];
}

/// A photo deleted or made the main one in the viewer: the open pager pages
/// through the new list, not the old one.
- (void)profilePhotosChanged {
	if (!self.photoPager)
		return;
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] photosOfUser:self.userId chat:self.chatId
							   completion:^(NSArray *photos){
		TGProfileViewController *me = weakSelf;
		if (!me.photoPager)
			return;
		me.profilePhotos = photos ?: @[];
		me.photoPager.count = MAX((NSInteger)me.profilePhotos.count, 1);
		[me.photoPager reload];
	}];
}

- (void)expandPhotos {
	TGProfilePhotoPager *pager = [[TGProfilePhotoPager alloc] initWithFrame:CGRectZero];
	pager.placeholder = self.avatarImage;
	pager.count = MAX((NSInteger)self.profilePhotos.count, 1);
	__weak typeof(self) weakSelf = self;
	pager.loadImage = ^(NSInteger page, void (^done)(UIImage *)){
		[weakSelf loadProfilePhoto:page done:done];
	};
	pager.onOpen = ^(NSInteger page){
		TGProfileViewController *me = weakSelf;
		if (me.profilePhotos.count)
			[TGMediaViewer presentItems:TGProfilePhotoViewerItems(me.profilePhotos, me.userId,
					me.userId == [[TGProfileStore shared].me[@"id"] longLongValue])
								startAt:page inChat:0];
	};
	self.photoPager = pager;
	[TGProfilePhotoPager animate:^{
		[self buildHeader];
		[self.headerView layoutIfNeeded];
	}];
}

- (void)collapsePhotos {
	if (!self.photoPager)
		return;
	CGFloat before = self.headerView.bounds.size.height;
	CGFloat y = self.tableView.contentOffset.y;
	self.photoPager = nil;
	[TGProfilePhotoPager animate:^{
		[self buildHeader];
		// The rows under a finger stay where they are.
		CGFloat lost = before - self.headerView.bounds.size.height;
		self.tableView.contentOffset = CGPointMake(0, MAX(0, y - lost));
	}];
}

- (void)loadProfilePhoto:(NSInteger)page done:(void (^)(UIImage *))done {
	if (page >= (NSInteger)self.profilePhotos.count)
		return;
	NSNumber *fileId = self.profilePhotos[(NSUInteger)page][@"bigFileId"];
	CGFloat side = self.view.bounds.size.width;
	CGFloat scale = [UIScreen mainScreen].scale;
	[[TGProfileStore shared] downloadFile:fileId.integerValue
								 priority:TGDownloadPriorityOnScreen
							   completion:^(NSString *path){
		if (!path.length)
			return;
		dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
			UIImage *image = [TGIcons decodedImageAtPath:path
					fittingSize:CGSizeMake(side, side) fill:YES scale:scale];
			dispatch_async(dispatch_get_main_queue(), ^{ done(image); });
		});
	}];
}

#pragma mark - scrolling

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
	if (scrollView != self.tableView)
		return;
	[self loadVisibleMediaTabIfNeeded];
	[self placePinnedTabs];
	[self updateBarTitle];
	CGFloat distanceFromBottom = scrollView.contentSize.height -
			(scrollView.contentOffset.y + scrollView.bounds.size.height);
	if (distanceFromBottom < TGMetricProfileAvatar * 4 && !self.isLoadingMoreMedia)
		[self loadMoreMediaForCurrentTab];
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
	(void)decelerate;
	if (scrollView != self.tableView)
		return;
	CGFloat y = scrollView.contentOffset.y;
	if (self.photoPager && y > kPhotoDrag)
		[self collapsePhotos];
	else if (!self.photoPager && y < -kPhotoDrag && self.avatarImage && !self.activeStories)
		[self openAvatarPhotos];
}

#pragma mark - tabs

/// The strip is drawn once everything that decides its tabs has answered, so
/// it neither grows tab by tab nor moves the list under a finger.
- (void)waitForTabs:(NSArray *)keys {
	self.tabsPending = [NSMutableSet setWithArray:keys];
	[self performSelector:@selector(showTabs) withObject:nil afterDelay:kTabsWait];
}

- (void)tabAnswered:(NSString *)key {
	if (!self.tabsPending)
		return;
	[self.tabsPending removeObject:key];
	if (!self.tabsPending.count)
		[self showTabs];
}

- (void)showTabs {
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(showTabs) object:nil];
	if (!self.tabsPending)
		return;
	self.tabsPending = nil;
	[self updateNavigationItem];
	[self rebuildSections];
	[self loadVisibleMediaTabIfNeeded];
}

/// The strip's own place in the list, or an empty rectangle without one.
- (CGRect)tabStripRect {
	NSInteger section = [self mediaSectionIndex];
	if (section < 0 || section >= [self.tableView numberOfSections] ||
			[self.tableView numberOfRowsInSection:section] < 1)
		return CGRectZero;
	return [self.tableView rectForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:section]];
}

/// A grouped table lets its section headers go, so once the strip has left the
/// top a second one stands there.
- (void)placePinnedTabs {
	CGRect own = [self tabStripRect];
	CGFloat top = self.tableView.contentOffset.y + self.tableView.contentInset.top;
	BOOL pinned = own.size.height > 0 && top > own.origin.y;
	if (!pinned){
		[self.pinnedTabs removeFromSuperview];
		self.pinnedTabs = nil;
		return;
	}
	if (!self.pinnedTabs){
		self.pinnedTabs = [TGTabStripRowCell pinnedStrip];
		[self fillPinnedTabs];
	}
	self.pinnedTabs.frame = CGRectMake(0, top, self.tableView.bounds.size.width, own.size.height);
	if (self.tableView.subviews.lastObject != self.pinnedTabs)
		[self.tableView addSubview:self.pinnedTabs];
}

- (void)fillPinnedTabs {
	NSInteger section = [self mediaSectionIndex];
	if (!self.pinnedTabs || section < 0)
		return;
	NSMutableDictionary *row = [self.sections[(NSUInteger)section][@"rows"][0] mutableCopy];
	row[TGRowTabStripBackgroundColour] = [[TGTheme shared] groupedBackgroundColour];
	row[TGRowTabStripOffset] = @(self.mediaTabsOffset);
	[self.pinnedTabs configureWithRow:row];
}

/// A short tab under the pinned strip gets blank space below it, so choosing
/// it does not throw the page back to the header.
- (void)holdTabsAtTop {
	CGRect own = [self tabStripRect];
	if (own.size.height <= 0)
		return;
	UIEdgeInsets inset = self.tableView.contentInset;
	CGFloat visible = self.tableView.bounds.size.height - inset.top;
	CGFloat footer = self.tableView.tableFooterView.bounds.size.height;
	CGFloat below = self.tableView.contentSize.height - footer - own.origin.y;
	CGFloat blank = ceilf(MAX(0, visible - below));
	if (blank != footer)
		self.tableView.tableFooterView = blank > 0 ? [[UIView alloc] initWithFrame:
				CGRectMake(0, 0, self.tableView.bounds.size.width, blank)] : nil;
}

- (void)pinTabsAfterReload {
	if (self.pinnedTabs)
		[self holdTabsAtTop];
	[self fillPinnedTabs];
	[self placePinnedTabs];
}

@end
