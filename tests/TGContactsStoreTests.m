// TGContactsStoreTests.m - the Contacts screen's store seam.
//
// Each test sends one store call and reads the request the store put in the
// client's outbox: the shape of the request is the contract the screen has
// with Telegram, so that is what is asserted.
#import "TGTestRunner.h"
#import "TGClient.h"
#import "TGClientInternal.h"
#import "TGContactsStore.h"
#import "TGContactSort.h"

@interface TGContactsStoreTests : XCTestCase @end

static NSDictionary *TCSDecode(NSData *data) {
	NSString *json = [[NSString alloc] initWithData:data
										   encoding:NSUTF8StringEncoding];
	NSString *trimmed = [json componentsSeparatedByString:@"\0"][0];
	return [NSJSONSerialization JSONObjectWithData:
			[trimmed dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
}

static NSDictionary *TCSRequest(NSString *type) {
	NSDictionary *found = nil;
	for (NSData *data in [TGClient shared].outbox){
		NSDictionary *request = TCSDecode(data);
		if ([request[@"@type"] isEqualToString:type])
			found = request;
	}
	return found;
}

@implementation TGContactsStoreTests

- (void)setUp {
	[[TGClient shared].outbox removeAllObjects];
	[[TGClient shared].pendingRequests removeAllObjects];
	[TGClient shared].rawUsersById = nil;
}

- (void)testContactsAsksForTheList {
	[[TGContactsStore shared] contactsWithCompletion:^(NSArray *users){}];
	NSDictionary *request = TCSRequest(@"getContacts");
	XCTAssertNotNil(request);
}

- (void)testContactsReusesCachedRawUsersWithoutSendingGetUser {
	TGObjectLruCache *cache = [[TGObjectLruCache alloc] initWithCapacity:16];
	cache[@(7)] = @{
		@"@type" : @"user",
		@"id" : @(7),
		@"first_name" : @"Ada",
		@"last_name" : @"Lovelace",
		@"usernames" : @{@"@type" : @"usernames", @"active_usernames" : @[@"ada"]},
	};
	[TGClient shared].rawUsersById = cache;

	__block NSArray *got = nil;
	[[TGContactsStore shared] contactsWithCompletion:^(NSArray *users){ got = users; }];
	NSDictionary *req = TCSRequest(@"getContacts");
	XCTAssertNotNil(req);
	NSString *extra = req[@"@extra"];
	XCTAssertNotNil(extra);
	[[TGClient shared].outbox removeAllObjects];

	[[TGClient shared] handleUpdate:@{
		@"@type" : @"users",
		@"@extra" : extra,
		@"user_ids" : @[@(7)],
	}];

	XCTAssertNil(TCSRequest(@"getUser"));
	XCTAssertEqual(got.count, (NSUInteger)1);
	XCTAssertEqualObjects(got[0][@"first_name"], @"Ada");
	XCTAssertEqualObjects(got[0][@"username"], @"ada");
}

- (void)testImportedCountAsksTheAccount {
	[[TGContactsStore shared] importedContactCountWithCompletion:^(NSInteger count){}];
	NSDictionary *request = TCSRequest(@"getImportedContactCount");
	XCTAssertNotNil(request);
}

- (void)testAddContactCarriesTheUserAndTheName {
	[[TGContactsStore shared] addContactWithUserId:42
										 firstName:@"Ann"
										  lastName:@"Lee"
											 phone:@"+1555"
										completion:^(BOOL ok){}];
	NSDictionary *request = TCSRequest(@"addContact");
	XCTAssertNotNil(request);
	XCTAssertEqual([request[@"user_id"] longLongValue], 42LL);
	XCTAssertEqualObjects(request[@"contact"][@"@type"], @"importedContact");
	XCTAssertEqualObjects(request[@"contact"][@"first_name"], @"Ann");
	XCTAssertEqualObjects(request[@"contact"][@"last_name"], @"Lee");
	XCTAssertEqualObjects(request[@"contact"][@"phone_number"], @"+1555");
	XCTAssertEqualObjects(request[@"share_phone_number"], @NO);
}

// Parity: a profile that hides its number offers Share My Phone Number
// (official NewContactScreen shareViaException); the switch reaches addContact.
- (void)testAddContactCanShareThePhone {
	[[TGContactsStore shared] addContactWithUserId:43
										 firstName:@"Bob"
										  lastName:@""
											 phone:@"+1556"
											  note:@{@"@type" : @"formattedText", @"text" : @"from work"}
										sharePhone:YES
										completion:^(BOOL ok){}];
	NSDictionary *request = TCSRequest(@"addContact");
	XCTAssertEqual([request[@"user_id"] longLongValue], 43LL);
	XCTAssertEqualObjects(request[@"share_phone_number"], @YES);
	// addContact writes the note as well: without it a rename wiped it.
	XCTAssertEqualObjects(request[@"contact"][@"note"][@"text"], @"from work");
}

- (void)testImportContactSendsOneImportedContact {
	[[TGContactsStore shared] importContactNamed:@" Ann "
										lastName:@" Lee "
										   phone:@"+1 555"
									  completion:^(int64_t userId){}];
	NSDictionary *request = TCSRequest(@"importContacts");
	XCTAssertNotNil(request);
	NSArray *contacts = request[@"contacts"];
	XCTAssertEqual(contacts.count, (NSUInteger)1);
	NSDictionary *contact = contacts.firstObject;
	XCTAssertEqualObjects(contact[@"@type"], @"importedContact");
	XCTAssertEqualObjects(contact[@"phone_number"], @"+1555");
	XCTAssertEqualObjects(contact[@"first_name"], @"Ann");
	XCTAssertEqualObjects(contact[@"last_name"], @"Lee");
}

- (void)testImportContactWithoutNameAnswersZeroWithoutARequest {
	[[TGContactsStore shared] importContactNamed:@""
										lastName:@""
										   phone:@"+1555"
									  completion:^(int64_t userId){
		XCTAssertEqual(userId, 0LL);
	}];
	XCTAssertNil(TCSRequest(@"importContacts"));
}

- (void)testAddUserIsTheSingleMemberForm {
	[[TGContactsStore shared] addUser:7 toChat:9 completion:^(BOOL ok, NSArray *refused, NSString *why){}];
	NSDictionary *request = TCSRequest(@"addChatMember");
	XCTAssertNotNil(request);
	XCTAssertEqual([request[@"chat_id"] longLongValue], 9LL);
	XCTAssertEqual([request[@"user_id"] longLongValue], 7LL);
	XCTAssertEqual([request[@"forward_limit"] integerValue], 100);
}

- (void)testAddUsersIsOneBatchRequest {
	[[TGContactsStore shared] addUsers:@[@7, @8] toChat:9
							completion:^(BOOL ok, NSArray *refused, NSString *why){}];
	NSDictionary *request = TCSRequest(@"addChatMembers");
	XCTAssertNotNil(request);
	XCTAssertEqual([request[@"chat_id"] longLongValue], 9LL);
	XCTAssertEqualObjects(request[@"user_ids"], (@[@7, @8]));
	XCTAssertNil(request[@"forward_limit"], @"addChatMembers has no forward_limit");
}

- (void)testCreateGroupNamesTheChat {
	[[TGContactsStore shared] createGroupNamed:@"Team" withUsers:@[@7]
									completion:^(int64_t chatId, NSArray *failed, NSString *why){}];
	NSDictionary *request = TCSRequest(@"createNewBasicGroupChat");
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"title"], @"Team");
	XCTAssertEqualObjects(request[@"user_ids"], (@[@7]));
	XCTAssertEqual([request[@"message_auto_delete_time"] integerValue], 0);
}

- (void)testInviteLinkUsesActiveUsernameOrFallback {
	XCTAssertEqualObjects(TGAccountInviteLinkFromUsernames(@{@"active_usernames" : @[@"alice", @"alice2"]}),
						  @"https://t.me/alice");
	XCTAssertEqualObjects(TGAccountInviteLinkFromUsernames(@{@"active_usernames" : @[]}),
						  @"https://t.me/");
	XCTAssertEqualObjects(TGAccountInviteLinkFromUsernames(nil), @"https://t.me/");
}

- (void)testNormalizePhoneBookContactsDeduplicatesAndFilters {
	NSArray *raw = @[
		@{@"firstName" : @" Alice ", @"lastName" : @"Smith", @"phone" : @"+1 (234) 567-8900"},
		@{@"firstName" : @"Dup", @"lastName" : @"", @"phone" : @"+12345678900"},
		@{@"firstName" : @"", @"lastName" : @"", @"phone" : @"+19999999999"},
		@{@"firstName" : @"Short", @"lastName" : @"", @"phone" : @"12"},
	];
	NSArray *normalized = TGNormalizePhoneBookContacts(raw);
	XCTAssertEqual(normalized.count, (NSUInteger)1);
	NSDictionary *first = normalized[0];
	XCTAssertEqualObjects(first[@"@type"], @"importedContact");
	XCTAssertEqualObjects(first[@"phone_number"], @"+12345678900");
	XCTAssertEqualObjects(first[@"first_name"], @"Alice");
	XCTAssertEqualObjects(first[@"last_name"], @"Smith");
}

- (void)testFormatAndStripPhoneNumber {
	XCTAssertEqualObjects(TGFormatPhoneNumber(@"+12345678900"), @"+1 234 567 8900");
	XCTAssertEqualObjects(TGFormatPhoneNumber(@"+380501234567"), @"+380 501 234 567");
	XCTAssertEqualObjects(TGStripPhoneFormatting(@"+1 (234) 567-8900"), @"+12345678900");
}

- (void)testImportPhoneBookContactsSendsImportAndQueriesCount {
	[[TGContactsStore shared] importPhoneBookContacts:@[
		@{@"firstName" : @"Bob", @"lastName" : @"", @"phone" : @"+1 555 123 4567"}
	] completion:^(NSInteger count) { (void)count; }];
	NSDictionary *req = TCSRequest(@"importContacts");
	XCTAssertNotNil(req);
	XCTAssertEqual([req[@"contacts"] count], (NSUInteger)1);
}

- (void)testMergeContactSearchResultsDeduplicatesById {
	NSArray *local = @[@{@"id" : @1, @"first_name" : @"Alice"}];
	NSArray *server = @[@{@"id" : @1, @"first_name" : @"Alice"},
			@{@"id" : @2, @"first_name" : @"Bob"}];
	NSArray *merged = TGContactsMergeSearchResults(local, server);
	XCTAssertEqual(merged.count, (NSUInteger)2);
	XCTAssertEqualObjects(merged[0][@"id"], @1);
	XCTAssertEqualObjects(merged[1][@"id"], @2);
}

- (void)testContactFormattedNoteTrimsAndDropsBlank {
	XCTAssertNil(TGContactFormattedNote(nil));
	XCTAssertNil(TGContactFormattedNote(@"   \n "));
	NSDictionary *note = TGContactFormattedNote(@"  Met at conference  ");
	XCTAssertEqualObjects(note[@"@type"], @"formattedText");
	XCTAssertEqualObjects(note[@"text"], @"Met at conference");
}

- (void)testNewChannelSanitizedInputRequiresNonEmptyTitle {
	XCTAssertNil(TGNewChannelSanitizedInput(nil, @"desc"));
	XCTAssertNil(TGNewChannelSanitizedInput(@"   ", @"desc"));
	NSDictionary *clean = TGNewChannelSanitizedInput(@"  News  ", @"  Daily updates ");
	XCTAssertEqualObjects(clean[@"title"], @"News");
	XCTAssertEqualObjects(clean[@"description"], @"Daily updates");
}

@end
