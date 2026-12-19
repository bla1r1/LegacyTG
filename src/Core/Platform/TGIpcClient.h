//
// TGIpcClient.h - Minimal Foundation-only client for the optional tg-bgd daemon.
//
// Wraps the TGIpcProtocol framing so callers never touch raw sockets. The
// in-process TGTransport path stays the default; this client is opt-in.
//
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, TGIpcClientState) {
	TGIpcClientStateDisconnected = 0,
	TGIpcClientStateConnected,   /* socket open, handshake not acked yet */
	TGIpcClientStateReady,       /* HelloAck accepted, daemon state known */
	TGIpcClientStateFailed       /* connect/handshake failed; reconnect required */
};

@interface TGIpcClient : NSObject

/// Socket path used when `connect` is called without arguments
/// (defaults to tg_ipc_default_socket_path()).
@property (nonatomic, copy, nullable) NSString *socketPath;

@property (nonatomic, readonly) TGIpcClientState state;
@property (nonatomic, readonly) BOOL connected;
@property (nonatomic, readonly) int fileDescriptor;

/// Latest DaemonState snapshot received from the daemon (nil before the first one).
@property (nonatomic, readonly, nullable) NSDictionary *daemonState;
@property (nonatomic, readonly) BOOL daemonRunning;
@property (nonatomic, readonly) NSInteger daemonClientId;

/// Invoked for every EventJson frame; `json` is the decoded UTF-8 payload.
@property (nonatomic, copy, nullable) void (^onEvent)(NSDictionary *json);
/// Invoked when the socket drops or the handshake is rejected.
@property (nonatomic, copy, nullable) void (^onDisconnect)(NSError * _Nullable error);

/// Connects to `path` (or `socketPath`) and performs the Hello/HelloAck handshake.
/// Returns YES when the daemon accepted the protocol version.
- (BOOL)connectToPath:(nullable NSString *)path error:(NSError **)error;
- (BOOL)connectWithError:(NSError **)error;

/// Sends SetClientMode (foreground = 1, background = 0).
- (BOOL)setClientModeForeground:(BOOL)foreground error:(NSError **)error;

/// Sends Ping and waits for the matching Pong. Returns the echoed payload.
- (nullable NSData *)pingWithPayload:(nullable NSData *)payload
                               error:(NSError **)error;

/// Fire-and-forget SendJson. Returns YES when the frame was written.
- (BOOL)sendJson:(NSDictionary *)json requestId:(uint64_t)requestId error:(NSError **)error;

/// Synchronous ExecuteJson; returns the decoded reply JSON.
- (nullable NSDictionary *)executeJson:(NSDictionary *)json
                            requestId:(uint64_t)requestId
                                error:(NSError **)error;

/// Drains pending frames (events/state) without blocking. Call from a run loop.
- (void)poll;

/// Closes the socket cleanly. Safe to call multiple times.
- (void)close;

@end

NS_ASSUME_NONNULL_END
