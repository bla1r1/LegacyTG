//
// main.c - Optional background LaunchDaemon for LegacyTG (org.legacy.itg.bgd).
//
// Owns the UNIX domain socket, the IPC handshake and (optionally) a libtdjson
// client so the UI app can be suspended or killed in background with zero audio
// keep-alive and zero UI RAM footprint. Without a dylib the daemon still runs
// and answers with structured "not attached" errors.
//
#include "TGIpcProtocol.h"
#include "alert_filter.h"
#include "td_backend.h"

#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>
#ifdef __APPLE__
#include <notify.h>
#define TG_NOTIFY_INCOMING_MSG  "org.legacy.itg.bgd.message"
#define TG_NOTIFY_INCOMING_CALL "org.legacy.itg.bgd.incoming_call"
#endif

static volatile sig_atomic_t g_stop = 0;

static void handle_signal(int sig) {
	(void)sig;
	g_stop = 1;
}

/* Per-connection daemon state shared with the TDLib backend. */
typedef struct TGBgdConn {
	int      fd;
	uint32_t client_id;
	int      foreground;
} TGBgdConn;

static void conn_send_state(TGBgdConn *conn, int running) {
	TGIpcDaemonStatePayload state;
	memset(&state, 0, sizeof(state));
	state.running   = running ? 1u : 0u;
	state.client_id = (int32_t)conn->client_id;
	(void)tg_ipc_send_daemon_state(conn->fd, &state);
}

static void conn_send_execute_reply(TGBgdConn *conn, uint64_t request_id, const char *json) {
	size_t json_len = json ? strlen(json) : 0;
	uint32_t out_len = (uint32_t)(sizeof(uint64_t) + json_len);
	uint8_t *reply = (uint8_t *)malloc(out_len);
	if (!reply)
		return;
	memcpy(reply, &request_id, sizeof(request_id));
	if (json_len)
		memcpy(reply + sizeof(uint64_t), json, json_len);
	(void)tg_ipc_send_frame(conn->fd, TGIpcMsgExecuteReply, 0, reply, out_len);
	free(reply);
}

static void conn_send_event(TGBgdConn *conn, uint64_t request_id, const char *json) {
	size_t json_len = json ? strlen(json) : 0;
	uint32_t out_len = (uint32_t)(sizeof(uint64_t) + sizeof(int32_t) + json_len);
	uint8_t *buf = (uint8_t *)malloc(out_len);
	if (!buf)
		return;
	int32_t type_id = 0; /* TDLib update type is resolved by the UI client */
	memcpy(buf, &request_id, sizeof(request_id));
	memcpy(buf + sizeof(uint64_t), &type_id, sizeof(type_id));
	if (json_len)
		memcpy(buf + sizeof(uint64_t) + sizeof(int32_t), json, json_len);
	(void)tg_ipc_send_frame(conn->fd, TGIpcMsgEventJson, 0, buf, out_len);
	free(buf);
}

/* uint32 kind + int64 alert_id + UTF-8 JSON, per TGIpcMsgIncomingAlert. */
static void conn_send_alert(TGBgdConn *conn, TGAlertKind kind, int64_t alert_id, const char *json) {
	size_t json_len = json ? strlen(json) : 0;
	uint32_t out_len = (uint32_t)(sizeof(uint32_t) + sizeof(int64_t) + json_len);
	uint8_t *buf = (uint8_t *)malloc(out_len);
	if (!buf)
		return;
	uint32_t kind_u32 = (uint32_t)kind;
	memcpy(buf, &kind_u32, sizeof(kind_u32));
	memcpy(buf + sizeof(uint32_t), &alert_id, sizeof(alert_id));
	if (json_len)
		memcpy(buf + sizeof(uint32_t) + sizeof(int64_t), json, json_len);
	(void)tg_ipc_send_frame(conn->fd, TGIpcMsgIncomingAlert, 0, buf, out_len);
	free(buf);
}

static void conn_on_td_event(const char *json, void *user) {
	TGBgdConn *conn = (TGBgdConn *)user;
	if (!conn)
		return;
	int64_t alert_id = 0;
	TGAlertKind kind = tg_alert_classify_json(json, &alert_id);
	if (kind != TGAlertNone) {
#ifdef __APPLE__
		notify_post(kind == TGAlertIncomingCall ? TG_NOTIFY_INCOMING_CALL : TG_NOTIFY_INCOMING_MSG);
#endif
		conn_send_alert(conn, kind, alert_id, json);
	}
	conn_send_event(conn, 0, json);
}

static void conn_pump_td_events(TGBgdConn *conn) {
	(void)tg_td_backend_poll(conn_on_td_event, conn);
}

static void handle_client(int fd, uint32_t layout_hash) {
	TGBgdConn conn;
	memset(&conn, 0, sizeof(conn));
	conn.fd        = fd;
	conn.client_id = 1;
	conn.foreground = 0;

	for (;;) {
		TGIpcHeader hdr;
		uint8_t *payload = NULL;
		int r = tg_ipc_recv_frame(fd, &hdr, &payload);
		if (r <= 0) {
			free(payload);
			break;
		}

		switch (hdr.msg_type) {
			case TGIpcMsgHello: {
				uint32_t accepted = 0;
				if (payload && hdr.payload_len == sizeof(TGIpcHelloPayload)) {
					TGIpcHelloPayload hello;
					memcpy(&hello, payload, sizeof(hello));
					accepted = (hello.protocol_version == TG_IPC_VERSION) ? 1u : 0u;
				}
				(void)tg_ipc_send_hello_ack(fd, layout_hash, (uint32_t)getpid(), accepted);
				if (accepted) {
					conn_send_state(&conn, 1);
				} else {
					free(payload);
					return;
				}
				break;
			}
			case TGIpcMsgPing:
				(void)tg_ipc_send_frame(fd, TGIpcMsgPong, 0, payload, hdr.payload_len);
				break;
			case TGIpcMsgSetClientMode:
				if (payload && hdr.payload_len == sizeof(uint32_t)) {
					uint32_t foreground = 0;
					memcpy(&foreground, payload, sizeof(foreground));
					conn.foreground = foreground ? 1 : 0;
					conn_send_state(&conn, 1);
				}
				break;
			case TGIpcMsgSendJson: {
				/* uint64 request_id + UTF-8 JSON; fire-and-forget. */
				if (payload && hdr.payload_len > sizeof(uint64_t)) {
					uint64_t request_id = 0;
					memcpy(&request_id, payload, sizeof(request_id));
					size_t json_len = hdr.payload_len - sizeof(uint64_t);
					char *json = (char *)malloc(json_len + 1);
					if (json) {
						memcpy(json, payload + sizeof(uint64_t), json_len);
						json[json_len] = '\0';
						(void)tg_td_backend_send(json);
						free(json);
					}
					(void)request_id; /* TDLib assigns its own ids for async calls */
				}
				break;
			}
			case TGIpcMsgExecuteJson: {
				if (payload && hdr.payload_len > sizeof(uint64_t)) {
					uint64_t request_id = 0;
					memcpy(&request_id, payload, sizeof(request_id));
					size_t json_len = hdr.payload_len - sizeof(uint64_t);
					char *json = (char *)malloc(json_len + 1);
					if (json) {
						memcpy(json, payload + sizeof(uint64_t), json_len);
						json[json_len] = '\0';
						char *reply = NULL;
						if (tg_td_backend_execute(json, &reply) == 0) {
							conn_send_execute_reply(&conn, request_id, reply);
							free(reply);
						}
						free(json);
					}
				}
				break;
			}
			case TGIpcMsgShutdown:
				g_stop = 1;
				free(payload);
				return;
			default:
				break;
		}
		free(payload);
		conn_pump_td_events(&conn);
		if (g_stop)
			break;
	}
}

int main(int argc, char **argv) {
	const char *sock_path = tg_ipc_default_socket_path();
	const char *tdlib_path = NULL;
	uint32_t layout_hash = 0;

	for (int i = 1; i < argc; i++) {
		if (strcmp(argv[i], "--socket") == 0 && i + 1 < argc) {
			sock_path = argv[++i];
		} else if (strcmp(argv[i], "--tdlib") == 0 && i + 1 < argc) {
			tdlib_path = argv[++i];
		} else if (strcmp(argv[i], "--help") == 0 || strcmp(argv[i], "-h") == 0) {
			fprintf(stderr, "Usage: tg-bgd [--socket PATH] [--tdlib PATH]\n");
			return 0;
		}
	}

	struct sigaction sa;
	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = handle_signal;
	sigemptyset(&sa.sa_mask);
	sa.sa_flags = 0; /* no SA_RESTART so SIGTERM/SIGINT wakes accept() */
	sigaction(SIGINT, &sa, NULL);
	sigaction(SIGTERM, &sa, NULL);
	signal(SIGPIPE, SIG_IGN);

	if (tdlib_path)
		(void)tg_td_backend_load(tdlib_path);

	int listen_fd = tg_ipc_listen_unix(sock_path, 4);
	if (listen_fd < 0) {
		fprintf(stderr, "[tg-bgd] failed to listen on %s: %s\n", sock_path, strerror(errno));
		tg_td_backend_unload();
		return 1;
	}

	fprintf(stderr, "[tg-bgd] listening on %s (pid %ld) [%s]\n",
	        sock_path, (long)getpid(), tg_td_backend_status());

	while (!g_stop) {
		int client_fd = accept(listen_fd, NULL, NULL);
		if (client_fd < 0) {
			if (errno == EINTR)
				continue;
			break;
		}
		handle_client(client_fd, layout_hash);
		close(client_fd);
	}

	close(listen_fd);
	tg_td_backend_unload();
	(void)unlink(sock_path);
	fprintf(stderr, "[tg-bgd] exited cleanly\n");
	return 0;
}
