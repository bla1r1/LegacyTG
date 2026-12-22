//
// TGCallTweak.m - LegacyTG in SpringBoard, iOS 6.0 to 12.
//
// It keeps the app's process running behind other apps, starts it again when it
// is gone, and draws an incoming call over the lock screen and whatever is open.
// Private classes are looked up by name and asked whether they answer, so an iOS
// without one loses that one thing, not SpringBoard. One method is replaced, see
// TGShowNotifications. What the two sides say is in TGTweakProtocol.h.
//
#import <AudioToolbox/AudioToolbox.h>
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>
#include <dlfcn.h>
#include <notify.h>
#include <objc/runtime.h>
#include <signal.h>
#include "TGTweakProtocol.h"

extern int proc_pidpath(int pid, void *buffer, uint32_t size);

// Private methods used below, each behind respondsToSelector: or a class check.
@interface NSObject (TGPrivate)
- (id)initWithPID:(int)pid flags:(unsigned)flags reason:(unsigned)reason name:(NSString *)name withHandler:(void (^)(BOOL acquired))handler;
- (void)setInvalidationHandler:(void (^)(void))handler;
- (void)invalidate;
+ (id)applicationProxyForIdentifier:(NSString *)identifier;
- (NSURL *)dataContainerURL;
- (void)_setSecure:(BOOL)secure;
+ (id)sharedAwayController;
+ (id)sharedInstance;
- (BOOL)launchApplicationWithIdentifier:(NSString *)identifier suspended:(BOOL)suspended;
- (BOOL)isLocked;
- (BOOL)isUILocked;
- (void)unlockWithSound:(BOOL)sound;
- (void)unlockUIFromSource:(int)source withOptions:(NSDictionary *)options;
- (void)undimScreen;
- (void)turnOnScreenFullyWithBacklightSource:(NSInteger)source;
- (void)setActiveBehaviorOverrideTypesChangeHandler:(void (^)(unsigned types))handler;
+ (id)serviceForClientIdentifier:(NSString *)identifier;
- (id)queryCurrentStateWithError:(NSError **)error;
- (BOOL)willSuppressInterruptions;
- (BOOL)isActive;
- (id)applicationWithDisplayIdentifier:(NSString *)identifier;
- (BOOL)usesLocalNotifications;
- (NSArray *)allLocalNotificationEnabledBundleIDs;
@end

static NSString *const kPrefs = @"/var/mobile/Library/Preferences/org.legacy.itg.tweak.plist";

static int sStatusToken, sAppToken, sAnswerToken, sHangUpToken;
static BOOL sOn;                    // the switch in the app
static pid_t sPid;                  // the app, 0 when it does not run
static NSString *sBundlePath, *sBundleId;
static NSDate *sStarted;            // when this process was first heard of
static double sDelay;               // before the next start of an app that died
static BOOL sStartPlanned;
static id sAssertion;
static BOOL sHolding;
static int sRefusals;
static uint32_t sPowerAssertion;
static dispatch_source_t sExit;
static BOOL sQuiet;                 // Do Not Disturb

static void TGHold(void);
static void TGPlanStart(double delay);
static void TGReadCall(void);

#pragma mark - what iOS lends

static void *TGSymbol(const char *framework, const char *name) {
	char path[256];
	snprintf(path, sizeof(path), "/System/Library/%s.framework/%s", framework, strrchr(framework, '/') + 1);
	void *image = dlopen(path, RTLD_LAZY);
	return image ? dlsym(image, name) : NULL;
}

/// SpringBoard's own launcher, a UIApplication method on every iOS.
/// SpringBoardServices is for other processes: from inside it finds no SpringBoard.
static BOOL TGLaunch(BOOL suspended) {
	UIApplication *springBoard = [UIApplication sharedApplication];
	BOOL ok = [springBoard respondsToSelector:@selector(launchApplicationWithIdentifier:suspended:)] &&
			[springBoard launchApplicationWithIdentifier:sBundleId suspended:suspended];
	NSLog(@"[LegacyTG tweak] launch %@ suspended %d: %d", sBundleId, suspended, ok);
	return ok;
}

/// The lock screen's own controller lights the panel; another one since iOS 7.
static void TGWakeScreen(void) {
	Class backlight = NSClassFromString(@"SBBacklightController"), away = NSClassFromString(@"SBAwayController");
	if ([backlight instancesRespondToSelector:@selector(turnOnScreenFullyWithBacklightSource:)])
		[(id)[backlight sharedInstance] turnOnScreenFullyWithBacklightSource:0];
	else if ([away respondsToSelector:@selector(sharedAwayController)] &&
			[away instancesRespondToSelector:@selector(undimScreen)])
		[(id)[away sharedAwayController] undimScreen];
	// iOS 6 leaves a panel turned off by the button dark without this one. Off the
	// main thread: SpringBoard answers the call on its own.
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
		void (*undim)(void) = TGSymbol("PrivateFrameworks/SpringBoardServices", "SBSUndimScreen");
		if (undim)
			undim();
	});
}

/// A passcode stands between the lock screen and the app. 1 and 2 are locked
/// and locking, 0 unlocked, 3 no passcode.
static BOOL TGPasscodeLocked(void) {
	int (*state)(CFDictionaryRef) = TGSymbol("PrivateFrameworks/MobileKeyBag", "MKBGetDeviceLockState");
	int lock = state ? state(NULL) : 0;
	return lock == 1 || lock == 2;
}

/// Takes the lock screen away, or brings up its passcode.
static void TGUnlock(void) {
	Class manager = NSClassFromString(@"SBLockScreenManager"), away = NSClassFromString(@"SBAwayController");
	if ([manager instancesRespondToSelector:@selector(unlockUIFromSource:withOptions:)]) {
		id lock = [manager sharedInstance];
		if (![lock respondsToSelector:@selector(isUILocked)] || [lock isUILocked])
			[lock unlockUIFromSource:0 withOptions:nil];
	} else if ([away respondsToSelector:@selector(sharedAwayController)]) {
		id lock = [away sharedAwayController];
		if ([lock respondsToSelector:@selector(unlockWithSound:)] &&
				(![lock respondsToSelector:@selector(isLocked)] || [lock isLocked]))
			[lock unlockWithSound:NO];
	}
}

/// Before the first unlock after a restart the app cannot read its database.
static BOOL TGFilesReadable(void) {
	int (*unlocked)(void) = TGSymbol("PrivateFrameworks/MobileKeyBag", "MKBDeviceUnlockedSinceBoot");
	return !TGPasscodeLocked() || !unlocked || unlocked() != 0;
}

/// The CPU stays on while the app is held: asleep, the phone does not hear the
/// socket a call comes over. The screen still turns off.
static void TGKeepAwake(BOOL awake) {
	if (awake == (sPowerAssertion != 0))
		return;
	if (awake) {
		int (*create)(CFStringRef, uint32_t, CFStringRef, uint32_t *) =
				TGSymbol("Frameworks/IOKit", "IOPMAssertionCreateWithName");
		if (!create || create(CFSTR("NoIdleSleepAssertion"), 255, CFSTR("org.legacy.itg.tweak"), &sPowerAssertion) != 0)
			sPowerAssertion = 0;
	} else {
		int (*release)(uint32_t) = TGSymbol("Frameworks/IOKit", "IOPMAssertionRelease");
		if (release)
			release(sPowerAssertion);
		sPowerAssertion = 0;
	}
}

#pragma mark - the app's process

static void TGPublish(uint32_t extra) {
	notify_set_state(sStatusToken, TGTweakPack(sPid, TGTweakLoaded | (sHolding ? TGTweakHolding : 0) | extra));
	notify_post(TG_TWEAK_NOTE_STATUS);
}

static void TGRelease(void) {
	id assertion = sAssertion;
	sAssertion = nil;
	sHolding = NO;
	TGKeepAwake(NO);
	if ([assertion respondsToSelector:@selector(setInvalidationHandler:)])
		[assertion setInvalidationHandler:nil];
	[assertion invalidate];
}

static void TGAssertionLost(id assertion) {
	if (!assertion || assertion != sAssertion)
		return;
	NSLog(@"[LegacyTG tweak] assertion lost");
	TGRelease();
	TGPublish(0);
	if (++sRefusals > 3)
		return;   // the app keeps itself awake; the next launch asks again
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ TGHold(); });
}

/// The assertion is granted by backboardd (assertiond from iOS 8), and a wrong
/// reason takes that process down with SpringBoard and every app. Should some
/// iOS not know this one, the mark left here ends it after one crash.
static NSString *const kHoldMark = @"/var/mobile/Library/Preferences/org.legacy.itg.tweak.asking";

static void TGHold(void) {
	if (sAssertion || !sPid || !sOn || [[NSFileManager defaultManager] fileExistsAtPath:kHoldMark])
		return;
	// BackBoardServices has the class on iOS 6-7, AssertionServices after.
	dlopen("/System/Library/PrivateFrameworks/BackBoardServices.framework/BackBoardServices", RTLD_LAZY);
	dlopen("/System/Library/PrivateFrameworks/AssertionServices.framework/AssertionServices", RTLD_LAZY);
	Class assertionClass = NSClassFromString(@"BKSProcessAssertion");
	if (![assertionClass instancesRespondToSelector:@selector(initWithPID:flags:reason:name:withHandler:)])
		return;
	// SpringBoard is entitled to the system reasons (10000 and up) only; this is
	// the one without a time limit. Checked on iOS 6.1.6.
	enum { PreventSuspend = 1, PreventThrottling = 2, ReasonFinishTaskUnbounded = 10004 };
	[[NSData data] writeToFile:kHoldMark atomically:YES];
	__block __weak id weakAssertion;
	pid_t pid = sPid;
	sAssertion = [[assertionClass alloc] initWithPID:pid flags:PreventSuspend | PreventThrottling
			reason:ReasonFinishTaskUnbounded name:@"LegacyTG calls" withHandler:^(BOOL acquired){
		[[NSFileManager defaultManager] removeItemAtPath:kHoldMark error:NULL];
		dispatch_async(dispatch_get_main_queue(), ^{
			if (pid != sPid || !sAssertion)
				return;
			NSLog(@"[LegacyTG tweak] holds pid %d: %d", pid, acquired);
			if (!acquired)
				return TGAssertionLost(sAssertion);
			sHolding = YES;
			sRefusals = 0;
			TGKeepAwake(YES);
			TGPublish(0);
		});
	}];
	weakAssertion = sAssertion;
	if ([sAssertion respondsToSelector:@selector(setInvalidationHandler:)])
		[sAssertion setInvalidationHandler:^{
			dispatch_async(dispatch_get_main_queue(), ^{ TGAssertionLost(weakAssertion); });
		}];
}

static void TGSavePrefs(void) {
	[@{@"on" : @(sOn), @"bundleId" : sBundleId ?: @"", @"path" : sBundlePath ?: @""} writeToFile:kPrefs atomically:YES];
}

static void TGAppGone(void) {
	NSLog(@"[LegacyTG tweak] app %d is gone", sPid);
	if (sExit)
		dispatch_source_cancel(sExit);
	sExit = nil;
	TGRelease();
	sPid = 0;
	TGReadCall();
	TGPublish(0);
	sDelay = TGTweakRelaunchDelay(-[sStarted timeIntervalSinceNow], sDelay);
	TGPlanStart(sDelay);
}

/// Starts the app behind whatever is open, `delay` seconds from now.
static void TGPlanStart(double delay) {
	if (!sOn || sPid || sStartPlanned || !sBundleId.length)
		return;
	sStartPlanned = YES;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		sStartPlanned = NO;
		// Removed, or an update moved it: the app says where it is once opened.
		if (!sOn || sPid || ![[NSFileManager defaultManager] fileExistsAtPath:sBundlePath])
			return;
		sDelay = TGTweakRelaunchDelay(0, sDelay);
		if (!TGFilesReadable())
			return TGPlanStart(sDelay);
		if (!TGLaunch(YES))
			TGPlanStart(sDelay);
	});
}

static void TGHeardFromApp(void) {
	uint64_t state = 0;
	notify_get_state(sAppToken, &state);
	pid_t pid = TGTweakPid(state);
	char path[4096] = {0};
	// Any app can post the notification; only LegacyTG is served.
	if (pid <= 0 || proc_pidpath(pid, path, sizeof(path)) <= 0)
		return;
	NSString *binary = @(path);
	NSString *bundle = [binary stringByDeletingLastPathComponent];
	if (![binary.lastPathComponent isEqualToString:@"LegacyTG"] || ![bundle.pathExtension isEqualToString:@"app"])
		return;
	NSString *bundleId = [NSDictionary dictionaryWithContentsOfFile:
			[bundle stringByAppendingPathComponent:@"Info.plist"]][@"CFBundleIdentifier"];
	if (![bundleId isKindOfClass:[NSString class]])
		return;
	BOOL on = (TGTweakBits(state) & TGTweakOn) != 0;
	if (on != sOn || ![bundle isEqualToString:sBundlePath]) {
		sOn = on;
		sBundlePath = bundle;
		sBundleId = bundleId;
		TGSavePrefs();
	}
	if (pid != sPid) {
		if (sExit)
			dispatch_source_cancel(sExit);
		TGRelease();
		sPid = pid;
		sRefusals = 0;
		sStarted = [NSDate date];
		sExit = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, (uintptr_t)pid, DISPATCH_PROC_EXIT, dispatch_get_main_queue());
		if (sExit) {
			dispatch_source_set_event_handler(sExit, ^{
				if (sPid == pid)
					TGAppGone();
			});
			dispatch_resume(sExit);
			// It may have died before the source was watching.
			if (kill(pid, 0) != 0 && errno == ESRCH)
				return TGAppGone();
		}
	}
	if (sOn) {
		TGHold();
	} else {
		TGRelease();
		// Off and on again is the way back from a mark left by a chance restart.
		[[NSFileManager defaultManager] removeItemAtPath:kHoldMark error:NULL];
	}
	TGPublish(0);
}

#pragma mark - Do Not Disturb

/// iOS 6-11 tells of every change.
static void TGWatchDoNotDisturb(void) {
	static id gateway;
	Class gatewayClass = NSClassFromString(@"BBSettingsGateway");
	if (![gatewayClass instancesRespondToSelector:@selector(setActiveBehaviorOverrideTypesChangeHandler:)])
		return;
	gateway = [[gatewayClass alloc] init];
	[gateway setActiveBehaviorOverrideTypesChangeHandler:^(unsigned types){
		dispatch_async(dispatch_get_main_queue(), ^{ sQuiet = types != 0; });
	}];
}

/// iOS 12 moved it to a daemon, asked when a call comes: whether it silences
/// also depends on the phone being locked, so an answer does not keep. The name
/// is Control Center's, one SpringBoard may use. `done` runs on the main thread.
static void TGAskDoNotDisturb(void (^done)(void)) {
	dlopen("/System/Library/PrivateFrameworks/DoNotDisturb.framework/DoNotDisturb", RTLD_LAZY);
	Class serviceClass = NSClassFromString(@"DNDStateService");
	if (![serviceClass respondsToSelector:@selector(serviceForClientIdentifier:)] ||
			![serviceClass instancesRespondToSelector:@selector(queryCurrentStateWithError:)])
		return done();
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
		id service = [serviceClass serviceForClientIdentifier:@"com.apple.donotdisturb.control-center.module"];
		NSError *error = nil;
		id state = [service queryCurrentStateWithError:&error];
		BOOL quiet = [state respondsToSelector:@selector(willSuppressInterruptions)] ? [state willSuppressInterruptions]
				: [state respondsToSelector:@selector(isActive)] && [state isActive];
		NSLog(@"[LegacyTG tweak] do not disturb %d, error %@", quiet, error);
		dispatch_async(dispatch_get_main_queue(), ^{
			sQuiet = quiet;
			done();
		});
	});
}

#pragma mark - notifications

/// iOS 6 keeps the notifications of an app in /Applications, where a package puts
/// it, and never shows them: only an app that is not Apple's, or is tagged
/// internal, gets into this list. The tag would hide the icon as well.
static void TGShowNotifications(void) {
	SEL list = @selector(allLocalNotificationEnabledBundleIDs);
	Method method = class_getInstanceMethod(NSClassFromString(@"SBPushStore"), list);
	if (!method)
		return;
	NSArray *(*original)(id, SEL) = (NSArray *(*)(id, SEL))method_getImplementation(method);
	method_setImplementation(method, imp_implementationWithBlock(^NSArray *(id store){
		NSArray *ids = original(store, list);
		NSString *ours = sBundleId.length ? sBundleId : @"org.legacy.itg";
		id apps = [NSClassFromString(@"SBApplicationController") sharedInstance];
		id app = [apps respondsToSelector:@selector(applicationWithDisplayIdentifier:)]
				? [apps applicationWithDisplayIdentifier:ours] : nil;
		if ([ids containsObject:ours] || ![app respondsToSelector:@selector(usesLocalNotifications)] ||
				![app usesLocalNotifications])
			return ids;
		return [ids ?: @[] arrayByAddingObject:ours];
	}));
}

#pragma mark - the call screen

/// The app's call screen, from what the app wrote: colours, icons and words are
/// its own, sizes are TGStyle+Metrics' call ones.
@interface TGTweakCallView : UIView
@end

static UIWindow *sWindow;

@implementation TGTweakCallView {
	NSDictionary *_call;
	uint64_t _key;
	UIImageView *_photo;
	UILabel *_name, *_status;
	UIButton *_end, *_go;
	UILabel *_endTitle, *_goTitle;
	NSTimer *_clock;
	SystemSoundID _ring;
	BOOL _ringing;
}

+ (Class)layerClass {
	return [CAGradientLayer class];
}

static UILabel *TGLabel(UIView *parent, UIFont *font, CGFloat alpha) {
	UILabel *label = [[UILabel alloc] init];
	label.font = font;
	label.textColor = [UIColor colorWithWhite:1 alpha:alpha];
	label.textAlignment = NSTextAlignmentCenter;
	label.backgroundColor = [UIColor clearColor];
	[parent addSubview:label];
	return label;
}

- (UIButton *)buttonFor:(SEL)action {
	UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
	button.layer.cornerRadius = 30;
	[button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
	[self addSubview:button];
	return button;
}

- (instancetype)initWithFrame:(CGRect)frame {
	if ((self = [super initWithFrame:frame])) {
		self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
		_photo = [[UIImageView alloc] init];
		_photo.layer.cornerRadius = 60;
		_photo.clipsToBounds = YES;
		[self addSubview:_photo];
		_name = TGLabel(self, [UIFont boldSystemFontOfSize:24], 1);
		_name.adjustsFontSizeToFitWidth = YES;
		_status = TGLabel(self, [UIFont systemFontOfSize:16], 0.75f);
		_end = [self buttonFor:@selector(end)];
		_go = [self buttonFor:@selector(go)];
		_endTitle = TGLabel(self, [UIFont systemFontOfSize:12], 1);
		_goTitle = TGLabel(self, [UIFont systemFontOfSize:12], 1);
	}
	return self;
}

static id TGField(NSDictionary *call, NSString *key, Class kind) {
	id value = call[key];
	return [value isKindOfClass:kind] ? value : nil;
}

static UIColor *TGColour(NSDictionary *call, NSString *key) {
	NSArray *rgb = TGField(call, key, [NSArray class]);
	if (rgb.count != 3)
		return [UIColor grayColor];
	return [UIColor colorWithRed:[rgb[0] floatValue] green:[rgb[1] floatValue] blue:[rgb[2] floatValue] alpha:1];
}

static UIImage *TGPicture(NSDictionary *call, NSString *key) {
	NSData *data = TGField(call, key, [NSData class]);
	return data.length ? [UIImage imageWithData:data scale:[UIScreen mainScreen].scale] : nil;
}

- (void)showCall:(NSDictionary *)call key:(uint64_t)key {
	_call = call;
	_key = key;
	CAGradientLayer *gradient = (CAGradientLayer *)self.layer;
	gradient.colors = @[(id)TGColour(call, @"top").CGColor, (id)TGColour(call, @"bottom").CGColor];
	_photo.image = TGPicture(call, @"photo");
	_name.text = TGField(call, @"name", [NSString class]);
	[_end setImage:TGPicture(call, @"endGlyph") forState:UIControlStateNormal];
	[_go setImage:TGPicture(call, @"callGlyph") forState:UIControlStateNormal];
	_end.backgroundColor = TGColour(call, @"red");
	_go.backgroundColor = TGColour(call, @"green");
	_endTitle.text = TGField(call, @"endTitle", [NSString class]);
	_goTitle.text = TGField(call, @"callTitle", [NSString class]);
	_go.enabled = YES;
	BOOL ringing = [TGField(call, @"ringing", [NSNumber class]) boolValue];
	if (ringing != _ringing) {
		_ringing = ringing;
		if (ringing)
			[self startRinging];
		else
			[self stopRinging];
	}
	if (!_clock)
		_clock = [NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(tick) userInfo:nil repeats:YES];
	[self tick];
	[self setNeedsLayout];
}

- (void)layoutSubviews {
	[super layoutSubviews];
	CGFloat width = self.bounds.size.width, height = self.bounds.size.height;
	_photo.frame = CGRectMake(floorf((width - 120) / 2), 72, 120, 120);
	_name.frame = CGRectMake(12, 208, width - 24, 30);
	_status.frame = CGRectMake(12, 242, width - 24, 22);
	CGFloat gap = floorf((width - 120) / 3), y = height - 150;
	_end.frame = CGRectMake(gap, y, 60, 60);
	_go.frame = CGRectMake(gap * 2 + 60, y, 60, 60);
	_endTitle.frame = CGRectMake(gap - 10, y + 65, 80, 15);
	_goTitle.frame = CGRectMake(gap * 2 + 50, y + 65, 80, 15);
}

- (void)tick {
	NSDate *since = TGField(_call, @"since", [NSDate class]);
	if (since) {
		int seconds = MAX(0, (int)-[since timeIntervalSinceNow]);
		_status.text = seconds >= 3600
				? [NSString stringWithFormat:@"%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60]
				: [NSString stringWithFormat:@"%d:%02d", seconds / 60, seconds % 60];
	} else {
		_status.text = TGField(_call, @"status", [NSString class]);
	}
	// The lock screen goes dark after a few seconds, ringing or not.
	static int ticks;
	if (_ringing && ++ticks % 2 == 0) {
		TGWakeScreen();
		if (!sQuiet)
			AudioServicesPlaySystemSound(kSystemSoundID_Vibrate);
	}
}

#pragma mark ring

static void TGRingAgain(SystemSoundID sound, void *view) {
	AudioServicesPlaySystemSound(sound);
}

/// A system sound: it obeys the ringer volume and the mute switch, and leaves
/// music and SpringBoard's audio session alone.
- (void)startRinging {
	TGWakeScreen();
	TGAskDoNotDisturb(^{
		if (_ringing && !_ring && !sQuiet)
			[self ring];
	});
}

- (void)ring {
	AudioServicesPlaySystemSound(kSystemSoundID_Vibrate);
	NSURL *url = [NSURL fileURLWithPath:[sBundlePath stringByAppendingPathComponent:@"call_ring.wav"]];
	if (AudioServicesCreateSystemSoundID((__bridge CFURLRef)url, &_ring) != 0) {
		_ring = 0;
		return;
	}
	AudioServicesAddSystemSoundCompletion(_ring, NULL, NULL, TGRingAgain, NULL);
	AudioServicesPlaySystemSound(_ring);
}

- (void)stopRinging {
	if (!_ring)
		return;
	AudioServicesRemoveSystemSoundCompletion(_ring);
	AudioServicesDisposeSystemSoundID(_ring);
	_ring = 0;
}

- (void)stop {
	_ringing = NO;
	[self stopRinging];
	[_clock invalidate];
	_clock = nil;
}

#pragma mark buttons

- (void)post:(const char *)note token:(int)token {
	notify_set_state(token, _key);
	notify_post(note);
}

- (void)end {
	[self stopRinging];
	[self post:TG_TWEAK_NOTE_HANGUP token:sHangUpToken];
}

/// Accept, and Open once the call is up. Behind a passcode Accept only answers:
/// the talk goes on over the lock screen, and Open asks for the passcode.
- (void)go {
	BOOL answering = _ringing;
	if (answering) {
		_go.enabled = NO;
		[self stopRinging];
		[self post:TG_TWEAK_NOTE_ANSWER token:sAnswerToken];
		if (TGPasscodeLocked())
			return;
	} else if (TGPasscodeLocked()) {
		sWindow.hidden = YES;   // the passcode is asked for underneath
	}
	TGUnlock();
	[self openWhenUnlocked:120];
}

/// Half a second for the lock screen to go, or up to a minute for the passcode.
- (void)openWhenUnlocked:(int)tries {
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
		if (!_clock)
			return;   // the call is over
		if (!TGPasscodeLocked())
			TGLaunch(NO);
		else if (tries > 0)
			return [self openWhenUnlocked:tries - 1];
		// Still under the app until it says it is in front, and back if it never does.
		sWindow.hidden = NO;
	});
}

@end

@interface TGTweakCallController : UIViewController
@end

@implementation TGTweakCallController
- (void)loadView {
	self.view = [[TGTweakCallView alloc] initWithFrame:[UIScreen mainScreen].bounds];
}
// shortcut: upright only; an iPad held sideways sees the call on its side.
- (BOOL)shouldAutorotate { return NO; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }
@end

/// The app's home differs by iOS and by how it was installed: beside the bundle
/// (iOS 6-7), a data container (8+), or /var/mobile (a package in /Applications).
static NSDictionary *TGCallFile(void) {
	NSMutableArray *homes = [NSMutableArray array];
	if (sBundlePath)
		[homes addObject:[sBundlePath stringByDeletingLastPathComponent]];
	Class proxyClass = NSClassFromString(@"LSApplicationProxy");
	if (sBundleId && [proxyClass respondsToSelector:@selector(applicationProxyForIdentifier:)]) {
		id proxy = [proxyClass applicationProxyForIdentifier:sBundleId];
		NSURL *url = [proxy respondsToSelector:@selector(dataContainerURL)] ? [proxy dataContainerURL] : nil;
		if (url.path)
			[homes addObject:url.path];
	}
	[homes addObject:@"/var/mobile"];
	for (NSString *home in homes) {
		NSString *path = [[home stringByAppendingPathComponent:@"Library/Caches"]
				stringByAppendingPathComponent:@TG_TWEAK_CALL_FILE];
		NSDictionary *call = [NSDictionary dictionaryWithContentsOfFile:path];
		if (call)
			return call;
	}
	return nil;
}

static void TGReadCall(void) {
	NSDictionary *call = sPid && sOn ? TGCallFile() : nil;
	NSNumber *key = TGField(call, @"key", [NSNumber class]);
	if (!key) {
		if (!sWindow)
			return;
		[(TGTweakCallView *)sWindow.rootViewController.view stop];
		[UIDevice currentDevice].proximityMonitoringEnabled = NO;
		sWindow.hidden = YES;
		sWindow = nil;
		TGPublish(0);
		return;
	}
	if (!sWindow) {
		sWindow = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
		sWindow.windowLevel = UIWindowLevelAlert + 100;
		sWindow.rootViewController = [[TGTweakCallController alloc] init];
		// iOS 8+ keeps windows that are not secure off the lock screen.
		if ([sWindow respondsToSelector:@selector(_setSecure:)])
			[sWindow _setSecure:YES];
		sWindow.hidden = NO;
	}
	[(TGTweakCallView *)sWindow.rootViewController.view showCall:call key:key.unsignedLongLongValue];
	// Against the ear the cheek would press End.
	[UIDevice currentDevice].proximityMonitoringEnabled = ![call[@"ringing"] boolValue];
	TGPublish(TGTweakShowing);
}

#pragma mark - start

__attribute__((constructor))
static void TGTweakStart(void) {
	@autoreleasepool {
		dispatch_queue_t main = dispatch_get_main_queue();
		notify_register_check(TG_TWEAK_NOTE_STATUS, &sStatusToken);
		notify_register_check(TG_TWEAK_NOTE_ANSWER, &sAnswerToken);
		notify_register_check(TG_TWEAK_NOTE_HANGUP, &sHangUpToken);
		notify_register_dispatch(TG_TWEAK_NOTE_APP, &sAppToken, main, ^(int token){ TGHeardFromApp(); });
		static int callToken;
		notify_register_dispatch(TG_TWEAK_NOTE_CALL, &callToken, main, ^(int token){ TGReadCall(); });

		NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:kPrefs];
		sOn = [prefs[@"on"] boolValue];
		sBundleId = TGField(prefs, @"bundleId", [NSString class]);
		sBundlePath = TGField(prefs, @"path", [NSString class]);
		TGShowNotifications();
		// SpringBoard is still starting: the rest once its run loop turns.
		dispatch_async(main, ^{
			TGWatchDoNotDisturb();
			TGPublish(0);
			TGHeardFromApp();
			TGPlanStart(30);   // after a restart the phone has enough to do
		});
		NSLog(@"[LegacyTG tweak] loaded, on %d", sOn);
	}
}
