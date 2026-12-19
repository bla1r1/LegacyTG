//
// main.c - Optional background LaunchDaemon skeleton for LegacyTG (org.legacy.itg.bgd).
//
// Owns the UNIX domain socket and IPC handshake today. The next step attaches
// libtdjson (tg_td_*) inside this process so the UI app can be suspended or
// killed in background with zero audio keep-alive and zero UI RAM footprint.
//
#include "TGIpcProtocol.h"

#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static volatile sig_atomic_t g_stop = 0;

static void handle_signal(int sig) {
	(void)sig;
	g_stop = 1;
}

static void handle_client(int fd, uint32_t layout_hash) {
	TGIpcDaemonStatePayload state;
	memset(&state, 0, sizeof(state));
	state.running = 1;

	int foreground = 0;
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
				if (accepted)
					(void)tg_ipc_send_daemon_state(fd, &state);
				break;
			}
			case TGIpcMsgPing:
				(void)tg_ipc_send_frame(fd, TGIpcMsgPong, 0, payload, hdr.payload_len);
				break;
			case TGIpcMsgSetClientMode:
				if (payload && hdr.payload_len == sizeof(uint32_t)) {
					memcpy(&foreground, payload, sizeof(foreground));
					(void)foreground;
				}
				break;
			case TGIpcMsgExecuteJson: {
				/* Keep request_id prefix (uint64_t) and echo structured not-attached error. */
				static const char kErrJson[] = "{\"@type\":\"error\",\"code\":501,\"message\":\"TDLib backend not attached yet\"}";
				if (payload && hdr.payload_len >= sizeof(uint64_t)) {
					uint32_t out_len = (uint32_t)(sizeof(uint64_t) + sizeof(kErrJson) - 1);
					uint8_t *reply = (uint8_t *)malloc(out_len);
					if (reply) {
						memcpy(reply, payload, sizeof(uint64_t));
						memcpy(reply + sizeof(uint64_t), kErrJson, sizeof(kErrJson) - 1);
						(void)tg_ipc_send_frame(fd, TGIpcMsgExecuteReply, 0, reply, out_len);
						free(reply);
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
		if (g_stop)
			break;
	}
}

int main(int argc, char **argv) {
	const char *sock_path = tg_ipc_default_socket_path();
	uint32_t layout_hash = 0;

	for (int i = 1; i < argc; i++) {
		if (strcmp(argv[i], "--socket") == 0 && i + 1 < argc) {
			sock_path = argv[++i];
		} else if (strcmp(argv[i], "--help") == 0 || strcmp(argv[i], "-h") == 0) {
			fprintf(stderr, "Usage: tg-bgd [--socket PATH]\n");
			return 0;
		}
	}

	signal(SIGINT, handle_signal);
	signal(SIGTERM, handle_signal);
	signal(SIGPIPE, SIG_IGN);

	int listen_fd = tg_ipc_listen_unix(sock_path, 4);
	if (listen_fd < 0) {
		fprintf(stderr, "[tg-bgd] failed to listen on %s: %s\n", sock_path, strerror(errno));
		return 1;
	}

	fprintf(stderr, "[tg-bgd] listening on %s (pid %ld)\n", sock_path, (long)getpid());

	while (!g_stop) {
		int client_fd = tg_ipc_accept_unix(listen_fd);
		if (client_fd < 0) {
			if (errno == EINTR)
				continue;
			break;
		}
		handle_client(client_fd, layout_hash);
		close(client_fd);
	}

	close(listen_fd);
	(void)unlink(sock_path);
	fprintf(stderr, "[tg-bgd] exited cleanly\n");
	return 0;
}
