//
// TGTransport.h - the TDLib runtime: one client, one receive loop, one outbox.
//
// Nothing above this file talks to libtdjson. TGClient owns the caches and
// the update fan-out; this class talks to TDLib over the typed C-ABI bridge
// and matches each answer to the request that asked for it.
//
#import <Foundation/Foundation.h>
#import "TGNativeBridge.h"

typedef const char *(*td_exec_fn)(void *client, const char *request);

@interface TGTransport : NSObject

+ (instancetype)shared;

/// Loads libtdjson, creates the client and parks the receive thread. Returns
/// NO when the dylib or its symbols are missing.
- (BOOL)start;

/// The four hooks below run on the main queue, in the order TDLib sent things.
/// An answer to `request:completion:`, with its @extra.
@property (nonatomic, copy) void (^onAnswer)(NSDictionary *answer);
/// A run of updates: calling `work` hands each to onUpdate or onNativeEvent.
/// It may be called later (a list is scrolling) or never (account switch),
/// except when `urgent`.
@property (nonatomic, copy) void (^onUpdates)(void (^work)(void), BOOL urgent);
/// An update already built as a dictionary on the receive thread.
@property (nonatomic, copy) void (^onUpdate)(NSDictionary *update);
/// A typed C-ABI update; `data` lives until the block returns.
@property (nonatomic, copy) void (^onNativeEvent)(int32_t typeId, uint64_t requestId, const void *data);
/// Called on the main queue after TDLib closed the client.
@property (nonatomic, copy) void (^onClosed)(void);

/// Queues one request. Safe from any thread; the receive thread sends it.
- (void)send:(NSDictionary *)request;
/// Queues a request and keeps its completion until the answer with @extra.
- (void)request:(NSDictionary *)request completion:(void (^)(NSDictionary *))completion;
/// Queues a typed C-ABI request without JSON/NSDictionary.
- (void)sendNativeFn:(int32_t)fnId bytes:(const void *)bytes length:(size_t)length completion:(void (^)(int32_t typeId, const void *data))completion;
@property (nonatomic, readonly) BOOL useNativeBridge;
/// td_json_client_execute, for the few functions that answer synchronously.
- (NSDictionary *)executeSynchronously:(NSDictionary *)request;

/// Empties the request queue when the account changes.
- (void)reset;

/// Marks the receive loop finished when TDLib reports authorization closed.
- (void)markClosed;

/// Ends the receive loop and waits up to `seconds` for its thread to leave
/// TDLib. NO when it is still inside.
- (BOOL)stopReceivingWithin:(NSTimeInterval)seconds;

/// Trims internal TDLib memory (e.g. SQLite page caches) under memory pressure or background.
- (void)trimMemory;

@property (nonatomic, readonly) BOOL available;
@property (nonatomic, readonly) BOOL running;
@property (nonatomic, readonly) NSMutableArray *outbox;
@property (nonatomic, readonly) NSMutableDictionary *pendingRequests;

#if TG_DEV
/// Test hook: point the receive loop at a counting reader without TDLib.
- (void)testSetNativeReceive:(tg_td_receive_fn)recv running:(BOOL)running available:(BOOL)available;
- (void)testStop;
- (void)testSetExecute:(td_exec_fn)exec;
- (void)testSetAvailable:(BOOL)available;
- (void)testSetRunning:(BOOL)running;
- (void)receiveLoop;
#endif

@end

/// YES when libtdjson.dylib was built from the bridge layout this app was.
/// Mismatched ids or structs read one TDLib object as another and crash.
FOUNDATION_EXPORT BOOL TGNativeLayoutMatches(uint32_t dylibHash);
