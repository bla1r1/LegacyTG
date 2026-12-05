//
// TGPeerStoreTests.m - the peer record, its coalesced changes and one download
// per file id.
//
// The record builders are pure, so the first two tests never touch TDLib. The
// avatar test injects a loader; no file is read and no network is reached.
//
#import "TGTestRunner.h"
#import "TGPeerStore.h"
#import "TGClient.h"
#import "TGClientInternal.h"
#import "TGImageLruCache.h"

/// Private seams defined in TGPeerStore.m. Declared here so the test can
/// drive the coalescer and count downloads without exposing them to screens.
@interface TGPeerStore (TGPeerStoreTesting)
+ (void)setAvatarLoaderForTesting:(void (^)(NSInteger fileId,
		void (^completion)(NSString *path)))loader;
- (void)notePeerChanged:(int64_t)peerId;
- (void)flushChangedPeers;
@end

@interface TGPeerStoreTests : XCTestCase @end

@implementation TGPeerStoreTests

- (void)setUp {
	[super setUp];
	[[TGPeerStore shared] reset];
	[[TGPeerStore shared] flushChangedPeers];
}

- (void)tearDown {
	[TGPeerStore setAvatarLoaderForTesting:nil];
	[[TGPeerStore shared] reset];
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	[super tearDown];
}

- (void)testUserRecordFromTDLibShape {
	NSDictionary *user = @{
		@"@type" : @"user",
		@"id" : @(42),
		@"first_name" : @"Ada",
		@"last_name" : @"Lovelace",
		@"usernames" : @{@"active_usernames" : @[@"ada"]},
		@"is_verified" : @YES,
		@"emoji_status" : @{
			@"@type" : @"emojiStatus",
			@"type" : @{
				@"@type" : @"emojiStatusTypeCustomEmoji",
				@"custom_emoji_id" : @(123456),
			},
		},
		@"status" : @{@"@type" : @"userStatusOnline"},
	};
	TGPeer *peer = [TGPeer peerFromUser:user];
	XCTAssertNotNil(peer);
	XCTAssertEqual(peer.peerId, (int64_t)42);
	XCTAssertTrue(peer.isUser);
	XCTAssertFalse(peer.isGroup);
	XCTAssertFalse(peer.isChannel);
	XCTAssertEqualObjects(peer.title, @"Ada Lovelace");
	XCTAssertEqualObjects(peer.initials, @"AL");
	XCTAssertEqualObjects(peer.username, @"ada");
	XCTAssertTrue(peer.verified);
	XCTAssertEqual(peer.emojiStatusId, (int64_t)123456);
	XCTAssertTrue(peer.online);
	XCTAssertEqualObjects(peer.lastSeenText, @"online");
	XCTAssertEqual(peer.memberCount, (NSInteger)0);
}

- (void)testChatRecordFromTDLibShape {
	NSDictionary *chat = @{
		@"@type" : @"chat",
		@"id" : @(-1007),
		@"title" : @"Legacy Builders",
		@"type" : @{
			@"@type" : @"chatTypeSupergroup",
			@"supergroup_id" : @(7),
			@"is_channel" : @NO,
		},
		@"member_count" : @(1234),
	};
	TGPeer *peer = [TGPeer peerFromChat:chat];
	XCTAssertNotNil(peer);
	XCTAssertEqual(peer.peerId, (int64_t)-1007);
	XCTAssertFalse(peer.isUser);
	XCTAssertTrue(peer.isGroup);
	XCTAssertFalse(peer.isChannel);
	XCTAssertEqualObjects(peer.title, @"Legacy Builders");
	XCTAssertEqualObjects(peer.initials, @"LB");
	XCTAssertEqual(peer.memberCount, (NSInteger)1234);
}

- (void)testInitialsSkipLeadingSymbols {
	NSDictionary *user = @{
		@"@type" : @"user",
		@"id" : @(43),
		@"first_name" : @"\U0001F600Bob",
		@"last_name" : @"",
	};
	TGPeer *peer = [TGPeer peerFromUser:user];
	XCTAssertEqualObjects(peer.initials, @"B");
}

- (void)testChangeBurstPostsOneNotificationWithEveryId {
	TGPeerStore *store = [TGPeerStore shared];
	__block NSInteger posts = 0;
	__block NSArray *lastIds = nil;
	id observer = [[NSNotificationCenter defaultCenter]
			addObserverForName:TGPeerStoreChangedNotification
						object:store queue:nil
					usingBlock:^(NSNotification *note) {
		posts++;
		lastIds = note.userInfo[@"ids"];
	}];

	for (NSInteger i = 1; i <= 40; i++)
		[store notePeerChanged:i];
	[store flushChangedPeers];

	[[NSNotificationCenter defaultCenter] removeObserver:observer];
	XCTAssertEqual(posts, (NSInteger)1);
	XCTAssertEqual(lastIds.count, (NSUInteger)40);
	XCTAssertEqual([NSSet setWithArray:lastIds].count, (NSUInteger)40);
}

- (void)testParallelRequestsShareOneDownloadPerFileId {
	int64_t peerId = 901;
	NSInteger fileId = 777;
	[TGClient shared].userPhotosById[@(peerId)] = @(fileId);

	__block NSInteger loads = 0;
	[TGPeerStore setAvatarLoaderForTesting:^(NSInteger askedFileId,
			void (^completion)(NSString *path)) {
		XCTAssertEqual(askedFileId, fileId);
		loads++;
		// A real download finishes after the callers of this tick have all
		// registered; deliver the fake path the same way.
		dispatch_async(dispatch_get_main_queue(), ^{
			completion(@"/nonexistent/TGPeerStoreTests-avatar.png");
		});
	}];

	__block NSInteger completions = 0;
	for (NSInteger i = 0; i < 6; i++){
		[[TGPeerStore shared] loadAvatarForPeer:peerId side:48
									completion:^(UIImage *image){
			(void)image;
			completions++;
		}];
	}

	NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2.0];
	while (completions < 6 && [deadline timeIntervalSinceNow] > 0)
		[[NSRunLoop currentRunLoop] runUntilDate:
				[NSDate dateWithTimeIntervalSinceNow:0.01]];

	XCTAssertEqual(loads, (NSInteger)1);
	XCTAssertEqual(completions, (NSInteger)6);
	[[TGClient shared].userPhotosById removeObjectForKey:@(peerId)];
}

/// A new picture used to keep the old face: the store remembered the first
/// file id for the peer and never asked again.
- (void)testNewPictureIsFetchedAfterUpdateUser {
	int64_t peerId = 905;
	[TGClient shared].userPhotosById[@(peerId)] = @(781);
	__block NSInteger asked = 0;
	[TGPeerStore setAvatarLoaderForTesting:^(NSInteger fileId, void (^completion)(NSString *)) {
		asked = fileId;
		completion(nil);
	}];
	[[TGPeerStore shared] loadAvatarForPeer:peerId side:48 completion:nil];
	XCTAssertEqual(asked, (NSInteger)781);

	[TGClient shared].userPhotosById[@(peerId)] = @(782);
	[[NSNotificationCenter defaultCenter] postNotificationName:TGFullInfoChangedNotification
			object:nil userInfo:@{@"kind" : @"user", @"id" : @(peerId)}];
	[[TGPeerStore shared] loadAvatarForPeer:peerId side:48 completion:nil];
	XCTAssertEqual(asked, (NSInteger)782);
	[[TGClient shared].userPhotosById removeObjectForKey:@(peerId)];
}

/// The chat list rows carry no photo, and a private chat's record has none
/// either (it is on the user); reading it there dropped every picture on each
/// list change and the avatars never stayed.
- (void)testChatListChangeKeepsKnownPicture {
	int64_t peerId = 906;
	TGClient *client = [TGClient shared];
	TGPeerStore *store = [TGPeerStore shared];
	client.userPhotosById[@(peerId)] = @(783);
	[TGPeerStore setAvatarLoaderForTesting:^(NSInteger fileId, void (^completion)(NSString *)) {
		(void)fileId;
		completion(nil);
	}];
	[store loadAvatarForPeer:peerId side:48 completion:nil];
	// The host decodes no file: the picture a download would leave goes in by hand.
	[[store valueForKey:@"_photos"] setObject:[UIImage new] forKey:@"906:48"];
	XCTAssertNotNil([store cachedAvatarForPeer:peerId side:48]);

	TGObjectLruCache *users = client.rawUsersById;
	if (!users)
		client.rawUsersById = [[TGObjectLruCache alloc] initWithCapacity:8];
	client.chatsById[@(peerId)] = [@{@"id" : @(peerId)} mutableCopy];
	client.rawUsersById[@(peerId)] = @{@"id" : @(peerId), @"profile_photo" : @{@"small" : @{@"id" : @(783)}}};
	NSArray *chats = client.chats;
	client.chats = @[@{@"id" : @(peerId)}];
	[[NSNotificationCenter defaultCenter] postNotificationName:TGChatsChangedNotification object:nil];
	XCTAssertNotNil([store cachedAvatarForPeer:peerId side:48]);
	client.chats = chats;
	[client.chatsById removeObjectForKey:@(peerId)];
	client.rawUsersById = users;
	[client.userPhotosById removeObjectForKey:@(peerId)];
}

/// At launch the list asks before updateNewChat lands; that lookup could go
/// unanswered, and every later ask queued behind it, so no avatar ever came.
- (void)testKnownPhotoSkipsAPendingLookup {
	int64_t peerId = 907;
	__block NSInteger asked = 0;
	[TGPeerStore setAvatarLoaderForTesting:^(NSInteger fileId, void (^completion)(NSString *)) {
		asked = fileId;
		completion(nil);
	}];
	[[TGPeerStore shared] loadAvatarForPeer:peerId side:48 completion:nil];   // goes to the server
	XCTAssertEqual(asked, (NSInteger)0);
	[TGClient shared].userPhotosById[@(peerId)] = @(784);
	[[TGPeerStore shared] loadAvatarForPeer:peerId side:48 completion:nil];
	XCTAssertEqual(asked, (NSInteger)784);
	[[TGClient shared].userPhotosById removeObjectForKey:@(peerId)];
}

- (void)testTimeoutNilFollowedByLatePathStillCompletes {
	int64_t peerId = 902;
	NSInteger fileId = 778;
	[TGClient shared].userPhotosById[@(peerId)] = @(fileId);

	__block void (^savedCompletion)(NSString *) = nil;
	[TGPeerStore setAvatarLoaderForTesting:^(NSInteger askedFileId,
			void (^completion)(NSString *path)) {
		XCTAssertEqual(askedFileId, fileId);
		savedCompletion = [completion copy];
	}];

	__block NSInteger completions = 0;
	[[TGPeerStore shared] loadAvatarForPeer:peerId side:48
								completion:^(UIImage *image){
		(void)image;
		completions++;
	}];

	// Simulate watchdog timeout (nil) while TGDownloadStore still holds the record,
	// followed by a late file completion.
	XCTAssertNotNil(savedCompletion);
	savedCompletion(nil);
	savedCompletion(@"/nonexistent/TGPeerStoreTests-late.png");

	NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2.0];
	while (completions < 2 && [deadline timeIntervalSinceNow] > 0)
		[[NSRunLoop currentRunLoop] runUntilDate:
				[NSDate dateWithTimeIntervalSinceNow:0.01]];

	XCTAssertEqual(completions, (NSInteger)1);
	[[TGClient shared].userPhotosById removeObjectForKey:@(peerId)];
}

@end
