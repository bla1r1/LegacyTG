//
// TGTweakLink.m
//
#import "TGTweakLink.h"
#import "TGTweakProtocol.h"
#include <stdlib.h>
#include <unistd.h>

#if defined(__APPLE__)
#include <notify.h>
#else   // the Linux host tests have no notifyd, and no tweak either
#define NOTIFY_STATUS_OK 0
#define notify_register_dispatch(name, token, queue, block) ((void)(block), *(token) = 0, 1)
#define notify_register_check(name, token) (*(token) = 0, 1)
#define notify_get_state(token, state) 1
#define notify_set_state(token, state) 1
#define notify_post(name) 1
#endif

@implementation TGTweakLink {
	int _status, _app;
	BOOL _held, _on, _announced;
	uint64_t _callKey;
}

+ (instancetype)shared {
	static TGTweakLink *link;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ link = [[TGTweakLink alloc] init]; });
	return link;
}

- (instancetype)init {
	if ((self = [super init])){
		__weak TGTweakLink *weakSelf = self;
		int button;
		notify_register_check(TG_TWEAK_NOTE_APP, &_app);
		notify_register_dispatch(TG_TWEAK_NOTE_STATUS, &_status, dispatch_get_main_queue(), ^(int token){
			[weakSelf statusChanged];
		});
		notify_register_dispatch(TG_TWEAK_NOTE_ANSWER, &button, dispatch_get_main_queue(), ^(int token){
			TGTweakLink *me = weakSelf;
			if ([me isButtonOfThisCall:token] && me.onAnswer)
				me.onAnswer();
		});
		notify_register_dispatch(TG_TWEAK_NOTE_HANGUP, &button, dispatch_get_main_queue(), ^(int token){
			TGTweakLink *me = weakSelf;
			if ([me isButtonOfThisCall:token] && me.onHangUp)
				me.onHangUp();
		});
	}
	return self;
}

- (uint64_t)status {
	uint64_t state = 0;
	return notify_get_state(_status, &state) == NOTIFY_STATUS_OK ? state : 0;
}

- (BOOL)installed {
	return (TGTweakBits([self status]) & TGTweakLoaded) != 0;
}

/// The bits outlive the process they were set for, so the pid has to match.
- (BOOL)hasBit:(uint32_t)bit {
	uint64_t status = [self status];
	return TGTweakPid(status) == getpid() && (TGTweakBits(status) & bit) != 0;
}

- (BOOL)holdsApp {
	return [self hasBit:TGTweakHolding];
}

- (void)statusChanged {
	// SpringBoard restarted under us: the new tweak has not heard of this app.
	if (_announced && _on && self.installed && TGTweakPid([self status]) != getpid())
		[self announce:_on];
	BOOL held = self.holdsApp;
	if (held == _held)
		return;
	_held = held;
	if (self.onHoldChanged)
		self.onHoldChanged();
}

- (void)announce:(BOOL)on {
	_announced = YES;
	_on = on;
	notify_set_state(_app, TGTweakPack(getpid(), on ? TGTweakOn : 0));
	notify_post(TG_TWEAK_NOTE_APP);
}

#pragma mark - the call

static NSString *TGTweakCallPath(void) {
	NSString *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES)[0];
	return [caches stringByAppendingPathComponent:@TG_TWEAK_CALL_FILE];
}

- (BOOL)isButtonOfThisCall:(int)token {
	uint64_t key = 0;
	return _callKey && notify_get_state(token, &key) == NOTIFY_STATUS_OK && key == _callKey;
}

- (BOOL)callShown {
	return _callKey != 0;
}

- (void)showCall:(NSDictionary *)call refused:(void (^)(void))refused {
	BOOL first = !_callKey;
	if (first)
		_callKey = ((uint64_t)arc4random() << 32 | arc4random()) | 1;
	NSMutableDictionary *file = [call mutableCopy];
	file[@"key"] = @(_callKey);
	NSData *data = [NSPropertyListSerialization dataWithPropertyList:file
			format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
	// No protection: the call comes while the phone is locked.
	NSDataWritingOptions options = NSDataWritingAtomic;
#if TARGET_OS_IPHONE
	options |= NSDataWritingFileProtectionNone;
#endif
	[data writeToFile:TGTweakCallPath() options:options error:NULL];
	notify_post(TG_TWEAK_NOTE_CALL);
	if (!first || !refused)
		return;
	uint64_t key = _callKey;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		if (self->_callKey != key || [self hasBit:TGTweakShowing])
			return;
		[self endCall];
		refused();
	});
}

- (void)endCall {
	if (!_callKey)
		return;
	_callKey = 0;
	[[NSFileManager defaultManager] removeItemAtPath:TGTweakCallPath() error:NULL];
	notify_post(TG_TWEAK_NOTE_CALL);
}

@end
