#import "TGStoryAreas.h"
#import <math.h>

static double TGAreaPercent(NSDictionary *position, NSString *key) {
	id value = position[key];
	return [value respondsToSelector:@selector(doubleValue)] ? [value doubleValue] / 100.0 : 0;
}

NSArray *TGStoryAreasFromTD(NSArray *areas) {
	if (![areas isKindOfClass:NSArray.class])
		return @[];
	NSMutableArray *out = [NSMutableArray array];
	for (NSDictionary *area in areas) {
		if (![area isKindOfClass:NSDictionary.class])
			continue;
		NSDictionary *position = [area[@"position"] isKindOfClass:NSDictionary.class] ? area[@"position"] : nil;
		NSDictionary *type = [area[@"type"] isKindOfClass:NSDictionary.class] ? area[@"type"] : nil;
		if (!position || !type)
			continue;
		NSMutableDictionary *row = [@{
			@"x"        : @(TGAreaPercent(position, @"x_percentage")),
			@"y"        : @(TGAreaPercent(position, @"y_percentage")),
			@"w"        : @(TGAreaPercent(position, @"width_percentage")),
			@"h"        : @(TGAreaPercent(position, @"height_percentage")),
			@"rotation" : position[@"rotation_angle"] ?: @0,
		} mutableCopy];
		NSString *kind = type[@"@type"];
		// A reaction widget is tapped through its own view; a place or venue
		// opens the stories found there (official makeStorySearchController
		// .location), a gift its t.me/nft page.
		if ([kind isEqualToString:@"storyAreaTypeLink"] && [type[@"url"] isKindOfClass:NSString.class]) {
			row[@"kind"] = @"link";
			row[@"url"] = type[@"url"];
		} else if ([kind isEqualToString:@"storyAreaTypeMessage"]) {
			row[@"kind"] = @"message";
			row[@"chatId"] = type[@"chat_id"] ?: @0;
			row[@"messageId"] = type[@"message_id"] ?: @0;
		} else if ([kind isEqualToString:@"storyAreaTypeSuggestedReaction"]) {
			NSDictionary *reaction = [type[@"reaction_type"] isKindOfClass:NSDictionary.class] ? type[@"reaction_type"] : nil;
			// ponytail: a custom emoji widget has no still here, so it is left out.
			if (![reaction[@"emoji"] isKindOfClass:NSString.class])
				continue;
			row[@"kind"] = @"reaction";
			row[@"emoji"] = reaction[@"emoji"];
			row[@"count"] = type[@"total_count"] ?: @0;
			row[@"isDark"] = @([type[@"is_dark"] boolValue]);
			row[@"isFlipped"] = @([type[@"is_flipped"] boolValue]);
		} else if ([kind isEqualToString:@"storyAreaTypeLocation"]) {
			// The country-state-city-street order the stories search reads.
			NSDictionary *a = [type[@"address"] isKindOfClass:NSDictionary.class] ? type[@"address"] : @{};
			row[@"kind"] = @"location";
			row[@"query"] = [NSString stringWithFormat:@"%@, %@, %@, %@", a[@"country_code"] ?: @"",
					a[@"state"] ?: @"", a[@"city"] ?: @"", a[@"street"] ?: @""];
		} else if ([kind isEqualToString:@"storyAreaTypeVenue"]) {
			NSDictionary *v = [type[@"venue"] isKindOfClass:NSDictionary.class] ? type[@"venue"] : @{};
			row[@"kind"] = @"venue";
			row[@"query"] = [NSString stringWithFormat:@"%@, %@", v[@"provider"] ?: @"", v[@"id"] ?: @""];
		} else if ([kind isEqualToString:@"storyAreaTypeUpgradedGift"] &&
				[type[@"gift_name"] isKindOfClass:NSString.class]) {
			row[@"kind"] = @"gift";
			row[@"url"] = [@"https://t.me/nft/" stringByAppendingString:type[@"gift_name"]];
		} else if ([kind isEqualToString:@"storyAreaTypeWeather"]) {
			row[@"kind"] = @"weather";
			row[@"emoji"] = type[@"emoji"] ?: @"";
			row[@"temperature"] = type[@"temperature"] ?: @0;
			row[@"colour"] = type[@"background_color"] ?: @0;
		} else {
			continue;
		}
		[out addObject:row];
	}
	return out;
}

static const CGSize kStoryShape = {9, 16};

CGRect TGStoryPictureRect(CGSize image, CGRect frame) {
	if (image.width <= 0 || image.height <= 0)
		image = kStoryShape;
	CGFloat scale = MIN(frame.size.width / image.width, frame.size.height / image.height);
	CGFloat w = image.width * scale, h = image.height * scale;
	CGFloat dx = (frame.size.width - w) * 0.5f, dy = (frame.size.height - h) * 0.5f;
	return CGRectInset(frame, dx, dy);
}

NSString *TGStoryTemperature(double celsius, BOOL metric) {
	return [NSString stringWithFormat:metric ? @"%.0f°C" : @"%.0f°F", metric ? celsius : celsius * 1.8 + 32];
}

NSDictionary *TGStoryAreaAt(NSArray *areas, CGPoint point, CGRect picture) {
	if (picture.size.width <= 0 || picture.size.height <= 0)
		return nil;
	// Official's hit test (StoryItemSetContainerComponent tapGesture): the
	// point turned back by the area's rotation about its centre, inside the
	// area grown by a tenth.
	for (NSDictionary *area in [areas reverseObjectEnumerator]) {
		// Weather is only looked at.
		if ([area[@"kind"] isEqual:@"weather"])
			continue;
		double cx = picture.origin.x + [area[@"x"] doubleValue] * picture.size.width;
		double cy = picture.origin.y + [area[@"y"] doubleValue] * picture.size.height;
		double tx = point.x - cx, ty = point.y - cy;
		double rad = -[area[@"rotation"] doubleValue] * M_PI / 180.0;
		double rx = tx * cos(rad) - ty * sin(rad);
		double ry = tx * sin(rad) + ty * cos(rad);
		if (fabs(rx) <= [area[@"w"] doubleValue] * picture.size.width / 2.0 * 1.1 &&
				fabs(ry) <= [area[@"h"] doubleValue] * picture.size.height / 2.0 * 1.1)
			return area;
	}
	return nil;
}

NSArray *TGStoriesPinnedFirst(NSArray *stories, NSArray *pinnedIds) {
	if (![stories isKindOfClass:NSArray.class])
		return @[];
	if (![pinnedIds isKindOfClass:NSArray.class] || !pinnedIds.count)
		return stories;
	NSMutableArray *pinned = [NSMutableArray array];
	NSMutableArray *rest = [NSMutableArray array];
	NSMutableDictionary *byId = [NSMutableDictionary dictionary];
	for (NSDictionary *story in stories) {
		if (![story isKindOfClass:NSDictionary.class])
			continue;
		NSNumber *storyId = story[@"storyId"];
		if ([pinnedIds containsObject:storyId ?: @0])
			byId[storyId] = story;
		else
			[rest addObject:story];
	}
	for (NSNumber *storyId in pinnedIds) {
		NSDictionary *story = byId[storyId];
		if (!story)
			continue;
		NSMutableDictionary *marked = [story mutableCopy];
		marked[@"isPinned"] = @YES;
		[pinned addObject:marked];
	}
	return [pinned arrayByAddingObjectsFromArray:rest];
}

NSArray *TGStoriesAppending(NSArray *held, NSArray *more) {
	NSMutableSet *known = [NSMutableSet setWithArray:[held valueForKey:@"storyId"] ?: @[]];
	NSMutableArray *out = [NSMutableArray arrayWithArray:held ?: @[]];
	for (NSDictionary *story in more){
		if (!story[@"storyId"] || [known containsObject:story[@"storyId"]])
			continue;
		[known addObject:story[@"storyId"]];
		[out addObject:story];
	}
	return out;
}
