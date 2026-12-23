#import "TGWebAppDevice.h"
#import <CoreLocation/CoreLocation.h>
#import <CoreMotion/CoreMotion.h>
#import <LocalAuthentication/LocalAuthentication.h>
#import <Security/Security.h>
#import <dlfcn.h>
#import "TGAlertSheet.h"
#import "TGChatListStore.h"
#import "TGGroupLogic.h"
#import "TGLocalization.h"
#import "TGSnackbar.h"
#import "TGWebAppAccess.h"
#import "TGWebAppEvents.h"
#import "TGMessageStore.h"
#import "TGSendStore.h"
#import "TGDevStore.h"
#import "TGProfileStore.h"
#import "TGSettingsStore.h"
#import "TGForwardPicker.h"
#import "TGURLSafety.h"

typedef void (^TGWebAppReply)(NSString *name, NSDictionary *data);

static NSString *const kTokenService = @"com.legacytg.webapp.biometry";
static NSString *const kSecureService = @"com.legacytg.webapp.secure";
static const NSUInteger kTokenLimit = 1024;   // Bot API: a token is up to 1024 characters

@interface TGWebAppDevice () <CLLocationManagerDelegate>
@property (nonatomic, assign) int64_t botId;
@property (nonatomic, assign) NSInteger account;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, strong) CLLocationManager *manager;
@property (nonatomic, copy) TGWebAppReply locationReply;
@property (nonatomic, strong) CMMotionManager *motion;
/// The sensor events go out while the page is open, not as one answer.
@property (nonatomic, copy) TGWebAppReply sensorReply;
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
	[_motion stopAccelerometerUpdates];
	[_motion stopGyroUpdates];
	[_motion stopDeviceMotionUpdates];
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
	else if ([event isEqualToString:@"web_app_request_phone"])
		[self requestPhoneInView:view reply:reply];
	else if ([event isEqualToString:@"web_app_request_write_access"])
		[self requestWriteAccessInView:view reply:reply];
	else if ([event hasPrefix:@"web_app_device_storage_"] || [event hasPrefix:@"web_app_secure_storage_"])
		[self storage:event data:data reply:reply];
	else if ([event isEqualToString:@"web_app_read_text_from_clipboard"])
		reply(@"clipboard_text_received", @{@"req_id" : data[@"req_id"] ?: @"",
				@"data" : [UIPasteboard generalPasteboard].string ?: [NSNull null]});
	else if ([event isEqualToString:@"web_app_request_emoji_status_access"])
		[self requestEmojiAccessInView:view reply:reply];
	else if ([event isEqualToString:@"web_app_set_emoji_status"])
		[self setEmojiStatus:data inView:view reply:reply];
	else if ([event isEqualToString:@"web_app_request_file_download"])
		[self download:data inView:view reply:reply];
	else if ([event isEqualToString:@"web_app_send_prepared_message"])
		[self sendPrepared:data inView:view reply:reply];
	else if ([event hasPrefix:@"web_app_start_"] || [event hasPrefix:@"web_app_stop_"])
		return [self sensor:event data:data reply:reply];
	else
		return NO;
	return YES;
}

#pragma mark - phone and messages

/// Official sends the user's own contact to the bot's chat, after asking.
- (void)requestPhoneInView:(UIView *)view reply:(TGWebAppReply)reply {
	NSDictionary *me = [TGMessageStore shared].me;
	NSString *phone = [me[@"phone_number"] isKindOfClass:NSString.class] ? me[@"phone_number"] : @"";
	int64_t botId = self.botId;
	[TGAlertSheet showAlertActions:@[TGLocalized(@"Cancel"), TGLocalized(@"OK")]
			title:TGLocalized(@"Share Phone Number?")
			message:TGLocalizedFormat(@"%@ will know your phone number. This can be useful for integration with other services.", self.name)
			inView:view onAction:^(NSInteger index){
		if (index != 1 || !phone.length){
			reply(@"phone_requested", @{@"status" : @"cancelled"});
			return;
		}
		NSString *name = [[NSString stringWithFormat:@"%@ %@", me[@"first_name"] ?: @"", me[@"last_name"] ?: @""]
				stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
		[[TGSendStore shared] sendContactNamed:name phone:phone toChat:botId];
		reply(@"phone_requested", @{@"status" : @"sent"});
	}];
}

- (void)requestWriteAccessInView:(UIView *)view reply:(TGWebAppReply)reply {
	int64_t botId = self.botId;
	NSString *name = self.name;
	__weak UIView *weakView = view;
	[[TGDevStore shared] canBotSendMessages:botId completion:^(BOOL can, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			if (can || !weakView){
				reply(@"write_access_requested", @{@"status" : can ? @"allowed" : @"cancelled"});
				return;
			}
			[TGAlertSheet showAlertActions:@[TGLocalized(@"Cancel"), TGLocalized(@"Allow")]
					title:TGLocalized(@"Allow Sending Messages?")
					message:TGLocalizedFormat(@"This will allow the bot %@ to message you on Telegram.", name)
					inView:weakView onAction:^(NSInteger index){
				if (index != 1){
					reply(@"write_access_requested", @{@"status" : @"cancelled"});
					return;
				}
				[[TGDevStore shared] allowBotToSendMessages:botId completion:^(BOOL ok, NSString *failure){
					dispatch_async(dispatch_get_main_queue(), ^{
						reply(@"write_access_requested", @{@"status" : ok ? @"allowed" : @"cancelled"});
					});
				}];
			}];
		});
	}];
}

#pragma mark - storage

/// Device storage lives in the defaults, secure storage as one keychain item
/// per bot, both per account, as official keeps them per bot and user.
- (void)storage:(NSString *)event data:(NSDictionary *)data reply:(TGWebAppReply)reply {
	BOOL secure = [event hasPrefix:@"web_app_secure_storage_"];
	NSString *slot = [NSString stringWithFormat:@"%ld.%lld", (long)self.account, self.botId];
	NSString *defaultsKey = [@"TGWebAppStorage." stringByAppendingString:slot];
	NSMutableDictionary *query = [@{(__bridge id)kSecClass : (__bridge id)kSecClassGenericPassword,
									(__bridge id)kSecAttrService : kSecureService,
									(__bridge id)kSecAttrAccount : slot} mutableCopy];
	NSMutableDictionary *store = [NSMutableDictionary dictionary];
	if (secure){
		NSMutableDictionary *read = [query mutableCopy];
		read[(__bridge id)kSecReturnData] = @YES;
		read[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
		CFTypeRef found = NULL;
		if (SecItemCopyMatching((__bridge CFDictionaryRef)read, &found) == errSecSuccess && found){
			NSDictionary *saved = [NSJSONSerialization JSONObjectWithData:(__bridge_transfer NSData *)found options:0 error:nil];
			if ([saved isKindOfClass:NSDictionary.class])
				[store addEntriesFromDictionary:saved];
		}
	} else {
		NSDictionary *saved = [[NSUserDefaults standardUserDefaults] dictionaryForKey:defaultsKey];
		if (saved)
			[store addEntriesFromDictionary:saved];
	}
	BOOL changed = NO;
	NSDictionary *answer = TGWebAppStorageAnswer(event, data, store, &changed);
	if (changed && secure){
		SecItemDelete((__bridge CFDictionaryRef)query);
		if (store.count){
			query[(__bridge id)kSecValueData] = [NSJSONSerialization dataWithJSONObject:store options:0 error:nil];
			query[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly;
			SecItemAdd((__bridge CFDictionaryRef)query, NULL);
		}
	} else if (changed){
		[[NSUserDefaults standardUserDefaults] setObject:store forKey:defaultsKey];
	}
	reply(answer[@"name"], answer[@"data"]);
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

#pragma mark - emoji status, downloads, prepared messages

- (void)requestEmojiAccessInView:(UIView *)view reply:(TGWebAppReply)reply {
	int64_t botId = self.botId;
	[TGAlertSheet showAlertActions:@[TGLocalized(@"Decline"), TGLocalized(@"Allow")] title:nil
			message:TGLocalizedFormat(@"%1$@ requests access to set your emoji status. You will be able to revoke this access in the profile page of %2$@.",
									  self.name, self.name)
			inView:view onAction:^(NSInteger index){
		if (index != 1){
			reply(@"emoji_status_access_requested", @{@"status" : @"cancelled"});
			return;
		}
		[[TGDevStore shared] setBotCanManageEmojiStatus:YES forBot:botId completion:^(BOOL ok, NSString *error){
			dispatch_async(dispatch_get_main_queue(), ^{
				reply(@"emoji_status_access_requested", @{@"status" : ok ? @"allowed" : @"cancelled"});
			});
		}];
	}];
}

/// The server keeps emoji statuses for Premium accounts and says so itself.
- (void)setEmojiStatus:(NSDictionary *)data inView:(UIView *)view reply:(TGWebAppReply)reply {
	int64_t emojiId = [data[@"custom_emoji_id"] longLongValue];
	NSInteger duration = [data[@"duration"] integerValue];
	if (!emojiId){
		reply(@"emoji_status_failed", @{@"error" : @"SUGGESTED_EMOJI_INVALID"});
		return;
	}
	[TGAlertSheet showAlertActions:@[TGLocalized(@"Cancel"), TGLocalized(@"Confirm")]
			title:TGLocalized(@"Set Emoji Status")
			message:TGLocalizedFormat(@"Do you want to set this emoji status suggested by %@?", self.name)
			inView:view onAction:^(NSInteger index){
		if (index != 1){
			reply(@"emoji_status_failed", @{@"error" : @"USER_DECLINED"});
			return;
		}
		NSInteger until = duration > 0 ? (NSInteger)[[NSDate date] timeIntervalSince1970] + duration : 0;
		[[TGProfileStore shared] setEmojiStatus:emojiId expirationDate:until completion:^(BOOL ok, NSString *error){
			dispatch_async(dispatch_get_main_queue(), ^{
				if (ok) reply(@"emoji_status_set", @{});
				else reply(@"emoji_status_failed", @{@"error" : @"SERVER_ERROR"});
			});
		}];
	}];
}

/// Official saves the file to Photos or Files; this app hands the address to
/// Safari, which downloads what its iOS version can open.
- (void)download:(NSDictionary *)data inView:(UIView *)view reply:(TGWebAppReply)reply {
	NSURL *url = [data[@"url"] isKindOfClass:NSString.class] ? [NSURL URLWithString:data[@"url"]] : nil;
	NSString *file = [data[@"file_name"] isKindOfClass:NSString.class] ? data[@"file_name"] : url.lastPathComponent;
	if (![url.scheme.lowercaseString isEqualToString:@"https"]){
		reply(@"file_download_requested", @{@"status" : @"cancelled"});
		return;
	}
	[TGAlertSheet showAlertActions:@[TGLocalized(@"Cancel"), TGLocalized(@"Download")]
			title:TGLocalized(@"Download Document")
			message:TGLocalizedFormat(@"%1$@ suggests you to download %2$@%3$@.", self.name, file ?: @"", @"")
			inView:view onAction:^(NSInteger index){
		BOOL go = index == 1 && TGOpenSafeExternalURL(url);
		reply(@"file_download_requested", @{@"status" : go ? @"downloading" : @"cancelled"});
	}];
}

static UIViewController *TGWebAppHost(UIView *view) {
	for (UIResponder *r = view; r; r = r.nextResponder)
		if ([r isKindOfClass:UIViewController.class])
			return (UIViewController *)r;
	return nil;
}

/// Official's Share Message: the bot's prepared inline result, sent to a chat
/// the user picks.
- (void)sendPrepared:(NSDictionary *)data inView:(UIView *)view reply:(TGWebAppReply)reply {
	NSString *preparedId = [data[@"id"] isKindOfClass:NSString.class] ? data[@"id"] : nil;
	UINavigationController *nav = TGWebAppHost(view).navigationController;
	if (!preparedId.length || !nav){
		reply(@"prepared_message_failed", @{@"error" : @"MESSAGE_EXPIRED"});
		return;
	}
	[[TGSettingsStore shared] preparedInlineMessageFromBot:self.botId preparedMessageId:preparedId
												completion:^(NSDictionary *prepared){
		dispatch_async(dispatch_get_main_queue(), ^{
			NSString *resultId = [prepared[@"result"][@"id"] isKindOfClass:NSString.class] ? prepared[@"result"][@"id"] : nil;
			if (!resultId.length){
				reply(@"prepared_message_failed", @{@"error" : @"MESSAGE_EXPIRED"});
				return;
			}
			int64_t queryId = [prepared[@"id"] longLongValue];
			TGForwardPicker *picker = [[TGForwardPicker alloc] init];
			picker.accepts = ^BOOL(int64_t chatId){
				return [[TGSendStore shared] targets:prepared ofBot:0 coverChat:chatId];
			};
			picker.onPicked = ^(int64_t chatId){
				[[TGSendStore shared] sendInlineQueryResult:resultId queryId:queryId toChat:chatId thread:0];
				reply(@"prepared_message_sent", @{});
			};
			// ponytail: a Back out of the picker is not heard; the page's own
			// timeout covers it, official answers USER_DECLINED at once.
			[nav pushViewController:picker animated:YES];
		});
	}];
}

#pragma mark - sensors

/// Bot API's three sensors over CoreMotion; refresh_rate is in ms, 20-1000.
- (BOOL)sensor:(NSString *)event data:(NSDictionary *)data reply:(TGWebAppReply)reply {
	NSString *kind = nil;
	for (NSString *candidate in @[@"accelerometer", @"gyroscope", @"device_orientation"])
		if ([event hasSuffix:candidate])
			kind = candidate;
	if (!kind)
		return NO;
	if (!self.motion)
		self.motion = [[CMMotionManager alloc] init];
	CMMotionManager *motion = self.motion;
	BOOL start = [event hasPrefix:@"web_app_start_"];
	BOOL available = [kind isEqualToString:@"accelerometer"] ? motion.accelerometerAvailable
			: [kind isEqualToString:@"gyroscope"] ? motion.gyroAvailable : motion.deviceMotionAvailable;
	if (!available){
		reply([kind stringByAppendingString:@"_failed"], @{@"error" : @"UNSUPPORTED"});
		return YES;
	}
	if (!start){
		if ([kind isEqualToString:@"accelerometer"]) [motion stopAccelerometerUpdates];
		else if ([kind isEqualToString:@"gyroscope"]) [motion stopGyroUpdates];
		else [motion stopDeviceMotionUpdates];
		reply([kind stringByAppendingString:@"_stopped"], @{});
		return YES;
	}
	NSInteger rate = MAX(20, MIN(1000, [data[@"refresh_rate"] integerValue] ?: 1000));
	NSTimeInterval interval = rate / 1000.0;
	NSOperationQueue *main = [NSOperationQueue mainQueue];
	if ([kind isEqualToString:@"accelerometer"]){
		motion.accelerometerUpdateInterval = interval;
		[motion startAccelerometerUpdatesToQueue:main withHandler:^(CMAccelerometerData *d, NSError *e){
			// CoreMotion counts in g; the page wants m/s².
			if (d) reply(@"accelerometer_changed", @{@"x" : @(d.acceleration.x * 9.81),
					@"y" : @(d.acceleration.y * 9.81), @"z" : @(d.acceleration.z * 9.81)});
		}];
	} else if ([kind isEqualToString:@"gyroscope"]){
		motion.gyroUpdateInterval = interval;
		[motion startGyroUpdatesToQueue:main withHandler:^(CMGyroData *d, NSError *e){
			if (d) reply(@"gyroscope_changed", @{@"x" : @(d.rotationRate.x), @"y" : @(d.rotationRate.y),
					@"z" : @(d.rotationRate.z)});
		}];
	} else {
		motion.deviceMotionUpdateInterval = interval;
		[motion startDeviceMotionUpdatesToQueue:main withHandler:^(CMDeviceMotion *d, NSError *e){
			if (d) reply(@"device_orientation_changed", @{@"absolute" : @NO, @"alpha" : @(d.attitude.yaw),
					@"beta" : @(d.attitude.pitch), @"gamma" : @(d.attitude.roll)});
		}];
	}
	reply([kind stringByAppendingString:@"_started"], @{});
	return YES;
}

@end
