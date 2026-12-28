// TGStarsStoreTests.m - the request shapes the Premium, Stars and gift
// screens depend on.
//
// TDJSON is never loaded in this binary: every call lands in the client's
// outbox as JSON, so the test reads the same @type and fields the server
// would. The store owns the bodies, not a forwarder.
#import "TGGiftAuction.h"
#import "TGGiftShopLogic.h"
#import "TGTestRunner.h"
#import "TGClient.h"
#import "TGClientInternal.h"
#import "TGStarsStore.h"
#import "TGStarTransaction.h"
#import "TGChatListStore.h"
#import "TGGroupStore.h"

@interface TGStarsStoreTests : XCTestCase
@end

static TGClient *TGStarsTestClient(void) {
	TGClient *c = TGClient.shared;
	[c.outbox removeAllObjects];
	[c.pendingRequests removeAllObjects];
	return c;
}

static NSDictionary *TGStarsTestDecode(NSData *data) {
	NSString *json = [[NSString alloc] initWithData:data
										   encoding:NSUTF8StringEncoding];
	NSString *trimmed = [json componentsSeparatedByString:@"\0"][0];
	return [NSJSONSerialization JSONObjectWithData:
			[trimmed dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
}

/// The last request of `type`, @extra included: request: adds it.
static NSDictionary *TGStarsTestRequest(TGClient *c, NSString *type) {
	NSDictionary *found = nil;
	for (NSData *data in c.outbox){
		NSDictionary *request = TGStarsTestDecode(data);
		if ([request[@"@type"] isEqualToString:type])
			found = request;
	}
	return found;
}

@implementation TGStarsStoreTests

- (void)setUp {
	[super setUp];
	TGStarsTestClient();
}

#pragma mark - affiliate programs

- (void)testAffiliateSearchRequestShape {
	TGClient *c = TGStarsTestClient();
	[[TGStarsStore shared] searchAffiliateProgramsForKind:@"channel"
												botUserId:0
												   chatId:42
												 sortOrder:@"revenue"
												   offset:@""
													limit:20
											   completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"searchAffiliatePrograms");
	XCTAssertNotNil(request);
	NSDictionary *affiliate = request[@"affiliate"];
	XCTAssertEqualObjects(affiliate[@"@type"], @"affiliateTypeChannel");
	XCTAssertEqual([affiliate[@"chat_id"] longLongValue], 42LL);
	XCTAssertEqualObjects(request[@"sort_order"][@"@type"],
						  @"affiliateProgramSortOrderRevenue");
	XCTAssertEqualObjects(request[@"offset"], @"");
	XCTAssertEqual([request[@"limit"] intValue], 20);
}

- (void)testAffiliateConnectRequestShape {
	TGClient *c = TGStarsTestClient();
	[[TGStarsStore shared] connectAffiliateProgramForKind:@"bot"
												botUserId:77
												   chatId:0
										  programBotUserId:88
											   completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"connectAffiliateProgram");
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"affiliate"][@"@type"], @"affiliateTypeBot");
	XCTAssertEqual([request[@"affiliate"][@"user_id"] longLongValue], 77LL);
	XCTAssertEqual([request[@"bot_user_id"] longLongValue], 88LL);
}

- (void)testAffiliateChannelProgramRequestShape {
	TGClient *c = TGStarsTestClient();
	[[TGStarsStore shared] setChatAffiliateProgram:42
							   commissionPerMille:300
									   monthCount:12
									   completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"setChatAffiliateProgram");
	XCTAssertNotNil(request);
	XCTAssertEqual([request[@"chat_id"] longLongValue], 42LL);
	NSDictionary *parameters = request[@"parameters"];
	XCTAssertEqualObjects(parameters[@"@type"], @"affiliateProgramParameters");
	XCTAssertEqual([parameters[@"commission_per_mille"] intValue], 300);
	XCTAssertEqual([parameters[@"month_count"] intValue], 12);
}

#pragma mark - ads and speech

- (void)testSpeechRequestShape {
	TGClient *c = TGStarsTestClient();
	[[TGStarsStore shared] recognizeSpeechInChat:7 message:9 completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"recognizeSpeech");
	XCTAssertNotNil(request);
	XCTAssertEqual([request[@"chat_id"] longLongValue], 7LL);
	XCTAssertEqual([request[@"message_id"] longLongValue], 9LL);
}

#pragma mark - Premium, Stars and revenue

- (void)testPremiumStickersClampRequestShape {
	TGClient *c = TGStarsTestClient();
	[[TGStarsStore shared] premiumStickersWithLimit:500 completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"getPremiumStickers");
	XCTAssertNotNil(request);
	XCTAssertEqual([request[@"limit"] intValue], 100);
}

- (void)testStarTransactionsRequestShape {
	TGClient *c = TGStarsTestClient();
	[[TGStarsStore shared] starTransactionsForOwner:@"chat"
											ownerId:42
										  direction:@"incoming"
											 offset:@"next"
											  limit:500
										 completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"getStarTransactions");
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"owner_id"][@"@type"], @"messageSenderChat");
	XCTAssertEqual([request[@"owner_id"][@"chat_id"] longLongValue], 42LL);
	XCTAssertEqualObjects(request[@"direction"][@"@type"],
						  @"transactionDirectionIncoming");
	XCTAssertEqualObjects(request[@"offset"], @"next");
	XCTAssertEqual([request[@"limit"] intValue], 100);
}

- (void)testChatRevenueTransactionsRequestShape {
	TGClient *c = TGStarsTestClient();
	[[TGStarsStore shared] chatRevenueTransactionsForChat:7
												   offset:@""
													limit:20
											   completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"getChatRevenueTransactions");
	XCTAssertNotNil(request);
	XCTAssertEqual([request[@"chat_id"] longLongValue], 7LL);
	XCTAssertEqual([request[@"limit"] intValue], 20);
}

- (void)testStarRevenueStatisticsRequestShape {
	TGClient *c = TGStarsTestClient();
	[[TGStarsStore shared] starRevenueStatisticsForOwner:@"user"
												 ownerId:3
													dark:NO
											  completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"getStarRevenueStatistics");
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"owner_id"][@"@type"],
						  @"messageSenderUser");
	XCTAssertEqual([request[@"owner_id"][@"user_id"] longLongValue], 3LL);
	XCTAssertFalse([request[@"is_dark"] boolValue]);
}

#pragma mark - gifts and auctions

- (void)testGiftCollectionRequestShape {
	TGClient *c = TGStarsTestClient();
	[[TGStarsStore shared] giftCollectionsForOwner:@"chat"
										   ownerId:9
										completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"getGiftCollections");
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"owner_id"][@"@type"], @"messageSenderChat");
	XCTAssertEqual([request[@"owner_id"][@"chat_id"] longLongValue], 9LL);
}

- (void)testGiftResaleSearchRequestShape {
	TGClient *c = TGStarsTestClient();
	[[TGStarsStore shared] searchGiftsForResaleFromGift:5
												  order:@"price"
												 offset:@""
												  limit:20
											 completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"searchGiftsForResale");
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"gift_ids"], @[@(5LL)]);
	XCTAssertEqualObjects(request[@"order"][@"@type"],
						  @"giftForResaleOrderPrice");
	XCTAssertTrue([request[@"for_stars"] boolValue]);
	XCTAssertFalse([request[@"for_crafting"] boolValue]);
}

/// Send a Gift: which gift opens the form, which the resale, by official's rules.
- (void)testGiftTap_AndWhatTheReceiverAccepts {
	NSDictionary *plain = @{@"starCount" : @50};
	NSDictionary *limited = @{@"isLimited" : @YES, @"overallRemaining" : @4};
	NSDictionary *resold = @{@"isLimited" : @YES, @"overallRemaining" : @0, @"resaleCount" : @9};
	NSDictionary *gone = @{@"isLimited" : @YES, @"overallRemaining" : @0};
	NSDictionary *spent = @{@"hasUserLimit" : @YES, @"userRemaining" : @0};
	NSDictionary *auction = @{@"isAuction" : @YES};
	XCTAssertEqual(TGGiftTapFor(plain, NO), TGGiftTapSend);
	XCTAssertEqual(TGGiftTapFor(limited, NO), TGGiftTapSend);
	XCTAssertEqual(TGGiftTapFor(limited, YES), TGGiftTapSoldOut);
	XCTAssertEqual(TGGiftTapFor(resold, NO), TGGiftTapStore);
	XCTAssertEqual(TGGiftTapFor(gone, NO), TGGiftTapSoldOut);
	XCTAssertEqual(TGGiftTapFor(spent, NO), TGGiftTapLimit);
	XCTAssertEqual(TGGiftTapFor(auction, NO), TGGiftTapAuction);
	NSArray *all = @[plain, limited, resold];
	XCTAssertEqualObjects(TGGiftShopRows(all, YES, nil), @[resold]);
	XCTAssertEqualObjects(TGGiftShopRows(all, NO, @{@"unlimitedGifts" : @YES}), @[plain]);
	XCTAssertEqualObjects(TGGiftShopRows(all, NO, (@{@"upgradedGifts" : @YES})), @[resold]);
}

/// The bid list TDLib sends is sparse: a place between two of its lines is a
/// lower bound, and an equal bid ranks by who came first.
- (void)testGiftAuction_PlaceStateAndTimer {
	NSArray *levels = @[@{@"stars" : @900, @"date" : @10, @"place" : @1}, @{@"stars" : @800, @"date" : @20, @"place" : @2},
						@{@"stars" : @500, @"date" : @30, @"place" : @10}];
	BOOL about = NO;
	XCTAssertEqual(TGGiftAuctionPlace(levels, 1000, 50, &about), (NSInteger)1);
	XCTAssertFalse(about);
	XCTAssertEqual(TGGiftAuctionPlace(levels, 850, 50, &about), (NSInteger)2);
	XCTAssertFalse(about);
	XCTAssertEqual(TGGiftAuctionPlace(levels, 600, 50, &about), (NSInteger)2);
	XCTAssertTrue(about);
	XCTAssertEqual(TGGiftAuctionPlace(levels, 800, 15, NULL), (NSInteger)2, @"earlier than the equal bid");

	NSDictionary *a = TGFlattenGiftAuction(@{
		@"gift" : @{@"@type" : @"gift", @"id" : @"7", @"auction_info" : @{@"id" : @"cap", @"gifts_per_round" : @2},
				@"overall_limits" : @{@"total_count" : @100}},
		@"state" : @{@"@type" : @"auctionStateActive", @"start_date" : @1000, @"end_date" : @9000, @"left_item_count" : @40,
				@"current_round_number" : @3, @"total_round_count" : @50,
				@"bid_levels" : @[@{@"star_count" : @900, @"bid_date" : @10, @"position" : @1},
								  @{@"star_count" : @800, @"bid_date" : @20, @"position" : @2}],
				@"rounds" : @[@{@"number" : @1, @"duration" : @3600, @"extend_time" : @60, @"top_winner_count" : @5},
							  @{@"number" : @2, @"duration" : @120}],
				@"user_bid" : @{@"star_count" : @850, @"bid_date" : @30, @"next_bid_star_count" : @900,
						@"owner_id" : @{@"@type" : @"messageSenderUser", @"user_id" : @5}}}});
	XCTAssertEqualObjects(a[@"giftId"], @7);
	XCTAssertEqual(TGGiftAuctionBidState(a, 500), TGGiftBidEarly);
	XCTAssertEqual(TGGiftAuctionBidState(a, 2000), TGGiftBidWinning);
	NSMutableDictionary *worse = [a mutableCopy];
	worse[@"giftsPerRound"] = @1;
	XCTAssertEqual(TGGiftAuctionBidState(worse, 2000), TGGiftBidOutbid);
	XCTAssertEqualObjects(TGGiftAuctionTimer(a, 1800), @"02h 00m left");
	XCTAssertEqualObjects(TGGiftAuctionTimer(a, 939), @"auction starts in 01:01");
	XCTAssertNil(TGGiftAuctionTimer(a, 9001));
	NSArray *table = TGGiftAuctionTable(a, 2000);
	XCTAssertEqualObjects(table[2], (@[@"Current Round", @"3 of 50"]));
	table = TGGiftAuctionTable(a, 500);
	XCTAssertEqualObjects(table[4], (@[@"Round 1", @"1 hour + 1 minute for late bids in top 5"]));
	XCTAssertEqualObjects(table[5], (@[@"Rounds 2-50", @"2 minutes each"]));
}

- (void)testGiftAuctionUpdate_ReachesTheOpenScreen {
	TGClient *c = TGStarsTestClient();
	__block NSDictionary *got = nil;
	id token = [[NSNotificationCenter defaultCenter] addObserverForName:TGGiftAuctionChangedNotification object:nil queue:nil
			usingBlock:^(NSNotification *note){ got = note.object; }];
	[c handleUpdate:@{@"@type" : @"updateGiftAuctionState", @"state" : @{@"gift" : @{@"id" : @"9"},
			@"state" : @{@"@type" : @"auctionStateFinished", @"average_price" : @77}}}];
	[[NSNotificationCenter defaultCenter] removeObserver:token];
	XCTAssertEqualObjects(got[@"giftId"], @9);
	XCTAssertTrue([got[@"finished"] boolValue]);
}

- (void)testResaleOfGift_PagesWithItsOrder {
	TGClient *c = TGStarsTestClient();
	__block NSArray *got = nil;
	__block NSString *next = nil;
	[[TGStarsStore shared] resaleOfGift:5 order:@"giftForResaleOrderNumber" offset:@"p2"
			completion:^(NSArray *gifts, NSString *offset, NSInteger total, NSString *error){ got = gifts; next = offset; }];
	NSDictionary *request = TGStarsTestRequest(c, @"searchGiftsForResale");
	XCTAssertEqualObjects(request[@"order"][@"@type"], @"giftForResaleOrderNumber");
	XCTAssertEqualObjects(request[@"offset"], @"p2");
	[c handleUpdate:@{@"@type" : @"giftsForResale", @"@extra" : request[@"@extra"], @"total_count" : @40, @"next_offset" : @"p3",
			@"gifts" : @[@{@"@type" : @"giftForResale", @"gift" : @{@"@type" : @"upgradedGift", @"name" : @"Cap-7",
					@"title" : @"Cap", @"number" : @7, @"resale_parameters" : @{@"star_count" : @125}}}]}];
	XCTAssertEqualObjects(got.firstObject[@"name"], @"Cap-7");
	XCTAssertEqualObjects(got.firstObject[@"resaleStarCount"], @125);
	XCTAssertEqualObjects(next, @"p3");
}

- (void)testGiftAuctionStateRequestShape {
	TGClient *c = TGStarsTestClient();
	[[TGStarsStore shared] giftAuctionStateForAuction:@"auction-1"
										   completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"getGiftAuctionState");
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"auction_id"], @"auction-1");
}

#pragma mark - boosts and paid messages

- (void)testBoostChatRequestShape {
	TGClient *c = TGStarsTestClient();
	[[TGStarsStore shared] boostChat:7 slotIds:@[@1, @2] completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"boostChat");
	XCTAssertNotNil(request);
	XCTAssertEqual([request[@"chat_id"] longLongValue], 7LL);
	XCTAssertEqualObjects(request[@"slot_ids"], (@[@1, @2]));
}

- (void)testChatBoostStatusRequestShape {
	TGClient *c = TGStarsTestClient();
	[[TGStarsStore shared] chatBoostStatusForChat:7 completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"getChatBoostStatus");
	XCTAssertNotNil(request);
	XCTAssertEqual([request[@"chat_id"] longLongValue], 7LL);
}

- (void)testPaidMessageStarCountRequestShape {
	TGClient *c = TGStarsTestClient();
	[[TGStarsStore shared] setChatPaidMessageStarCount:7 count:5 completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"setChatPaidMessageStarCount");
	XCTAssertNotNil(request);
	XCTAssertEqual([request[@"chat_id"] longLongValue], 7LL);
	XCTAssertEqual([request[@"paid_message_star_count"] intValue], 5);
}

- (void)testGiveawayInfoRequestShape {
	TGClient *c = TGStarsTestClient();
	[[TGStarsStore shared] giveawayInfoForChat:7 message:9 completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"getGiveawayInfo");
	XCTAssertEqual([request[@"chat_id"] longLongValue], 7LL);
	XCTAssertEqual([request[@"message_id"] longLongValue], 9LL);
}

- (void)testGiftCollectionChanges_RequestShapes {
	TGClient *c = TGStarsTestClient();
	TGStarsStore *store = [TGStarsStore shared];
	[store createGiftCollection:@"Bears" giftIds:@[@"a"] owner:@"user" ownerId:11 completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"createGiftCollection");
	XCTAssertEqualObjects(request[@"name"], @"Bears");
	XCTAssertEqualObjects(request[@"received_gift_ids"], @[@"a"]);
	XCTAssertEqualObjects(request[@"owner_id"][@"@type"], @"messageSenderUser");

	[store renameGiftCollection:4 to:@"Cats" owner:@"user" ownerId:11 completion:nil];
	request = TGStarsTestRequest(c, @"setGiftCollectionName");
	XCTAssertEqual([request[@"collection_id"] intValue], 4);
	XCTAssertEqualObjects(request[@"name"], @"Cats");

	[store setGifts:@[@"a"] inCollection:4 added:YES owner:@"chat" ownerId:-100 completion:nil];
	request = TGStarsTestRequest(c, @"addGiftCollectionGifts");
	XCTAssertEqualObjects(request[@"owner_id"][@"@type"], @"messageSenderChat");
	XCTAssertEqualObjects(request[@"received_gift_ids"], @[@"a"]);
	[store setGifts:@[@"a"] inCollection:4 added:NO owner:@"user" ownerId:11 completion:nil];
	XCTAssertNotNil(TGStarsTestRequest(c, @"removeGiftCollectionGifts"));

	[store reorderGiftCollections:@[@5, @4] owner:@"user" ownerId:11 completion:nil];
	XCTAssertEqualObjects(TGStarsTestRequest(c, @"reorderGiftCollections")[@"collection_ids"], (@[@5, @4]));
	[store deleteGiftCollection:4 owner:@"user" ownerId:11 completion:nil];
	XCTAssertEqual([TGStarsTestRequest(c, @"deleteGiftCollection")[@"collection_id"] intValue], 4);
}

- (void)testRefundStarPaymentRequestShape {
	TGClient *c = TGStarsTestClient();
	[[TGStarsStore shared] refundStarPaymentForUser:42 chargeId:@"chg_123" completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"refundStarPayment");
	XCTAssertNotNil(request);
	XCTAssertEqual([request[@"user_id"] longLongValue], 42LL);
	XCTAssertEqualObjects(request[@"telegram_payment_charge_id"], @"chg_123");
}

- (void)testSendPaidReactionRequestShape {
	TGClient *c = TGStarsTestClient();
	[[TGStarsStore shared] sendPaidReactionInChat:-1001 messageId:55 starCount:10 type:@{@"@type" : @"paidReactionTypeAnonymous"} completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"addPendingPaidMessageReaction");
	XCTAssertNotNil(request);
	XCTAssertEqual([request[@"chat_id"] longLongValue], -1001LL);
	XCTAssertEqual([request[@"message_id"] longLongValue], 55LL);
	XCTAssertEqual([request[@"star_count"] longLongValue], 10LL);
	XCTAssertEqualObjects(request[@"type"][@"@type"], @"paidReactionTypeAnonymous");
}

/// A tap sent the reaction under the account's own name whatever was picked
/// before.
- (void)testPaidReactionKeepsTheNameTelegramRemembers {
	TGClient *c = TGStarsTestClient();
	[c handleUpdate:@{@"@type" : @"updateDefaultPaidReactionType",
			@"type" : @{@"@type" : @"paidReactionTypeChat", @"chat_id" : @-1005}}];
	[[TGStarsStore shared] sendPaidReactionInChat:-1001 messageId:55 starCount:1 type:nil completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"addPendingPaidMessageReaction");
	XCTAssertEqual([request[@"type"][@"chat_id"] longLongValue], -1005LL);
	c.defaultPaidReactionTypeValue = nil;
}

- (void)testSendGiftRequestShape {
	TGClient *c = TGStarsTestClient();
	[[TGStarsStore shared] sendGift:99 toOwner:@"user" ownerId:77 text:@"Happy!" isPrivate:NO payForUpgrade:NO completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"sendGift");
	XCTAssertNotNil(request);
	XCTAssertEqual([request[@"gift_id"] longLongValue], 99LL);
	XCTAssertEqualObjects(request[@"owner_id"][@"@type"], @"messageSenderUser");
	XCTAssertEqual([request[@"owner_id"][@"user_id"] longLongValue], 77LL);
	XCTAssertEqualObjects(request[@"text"][@"text"], @"Happy!");
}

- (void)testGiftAuctionResaleGiveawayAndWidgetRequestShapes {
	TGClient *c = TGStarsTestClient();
	TGStarsStore *store = [TGStarsStore shared];

	[store placeGiftAuctionBidForGift:12 starCount:250 userId:7 text:@"" isPrivate:NO completion:nil];
	NSDictionary *bid = TGStarsTestRequest(c, @"placeGiftAuctionBid");
	XCTAssertEqual([bid[@"gift_id"] longLongValue], 12LL);
	XCTAssertEqual([bid[@"star_count"] longLongValue], 250LL);

	[store sendResoldGiftNamed:@"PlushPepe-1" toOwner:@"user" ownerId:7 starCount:500 text:@"" isPrivate:NO completion:nil];
	NSDictionary *resold = TGStarsTestRequest(c, @"sendResoldGift");
	XCTAssertEqualObjects(resold[@"gift_name"], @"PlushPepe-1");
	XCTAssertEqualObjects(resold[@"price"][@"@type"], @"giftResalePriceStar");
	XCTAssertEqual([resold[@"price"][@"star_count"] longLongValue], 500LL);

	[store setGiftResaleStarPrice:300 forReceivedGift:@"rg_1" completion:nil];
	NSDictionary *sell = TGStarsTestRequest(c, @"setGiftResalePrice");
	XCTAssertEqualObjects(sell[@"received_gift_id"], @"rg_1");
	XCTAssertEqual([sell[@"price"][@"star_count"] longLongValue], 300LL);

	[store launchPrepaidGiveaway:88 boostedChatId:-100 winnerCount:5 starCount:1000 winnersSelectionDate:1700000000 onlyNewMembers:YES hasPublicWinners:YES prizeDescription:@"Prize" completion:nil];
	NSDictionary *gw = TGStarsTestRequest(c, @"launchPrepaidGiveaway");
	XCTAssertEqual([gw[@"giveaway_id"] longLongValue], 88LL);
	XCTAssertEqual([gw[@"winner_count"] intValue], 5);

	[store widgetPublicDataForChat:-100 messageId:42 completion:nil];
	NSDictionary *wd = TGStarsTestRequest(c, @"getWidgetPublicData");
	XCTAssertEqual([wd[@"chat_id"] longLongValue], -100LL);
	XCTAssertEqual([wd[@"message_id"] longLongValue], 42LL);
}

- (void)testGiftActionsNewsfeedAndCommunitiesRequests {
	TGClient *c = TGStarsTestClient();
	TGStarsStore *stars = [TGStarsStore shared];

	[stars toggleGiftIsSaved:@"rg_42" saved:YES completion:nil];
	NSDictionary *saved = TGStarsTestRequest(c, @"toggleGiftIsSaved");
	XCTAssertEqualObjects(saved[@"received_gift_id"], @"rg_42");
	XCTAssertTrue([saved[@"is_saved"] boolValue]);

	[stars setPinnedGifts:@[@"rg_1", @"rg_2"] ownerKind:@"user" ownerId:7 completion:nil];
	NSDictionary *pinned = TGStarsTestRequest(c, @"setPinnedGifts");
	XCTAssertEqualObjects(pinned[@"received_gift_ids"], (@[@"rg_1", @"rg_2"]));

	[stars upgradeGift:@"rg_9" connection:@"" keepDetails:YES starCount:25 completion:nil];
	NSDictionary *up = TGStarsTestRequest(c, @"upgradeGift");
	XCTAssertEqualObjects(up[@"received_gift_id"], @"rg_9");
	XCTAssertEqual([up[@"star_count"] longLongValue], 25LL);

	[stars userChatBoostsInChat:-100 userId:7 completion:nil];
	NSDictionary *ub = TGStarsTestRequest(c, @"getUserChatBoosts");
	XCTAssertEqual([ub[@"chat_id"] longLongValue], -100LL);
	XCTAssertEqual([ub[@"user_id"] longLongValue], 7LL);

	TGChatListStore *chats = [TGChatListStore shared];
	[chats markChatAsNotSpam:-55 completion:nil];
	XCTAssertEqual([TGStarsTestRequest(c, @"markChatAsNotSpam")[@"chat_id"] longLongValue], -55LL);

	[chats newsfeedFromPosition:nil fromReadPosition:NO offset:0 limit:20 completion:nil];
	NSDictionary *nf = TGStarsTestRequest(c, @"getNewsfeed");
	XCTAssertEqual([nf[@"limit"] intValue], 20);
	// 1.8.73 has one feed for all folders.
	XCTAssertNil(nf[@"chat_folder_id"]);
	__block NSInteger feedAsked = 0;
	id feed = [[NSNotificationCenter defaultCenter] addObserverForName:TGNewsfeedChangedNotification
			object:nil queue:nil usingBlock:^(NSNotification *note){ feedAsked++; }];
	[c handleUpdate:@{@"@type" : @"updateNewsfeedSettings", @"settings" : @{@"@type" : @"newsfeedSettings"}}];
	XCTAssertEqual(feedAsked, 1);
	[[NSNotificationCenter defaultCenter] removeObserver:feed];

	[chats setChat:-99 hiddenFromChatLists:YES completion:nil];
	NSDictionary *hid = TGStarsTestRequest(c, @"toggleChatIsHiddenFromChatLists");
	XCTAssertEqual([hid[@"chat_id"] longLongValue], -99LL);
	XCTAssertTrue([hid[@"is_hidden_from_chat_lists"] boolValue]);

	TGGroupStore *groups = [TGGroupStore shared];
	[groups communityAdministrators:123 completion:nil];
	XCTAssertEqual([TGStarsTestRequest(c, @"getCommunityAdministrators")[@"community_id"] longLongValue], 123LL);

	[groups communityBannedMembers:123 query:@"" offset:0 limit:20 completion:nil];
	XCTAssertEqual([TGStarsTestRequest(c, @"getCommunityBannedMembers")[@"community_id"] longLongValue], 123LL);

	[groups setCommunity:123 userId:9 adminRights:@{@"can_ban_members" : @YES} completion:nil];
	NSDictionary *adm = TGStarsTestRequest(c, @"setCommunityMemberAdministratorRights");
	XCTAssertEqual([adm[@"user_id"] longLongValue], 9LL);
	XCTAssertTrue([adm[@"rights"][@"can_ban_members"] boolValue]);

	[groups communityMemberChats:123 userId:9 completion:nil];
	XCTAssertEqual([TGStarsTestRequest(c, @"getCommunityMemberChats")[@"community_id"] longLongValue], 123LL);
}

/// A tap on any transaction with a person in it offered to refund it, which
/// only a bot can do; the page official opens was missing.
- (void)testStarTransactionPage {
	NSDictionary *sale = @{@"id" : @"t1", @"date" : @1, @"star_amount" : @{@"star_count" : @90}, @"type" : @{
			@"@type" : @"starTransactionTypeBotInvoiceSale", @"user_id" : @7, @"product_info" : @{@"title" : @"Hat"},
			@"affiliate" : @{@"commission_per_mille" : @105, @"affiliate_chat_id" : @9, @"star_amount" : @{@"star_count" : @10}}}};
	NSDictionary *page = TGStarTransactionPage(sale);
	XCTAssertEqualObjects(page[@"title"], @"Hat");
	NSArray *table = page[@"table"];
	XCTAssertEqualObjects(table[0][@"title"], @"Referred User");
	XCTAssertEqualObjects(table[1][@"title"], @"Affiliate");
	XCTAssertEqualObjects(table[2][@"value"], @"10.5% (10 Stars)");

	page = TGStarTransactionPage(@{@"star_amount" : @{@"star_count" : @80}, @"type" : @{
			@"@type" : @"starTransactionTypePaidMessageReceive", @"sender_id" : @{@"@type" : @"messageSenderUser", @"user_id" : @7},
			@"message_count" : @2, @"commission_per_mille" : @200, @"commission_star_amount" : @{@"star_count" : @20}}});
	XCTAssertEqualObjects(page[@"title"], @"Fee for 2 Messages");
	XCTAssertEqualObjects(page[@"text"], @"You receive **80%** of the price that you charge for each incoming message.");
	XCTAssertEqualObjects(page[@"table"][1][@"value"], @"100 Stars");
	XCTAssertEqualObjects(page[@"table"][2][@"value"], @"20%");

	page = TGStarTransactionPage(@{@"star_amount" : @{@"star_count" : @-5}, @"type" : @{
			@"@type" : @"starTransactionTypeChannelPaidReactionSend", @"chat_id" : @-100, @"message_id" : @44}});
	XCTAssertEqualObjects(page[@"title"], @"Star reaction");
	XCTAssertEqualObjects(page[@"table"][0][@"title"], @"To");
	XCTAssertEqualObjects(page[@"table"][1][@"messageId"], @44);
	XCTAssertEqualObjects(TGStarTransactionPage(@{@"type" : @{@"@type" : @"starTransactionTypeAppStoreDeposit"}})[@"table"][0][@"value"], @"App Store");
}

@end
