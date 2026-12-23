// TGStoryAreasTests.m - tappable story areas and the pinned stories order
// (official StoryItemSetContainerComponent hit test, the profile stories pane).
#import "TGTestRunner.h"
#import "TGStoryAreas.h"

@interface TGStoryAreasTests : XCTestCase @end

static NSDictionary *saArea(double x, double y, double w, double h, double rotation, NSDictionary *type) {
	return @{ @"@type" : @"storyArea",
			  @"position" : @{ @"@type" : @"areaPosition", @"x_percentage" : @(x), @"y_percentage" : @(y),
					@"width_percentage" : @(w), @"height_percentage" : @(h),
					@"rotation_angle" : @(rotation), @"corner_radius_percentage" : @0 },
			  @"type" : type };
}

@implementation TGStoryAreasTests

- (void)testAreas_LinkAndMessageKept_OthersLeftOut {
	NSArray *areas = TGStoryAreasFromTD(@[
		saArea(50, 50, 20, 10, 0, @{ @"@type" : @"storyAreaTypeLink", @"url" : @"https://t.me/x" }),
		saArea(20, 20, 10, 10, 0, @{ @"@type" : @"storyAreaTypeMessage", @"chat_id" : @(-100), @"message_id" : @(7) }),
		saArea(80, 80, 10, 10, 0, @{ @"@type" : @"storyAreaTypeWeather", @"temperature" : @(3), @"emoji" : @"x" }),
		saArea(80, 80, 10, 10, 0, @{ @"@type" : @"storyAreaTypeSuggestedReaction", @"total_count" : @2,
				@"reaction_type" : @{ @"@type" : @"reactionTypeEmoji", @"emoji" : @"❤" } }),
		saArea(80, 80, 10, 10, 0, @{ @"@type" : @"storyAreaTypeSomethingNew" }),
	]);
	XCTAssertEqual(areas.count, (NSUInteger)4);
	XCTAssertEqualObjects(areas[2][@"kind"], @"weather");
	XCTAssertEqualObjects(areas[3][@"emoji"], @"❤");
	XCTAssertEqualObjects(areas[0][@"kind"], @"link");
	XCTAssertEqualObjects(areas[0][@"url"], @"https://t.me/x");
	XCTAssertTrue(fabs([areas[0][@"w"] doubleValue] - 0.2) < 0.0001);
	XCTAssertEqualObjects(areas[1][@"kind"], @"message");
	XCTAssertEqualObjects(areas[1][@"messageId"], @7);
}

/// A story is drawn whole, so on a 2:3 screen its areas are not where the
/// same shares of the screen are.
- (void)testPictureRect_AndWeather {
	CGRect r = TGStoryPictureRect(CGSizeMake(900, 1600), CGRectMake(0, 0, 320, 480));
	XCTAssertEqual(r.size.width, (CGFloat)270);
	XCTAssertEqual(r.origin.x, (CGFloat)25);
	XCTAssertEqual(TGStoryPictureRect(CGSizeZero, CGRectMake(0, 0, 320, 480)).size.width, (CGFloat)270);
	XCTAssertEqualObjects(TGStoryTemperature(3, YES), @"3°C");
	XCTAssertEqualObjects(TGStoryTemperature(10, NO), @"50°F");
	NSArray *weather = TGStoryAreasFromTD(@[
		saArea(50, 50, 20, 10, 0, @{ @"@type" : @"storyAreaTypeWeather", @"temperature" : @(3), @"emoji" : @"x" }) ]);
	XCTAssertNil(TGStoryAreaAt(weather, CGPointMake(50, 50), CGRectMake(0, 0, 100, 100)));
}

- (void)testHit_CentreAndTenthMargin {
	NSArray *areas = TGStoryAreasFromTD(@[
		saArea(50, 50, 20, 10, 0, @{ @"@type" : @"storyAreaTypeLink", @"url" : @"u" }) ]);
	CGRect picture = CGRectMake(0, 0, 100, 200);
	XCTAssertNotNil(TGStoryAreaAt(areas, CGPointMake(50, 100), picture));
	XCTAssertNotNil(TGStoryAreaAt(areas, CGPointMake(60.5, 100), picture));   // inside the 1.1 growth
	XCTAssertNil(TGStoryAreaAt(areas, CGPointMake(62, 100), picture));
	XCTAssertNil(TGStoryAreaAt(areas, CGPointMake(50, 112), picture));
}

- (void)testHit_RotationTurnsTheArea {
	NSArray *areas = TGStoryAreasFromTD(@[
		saArea(50, 50, 40, 5, 90, @{ @"@type" : @"storyAreaTypeLink", @"url" : @"u" }) ]);
	CGRect picture = CGRectMake(0, 0, 100, 100);
	XCTAssertNotNil(TGStoryAreaAt(areas, CGPointMake(50, 30), picture));
	XCTAssertNil(TGStoryAreaAt(areas, CGPointMake(30, 50), picture));
}

- (void)testPinnedFirst_InPinnedOrder {
	NSArray *stories = @[ @{ @"storyId" : @1 }, @{ @"storyId" : @2 }, @{ @"storyId" : @3 } ];
	NSArray *out = TGStoriesPinnedFirst(stories, @[ @3, @2 ]);
	XCTAssertEqualObjects(out[0][@"storyId"], @3);
	XCTAssertEqualObjects(out[1][@"storyId"], @2);
	XCTAssertEqualObjects(out[2][@"storyId"], @1);
	XCTAssertTrue([out[0][@"isPinned"] boolValue]);
	XCTAssertFalse([out[2][@"isPinned"] boolValue]);
	XCTAssertEqualObjects(TGStoriesPinnedFirst(stories, nil), stories);
}

// An album showed its first 60 stories, the page its first 20.
- (void)testStories_NextPageAppendsOnce {
	NSArray *held = @[ @{@"storyId" : @2}, @{@"storyId" : @9}, @{@"storyId" : @7} ];
	NSArray *all = TGStoriesAppending(held, @[ @{@"storyId" : @7}, @{@"storyId" : @5} ]);
	XCTAssertEqualObjects([all valueForKey:@"storyId"], (@[ @2, @9, @7, @5 ]));
}

/// A place, a venue and a gift on a story did nothing when tapped; official
/// offers View Location (stories found there) and View Gift (t.me/nft/…).
- (void)testPlaceVenueAndGiftAnswerATap {
	NSDictionary *pos = @{@"x_percentage" : @50, @"y_percentage" : @50,
						  @"width_percentage" : @10, @"height_percentage" : @10, @"rotation_angle" : @0};
	NSArray *areas = TGStoryAreasFromTD(@[
		@{@"position" : pos, @"type" : @{@"@type" : @"storyAreaTypeLocation",
			@"address" : @{@"country_code" : @"UA", @"state" : @"", @"city" : @"Kyiv", @"street" : @"Khreshchatyk"}}},
		@{@"position" : pos, @"type" : @{@"@type" : @"storyAreaTypeVenue",
			@"venue" : @{@"provider" : @"foursquare", @"id" : @"42", @"title" : @"Cafe"}}},
		@{@"position" : pos, @"type" : @{@"@type" : @"storyAreaTypeUpgradedGift", @"gift_name" : @"Cake-7"}},
		@{@"position" : pos, @"type" : @{@"@type" : @"storyAreaTypeWeather", @"temperature" : @3, @"emoji" : @"x"}}]);
	XCTAssertEqual(areas.count, (NSUInteger)4, @"weather is drawn");
	XCTAssertEqualObjects(areas[0][@"kind"], @"location");
	XCTAssertEqualObjects(areas[0][@"query"], @"UA, , Kyiv, Khreshchatyk");
	XCTAssertEqualObjects(areas[1][@"kind"], @"venue");
	XCTAssertEqualObjects(areas[1][@"query"], @"foursquare, 42");
	XCTAssertEqualObjects(areas[2][@"kind"], @"gift");
	XCTAssertEqualObjects(areas[2][@"url"], @"https://t.me/nft/Cake-7");
}

@end
