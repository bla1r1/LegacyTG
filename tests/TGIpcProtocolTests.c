//
// TGIpcProtocolTests.c - Host unit & loopback integration tests for TGIpcProtocol
// and the optional tg-bgd daemon skeleton.
//
#include "TGIpcProtocol.h"

#include <assert.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <unistd.h>

static void test_header_roundtrip_and_validation(void) {
	TGIpcHeader in_hdr;
	in_hdr.magic       = TG_IPC_MAGIC;
	in_hdr.version     = TG_IPC_VERSION;
	in_hdr.msg_type    = TGIpcMsgSendJson;
	in_hdr.flags       = 0x12345678u;
	in_hdr.payload_len = 4096u;

	uint8_t raw[TG_IPC_HEADER_SIZE];
	assert(tg_ipc_encode_header(&in_hdr, raw) == 0);
	/* Verify explicit little-endian magic "TGI1". */
	assert(raw[0] == 'T' && raw[1] == 'G' && raw[2] == 'I' && raw[3] == '1');

	TGIpcHeader out_hdr;
	assert(tg_ipc_decode_header(raw, &out_hdr) == 0);
	assert(out_hdr.magic == in_hdr.magic);
	assert(out_hdr.version == in_hdr.version);
	assert(out_hdr.msg_type == in_hdr.msg_type);
	assert(out_hdr.flags == in_hdr.flags);
	assert(out_hdr.payload_len == in_hdr.payload_len);

	/* Bad magic */
	raw[0] = 'X';
	assert(tg_ipc_decode_header(raw, &out_hdr) == -1);
	raw[0] = 'T';

	/* Bad version */
	raw[4] = 99;
	assert(tg_ipc_decode_header(raw, &out_hdr) == -1);
	raw[4] = (uint8_t)TG_IPC_VERSION;

	/* Oversized payload */
	in_hdr.payload_len = TG_IPC_MAX_PAYLOAD + 1u;
	assert(tg_ipc_encode_header(&in_hdr, raw) == -1);
	raw[12] = 1; raw[13] = 0; raw[14] = 0; raw[15] = 0x10;
	assert(tg_ipc_decode_header(raw, &out_hdr) == -1);

	printf("[PASS] header round-trip and validation\n");
}

static void test_socketpair_large_frame(void) {
	int sv[2];
	assert(socketpair(AF_UNIX, SOCK_STREAM, 0, sv) == 0);

	const uint32_t sz = 128u * 1024u;
	uint8_t *big = (uint8_t *)malloc(sz);
	assert(big != NULL);
	for (uint32_t i = 0; i < sz; i++)
		big[i] = (uint8_t)(i * 31u + 7u);

	pid_t pid = fork();
	assert(pid >= 0);
	if (pid == 0) {
		close(sv[0]);
		assert(tg_ipc_send_frame(sv[1], TGIpcMsgPing, 0, big, sz) == 0);
		close(sv[1]);
		free(big);
		_exit(0);
	}

	close(sv[1]);
	TGIpcHeader hdr;
	uint8_t *got = NULL;
	assert(tg_ipc_recv_frame(sv[0], &hdr, &got) == 1);
	assert(hdr.msg_type == TGIpcMsgPing);
	assert(hdr.payload_len == sz);
	assert(got != NULL && memcmp(got, big, sz) == 0);
	free(got);

	/* Clean EOF after peer closes */
	assert(tg_ipc_recv_frame(sv[0], &hdr, &got) == 0);
	close(sv[0]);
	free(big);

	int status = 0;
	assert(waitpid(pid, &status, 0) == pid && WIFEXITED(status) && WEXITSTATUS(status) == 0);
	printf("[PASS] socketpair large frame (128 KB) and EOF\n");
}

static void test_daemon_end_to_end(const char *daemon_bin) {
	char sock_path[] = "/tmp/tg-bgd-test-XXXXXX.sock";
	int tmp = mkstemps(sock_path, 5);
	assert(tmp >= 0);
	close(tmp);
	unlink(sock_path);

	pid_t pid = fork();
	assert(pid >= 0);
	if (pid == 0) {
		execl(daemon_bin, daemon_bin, "--socket", sock_path, (char *)NULL);
		_exit(127);
	}

	int fd = -1;
	for (int i = 0; i < 50; i++) {
		fd = tg_ipc_connect_unix(sock_path);
		if (fd >= 0)
			break;
		usleep(20000);
	}
	assert(fd >= 0);

	/* 1. Handshake */
	assert(tg_ipc_send_hello(fd, 0xdeadbeefu) == 0);

	TGIpcHeader hdr;
	uint8_t *payload = NULL;
	assert(tg_ipc_recv_frame(fd, &hdr, &payload) == 1);
	assert(hdr.msg_type == TGIpcMsgHelloAck);
	assert(hdr.payload_len == sizeof(TGIpcHelloAckPayload));
	TGIpcHelloAckPayload ack;
	memcpy(&ack, payload, sizeof(ack));
	free(payload);
	assert(ack.protocol_version == TG_IPC_VERSION);
	assert(ack.accepted == 1u);
	assert(ack.daemon_pid == (uint32_t)pid);

	/* 2. Daemon state snapshot */
	assert(tg_ipc_recv_frame(fd, &hdr, &payload) == 1);
	assert(hdr.msg_type == TGIpcMsgDaemonState);
	assert(hdr.payload_len == sizeof(TGIpcDaemonStatePayload));
	TGIpcDaemonStatePayload st;
	memcpy(&st, payload, sizeof(st));
	free(payload);
	assert(st.running == 1u);

	/* 3. Ping / Pong */
	const char *ping_msg = "hello-daemon";
	assert(tg_ipc_send_frame(fd, TGIpcMsgPing, 0, ping_msg, (uint32_t)strlen(ping_msg)) == 0);
	assert(tg_ipc_recv_frame(fd, &hdr, &payload) == 1);
	assert(hdr.msg_type == TGIpcMsgPong);
	assert(hdr.payload_len == strlen(ping_msg));
	assert(memcmp(payload, ping_msg, hdr.payload_len) == 0);
	free(payload);

	/* 5. SetClientMode: daemon replies with a fresh state snapshot, connection stays up */
	uint32_t foreground = 1u;
	assert(tg_ipc_send_frame(fd, TGIpcMsgSetClientMode, 0, &foreground, sizeof(foreground)) == 0);
	assert(tg_ipc_recv_frame(fd, &hdr, &payload) == 1);
	assert(hdr.msg_type == TGIpcMsgDaemonState);
	assert(hdr.payload_len == sizeof(TGIpcDaemonStatePayload));
	free(payload);

	/* 6. SendJson is fire-and-forget: no reply frame, but the connection must survive.
	 *    A following Ping proves the daemon did not drop or desync the stream. */
	uint64_t send_id = 7u;
	const char *send_json = "{\"@type\":\"sendMessage\",\"chat_id\":1}";
	uint32_t send_len = (uint32_t)(sizeof(send_id) + strlen(send_json));
	uint8_t *send_buf = (uint8_t *)malloc(send_len);
	assert(send_buf != NULL);
	memcpy(send_buf, &send_id, sizeof(send_id));
	memcpy(send_buf + sizeof(send_id), send_json, strlen(send_json));
	assert(tg_ipc_send_frame(fd, TGIpcMsgSendJson, 0, send_buf, send_len) == 0);
	free(send_buf);

	assert(tg_ipc_send_frame(fd, TGIpcMsgPing, 0, "after-sendjson", 14) == 0);
	assert(tg_ipc_recv_frame(fd, &hdr, &payload) == 1);
	assert(hdr.msg_type == TGIpcMsgPong);
	assert(hdr.payload_len == 14);
	assert(memcmp(payload, "after-sendjson", 14) == 0);
	free(payload);

	/* 7. ExecuteJson stub reply */
	uint64_t req_id = 42u;
	const char *req_json = "{\"@type\":\"getOption\",\"name\":\"version\"}";
	uint32_t req_len = (uint32_t)(sizeof(req_id) + strlen(req_json));
	uint8_t *req_buf = (uint8_t *)malloc(req_len);
	assert(req_buf != NULL);
	memcpy(req_buf, &req_id, sizeof(req_id));
	memcpy(req_buf + sizeof(req_id), req_json, strlen(req_json));
	assert(tg_ipc_send_frame(fd, TGIpcMsgExecuteJson, 0, req_buf, req_len) == 0);
	free(req_buf);

	assert(tg_ipc_recv_frame(fd, &hdr, &payload) == 1);
	assert(hdr.msg_type == TGIpcMsgExecuteReply);
	assert(hdr.payload_len > sizeof(uint64_t));
	uint64_t got_req_id = 0;
	memcpy(&got_req_id, payload, sizeof(got_req_id));
	assert(got_req_id == req_id);
	assert(strstr((const char *)(payload + sizeof(uint64_t)), "501") != NULL);
	free(payload);

	/* 8. Clean shutdown */
	assert(tg_ipc_send_frame(fd, TGIpcMsgShutdown, 0, NULL, 0) == 0);
	close(fd);

	int status = 0;
	assert(waitpid(pid, &status, 0) == pid && WIFEXITED(status) && WEXITSTATUS(status) == 0);
	printf("[PASS] tg-bgd end-to-end handshake, state, ping/pong, mode, sendjson, execute stub, shutdown\n");
}

/* A Hello carrying an unsupported protocol_version must be rejected (accepted == 0)
 * and must NOT be followed by a DaemonState frame. */
static void test_daemon_rejects_bad_protocol(const char *daemon_bin) {
	char sock_path[] = "/tmp/tg-bgd-bad-XXXXXX.sock";
	int tmp = mkstemps(sock_path, 5);
	assert(tmp >= 0);
	close(tmp);
	unlink(sock_path);

	pid_t pid = fork();
	assert(pid >= 0);
	if (pid == 0) {
		execl(daemon_bin, daemon_bin, "--socket", sock_path, (char *)NULL);
		_exit(127);
	}

	int fd = -1;
	for (int i = 0; i < 50; i++) {
		fd = tg_ipc_connect_unix(sock_path);
		if (fd >= 0)
			break;
		usleep(20000);
	}
	assert(fd >= 0);

	TGIpcHelloPayload hello;
	hello.protocol_version = TG_IPC_VERSION + 99u; /* incompatible on purpose */
	hello.layout_hash      = 0xfeedfaceu;
	assert(tg_ipc_send_frame(fd, TGIpcMsgHello, 0, &hello, sizeof(hello)) == 0);

	TGIpcHeader hdr;
	uint8_t *payload = NULL;
	assert(tg_ipc_recv_frame(fd, &hdr, &payload) == 1);
	assert(hdr.msg_type == TGIpcMsgHelloAck);
	TGIpcHelloAckPayload ack;
	memcpy(&ack, payload, sizeof(ack));
	free(payload);
	assert(ack.accepted == 0u);

	/* The daemon must not push state to a rejected client: next frame is EOF. */
	assert(tg_ipc_recv_frame(fd, &hdr, &payload) == 0);
	free(payload);

	close(fd);
	kill(pid, SIGTERM);
	int status = 0;
	assert(waitpid(pid, &status, 0) == pid && WIFEXITED(status));
	printf("[PASS] tg-bgd rejects incompatible protocol_version without DaemonState\n");
}

int main(int argc, char **argv) {
	test_header_roundtrip_and_validation();
	test_socketpair_large_frame();
	if (argc > 1 && argv[1][0]) {
		test_daemon_end_to_end(argv[1]);
		test_daemon_rejects_bad_protocol(argv[1]);
	}
	return 0;
}
