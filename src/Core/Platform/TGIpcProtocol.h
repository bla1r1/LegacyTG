//
// TGIpcProtocol.h - Minimal binary framing protocol over a UNIX domain socket
// for communication between the LegacyTG UI app and the optional background daemon.
//
// Pure C99 with zero UIKit/Foundation dependencies so it compiles cleanly into
// the iOS app (armv7/arm64), the standalone LaunchDaemon, and host tests.
//
#ifndef TG_IPC_PROTOCOL_H
#define TG_IPC_PROTOCOL_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define TG_IPC_MAGIC       0x31494754u /* "TGI1" little-endian */
#define TG_IPC_VERSION     1u
#define TG_IPC_HEADER_SIZE 16u
#define TG_IPC_MAX_PAYLOAD (16u * 1024u * 1024u) /* 16 MB safety ceiling */

#define TG_IPC_DEFAULT_SOCKET_PATH "/var/mobile/Library/Caches/org.legacy.itg/bgd.sock"

typedef enum TGIpcMsgType {
	TGIpcMsgHello          = 1,  /* UI -> daemon: version + layout_hash */
	TGIpcMsgHelloAck       = 2,  /* daemon -> UI: version + layout_hash + daemon_pid + ok */
	TGIpcMsgPing           = 3,  /* bidirectional keepalive check */
	TGIpcMsgPong           = 4,  /* reply to Ping */
	TGIpcMsgDaemonState    = 5,  /* daemon -> UI: state snapshot (running, auth, active call) */
	TGIpcMsgSendJson       = 10, /* UI -> daemon: uint64 request_id + UTF-8 JSON */
	TGIpcMsgEventJson      = 11, /* daemon -> UI: uint64 request_id + int32 type_id + UTF-8 JSON */
	TGIpcMsgExecuteJson    = 12, /* UI -> daemon: uint64 request_id + UTF-8 JSON (sync) */
	TGIpcMsgExecuteReply   = 13, /* daemon -> UI: uint64 request_id + UTF-8 JSON */
	TGIpcMsgIncomingAlert  = 20, /* daemon -> UI/SpringBoard: uint32 kind + int64 id + UTF-8 text */
	TGIpcMsgSetClientMode  = 21, /* UI -> daemon: uint32 foreground (1) / background (0) */
	TGIpcMsgShutdown       = 99, /* control: request graceful daemon stop */
} TGIpcMsgType;

typedef struct TGIpcHeader {
	uint32_t magic;
	uint16_t version;
	uint16_t msg_type;
	uint32_t flags;
	uint32_t payload_len;
} TGIpcHeader;

typedef struct TGIpcHelloPayload {
	uint32_t protocol_version;
	uint32_t layout_hash;
} TGIpcHelloPayload;

typedef struct TGIpcHelloAckPayload {
	uint32_t protocol_version;
	uint32_t layout_hash;
	uint32_t daemon_pid;
	uint32_t accepted; /* 1 if compatible, 0 if rejected */
} TGIpcHelloAckPayload;

typedef struct TGIpcDaemonStatePayload {
	uint32_t running;
	uint32_t auth_state;
	int32_t  active_call_id;
	int32_t  client_id;
	int64_t  active_call_user_id;
} TGIpcDaemonStatePayload;

/* Encodes/decodes fixed 16-byte little-endian frame header. Returns 0 on success, -1 on invalid. */
int tg_ipc_encode_header(const TGIpcHeader *hdr, uint8_t out_buf[TG_IPC_HEADER_SIZE]);
int tg_ipc_decode_header(const uint8_t buf[TG_IPC_HEADER_SIZE], TGIpcHeader *out_hdr);

/* Sends one complete frame over fd. Handles EINTR and partial writes. Returns 0 on success, -1 on error. */
int tg_ipc_send_frame(int fd, uint16_t msg_type, uint32_t flags, const void *payload, uint32_t payload_len);

/* Receives one complete frame from fd. Allocates *out_payload via malloc when payload_len > 0;
 * caller must free(*out_payload). Returns 1 on frame, 0 on clean EOF, -1 on error/invalid frame. */
int tg_ipc_recv_frame(int fd, TGIpcHeader *out_hdr, uint8_t **out_payload);

/* Convenience helpers for common control frames. */
int tg_ipc_send_hello(int fd, uint32_t layout_hash);
int tg_ipc_send_hello_ack(int fd, uint32_t layout_hash, uint32_t daemon_pid, uint32_t accepted);
int tg_ipc_send_daemon_state(int fd, const TGIpcDaemonStatePayload *state);

/* UNIX domain socket helpers. Returns fd >= 0 on success, -1 on error. */
int tg_ipc_listen_unix(const char *path, int backlog);
int tg_ipc_accept_unix(int listen_fd);
int tg_ipc_connect_unix(const char *path);

/* Returns TG_BGD_SOCKET env var if set and non-empty, otherwise TG_IPC_DEFAULT_SOCKET_PATH. */
const char *tg_ipc_default_socket_path(void);

#ifdef __cplusplus
}
#endif

#endif /* TG_IPC_PROTOCOL_H */
