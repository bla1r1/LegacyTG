//
// TGIpcProtocol.c - Framing and UNIX domain socket helpers for LegacyTG daemon IPC.
//
#include "TGIpcProtocol.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

static void put_u16_le(uint8_t *p, uint16_t v) {
	p[0] = (uint8_t)(v & 0xffu);
	p[1] = (uint8_t)((v >> 8) & 0xffu);
}

static void put_u32_le(uint8_t *p, uint32_t v) {
	p[0] = (uint8_t)(v & 0xffu);
	p[1] = (uint8_t)((v >> 8) & 0xffu);
	p[2] = (uint8_t)((v >> 16) & 0xffu);
	p[3] = (uint8_t)((v >> 24) & 0xffu);
}

static uint16_t get_u16_le(const uint8_t *p) {
	return (uint16_t)p[0] | ((uint16_t)p[1] << 8);
}

static uint32_t get_u32_le(const uint8_t *p) {
	return (uint32_t)p[0] |
	       ((uint32_t)p[1] << 8) |
	       ((uint32_t)p[2] << 16) |
	       ((uint32_t)p[3] << 24);
}

static void tg_ipc_set_nosigpipe(int fd) {
#ifdef SO_NOSIGPIPE
	int on = 1;
	(void)setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof(on));
#else
	(void)fd;
#endif
}

static int write_all(int fd, const void *buf, size_t len) {
	const uint8_t *p = (const uint8_t *)buf;
	size_t sent = 0;
	while (sent < len) {
		int flags = 0;
#ifdef MSG_NOSIGNAL
		flags = MSG_NOSIGNAL;
#endif
		ssize_t n = send(fd, p + sent, len - sent, flags);
		if (n < 0) {
			if (errno == EINTR)
				continue;
			return -1;
		}
		if (n == 0)
			return -1;
		sent += (size_t)n;
	}
	return 0;
}

/* Returns 1 if all len bytes read, 0 on clean EOF before any byte, -1 on error/truncated EOF. */
static int read_all(int fd, void *buf, size_t len) {
	uint8_t *p = (uint8_t *)buf;
	size_t got = 0;
	while (got < len) {
		ssize_t n = recv(fd, p + got, len - got, 0);
		if (n < 0) {
			if (errno == EINTR)
				continue;
			return -1;
		}
		if (n == 0)
			return (got == 0) ? 0 : -1;
		got += (size_t)n;
	}
	return 1;
}

int tg_ipc_encode_header(const TGIpcHeader *hdr, uint8_t out_buf[TG_IPC_HEADER_SIZE]) {
	if (!hdr || !out_buf)
		return -1;
	if (hdr->payload_len > TG_IPC_MAX_PAYLOAD)
		return -1;
	put_u32_le(out_buf + 0, hdr->magic);
	put_u16_le(out_buf + 4, hdr->version);
	put_u16_le(out_buf + 6, hdr->msg_type);
	put_u32_le(out_buf + 8, hdr->flags);
	put_u32_le(out_buf + 12, hdr->payload_len);
	return 0;
}

int tg_ipc_decode_header(const uint8_t buf[TG_IPC_HEADER_SIZE], TGIpcHeader *out_hdr) {
	if (!buf || !out_hdr)
		return -1;
	TGIpcHeader hdr;
	hdr.magic       = get_u32_le(buf + 0);
	hdr.version     = get_u16_le(buf + 4);
	hdr.msg_type    = get_u16_le(buf + 6);
	hdr.flags       = get_u32_le(buf + 8);
	hdr.payload_len = get_u32_le(buf + 12);

	if (hdr.magic != TG_IPC_MAGIC)
		return -1;
	if (hdr.version != TG_IPC_VERSION)
		return -1;
	if (hdr.payload_len > TG_IPC_MAX_PAYLOAD)
		return -1;

	*out_hdr = hdr;
	return 0;
}

int tg_ipc_send_frame(int fd, uint16_t msg_type, uint32_t flags, const void *payload, uint32_t payload_len) {
	if (fd < 0 || payload_len > TG_IPC_MAX_PAYLOAD)
		return -1;
	if (payload_len > 0 && !payload)
		return -1;

	TGIpcHeader hdr;
	hdr.magic       = TG_IPC_MAGIC;
	hdr.version     = TG_IPC_VERSION;
	hdr.msg_type    = msg_type;
	hdr.flags       = flags;
	hdr.payload_len = payload_len;

	uint8_t raw[TG_IPC_HEADER_SIZE];
	if (tg_ipc_encode_header(&hdr, raw) != 0)
		return -1;
	if (write_all(fd, raw, sizeof(raw)) != 0)
		return -1;
	if (payload_len > 0 && write_all(fd, payload, payload_len) != 0)
		return -1;
	return 0;
}

int tg_ipc_recv_frame(int fd, TGIpcHeader *out_hdr, uint8_t **out_payload) {
	if (fd < 0 || !out_hdr || !out_payload)
		return -1;
	*out_payload = NULL;

	uint8_t raw[TG_IPC_HEADER_SIZE];
	int r = read_all(fd, raw, sizeof(raw));
	if (r <= 0)
		return r;

	TGIpcHeader hdr;
	if (tg_ipc_decode_header(raw, &hdr) != 0)
		return -1;

	uint8_t *buf = NULL;
	if (hdr.payload_len > 0) {
		buf = (uint8_t *)malloc(hdr.payload_len);
		if (!buf)
			return -1;
		int pr = read_all(fd, buf, hdr.payload_len);
		if (pr != 1) {
			free(buf);
			return -1;
		}
	}

	*out_hdr = hdr;
	*out_payload = buf;
	return 1;
}

int tg_ipc_send_hello(int fd, uint32_t layout_hash) {
	TGIpcHelloPayload p;
	p.protocol_version = TG_IPC_VERSION;
	p.layout_hash      = layout_hash;
	return tg_ipc_send_frame(fd, TGIpcMsgHello, 0, &p, (uint32_t)sizeof(p));
}

int tg_ipc_send_hello_ack(int fd, uint32_t layout_hash, uint32_t daemon_pid, uint32_t accepted) {
	TGIpcHelloAckPayload p;
	p.protocol_version = TG_IPC_VERSION;
	p.layout_hash      = layout_hash;
	p.daemon_pid       = daemon_pid;
	p.accepted         = accepted;
	return tg_ipc_send_frame(fd, TGIpcMsgHelloAck, 0, &p, (uint32_t)sizeof(p));
}

int tg_ipc_send_daemon_state(int fd, const TGIpcDaemonStatePayload *state) {
	if (!state)
		return -1;
	return tg_ipc_send_frame(fd, TGIpcMsgDaemonState, 0, state, (uint32_t)sizeof(*state));
}

int tg_ipc_listen_unix(const char *path, int backlog) {
	if (!path || !path[0])
		return -1;

	struct sockaddr_un addr;
	memset(&addr, 0, sizeof(addr));
	if (strlen(path) >= sizeof(addr.sun_path))
		return -1;

	int fd = socket(AF_UNIX, SOCK_STREAM, 0);
	if (fd < 0)
		return -1;
	tg_ipc_set_nosigpipe(fd);

	(void)unlink(path);
	addr.sun_family = AF_UNIX;
	strncpy(addr.sun_path, path, sizeof(addr.sun_path) - 1);

	if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
		close(fd);
		return -1;
	}
	/* Restrict socket access to owner (mobile). */
	(void)chmod(path, 0600);

	if (listen(fd, backlog > 0 ? backlog : 4) != 0) {
		close(fd);
		(void)unlink(path);
		return -1;
	}
	return fd;
}

int tg_ipc_accept_unix(int listen_fd) {
	if (listen_fd < 0)
		return -1;
	int fd;
	for (;;) {
		fd = accept(listen_fd, NULL, NULL);
		if (fd < 0 && errno == EINTR)
			continue;
		break;
	}
	if (fd >= 0)
		tg_ipc_set_nosigpipe(fd);
	return fd;
}

int tg_ipc_connect_unix(const char *path) {
	if (!path || !path[0])
		return -1;

	struct sockaddr_un addr;
	memset(&addr, 0, sizeof(addr));
	if (strlen(path) >= sizeof(addr.sun_path))
		return -1;

	int fd = socket(AF_UNIX, SOCK_STREAM, 0);
	if (fd < 0)
		return -1;
	tg_ipc_set_nosigpipe(fd);

	addr.sun_family = AF_UNIX;
	strncpy(addr.sun_path, path, sizeof(addr.sun_path) - 1);

	for (;;) {
		if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) == 0)
			return fd;
		if (errno == EINTR)
			continue;
		break;
	}
	close(fd);
	return -1;
}

const char *tg_ipc_default_socket_path(void) {
	const char *env = getenv("TG_BGD_SOCKET");
	if (env && env[0])
		return env;
	return TG_IPC_DEFAULT_SOCKET_PATH;
}
