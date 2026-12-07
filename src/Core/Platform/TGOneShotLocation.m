#import "TGOneShotLocation.h"
#import "TGLocalization.h"

@interface TGOneShotLocation () <CLLocationManagerDelegate>
@property (nonatomic, strong) CLLocationManager *manager;
@property (nonatomic, copy) void (^done)(CLLocation *, NSString *);
@property (nonatomic, strong) TGOneShotLocation *keepAlive;   // until the fix comes
@end

@implementation TGOneShotLocation

+ (void)locate:(void (^)(CLLocation *, NSString *))done {
	if (![CLLocationManager locationServicesEnabled] ||
		[CLLocationManager authorizationStatus] == kCLAuthorizationStatusDenied){
		if (done) done(nil, TGLocalized(@"Please allow Telegram to access your location."));
		return;
	}
	TGOneShotLocation *one = [[TGOneShotLocation alloc] init];
	one.done = done;
	one.keepAlive = one;
	one.manager = [[CLLocationManager alloc] init];
	one.manager.delegate = one;
	one.manager.desiredAccuracy = kCLLocationAccuracyHundredMeters;
	// iOS 8 asks before it locates; before that the first start asks.
	if ([one.manager respondsToSelector:@selector(requestWhenInUseAuthorization)])
		[one.manager performSelector:@selector(requestWhenInUseAuthorization)];
	[one.manager startUpdatingLocation];
}

- (void)finish:(CLLocation *)location error:(NSString *)error {
	[self.manager stopUpdatingLocation];
	self.manager.delegate = nil;
	void (^done)(CLLocation *, NSString *) = self.done;
	self.done = nil;
	self.keepAlive = nil;
	if (done) done(location, error);
}

- (void)locationManager:(CLLocationManager *)manager didUpdateToLocation:(CLLocation *)location
		   fromLocation:(CLLocation *)old {
	[self finish:location error:nil];
}

- (void)locationManager:(CLLocationManager *)manager didUpdateLocations:(NSArray *)locations {
	[self finish:locations.lastObject error:nil];
}

- (void)locationManager:(CLLocationManager *)manager didFailWithError:(NSError *)error {
	[self finish:nil error:TGLocalized(@"Please allow Telegram to access your location.")];
}

@end
