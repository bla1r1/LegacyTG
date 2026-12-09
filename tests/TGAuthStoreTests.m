// TGAuthStoreTests.m - the request shapes the sign-in screens depend on.
//
// TGAccountStore owns the authorization requests; the login screens name the
// step and the store builds the TDLib object. TDJSON is never loaded here, so
// the outbox holds exactly what the server would have seen.
#import "TGTestRunner.h"
#import "TGTransport.h"
#import "TGClient.h"
#import "TGClientInternal.h"
#import "TGAccountStore.h"
#import "TGPhoneNumberRules.h"
#import "TGQRCodeLink.h"

@interface TGAuthStoreTests : XCTestCase
@end

static TGClient *TGAUClient(void) {
	TGClient *c = TGClient.shared;
	[c.outbox removeAllObjects];
	[c.pendingRequests removeAllObjects];
	return c;
}

static NSDictionary *TGAUDecode(NSData *data) {
	NSString *json = [[NSString alloc] initWithData:data
										   encoding:NSUTF8StringEncoding];
	NSString *trimmed = [json componentsSeparatedByString:@"\0"][0];
	return [NSJSONSerialization JSONObjectWithData:
			[trimmed dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
}

static NSDictionary *TGAURequest(TGClient *c, NSString *type) {
	NSDictionary *found = nil;
	for (NSData *data in c.outbox){
		NSDictionary *request = TGAUDecode(data);
		if ([request[@"@type"] isEqualToString:type])
			found = request;
	}
	return found;
}

/// Answers the last request that carried @extra, as tdjson's result does.
static void TGAUAnswer(TGClient *c, NSDictionary *answer) {
	NSDictionary *sent = nil;
	for (NSData *data in c.outbox){
		NSDictionary *request = TGAUDecode(data);
		if (request[@"@extra"])
			sent = request;
	}
	if (!sent)
		return;
	NSMutableDictionary *reply = [answer mutableCopy];
	reply[@"@extra"] = sent[@"@extra"];
	[c handleUpdate:reply];
}

@implementation TGAuthStoreTests

- (void)setUp {
	[super setUp];
	TGAUClient();
}

#pragma mark - the phone, code and password steps

- (void)testSendPhoneNumberRequestShape {
	TGClient *c = TGAUClient();
	[[TGTransport shared] testSetAvailable:YES];
	c.authState = TGAuthStateWaitPhoneNumber;
	[[TGAccountStore shared] sendPhoneNumber:@"+15551234567"];
	NSDictionary *request = TGAURequest(c, @"setAuthenticationPhoneNumber");
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"phone_number"], @"+15551234567");
	[[TGTransport shared] testSetAvailable:NO];
}

- (void)testSendCodeRequestShape {
	TGClient *c = TGAUClient();
	[[TGAccountStore shared] sendCode:@"12345"];
	NSDictionary *request = TGAURequest(c, @"checkAuthenticationCode");
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"code"], @"12345");
}

- (void)testSendPasswordRequestShape {
	TGClient *c = TGAUClient();
	[[TGAccountStore shared] sendPassword:@"hunter2"];
	NSDictionary *request = TGAURequest(c, @"checkAuthenticationPassword");
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"password"], @"hunter2");
}

- (void)testResendCodeRequestShape {
	TGClient *c = TGAUClient();
	[[TGAccountStore shared] resendAuthenticationCode];
	NSDictionary *request = TGAURequest(c, @"resendAuthenticationCode");
	XCTAssertNotNil(request);
}

#pragma mark - registration, email and recovery

- (void)testRegisterRequestShape {
	TGClient *c = TGAUClient();
	[[TGAccountStore shared] registerWithFirstName:@"Ada"
										  lastName:@"Lovelace"
										completion:nil];
	NSDictionary *request = TGAURequest(c, @"registerUser");
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"first_name"], @"Ada");
	XCTAssertEqualObjects(request[@"last_name"], @"Lovelace");
	XCTAssertFalse([request[@"disable_notification"] boolValue]);
}

- (void)testSendEmailAddressRequestShape {
	TGClient *c = TGAUClient();
	[[TGAccountStore shared] sendEmailAddress:@"ada@example.com"];
	NSDictionary *request = TGAURequest(c, @"setAuthenticationEmailAddress");
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"email_address"], @"ada@example.com");
}

- (void)testSendEmailCodeRequestShape {
	TGClient *c = TGAUClient();
	[[TGAccountStore shared] sendEmailCode:@"54321"];
	NSDictionary *request = TGAURequest(c, @"checkAuthenticationEmailCode");
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"code"][@"@type"],
						  @"emailAddressAuthenticationCode");
	XCTAssertEqualObjects(request[@"code"][@"code"], @"54321");
}

- (void)testPasswordRecoveryRequestShape {
	TGClient *c = TGAUClient();
	[[TGAccountStore shared] requestPasswordRecoveryWithCompletion:nil];
	NSDictionary *request = TGAURequest(c, @"requestAuthenticationPasswordRecovery");
	XCTAssertNotNil(request);
}

- (void)testRecoverPasswordRequestShape {
	TGClient *c = TGAUClient();
	[[TGAccountStore shared] recoverPasswordWithCode:@"654321" completion:nil];
	NSDictionary *checked =
			TGAURequest(c, @"checkAuthenticationPasswordRecoveryCode");
	XCTAssertNotNil(checked);
	XCTAssertEqualObjects(checked[@"recovery_code"], @"654321");
	TGAUAnswer(c, @{@"@type" : @"ok"});
	NSDictionary *request = TGAURequest(c, @"recoverAuthenticationPassword");
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"recovery_code"], @"654321");
	XCTAssertEqualObjects(request[@"new_password"], @"");
	XCTAssertEqualObjects(request[@"new_hint"], @"");
}

#pragma mark - QR, web tokens and push codes

- (void)testRequestQrCodeRequestShape {
	TGClient *c = TGAUClient();
	c.authState = TGAuthStateWaitPhoneNumber;
	[[TGAccountStore shared] requestQrCodeAuthentication];
	NSDictionary *request = TGAURequest(c, @"requestQrCodeAuthentication");
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"other_user_ids"], @[]);
}

- (void)testConfirmQrLinkRequestShape {
	TGClient *c = TGAUClient();
	[[TGAccountStore shared] confirmQrCodeAuthenticationLink:@"tg://login?token=1"
												completion:nil];
	NSDictionary *request = TGAURequest(c, @"confirmQrCodeAuthentication");
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"link"], @"tg://login?token=1");
}

- (void)testWebTokenRequestShape {
	TGClient *c = TGAUClient();
	[[TGAccountStore shared] checkAuthenticationWebToken:@"token"
												   dcId:2
											 completion:nil];
	NSDictionary *request = TGAURequest(c, @"checkAuthenticationWebToken");
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"token"], @"token");
	XCTAssertEqual([request[@"dc_id"] intValue], 2);
}

- (void)testFirebaseSmsRequestShape {
	TGClient *c = TGAUClient();
	[[TGAccountStore shared] sendAuthenticationFirebaseSms:@"secret"
											   completion:nil];
	NSDictionary *request = TGAURequest(c, @"sendAuthenticationFirebaseSms");
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"token"], @"secret");
}

- (void)testReportCodeMissingRequestShape {
	TGClient *c = TGAUClient();
	[[TGAccountStore shared] reportAuthenticationCodeMissing];
	NSDictionary *request = TGAURequest(c, @"reportAuthenticationCodeMissing");
	XCTAssertNotNil(request);
}

#pragma mark - countries

- (void)testPhoneNumberInfoRequestShape {
	TGClient *c = TGAUClient();
	[[TGAccountStore shared] phoneNumberInfoForPrefix:@"+1555" completion:nil];
	NSDictionary *request = TGAURequest(c, @"getPhoneNumberInfo");
	XCTAssertNotNil(request);
	XCTAssertEqualObjects(request[@"phone_number_prefix"], @"+1555");
}

- (void)testCountriesRequestShape {
	TGClient *c = TGAUClient();
	[[TGAccountStore shared] countriesWithCompletion:nil];
	NSDictionary *request = TGAURequest(c, @"getCountries");
	XCTAssertNotNil(request);
}

#pragma mark - full login flows (Phone, Code, 2FA, QR, Email, Registration)

- (void)testFullLoginFlow_PhoneToCodeToPasswordToReady {
	TGClient *c = TGAUClient();
	[[TGTransport shared] testSetAvailable:YES];

	// 1. WaitPhoneNumber -> send phone number
	[c handleUpdate:@{
		@"@type" : @"updateAuthorizationState",
		@"authorization_state" : @{@"@type" : @"authorizationStateWaitPhoneNumber"}
	}];
	XCTAssertEqual(c.authState, TGAuthStateWaitPhoneNumber);
	[[TGAccountStore shared] sendPhoneNumber:@"+491711234567"];
	NSDictionary *phoneReq = TGAURequest(c, @"setAuthenticationPhoneNumber");
	XCTAssertEqualObjects(phoneReq[@"phone_number"], @"+491711234567");

	// 2. WaitCode -> inspect code_info and submit code
	[c.outbox removeAllObjects];
	[c handleUpdate:@{
		@"@type" : @"updateAuthorizationState",
		@"authorization_state" : @{
			@"@type" : @"authorizationStateWaitCode",
			@"code_info" : @{
				@"phone_number" : @"+491711234567",
				@"type" : @{@"@type" : @"authenticationCodeTypeTelegramMessage", @"length" : @5},
				@"timeout" : @60
			}
		}
	}];
	XCTAssertEqual(c.authState, TGAuthStateWaitCode);
	XCTAssertEqual([c.codeInfo[@"type"][@"length"] integerValue], 5);
	[[TGAccountStore shared] sendCode:@"54321"];
	NSDictionary *codeReq = TGAURequest(c, @"checkAuthenticationCode");
	XCTAssertEqualObjects(codeReq[@"code"], @"54321");

	// 3. WaitPassword -> inspect hint/recovery and submit 2FA password
	[c.outbox removeAllObjects];
	[c handleUpdate:@{
		@"@type" : @"updateAuthorizationState",
		@"authorization_state" : @{
			@"@type" : @"authorizationStateWaitPassword",
			@"password_hint" : @"my-hint",
			@"has_recovery_email_address" : @YES,
			@"recovery_email_address_pattern" : @"a***@example.com"
		}
	}];
	XCTAssertEqual(c.authState, TGAuthStateWaitPassword);
	XCTAssertEqualObjects(c.loginPasswordInfo[@"password_hint"], @"my-hint");
	XCTAssertEqualObjects(c.loginPasswordInfo[@"recovery_email_address_pattern"], @"a***@example.com");
	[[TGAccountStore shared] sendPassword:@"s3cr3t"];
	NSDictionary *passReq = TGAURequest(c, @"checkAuthenticationPassword");
	XCTAssertEqualObjects(passReq[@"password"], @"s3cr3t");

	// 4. Ready
	[c handleUpdate:@{
		@"@type" : @"updateAuthorizationState",
		@"authorization_state" : @{@"@type" : @"authorizationStateReady"}
	}];
	XCTAssertEqual(c.authState, TGAuthStateReady);
	[[TGTransport shared] testSetAvailable:NO];
}

- (void)testFullLoginFlow_QRRequestRefreshGuardAndReady {
	TGClient *c = TGAUClient();
	[[TGTransport shared] testSetAvailable:YES];

	// 1. From WaitPhoneNumber -> request QR
	[c handleUpdate:@{
		@"@type" : @"updateAuthorizationState",
		@"authorization_state" : @{@"@type" : @"authorizationStateWaitPhoneNumber"}
	}];
	[[TGAccountStore shared] requestQrCodeAuthentication];
	XCTAssertNotNil(TGAURequest(c, @"requestQrCodeAuthentication"));

	// 2. TDLib sends WaitOtherDeviceConfirmation with link
	[c.outbox removeAllObjects];
	[c handleUpdate:@{
		@"@type" : @"updateAuthorizationState",
		@"authorization_state" : @{
			@"@type" : @"authorizationStateWaitOtherDeviceConfirmation",
			@"link" : @"tg://login?token=AQAB_first_token"
		}
	}];
	XCTAssertEqual(c.authState, TGAuthStateWaitOtherDeviceConfirmation);
	XCTAssertEqualObjects(c.qrCodeLink, @"tg://login?token=AQAB_first_token");
	XCTAssertTrue(TGQRCodeIsAuthTransferLink(c.qrCodeLink));

	// 3. Second requestQrCodeAuthentication while already waiting is ignored (no "unexpected" error)
	[[TGAccountStore shared] requestQrCodeAuthentication];
	XCTAssertNil(TGAURequest(c, @"requestQrCodeAuthentication"));

	// 4. TDLib refreshes token after 30s -> qrCodeLink updates
	[c handleUpdate:@{
		@"@type" : @"updateAuthorizationState",
		@"authorization_state" : @{
			@"@type" : @"authorizationStateWaitOtherDeviceConfirmation",
			@"link" : @"tg://login?token=AQAB_refreshed_token"
		}
	}];
	XCTAssertEqualObjects(c.qrCodeLink, @"tg://login?token=AQAB_refreshed_token");

	// 5. Other device confirms -> Ready; calling requestQrCodeAuthentication in Ready is ignored
	[c handleUpdate:@{
		@"@type" : @"updateAuthorizationState",
		@"authorization_state" : @{@"@type" : @"authorizationStateReady"}
	}];
	XCTAssertEqual(c.authState, TGAuthStateReady);
	[c.outbox removeAllObjects];
	[[TGAccountStore shared] requestQrCodeAuthentication];
	XCTAssertNil(TGAURequest(c, @"requestQrCodeAuthentication"));
	[[TGTransport shared] testSetAvailable:NO];
}

- (void)testFullLoginFlow_EmailAndRegistration {
	TGClient *c = TGAUClient();

	[c handleUpdate:@{
		@"@type" : @"updateAuthorizationState",
		@"authorization_state" : @{@"@type" : @"authorizationStateWaitEmailAddress"}
	}];
	XCTAssertEqual(c.authState, TGAuthStateWaitEmailAddress);
	[[TGAccountStore shared] sendEmailAddress:@"user@example.com"];
	XCTAssertEqualObjects(TGAURequest(c, @"setAuthenticationEmailAddress")[@"email_address"],
			@"user@example.com");

	[c.outbox removeAllObjects];
	[c handleUpdate:@{
		@"@type" : @"updateAuthorizationState",
		@"authorization_state" : @{
			@"@type" : @"authorizationStateWaitEmailCode",
			@"code_info" : @{@"email_address_pattern" : @"u***@example.com", @"length" : @6}
		}
	}];
	XCTAssertEqual(c.authState, TGAuthStateWaitEmailCode);
	XCTAssertEqual([c.emailCodeInfo[@"code_info"][@"length"] integerValue], 6);
	[[TGAccountStore shared] sendEmailCode:@"123456"];
	XCTAssertEqualObjects(TGAURequest(c, @"checkAuthenticationEmailCode")[@"code"][@"code"], @"123456");

	[c.outbox removeAllObjects];
	[c handleUpdate:@{
		@"@type" : @"updateAuthorizationState",
		@"authorization_state" : @{
			@"@type" : @"authorizationStateWaitRegistration",
			@"terms_of_service" : @{@"text" : @{@"text" : @"Be nice."}}
		}
	}];
	XCTAssertEqual(c.authState, TGAuthStateWaitRegistration);
	XCTAssertEqualObjects(c.registrationTermsText, @"Be nice.");
	[[TGAccountStore shared] registerWithFirstName:@"Dmytro" lastName:@"" completion:nil];
	NSDictionary *regReq = TGAURequest(c, @"registerUser");
	XCTAssertEqualObjects(regReq[@"first_name"], @"Dmytro");
}

- (void)testFullLoginFlow_PhoneRulesAndQRLinkParsing {
	XCTAssertTrue(TGPhoneNumberLooksInternational(@"+491711234567"));
	XCTAssertTrue(TGPhoneNumberLooksInternational(@"00380501234567"));
	XCTAssertFalse(TGPhoneNumberLooksInternational(@"1711234567"));
	XCTAssertEqual(TGPhoneCallingCodeLength(@"15551234567"), (NSUInteger)1);
	XCTAssertEqual(TGPhoneCallingCodeLength(@"491711234567"), (NSUInteger)2);
	XCTAssertEqual(TGPhoneCallingCodeLength(@"380501234567"), (NSUInteger)3);
	XCTAssertTrue(TGQRCodeIsAuthTransferLink(@"tg://login?token=abc123"));
	XCTAssertFalse(TGQRCodeIsAuthTransferLink(@"https://t.me/durov"));
	XCTAssertEqualObjects(TGQRCodeUsername(@"https://t.me/durov"), @"durov");
}

@end
