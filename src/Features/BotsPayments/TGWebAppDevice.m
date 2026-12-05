#import "TGWebAppDevice.h"
#import <CoreLocation/CoreLocation.h>
#import <LocalAuthentication/LocalAuthentication.h>
#import <Security/Security.h>
#import <dlfcn.h>
#import "TGAlertSheet.h"
#import "TGChatListStore.h"
#import "TGGroupLogic.h"
#import "TGLocalization.h"
#import "TGSnackbar.h"
#import "TGWebAppAccess.h"

typedef void (^TGWebAppReply)(NSString *name, NSDictionary *data);

static NSString *const kTokenService = @"com.legacytg.webapp.biometry";
static const NSUInteger kTokenLimit = 1024;   // Bot API: a token is up to 1024 characters

@interface TGWebAppDevice () <CLLocationManagerDelegate>
@property (nonatomic, assign) int64_t botId;
@property (nonatomic, assign) NSInteger account;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, strong) CLLocationManager *manager;
@property (nonatomic, copy) TGWebAppReply locationReply;
@end

@implementation TGWebAppDevice

- (instancetype)initWithBot:(int64_t)botId name:(NSString *)name {
	if ((self = [super init])){
		_botId = botId;
		_name = [name copy] ?: @"";
		_account = [TGChatListStore activeAccountSlot];
	}
	return self;
}

- (void)dealloc {
	_manager.delegate = nil;
	[_manager stopUpdatingLocation];
}

- (BOOL)handleEvent:(NSString *)event data:(NSDictionary *)data inView:(UIView *)view
			  reply:(TGWebAppReply)reply {
	if ([event isEqualToString:@"web_app_check_location"])
		reply(@"location_checked", TGWebAppAccessState(
				TGWebAppAccess(self.account, self.botId, TGWebAppAccessLocation), [self locationAvailable]));
	else if ([event isEqualToString:@"web_app_request_location"])
		[self requestLocationInView:view reply:reply];
	else if ([event isEqualToString:@"web_app_biometry_get_info"])
		[self sendBiometryInfo:reply];
	else if ([event isEqualToString:@"web_app_biometry_request_access"])
		[self requestBiometryAccess:data inView:view reply:reply];
	else if ([event isEqualToString:@"web_app_biometry_request_auth"])
		[self authenticate:data reply:reply];
	else if ([event isEqualToString:@"web_app_biometry_update_token"])
		[self updateToken:data reply:reply];
	else
		return NO;
	return YES;
}

#pragma mark - location

- (BOOL)locationAvailable {
	CLAuthorizationStatus status = [CLLocationManager authorizationStatus];
	return [CLLocationManager locationServicesEnabled] &&
			status != kCLAuthorizationStatusDenied && status != kCLAuthorizationStatusRestricted;
}

- (void)requestLocationInView:(UIView *)view reply:(TGWebAppReply)reply {
	NSNumber *access = TGWebAppAccess(self.account, self.botId, TGWebAppAccessLocation);
	if (![self locationAvailable] || (access && !access.boolValue)){
		reply(@"location_requested", @{@"available" : @NO});
		return;
	}
	if (access){
		[self findLocation:reply];
		return;
	}
	NSString *question = TGStripBoldMarkers(TGLocalizedFormat(
			@"**%1$@** requests access to your **location**. You will be able to revoke this access in the profile page of **%2$@**.",
			self.name, self.name));
	__weak UIView *weakView = view;
	[TGAlertSheet showAlertActions:@[@"Decline", @"Allow"] title:nil message:question inView:view
						  onAction:^(NSInteger index){
		TGSetWebAppAccess(self.account, self.botId, TGWebAppAccessLocation, index == 1);
		if (index != 1){
			reply(@"location_requested", @{@"available" : @NO});
			return;
		}
		[TGSnackbar showInView:weakView text:TGStripBoldMarkers(TGLocalizedFormat(
				@"**%@** can now have access to your location.", self.name)) seconds:2 onCommit:nil];
		[self findLocation:reply];
	}];
}

- (void)findLocation:(TGWebAppReply)reply {
	if (self.locationReply)
		self.locationReply(@"location_requested", @{@"available" : @NO});   // asked again while waiting
	self.locationReply = reply;
	if (!self.manager){
		self.manager = [[CLLocationManager alloc] init];
		self.manager.delegate = self;
		self.manager.desiredAccuracy = kCLLocationAccuracyHundredMeters;
	}
	if ([self.manager respondsToSelector:@selector(requestWhenInUseAuthorization)])
		[self.manager requestWhenInUseAuthorization];
	[self.manager startUpdatingLocation];
}

- (void)finishLocation:(NSDictionary *)data {
	[self.manager stopUpdatingLocation];
	TGWebAppReply reply = self.locationReply;
	self.locationReply = nil;
	if (reply)
		reply(@"location_requested", data);
}

- (void)locationManager:(CLLocationManager *)manager didUpdateLocations:(NSArray *)locations {
	CLLocation *fix = locations.lastObject;
	if (fix)
		[self finishLocation:@{
			@"available" : @YES,
			@"latitude" : @(fix.coordinate.latitude), @"longitude" : @(fix.coordinate.longitude),
			@"altitude" : @(fix.altitude), @"course" : @(fix.course), @"speed" : @(fix.speed),
			@"horizontal_accuracy" : @(fix.horizontalAccuracy),
			@"vertical_accuracy" : @(fix.verticalAccuracy),
			@"course_accuracy" : [NSNull null], @"speed_accuracy" : [NSNull null],
		}];
}

- (void)locationManager:(CLLocationManager *)manager didFailWithError:(NSError *)error {
	// "Unknown" is the manager still looking; everything else is an answer.
	if (error.code != kCLErrorLocationUnknown)
		[self finishLocation:@{@"available" : @NO}];
}

#pragma mark - biometry

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability"
// ios8-guarded: every use goes through -biometryContext, nil before iOS 8.

/// Nil without a reader or a finger on it, and on every iOS before 8. The
/// framework is opened by hand: iOS 6 and 7 have none to link against.
- (LAContext *)biometryContext {
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		dlopen("/System/Library/Frameworks/LocalAuthentication.framework/LocalAuthentication", RTLD_LAZY);
	});
	LAContext *context = [[NSClassFromString(@"LAContext") alloc] init];
	return [context canEvaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics error:NULL]
			? context : nil;
}

- (BOOL)hasFace:(LAContext *)context {
	// ios11-guarded: biometryType 2 is Face ID; older systems only have Touch ID.
	return [context respondsToSelector:@selector(biometryType)] &&
			[[context valueForKey:@"biometryType"] integerValue] == 2;
}

- (NSNumber *)biometryAccess {
	return TGWebAppAccess(self.account, self.botId, TGWebAppAccessBiometry);
}

- (void)sendBiometryInfo:(TGWebAppReply)reply {
	LAContext *context = [self biometryContext];
	NSMutableDictionary *info = [TGWebAppAccessState([self biometryAccess], context != nil) mutableCopy];
	if (context){
		info[@"type"] = [self hasFace:context] ? @"face" : @"finger";
		info[@"token_saved"] = @([self token] != nil);
		info[@"device_id"] = [[[UIDevice currentDevice].identifierForVendor.UUIDString
				stringByReplacingOccurrencesOfString:@"-" withString:@""] lowercaseString] ?: @"";
	}
	reply(@"biometry_info_received", info);
}

- (void)requestBiometryAccess:(NSDictionary *)data inView:(UIView *)view reply:(TGWebAppReply)reply {
	LAContext *context = [self biometryContext];
	if (!context || [self biometryAccess]){
		[self sendBiometryInfo:reply];
		return;
	}
	NSString *question = TGLocalizedFormat([self hasFace:context]
			? @"Do you want to allow %@ to use Face ID?" : @"Do you want to allow %@ to use Touch ID?", self.name);
	NSString *reason = [data[@"reason"] isKindOfClass:NSString.class] ? data[@"reason"] : nil;
	[TGAlertSheet showAlertActions:@[@"No", @"Yes"] title:(reason.length ? question : nil)
			message:(reason.length ? reason : question) inView:view onAction:^(NSInteger index){
		TGSetWebAppAccess(self.account, self.botId, TGWebAppAccessBiometry, index == 1);
		[self sendBiometryInfo:reply];
	}];
}

- (void)authenticate:(NSDictionary *)data reply:(TGWebAppReply)reply {
	LAContext *context = [self biometryContext];
	if (!context || ![[self biometryAccess] boolValue]){
		reply(@"biometry_auth_requested", @{@"status" : @"failed"});
		return;
	}
	NSString *reason = [data[@"reason"] isKindOfClass:NSString.class] && [data[@"reason"] length]
			? data[@"reason"] : self.name;
	[context evaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics
			localizedReason:(reason.length ? reason : @"Telegram") reply:^(BOOL success, NSError *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			reply(@"biometry_auth_requested", success
					? @{@"status" : @"authorized", @"token" : [self token] ?: @""} : @{@"status" : @"failed"});
		});
	}];
}

#pragma clang diagnostic pop

- (void)updateToken:(NSDictionary *)data reply:(TGWebAppReply)reply {
	NSString *token = [data[@"token"] isKindOfClass:NSString.class] ? data[@"token"] : @"";
	BOOL ok = [self biometryContext] && [[self biometryAccess] boolValue] &&
			token.length <= kTokenLimit && [self storeToken:token];
	reply(@"biometry_token_updated", @{@"status" : !ok ? @"failed" : (token.length ? @"updated" : @"removed")});
}

/// ponytail: the app asks for the finger, the keychain only keeps the token to
/// this device; kSecAttrAccessControl would make the keychain ask itself.
- (NSMutableDictionary *)tokenQuery {
	return [@{
		(__bridge id)kSecClass       : (__bridge id)kSecClassGenericPassword,
		(__bridge id)kSecAttrService : kTokenService,
		(__bridge id)kSecAttrAccount : [NSString stringWithFormat:@"%ld.%lld", (long)self.account, self.botId],
	} mutableCopy];
}

- (NSString *)token {
	NSMutableDictionary *query = [self tokenQuery];
	query[(__bridge id)kSecReturnData] = @YES;
	query[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
	CFTypeRef found = NULL;
	if (SecItemCopyMatching((__bridge CFDictionaryRef)query, &found) != errSecSuccess || !found)
		return nil;
	return [[NSString alloc] initWithData:(__bridge_transfer NSData *)found encoding:NSUTF8StringEncoding];
}

- (BOOL)storeToken:(NSString *)token {
	NSMutableDictionary *query = [self tokenQuery];
	OSStatus cleared = SecItemDelete((__bridge CFDictionaryRef)query);
	if (!token.length)
		return cleared == errSecSuccess || cleared == errSecItemNotFound;
	query[(__bridge id)kSecValueData] = [token dataUsingEncoding:NSUTF8StringEncoding];
	query[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly;
	return SecItemAdd((__bridge CFDictionaryRef)query, NULL) == errSecSuccess;
}

@end
