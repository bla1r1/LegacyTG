//
// TGWebTLSTests.m - Host tests for TGHTTPParser (chunked, redirects, gzip,
// deflate, cookies) and TGWebTLSClient / TGWebTLSProtocol (OpenSSL TLS 1.2/1.3
// certificate verification against valid, expired, wrong-host, and unknown-root
// test certificates, keep-alive pooling, POST HTTPBodyStream, and marker scoping).
//
#import "TGTestRunner.h"
#import "TGHTTPParser.h"
#import "TGWebTLSClient.h"
#import "TGWebTLSProtocol.h"
#import "TGWebPageMedia.h"
#import "TGWebCompat.h"
#import "TGCapabilities.h"
#import "TGURLSafety.h"

#include <arpa/inet.h>
#include <netinet/in.h>
#include <pthread.h>
#include <sys/socket.h>
#include <unistd.h>
#include <zlib.h>

#include <openssl/evp.h>
#include <openssl/pem.h>
#include <openssl/rsa.h>
#include <openssl/ssl.h>
#include <openssl/x509.h>
#include <openssl/x509v3.h>

#pragma mark - Parser Test Helpers

typedef struct {
	int headersCount;
	int statusCode;
	int keepAlive;
	int setCookieCount;
	NSMutableData *__unsafe_unretained body;
} tg_test_parse_ctx_t;

static int TGTestOnHeaders(const tg_http_response_t *resp, void *vctx) {
	tg_test_parse_ctx_t *c = (tg_test_parse_ctx_t *)vctx;
	c->headersCount++;
	c->statusCode = resp->status_code;
	c->keepAlive = resp->keep_alive;
	for (size_t i = 0; i < resp->header_count; i++){
		if (resp->headers[i].name_len == 10 &&
		    strncasecmp(resp->headers[i].name, "Set-Cookie", 10) == 0)
			c->setCookieCount++;
	}
	return 0;
}

static int TGTestOnBody(const uint8_t *data, size_t len, void *vctx) {
	tg_test_parse_ctx_t *c = (tg_test_parse_ctx_t *)vctx;
	[c->body appendBytes:data length:len];
	return 0;
}

static NSData *TGTestCompress(NSData *input, int windowBits) {
	z_stream zs;
	memset(&zs, 0, sizeof(zs));
	if (deflateInit2(&zs, Z_DEFAULT_COMPRESSION, Z_DEFLATED, windowBits, 8, Z_DEFAULT_STRATEGY) != Z_OK)
		return nil;
	NSMutableData *out = [NSMutableData dataWithLength:input.length + 128];
	zs.next_in = (Bytef *)input.bytes;
	zs.avail_in = (uInt)input.length;
	int rc;
	do {
		if (zs.total_out >= out.length)
			[out increaseLengthBy:256];
		zs.next_out = (Bytef *)out.mutableBytes + zs.total_out;
		zs.avail_out = (uInt)(out.length - zs.total_out);
		rc = deflate(&zs, Z_FINISH);
	} while (rc == Z_OK);
	deflateEnd(&zs);
	if (rc != Z_STREAM_END)
		return nil;
	out.length = zs.total_out;
	return out;
}

#pragma mark - Dynamic X.509 Cert Generation

static EVP_PKEY *TGTestMakeECKey(void) {
	EVP_PKEY_CTX *kctx = EVP_PKEY_CTX_new_id(EVP_PKEY_EC, NULL);
	EVP_PKEY *key = NULL;
	if (!kctx) return NULL;
	if (EVP_PKEY_keygen_init(kctx) > 0 &&
	    EVP_PKEY_CTX_set_ec_paramgen_curve_nid(kctx, NID_X9_62_prime256v1) > 0){
		EVP_PKEY_keygen(kctx, &key);
	}
	EVP_PKEY_CTX_free(kctx);
	return key;
}

static void TGTestAddExt(X509 *cert, X509 *issuer, int nid, const char *val) {
	X509V3_CTX ctx;
	X509V3_set_ctx_nodb(&ctx);
	X509V3_set_ctx(&ctx, issuer, cert, NULL, NULL, 0);
	X509_EXTENSION *ext = X509V3_EXT_conf_nid(NULL, &ctx, nid, val);
	if (ext){
		X509_add_ext(cert, ext, -1);
		X509_EXTENSION_free(ext);
	}
}

static X509 *TGTestMakeCA(EVP_PKEY *key, const char *cn) {
	X509 *cert = X509_new();
	X509_set_version(cert, 2);
	ASN1_INTEGER_set(X509_get_serialNumber(cert), 1);
	X509_gmtime_adj(X509_get_notBefore(cert), -3600);
	X509_gmtime_adj(X509_get_notAfter(cert), 86400 * 30);
	X509_NAME *name = X509_get_subject_name(cert);
	X509_NAME_add_entry_by_txt(name, "CN", MBSTRING_ASC, (const unsigned char *)cn, -1, -1, 0);
	X509_set_issuer_name(cert, name);
	X509_set_pubkey(cert, key);
	TGTestAddExt(cert, cert, NID_basic_constraints, "critical,CA:TRUE");
	TGTestAddExt(cert, cert, NID_key_usage, "critical,keyCertSign,cRLSign");
	X509_sign(cert, key, EVP_sha256());
	return cert;
}

static X509 *TGTestMakeLeaf(EVP_PKEY *leafKey, X509 *caCert, EVP_PKEY *caKey,
                            const char *cn, const char *san,
                            long notBeforeOff, long notAfterOff) {
	X509 *cert = X509_new();
	X509_set_version(cert, 2);
	ASN1_INTEGER_set(X509_get_serialNumber(cert), 42);
	X509_gmtime_adj(X509_get_notBefore(cert), notBeforeOff);
	X509_gmtime_adj(X509_get_notAfter(cert), notAfterOff);
	X509_NAME *name = X509_get_subject_name(cert);
	X509_NAME_add_entry_by_txt(name, "CN", MBSTRING_ASC, (const unsigned char *)cn, -1, -1, 0);
	X509_set_issuer_name(cert, X509_get_subject_name(caCert));
	X509_set_pubkey(cert, leafKey);
	TGTestAddExt(cert, caCert, NID_basic_constraints, "CA:FALSE");
	if (san)
		TGTestAddExt(cert, caCert, NID_subject_alt_name, san);
	X509_sign(cert, caKey, EVP_sha256());
	return cert;
}

static NSString *TGTestWriteCertPEM(X509 *cert, NSString *filename) {
	NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:filename];
	FILE *f = fopen(path.fileSystemRepresentation, "wb");
	if (!f) return nil;
	PEM_write_X509(f, cert);
	fclose(f);
	return path;
}

#pragma mark - Minimal Local Test Server (HTTP & HTTPS)

typedef struct {
	int listenFd;
	uint16_t port;
	SSL_CTX *sslCtx; // NULL for plain HTTP
	int maxConns;
	int mode; // 0 = TLS gzip+chunked keep-alive, 1 = redirect+cookies, 2 = redirect loop, 3 = POST echo
	pthread_t thread;
} tg_test_server_t;

static int TGTestServerReadRequest(int fd, SSL *ssl, char *buf, size_t cap) {
	size_t total = 0;
	while (total + 1 < cap){
		int n = ssl ? SSL_read(ssl, buf + total, (int)(cap - 1 - total))
		            : (int)recv(fd, buf + total, cap - 1 - total, 0);
		if (n <= 0)
			return (int)total;
		total += (size_t)n;
		buf[total] = '\0';
		char *hdrEnd = strstr(buf, "\r\n\r\n");
		if (hdrEnd){
			// Check if Content-Length requires reading body bytes too.
			char *cl = strcasestr(buf, "Content-Length:");
			if (cl && cl < hdrEnd){
				long bodyLen = strtol(cl + 15, NULL, 10);
				size_t hdrBytes = (size_t)((hdrEnd + 4) - buf);
				if (total >= hdrBytes + (size_t)bodyLen)
					return (int)total;
			} else {
				return (int)total;
			}
		}
	}
	return (int)total;
}

static void TGTestServerWrite(int fd, SSL *ssl, const void *data, size_t len) {
	size_t sent = 0;
	while (sent < len){
		int n = ssl ? SSL_write(ssl, (const uint8_t *)data + sent, (int)(len - sent))
		            : (int)send(fd, (const uint8_t *)data + sent, len - sent, 0);
		if (n <= 0)
			break;
		sent += (size_t)n;
	}
}

static void *TGTestServerThread(void *arg) {
	tg_test_server_t *srv = (tg_test_server_t *)arg;
	for (int handled = 0; handled < srv->maxConns; handled++){
		struct sockaddr_in cli;
		socklen_t clilen = sizeof(cli);
		int cfd = accept(srv->listenFd, (struct sockaddr *)&cli, &clilen);
		if (cfd < 0)
			break;
		SSL *ssl = NULL;
		if (srv->sslCtx){
			ssl = SSL_new(srv->sslCtx);
			SSL_set_fd(ssl, cfd);
			if (SSL_accept(ssl) != 1){
				SSL_free(ssl);
				close(cfd);
				continue;
			}
		}

		// Handle up to 2 keep-alive requests on one connection.
		for (int reqIdx = 0; reqIdx < 2; reqIdx++){
			char reqBuf[8192];
			int rlen = TGTestServerReadRequest(cfd, ssl, reqBuf, sizeof(reqBuf));
			if (rlen <= 0)
				break;

			if (srv->mode == 0){
				NSData *plain = [@"Hello over OpenSSL TLS 1.2/1.3!" dataUsingEncoding:NSUTF8StringEncoding];
				NSData *gz = TGTestCompress(plain, 16 + MAX_WBITS);
				NSMutableData *resp = [NSMutableData data];
				NSString *hdr = @"HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Encoding: gzip\r\nTransfer-Encoding: chunked\r\nConnection: keep-alive\r\n\r\n";
				[resp appendData:[hdr dataUsingEncoding:NSUTF8StringEncoding]];
				NSString *sz = [NSString stringWithFormat:@"%lx\r\n", (unsigned long)gz.length];
				[resp appendData:[sz dataUsingEncoding:NSUTF8StringEncoding]];
				[resp appendData:gz];
				[resp appendBytes:"\r\n0\r\n\r\n" length:7];
				TGTestServerWrite(cfd, ssl, resp.bytes, resp.length);
			} else if (srv->mode == 1){
				if (strstr(reqBuf, "GET /step0 ")){
					const char *r = "HTTP/1.1 302 Found\r\nLocation: /step1\r\nSet-Cookie: sid=abc123; Path=/\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
					TGTestServerWrite(cfd, ssl, r, strlen(r));
				} else if (strstr(reqBuf, "GET /step1 ")){
					const char *r = "HTTP/1.1 301 Moved Permanently\r\nLocation: /final\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
					TGTestServerWrite(cfd, ssl, r, strlen(r));
				} else {
					const char *hasCookie = strstr(reqBuf, "sid=abc123") ? "COOKIE_OK" : "NO_COOKIE";
					char r[256];
					snprintf(r, sizeof(r), "HTTP/1.1 200 OK\r\nContent-Length: %zu\r\nConnection: close\r\n\r\n%s",
					         strlen(hasCookie), hasCookie);
					TGTestServerWrite(cfd, ssl, r, strlen(r));
				}
				break;
			} else if (srv->mode == 2){
				const char *r = "HTTP/1.1 302 Found\r\nLocation: /loop\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
				TGTestServerWrite(cfd, ssl, r, strlen(r));
				break;
			} else if (srv->mode == 4){      // a picture without a name, or a web page
				BOOL page = strstr(reqBuf, "GET /page ") != NULL;
				const char *body = page ? "<html>not a picture</html>" : "\x89PNG\r\n\x1a\n-sixteen-more-bytes";
				char hdr[128];
				snprintf(hdr, sizeof(hdr), "HTTP/1.1 200 OK\r\nContent-Length: %zu\r\nConnection: close\r\n\r\n",
				         strlen(body));
				TGTestServerWrite(cfd, ssl, hdr, strlen(hdr));
				TGTestServerWrite(cfd, ssl, body, strlen(body));
				break;
			} else if (srv->mode == 3){
				char *body = strstr(reqBuf, "\r\n\r\n");
				const char *echo = body ? body + 4 : "";
				char hdr[256];
				snprintf(hdr, sizeof(hdr), "HTTP/1.1 200 OK\r\nContent-Length: %zu\r\nConnection: close\r\n\r\n",
				         strlen(echo));
				TGTestServerWrite(cfd, ssl, hdr, strlen(hdr));
				TGTestServerWrite(cfd, ssl, echo, strlen(echo));
				break;
			}
		}

		if (ssl){
			SSL_shutdown(ssl);
			SSL_free(ssl);
		}
		close(cfd);
	}
	return NULL;
}

static tg_test_server_t *TGTestServerStart(SSL_CTX *sslCtx, int mode, int maxConns) {
	int fd = socket(AF_INET, SOCK_STREAM, 0);
	int one = 1;
	setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
	struct sockaddr_in addr;
	memset(&addr, 0, sizeof(addr));
	addr.sin_family = AF_INET;
	addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	addr.sin_port = 0;
	if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0 || listen(fd, 8) != 0){
		close(fd);
		return NULL;
	}
	socklen_t alen = sizeof(addr);
	getsockname(fd, (struct sockaddr *)&addr, &alen);

	tg_test_server_t *srv = (tg_test_server_t *)calloc(1, sizeof(*srv));
	srv->listenFd = fd;
	srv->port = ntohs(addr.sin_port);
	srv->sslCtx = sslCtx;
	srv->mode = mode;
	srv->maxConns = maxConns;
	pthread_create(&srv->thread, NULL, TGTestServerThread, srv);
	return srv;
}

static void TGTestServerStop(tg_test_server_t *srv) {
	if (!srv) return;
	shutdown(srv->listenFd, SHUT_RDWR);
	close(srv->listenFd);
	pthread_join(srv->thread, NULL);
	free(srv);
}

#pragma mark - Test Suite

@interface TGTestProtocolClient : NSObject <NSURLProtocolClient>
@property (nonatomic, strong) NSThread *home;
@property (nonatomic, strong) NSMutableData *body;
@property (atomic, assign) int calls;
@property (atomic, assign) int away;
@property (atomic, assign) BOOL finished;
@end

@implementation TGTestProtocolClient
- (void)heard {
	self.calls++;
	if ([NSThread currentThread] != self.home)
		self.away++;
}
- (void)URLProtocol:(NSURLProtocol *)protocol wasRedirectedToRequest:(NSURLRequest *)request
		redirectResponse:(NSURLResponse *)response { [self heard]; }
- (void)URLProtocol:(NSURLProtocol *)protocol cachedResponseIsValid:(NSCachedURLResponse *)response { [self heard]; }
- (void)URLProtocol:(NSURLProtocol *)protocol didReceiveResponse:(NSURLResponse *)response
		cacheStoragePolicy:(NSURLCacheStoragePolicy)policy { [self heard]; }
- (void)URLProtocol:(NSURLProtocol *)protocol didLoadData:(NSData *)data {
	[self heard];
	if (!self.body)
		self.body = [NSMutableData data];
	[self.body appendData:data];
}
- (void)URLProtocolDidFinishLoading:(NSURLProtocol *)protocol { [self heard]; self.finished = YES; }
- (void)URLProtocol:(NSURLProtocol *)protocol didFailWithError:(NSError *)error { [self heard]; self.finished = YES; }
- (void)URLProtocol:(NSURLProtocol *)protocol
		didReceiveAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge { [self heard]; }
- (void)URLProtocol:(NSURLProtocol *)protocol
		didCancelAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge { [self heard]; }
@end

@interface TGWebTLSTests : XCTestCase
@end

@implementation TGWebTLSTests

- (void)testHTTPParserContentLengthByteByByte {
	const char *raw = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: 11\r\n\r\nhello world";
	NSMutableData *body = [NSMutableData data];
	tg_test_parse_ctx_t ctx = {0, 0, 0, 0, body};
	tg_http_parser_t *p = tg_http_parser_new(0, TGTestOnHeaders, TGTestOnBody, &ctx);

	tg_http_status_t st = TG_HTTP_OK;
	size_t n = strlen(raw);
	for (size_t i = 0; i < n; i++){
		st = tg_http_parser_feed(p, (const uint8_t *)(raw + i), 1);
	}
	XCTAssertEqual(st, TG_HTTP_DONE);
	XCTAssertEqual(ctx.headersCount, 1);
	XCTAssertEqual(ctx.statusCode, 200);
	XCTAssertEqual(ctx.keepAlive, 1);
	NSString *s = [[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding];
	XCTAssertEqualObjects(s, @"hello world");
	tg_http_parser_free(p);
}

- (void)testHTTPParserChunkedWithExtensionsAndTrailers {
	const char *raw =
		"HTTP/1.1 200 OK\r\n"
		"Transfer-Encoding: chunked\r\n"
		"\r\n"
		"5;ext=val\r\nHello\r\n"
		"7\r\n, World\r\n"
		"1\r\n!\r\n"
		"0\r\n"
		"X-Trailer: done\r\n"
		"\r\n";
	NSMutableData *body = [NSMutableData data];
	tg_test_parse_ctx_t ctx = {0, 0, 0, 0, body};
	tg_http_parser_t *p = tg_http_parser_new(0, TGTestOnHeaders, TGTestOnBody, &ctx);

	size_t len = strlen(raw);
	tg_http_status_t st = TG_HTTP_OK;
	for (size_t off = 0; off < len; off += 3){
		size_t take = (len - off < 3) ? (len - off) : 3;
		st = tg_http_parser_feed(p, (const uint8_t *)(raw + off), take);
	}
	XCTAssertEqual(st, TG_HTTP_DONE);
	NSString *s = [[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding];
	XCTAssertEqualObjects(s, @"Hello, World!");
	tg_http_parser_free(p);
}

- (void)testHTTPParserGzipAndDeflate {
	NSString *expected = @"The quick brown fox jumps over the lazy dog. 0123456789 repeated repeated repeated.";
	NSData *plain = [expected dataUsingEncoding:NSUTF8StringEncoding];

	// Test gzip + chunked
	NSData *gz = TGTestCompress(plain, 16 + MAX_WBITS);
	XCTAssertNotNil(gz);
	NSMutableData *wire = [NSMutableData data];
	[wire appendData:[@"HTTP/1.1 200 OK\r\nContent-Encoding: gzip\r\nTransfer-Encoding: chunked\r\n\r\n"
	                  dataUsingEncoding:NSUTF8StringEncoding]];
	[wire appendData:[[NSString stringWithFormat:@"%lx\r\n", (unsigned long)gz.length] dataUsingEncoding:NSUTF8StringEncoding]];
	[wire appendData:gz];
	[wire appendBytes:"\r\n0\r\n\r\n" length:7];

	NSMutableData *out1 = [NSMutableData data];
	tg_test_parse_ctx_t ctx1 = {0, 0, 0, 0, out1};
	tg_http_parser_t *p1 = tg_http_parser_new(0, TGTestOnHeaders, TGTestOnBody, &ctx1);
	tg_http_status_t st1 = TG_HTTP_OK;
	for (size_t off = 0; off < wire.length; off += 7){
		size_t take = (wire.length - off < 7) ? (wire.length - off) : 7;
		st1 = tg_http_parser_feed(p1, (const uint8_t *)wire.bytes + off, take);
	}
	XCTAssertEqual(st1, TG_HTTP_DONE);
	XCTAssertEqualObjects([[NSString alloc] initWithData:out1 encoding:NSUTF8StringEncoding], expected);
	tg_http_parser_free(p1);

	// Test raw deflate fallback (-MAX_WBITS)
	NSData *rawDef = TGTestCompress(plain, -MAX_WBITS);
	XCTAssertNotNil(rawDef);
	NSMutableData *wire2 = [NSMutableData data];
	[wire2 appendData:[[NSString stringWithFormat:@"HTTP/1.1 200 OK\r\nContent-Encoding: deflate\r\nContent-Length: %lu\r\n\r\n",
	                    (unsigned long)rawDef.length] dataUsingEncoding:NSUTF8StringEncoding]];
	[wire2 appendData:rawDef];

	NSMutableData *out2 = [NSMutableData data];
	tg_test_parse_ctx_t ctx2 = {0, 0, 0, 0, out2};
	tg_http_parser_t *p2 = tg_http_parser_new(0, TGTestOnHeaders, TGTestOnBody, &ctx2);
	tg_http_status_t st2 = tg_http_parser_feed(p2, (const uint8_t *)wire2.bytes, wire2.length);
	XCTAssertEqual(st2, TG_HTTP_DONE);
	XCTAssertEqualObjects([[NSString alloc] initWithData:out2 encoding:NSUTF8StringEncoding], expected);
	tg_http_parser_free(p2);
}

- (void)testHTTPParserMultipleSetCookieAndRedirectHelpers {
	const char *raw =
		"HTTP/1.1 302 Found\r\n"
		"Location: /next/page?x=1\r\n"
		"Set-Cookie: a=1; Expires=Wed, 21 Oct 2027 07:28:00 GMT; Path=/\r\n"
		"Set-Cookie: b=2; Path=/\r\n"
		"Content-Length: 0\r\n"
		"\r\n";
	NSMutableData *body = [NSMutableData data];
	tg_test_parse_ctx_t ctx = {0, 0, 0, 0, body};
	tg_http_parser_t *p = tg_http_parser_new(0, TGTestOnHeaders, TGTestOnBody, &ctx);
	tg_http_status_t st = tg_http_parser_feed(p, (const uint8_t *)raw, strlen(raw));
	XCTAssertEqual(st, TG_HTTP_DONE);
	XCTAssertEqual(ctx.setCookieCount, 2);
	XCTAssertEqual(tg_http_response_is_redirect(tg_http_parser_response(p)), 1);
	tg_http_parser_free(p);

	// POST -> GET on 302, cross-origin strips Authorization
	NSMutableURLRequest *postReq = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://a.example/submit"]];
	postReq.HTTPMethod = @"POST";
	postReq.HTTPBody = [@"k=v" dataUsingEncoding:NSUTF8StringEncoding];
	[postReq setValue:@"Bearer secret" forHTTPHeaderField:@"Authorization"];
	[postReq setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];

	NSMutableURLRequest *redir = [TGWebTLSClient redirectRequestForRequest:postReq
	                                                            statusCode:302
	                                                              location:@"https://b.example/done"];
	XCTAssertEqualObjects(redir.URL.absoluteString, @"https://b.example/done");
	XCTAssertEqualObjects(redir.HTTPMethod, @"GET");
	XCTAssertNil(redir.HTTPBody);
	XCTAssertNil([redir valueForHTTPHeaderField:@"Authorization"]);
	XCTAssertNil([redir valueForHTTPHeaderField:@"Content-Type"]);

	// 307 preserves POST + body
	NSMutableURLRequest *redir307 = [TGWebTLSClient redirectRequestForRequest:postReq
	                                                               statusCode:307
	                                                                 location:@"/retry"];
	XCTAssertEqualObjects(redir307.URL.absoluteString, @"https://a.example/retry");
	XCTAssertEqualObjects(redir307.HTTPMethod, @"POST");
	XCTAssertNotNil(redir307.HTTPBody);
}

- (void)testTLSCertValidExpiredWrongHostAndUnknownRoot {
	EVP_PKEY *caKey = TGTestMakeECKey();
	X509 *caCert = TGTestMakeCA(caKey, "LegacyTG Test Root CA");
	NSString *caPath = TGTestWriteCertPEM(caCert, @"tg_test_ca.pem");
	XCTAssertNotNil(caPath);

	EVP_PKEY *otherCaKey = TGTestMakeECKey();
	X509 *otherCaCert = TGTestMakeCA(otherCaKey, "Untrusted Rogue CA");

	EVP_PKEY *leafKey = TGTestMakeECKey();

	// 1) Valid leaf cert for IP:127.0.0.1 -> MUST SUCCEED (+ pool reuse on 2nd request)
	X509 *validLeaf = TGTestMakeLeaf(leafKey, caCert, caKey, "127.0.0.1", "IP:127.0.0.1", -3600, 86400);
	SSL_CTX *validCtx = SSL_CTX_new(TLS_server_method());
	SSL_CTX_use_certificate(validCtx, validLeaf);
	SSL_CTX_use_PrivateKey(validCtx, leafKey);

	[TGWebTLSClient setCustomCAPath:caPath];
	tg_test_server_t *srvValid = TGTestServerStart(validCtx, 0, 1);
	XCTAssertTrue(srvValid != NULL);

	NSURL *validURL = [NSURL URLWithString:[NSString stringWithFormat:@"https://127.0.0.1:%u/", srvValid->port]];
	NSMutableData *recv1 = [NSMutableData data];
	TGWebTLSMetrics m1;
	memset(&m1, 0, sizeof(m1));
	NSError *err1 = [TGWebTLSClient executeRequest:[NSURLRequest requestWithURL:validURL]
	                               followRedirects:YES
	                                  maxRedirects:10
	                                 cookieStorage:nil
	                                    cancelFlag:NULL
	                                    onResponse:^BOOL(NSHTTPURLResponse *r, NSURLRequest *rd){
		XCTAssertEqual(r.statusCode, 200);
		return YES;
	} onData:^BOOL(const uint8_t *b, size_t l){
		[recv1 appendBytes:b length:l];
		return YES;
	} metrics:&m1];
	XCTAssertNil(err1);
	XCTAssertEqualObjects([[NSString alloc] initWithData:recv1 encoding:NSUTF8StringEncoding],
	                      @"Hello over OpenSSL TLS 1.2/1.3!");

	// 2nd request should reuse the pooled keep-alive connection!
	NSMutableData *recv2 = [NSMutableData data];
	TGWebTLSMetrics m2;
	memset(&m2, 0, sizeof(m2));
	NSError *err2 = [TGWebTLSClient executeRequest:[NSURLRequest requestWithURL:validURL]
	                               followRedirects:YES
	                                  maxRedirects:10
	                                 cookieStorage:nil
	                                    cancelFlag:NULL
	                                    onResponse:nil
	                                        onData:^BOOL(const uint8_t *b, size_t l){
		[recv2 appendBytes:b length:l];
		return YES;
	} metrics:&m2];
	XCTAssertNil(err2);
	XCTAssertTrue(m2.reusedConnection);
	XCTAssertEqualObjects([[NSString alloc] initWithData:recv2 encoding:NSUTF8StringEncoding],
	                      @"Hello over OpenSSL TLS 1.2/1.3!");
	TGTestServerStop(srvValid);
	SSL_CTX_free(validCtx);
	X509_free(validLeaf);

	// 2) Expired leaf cert -> MUST FAIL
	X509 *expiredLeaf = TGTestMakeLeaf(leafKey, caCert, caKey, "127.0.0.1", "IP:127.0.0.1", -172800, -86400);
	SSL_CTX *expCtx = SSL_CTX_new(TLS_server_method());
	SSL_CTX_use_certificate(expCtx, expiredLeaf);
	SSL_CTX_use_PrivateKey(expCtx, leafKey);
	tg_test_server_t *srvExp = TGTestServerStart(expCtx, 0, 1);
	NSURL *expURL = [NSURL URLWithString:[NSString stringWithFormat:@"https://127.0.0.1:%u/", srvExp->port]];
	NSError *errExp = [TGWebTLSClient executeRequest:[NSURLRequest requestWithURL:expURL]
	                                 followRedirects:NO maxRedirects:0 cookieStorage:nil
	                                      cancelFlag:NULL onResponse:nil onData:nil metrics:NULL];
	XCTAssertNotNil(errExp);
	XCTAssertEqual(errExp.code, NSURLErrorServerCertificateHasBadDate);
	TGTestServerStop(srvExp);
	SSL_CTX_free(expCtx);
	X509_free(expiredLeaf);

	// 3) Wrong host cert (SAN DNS:wrong.example.com, connecting to 127.0.0.1) -> MUST FAIL
	X509 *wrongHostLeaf = TGTestMakeLeaf(leafKey, caCert, caKey, "wrong.example.com", "DNS:wrong.example.com", -3600, 86400);
	SSL_CTX *whCtx = SSL_CTX_new(TLS_server_method());
	SSL_CTX_use_certificate(whCtx, wrongHostLeaf);
	SSL_CTX_use_PrivateKey(whCtx, leafKey);
	tg_test_server_t *srvWh = TGTestServerStart(whCtx, 0, 1);
	NSURL *whURL = [NSURL URLWithString:[NSString stringWithFormat:@"https://127.0.0.1:%u/", srvWh->port]];
	NSError *errWh = [TGWebTLSClient executeRequest:[NSURLRequest requestWithURL:whURL]
	                                followRedirects:NO maxRedirects:0 cookieStorage:nil
	                                     cancelFlag:NULL onResponse:nil onData:nil metrics:NULL];
	XCTAssertNotNil(errWh);
	XCTAssertEqual(errWh.code, NSURLErrorServerCertificateUntrusted);
	TGTestServerStop(srvWh);
	SSL_CTX_free(whCtx);
	X509_free(wrongHostLeaf);

	// 4) Unknown root CA -> MUST FAIL
	X509 *rogueLeaf = TGTestMakeLeaf(leafKey, otherCaCert, otherCaKey, "127.0.0.1", "IP:127.0.0.1", -3600, 86400);
	SSL_CTX *rogueCtx = SSL_CTX_new(TLS_server_method());
	SSL_CTX_use_certificate(rogueCtx, rogueLeaf);
	SSL_CTX_use_PrivateKey(rogueCtx, leafKey);
	tg_test_server_t *srvRogue = TGTestServerStart(rogueCtx, 0, 1);
	NSURL *rogueURL = [NSURL URLWithString:[NSString stringWithFormat:@"https://127.0.0.1:%u/", srvRogue->port]];
	NSError *errRogue = [TGWebTLSClient executeRequest:[NSURLRequest requestWithURL:rogueURL]
	                                   followRedirects:NO maxRedirects:0 cookieStorage:nil
	                                        cancelFlag:NULL onResponse:nil onData:nil metrics:NULL];
	XCTAssertNotNil(errRogue);
	XCTAssertEqual(errRogue.code, NSURLErrorServerCertificateHasUnknownRoot);
	TGTestServerStop(srvRogue);
	SSL_CTX_free(rogueCtx);
	X509_free(rogueLeaf);

	// Cleanup
	[TGWebTLSClient setCustomCAPath:nil];
	[[NSFileManager defaultManager] removeItemAtPath:caPath error:nil];
	X509_free(caCert);
	X509_free(otherCaCert);
	EVP_PKEY_free(caKey);
	EVP_PKEY_free(otherCaKey);
	EVP_PKEY_free(leafKey);
}

- (void)testHTTPRedirectsCookiesAndLoopLimit {
	// 1) 2 redirects + Set-Cookie carried to final hop
	tg_test_server_t *srv = TGTestServerStart(NULL, 1, 3);
	XCTAssertTrue(srv != NULL);
	NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"http://127.0.0.1:%u/step0", srv->port]];
	NSMutableData *body = [NSMutableData data];
	NSError *err = [TGWebTLSClient executeRequest:[NSURLRequest requestWithURL:u]
	                              followRedirects:YES
	                                 maxRedirects:10
	                                cookieStorage:[NSHTTPCookieStorage sharedHTTPCookieStorage]
	                                   cancelFlag:NULL
	                                   onResponse:nil
	                                       onData:^BOOL(const uint8_t *b, size_t l){
		[body appendBytes:b length:l];
		return YES;
	} metrics:NULL];
	XCTAssertNil(err);
	XCTAssertEqualObjects([[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding], @"COOKIE_OK");
	TGTestServerStop(srv);

	// 2) Infinite redirect loop capped at 10
	tg_test_server_t *loopSrv = TGTestServerStart(NULL, 2, 12);
	NSURL *loopURL = [NSURL URLWithString:[NSString stringWithFormat:@"http://127.0.0.1:%u/loop", loopSrv->port]];
	NSError *loopErr = [TGWebTLSClient executeRequest:[NSURLRequest requestWithURL:loopURL]
	                                  followRedirects:YES
	                                     maxRedirects:10
	                                    cookieStorage:nil
	                                       cancelFlag:NULL
	                                       onResponse:nil
	                                           onData:nil
	                                          metrics:NULL];
	XCTAssertNotNil(loopErr);
	XCTAssertEqual(loopErr.code, NSURLErrorHTTPTooManyRedirects);
	TGTestServerStop(loopSrv);
}

- (void)testHTTPPostWithBodyStream {
	tg_test_server_t *srv = TGTestServerStart(NULL, 3, 1);
	XCTAssertTrue(srv != NULL);
	NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"http://127.0.0.1:%u/echo", srv->port]];
	NSData *payload = [@"streamed=1&card=4242" dataUsingEncoding:NSUTF8StringEncoding];
	NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u];
	req.HTTPMethod = @"POST";
	req.HTTPBodyStream = [NSInputStream inputStreamWithData:payload];
	[req setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];

	NSMutableData *resp = [NSMutableData data];
	NSError *err = [TGWebTLSClient executeRequest:req
	                              followRedirects:NO
	                                 maxRedirects:0
	                                cookieStorage:nil
	                                   cancelFlag:NULL
	                                   onResponse:nil
	                                       onData:^BOOL(const uint8_t *b, size_t l){
		[resp appendBytes:b length:l];
		return YES;
	} metrics:NULL];
	XCTAssertNil(err);
	XCTAssertEqualObjects([[NSString alloc] initWithData:resp encoding:NSUTF8StringEncoding],
	                      @"streamed=1&card=4242");
	TGTestServerStop(srv);
}

- (void)testProtocolMarkerScoping {
	[TGWebTLSProtocol unregisterForTesting];
	NSURL *pageURL = [NSURL URLWithString:@"https://example.org/page"];
	NSURL *subURL = [NSURL URLWithString:@"https://cdn.example.org/style.css"];

	// Unmarked request is NOT intercepted
	NSURLRequest *plain = [NSURLRequest requestWithURL:pageURL];
	XCTAssertFalse([TGWebTLSProtocol canInitWithRequest:plain]);

	// Marked request IS intercepted
	NSMutableURLRequest *marked = [NSMutableURLRequest requestWithURL:pageURL];
	[TGWebTLSProtocol markRequest:marked];
	XCTAssertTrue([TGWebTLSProtocol canInitWithRequest:marked]);

	// Subresource with matching mainDocumentURL is intercepted during active session
	[TGWebTLSProtocol beginWebViewSession];
	NSMutableURLRequest *sub = [NSMutableURLRequest requestWithURL:subURL];
	sub.mainDocumentURL = pageURL;
	XCTAssertTrue([TGWebTLSProtocol canInitWithRequest:sub]);

	// Unrelated request with different mainDocumentURL is NOT intercepted
	NSMutableURLRequest *other = [NSMutableURLRequest requestWithURL:subURL];
	other.mainDocumentURL = [NSURL URLWithString:@"https://unrelated.org/"];
	XCTAssertFalse([TGWebTLSProtocol canInitWithRequest:other]);

	// After session ends, subresource is no longer intercepted
	[TGWebTLSProtocol endWebViewSession];
	XCTAssertFalse([TGWebTLSProtocol canInitWithRequest:sub]);
}

- (void)testWebCompatCSSVariablesLayersFlexGridAndRgb {
	const char *css =
		"@layer base, components;"
		"@layer base {"
		"  :root { --fg: #222; --bg: #fff; --pad: 16px; }"
		"  @media (prefers-color-scheme: dark) { :root { --bg: #000; } }"
		"  .box {"
		"    color: var(--fg);"
		"    background: var(--bg);"
		"    border-color: var(--missing, #999);"
		"    font-size: clamp(12px, var(--pad), 24px);"
		"    box-shadow: 0 2px rgb(10 20 30 / 50%);"
		"    inset: 0;"
		"    display: flex;"
		"    justify-content: center;"
		"  }"
		"  .grid { display: grid; }"
		"}";
	size_t outLen = 0;
	char *out = tg_web_rewrite_css(css, strlen(css), &outLen);
	XCTAssertTrue(out != NULL);
	NSString *s = [[NSString alloc] initWithBytes:out length:outLen encoding:NSUTF8StringEncoding];
	free(out);

	XCTAssertTrue([s rangeOfString:@"@layer"].location == NSNotFound);
	XCTAssertTrue([s rangeOfString:@"color:#222;"].location != NSNotFound);
	XCTAssertTrue([s rangeOfString:@"background:#fff;"].location != NSNotFound);
	XCTAssertTrue([s rangeOfString:@"border-color:#999;"].location != NSNotFound);
	XCTAssertTrue([s rangeOfString:@"font-size:16px;"].location != NSNotFound);
	XCTAssertTrue([s rangeOfString:@"rgba(10,20,30,0.5)"].location != NSNotFound);
	XCTAssertTrue([s rangeOfString:@"top:0;right:0;bottom:0;left:0;"].location != NSNotFound);
	XCTAssertTrue([s rangeOfString:@"display:-webkit-flex;display:flex;"].location != NSNotFound);
	XCTAssertTrue([s rangeOfString:@"-webkit-justify-content:center;justify-content:center;"].location != NSNotFound);
	XCTAssertTrue([s rangeOfString:@"-webkit-flex-wrap:wrap;"].location != NSNotFound);
}

- (void)testWebCompatHTMLPolyfillInjectionAndSRIStrip {
	const char *html =
		"<!doctype html><html><head>"
		"<link rel=\"stylesheet\" href=\"/a.css\" integrity=\"sha384-abc\">"
		"<style>:root{--c:red}p{color:var(--c)}</style>"
		"<script src=\"/app.js\" integrity=\"sha384-xyz\"></script>"
		"<script>const x = n => n + 1;</script>"
		"</head><body>hi</body></html>";
	size_t outLen = 0;
	char *out = tg_web_rewrite_html(html, strlen(html), &outLen);
	XCTAssertTrue(out != NULL);
	NSString *s = [[NSString alloc] initWithBytes:out length:outLen encoding:NSUTF8StringEncoding];
	free(out);

	XCTAssertTrue([s rangeOfString:@"data-tgcompat=\"1\""].location != NSNotFound);
	XCTAssertTrue([s rangeOfString:@"Promise"].location != NSNotFound);
	XCTAssertTrue([s rangeOfString:@"integrity="].location == NSNotFound);
	XCTAssertTrue([s rangeOfString:@"color:red;"].location != NSNotFound);
	XCTAssertTrue([s rangeOfString:@"var x=function(n){return ((n+1));}"].location != NSNotFound);
}

- (void)testWebCompatJSDownlevelerPreservesStringsAndRegex {
	const char *js =
		"const limit = 1_000;\n"
		"let dbl = x => x * 2;\n"
		"const greet = (a, b,) => { return `Hi ${a}!`; };\n"
		"var s = \"const keep => `literal`\";\n"
		"var r = /a\\/b/g;\n"
		"var p = obj.const;\n";
	size_t outLen = 0;
	char *out = tg_web_rewrite_js(js, strlen(js), &outLen);
	XCTAssertTrue(out != NULL);
	NSString *s = [[NSString alloc] initWithBytes:out length:outLen encoding:NSUTF8StringEncoding];
	free(out);

	XCTAssertTrue([s rangeOfString:@"var limit=1000;"].location != NSNotFound);
	XCTAssertTrue([s rangeOfString:@"var dbl=function(x){return ((x*2));}"].location != NSNotFound);
	XCTAssertTrue([s rangeOfString:@"var greet=function(a,b){return (\"Hi \"+(a)+\"!\");}"].location != NSNotFound);
	XCTAssertTrue([s rangeOfString:@"\"const keep => `literal`\""].location != NSNotFound);
	XCTAssertTrue([s rangeOfString:@"/a\\/b/g"].location != NSNotFound);
	XCTAssertTrue([s rangeOfString:@"obj.const"].location != NSNotFound);
}

- (void)testWebCompatCSSWhereIsLogicalAndHsl {
	const char *css =
		":where(svg) { inline-size: 16px; block-size: 16px; }"
		":is(.btn) { padding-inline: 8px 12px; margin-block: 4px; color: hsl(210 50% 40% / 80%); }";
	size_t outLen = 0;
	char *out = tg_web_rewrite_css(css, strlen(css), &outLen);
	XCTAssertTrue(out != NULL);
	NSString *s = [[NSString alloc] initWithBytes:out length:outLen encoding:NSUTF8StringEncoding];
	free(out);

	XCTAssertTrue([s rangeOfString:@":where("].location == NSNotFound);
	XCTAssertTrue([s rangeOfString:@":is("].location == NSNotFound);
	XCTAssertTrue([s rangeOfString:@"width:16px;"].location != NSNotFound);
	XCTAssertTrue([s rangeOfString:@"height:16px;"].location != NSNotFound);
	XCTAssertTrue([s rangeOfString:@"padding-left:8px;padding-right:12px;"].location != NSNotFound);
	XCTAssertTrue([s rangeOfString:@"margin-top:4px;margin-bottom:4px;"].location != NSNotFound);
	XCTAssertTrue([s rangeOfString:@"hsla(210,50%,40%,0.8)"].location != NSNotFound);

	// Tailwind v4 static calc() folding + cross-stylesheet shared variable cache
	tg_web_compat_clear_css_vars();
	const char *sheet1 = ":root{--spacing:.25rem;--gh-fg:#1f2328;}";
	size_t l1 = 0;
	char *o1 = tg_web_rewrite_css(sheet1, strlen(sheet1), &l1);
	free(o1);
	const char *sheet2 = ".w-3{width:calc(var(--spacing)*3);color:var(--gh-fg);}";
	size_t l2 = 0;
	char *o2 = tg_web_rewrite_css(sheet2, strlen(sheet2), &l2);
	NSString *s2 = [[NSString alloc] initWithBytes:o2 length:l2 encoding:NSUTF8StringEncoding];
	free(o2);
	XCTAssertTrue([s2 rangeOfString:@"width:0.75rem;"].location != NSNotFound);
	XCTAssertTrue([s2 rangeOfString:@"color:#1f2328;"].location != NSNotFound);
	tg_web_compat_clear_css_vars();

	// Media Queries Level 4 range syntax (GitHub Primer: @media (width<=1011.98px))
	const char *mq = "@media screen and (width<=1011.98px){.nav{display:none}}@media (width>=768px){.nav{display:flex}}";
	size_t ml = 0;
	char *mo = tg_web_rewrite_css(mq, strlen(mq), &ml);
	NSString *ms = [[NSString alloc] initWithBytes:mo length:ml encoding:NSUTF8StringEncoding];
	free(mo);
	XCTAssertTrue([ms rangeOfString:@"(max-width:1011.98px)"].location != NSNotFound);
	XCTAssertTrue([ms rangeOfString:@"(min-width:768px)"].location != NSNotFound);

	// flex-wrap:wrap before display:flex stacks vertically on iOS 6 (-webkit-box-orient:vertical)
	// and normalize.css -webkit-appearance:button is neutralized to none.
	const char *gh = ".wrap{flex-wrap:wrap;display:flex}button{-webkit-appearance:button}";
	size_t gl = 0;
	char *go = tg_web_rewrite_css(gh, strlen(gh), &gl);
	NSString *gs = [[NSString alloc] initWithBytes:go length:gl encoding:NSUTF8StringEncoding];
	free(go);
	XCTAssertTrue([gs rangeOfString:@"-webkit-box-orient:vertical;"].location != NSNotFound);
	XCTAssertTrue([gs rangeOfString:@"-webkit-appearance:none;"].location != NSNotFound);
}

- (void)testWebCompatCSSNestingSelectorsSupportsColorsAndGap {
	// 1) CSS Nesting (&, implicit descendant, nested @media)
	const char *nested =
		".card{"
		"  color:red;"
		"  &:hover{color:blue;}"
		"  .title{font-weight:bold;}"
		"  @media (width>=768px){padding:16px;}"
		"}";
	size_t nlen = 0;
	char *nout = tg_web_rewrite_css(nested, strlen(nested), &nlen);
	XCTAssertTrue(nout != NULL);
	NSString *ns = [[NSString alloc] initWithBytes:nout length:nlen encoding:NSUTF8StringEncoding];
	free(nout);
	XCTAssertTrue([ns rangeOfString:@".card{color:red;}"].location != NSNotFound);
	XCTAssertTrue([ns rangeOfString:@".card:hover{color:blue;}"].location != NSNotFound);
	XCTAssertTrue([ns rangeOfString:@".card .title{font-weight:bold;}"].location != NSNotFound);
	XCTAssertTrue([ns rangeOfString:@"@media (min-width:768px){.card{padding:16px;}}"].location != NSNotFound);

	// 2) :is() / :where() full Cartesian expansion, :not(a, b), and :has() isolation
	const char *sels =
		".a :is(.b,.c) > .d{color:#111;}"
		"li:not(.first,.last){margin:2px;}"
		".ok,.bad:has(>img){display:block;}";
	size_t slen = 0;
	char *sout = tg_web_rewrite_css(sels, strlen(sels), &slen);
	NSString *ss = [[NSString alloc] initWithBytes:sout length:slen encoding:NSUTF8StringEncoding];
	free(sout);
	XCTAssertTrue([ss rangeOfString:@".a .b > .d,.a .c > .d{color:#111;}"].location != NSNotFound);
	XCTAssertTrue([ss rangeOfString:@"li:not(.first):not(.last){margin:2px;}"].location != NSNotFound);
	XCTAssertTrue([ss rangeOfString:@".ok{display:block;}"].location != NSNotFound);
	XCTAssertTrue([ss rangeOfString:@":has("].location == NSNotFound);

	// 3) @supports static evaluation
	const char *sup =
		"@supports (display:flex){.f{color:green;}}"
		"@supports (backdrop-filter:blur(4px)){.bf{color:red;}}"
		"@supports not (container-type:inline-size){.nc{color:blue;}}";
	size_t uplen = 0;
	char *upout = tg_web_rewrite_css(sup, strlen(sup), &uplen);
	NSString *ups = [[NSString alloc] initWithBytes:upout length:uplen encoding:NSUTF8StringEncoding];
	free(upout);
	XCTAssertTrue([ups rangeOfString:@".f{color:green;}"].location != NSNotFound);
	XCTAssertTrue([ups rangeOfString:@".bf"].location == NSNotFound);
	XCTAssertTrue([ups rangeOfString:@".nc{color:blue;}"].location != NSNotFound);

	// 4) oklch / oklab / color-mix with var() + gap companion + grid columns + @font-face WOFF2
	const char *modern =
		":root{--brand:#ff0000;}"
		".c{color:oklch(0.6279 0.2577 29.23);background:color-mix(in srgb,var(--brand) 50%,white);}"
		".row{display:flex;gap:12px;}"
		".col{display:flex;flex-direction:column;gap:8px;}"
		".g{display:grid;grid-template-columns:repeat(3,1fr);gap:10px;}"
		"@font-face{font-family:Test;src:url(/a.woff2) format(\"woff2\");}";
	size_t mlen = 0;
	char *mout = tg_web_rewrite_css(modern, strlen(modern), &mlen);
	NSString *ms = [[NSString alloc] initWithBytes:mout length:mlen encoding:NSUTF8StringEncoding];
	free(mout);
	XCTAssertTrue([ms rangeOfString:@"oklch("].location == NSNotFound);
	XCTAssertTrue([ms rangeOfString:@"color-mix("].location == NSNotFound);
	XCTAssertTrue([ms rangeOfString:@"color:rgb(255,"].location != NSNotFound);
	XCTAssertTrue([ms rangeOfString:@"background:rgb(255,128,128)"].location != NSNotFound);
	XCTAssertTrue([ms rangeOfString:@".row>*+*{margin-left:12px;}"].location != NSNotFound);
	XCTAssertTrue([ms rangeOfString:@".col>*+*{margin-top:8px;}"].location != NSNotFound);
	XCTAssertTrue([ms rangeOfString:@".g>*{width:33.33%;"].location != NSNotFound);
	XCTAssertTrue([ms rangeOfString:@"format(\"truetype\")"].location != NSNotFound);

	// 5) 8-digit/4-digit hex (#RRGGBBAA), max()/min() (GitHub Primer --borderWidth-thin),
	//    light-dark(), and .sr-only clip-path: rect(0 0 0 0) -> clip: rect(0,0,0,0)
	const char *primer =
		":root{--bw:max(1px, 0.0625rem);--bm:#d1d9e0b3;--sh:#0008;}"
		".box{border:var(--bw) solid var(--bm);color:light-dark(#111,#eee);box-shadow:0 1px var(--sh);}"
		".btn{display:inline-grid;place-items:center;place-content:center;inset:auto 0 0;flex:1;}"
		"@media (width<=calc(48rem - .02px)){.narrow{display:none;}}"
		"@media (min-width:63.25rem){.wide{display:none;}}"
		"@container nav (width<34rem){.ic{display:none;}}"
		".sr-only{position:absolute;clip-path:rect(0 0 0 0);}";
	size_t plen = 0;
	char *pout = tg_web_rewrite_css(primer, strlen(primer), &plen);
	NSString *ps = [[NSString alloc] initWithBytes:pout length:plen encoding:NSUTF8StringEncoding];
	free(pout);
	XCTAssertTrue([ps rangeOfString:@"border:1px solid rgba(209,217,224,0.702);"].location != NSNotFound);
	XCTAssertTrue([ps rangeOfString:@"color:#111;"].location != NSNotFound);
	XCTAssertTrue([ps rangeOfString:@"rgba(0,0,0,0.533)"].location != NSNotFound);
	XCTAssertTrue([ps rangeOfString:@"-webkit-box-pack:center;"].location != NSNotFound);
	XCTAssertTrue([ps rangeOfString:@"top:auto;right:0;bottom:0;left:0;"].location != NSNotFound);
	XCTAssertTrue([ps rangeOfString:@"-webkit-box-flex:1;"].location != NSNotFound);
	XCTAssertTrue([ps rangeOfString:@"@media (max-width:767.98px)"].location != NSNotFound);
	XCTAssertTrue([ps rangeOfString:@"@media (min-width:1012px)"].location != NSNotFound);
	XCTAssertTrue([ps rangeOfString:@"@media (max-width:544px)"].location != NSNotFound);
	XCTAssertTrue([ps rangeOfString:@"clip:rect(0,0,0,0);"].location != NSNotFound);
}

- (void)testHTTPParserBrotliAndWoff2ToTTF {
	// 1) Brotli HTTP response decompression (streaming byte-by-byte)
	static const uint8_t kBrBody[] = {
		0x8f, 0x07, 0x80, 0x42, 0x52, 0x4f, 0x54, 0x4c, 0x49, 0x5f,
		0x53, 0x54, 0x52, 0x45, 0x41, 0x4d, 0x5f, 0x4f, 0x4b, 0x03
	};
	NSMutableData *raw = [NSMutableData data];
	NSString *hdr = [NSString stringWithFormat:
		@"HTTP/1.1 200 OK\r\nContent-Encoding: br\r\nContent-Length: %zu\r\n\r\n",
		sizeof(kBrBody)];
	[raw appendData:[hdr dataUsingEncoding:NSASCIIStringEncoding]];
	[raw appendBytes:kBrBody length:sizeof(kBrBody)];

	NSMutableData *decoded = [NSMutableData data];
	tg_test_parse_ctx_t ctx = {0};
	ctx.body = decoded;
	tg_http_parser_t *p = tg_http_parser_new(0, TGTestOnHeaders, TGTestOnBody, &ctx);
	XCTAssertTrue(p != NULL);
	tg_http_status_t st = TG_HTTP_OK;
	const uint8_t *bytes = (const uint8_t *)raw.bytes;
	for (NSUInteger i = 0; i < raw.length; i++)
		st = tg_http_parser_feed(p, bytes + i, 1);
	XCTAssertEqual(st, TG_HTTP_DONE);
	XCTAssertEqualObjects([[NSString alloc] initWithData:decoded encoding:NSUTF8StringEncoding],
	                      @"BROTLI_STREAM_OK");
	tg_http_parser_free(p);

	// 2) WOFF2 -> TTF decoding (valid minimal 2-table 4-byte padded font + reject corrupt input)
	static const uint8_t kMinWoff2[] = {
		0x77, 0x4f, 0x46, 0x32, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x58, 0x00, 0x02, 0x00, 0x00,
		0x00, 0x00, 0x00, 0x6c, 0x00, 0x00, 0x00, 0x22, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
		0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
		0x01, 0x36, 0x04, 0x06, 0x1f, 0x3b, 0x00, 0xf8, 0x8f, 0x94, 0xab, 0x6d, 0xbc, 0x13, 0xd1, 0xe4,
		0xee, 0xf7, 0xf3, 0x58, 0x03, 0x0b, 0x5c, 0x2b, 0x9e, 0xfa, 0x1c, 0x41, 0x94, 0xa2, 0x02, 0x01,
		0xc2, 0x16, 0x37, 0xd2, 0xd7, 0x12, 0x00, 0x00
	};
	uint8_t *ttf = NULL;
	size_t ttfLen = 0;
	XCTAssertEqual(tg_web_woff2_to_ttf(kMinWoff2, sizeof(kMinWoff2), &ttf, &ttfLen), 1);
	XCTAssertTrue(ttf != NULL && ttfLen >= 108);
	if (ttf && ttfLen >= 6){
		// Verify SFNT TrueType header (0x00010000) and numTables = 2
		XCTAssertEqual(ttf[0], 0x00);
		XCTAssertEqual(ttf[1], 0x01);
		XCTAssertEqual(ttf[2], 0x00);
		XCTAssertEqual(ttf[3], 0x00);
		XCTAssertEqual(ttf[5], 0x02);
		free(ttf);
	}

	// Corrupt / non-WOFF2 input rejected cleanly
	const uint8_t junk[64] = { 'N', 'O', 'P', 'E' };
	ttf = NULL; ttfLen = 0;
	XCTAssertEqual(tg_web_woff2_to_ttf(junk, sizeof(junk), &ttf, &ttfLen), 0);
	XCTAssertTrue(ttf == NULL);
}

- (void)testWebCompatJSEs2020SyntaxAndPolyfills {
	const char *js =
		"try { var a = user?.name; var b = val ?? 'def'; } catch { }";
	size_t outLen = 0;
	char *out = tg_web_rewrite_js(js, strlen(js), &outLen);
	XCTAssertTrue(out != NULL);
	NSString *s = [[NSString alloc] initWithBytes:out length:outLen encoding:NSUTF8StringEncoding];
	free(out);

	XCTAssertTrue([s rangeOfString:@"==null?void 0:_t"].location != NSNotFound);
	XCTAssertTrue([s rangeOfString:@"!=null?_t"].location != NSNotFound);
	XCTAssertTrue([s rangeOfString:@"catch(__tgE)"].location != NSNotFound);

	NSString *poly = [NSString stringWithUTF8String:tg_web_compat_polyfill_js()];
	XCTAssertTrue([poly rangeOfString:@"TextEncoder"].location != NSNotFound);
	XCTAssertTrue([poly rangeOfString:@"customElements"].location != NSNotFound);
	XCTAssertTrue([poly rangeOfString:@"DOMTokenList"].location != NSNotFound);
	XCTAssertTrue([poly rangeOfString:@"MutationObserver"].location != NSNotFound);
	XCTAssertTrue([poly rangeOfString:@"CSS.supports"].location != NSNotFound);
	XCTAssertTrue([poly rangeOfString:@"sendBeacon"].location != NSNotFound);
	XCTAssertTrue([poly rangeOfString:@"visibilityState"].location != NSNotFound);
	XCTAssertTrue([poly rangeOfString:@"toBlob"].location != NSNotFound);
	XCTAssertTrue([poly rangeOfString:@"scrollingElement"].location != NSNotFound);
	XCTAssertTrue([poly rangeOfString:@"performance.mark"].location != NSNotFound);

	// Object method shorthand + lexical `this` inside arrow function (letsencrypt.org navbar)
	const char *objJs = "var p={init(){document.addEventListener('DOMContentLoaded',()=>{this.run()})},run(){}};";
	size_t olen = 0;
	char *oout = tg_web_rewrite_js(objJs, strlen(objJs), &olen);
	NSString *os = [[NSString alloc] initWithBytes:oout length:olen encoding:NSUTF8StringEncoding];
	free(oout);
	XCTAssertTrue([os rangeOfString:@"init:function()"].location != NSNotFound);
	XCTAssertTrue([os rangeOfString:@"run:function()"].location != NSNotFound);
	XCTAssertTrue([os rangeOfString:@".bind(this))"].location != NSNotFound);
}

static NSString *TGTestRunInJSC(NSString *jsCode) {
	NSString *jsc = @"/System/Library/Frameworks/JavaScriptCore.framework/Versions/A/Helpers/jsc";
	if (![[NSFileManager defaultManager] isExecutableFileAtPath:jsc])
		return nil;
	NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:
		[NSString stringWithFormat:@"tg_jsc_%u.js", arc4random()]];
	[jsCode writeToFile:tmp atomically:YES encoding:NSUTF8StringEncoding error:nil];
	NSTask *task = [[NSTask alloc] init];
	task.launchPath = jsc;
	task.arguments = @[ tmp ];
	NSPipe *pipe = [NSPipe pipe];
	task.standardOutput = pipe;
	task.standardError = pipe;
	[task launch];
	NSData *outData = [[pipe fileHandleForReading] readDataToEndOfFile];
	[task waitUntilExit];
	[[NSFileManager defaultManager] removeItemAtPath:tmp error:nil];
	NSString *out = [[NSString alloc] initWithData:outData encoding:NSUTF8StringEncoding];
	return [out stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

- (void)testWebCompatJSAstCoreAsyncAndModulesInJSC {
	// 1) ES6-ES2023 core: class/extends/super/fields/#private, destructuring, spread,
	//    defaults, rest, for..of, optional chaining, nullish/logical assign, templates, binary/octal
	const char *esNext =
		"\"use strict\";"
		"class Animal {"
		"  #tag = 'pet';"
		"  constructor(name) { this.name = name; }"
		"  speak() { return `${this.name}:${this.#tag}`; }"
		"  static kind() { return 'animal'; }"
		"}"
		"class Dog extends Animal {"
		"  constructor(name, tricks = ['sit']) { super(name); this.tricks = tricks; }"
		"  get summary() { return `${super.speak()}[${this.tricks.join(',')}]`; }"
		"}"
		"const d = new Dog('Rex', ...[['fetch', 'roll']]);"
		"const { name, ...restObj } = { name: d.name, a: 1, b: 2 };"
		"const [first, , third = 9, ...tail] = [10, 20, undefined, 40, 50];"
		"const dynKey = 'k';"
		"const merged = { ...restObj, [dynKey]: 7 };"
		"let sum = 0;"
		"for (const v of [1, 2, ...[3, 4]]) sum += v;"
		"const opt = { sub: { fn: x => x * 3 } };"
		"const r1 = opt?.sub?.fn?.(4) ?? 0;"
		"const r2 = opt?.missing?.fn?.(4) ?? 99;"
		"let nq = null; nq ?" "?= 0b1010 + 0o10 + (2 ** 3);"
		"const fused = ('x=' + +1) + (5 - -2);"
		"print([d.summary, Animal.kind(), name, first, third, tail.length, merged.k, sum, r1, r2, nq, fused].join('|'));";

	size_t outLen = 0;
	char *es5 = tg_web_rewrite_js(esNext, strlen(esNext), &outLen);
	XCTAssertTrue(es5 != NULL);
	NSString *es5Str = [[NSString alloc] initWithBytes:es5 length:outLen encoding:NSUTF8StringEncoding];
	free(es5);
	// Must not contain un-lowered ES6+ syntax keywords
	XCTAssertTrue([es5Str rangeOfString:@"class "].location == NSNotFound);
	XCTAssertTrue([es5Str rangeOfString:@"=>"].location == NSNotFound);
	XCTAssertTrue([es5Str rangeOfString:@"??"].location == NSNotFound);
	XCTAssertTrue([es5Str rangeOfString:@"?."].location == NSNotFound);
	XCTAssertTrue([es5Str rangeOfString:@"use strict"].location == NSNotFound);

	NSString *poly = [NSString stringWithUTF8String:tg_web_compat_polyfill_js()];
	NSString *harness = [NSString stringWithFormat:@"var window=this;var Promise=void 0;var setTimeout=function(f){f();};var clearTimeout=function(){};%@\n%@", poly, es5Str];
	NSString *res = TGTestRunInJSC(harness);
	if (res != nil){
		if (![res isEqualToString:@"Rex:pet[fetch,roll]|animal|Rex|10|9|2|7|10|12|99|26|x=17"])
			NSLog(@"JSC_CORE_GOT: %@\nES5: %@", res, es5Str);
		XCTAssertEqualObjects(res, @"Rex:pet[fetch,roll]|animal|Rex|10|9|2|7|10|12|99|26|x=17");
	}

	// 2) async/await with loops + try/catch/finally
	const char *asyncJs =
		"async function compute(n) {"
		"  let total = 0;"
		"  try {"
		"    for (const x of [1, 2, 3]) {"
		"      const v = await Promise.resolve(x * n);"
		"      total += v;"
		"    }"
		"    await Promise.reject('boom');"
		"  } catch (e) {"
		"    total += (e === 'boom' ? 100 : 0);"
		"  }"
		"  return total;"
		"}"
		"compute(5).then(v => print('ASYNC:' + v));";
	size_t aLen = 0;
	char *aEs5 = tg_web_rewrite_js(asyncJs, strlen(asyncJs), &aLen);
	XCTAssertTrue(aEs5 != NULL);
	NSString *aStr = [[NSString alloc] initWithBytes:aEs5 length:aLen encoding:NSUTF8StringEncoding];
	free(aEs5);
	XCTAssertTrue([aStr rangeOfString:@"__tgAsync"].location != NSNotFound);
	NSString *aHarness = [NSString stringWithFormat:@"var window=this;var Promise=void 0;var setTimeout=function(f){f();};var clearTimeout=function(){};%@\n%@", poly, aStr];
	NSString *aRes = TGTestRunInJSC(aHarness);
	if (aRes != nil){
		if (![aRes isEqualToString:@"ASYNC:130"])
			NSLog(@"JSC_ASYNC_GOT: %@\nES5: %@", aRes, aStr);
		XCTAssertEqualObjects(aRes, @"ASYNC:130");
	}

	// 3) ES Modules HTML rewriting (<script type="importmap">, <script type="module" src>, inline module)
	const char *modHtml =
		"<html><head>"
		"<script type=\"importmap\">{\"imports\":{\"m\":\"/lib/m.js\"}}</script>"
		"<script type=\"module\" src=\"/app.js\"></script>"
		"<script type=\"module\">import def, { x as y } from 'm'; export const z = def + y;</script>"
		"</head><body></body></html>";
	size_t mhLen = 0;
	char *mhOut = tg_web_rewrite_html(modHtml, strlen(modHtml), &mhLen);
	XCTAssertTrue(mhOut != NULL);
	NSString *mhs = [[NSString alloc] initWithBytes:mhOut length:mhLen encoding:NSUTF8StringEncoding];
	free(mhOut);
	XCTAssertTrue([mhs rangeOfString:@"__tgMod.map("].location != NSNotFound);
	XCTAssertTrue([mhs rangeOfString:@"__tgMod.entry(\"/app.js\")"].location != NSNotFound);
	XCTAssertTrue([mhs rangeOfString:@"__tgMod.inline(['m']"].location != NSNotFound);
	XCTAssertTrue([mhs rangeOfString:@"__tgExp.z=z;"].location != NSNotFound);

	// 4) for (let i) loop-closure capture + for await..of in jsc (iOS 6 target)
	tg_web_compat_set_ios_version(601);
	const char *loopJs =
		"const fns = [];"
		"for (let i = 0; i < 3; i++) { fns.push(() => i); }"
		"const aiter = { [Symbol.asyncIterator]() { let n = 0; return { next() { n++; return Promise.resolve(n <= 3 ? { value: n * 10, done: false } : { done: true }); } }; } };"
		"async function run() { let s = 0; for await (const v of aiter) s += v; return fns.map(f => f()).join(',') + '|' + s; }"
		"run().then(r => print(r));";
	size_t lLen = 0;
	char *lEs5 = tg_web_rewrite_js(loopJs, strlen(loopJs), &lLen);
	XCTAssertTrue(lEs5 != NULL);
	NSString *lStr = [[NSString alloc] initWithBytes:lEs5 length:lLen encoding:NSUTF8StringEncoding];
	free(lEs5);
	NSString *lHarness = [NSString stringWithFormat:@"var window=this;var Promise=void 0;var setTimeout=function(f){f();};var clearTimeout=function(){};%@\n%@", poly, lStr];
	NSString *lRes = TGTestRunInJSC(lHarness);
	if (lRes != nil){
		XCTAssertEqualObjects(lRes, @"0,1,2|60");
	}
	XCTAssertTrue([poly rangeOfString:@"ReadableStream"].location != NSNotFound);
	XCTAssertTrue([poly rangeOfString:@"Intl"].location != NSNotFound);

	// 5) iOS 10-12 capability gating: preserves native var(--x), display:grid, "use strict", for(let)
	tg_web_compat_set_ios_version(1205);
	const char *ios12Css = ":root{--bg:#123;}.box{background:var(--bg);display:grid;color:oklch(0.6279 0.2577 29.23);&:hover{opacity:.5;}}";
	size_t c12Len = 0;
	char *c12Out = tg_web_rewrite_css(ios12Css, strlen(ios12Css), &c12Len);
	NSString *c12 = [[NSString alloc] initWithBytes:c12Out length:c12Len encoding:NSUTF8StringEncoding];
	free(c12Out);
	XCTAssertTrue([c12 rangeOfString:@"--bg:#123;"].location != NSNotFound);
	XCTAssertTrue([c12 rangeOfString:@"background:var(--bg);"].location != NSNotFound);
	XCTAssertTrue([c12 rangeOfString:@"display:grid;"].location != NSNotFound);
	XCTAssertTrue([c12 rangeOfString:@"oklch("].location == NSNotFound);
	XCTAssertTrue([c12 rangeOfString:@".box:hover{opacity:.5;}"].location != NSNotFound);

	const char *ios12Js = "\"use strict\";for(let i=0;i<2;i++){console.log(i);}";
	size_t j12Len = 0;
	char *j12Out = tg_web_rewrite_js(ios12Js, strlen(ios12Js), &j12Len);
	NSString *j12 = [[NSString alloc] initWithBytes:j12Out length:j12Len encoding:NSUTF8StringEncoding];
	free(j12Out);
	XCTAssertTrue([j12 rangeOfString:@"\"use strict\""].location != NSNotFound);
	XCTAssertTrue([j12 rangeOfString:@"for(let i="].location != NSNotFound);
	tg_web_compat_set_ios_version(601);

	// 6) ES6 \u{XXXXX} Unicode escape lowering for iOS 6 JSC (GitHub core/react-core/code-view)
	const char *uniJs = "var s = \"\\u{41}\\u{1F600}\";";
	size_t uLen = 0;
	char *uOut = tg_web_rewrite_js(uniJs, strlen(uniJs), &uLen);
	NSString *uStr = [[NSString alloc] initWithBytes:uOut length:uLen encoding:NSUTF8StringEncoding];
	free(uOut);
	XCTAssertTrue([uStr rangeOfString:@"\\u0041\\uD83D\\uDE00"].location != NSNotFound);
}

- (void)testWebCompatDarkModePropagation {
	tg_web_compat_set_dark_mode(1);
	XCTAssertEqual(tg_web_compat_is_dark_mode(), 1);

	// Standard @media (prefers-color-scheme: dark) unwrapping + dark var override
	const char *css =
		":root{--bg:#fff;--fg:#111;}"
		"@media (prefers-color-scheme: dark){:root{--bg:#0d1117;--fg:#e6edf3;}body{background:var(--bg);color:var(--fg);}}"
		"@media (prefers-color-scheme: light){body{background:#fff;}}";
	size_t clen = 0;
	char *cout = tg_web_rewrite_css(css, strlen(css), &clen);
	XCTAssertTrue(cout != NULL);
	NSString *cs = [[NSString alloc] initWithBytes:cout length:clen encoding:NSUTF8StringEncoding];
	free(cout);
	XCTAssertTrue([cs rangeOfString:@"@media all{"].location != NSNotFound);
	XCTAssertTrue([cs rangeOfString:@"@media not all{"].location != NSNotFound);
	XCTAssertTrue([cs rangeOfString:@"background:#0d1117;"].location != NSNotFound);
	XCTAssertTrue([cs rangeOfString:@"color:#e6edf3;"].location != NSNotFound);

	// GitHub-style dark theme sheet publishes shared vars over light sheet
	tg_web_compat_clear_css_vars();
	const char *ghLight = "[data-color-mode=light][data-light-theme*=light]{--gh-bg:#ffffff;}";
	const char *ghDark  = "[data-color-mode=dark][data-dark-theme*=dark]{--gh-bg:#0d1117;}";
	const char *ghUse   = "body{background:var(--gh-bg);}";
	size_t l1 = 0, l2 = 0, l3 = 0;
	free(tg_web_rewrite_css(ghLight, strlen(ghLight), &l1));
	free(tg_web_rewrite_css(ghDark, strlen(ghDark), &l2));
	char *u = tg_web_rewrite_css(ghUse, strlen(ghUse), &l3);
	NSString *us = [[NSString alloc] initWithBytes:u length:l3 encoding:NSUTF8StringEncoding];
	free(u);
	XCTAssertTrue([us rangeOfString:@"background:#0d1117;"].location != NSNotFound);

	// HTML rewrites data-color-mode="auto" -> "dark" and injects window.__tgDark=1 + matchMedia
	const char *html = "<html lang=\"en\" data-color-mode=\"auto\"><head><title>GH</title></head><body></body></html>";
	size_t hlen = 0;
	char *hout = tg_web_rewrite_html(html, strlen(html), &hlen);
	XCTAssertTrue(hout != NULL);
	NSString *hs = [[NSString alloc] initWithBytes:hout length:hlen encoding:NSUTF8StringEncoding];
	free(hout);
	XCTAssertTrue([hs rangeOfString:@"data-color-mode=\"dark\""].location != NSNotFound);
	XCTAssertTrue([hs rangeOfString:@"window.__tgDark=1;"].location != NSNotFound);
	XCTAssertTrue([hs rangeOfString:@"prefers-color-scheme"].location != NSNotFound);

	// Switching back to light clears cache and sets __tgDark=0
	tg_web_compat_set_dark_mode(0);
	XCTAssertEqual(tg_web_compat_is_dark_mode(), 0);
	size_t hlen2 = 0;
	char *hout2 = tg_web_rewrite_html(html, strlen(html), &hlen2);
	NSString *hs2 = [[NSString alloc] initWithBytes:hout2 length:hlen2 encoding:NSUTF8StringEncoding];
	free(hout2);
	XCTAssertTrue([hs2 rangeOfString:@"data-color-mode=\"auto\""].location != NSNotFound);
	XCTAssertTrue([hs2 rangeOfString:@"window.__tgDark=0;"].location != NSNotFound);
}

- (void)testWebTLSStreamingFileDownload {
	tg_test_server_t *srv = TGTestServerStart(NULL, 1, 3);
	XCTAssertTrue(srv != NULL);
	NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"http://127.0.0.1:%u/step0", srv->port]];
	NSString *dest = [NSTemporaryDirectory() stringByAppendingPathComponent:@"tg_test_dl.bin"];
	[[NSFileManager defaultManager] removeItemAtPath:dest error:nil];

	NSString *suggested = nil;
	NSError *err = [TGWebTLSClient downloadURL:u toPath:dest cancelFlag:NULL onProgress:nil suggestedName:&suggested];
	XCTAssertNil(err);
	NSString *content = [NSString stringWithContentsOfFile:dest encoding:NSUTF8StringEncoding error:nil];
	XCTAssertEqualObjects(content, @"COOKIE_OK");
	[[NSFileManager defaultManager] removeItemAtPath:dest error:nil];
	TGTestServerStop(srv);
}

/// Runs the main queue until `file` answers; @"" stands for "nothing".
static NSString *TGTestFetch(TGWebMediaFile *file) {
	__block NSString *answer = nil;
	[file fetch:^(NSString *path){ answer = path ?: @""; }];
	NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:10];
	while (!answer && limit.timeIntervalSinceNow > 0)
		[[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
	return answer;
}

- (void)testWebMediaFileIsNamedByItsBytesAndGoesWithItsOwner {
	tg_test_server_t *srv = TGTestServerStart(NULL, 4, 3);
	XCTAssertTrue(srv != NULL);
	NSURL *(^at)(NSString *) = ^(NSString *path){
		return [NSURL URLWithString:[NSString stringWithFormat:@"http://127.0.0.1:%u%@", srv->port, path]];
	};
	NSString *path = nil;
	@autoreleasepool {
		TGWebMediaFile *file = [[TGWebMediaFile alloc] initWithURL:at(@"/pic?id=7") maxBytes:1000];
		path = [TGTestFetch(file) copy];
		XCTAssertEqualObjects(path.pathExtension, @"png");
		XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:path]);
		XCTAssertEqualObjects(TGTestFetch(file), path);      // no second download
		file = nil;
	}
	XCTAssertFalse([[NSFileManager defaultManager] fileExistsAtPath:path]);
	XCTAssertEqualObjects(TGTestFetch([[TGWebMediaFile alloc] initWithURL:at(@"/page") maxBytes:1000]), @"");
	XCTAssertEqualObjects(TGTestFetch([[TGWebMediaFile alloc] initWithURL:at(@"/pic") maxBytes:10]), @"");
	TGTestServerStop(srv);
}

- (void)testPageMediaScriptFindsPicturesVideosAndTheTappedOne {
	NSString *page =
		@"function el(tag,o){o.tagName=tag;o.offsetWidth=o.offsetWidth||300;o.offsetHeight=300;"
		"o.getElementsByTagName=function(){return o.sources||[]};o.pause=function(){o.paused=1};return o;}"
		"var a=el('IMG',{src:'https://h/a.jpg',naturalWidth:800,naturalHeight:600}),"
		"icon=el('IMG',{src:'https://h/icon.png',offsetWidth:20}),"
		"inline=el('IMG',{src:'data:image/png;base64,AA'}),"
		"linked=el('IMG',{src:'https://h/b.jpg',parentNode:el('A',{})}),"
		"clip=el('VIDEO',{src:'',sources:[{src:'https://h/v.webm',type:'video/webm'},{src:'https://h/v',type:'video/mp4'}]}),"
		"live=el('VIDEO',{src:'https://h/live.m3u8'});"
		"var window={innerWidth:100,innerHeight:100};"
		"var document={images:[a,a,icon,inline,linked],getElementsByTagName:function(){return [clip,live]},"
		"elementFromPoint:function(x){return x<25?a:x<50?linked:x<75?clip:live}};";
	NSString *(^ask)(double) = ^(double x){
		return TGTestRunInJSC([NSString stringWithFormat:@"%@print(%@);", page, TGWebPageMediaScript(x, 0.5)]);
	};
	NSString *answer = ask(0.1);
	if (!answer)
		return;      // no JavaScriptCore shell on this machine
	NSInteger index = 0;
	NSArray *photos = TGWebPageMediaItems(answer, NO, @"h", &index);
	XCTAssertEqual((int)photos.count, 2);
	XCTAssertEqual((int)index, 0);
	XCTAssertEqualObjects(photos[0][@"mediaWidth"], @800);
	XCTAssertEqual((int)TGWebPageMediaItems(answer, YES, @"h", NULL).count, 1);

	TGWebPageMediaItems(ask(0.3), NO, @"h", &index);      // the link keeps its tap
	XCTAssertEqual(index, (NSInteger)NSNotFound);
	TGWebPageMediaItems(ask(0.6), YES, @"h", &index);
	XCTAssertEqual((int)index, 0);
	TGWebPageMediaItems(ask(0.9), YES, @"h", &index);     // a stream stays with the page
	XCTAssertEqual(index, (NSInteger)NSNotFound);
}

- (void)testPageMediaAnswerIsNotTrusted {
	for (NSString *bad in @[@"", @"[]", @"null", @"{\"photos\":7}", @"{\"photos\":[1,null,{\"url\":5}]}",
			@"{\"photos\":[{\"url\":\"file:///etc/passwd\"},{\"url\":\"javascript:1\"},{\"url\":\"https:\"}]}"])
		XCTAssertEqual((int)TGWebPageMediaItems(bad, NO, nil, NULL).count, 0, @"%@", bad);
	NSArray *one = TGWebPageMediaItems(@"{\"photos\":[{\"url\":\"https://h/a\",\"w\":\"x\"}],\"hit\":[]}", NO, nil, NULL);
	XCTAssertEqual((int)one.count, 1);
	XCTAssertEqualObjects(one[0][@"mediaWidth"], @0);
}

- (void)testWebPortImagePathDetection {
	XCTAssertTrue([TGCapabilities isWebPortImagePath:"/Library/MobileSubstrate/DynamicLibraries/WebPort.dylib"]);
	XCTAssertTrue([TGCapabilities isWebPortImagePath:"/Library/MobileSubstrate/DynamicLibraries/lululab_wk.dylib"]);
	XCTAssertTrue([TGCapabilities isWebPortImagePath:"/usr/lib/lululab/WebKitPort.dylib"]);
	XCTAssertFalse([TGCapabilities isWebPortImagePath:"/Library/MobileSubstrate/DynamicLibraries/lululab_stbridge.dylib"]);
	XCTAssertFalse([TGCapabilities isWebPortImagePath:"/System/Library/Frameworks/WebKit.framework/WebKit"]);
	XCTAssertFalse([TGCapabilities isWebPortImagePath:NULL]);
	XCTAssertFalse([TGCapabilities hasWebPortLoaded]);
	XCTAssertTrue([TGCapabilities effectiveWebKitVersionX100] >= 600);
}

/// The name comes from the server: ".." made the browser delete Documents,
/// "/" the whole Downloads folder.
- (void)testDownloadNameCannotLeaveTheFolder {
	for (NSString *bad in @[@"..", @".", @"/", @"", @"a/..", @"../..", @"../"])
		XCTAssertNil(TGSafeDownloadName(bad), @"%@", bad);
	XCTAssertNil(TGSafeDownloadName(nil));
	XCTAssertEqualObjects(TGSafeDownloadName(@"../../etc/report.pdf"), @"report.pdf");
	XCTAssertEqualObjects(TGSafeDownloadName(@"report..pdf"), @"report..pdf");
}

static NSString *TGTestRepeat(NSString *head, NSString *unit, NSUInteger count, NSString *tail) {
	return [[head stringByAppendingString:[@"" stringByPaddingToLength:unit.length * count
			withString:unit startingAtIndex:0]] stringByAppendingString:tail];
}

static void *TGTestRewriteOnSmallStack(void *arg) {
	@autoreleasepool {
		NSData *js = [(__bridge NSString *)arg dataUsingEncoding:NSUTF8StringEncoding];
		size_t outLen = 0;
		char *out = tg_web_rewrite_js((const char *)js.bytes, js.length, &outLen);
		free(out);
		return (void *)outLen;
	}
}

/// Rewrites `js` on a 512 KB stack, what a GCD worker has on the device.
static size_t TGTestSmallStackRewrite(NSString *js) {
	pthread_attr_t attr;
	pthread_attr_init(&attr);
	pthread_attr_setstacksize(&attr, 512 * 1024);
	pthread_t thread;
	void *result = NULL;
	pthread_create(&thread, &attr, TGTestRewriteOnSmallStack, (__bridge void *)js);
	pthread_join(thread, &result);
	pthread_attr_destroy(&attr);
	return (size_t)result;
}

/// A long chain nests the syntax tree without nesting the source, so the
/// parser's depth limit never saw it and the emitter ran out of stack.
- (void)testWebCompatJSLongChainsFitAWorkerStack {
	NSDictionary *chains = @{
		@"plus"   : @[@"const x=1", @"+q", @";"],
		@"call"   : @[@"const x=q", @"()", @";"],
		@"member" : @[@"const x=q", @".a", @";"],
		@"index"  : @[@"const x=q", @"[0]", @";"],
		@"tagged" : @[@"const x=q", @"`a`", @";"],
		@"power"  : @[@"const x=1", @"**q", @";"],
		@"not"    : @[@"const x=", @"!", @"q;"],
		@"new"    : @[@"const x=", @"new ", @"q;"],
		@"await"  : @[@"async function f(){const x=", @"await ", @"q;}"],
		@"asyncPlus" : @[@"async function f(){const x=await z", @"+q", @";}"],
		@"asyncMember" : @[@"async function f(){const x=await z", @".a", @";}"],
	};
	for (NSString *name in chains){
		NSArray *c = chains[name];
		// Too deep to rewrite: the script goes through untouched.
		NSString *deep = TGTestRepeat(c[0], c[1], 60000, c[2]);
		XCTAssertEqual(TGTestSmallStackRewrite(deep), (size_t)deep.length, @"%@", name);
		for (NSUInteger n = 100; n <= 1000; n += 300)
			XCTAssertTrue(TGTestSmallStackRewrite(TGTestRepeat(c[0], c[1], n, c[2])) > 0, @"%@", name);
	}
	// Just under both limits: nested functions cost the most stack per level.
	XCTAssertTrue(TGTestSmallStackRewrite(TGTestRepeat(@"const x=", @"a=>", 250, @"q;")) > 0);
	XCTAssertTrue(TGTestSmallStackRewrite(TGTestRepeat(@"async function f(){const x=await z",
			@"+q", 980, @";}")) > 0);
	// A chain a real script can have is still lowered.
	NSString *usual = TGTestRepeat(@"const x=1", @"+q", 500, @";");
	XCTAssertTrue(TGTestSmallStackRewrite(usual) > 0);
	size_t len = 0;
	char *out = tg_web_rewrite_js(usual.UTF8String, usual.length, &len);
	XCTAssertTrue(strstr(out, "const") == NULL);
	free(out);
}

/// Every waiting request held a worker thread: a page with a hundred
/// pictures left none for the rest of the app.
- (void)testManyRequestsLeaveWorkerThreadsFree {
	// Listens and never answers, so every request that starts stays busy.
	int fd = socket(AF_INET, SOCK_STREAM, 0);
	struct sockaddr_in addr;
	memset(&addr, 0, sizeof(addr));
	addr.sin_family = AF_INET;
	addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	XCTAssertEqual(bind(fd, (struct sockaddr *)&addr, sizeof(addr)), 0);
	XCTAssertEqual(listen(fd, 128), 0);
	socklen_t alen = sizeof(addr);
	getsockname(fd, (struct sockaddr *)&addr, &alen);

	NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"http://127.0.0.1:%u/", ntohs(addr.sin_port)]];
	NSMutableArray *loads = [NSMutableArray array];
	for (int i = 0; i < 150; i++){
		TGWebTLSProtocol *load = [[TGWebTLSProtocol alloc]
				initWithRequest:[NSURLRequest requestWithURL:url] cachedResponse:nil client:nil];
		[load startLoading];
		[loads addObject:load];
	}
	usleep(500 * 1000);
	dispatch_semaphore_t ran = dispatch_semaphore_create(0);
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		dispatch_semaphore_signal(ran);
	});
	long late = dispatch_semaphore_wait(ran, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC));
	XCTAssertEqual(late, 0L);
	for (TGWebTLSProtocol *load in loads)
		[load stopLoading];
	close(fd);
}


/// The client belongs to the thread that started the load: called from a worker
/// while the page was closing, it was already freed.
- (void)testClientHearsOnTheThreadThatStartedTheLoad {
	int fd = socket(AF_INET, SOCK_STREAM, 0);
	struct sockaddr_in addr;
	memset(&addr, 0, sizeof(addr));
	addr.sin_family = AF_INET;
	addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	XCTAssertEqual(bind(fd, (struct sockaddr *)&addr, sizeof(addr)), 0);
	XCTAssertEqual(listen(fd, 8), 0);
	socklen_t alen = sizeof(addr);
	getsockname(fd, (struct sockaddr *)&addr, &alen);
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		for (int i = 0; i < 2; i++){
			int c = accept(fd, NULL, NULL);
			char in[2048];
			read(c, in, sizeof(in));
			const char *out = "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\n"
					"Content-Length: 5\r\nConnection: close\r\n\r\nhello";
			write(c, out, strlen(out));
			close(c);
		}
	});
	NSURLRequest *request = [NSURLRequest requestWithURL:[NSURL URLWithString:
			[NSString stringWithFormat:@"http://127.0.0.1:%u/", ntohs(addr.sin_port)]]];

	TGTestProtocolClient *client = [[TGTestProtocolClient alloc] init];
	client.home = [NSThread currentThread];
	TGWebTLSProtocol *load = [[TGWebTLSProtocol alloc]
			initWithRequest:request cachedResponse:nil client:client];
	[load startLoading];
	NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5];
	while (!client.finished && limit.timeIntervalSinceNow > 0)
		[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
	XCTAssertTrue(client.finished);
	XCTAssertEqual(client.away, 0);
	XCTAssertEqualObjects(client.body, [@"hello" dataUsingEncoding:NSUTF8StringEncoding]);

	// Everything has arrived and waits for this thread: a stop silences it.
	TGTestProtocolClient *closed = [[TGTestProtocolClient alloc] init];
	closed.home = [NSThread currentThread];
	load = [[TGWebTLSProtocol alloc] initWithRequest:request cachedResponse:nil client:closed];
	[load startLoading];
	usleep(500 * 1000);
	[load stopLoading];
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
	XCTAssertEqual(closed.calls, 0);
	close(fd);
}

@end
