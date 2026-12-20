//
// TGIpcClient.m - Foundation-only client for the optional tg-bgd daemon.
//
// No UIKit. Sockets and framing come from TGIpcProtocol (pure C99); JSON is
// handled with NSJSONSerialization.
//
#import "TGIpcClient.h"
#import "TGIpcProtocol.h"

#import <poll.h>
#import <sys/socket.h>
#import <sys/time.h>
#import <unistd.h>

static NSString *const kTGIpcClientErrorDomain = @"TGIpcClientErrorDomain";

enum {
	kTGIpcClientErrConnect = 1,
	kTGIpcClientErrHandshake = 2,
	kTGIpcClientErrIO = 3,
	kTGIpcClientErrJSON = 4,
	kTGIpcClientErrClosed = 5
};

@interface TGIpcClient ()
@property (nonatomic, assign) int fileDescriptor;
@property (nonatomic, assign) TGIpcClientState state;
@property (nonatomic, strong, nullable) NSDictionary *daemonState;
@end

@implementation TGIpcClient

- (instancetype)init {
	if ((self = [super init])) {
		_fileDescriptor = -1;
		_state = TGIpcClientStateDisconnected;
	}
	return self;
}

- (void)dealloc {
	[self close];
}

- (BOOL)connected {
	return self.fileDescriptor >= 0;
}

- (BOOL)daemonRunning {
	return [self.daemonState[@"running"] boolValue];
}

- (NSInteger)daemonClientId {
	return [self.daemonState[@"client_id"] integerValue];
}

- (NSError *)errorWithCode:(NSInteger)code message:(NSString *)message {
	return [NSError errorWithDomain:kTGIpcClientErrorDomain
	                          code:code
	                      userInfo:@{NSLocalizedDescriptionKey : message}];
}

- (BOOL)connectToPath:(NSString *)path error:(NSError **)error {
	[self close];

	NSString *target = path.length ? path : self.socketPath;
	if (target.length == 0)
		target = [NSString stringWithUTF8String:tg_ipc_default_socket_path()];

	int fd = tg_ipc_connect_unix(target.UTF8String);
	if (fd < 0) {
		self.state = TGIpcClientStateFailed;
		if (error)
			*error = [self errorWithCode:kTGIpcClientErrConnect
	                              message:[NSString stringWithFormat:@"cannot connect to %@", target]];
		return NO;
	}

	/* The app starts on main through here: a daemon busy with another client
	 * accepts the connection and never answers. */
	struct timeval wait = { .tv_sec = 2 };
	setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &wait, sizeof(wait));

	_fileDescriptor = fd;
	_state = TGIpcClientStateConnected;

	TGIpcHelloPayload hello;
	hello.protocol_version = TG_IPC_VERSION;
	hello.layout_hash = 0;
	if (tg_ipc_send_frame(fd, TGIpcMsgHello, 0, &hello, sizeof(hello)) != 0) {
		[self close];
		self.state = TGIpcClientStateFailed;
		if (error)
			*error = [self errorWithCode:kTGIpcClientErrHandshake message:@"hello send failed"];
		return NO;
	}

	TGIpcHeader hdr;
	uint8_t *payload = NULL;
	if (tg_ipc_recv_frame(fd, &hdr, &payload) != 1) {
		free(payload);
		[self close];
		self.state = TGIpcClientStateFailed;
		if (error)
			*error = [self errorWithCode:kTGIpcClientErrHandshake message:@"no hello ack"];
		return NO;
	}

	if (hdr.msg_type != TGIpcMsgHelloAck || hdr.payload_len != sizeof(TGIpcHelloAckPayload)) {
		free(payload);
		[self close];
		self.state = TGIpcClientStateFailed;
		if (error)
			*error = [self errorWithCode:kTGIpcClientErrHandshake message:@"unexpected ack frame"];
		return NO;
	}

	TGIpcHelloAckPayload ack;
	memcpy(&ack, payload, sizeof(ack));
	free(payload);

	if (!ack.accepted) {
		[self close];
		self.state = TGIpcClientStateFailed;
		if (error)
			*error = [self errorWithCode:kTGIpcClientErrHandshake
	                              message:@"daemon rejected protocol version"];
		return NO;
	}

	_state = TGIpcClientStateReady;
	/* Accepted HelloAck is always followed by an initial DaemonState frame. */
	if (tg_ipc_recv_frame(fd, &hdr, &payload) == 1) {
		[self handleFrame:&hdr payload:payload length:hdr.payload_len];
		free(payload);
	}
	return YES;
}

- (BOOL)connectWithError:(NSError **)error {
	return [self connectToPath:nil error:error];
}

- (BOOL)writeFrame:(uint16_t)msgType payload:(const void *)payload length:(uint32_t)length {
	if (!self.connected) {
		return NO;
	}
	if (tg_ipc_send_frame(self.fileDescriptor, msgType, 0, payload, length) != 0) {
		NSError *err = [self errorWithCode:kTGIpcClientErrIO message:@"write failed"];
		if (self.onDisconnect)
			self.onDisconnect(err);
		[self close];
		return NO;
	}
	return YES;
}

- (BOOL)setClientModeForeground:(BOOL)foreground error:(NSError **)error {
	uint32_t mode = foreground ? 1u : 0u;
	if (![self writeFrame:TGIpcMsgSetClientMode payload:&mode length:sizeof(mode)]) {
		if (error)
			*error = [self errorWithCode:kTGIpcClientErrClosed message:@"not connected"];
		return NO;
	}
	return YES;
}

- (NSData *)pingWithPayload:(NSData *)payload error:(NSError **)error {
	NSData *body = payload ?: [NSData data];
	const void *pingBytes = body.length ? body.bytes : "";
	if (![self writeFrame:TGIpcMsgPing payload:pingBytes length:(uint32_t)body.length]) {
		if (error)
			*error = [self errorWithCode:kTGIpcClientErrClosed message:@"not connected"];
		return nil;
	}

	for (;;) {
		TGIpcHeader hdr;
		uint8_t *got = NULL;
		if (tg_ipc_recv_frame(self.fileDescriptor, &hdr, &got) != 1) {
			free(got);
			if (error)
				*error = [self errorWithCode:kTGIpcClientErrIO message:@"no pong"];
			return nil;
		}
		if (hdr.msg_type == TGIpcMsgPong) {
			NSData *reply = (hdr.payload_len && got)
			                  ? [NSData dataWithBytes:got length:hdr.payload_len]
			                  : [NSData data];
			free(got);
			return reply;
		}
		[self handleFrame:&hdr payload:got length:hdr.payload_len];
		free(got);
	}
}

- (BOOL)sendJson:(NSDictionary *)json requestId:(uint64_t)requestId error:(NSError **)error {
	NSData *body = [self frameBodyWithRequestId:requestId json:json error:error];
	if (!body)
		return NO;
	if (![self writeFrame:TGIpcMsgSendJson payload:body.bytes length:(uint32_t)body.length]) {
		if (error)
			*error = [self errorWithCode:kTGIpcClientErrClosed message:@"not connected"];
		return NO;
	}
	return YES;
}

- (NSDictionary *)executeJson:(NSDictionary *)json requestId:(uint64_t)requestId error:(NSError **)error {
	NSData *body = [self frameBodyWithRequestId:requestId json:json error:error];
	if (!body)
		return nil;
	if (![self writeFrame:TGIpcMsgExecuteJson payload:body.bytes length:(uint32_t)body.length]) {
		if (error)
			*error = [self errorWithCode:kTGIpcClientErrClosed message:@"not connected"];
		return nil;
	}

	for (;;) {
		TGIpcHeader hdr;
		uint8_t *got = NULL;
		if (tg_ipc_recv_frame(self.fileDescriptor, &hdr, &got) != 1) {
			free(got);
			if (error)
				*error = [self errorWithCode:kTGIpcClientErrIO message:@"no execute reply"];
			return nil;
		}
		if (hdr.msg_type == TGIpcMsgExecuteReply) {
			NSDictionary *reply = nil;
			if (hdr.payload_len > sizeof(uint64_t) && got)
				reply = [self jsonFromBytes:got + sizeof(uint64_t) length:hdr.payload_len - sizeof(uint64_t)];
			free(got);
			return reply;
		}
		[self handleFrame:&hdr payload:got length:hdr.payload_len];
		free(got);
	}
}

- (void)poll {
	while (self.connected) {
		struct pollfd pfd = { .fd = self.fileDescriptor, .events = POLLIN, .revents = 0 };
		if (poll(&pfd, 1, 0) <= 0)
			return;
		TGIpcHeader hdr;
		uint8_t *payload = NULL;
		int r = tg_ipc_recv_frame(self.fileDescriptor, &hdr, &payload);
		if (r != 1) {
			free(payload);
			if (r < 0) {
				NSError *err = [self errorWithCode:kTGIpcClientErrIO message:@"read failed"];
				if (self.onDisconnect)
					self.onDisconnect(err);
			}
			[self close];
			return;
		}
		[self handleFrame:&hdr payload:payload length:hdr.payload_len];
		free(payload);
	}
}

- (void)handleFrame:(TGIpcHeader *)hdr payload:(uint8_t *)payload length:(uint32_t)length {
	switch (hdr->msg_type) {
		case TGIpcMsgDaemonState: {
			if (length != sizeof(TGIpcDaemonStatePayload))
				return;
			TGIpcDaemonStatePayload st;
			memcpy(&st, payload, sizeof(st));
			self.daemonState = @{
				@"running": @(st.running != 0),
				@"auth_state": @(st.auth_state),
				@"active_call_id": @(st.active_call_id),
				@"client_id": @(st.client_id),
				@"active_call_user_id": @(st.active_call_user_id)
			};
			break;
		}
		case TGIpcMsgEventJson: {
			if (length <= sizeof(uint64_t) + sizeof(int32_t))
				return;
			NSDictionary *json = [self jsonFromBytes:payload + sizeof(uint64_t) + sizeof(int32_t)
	                                          length:length - sizeof(uint64_t) - sizeof(int32_t)];
			if (json && self.onEvent)
				self.onEvent(json);
			break;
		}
		default:
			break;
	}
}

- (nullable NSData *)frameBodyWithRequestId:(uint64_t)requestId
                                       json:(NSDictionary *)json
                                      error:(NSError **)error {
	NSError *jsonError = nil;
	NSData *data = [NSJSONSerialization dataWithJSONObject:json ?: @{} options:0 error:&jsonError];
	if (!data) {
		if (error)
			*error = [self errorWithCode:kTGIpcClientErrJSON
	                              message:jsonError.localizedDescription ?: @"json encode failed"];
		return nil;
	}

	NSMutableData *body = [NSMutableData dataWithLength:sizeof(uint64_t) + data.length];
	/* Wire format is native little-endian (all LegacyTG targets); no byte swap. */
	uint64_t rid = requestId;
	memcpy(body.mutableBytes, &rid, sizeof(rid));
	memcpy(body.mutableBytes + sizeof(rid), data.bytes, data.length);
	return body;
}

- (nullable NSDictionary *)jsonFromBytes:(const uint8_t *)bytes length:(uint32_t)length {
	if (!bytes || length == 0)
		return nil;
	NSData *data = [NSData dataWithBytes:bytes length:length];
	id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
	return [obj isKindOfClass:[NSDictionary class]] ? obj : nil;
}

- (void)close {
	if (self.fileDescriptor >= 0) {
		close(self.fileDescriptor);
		_fileDescriptor = -1;
	}
	if (self.state != TGIpcClientStateFailed)
		_state = TGIpcClientStateDisconnected;
}

@end
