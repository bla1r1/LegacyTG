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
#import "TGIpcClient.h"
#import "TGIpcProtocol.h"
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

/// Opt-in daemon mode: NSUserDefaults TGUseBackgroundDaemon, or TG_BGD_ENABLED=1.
static BOOL TGBgdRequested(void) {
	const char *env = getenv("TG_BGD_ENABLED");
	return [[NSUserDefaults standardUserDefaults] boolForKey:@"TGUseBackgroundDaemon"]
			|| (env && env[0] == '1');
}

/// Socket path for daemon mode: TG_BGD_SOCKET, else the protocol default.
static NSString *TGBgdSocketPath(void) {
	const char *env = getenv("TG_BGD_SOCKET");
	return (env && env[0]) ? [NSString stringWithUTF8String:env]
			: [NSString stringWithUTF8String:tg_ipc_default_socket_path()];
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
@property (nonatomic, assign) BOOL usingDaemon;
@property (nonatomic, strong) TGIpcClient *ipcClient;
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
	if (TGBgdRequested())
		return [self startWithDaemonAtPath:TGBgdSocketPath()];
	return [self startInProcess];
}

/// The handshake alone proves nothing: a daemon without TDLib answers it, then
/// 501 to every request, and one that dies on its first request answers nil.
static BOOL TGBgdHasTDLib(TGIpcClient *ipc) {
	NSDictionary *reply = [ipc executeJson:@{@"@type" : @"getTextEntities", @"text" : @""}
			requestId:0 error:NULL];
	return [reply[@"@type"] isEqual:@"textEntities"];
}

/// Uses tg-bgd when it answers with a working TDLib, else the in-process path.
- (BOOL)startWithDaemonAtPath:(NSString *)socketPath {
	if (self.running)
		return self.available;

	TGIpcClient *ipc = [[TGIpcClient alloc] init];
	NSError *error = nil;
	if (![ipc connectToPath:socketPath error:&error]) {
		NSLog(@"TGClient: tg-bgd unavailable (%@) - using in-process TDLib",
				error.localizedDescription);
		return [self startInProcess];
	}
	if (!TGBgdHasTDLib(ipc)) {
		NSLog(@"TGClient: tg-bgd has no TDLib - using in-process TDLib");
		[ipc close];
		return [self startInProcess];
	}

	self.ipcClient = ipc;
	self.usingDaemon = YES;
	self.available = YES;
	self.running = YES;

	__weak TGTransport *weakSelf = self;
	ipc.onEvent = ^(NSDictionary *json) {
		dispatch_async(dispatch_get_main_queue(), ^{
			if (weakSelf.onUpdateBatch)
				weakSelf.onUpdateBatch(@[json]);
		});
	};
	// The poll thread owns the socket: it closes it, then reports the drop.
	ipc.onDisconnect = ^(NSError *disconnectError) {
		[ipc close];
		dispatch_async(dispatch_get_main_queue(), ^{
			TGTransport *strong = weakSelf;
			if (!strong.usingDaemon)
				return;
			strong.running = NO;
			strong.available = NO;
			if (strong.onClosed)
				strong.onClosed();
		});
	};

	[NSThread detachNewThreadSelector:@selector(ipcPollLoop) toTarget:self withObject:nil];
	NSLog(@"TGClient: started against tg-bgd at %@", socketPath);
	return YES;
}

/// Drains daemon frames while the transport runs.
- (void)ipcPollLoop {
	[[NSThread currentThread] setName:@"tg.ipc"];
	while (self.running && self.usingDaemon) {
		@autoreleasepool {
			[self.ipcClient poll];
			usleep(20000);
		}
	}
}

- (BOOL)startInProcess {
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

typedef struct {
	TGNativeEvent owned;
	__unsafe_unretained id cb;
	__unsafe_unretained id extra;
} TGNativeDispatchItem;

- (void)dispatchNativeEvents:(TGNativeEvent *)events count:(NSUInteger)count {
	if (count == 0)
		return;
	NSMutableArray *retained = [[NSMutableArray alloc] initWithCapacity:count * 2];
	TGNativeDispatchItem *items = (TGNativeDispatchItem *)calloc(count, sizeof(TGNativeDispatchItem));
	if (!items) {
		for (NSUInteger i = 0; i < count; i++) {
			if (self.tg_event_free)
				self.tg_event_free(&events[i]);
		}
		return;
	}

	BOOL locked = NO;
	for (NSUInteger i = 0; i < count; i++) {
		TGNativeEvent *ev = &events[i];
		items[i].owned = *ev;
		memset(ev, 0, sizeof(*ev));
		if (items[i].owned.request_id != 0) {
			if (!locked) {
				[self.outboxLock lock];
				locked = YES;
			}
			NSNumber *key = @(items[i].owned.request_id);
			void (^cb)(int32_t, const void *) = self.nativeCallbacksById[key];
			if (cb) {
				[self.nativeCallbacksById removeObjectForKey:key];
				[retained addObject:cb];
				items[i].cb = cb;
			} else {
				NSString *extra = self.nativeExtraById[key];
				if (extra) {
					[self.nativeExtraById removeObjectForKey:key];
					[retained addObject:extra];
					items[i].extra = extra;
				}
			}
		}
	}
	if (locked)
		[self.outboxLock unlock];

	dispatch_async(dispatch_get_main_queue(), ^{
		for (NSUInteger i = 0; i < count; i++) {
			TGNativeEvent *owned = &items[i].owned;
			int32_t typeId = owned->type_id;
			uint64_t reqId = owned->request_id;
			const void *data = owned->data;
			void (^cb)(int32_t, const void *) = (void (^)(int32_t, const void *))items[i].cb;
			NSString *extra = (NSString *)items[i].extra;

			if (cb) {
				cb(typeId, data);
			} else if (extra) {
				NSDictionary *dict = TGNativeObjectToDict((TGNativeTypeId)typeId, data);
				if (dict) {
					NSMutableDictionary *mut = [dict mutableCopy];
					mut[@"@extra"] = extra;
					if (self.onUpdateBatch)
						self.onUpdateBatch(@[mut]);
				} else if (self.onNativeEvent) {
					self.onNativeEvent(typeId, reqId, data);
				}
			} else if (self.onNativeEvent) {
				self.onNativeEvent(typeId, reqId, data);
			}
			if (self.tg_event_free)
				self.tg_event_free(owned);
		}
		[retained removeAllObjects]; // keeps ARC references alive until batch finishes
		free(items);
	});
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
	if (self.usingDaemon) {
		[self.ipcClient sendJson:request requestId:0 error:NULL];
		return;
	}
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

	if (self.usingDaemon) {
		NSMutableDictionary *withExtra = [request mutableCopy];
		withExtra[@"@extra"] = extra;
		// shortcut: tg-bgd ignores request ids, so the answer comes back as an
		// update carrying @extra; drop it if the socket dies first.
		if (![self.ipcClient sendJson:withExtra requestId:0 error:NULL])
			[self.pendingRequests removeObjectForKey:extra];
		return;
	}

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
	if (self.usingDaemon) {
		[self.ipcClient close];
		self.usingDaemon = NO;
	}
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
	if (self.usingDaemon)
		return [self.ipcClient executeJson:request requestId:0 error:NULL];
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
