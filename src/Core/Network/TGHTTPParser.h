//
// TGHTTPParser.h - Incremental HTTP/1.1 response parser with chunked framing
// and streaming gzip/deflate decompression (zlib). Pure C, no ObjC objects
// allocated per packet.
//
#ifndef TG_HTTP_PARSER_H
#define TG_HTTP_PARSER_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define TG_HTTP_MAX_HEADERS     128
#define TG_HTTP_MAX_HEADER_BYTES (64 * 1024)

typedef enum {
	TG_HTTP_BODY_NONE    = 0,
	TG_HTTP_BODY_LENGTH  = 1,
	TG_HTTP_BODY_CHUNKED = 2,
	TG_HTTP_BODY_EOF     = 3,
} tg_http_body_mode_t;

typedef enum {
	TG_HTTP_ENC_IDENTITY = 0,
	TG_HTTP_ENC_GZIP     = 1,
	TG_HTTP_ENC_DEFLATE  = 2,
	TG_HTTP_ENC_BROTLI   = 3,
} tg_http_encoding_t;

typedef enum {
	TG_HTTP_OK         = 0,
	TG_HTTP_DONE       = 1,
	TG_HTTP_ERR_SYNTAX = -1,
	TG_HTTP_ERR_LIMIT  = -2,
	TG_HTTP_ERR_ZLIB   = -3,
	TG_HTTP_ERR_ABORT  = -4,
	TG_HTTP_ERR_NOMEM  = -5,
} tg_http_status_t;

typedef struct {
	const char *name;
	size_t name_len;
	const char *value;
	size_t value_len;
} tg_http_header_t;

typedef struct {
	int http_major;
	int http_minor;
	int status_code;
	const char *reason;
	size_t reason_len;
	tg_http_header_t headers[TG_HTTP_MAX_HEADERS];
	size_t header_count;
	tg_http_body_mode_t body_mode;
	tg_http_encoding_t encoding;
	int64_t content_length;
	int keep_alive;
} tg_http_response_t;

typedef int (*tg_http_headers_cb)(const tg_http_response_t *resp, void *ctx);
typedef int (*tg_http_body_cb)(const uint8_t *data, size_t len, void *ctx);

typedef struct tg_http_parser tg_http_parser_t;

/// Create a parser for one HTTP/1.1 response. Pass `is_head != 0` for HEAD
/// requests so the parser expects no body even when Content-Length is set.
tg_http_parser_t *tg_http_parser_new(int is_head,
                                     tg_http_headers_cb on_headers,
                                     tg_http_body_cb on_body,
                                     void *ctx);

void tg_http_parser_free(tg_http_parser_t *p);

/// Feed raw bytes received from the socket/TLS layer.
/// Returns TG_HTTP_OK while more data is needed, TG_HTTP_DONE when the full
/// response has been parsed (including chunked terminator), or < 0 on error.
tg_http_status_t tg_http_parser_feed(tg_http_parser_t *p,
                                     const uint8_t *data,
                                     size_t len);

/// Signal clean EOF from the peer. Completes EOF-delimited responses and
/// validates that Content-Length / chunked responses were not truncated.
tg_http_status_t tg_http_parser_eof(tg_http_parser_t *p);

/// Access the parsed response headers (valid after on_headers fires).
const tg_http_response_t *tg_http_parser_response(const tg_http_parser_t *p);

/// Case-insensitive header lookup. Returns first matching value (NUL-terminated
/// inside the parser's header buffer), or NULL if absent.
const char *tg_http_response_header(const tg_http_response_t *resp,
                                    const char *name);

/// Non-zero if status is 301/302/303/307/308 and Location header is present.
int tg_http_response_is_redirect(const tg_http_response_t *resp);

#ifdef __cplusplus
}
#endif

#endif /* TG_HTTP_PARSER_H */
