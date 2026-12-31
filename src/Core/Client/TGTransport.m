//
// TGTransport.m - the only place that loads and talks to libtdjson.
//
#import "TGTransport.h"
#include <libkern/OSAtomic.h>
#include <stdlib.h>
#include <unistd.h>
#import "TGDevice.h"
#import "TGGhostMode.h"
#import "TGNativeDict.h"
#import "TGNativeFuncPack.h"
#if TG_DEV
#import "TGJson.h"
#endif
#include <dlfcn.h>

/// Every request in the log is 340 lines at launch, up to 65 a second, each one
/// formatted and written to syslogd on the A4's one core. Turned on when a trace
/// is wanted: itglegacy://bench/pref/TGVerboseClientLog/1
static BOOL TGTransportVerboseLog(void) {
#if TG_DEV
	static BOOL verbose;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		verbose = [[NSUserDefaults standardUserDefaults] boolForKey:@"TGVerboseClientLog"];
	});
	return verbose;
#else
	return NO;
#endif
}

/// How long the receive thread rests when TDLib has nothing: 20 ms (60 ms on Vintage).
static int64_t TGIdlePollNanoseconds(void) {
	return ([TGDevice tier] <= TGDeviceTierVintage ? 60LL : 20LL) * NSEC_PER_MSEC;
}

@interface TGTransport ()
@property (nonatomic, strong) NSMutableArray *outbox;
@property (nonatomic, strong) NSLock *outboxLock;
// A dispatch object is an Objective-C object wherever the app runs; on the
// Linux host run (libdispatch without its ObjC layer) it is a plain pointer.
#if OS_OBJECT_USE_OBJC
@property (nonatomic, strong) dispatch_semaphore_t outboxSignal;
#else
@property (nonatomic, assign) dispatch_semaphore_t outboxSignal;
#endif
@property (nonatomic, strong) NSMutableDictionary *pendingRequests;
@property (nonatomic, strong) NSMutableDictionary *nativeExtraById;
@property (nonatomic, strong) NSMutableDictionary *nativeCallbacksById;
@property (nonatomic, assign) unsigned long requestSeq;
@property (nonatomic, assign) uint64_t nativeRequestSeq;
@property (nonatomic, assign) void *handle;
@property (nonatomic, assign) int32_t clientId;
@property (nonatomic, assign) BOOL useNativeBridge;
@property (nonatomic, assign) td_exec_fn td_exec;
@property (nonatomic, assign) tg_td_send_fn tg_send;
@property (nonatomic, assign) tg_td_receive_fn tg_receive;
@property (nonatomic, assign) tg_td_execute_fn tg_execute;
@property (nonatomic, assign) tg_td_event_free_fn tg_event_free;
@property (nonatomic, assign) BOOL available;
@property (nonatomic, assign) BOOL running;
@end

@interface TGNativeOutboxEntry : NSObject
@property (nonatomic, assign) uint64_t requestId;
@property (nonatomic, assign) int32_t fnId;
@property (nonatomic, strong) NSData *argsData;
@property (nonatomic, assign) const void *fnArgs;
@property (nonatomic, strong) TGNativePackArena *arena;
@end

@implementation TGNativeOutboxEntry
@end

typedef struct {
	TGNativeEvent owned;
	__unsafe_unretained void (^cb)(int32_t, const void *);   // a typed answer
	__unsafe_unretained NSDictionary *dict;                  // built off main; `owned` is free by then
	BOOL answer;
} TGNativeDispatchItem;

/// One drained batch. It owns TDLib's memory until each event has been read,
/// also while a scrolling list holds the batch, or when an account switch
/// drops it unread.
@interface TGNativeBatch : NSObject {
@public
	TGNativeDispatchItem *items;
	NSUInteger count;
	NSMutableArray *callbacks;
	NSMutableArray *dicts;
	tg_td_event_free_fn eventFree;
}
- (void)freeEvent:(NSUInteger)i;
@end

@implementation TGNativeBatch

- (void)freeEvent:(NSUInteger)i {
	TGNativeEvent *owned = &items[i].owned;
	if (owned->type_id != 0 && eventFree)
		eventFree(owned);
	memset(owned, 0, sizeof(*owned));
}

- (void)dealloc {
	for (NSUInteger i = 0; i < count; i++)
		[self freeEvent:i];
	free(items);
	// A sticker set's answer is 7000 objects: let go here, on the main thread,
	// they held an iPod touch 4 for 165 ms. The callbacks stay: one may be the
	// last to hold a screen.
	if (dicts.count) {
		__block NSMutableArray *read = dicts;
		dicts = nil;
		dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{ read = nil; });
	}
}

@end

/// The busy updates that have no typed handler and are read as dictionaries.
/// One missing here is still handled, only its dictionary is built on main.
static BOOL TGUpdateReadAsDictionary(int32_t typeId) {
	switch (typeId) {
	case TG_TYPE_updateNewMessage:
	case TG_TYPE_updateMessageSendSucceeded:
	case TG_TYPE_updateNewChat:
	case TG_TYPE_updateChatLastMessage:
	case TG_TYPE_updateChatDraftMessage:
	case TG_TYPE_updateChatActiveStories:
	case TG_TYPE_updateNotificationGroup:
	case TG_TYPE_updateUser:
		return YES;
	default:
		return NO;
	}
}

/// Not held while a list scrolls: a call rings and connects now, and the
/// client starts, pauses and signs out on its authorization state.
static BOOL TGUpdateCannotWait(int32_t typeId) {
	switch (typeId) {
	case TG_TYPE_updateAuthorizationState:
	case TG_TYPE_updateCall:
	case TG_TYPE_updateNewCallSignalingData:
	case TG_TYPE_updateGroupCall:
	case TG_TYPE_updateGroupCallParticipant:
	case TG_TYPE_updateGroupCallParticipants:
		return YES;
	default:
		return NO;
	}
}

/// Receive threads between entering and leaving their loop.
static volatile int32_t TGReceiveLoops = 0;

/// exit() destroys TDLib's client manager on the main thread: the receive
/// thread still inside it read freed memory, and the manager's own destructor
/// runs actors over globals that are already gone and aborts (iPod touch 4).
/// Handlers run newest first, so this one, registered after the manager exists,
/// ends the process before either. TDLib's files survive that, as they survive
/// the SIGKILL iOS ends most apps with.
static void TGStopReceivingAtExit(void) {
	[[TGTransport shared] stopReceivingWithin:1.0];
	_exit(0);
}

@implementation TGTransport

+ (instancetype)shared {
	static TGTransport *transport = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		transport = [[TGTransport alloc] init];
		transport.outbox = [NSMutableArray array];
		transport.pendingRequests = [NSMutableDictionary dictionary];
		transport.nativeExtraById = [NSMutableDictionary dictionary];
		transport.nativeCallbacksById = [NSMutableDictionary dictionary];
		transport.outboxLock = [[NSLock alloc] init];
		transport.outboxSignal = dispatch_semaphore_create(0);
	});
	return transport;
}

BOOL TGNativeLayoutMatches(uint32_t dylibHash) {
	return dylibHash == TG_NATIVE_LAYOUT_HASH;
}

- (BOOL)start {
	if (self.running)
		return self.available;

	NSString *path = [[NSBundle mainBundle].bundlePath
			stringByAppendingPathComponent:@"libtdjson.dylib"];

	// armv7 carries TDLib as a dylib beside the binary: linked statically its
	// __TEXT goes past the 16MB a Thumb branch can reach. arm64 has no such
	// limit and no dylib was ever built for it, so there TDLib is linked in
	// and the symbols are already in this image - which is what RTLD_DEFAULT
	// searches. One lookup handles both.
	self.handle = dlopen(path.UTF8String, RTLD_NOW | RTLD_GLOBAL);
	void *lookup = self.handle ?: RTLD_DEFAULT;
	if (!self.handle)
		NSLog(@"TGClient: no libtdjson.dylib (%s) - looking in the app itself",
				dlerror());

	// Enforce SQLite soft heap limit on TDLib's embedded SQLite engine
	TGDeviceTier tier = [TGDevice tier];
	int64_t (*setLimit)(int64_t) = dlsym(lookup, "tdsqlite3_soft_heap_limit64");
	if (!setLimit) setLimit = dlsym(lookup, "sqlite3_soft_heap_limit64");
	if (setLimit) {
		int64_t target = (tier == TGDeviceTierVintage ? (3LL * 1024 * 1024) :
		                  tier == TGDeviceTierLegacy ? (6LL * 1024 * 1024) : (16LL * 1024 * 1024));
		int64_t old = setLimit(target);
		NSLog(@"[TGTransport] tdsqlite3_soft_heap_limit64 set to %lld MB (was %lld MB)",
		      (long long)(target / (1024 * 1024)), (long long)(old / (1024 * 1024)));
	}

	tg_td_create_client_id_fn tgCreate = dlsym(lookup, "tg_td_create_client_id");
	self.tg_send = dlsym(lookup, "tg_td_send");
	self.tg_receive = dlsym(lookup, "tg_td_receive");
	self.tg_execute = dlsym(lookup, "tg_td_execute");
	self.tg_event_free = dlsym(lookup, "tg_td_event_free");
	tg_td_set_log_verbosity_fn tgLog = dlsym(lookup, "tg_td_set_log_verbosity");

	if (!tgCreate || !self.tg_send || !self.tg_receive || !self.tg_event_free) {
		NSLog(@"TGClient: missing tg_td_* symbols");
		return NO;
	}
	uint32_t (*layoutHash)(void) = dlsym(lookup, "tg_td_layout_hash");
	if (!TGNativeLayoutMatches(layoutHash ? layoutHash() : 0)) {
		NSLog(@"TGClient: libtdjson.dylib bridge %08x, app %08x - rebuild it with scripts/build_tdlib_dylib.sh --install",
				layoutHash ? layoutHash() : 0, TG_NATIVE_LAYOUT_HASH);
		return NO;
	}

	self.useNativeBridge = YES;
	if (tgLog)
		tgLog(1);
	self.clientId = tgCreate();
	if (self.clientId <= 0) {
		NSLog(@"TGClient: tg_td_create_client_id returned %d", self.clientId);
		return NO;
	}

	self.available = YES;
	self.running = YES;

	// TDLib runs single-threaded on armv7 (no thread-local storage), so its
	// scheduler only advances while we are inside tg_td_receive.
	// Keep one thread parked in it.
	[NSThread detachNewThreadSelector:@selector(receiveLoop) toTarget:self withObject:nil];
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		atexit(TGStopReceivingAtExit);
	});

	NSLog(@"TGClient: started");
	return YES;
}

- (void)dispatchNativeEvents:(TGNativeEvent *)events count:(NSUInteger)count {
	if (count == 0)
		return;
	TGNativeBatch *batch = [[TGNativeBatch alloc] init];
	TGNativeDispatchItem *items = (TGNativeDispatchItem *)calloc(count, sizeof(TGNativeDispatchItem));
	if (!items) {
		for (NSUInteger i = 0; i < count; i++) {
			if (self.tg_event_free)
				self.tg_event_free(&events[i]);
		}
		return;
	}
	batch->items = items;
	batch->count = count;
	batch->eventFree = self.tg_event_free;
	batch->callbacks = [[NSMutableArray alloc] initWithCapacity:count];
	batch->dicts = [[NSMutableArray alloc] initWithCapacity:count];

	for (NSUInteger i = 0; i < count; i++) {
		items[i].owned = events[i];
		memset(&events[i], 0, sizeof(events[i]));
		int32_t typeId = items[i].owned.type_id;
		NSString *extra = nil;
		if (items[i].owned.request_id != 0) {
			NSNumber *key = @(items[i].owned.request_id);
			[self.outboxLock lock];
			void (^cb)(int32_t, const void *) = self.nativeCallbacksById[key];
			if (cb)
				[self.nativeCallbacksById removeObjectForKey:key];
			else if ((extra = self.nativeExtraById[key]))
				[self.nativeExtraById removeObjectForKey:key];
			[self.outboxLock unlock];
			if (cb) {
				[batch->callbacks addObject:cb];
				items[i].cb = cb;
				items[i].answer = YES;
				continue;
			}
		}
		if (!extra && !TGUpdateReadAsDictionary(typeId))
			continue;
		// Built here, on the receive thread: a sticker set is 7000 objects.
		NSDictionary *dict = TGNativeObjectToDict((TGNativeTypeId)typeId, items[i].owned.data);
		if (!dict)
			continue;
		if (extra) {
			NSMutableDictionary *answer = [dict mutableCopy];
			answer[@"@extra"] = extra;
			dict = answer;
			items[i].answer = YES;
		}
		[batch->dicts addObject:dict];
		items[i].dict = dict;
		[batch freeEvent:i];
	}

	dispatch_async(dispatch_get_main_queue(), ^{
		[self deliverBatch:batch];
	});
}

/// Main queue, in TDLib's order. An answer goes to whoever asked; the updates
/// between two answers are one piece of work, which costs one list rebuild.
- (void)deliverBatch:(TGNativeBatch *)batch {
	TGNativeDispatchItem *items = batch->items;
	NSUInteger i = 0;
	while (i < batch->count) {
		if (items[i].answer) {
			if (items[i].cb)
				items[i].cb(items[i].owned.type_id, items[i].owned.data);
			else if (self.onAnswer)
				self.onAnswer(items[i].dict);
			[batch freeEvent:i++];
			continue;
		}
		NSUInteger first = i;
		BOOL urgent = NO;
		for (; i < batch->count && !items[i].answer; i++)
			urgent = urgent || TGUpdateCannotWait(items[i].owned.type_id);
		NSUInteger end = i;
		void (^work)(void) = ^{
			for (NSUInteger k = first; k < end; k++) {
				TGNativeDispatchItem *item = &batch->items[k];
				if (item->dict) {
					if (self.onUpdate)
						self.onUpdate(item->dict);
				} else if (self.onNativeEvent) {
					self.onNativeEvent(item->owned.type_id, item->owned.request_id, item->owned.data);
				}
				[batch freeEvent:k];
			}
		};
		if (self.onUpdates)
			self.onUpdates(work, urgent);
		else
			work();
	}
}

- (void)receiveLoop {
	[[NSThread currentThread] setName:@"tg.receive"];
	TGNativeEvent batch[64];
	OSAtomicIncrement32Barrier(&TGReceiveLoops);
	while (self.running){
		@autoreleasepool {
			[self drainOutbox];

			TGNativeEvent ev;
			if (!self.tg_receive || !self.tg_receive(0.02, &ev)) {
				while (dispatch_semaphore_wait(self.outboxSignal, DISPATCH_TIME_NOW) == 0)
					;
				dispatch_semaphore_wait(self.outboxSignal,
						dispatch_time(DISPATCH_TIME_NOW, TGIdlePollNanoseconds()));
				continue;
			}

			NSUInteger batchCount = 0;
			if (ev.type_id != 0)
				batch[batchCount++] = ev;
			else if (self.tg_event_free)
				self.tg_event_free(&ev);

			NSUInteger drained = 1;
			while (drained < 64 && self.running) {
				TGNativeEvent nextEv;
				if (!self.tg_receive(0.002, &nextEv))
					break;
				if (nextEv.type_id != 0)
					batch[batchCount++] = nextEv;
				else if (self.tg_event_free)
					self.tg_event_free(&nextEv);
				drained++;
			}
			if (batchCount > 0)
				[self dispatchNativeEvents:batch count:batchCount];
		}
	}
	OSAtomicDecrement32Barrier(&TGReceiveLoops);

	dispatch_async(dispatch_get_main_queue(), ^{
		if (self.onClosed)
			self.onClosed();
	});
}

- (void)send:(NSDictionary *)request {
	if (TGGhostModeOn() && TGGhostModeBlocks(request))
		return;
	if (!self.tg_send) {
#if TG_DEV
		NSMutableData *z = TGJsonSerializeForSend(request);
		if (z) {
			[self.outboxLock lock];
			[self.outbox addObject:z];
			[self.outboxLock unlock];
			dispatch_semaphore_signal(self.outboxSignal);
		}
#endif
		return;
	}
	TGNativePackArena *arena = [[TGNativePackArena alloc] init];
	int32_t fnId = 0;
	const void *args = NULL;
	if (!TGNativePackFunctionFromDict(request, &fnId, &args, arena)) {
		NSLog(@"TGClient: cannot encode %@", request[@"@type"]);
		return;
	}
	TGNativeOutboxEntry *entry = [[TGNativeOutboxEntry alloc] init];
	entry.fnId = fnId;
	entry.fnArgs = args;
	entry.arena = arena;
	[self.outboxLock lock];
	entry.requestId = ++self.nativeRequestSeq;
	[self.outbox addObject:entry];
	[self.outboxLock unlock];
	dispatch_semaphore_signal(self.outboxSignal);
}

/// Runs on the receive thread only.
- (void)drainOutbox {
	if (!self.available || !self.tg_send)
		return;

	NSArray *pending;
	[self.outboxLock lock];
	pending = [self.outbox copy];
	[self.outbox removeAllObjects];
	[self.outboxLock unlock];

	for (TGNativeOutboxEntry *entry in pending) {
		if (![entry isKindOfClass:[TGNativeOutboxEntry class]])
			continue;
		self.tg_send(self.clientId, entry.requestId, entry.fnId, entry.fnArgs ?: entry.argsData.bytes);
	}
}

- (void)request:(NSDictionary *)request completion:(void (^)(NSDictionary *))completion {
	if (!completion){
		[self send:request];
		return;
	}
	if (TGGhostModeOn() && TGGhostModeBlocks(request)){
		// The caller is told it worked, so a screen does not hang on an answer.
		dispatch_async(dispatch_get_main_queue(), ^{
			completion(@{@"@type" : @"ok"});
		});
		return;
	}
	// The type rides in the id so a failed answer can say what it answers.
	NSString *extra = [NSString stringWithFormat:@"r%lu:%@", (unsigned long)(++self.requestSeq),
			request[@"@type"] ?: @""];
	self.pendingRequests[extra] = [completion copy];

	if (!self.tg_send) {
#if TG_DEV
		NSMutableDictionary *withExtra = [request mutableCopy];
		withExtra[@"@extra"] = extra;
		[self send:withExtra];
#else
		[self.pendingRequests removeObjectForKey:extra];
#endif
		return;
	}

	TGNativePackArena *arena = [[TGNativePackArena alloc] init];
	int32_t fnId = 0;
	const void *args = NULL;
	if (!TGNativePackFunctionFromDict(request, &fnId, &args, arena)) {
		NSLog(@"TGClient: cannot encode %@", request[@"@type"]);
		[self.pendingRequests removeObjectForKey:extra];
		return;
	}

	TGNativeOutboxEntry *entry = [[TGNativeOutboxEntry alloc] init];
	entry.fnId = fnId;
	entry.fnArgs = args;
	entry.arena = arena;
	[self.outboxLock lock];
	uint64_t reqId = ++self.nativeRequestSeq;
	entry.requestId = reqId;
	self.nativeExtraById[@(reqId)] = extra;
	[self.outbox addObject:entry];
	[self.outboxLock unlock];
	dispatch_semaphore_signal(self.outboxSignal);
}

- (void)sendNativeFn:(int32_t)fnId bytes:(const void *)bytes length:(size_t)length completion:(void (^)(int32_t, const void *))completion {
	if (!self.useNativeBridge || !self.tg_send)
		return;
	TGNativeOutboxEntry *entry = [[TGNativeOutboxEntry alloc] init];
	entry.fnId = fnId;
	if (bytes && length > 0)
		entry.argsData = [NSData dataWithBytes:bytes length:length];
	[self.outboxLock lock];
	uint64_t reqId = ++self.nativeRequestSeq;
	entry.requestId = reqId;
	if (completion)
		self.nativeCallbacksById[@(reqId)] = [completion copy];
	[self.outbox addObject:entry];
	[self.outboxLock unlock];
	dispatch_semaphore_signal(self.outboxSignal);
}

#if TG_DEV
- (void)testSetNativeReceive:(tg_td_receive_fn)recv running:(BOOL)running available:(BOOL)available {
	self.tg_receive = recv;
	self.running = running;
	self.available = available;
}

- (void)testStop {
	self.running = NO;
}

- (void)testSetExecute:(td_exec_fn)exec {
	self.td_exec = exec;
}

- (void)testSetAvailable:(BOOL)available {
	self.available = available;
}

- (void)testSetRunning:(BOOL)running {
	self.running = running;
}
#endif

- (void)reset {
	[self.pendingRequests removeAllObjects];
	self.requestSeq = 0;
	[self.outboxLock lock];
	[self.outbox removeAllObjects];
	[self.nativeExtraById removeAllObjects];
	[self.nativeCallbacksById removeAllObjects];
	self.nativeRequestSeq = 0;
	[self.outboxLock unlock];
}

- (void)markClosed {
	self.running = NO;
}

- (BOOL)stopReceivingWithin:(NSTimeInterval)seconds {
	self.running = NO;
	dispatch_semaphore_signal(self.outboxSignal);
	for (NSTimeInterval waited = 0; OSAtomicAdd32Barrier(0, &TGReceiveLoops) > 0; waited += 0.005){
		if (waited >= seconds)
			return NO;
		usleep(5000);
	}
	return YES;
}

- (void)trimMemory {
	void *lookup = self.handle ?: RTLD_DEFAULT;
	int (*relMem)(int) = dlsym(lookup, "tdsqlite3_release_memory");
	if (!relMem) relMem = dlsym(lookup, "sqlite3_release_memory");
	if (relMem) {
		int released = relMem(64 * 1024 * 1024);
		NSLog(@"[TGTransport] tdsqlite3_release_memory released %d bytes", released);
	}
}

- (NSDictionary *)executeSynchronously:(NSDictionary *)request {
	if (!request)
		return nil;
	if (self.useNativeBridge && self.tg_execute && self.tg_event_free) {
		TGNativePackArena *arena = [[TGNativePackArena alloc] init];
		int32_t fnId = 0;
		const void *args = NULL;
		if (TGNativePackFunctionFromDict(request, &fnId, &args, arena)) {
			TGNativeEvent ev;
			if (!self.tg_execute(fnId, args, &ev))
				return nil;
			id parsed = (ev.type_id != 0) ? TGNativeObjectToDict((TGNativeTypeId)ev.type_id, ev.data) : nil;
			self.tg_event_free(&ev);
			return [parsed isKindOfClass:NSDictionary.class] ? parsed : nil;
		}
	}
#if TG_DEV
	if (self.td_exec) {
		NSMutableData *json = TGJsonSerializeForSend(request);
		if (!json.length)
			return nil;
		const char *answer = self.td_exec(NULL, (const char *)json.bytes);
		if (!answer)
			return nil;
		id parsed = TGJsonParse(answer, strlen(answer), nil);
		return [parsed isKindOfClass:NSDictionary.class] ? parsed : nil;
	}
#endif
	return nil;
}

@end

// vim:ft=objc
