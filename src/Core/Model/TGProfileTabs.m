//
// TGProfileTabs.m
//
#import "TGProfileTabs.h"

/// PeerInfoData's order: bot previews, stories, members, gifts, the shared
/// media kinds, common groups, the own archive; the main tab is moved first
/// after all of them, members and previews included.
NSArray *TGProfileTabKinds(BOOL hasStories, BOOL hasGifts, BOOL hasCommonGroups,
		BOOL hasGifs, BOOL ownPublicProfile, NSString *mainKind, NSSet *extra) {
	NSMutableArray *out = [NSMutableArray array];
	if ([extra containsObject:@"previews"])
		[out addObject:@"previews"];
	if (hasStories || ownPublicProfile)
		[out addObject:@"stories"];
	if ([extra containsObject:@"members"])
		[out addObject:@"members"];
	if (hasGifts)
		[out addObject:@"gifts"];
	if (!ownPublicProfile)
		[out addObjectsFromArray:@[@"media", @"files", @"music", @"voice", @"links"]];
	if (hasGifs && !ownPublicProfile)
		[out addObject:@"gifs"];
	if ([extra containsObject:@"polls"] && !ownPublicProfile)
		[out addObject:@"polls"];
	if (hasCommonGroups)
		[out addObject:@"groups"];
	if (ownPublicProfile)
		[out addObject:@"archive"];

	// td_api's profileTabPosts is the stories posted to the page.
	NSString *chosen = [mainKind isEqualToString:@"posts"] ? @"stories" : mainKind;
	if (chosen.length && [out containsObject:chosen]){
		[out removeObject:chosen];
		[out insertObject:chosen atIndex:0];
	}
	return out;
}

static NSDictionary *TGProfileTabFilters(void) {
	return @{
		@"media" : @"searchMessagesFilterPhotoAndVideo",
		@"files" : @"searchMessagesFilterDocument",
		@"music" : @"searchMessagesFilterAudio",
		@"voice" : @"searchMessagesFilterVoiceAndVideoNote",
		@"links" : @"searchMessagesFilterUrl",
		@"gifs"  : @"searchMessagesFilterAnimation",
		@"polls" : @"searchMessagesFilterPoll",
	};
}

NSString *TGProfileTabFilter(NSString *kind) {
	return kind ? TGProfileTabFilters()[kind] : nil;
}

NSArray *TGProfileTabsWithContent(NSArray *kinds, NSDictionary *counts) {
	NSMutableArray *out = [NSMutableArray array];
	for (NSString *kind in kinds){
		NSNumber *count = counts[kind];
		if (TGProfileTabFilter(kind) && count && count.integerValue <= 0)
			continue;
		[out addObject:kind];
	}
	return out;
}

NSArray *TGProfileFilteredTabKinds(void) {
	return [TGProfileTabFilters() allKeys];
}

NSArray *TGProfileMediaTabs(NSArray *kinds, NSString *similarTitle) {
	NSDictionary *titles = @{@"stories" : @"Stories", @"gifts" : @"Gifts",
			@"media" : @"Media", @"photos" : @"Photos", @"videos" : @"Videos",
			@"files" : @"Files", @"music" : @"Music",
			@"voice" : @"Voice", @"links" : @"Links", @"gifs" : @"GIFs",
			@"groups" : @"Groups", @"members" : @"Members", @"polls" : @"Polls",
			@"previews" : @"Preview",
			@"archive" : @"Archive"};
	NSMutableArray *out = [NSMutableArray array];
	for (NSString *kind in kinds)
		[out addObject:@{@"title" : titles[kind], @"kind" : kind}];
	if (similarTitle.length)
		[out addObject:@{@"title" : similarTitle, @"kind" : @"similar"}];
	return out;
}

NSString *TGProfileSelectedTabKind(NSString *stored, NSArray *tabs) {
	NSString *kind = stored;
	if ([kind isEqualToString:@"posts"])
		kind = @"stories";
	for (NSDictionary *tab in tabs)
		if ([tab[@"kind"] isEqualToString:kind])
			return kind;
	// GIFs are a kind of media until their own tab has been counted.
	if ([kind isEqualToString:@"gifs"])
		return TGProfileSelectedTabKind(@"media", tabs);
	return [tabs.firstObject objectForKey:@"kind"];
}

BOOL TGProfileTabIsStories(NSString *kind) {
	return [kind isEqualToString:@"stories"] || [kind isEqualToString:@"archive"];
}

BOOL TGProfileTabIsGrid(NSString *kind) {
	return [kind isEqualToString:@"media"] || [kind isEqualToString:@"photos"] ||
			[kind isEqualToString:@"videos"] || TGProfileTabIsStories(kind) ||
			[kind isEqualToString:@"previews"] ||
			[kind isEqualToString:@"gifts"] || [kind isEqualToString:@"gifs"];
}

NSArray *TGProfileMediaSplitFilter(NSArray *items, NSInteger filterIndex) {
	if (![items isKindOfClass:NSArray.class] || filterIndex <= 0)
		return items ?: @[];
	NSMutableArray *out = [NSMutableArray array];
	for (NSDictionary *item in items) {
		if (![item isKindOfClass:NSDictionary.class])
			continue;
		BOOL isVideo = [item[@"kind"] isEqualToString:@"messageVideo"];
		if (filterIndex == 1 && !isVideo)
			[out addObject:item];
		else if (filterIndex == 2 && isVideo)
			[out addObject:item];
	}
	return out;
}

NSArray *TGProfileGroupItemsByMonth(NSArray *items) {
	if (![items isKindOfClass:NSArray.class] || !items.count)
		return @[];
	static NSDateFormatter *fmt = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		fmt = [[NSDateFormatter alloc] init];
		fmt.dateFormat = @"MMMM yyyy";
	});
	NSMutableArray *groups = [NSMutableArray array];
	NSMutableDictionary *byTitle = [NSMutableDictionary dictionary];
	for (NSDictionary *item in items) {
		if (![item isKindOfClass:NSDictionary.class])
			continue;
		double ts = [item[@"date"] doubleValue];
		NSString *title = @"";
		if (ts > 0) {
			@synchronized (fmt) {
				title = [fmt stringFromDate:[NSDate dateWithTimeIntervalSince1970:ts]] ?: @"";
			}
		}
		NSMutableArray *bucket = byTitle[title];
		if (!bucket) {
			bucket = [NSMutableArray array];
			byTitle[title] = bucket;
			[groups addObject:@{@"title" : title, @"items" : bucket}];
		}
		[bucket addObject:item];
	}
	return groups;
}

NSArray *TGProfileCalendarDays(NSDictionary *calendar) {
	if (![calendar isKindOfClass:NSDictionary.class] ||
			![calendar[@"@type"] isEqualToString:@"messageCalendar"] ||
			![calendar[@"days"] isKindOfClass:NSArray.class])
		return @[];
	NSMutableArray *days = [NSMutableArray array];
	for (NSDictionary *day in calendar[@"days"]){
		NSDictionary *message = [day isKindOfClass:NSDictionary.class] ? day[@"message"] : nil;
		if (![message isKindOfClass:NSDictionary.class] || ![message[@"id"] longLongValue])
			continue;
		[days addObject:@{@"date" : message[@"date"] ?: @0,
				@"count" : day[@"total_count"] ?: @0,
				@"messageId" : message[@"id"]}];
	}
	return days;
}
