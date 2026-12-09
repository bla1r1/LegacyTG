// TGStarsStoreTests.m - the request shapes the Premium, Stars and gift
// screens depend on.
//
// TDJSON is never loaded in this binary: every call lands in the client's
// outbox as JSON, so the test reads the same @type and fields the server
// would. The store owns the bodies, not a forwarder.
#import "TGTestRunner.h"
#import "TGClient.h"
#import "TGClientInternal.h"
#import "TGStarsStore.h"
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

- (void)testSponsoredClickRequestShape {
	TGClient *c = TGStarsTestClient();
	[[TGStarsStore shared] clickSponsoredMessage:15
										  inChat:7
									   mediaClick:YES
									fromFullscreen:NO
										completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"clickChatSponsoredMessage");
	XCTAssertNotNil(request);
	XCTAssertEqual([request[@"chat_id"] longLongValue], 7LL);
	XCTAssertEqual([request[@"message_id"] longLongValue], 15LL);
	XCTAssertTrue([request[@"is_media_click"] boolValue]);
	XCTAssertFalse([request[@"from_fullscreen"] boolValue]);
}

- (void)testSponsoredReportRequestShape {
	TGClient *c = TGStarsTestClient();
	[[TGStarsStore shared] reportSponsoredMessage:15
										   inChat:7
										   option:@"reason"
									   completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"reportChatSponsoredMessage");
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"option_id"], @"reason");
}

- (void)testVideoAdvertisementRequestShape {
	TGClient *c = TGStarsTestClient();
	[[TGStarsStore shared] videoAdvertisementsForChat:7
											  message:9
										   completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"getVideoMessageAdvertisements");
	XCTAssertNotNil(request);
	XCTAssertEqual([request[@"chat_id"] longLongValue], 7LL);
	XCTAssertEqual([request[@"message_id"] longLongValue], 9LL);
}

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
	[[TGStarsStore shared] sendPaidReactionInChat:-1001 messageId:55 starCount:10 anonymous:YES completion:nil];
	NSDictionary *request = TGStarsTestRequest(c, @"addPendingPaidMessageReaction");
	XCTAssertNotNil(request);
	XCTAssertEqual([request[@"chat_id"] longLongValue], -1001LL);
	XCTAssertEqual([request[@"message_id"] longLongValue], 55LL);
	XCTAssertEqual([request[@"star_count"] longLongValue], 10LL);
	XCTAssertEqualObjects(request[@"type"][@"@type"], @"paidReactionTypeAnonymous");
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

	[chats newsfeedForFolder:0 fromPosition:nil fromReadPosition:NO offset:0 limit:20 completion:nil];
	NSDictionary *nf = TGStarsTestRequest(c, @"getNewsfeed");
	XCTAssertEqual([nf[@"limit"] intValue], 20);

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

@end
