//
// TGMessageStreamStoreTests.m - Unit tests for TGMessageStreamStore C++ manager
//
#import <Foundation/Foundation.h>
#import "TGTestRunner.h"
#import "TGMessageStreamStore.h"

@interface TGMessageStreamStoreTests : XCTestCase
@end

@implementation TGMessageStreamStoreTests

- (void)testInitialResetAndBoundaries {
	TGMessageStreamStore *store = [[TGMessageStreamStore alloc] init];
	XCTAssertEqual((NSUInteger)0, store.count);
	XCTAssertEqual((int64_t)0, store.oldestMessageId);
	XCTAssertEqual((int64_t)0, store.newestMessageId);

	NSArray *initial = @[
		@{@"id": @(10), @"text": @"hello"},
		@{@"id": @(20), @"text": @"world"},
		@{@"id": @(30), @"text": @"foo"}
	];
	[store resetWithMessages:initial];

	XCTAssertEqual((NSUInteger)3, store.count);
	XCTAssertEqual((int64_t)10, store.oldestMessageId);
	XCTAssertEqual((int64_t)30, store.newestMessageId);
	XCTAssertTrue([store containsMessageId:20]);
	XCTAssertFalse([store containsMessageId:99]);
}

- (void)testPrependOlderDeduplication {
	TGMessageStreamStore *store = [[TGMessageStreamStore alloc] init];
	[store resetWithMessages:@[
		@{@"id": @(20), @"text": @"middle"},
		@{@"id": @(30), @"text": @"newest"}
	]];

	NSArray *older = @[
		@{@"id": @(5),  @"text": @"first"},
		@{@"id": @(10), @"text": @"second"},
		@{@"id": @(20), @"text": @"duplicate"}
	];
	NSUInteger added = [store prependOlderMessages:older];
	XCTAssertEqual((NSUInteger)2, added);
	XCTAssertEqual((NSUInteger)4, store.count);
	XCTAssertEqual((int64_t)5, store.oldestMessageId);
	XCTAssertEqual((int64_t)30, store.newestMessageId);

	NSArray *all = [store messages];
	XCTAssertEqual((int64_t)5,  [all[0][@"id"] longLongValue]);
	XCTAssertEqual((int64_t)10, [all[1][@"id"] longLongValue]);
	XCTAssertEqual((int64_t)20, [all[2][@"id"] longLongValue]);
	XCTAssertEqual((int64_t)30, [all[3][@"id"] longLongValue]);
}

- (void)testAppendNewerDeduplication {
	TGMessageStreamStore *store = [[TGMessageStreamStore alloc] init];
	[store resetWithMessages:@[
		@{@"id": @(10), @"text": @"oldest"},
		@{@"id": @(20), @"text": @"middle"}
	]];

	NSArray *newer = @[
		@{@"id": @(20), @"text": @"duplicate"},
		@{@"id": @(30), @"text": @"newer"},
		@{@"id": @(40), @"text": @"newest"}
	];
	NSUInteger added = [store appendNewerMessages:newer];
	XCTAssertEqual((NSUInteger)2, added);
	XCTAssertEqual((NSUInteger)4, store.count);
	XCTAssertEqual((int64_t)10, store.oldestMessageId);
	XCTAssertEqual((int64_t)40, store.newestMessageId);
}

- (void)testRemoveMessage {
	TGMessageStreamStore *store = [[TGMessageStreamStore alloc] init];
	[store resetWithMessages:@[
		@{@"id": @(10), @"text": @"one"},
		@{@"id": @(20), @"text": @"two"},
		@{@"id": @(30), @"text": @"three"}
	]];

	BOOL removed = [store removeMessageId:20];
	XCTAssertTrue(removed);
	XCTAssertEqual((NSUInteger)2, store.count);
	XCTAssertFalse([store containsMessageId:20]);

	BOOL removedNonExistent = [store removeMessageId:999];
	XCTAssertFalse(removedNonExistent);
}

- (void)testTrimNewerToLimit {
	TGMessageStreamStore *store = [[TGMessageStreamStore alloc] init];
	[store resetWithMessages:@[
		@{@"id": @(10), @"text": @"1"},
		@{@"id": @(20), @"text": @"2"},
		@{@"id": @(30), @"text": @"3"},
		@{@"id": @(40), @"text": @"4"}
	]];

	NSUInteger removed = [store trimNewerToLimit:2];
	XCTAssertEqual((NSUInteger)2, removed);
	XCTAssertEqual((NSUInteger)2, store.count);
	XCTAssertEqual((int64_t)10, store.oldestMessageId);
	XCTAssertEqual((int64_t)20, store.newestMessageId);
	XCTAssertTrue([store containsMessageId:10]);
	XCTAssertTrue([store containsMessageId:20]);
	XCTAssertFalse([store containsMessageId:30]);
	XCTAssertFalse([store containsMessageId:40]);
	XCTAssertFalse(store.reachedEnd);
}

- (void)testTrimOlderToLimit {
	TGMessageStreamStore *store = [[TGMessageStreamStore alloc] init];
	[store resetWithMessages:@[
		@{@"id": @(10), @"text": @"1"},
		@{@"id": @(20), @"text": @"2"},
		@{@"id": @(30), @"text": @"3"},
		@{@"id": @(40), @"text": @"4"}
	]];

	NSUInteger removed = [store trimOlderToLimit:2];
	XCTAssertEqual((NSUInteger)2, removed);
	XCTAssertEqual((NSUInteger)2, store.count);
	XCTAssertEqual((int64_t)30, store.oldestMessageId);
	XCTAssertEqual((int64_t)40, store.newestMessageId);
	XCTAssertFalse([store containsMessageId:10]);
	XCTAssertFalse([store containsMessageId:20]);
	XCTAssertTrue([store containsMessageId:30]);
	XCTAssertTrue([store containsMessageId:40]);
	XCTAssertFalse(store.reachedStart);
}

static NSDictionary *streamPost(int64_t messageId, NSInteger views) {
	return @{@"id": @(messageId), @"chatId": @(-1007), @"date": @(1000 + messageId), @"views": @(views)};
}

static NSArray *streamIds(TGMessageStreamStore *store) {
	return [[store messages] valueForKey:@"id"];
}

/// B128: a new view count replaced the whole chat with its newest page.
- (void)testChangedMessage_IsReplacedWhereItIs {
	TGMessageStreamStore *store = [[TGMessageStreamStore alloc] init];
	[store resetWithMessages:@[streamPost(30, 1), streamPost(40, 1)]];
	[store prependOlderMessages:@[streamPost(10, 1), streamPost(20, 1)]];

	NSSet *changed = [store replaceMessages:@[streamPost(20, 5), streamPost(40, 1), streamPost(99, 1)]
									 forIds:@[@20, @40, @99]];
	XCTAssertEqualObjects(changed, [NSSet setWithObject:@20], @"40 is as it was, 99 is not loaded");
	XCTAssertEqualObjects(streamIds(store), (@[@10, @20, @30, @40]), @"the older page stays");
	XCTAssertEqualObjects([store messages][1][@"views"], @5);
	XCTAssertEqual([store dateAtIndex:1], (int32_t)1020);
}

- (void)testChangedMessage_GoneFromTheServerLeaves {
	TGMessageStreamStore *store = [[TGMessageStreamStore alloc] init];
	[store resetWithMessages:@[streamPost(10, 1), streamPost(20, 1), streamPost(30, 1)]];
	XCTAssertEqual(([store replaceMessages:@[] forIds:@[@10, @20]].count), (NSUInteger)0,
			@"an error is not a deletion");
	XCTAssertEqualObjects([store replaceMessages:@[[NSNull null]] forIds:@[@20]], [NSSet setWithObject:@20]);
	XCTAssertEqualObjects(streamIds(store), (@[@10, @30]));
}

/// The rows trimmed off the bottom are not there: a post that arrives then
/// would stand right under an old one.
- (void)testArrival_IsNotPutUnderAGap {
	TGMessageStreamStore *store = [[TGMessageStreamStore alloc] init];
	[store resetWithMessages:@[streamPost(10, 1), streamPost(20, 1), streamPost(30, 1)]];
	XCTAssertTrue([store appendArrived:streamPost(40, 1)]);
	[store trimNewerToLimit:2];
	XCTAssertTrue(store.missingNewer);
	XCTAssertFalse([store appendArrived:streamPost(50, 1)]);
	XCTAssertEqualObjects(streamIds(store), (@[@10, @20]));

	[store resetWithMessages:@[streamPost(40, 1), streamPost(50, 1)]];
	XCTAssertFalse(store.missingNewer);
	XCTAssertTrue([store appendArrived:streamPost(60, 1)]);
}

/// One page of loadNewerInChat, answered with `ids` (TDLib: newest first).
/// `during` runs between the question and the answer.
static BOOL streamLoadsNewer(TGMessageStreamStore *store, NSArray *ids, void (^during)(void)) {
	TGClient *c = B();
	__block NSNumber *added = nil;
	[store loadNewerInChat:-1007 thread:0 limit:20 completion:^(BOOL any){ added = @(any); }];
	if (during)
		during();
	NSMutableArray *messages = [NSMutableArray array];
	for (NSNumber *messageId in ids)
		[messages addObject:@{@"@type": @"message", @"id": messageId, @"chat_id": @(-1007), @"date": @1}];
	answerB(c, @{@"@type": @"messages", @"messages": messages});
	NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2.0];
	while (!added && [deadline timeIntervalSinceNow] > 0)
		[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
	return added.boolValue;
}

/// The gap closes by loading: a short page is not its end, the page with the
/// post that arrived is, and so is an empty one unless a post came meanwhile.
- (void)testGap_ClosesOnceTheArrivedPostIsLoaded {
	TGMessageStreamStore *store = [[TGMessageStreamStore alloc] init];
	[store resetWithMessages:@[streamPost(10, 1), streamPost(20, 1)]];
	store.missingNewer = YES;
	XCTAssertFalse([store appendArrived:streamPost(50, 1)]);
	XCTAssertTrue(streamLoadsNewer(store, @[@30, @20], nil));
	XCTAssertTrue(store.missingNewer, @"50 is still to come");
	XCTAssertTrue(streamLoadsNewer(store, @[@50, @40, @30], nil));
	XCTAssertFalse(store.missingNewer);
	XCTAssertEqualObjects(streamIds(store), (@[@10, @20, @30, @40, @50]));

	store.missingNewer = YES;
	XCTAssertFalse(streamLoadsNewer(store, @[@50], ^{ [store appendArrived:streamPost(60, 1)]; }));
	XCTAssertTrue(store.missingNewer, @"60 came after the page was put together");
	XCTAssertFalse(streamLoadsNewer(store, @[@50], nil));
	XCTAssertFalse(store.missingNewer, @"60 was deleted before it was read");
}

/// A page asked for before the chat jumped elsewhere is not for these rows.
- (void)testPage_AskedForBeforeAResetIsDropped {
	TGMessageStreamStore *store = [[TGMessageStreamStore alloc] init];
	[store resetWithMessages:@[streamPost(10, 1)]];
	XCTAssertFalse(streamLoadsNewer(store, @[@20], ^{ [store resetWithMessages:@[streamPost(90, 1)]]; }));
	XCTAssertEqualObjects(streamIds(store), (@[@90]));
	XCTAssertFalse(store.loadingNewer);
}

/// B130: scrolled either way, an open topic filled with the rest of the group.
- (void)testTopic_IsPagedByItsOwnMessages {
	TGClient *c = B();
	TGMessageStreamStore *store = [[TGMessageStreamStore alloc] init];
	store.upgradedFromBasicGroupId = -55;
	store.upgradedFromMaxMessageId = 500;
	[store resetWithMessages:@[streamPost(10, 1), streamPost(20, 1)]];
	[store loadNewerInChat:-1007 thread:77 limit:30 completion:nil];
	NSDictionary *newer = lastB(c, @"getForumTopicHistory");
	XCTAssertEqualObjects(newer[@"forum_topic_id"], @77);
	XCTAssertEqualObjects(newer[@"from_message_id"], @20);
	XCTAssertEqualObjects(newer[@"offset"], @(-30));

	__block BOOL answered = NO;
	[store loadOlderInChat:-1007 thread:77 limit:30 completion:^(BOOL any){ answered = YES; }];
	NSDictionary *older = lastB(c, @"getForumTopicHistory");
	XCTAssertEqualObjects(older[@"from_message_id"], @10);
	XCTAssertEqualObjects(older[@"offset"], @0);
	answerB(c, @{@"@type": @"messages", @"messages": @[]});
	NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2.0];
	while (!answered && [deadline timeIntervalSinceNow] > 0)
		[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
	XCTAssertTrue(store.reachedStart, @"the basic group before the upgrade had no topics");
	XCTAssertNil(lastB(c, @"getChatHistory"));
}

- (void)testUpgradedFromBasicGroupMetadataStored {
	TGMessageStreamStore *store = [[TGMessageStreamStore alloc] init];
	store.upgradedFromBasicGroupId = -100123;
	store.upgradedFromMaxMessageId = 500;
	XCTAssertEqual(store.upgradedFromBasicGroupId, (int64_t)-100123);
	XCTAssertEqual(store.upgradedFromMaxMessageId, (int64_t)500);
}

@end
