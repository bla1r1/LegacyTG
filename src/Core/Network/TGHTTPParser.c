//
// TGHTTPParser.c - Incremental HTTP/1.1 response parser + streaming zlib.
//
#include "TGHTTPParser.h"

#include <ctype.h>
#include <stdlib.h>
#include <string.h>
#include <zlib.h>
#include <brotli/decode.h>

typedef enum {
	PARSE_HEADERS = 0,
	PARSE_BODY_LENGTH,
	PARSE_CHUNK_SIZE,
	PARSE_CHUNK_DATA,
	PARSE_CHUNK_DATA_CRLF,
	PARSE_CHUNK_TRAILERS,
	PARSE_BODY_EOF,
	PARSE_COMPLETE,
	PARSE_ERROR,
} parse_state_t;

struct tg_http_parser {
	int is_head;
	tg_http_headers_cb on_headers;
	tg_http_body_cb on_body;
	void *ctx;

	parse_state_t state;
	tg_http_status_t error;
	tg_http_response_t resp;

	// Header accumulation buffer (null-terminated in place when parsed).
	char *hdr_buf;
	size_t hdr_len;
	size_t hdr_cap;

	// Body framing state.
	int64_t body_remaining;
	uint64_t chunk_remaining;
	char line_buf[1024];
	size_t line_len;
	int crlf_pos;

	// Streaming zlib & brotli state.
	z_stream z;
	int z_initialized;
	int z_deflate_raw_tried;
	BrotliDecoderState *br;
};

static int ascii_strncasecmp(const char *a, const char *b, size_t n) {
	for (size_t i = 0; i < n; i++){
		unsigned char ca = (unsigned char)tolower((unsigned char)a[i]);
		unsigned char cb = (unsigned char)tolower((unsigned char)b[i]);
		if (ca != cb)
			return (int)ca - (int)cb;
	}
	return 0;
}

static int ascii_strcasecmp_len(const char *a, size_t alen, const char *b) {
	size_t blen = strlen(b);
	if (alen != blen)
		return (alen < blen) ? -1 : 1;
	return ascii_strncasecmp(a, b, alen);
}

static int value_contains_token(const char *val, size_t vlen, const char *tok) {
	size_t tlen = strlen(tok);
	size_t i = 0;
	while (i < vlen){
		while (i < vlen && (val[i] == ' ' || val[i] == '\t' || val[i] == ','))
			i++;
		size_t start = i;
		while (i < vlen && val[i] != ',' && val[i] != ';')
			i++;
		size_t end = i;
		while (end > start && (val[end - 1] == ' ' || val[end - 1] == '\t'))
			end--;
		if (end - start == tlen && ascii_strncasecmp(val + start, tok, tlen) == 0)
			return 1;
		while (i < vlen && val[i] != ',')
			i++;
		if (i < vlen && val[i] == ',')
			i++;
	}
	return 0;
}

const char *tg_http_response_header(const tg_http_response_t *resp,
                                    const char *name) {
	if (!resp || !name)
		return NULL;
	for (size_t i = 0; i < resp->header_count; i++){
		if (ascii_strcasecmp_len(resp->headers[i].name,
		                         resp->headers[i].name_len, name) == 0)
			return resp->headers[i].value;
	}
	return NULL;
}

int tg_http_response_is_redirect(const tg_http_response_t *resp) {
	if (!resp)
		return 0;
	int c = resp->status_code;
	if (c != 301 && c != 302 && c != 303 && c != 307 && c != 308)
		return 0;
	const char *loc = tg_http_response_header(resp, "Location");
	return loc != NULL && loc[0] != '\0';
}

tg_http_parser_t *tg_http_parser_new(int is_head,
                                     tg_http_headers_cb on_headers,
                                     tg_http_body_cb on_body,
                                     void *ctx) {
	tg_http_parser_t *p = (tg_http_parser_t *)calloc(1, sizeof(*p));
	if (!p)
		return NULL;
	p->is_head = is_head ? 1 : 0;
	p->on_headers = on_headers;
	p->on_body = on_body;
	p->ctx = ctx;
	p->state = PARSE_HEADERS;
	p->resp.content_length = -1;
	return p;
}

void tg_http_parser_free(tg_http_parser_t *p) {
	if (!p)
		return;
	if (p->z_initialized)
		inflateEnd(&p->z);
	if (p->br)
		BrotliDecoderDestroyInstance(p->br);
	free(p->hdr_buf);
	free(p);
}

const tg_http_response_t *tg_http_parser_response(const tg_http_parser_t *p) {
	return p ? &p->resp : NULL;
}

static tg_http_status_t fail_parser(tg_http_parser_t *p, tg_http_status_t err) {
	p->state = PARSE_ERROR;
	p->error = err;
	return err;
}

static tg_http_status_t emit_body(tg_http_parser_t *p,
                                  const uint8_t *data,
                                  size_t len) {
	if (len == 0)
		return TG_HTTP_OK;

	if (p->resp.encoding == TG_HTTP_ENC_IDENTITY){
		if (p->on_body && p->on_body(data, len, p->ctx) != 0)
			return fail_parser(p, TG_HTTP_ERR_ABORT);
		return TG_HTTP_OK;
	}

	if (p->resp.encoding == TG_HTTP_ENC_BROTLI){
		if (!p->br){
			p->br = BrotliDecoderCreateInstance(NULL, NULL, NULL);
			if (!p->br)
				return fail_parser(p, TG_HTTP_ERR_NOMEM);
		}
		uint8_t out[16384];
		const uint8_t *next_in = data;
		size_t avail_in = len;
		for (;;){
			uint8_t *next_out = out;
			size_t avail_out = sizeof(out);
			BrotliDecoderResult rc = BrotliDecoderDecompressStream(
				p->br, &avail_in, &next_in, &avail_out, &next_out, NULL);
			size_t produced = sizeof(out) - avail_out;
			if (produced > 0 && p->on_body){
				if (p->on_body(out, produced, p->ctx) != 0)
					return fail_parser(p, TG_HTTP_ERR_ABORT);
			}
			if (rc == BROTLI_DECODER_RESULT_NEEDS_MORE_OUTPUT)
				continue;
			if (rc == BROTLI_DECODER_RESULT_SUCCESS || rc == BROTLI_DECODER_RESULT_NEEDS_MORE_INPUT)
				break;
			return fail_parser(p, TG_HTTP_ERR_ZLIB);
		}
		return TG_HTTP_OK;
	}

	if (!p->z_initialized){
		memset(&p->z, 0, sizeof(p->z));
		int wbits = (p->resp.encoding == TG_HTTP_ENC_GZIP) ? (16 + MAX_WBITS) : MAX_WBITS;
		if (inflateInit2(&p->z, wbits) != Z_OK)
			return fail_parser(p, TG_HTTP_ERR_ZLIB);
		p->z_initialized = 1;
	}

	uint8_t out[16384];
	p->z.next_in = (Bytef *)data;
	p->z.avail_in = (uInt)len;

	while (p->z.avail_in > 0){
		p->z.next_out = out;
		p->z.avail_out = (uInt)sizeof(out);
		int rc = inflate(&p->z, Z_NO_FLUSH);

		// Some servers label raw deflate (no zlib wrapper) as "deflate".
		if (rc == Z_DATA_ERROR && p->resp.encoding == TG_HTTP_ENC_DEFLATE &&
		    !p->z_deflate_raw_tried && p->z.total_out == 0){
			p->z_deflate_raw_tried = 1;
			inflateEnd(&p->z);
			memset(&p->z, 0, sizeof(p->z));
			if (inflateInit2(&p->z, -MAX_WBITS) != Z_OK)
				return fail_parser(p, TG_HTTP_ERR_ZLIB);
			p->z.next_in = (Bytef *)data;
			p->z.avail_in = (uInt)len;
			continue;
		}

		size_t produced = sizeof(out) - p->z.avail_out;
		if (produced > 0 && p->on_body){
			if (p->on_body(out, produced, p->ctx) != 0)
				return fail_parser(p, TG_HTTP_ERR_ABORT);
		}

		if (rc == Z_STREAM_END){
			break;
		}
		if (rc != Z_OK && rc != Z_BUF_ERROR){
			return fail_parser(p, TG_HTTP_ERR_ZLIB);
		}
		if (produced == 0 && p->z.avail_in > 0 && rc == Z_BUF_ERROR){
			break;
		}
	}
	return TG_HTTP_OK;
}

static tg_http_status_t finish_zlib(tg_http_parser_t *p) {
	if (!p->z_initialized)
		return TG_HTTP_OK;
	uint8_t out[4096];
	p->z.next_in = Z_NULL;
	p->z.avail_in = 0;
	for (;;){
		p->z.next_out = out;
		p->z.avail_out = (uInt)sizeof(out);
		int rc = inflate(&p->z, Z_FINISH);
		size_t produced = sizeof(out) - p->z.avail_out;
		if (produced > 0 && p->on_body){
			if (p->on_body(out, produced, p->ctx) != 0)
				return fail_parser(p, TG_HTTP_ERR_ABORT);
		}
		if (rc == Z_STREAM_END || rc == Z_BUF_ERROR || produced == 0)
			break;
		if (rc != Z_OK)
			return fail_parser(p, TG_HTTP_ERR_ZLIB);
	}
	return TG_HTTP_OK;
}

static tg_http_status_t parse_header_block(tg_http_parser_t *p, size_t block_len) {
	char *buf = p->hdr_buf;
	char *end = buf + block_len;

	// Status line: HTTP/1.1 200 OK
	char *line_end = memchr(buf, '\n', block_len);
	if (!line_end)
		return fail_parser(p, TG_HTTP_ERR_SYNTAX);
	char *cr = (line_end > buf && line_end[-1] == '\r') ? line_end - 1 : line_end;
	*cr = '\0';

	if (strncmp(buf, "HTTP/", 5) != 0)
		return fail_parser(p, TG_HTTP_ERR_SYNTAX);
	char *s = buf + 5;
	if (!isdigit((unsigned char)*s))
		return fail_parser(p, TG_HTTP_ERR_SYNTAX);
	p->resp.http_major = *s - '0';
	s++;
	if (*s != '.' || !isdigit((unsigned char)s[1]))
		return fail_parser(p, TG_HTTP_ERR_SYNTAX);
	p->resp.http_minor = s[1] - '0';
	s += 2;
	while (*s == ' ')
		s++;
	if (!isdigit((unsigned char)s[0]) || !isdigit((unsigned char)s[1]) || !isdigit((unsigned char)s[2]))
		return fail_parser(p, TG_HTTP_ERR_SYNTAX);
	p->resp.status_code = (s[0] - '0') * 100 + (s[1] - '0') * 10 + (s[2] - '0');
	s += 3;
	while (*s == ' ')
		s++;
	p->resp.reason = s;
	p->resp.reason_len = strlen(s);

	// Header lines
	char *cur = line_end + 1;
	while (cur < end){
		char *nl = memchr(cur, '\n', (size_t)(end - cur));
		if (!nl)
			nl = end;
		char *le = (nl > cur && nl[-1] == '\r') ? nl - 1 : nl;
		if (le == cur)
			break; // empty line ends headers
		*le = '\0';

		char *colon = strchr(cur, ':');
		if (!colon || colon == cur)
			return fail_parser(p, TG_HTTP_ERR_SYNTAX);
		if (p->resp.header_count >= TG_HTTP_MAX_HEADERS)
			return fail_parser(p, TG_HTTP_ERR_LIMIT);

		*colon = '\0';
		char *name = cur;
		size_t name_len = (size_t)(colon - cur);
		while (name_len > 0 && (name[name_len - 1] == ' ' || name[name_len - 1] == '\t'))
			name[--name_len] = '\0';

		char *val = colon + 1;
		while (*val == ' ' || *val == '\t')
			val++;
		size_t val_len = strlen(val);
		while (val_len > 0 && (val[val_len - 1] == ' ' || val[val_len - 1] == '\t'))
			val[--val_len] = '\0';

		tg_http_header_t *h = &p->resp.headers[p->resp.header_count++];
		h->name = name;
		h->name_len = name_len;
		h->value = val;
		h->value_len = val_len;

		cur = (nl < end) ? nl + 1 : end;
	}

	// Determine framing & encoding
	int has_chunked = 0;
	int64_t content_length = -1;
	int conn_close = 0;
	int conn_keep = 0;
	tg_http_encoding_t enc = TG_HTTP_ENC_IDENTITY;

	for (size_t i = 0; i < p->resp.header_count; i++){
		const tg_http_header_t *h = &p->resp.headers[i];
		if (ascii_strcasecmp_len(h->name, h->name_len, "Transfer-Encoding") == 0){
			if (value_contains_token(h->value, h->value_len, "chunked"))
				has_chunked = 1;
		} else if (ascii_strcasecmp_len(h->name, h->name_len, "Content-Length") == 0){
			char *ep = NULL;
			long long v = strtoll(h->value, &ep, 10);
			if (ep != h->value && v >= 0)
				content_length = (int64_t)v;
		} else if (ascii_strcasecmp_len(h->name, h->name_len, "Connection") == 0){
			if (value_contains_token(h->value, h->value_len, "close"))
				conn_close = 1;
			if (value_contains_token(h->value, h->value_len, "keep-alive"))
				conn_keep = 1;
		} else if (ascii_strcasecmp_len(h->name, h->name_len, "Content-Encoding") == 0){
			if (value_contains_token(h->value, h->value_len, "gzip") ||
			    value_contains_token(h->value, h->value_len, "x-gzip"))
				enc = TG_HTTP_ENC_GZIP;
			else if (value_contains_token(h->value, h->value_len, "deflate"))
				enc = TG_HTTP_ENC_DEFLATE;
			else if (value_contains_token(h->value, h->value_len, "br"))
				enc = TG_HTTP_ENC_BROTLI;
		}
	}

	p->resp.content_length = content_length;
	p->resp.encoding = enc;
	if (p->resp.http_major > 1 || (p->resp.http_major == 1 && p->resp.http_minor >= 1))
		p->resp.keep_alive = conn_close ? 0 : 1;
	else
		p->resp.keep_alive = conn_keep ? 1 : 0;

	int code = p->resp.status_code;
	if (p->is_head || (code >= 100 && code < 200) || code == 204 || code == 304){
		p->resp.body_mode = TG_HTTP_BODY_NONE;
		p->state = PARSE_COMPLETE;
	} else if (has_chunked){
		p->resp.body_mode = TG_HTTP_BODY_CHUNKED;
		p->state = PARSE_CHUNK_SIZE;
		p->line_len = 0;
	} else if (content_length >= 0){
		p->resp.body_mode = TG_HTTP_BODY_LENGTH;
		p->body_remaining = content_length;
		p->state = (content_length == 0) ? PARSE_COMPLETE : PARSE_BODY_LENGTH;
	} else {
		p->resp.body_mode = TG_HTTP_BODY_EOF;
		p->resp.keep_alive = 0;
		p->state = PARSE_BODY_EOF;
	}

	if (p->on_headers && p->on_headers(&p->resp, p->ctx) != 0)
		return fail_parser(p, TG_HTTP_ERR_ABORT);

	return (p->state == PARSE_COMPLETE) ? TG_HTTP_DONE : TG_HTTP_OK;
}

static size_t find_header_end(const char *buf, size_t len) {
	for (size_t i = 0; i + 3 < len; i++){
		if (buf[i] == '\r' && buf[i + 1] == '\n' &&
		    buf[i + 2] == '\r' && buf[i + 3] == '\n')
			return i + 4;
	}
	for (size_t i = 0; i + 1 < len; i++){
		if (buf[i] == '\n' && buf[i + 1] == '\n')
			return i + 2;
	}
	return 0;
}

static int parse_chunk_size_line(const char *line, size_t len, uint64_t *out) {
	if (len > 0 && line[len - 1] == '\r')
		len--;
	// Strip optional chunk extensions (;ext=val)
	size_t i = 0;
	while (i < len && (line[i] == ' ' || line[i] == '\t'))
		i++;
	uint64_t val = 0;
	int digits = 0;
	while (i < len && line[i] != ';' && line[i] != ' ' && line[i] != '\t'){
		char c = line[i++];
		unsigned int d;
		if (c >= '0' && c <= '9')      d = (unsigned int)(c - '0');
		else if (c >= 'a' && c <= 'f') d = (unsigned int)(c - 'a' + 10);
		else if (c >= 'A' && c <= 'F') d = (unsigned int)(c - 'A' + 10);
		else return 0;
		if (val > (UINT64_MAX >> 4))
			return 0;
		val = (val << 4) | d;
		digits++;
	}
	if (digits == 0)
		return 0;
	*out = val;
	return 1;
}

tg_http_status_t tg_http_parser_feed(tg_http_parser_t *p,
                                     const uint8_t *data,
                                     size_t len) {
	if (!p)
		return TG_HTTP_ERR_SYNTAX;
	if (p->state == PARSE_ERROR)
		return p->error;
	if (p->state == PARSE_COMPLETE)
		return TG_HTTP_DONE;

	size_t off = 0;
	while (off < len){
		if (p->state == PARSE_HEADERS){
			size_t avail = len - off;
			size_t need = p->hdr_len + avail + 1;
			if (p->hdr_len + avail > TG_HTTP_MAX_HEADER_BYTES){
				// Only take up to max in case header ends inside this chunk.
				avail = TG_HTTP_MAX_HEADER_BYTES - p->hdr_len;
				if (avail == 0)
					return fail_parser(p, TG_HTTP_ERR_LIMIT);
				need = p->hdr_len + avail + 1;
			}
			if (need > p->hdr_cap){
				size_t ncap = p->hdr_cap ? p->hdr_cap * 2 : 4096;
				while (ncap < need)
					ncap *= 2;
				char *nb = (char *)realloc(p->hdr_buf, ncap);
				if (!nb)
					return fail_parser(p, TG_HTTP_ERR_NOMEM);
				p->hdr_buf = nb;
				p->hdr_cap = ncap;
			}
			size_t prev_len = p->hdr_len;
			memcpy(p->hdr_buf + p->hdr_len, data + off, avail);
			p->hdr_len += avail;
			p->hdr_buf[p->hdr_len] = '\0';

			size_t end_pos = find_header_end(p->hdr_buf, p->hdr_len);
			if (end_pos == 0){
				off += avail;
				if (p->hdr_len >= TG_HTTP_MAX_HEADER_BYTES)
					return fail_parser(p, TG_HTTP_ERR_LIMIT);
				continue;
			}
			size_t consumed_from_chunk = end_pos - prev_len;
			off += consumed_from_chunk;

			tg_http_status_t st = parse_header_block(p, end_pos);
			if (st != TG_HTTP_OK)
				return st;
			continue;
		}

		if (p->state == PARSE_BODY_LENGTH){
			size_t avail = len - off;
			size_t take = ((int64_t)avail > p->body_remaining)
			              ? (size_t)p->body_remaining : avail;
			tg_http_status_t st = emit_body(p, data + off, take);
			if (st != TG_HTTP_OK)
				return st;
			off += take;
			p->body_remaining -= (int64_t)take;
			if (p->body_remaining == 0){
				st = finish_zlib(p);
				if (st != TG_HTTP_OK)
					return st;
				p->state = PARSE_COMPLETE;
				return TG_HTTP_DONE;
			}
			continue;
		}

		if (p->state == PARSE_BODY_EOF){
			tg_http_status_t st = emit_body(p, data + off, len - off);
			if (st != TG_HTTP_OK)
				return st;
			off = len;
			continue;
		}

		if (p->state == PARSE_CHUNK_SIZE){
			uint8_t c = data[off++];
			if (c == '\n'){
				uint64_t sz = 0;
				if (!parse_chunk_size_line(p->line_buf, p->line_len, &sz))
					return fail_parser(p, TG_HTTP_ERR_SYNTAX);
				p->line_len = 0;
				if (sz == 0){
					p->state = PARSE_CHUNK_TRAILERS;
				} else {
					p->chunk_remaining = sz;
					p->state = PARSE_CHUNK_DATA;
				}
			} else {
				if (p->line_len + 1 >= sizeof(p->line_buf))
					return fail_parser(p, TG_HTTP_ERR_LIMIT);
				p->line_buf[p->line_len++] = (char)c;
			}
			continue;
		}

		if (p->state == PARSE_CHUNK_DATA){
			size_t avail = len - off;
			size_t take = ((uint64_t)avail > p->chunk_remaining)
			              ? (size_t)p->chunk_remaining : avail;
			tg_http_status_t st = emit_body(p, data + off, take);
			if (st != TG_HTTP_OK)
				return st;
			off += take;
			p->chunk_remaining -= take;
			if (p->chunk_remaining == 0){
				p->state = PARSE_CHUNK_DATA_CRLF;
				p->crlf_pos = 0;
			}
			continue;
		}

		if (p->state == PARSE_CHUNK_DATA_CRLF){
			uint8_t c = data[off++];
			if (c == '\r' && p->crlf_pos == 0){
				p->crlf_pos = 1;
			} else if (c == '\n'){
				p->state = PARSE_CHUNK_SIZE;
				p->line_len = 0;
			} else {
				return fail_parser(p, TG_HTTP_ERR_SYNTAX);
			}
			continue;
		}

		if (p->state == PARSE_CHUNK_TRAILERS){
			uint8_t c = data[off++];
			if (c == '\n'){
				size_t ll = p->line_len;
				if (ll > 0 && p->line_buf[ll - 1] == '\r')
					ll--;
				p->line_len = 0;
				if (ll == 0){
					tg_http_status_t st = finish_zlib(p);
					if (st != TG_HTTP_OK)
						return st;
					p->state = PARSE_COMPLETE;
					return TG_HTTP_DONE;
				}
			} else {
				if (p->line_len + 1 < sizeof(p->line_buf))
					p->line_buf[p->line_len++] = (char)c;
			}
			continue;
		}

		break;
	}

	return (p->state == PARSE_COMPLETE) ? TG_HTTP_DONE : TG_HTTP_OK;
}

tg_http_status_t tg_http_parser_eof(tg_http_parser_t *p) {
	if (!p)
		return TG_HTTP_ERR_SYNTAX;
	if (p->state == PARSE_ERROR)
		return p->error;
	if (p->state == PARSE_COMPLETE)
		return TG_HTTP_DONE;
	if (p->state == PARSE_BODY_EOF){
		tg_http_status_t st = finish_zlib(p);
		if (st != TG_HTTP_OK)
			return st;
		p->state = PARSE_COMPLETE;
		return TG_HTTP_DONE;
	}
	return fail_parser(p, TG_HTTP_ERR_SYNTAX);
}
