//
// TGWebTLSClient.m - OpenSSL TLS 1.2/1.3 + HTTP/1.1 keep-alive client.
//
#import "TGWebTLSClient.h"
#import "TGHTTPParser.h"

#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netdb.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <pthread.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

#include <openssl/err.h>
#include <openssl/ssl.h>
#include <openssl/x509v3.h>

NSString * const TGWebTLSErrorDomain = @"TGWebTLSErrorDomain";
const NSUInteger TGWebTLSMaxRedirects = 10;

static const int kConnectTimeoutMs   = 15000;
static const int kIOTimeoutMs        = 30000;
static const int kPollSliceMs        = 50;
static const size_t kMaxRequestBody  = 16 * 1024 * 1024; // 16 MB ceiling
static const int kMaxPoolTotal       = 12;
static const int kMaxPoolPerHost     = 4;
static const double kPoolIdleTTLSec  = 30.0;

static double TGMonotonicSec(void) {
	struct timeval tv;
	gettimeofday(&tv, NULL);
	return (double)tv.tv_sec + (double)tv.tv_usec * 1e-6;
}

static BOOL TGIsCancelled(volatile int32_t *flag) {
	return flag != NULL && __sync_fetch_and_add((int32_t *)flag, 0) != 0;
}

#pragma mark - OpenSSL Context

static pthread_mutex_t gCtxLock = PTHREAD_MUTEX_INITIALIZER;
static SSL_CTX *gSharedCtx = NULL;
static NSString *gCustomCAPath = nil;

static NSString *TGResolveCAPathLocked(void) {
	if (gCustomCAPath.length)
		return gCustomCAPath;
	NSString *bundled = [[NSBundle mainBundle] pathForResource:@"cacert" ofType:@"pem"];
	if (bundled.length && [[NSFileManager defaultManager] fileExistsAtPath:bundled])
		return bundled;
	// Fallback for host tests running from repository root.
	NSString *repoPem = @"resources/certs/cacert.pem";
	if ([[NSFileManager defaultManager] fileExistsAtPath:repoPem])
		return repoPem;
	return nil;
}

static SSL_CTX *TGCreateSSLContextLocked(NSError **outError) {
	NSString *caPath = TGResolveCAPathLocked();
	if (!caPath.length){
		if (outError)
			*outError = [NSError errorWithDomain:NSURLErrorDomain
			                                code:NSURLErrorServerCertificateUntrusted
			                            userInfo:@{NSLocalizedDescriptionKey : @"Missing CA bundle (cacert.pem)"}];
		return NULL;
	}
	SSL_CTX *ctx = SSL_CTX_new(TLS_client_method());
	if (!ctx){
		if (outError)
			*outError = [NSError errorWithDomain:NSURLErrorDomain
			                                code:NSURLErrorSecureConnectionFailed
			                            userInfo:@{NSLocalizedDescriptionKey : @"SSL_CTX_new failed"}];
		return NULL;
	}
	SSL_CTX_set_min_proto_version(ctx, TLS1_2_VERSION);
	SSL_CTX_set_max_proto_version(ctx, TLS1_3_VERSION);
	SSL_CTX_set_options(ctx, SSL_OP_NO_SSLv2 | SSL_OP_NO_SSLv3 |
	                         SSL_OP_NO_TLSv1 | SSL_OP_NO_TLSv1_1 |
	                         SSL_OP_NO_COMPRESSION);
	// Always verify peer certificates against the bundled root store.
	SSL_CTX_set_verify(ctx, SSL_VERIFY_PEER, NULL);
	SSL_CTX_set_verify_depth(ctx, 10);

	if (SSL_CTX_load_verify_locations(ctx, caPath.fileSystemRepresentation, NULL) != 1){
		unsigned long err = ERR_get_error();
		char buf[256];
		ERR_error_string_n(err, buf, sizeof(buf));
		SSL_CTX_free(ctx);
		if (outError)
			*outError = [NSError errorWithDomain:NSURLErrorDomain
			                                code:NSURLErrorServerCertificateUntrusted
			                            userInfo:@{NSLocalizedDescriptionKey :
			                                       [NSString stringWithFormat:@"CA load failed: %s", buf]}];
		return NULL;
	}
	return ctx;
}

static SSL_CTX *TGAcquireSSLContext(NSError **outError) {
	pthread_mutex_lock(&gCtxLock);
	if (!gSharedCtx)
		gSharedCtx = TGCreateSSLContextLocked(outError);
	SSL_CTX *ctx = gSharedCtx;
	if (ctx)
		SSL_CTX_up_ref(ctx);
	pthread_mutex_unlock(&gCtxLock);
	return ctx;
}

#pragma mark - Connection Pool

typedef struct {
	int fd;
	SSL *ssl;
	int is_https;
	char host[256];
	uint16_t port;
	double last_used;
} tg_conn_t;

static pthread_mutex_t gPoolLock = PTHREAD_MUTEX_INITIALIZER;
static tg_conn_t gPool[kMaxPoolTotal];
static int gPoolCount = 0;

static void TGCloseConn(tg_conn_t *c) {
	if (!c)
		return;
	if (c->ssl){
		SSL_shutdown(c->ssl);
		SSL_free(c->ssl);
		c->ssl = NULL;
	}
	if (c->fd >= 0){
		close(c->fd);
		c->fd = -1;
	}
}

static int TGConnLooksAlive(int fd) {
	struct pollfd pfd;
	pfd.fd = fd;
	pfd.events = POLLIN | POLLERR | POLLHUP;
	pfd.revents = 0;
	int r = poll(&pfd, 1, 0);
	if (r < 0)
		return 0;
	if (r == 0)
		return 1; // Idle, no EOF or error pending.
	if (pfd.revents & (POLLERR | POLLHUP | POLLNVAL))
		return 0;
	// Readable on an idle HTTP/1.1 connection usually means FIN or unsolicited data.
	return 0;
}

static void TGPurgeExpiredPoolLocked(double now) {
	int dst = 0;
	for (int i = 0; i < gPoolCount; i++){
		if (now - gPool[i].last_used > kPoolIdleTTLSec || !TGConnLooksAlive(gPool[i].fd)){
			TGCloseConn(&gPool[i]);
		} else {
			if (dst != i)
				gPool[dst] = gPool[i];
			dst++;
		}
	}
	gPoolCount = dst;
}

static int TGCheckoutPooledConn(int isHttps, const char *host, uint16_t port, tg_conn_t *out) {
	double now = TGMonotonicSec();
	pthread_mutex_lock(&gPoolLock);
	TGPurgeExpiredPoolLocked(now);
	for (int i = gPoolCount - 1; i >= 0; i--){
		if (gPool[i].is_https == isHttps &&
		    gPool[i].port == port &&
		    strcasecmp(gPool[i].host, host) == 0){
			*out = gPool[i];
			for (int j = i; j + 1 < gPoolCount; j++)
				gPool[j] = gPool[j + 1];
			gPoolCount--;
			pthread_mutex_unlock(&gPoolLock);
			return 1;
		}
	}
	pthread_mutex_unlock(&gPoolLock);
	return 0;
}

static void TGReturnConnToPool(tg_conn_t *c) {
	if (!c || c->fd < 0)
		return;
	double now = TGMonotonicSec();
	c->last_used = now;
	pthread_mutex_lock(&gPoolLock);
	TGPurgeExpiredPoolLocked(now);

	// Enforce per-host cap (evict oldest matching host).
	int hostCount = 0;
	int oldestHostIdx = -1;
	for (int i = 0; i < gPoolCount; i++){
		if (gPool[i].is_https == c->is_https &&
		    gPool[i].port == c->port &&
		    strcasecmp(gPool[i].host, c->host) == 0){
			hostCount++;
			if (oldestHostIdx < 0)
				oldestHostIdx = i;
		}
	}
	if (hostCount >= kMaxPoolPerHost && oldestHostIdx >= 0){
		TGCloseConn(&gPool[oldestHostIdx]);
		for (int j = oldestHostIdx; j + 1 < gPoolCount; j++)
			gPool[j] = gPool[j + 1];
		gPoolCount--;
	}

	// Enforce global cap (evict LRU at index 0).
	if (gPoolCount >= kMaxPoolTotal){
		TGCloseConn(&gPool[0]);
		for (int j = 0; j + 1 < gPoolCount; j++)
			gPool[j] = gPool[j + 1];
		gPoolCount--;
	}

	gPool[gPoolCount++] = *c;
	c->fd = -1;
	c->ssl = NULL;
	pthread_mutex_unlock(&gPoolLock);
}

#pragma mark - Socket & TLS Helpers

static int TGPollFD(int fd, short events, int timeoutMs, volatile int32_t *cancelFlag) {
	int waited = 0;
	while (waited < timeoutMs){
		if (TGIsCancelled(cancelFlag))
			return -2;
		int slice = timeoutMs - waited;
		if (slice > kPollSliceMs)
			slice = kPollSliceMs;
		struct pollfd pfd;
		pfd.fd = fd;
		pfd.events = events;
		pfd.revents = 0;
		int r = poll(&pfd, 1, slice);
		if (r > 0)
			return 1;
		if (r < 0){
			if (errno == EINTR)
				continue;
			return -1;
		}
		waited += slice;
	}
	return 0; // timeout
}

static int TGConnectTCP(const char *host, uint16_t port, volatile int32_t *cancelFlag, NSError **outError) {
	struct addrinfo hints;
	memset(&hints, 0, sizeof(hints));
	hints.ai_family = AF_UNSPEC;
	hints.ai_socktype = SOCK_STREAM;

	char portStr[16];
	snprintf(portStr, sizeof(portStr), "%u", (unsigned)port);

	struct addrinfo *res = NULL;
	int gai = getaddrinfo(host, portStr, &hints, &res);
	if (gai != 0 || !res){
		if (outError)
			*outError = [NSError errorWithDomain:NSURLErrorDomain
			                                code:NSURLErrorCannotFindHost
			                            userInfo:@{NSLocalizedDescriptionKey :
			                                       [NSString stringWithFormat:@"DNS lookup failed: %s", gai_strerror(gai)]}];
		return -1;
	}

	int fd = -1;
	int lastErrno = ECONNREFUSED;
	for (struct addrinfo *ai = res; ai != NULL; ai = ai->ai_next){
		if (TGIsCancelled(cancelFlag)){
			freeaddrinfo(res);
			if (outError)
				*outError = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil];
			return -1;
		}
		int s = socket(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
		if (s < 0){
			lastErrno = errno;
			continue;
		}
		int flags = fcntl(s, F_GETFL, 0);
		if (flags >= 0)
			fcntl(s, F_SETFL, flags | O_NONBLOCK);
		int one = 1;
		setsockopt(s, IPPROTO_TCP, TCP_NODELAY, &one, sizeof(one));
#ifdef SO_NOSIGPIPE
		setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
#endif
		int rc = connect(s, ai->ai_addr, ai->ai_addrlen);
		if (rc == 0){
			fd = s;
			break;
		}
		if (errno == EINPROGRESS){
			int pr = TGPollFD(s, POLLOUT, kConnectTimeoutMs, cancelFlag);
			if (pr == 1){
				int soerr = 0;
				socklen_t slen = sizeof(soerr);
				if (getsockopt(s, SOL_SOCKET, SO_ERROR, &soerr, &slen) == 0 && soerr == 0){
					fd = s;
					break;
				}
				lastErrno = soerr ? soerr : ECONNREFUSED;
			} else if (pr == -2){
				close(s);
				freeaddrinfo(res);
				if (outError)
					*outError = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil];
				return -1;
			} else {
				lastErrno = (pr == 0) ? ETIMEDOUT : errno;
			}
		} else {
			lastErrno = errno;
		}
		close(s);
	}
	freeaddrinfo(res);

	if (fd < 0 && outError){
		NSInteger code = (lastErrno == ETIMEDOUT) ? NSURLErrorTimedOut : NSURLErrorCannotConnectToHost;
		*outError = [NSError errorWithDomain:NSURLErrorDomain
		                                code:code
		                            userInfo:@{NSLocalizedDescriptionKey :
		                                       [NSString stringWithFormat:@"Connect failed: %s", strerror(lastErrno)]}];
	}
	return fd;
}

static NSError *TGMapCertError(long verifyResult, unsigned long sslErr) {
	NSInteger code = NSURLErrorSecureConnectionFailed;
	if (verifyResult == X509_V_ERR_CERT_HAS_EXPIRED ||
	    verifyResult == X509_V_ERR_CERT_NOT_YET_VALID){
		code = NSURLErrorServerCertificateHasBadDate;
	} else if (verifyResult == X509_V_ERR_DEPTH_ZERO_SELF_SIGNED_CERT ||
	           verifyResult == X509_V_ERR_SELF_SIGNED_CERT_IN_CHAIN ||
	           verifyResult == X509_V_ERR_UNABLE_TO_GET_ISSUER_CERT_LOCALLY ||
	           verifyResult == X509_V_ERR_UNABLE_TO_VERIFY_LEAF_SIGNATURE){
		code = NSURLErrorServerCertificateHasUnknownRoot;
	} else if (verifyResult != X509_V_OK){
		code = NSURLErrorServerCertificateUntrusted;
	}
	NSString *desc = nil;
	if (verifyResult != X509_V_OK){
		desc = [NSString stringWithFormat:@"TLS certificate error: %s",
		        X509_verify_cert_error_string(verifyResult)];
	} else if (sslErr != 0){
		char buf[256];
		ERR_error_string_n(sslErr, buf, sizeof(buf));
		desc = [NSString stringWithFormat:@"TLS handshake failed: %s", buf];
	} else {
		desc = @"TLS handshake failed";
	}
	return [NSError errorWithDomain:NSURLErrorDomain
	                           code:code
	                       userInfo:@{NSLocalizedDescriptionKey : desc}];
}

static BOOL TGIsIPLiteral(const char *host) {
	struct in_addr v4;
	struct in6_addr v6;
	return inet_pton(AF_INET, host, &v4) == 1 || inet_pton(AF_INET6, host, &v6) == 1;
}

static BOOL TGOpenConnection(int isHttps, const char *host, uint16_t port,
                             volatile int32_t *cancelFlag, tg_conn_t *outConn,
                             NSError **outError) {
	memset(outConn, 0, sizeof(*outConn));
	outConn->fd = -1;
	outConn->is_https = isHttps;
	strlcpy(outConn->host, host, sizeof(outConn->host));
	outConn->port = port;

	int fd = TGConnectTCP(host, port, cancelFlag, outError);
	if (fd < 0)
		return NO;
	outConn->fd = fd;

	if (!isHttps)
		return YES;

	SSL_CTX *ctx = TGAcquireSSLContext(outError);
	if (!ctx){
		TGCloseConn(outConn);
		return NO;
	}
	SSL *ssl = SSL_new(ctx);
	SSL_CTX_free(ctx);
	if (!ssl){
		TGCloseConn(outConn);
		if (outError)
			*outError = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorSecureConnectionFailed userInfo:nil];
		return NO;
	}

	// Hostname verification + SNI
	X509_VERIFY_PARAM *param = SSL_get0_param(ssl);
	X509_VERIFY_PARAM_set_hostflags(param, X509_CHECK_FLAG_NO_PARTIAL_WILDCARDS);
	if (TGIsIPLiteral(host)){
		X509_VERIFY_PARAM_set1_ip_asc(param, host);
	} else {
		X509_VERIFY_PARAM_set1_host(param, host, 0);
		SSL_set_tlsext_host_name(ssl, host);
	}
	SSL_set_fd(ssl, fd);
	outConn->ssl = ssl;

	ERR_clear_error();
	for (;;){
		if (TGIsCancelled(cancelFlag)){
			TGCloseConn(outConn);
			if (outError)
				*outError = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil];
			return NO;
		}
		int rc = SSL_connect(ssl);
		if (rc == 1)
			break;
		int err = SSL_get_error(ssl, rc);
		if (err == SSL_ERROR_WANT_READ || err == SSL_ERROR_WANT_WRITE){
			short ev = (err == SSL_ERROR_WANT_READ) ? POLLIN : POLLOUT;
			int pr = TGPollFD(fd, ev, kConnectTimeoutMs, cancelFlag);
			if (pr == 1)
				continue;
			TGCloseConn(outConn);
			if (outError)
				*outError = [NSError errorWithDomain:NSURLErrorDomain
				                                code:(pr == -2 ? NSURLErrorCancelled : NSURLErrorTimedOut)
				                            userInfo:nil];
			return NO;
		}
		long vr = SSL_get_verify_result(ssl);
		unsigned long se = ERR_get_error();
		TGCloseConn(outConn);
		if (outError)
			*outError = TGMapCertError(vr, se);
		return NO;
	}

	long vr = SSL_get_verify_result(ssl);
	if (vr != X509_V_OK){
		TGCloseConn(outConn);
		if (outError)
			*outError = TGMapCertError(vr, 0);
		return NO;
	}
	return YES;
}

static int TGConnWriteAll(tg_conn_t *c, const uint8_t *buf, size_t len,
                          volatile int32_t *cancelFlag, NSError **outError) {
	size_t sent = 0;
	while (sent < len){
		if (TGIsCancelled(cancelFlag)){
			if (outError)
				*outError = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil];
			return -1;
		}
		ssize_t n;
		if (c->ssl){
			ERR_clear_error();
			int r = SSL_write(c->ssl, buf + sent, (int)(len - sent));
			if (r > 0){
				sent += (size_t)r;
				continue;
			}
			int err = SSL_get_error(c->ssl, r);
			if (err == SSL_ERROR_WANT_READ || err == SSL_ERROR_WANT_WRITE){
				int pr = TGPollFD(c->fd, (err == SSL_ERROR_WANT_READ) ? POLLIN : POLLOUT,
				                  kIOTimeoutMs, cancelFlag);
				if (pr == 1)
					continue;
				if (outError)
					*outError = [NSError errorWithDomain:NSURLErrorDomain
					                                code:(pr == -2 ? NSURLErrorCancelled : NSURLErrorTimedOut)
					                            userInfo:nil];
				return -1;
			}
			if (outError)
				*outError = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNetworkConnectionLost userInfo:nil];
			return -1;
		} else {
			n = send(c->fd, buf + sent, len - sent, 0);
			if (n > 0){
				sent += (size_t)n;
				continue;
			}
			if (n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)){
				int pr = TGPollFD(c->fd, POLLOUT, kIOTimeoutMs, cancelFlag);
				if (pr == 1)
					continue;
				if (outError)
					*outError = [NSError errorWithDomain:NSURLErrorDomain
					                                code:(pr == -2 ? NSURLErrorCancelled : NSURLErrorTimedOut)
					                            userInfo:nil];
				return -1;
			}
			if (outError)
				*outError = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNetworkConnectionLost userInfo:nil];
			return -1;
		}
	}
	return 0;
}

/// Returns >0 bytes read, 0 on clean EOF, -1 on error (with *outError set).
static ssize_t TGConnReadSome(tg_conn_t *c, uint8_t *buf, size_t cap,
                              volatile int32_t *cancelFlag, NSError **outError) {
	for (;;){
		if (TGIsCancelled(cancelFlag)){
			if (outError)
				*outError = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil];
			return -1;
		}
		if (c->ssl){
			ERR_clear_error();
			int r = SSL_read(c->ssl, buf, (int)cap);
			if (r > 0)
				return (ssize_t)r;
			int err = SSL_get_error(c->ssl, r);
			if (err == SSL_ERROR_ZERO_RETURN)
				return 0;
			if (err == SSL_ERROR_WANT_READ || err == SSL_ERROR_WANT_WRITE){
				int pr = TGPollFD(c->fd, (err == SSL_ERROR_WANT_READ) ? POLLIN : POLLOUT,
				                  kIOTimeoutMs, cancelFlag);
				if (pr == 1)
					continue;
				if (outError)
					*outError = [NSError errorWithDomain:NSURLErrorDomain
					                                code:(pr == -2 ? NSURLErrorCancelled : NSURLErrorTimedOut)
					                            userInfo:nil];
				return -1;
			}
			// Many servers close TCP without TLS close_notify after EOF-delimited body.
			if (err == SSL_ERROR_SYSCALL && errno == 0)
				return 0;
			if (outError)
				*outError = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNetworkConnectionLost userInfo:nil];
			return -1;
		} else {
			ssize_t n = recv(c->fd, buf, cap, 0);
			if (n >= 0)
				return n;
			if (errno == EAGAIN || errno == EWOULDBLOCK){
				int pr = TGPollFD(c->fd, POLLIN, kIOTimeoutMs, cancelFlag);
				if (pr == 1)
					continue;
				if (outError)
					*outError = [NSError errorWithDomain:NSURLErrorDomain
					                                code:(pr == -2 ? NSURLErrorCancelled : NSURLErrorTimedOut)
					                            userInfo:nil];
				return -1;
			}
			if (outError)
				*outError = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNetworkConnectionLost userInfo:nil];
			return -1;
		}
	}
}

#pragma mark - Request Serialization & Cookies

static NSData *TGReadRequestBody(NSURLRequest *request, NSError **outError) {
	if (request.HTTPBody.length)
		return request.HTTPBody;
	NSInputStream *stream = request.HTTPBodyStream;
	if (!stream)
		return nil;
	NSMutableData *out = [NSMutableData data];
	[stream open];
	uint8_t buf[16384];
	while ([stream hasBytesAvailable]){
		NSInteger n = [stream read:buf maxLength:sizeof(buf)];
		if (n > 0){
			if (out.length + (NSUInteger)n > kMaxRequestBody){
				[stream close];
				if (outError)
					*outError = [NSError errorWithDomain:NSURLErrorDomain
					                                code:NSURLErrorDataLengthExceedsMaximum
					                            userInfo:@{NSLocalizedDescriptionKey : @"Request body exceeds 16 MB limit"}];
				return nil;
			}
			[out appendBytes:buf length:(NSUInteger)n];
		} else if (n < 0){
			NSError *serr = stream.streamError;
			[stream close];
			if (outError)
				*outError = serr ?: [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCannotOpenFile userInfo:nil];
			return nil;
		} else {
			break;
		}
	}
	[stream close];
	return out;
}

static NSString *TGRequestTarget(NSURL *url) {
	// Extract path + query cleanly while preserving percent-encoding.
	NSString *abs = url.absoluteString ?: @"/";
	NSRange schemeEnd = [abs rangeOfString:@"://"];
	NSUInteger searchStart = (schemeEnd.location != NSNotFound) ? NSMaxRange(schemeEnd) : 0;
	NSRange slash = [abs rangeOfString:@"/" options:0 range:NSMakeRange(searchStart, abs.length - searchStart)];
	NSString *tail;
	if (slash.location == NSNotFound){
		NSRange q = [abs rangeOfString:@"?" options:0 range:NSMakeRange(searchStart, abs.length - searchStart)];
		tail = (q.location != NSNotFound) ? [@"/" stringByAppendingString:[abs substringFromIndex:q.location]] : @"/";
	} else {
		tail = [abs substringFromIndex:slash.location];
	}
	NSRange hash = [tail rangeOfString:@"#"];
	if (hash.location != NSNotFound)
		tail = [tail substringToIndex:hash.location];
	return tail.length ? tail : @"/";
}

static NSData *TGBuildHTTPRequestHead(NSURLRequest *request,
                                      uint16_t port,
                                      BOOL isHttps,
                                      NSUInteger bodyLength,
                                      NSHTTPCookieStorage *cookieStorage) {
	NSURL *url = request.URL;
	NSString *method = request.HTTPMethod.length ? request.HTTPMethod : @"GET";
	NSString *target = TGRequestTarget(url);
	NSString *host = url.host ?: @"";
	BOOL defaultPort = (isHttps && port == 443) || (!isHttps && port == 80);
	NSString *hostHeader = defaultPort ? host : [NSString stringWithFormat:@"%@:%u", host, (unsigned)port];

	NSMutableString *head = [NSMutableString stringWithCapacity:512];
	[head appendFormat:@"%@ %@ HTTP/1.1\r\n", method, target];
	[head appendFormat:@"Host: %@\r\n", hostHeader];

	NSDictionary *orig = request.allHTTPHeaderFields;
	BOOL hasUA = NO, hasAccept = NO, hasCookie = NO, hasAcceptEnc = NO;
	for (NSString *k in orig){
		NSString *kl = k.lowercaseString;
		if ([kl isEqualToString:@"host"] ||
		    [kl isEqualToString:@"connection"] ||
		    [kl isEqualToString:@"content-length"] ||
		    [kl isEqualToString:@"transfer-encoding"])
			continue;
		if ([kl isEqualToString:@"accept-encoding"]){
			// We only advertise gzip, deflate (not br/zstd) so we can decode it.
			hasAcceptEnc = YES;
			continue;
		}
		if ([kl isEqualToString:@"user-agent"]) hasUA = YES;
		if ([kl isEqualToString:@"accept"]) hasAccept = YES;
		if ([kl isEqualToString:@"cookie"]) hasCookie = YES;
		[head appendFormat:@"%@: %@\r\n", k, orig[k]];
	}
	(void)hasAcceptEnc;
	[head appendString:@"Accept-Encoding: gzip, deflate, br\r\n"];
	[head appendString:@"Connection: keep-alive\r\n"];
	if (!hasUA)
		[head appendString:@"User-Agent: Mozilla/5.0 (iPhone; CPU iPhone OS 12_5_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/12.1.2 Mobile/15E148 Safari/604.1\r\n"];
	if (!hasAccept)
		[head appendString:@"Accept: text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8\r\n"];

	if (!hasCookie && request.HTTPShouldHandleCookies && cookieStorage){
		NSArray *cookies = [cookieStorage cookiesForURL:url];
		if (cookies.count){
			NSDictionary *ch = [NSHTTPCookie requestHeaderFieldsWithCookies:cookies];
			NSString *cookieVal = ch[@"Cookie"];
			if (cookieVal.length)
				[head appendFormat:@"Cookie: %@\r\n", cookieVal];
		}
	}

	if (bodyLength > 0 || [method isEqualToString:@"POST"] || [method isEqualToString:@"PUT"]){
		[head appendFormat:@"Content-Length: %lu\r\n", (unsigned long)bodyLength];
	}
	[head appendString:@"\r\n"];
	return [head dataUsingEncoding:NSUTF8StringEncoding];
}

#pragma mark - Parser Bridge Context

typedef struct {
	__unsafe_unretained NSURL *url;
	__unsafe_unretained NSURLRequest *request;
	__unsafe_unretained NSHTTPCookieStorage *cookieStorage;
	BOOL followRedirects;
	__unsafe_unretained TGWebTLSResponseBlock onResponse;
	__unsafe_unretained TGWebTLSDataBlock onData;
	NSMutableURLRequest *__strong *redirectOut;
	int statusCode;
	int keepAlive;
	BOOL isRedirect;
	BOOL headersDelivered;
	uint64_t bytesReceived;
} tg_exchange_ctx_t;

static int TGOnHTTPHeaders(const tg_http_response_t *resp, void *vctx) {
	tg_exchange_ctx_t *ctx = (tg_exchange_ctx_t *)vctx;
	ctx->statusCode = resp->status_code;
	ctx->keepAlive = resp->keep_alive;
	ctx->isRedirect = tg_http_response_is_redirect(resp) != 0;

	// Apply Set-Cookie headers individually so comma-containing Expires dates are not mangled.
	NSMutableDictionary *hdrDict = [NSMutableDictionary dictionaryWithCapacity:resp->header_count];
	NSString *location = nil;
	BOOL decodedBody = (resp->encoding != TG_HTTP_ENC_IDENTITY);

	for (size_t i = 0; i < resp->header_count; i++){
		const tg_http_header_t *h = &resp->headers[i];
		NSString *name = [[NSString alloc] initWithBytes:h->name length:h->name_len encoding:NSISOLatin1StringEncoding];
		NSString *val = [[NSString alloc] initWithBytes:h->value length:h->value_len encoding:NSISOLatin1StringEncoding];
		if (!name || !val)
			continue;
		NSString *lower = name.lowercaseString;
		if ([lower isEqualToString:@"set-cookie"] && ctx->request.HTTPShouldHandleCookies && ctx->cookieStorage){
			NSArray *cookies = [NSHTTPCookie cookiesWithResponseHeaderFields:@{@"Set-Cookie" : val} forURL:ctx->url];
			if (cookies.count)
				[ctx->cookieStorage setCookies:cookies forURL:ctx->url mainDocumentURL:ctx->request.mainDocumentURL ?: ctx->url];
		}
		if ([lower isEqualToString:@"location"] && !location)
			location = val;
		// Strip Content-Encoding and compressed Content-Length when we gunzip in-flight.
		if (decodedBody && ([lower isEqualToString:@"content-encoding"] || [lower isEqualToString:@"content-length"]))
			continue;
		if ([lower isEqualToString:@"transfer-encoding"])
			continue;
		NSString *existing = hdrDict[name];
		if (existing && ![lower isEqualToString:@"set-cookie"])
			hdrDict[name] = [NSString stringWithFormat:@"%@, %@", existing, val];
		else
			hdrDict[name] = val;
	}

	NSMutableURLRequest *redirectReq = nil;
	if (ctx->isRedirect && location.length){
		redirectReq = [TGWebTLSClient redirectRequestForRequest:ctx->request
		                                             statusCode:resp->status_code
		                                               location:location];
		if (ctx->redirectOut)
			*ctx->redirectOut = redirectReq;
	}

	if (ctx->followRedirects && redirectReq){
		// Suppress intermediate redirect delivery; caller loop will follow it.
		return 0;
	}

	NSString *ver = [NSString stringWithFormat:@"HTTP/%d.%d", resp->http_major, resp->http_minor];
	NSHTTPURLResponse *httpResp = [[NSHTTPURLResponse alloc] initWithURL:ctx->url
	                                                          statusCode:resp->status_code
	                                                         HTTPVersion:ver
	                                                        headerFields:hdrDict];
	ctx->headersDelivered = YES;
	if (ctx->onResponse){
		if (!ctx->onResponse(httpResp, redirectReq))
			return -1;
	}
	return 0;
}

static int TGOnHTTPBody(const uint8_t *data, size_t len, void *vctx) {
	tg_exchange_ctx_t *ctx = (tg_exchange_ctx_t *)vctx;
	ctx->bytesReceived += len;
	if (ctx->followRedirects && ctx->isRedirect)
		return 0;
	if (ctx->onData){
		if (!ctx->onData(data, len))
			return -1;
	}
	return 0;
}

#pragma mark - TGWebTLSClient

@implementation TGWebTLSClient

+ (void)setCustomCAPath:(NSString *)pemPath {
	pthread_mutex_lock(&gCtxLock);
	gCustomCAPath = [pemPath copy];
	if (gSharedCtx){
		SSL_CTX_free(gSharedCtx);
		gSharedCtx = NULL;
	}
	pthread_mutex_unlock(&gCtxLock);
	[self clearConnectionPool];
}

+ (NSString *)effectiveCAPath {
	pthread_mutex_lock(&gCtxLock);
	NSString *p = [TGResolveCAPathLocked() copy];
	pthread_mutex_unlock(&gCtxLock);
	return p;
}

+ (void)clearConnectionPool {
	pthread_mutex_lock(&gPoolLock);
	for (int i = 0; i < gPoolCount; i++)
		TGCloseConn(&gPool[i]);
	gPoolCount = 0;
	pthread_mutex_unlock(&gPoolLock);
}

+ (NSUInteger)pooledConnectionCount {
	pthread_mutex_lock(&gPoolLock);
	NSUInteger n = (NSUInteger)gPoolCount;
	pthread_mutex_unlock(&gPoolLock);
	return n;
}

+ (NSMutableURLRequest *)redirectRequestForRequest:(NSURLRequest *)request
                                        statusCode:(NSInteger)statusCode
                                          location:(NSString *)location {
	if (!location.length || !request.URL)
		return nil;
	NSURL *target = [NSURL URLWithString:location relativeToURL:request.URL];
	target = target.absoluteURL;
	if (!target)
		return nil;
	NSString *scheme = target.scheme.lowercaseString;
	if (![scheme isEqualToString:@"http"] && ![scheme isEqualToString:@"https"])
		return nil;

	NSMutableURLRequest *next = [request mutableCopy];
	next.URL = target;

	// Strip sensitive headers on cross-origin redirect.
	BOOL sameOrigin = [target.scheme.lowercaseString isEqualToString:request.URL.scheme.lowercaseString] &&
	                  [target.host.lowercaseString isEqualToString:request.URL.host.lowercaseString] &&
	                  ((target.port ?: @0).integerValue == (request.URL.port ?: @0).integerValue);
	if (!sameOrigin){
		[next setValue:nil forHTTPHeaderField:@"Authorization"];
		[next setValue:nil forHTTPHeaderField:@"Cookie"];
	}

	NSString *method = request.HTTPMethod.uppercaseString ?: @"GET";
	if ((statusCode == 301 || statusCode == 302) && [method isEqualToString:@"POST"]){
		next.HTTPMethod = @"GET";
		next.HTTPBody = nil;
		next.HTTPBodyStream = nil;
		[next setValue:nil forHTTPHeaderField:@"Content-Type"];
		[next setValue:nil forHTTPHeaderField:@"Content-Length"];
	} else if (statusCode == 303 && ![method isEqualToString:@"GET"] && ![method isEqualToString:@"HEAD"]){
		next.HTTPMethod = @"GET";
		next.HTTPBody = nil;
		next.HTTPBodyStream = nil;
		[next setValue:nil forHTTPHeaderField:@"Content-Type"];
		[next setValue:nil forHTTPHeaderField:@"Content-Length"];
	}
	return next;
}

+ (NSError *)executeSingleRequest:(NSURLRequest *)request
                  followRedirects:(BOOL)followRedirects
                    cookieStorage:(NSHTTPCookieStorage *)cookieStorage
                       cancelFlag:(volatile int32_t *)cancelFlag
                       onResponse:(TGWebTLSResponseBlock)onResponse
                           onData:(TGWebTLSDataBlock)onData
                      redirectOut:(NSMutableURLRequest **)redirectOut
                          metrics:(TGWebTLSMetrics *)outMetrics {
	NSURL *url = request.URL;
	NSString *scheme = url.scheme.lowercaseString;
	BOOL isHttps = [scheme isEqualToString:@"https"];
	if (!isHttps && ![scheme isEqualToString:@"http"]){
		return [NSError errorWithDomain:NSURLErrorDomain
		                           code:NSURLErrorUnsupportedURL
		                       userInfo:@{NSLocalizedDescriptionKey : @"Unsupported URL scheme"}];
	}
	NSString *host = url.host;
	if (!host.length){
		return [NSError errorWithDomain:NSURLErrorDomain
		                           code:NSURLErrorBadURL
		                       userInfo:@{NSLocalizedDescriptionKey : @"Missing host"}];
	}
	uint16_t port = url.port ? (uint16_t)url.port.unsignedShortValue : (isHttps ? 443 : 80);

	NSError *bodyErr = nil;
	NSData *body = TGReadRequestBody(request, &bodyErr);
	if (bodyErr)
		return bodyErr;

	NSData *head = TGBuildHTTPRequestHead(request, port, isHttps, body.length, cookieStorage);
	BOOL isHeadMethod = [request.HTTPMethod.uppercaseString isEqualToString:@"HEAD"];
	const char *hostCStr = host.UTF8String;

	// Try up to 2 attempts if the first used a stale pooled connection.
	for (int attempt = 0; attempt < 2; attempt++){
		double startSec = TGMonotonicSec();
		tg_conn_t conn;
		memset(&conn, 0, sizeof(conn));
		conn.fd = -1;
		BOOL reused = NO;
		NSError *err = nil;

		if (attempt == 0 && TGCheckoutPooledConn(isHttps ? 1 : 0, hostCStr, port, &conn)){
			reused = YES;
		} else {
			if (!TGOpenConnection(isHttps ? 1 : 0, hostCStr, port, cancelFlag, &conn, &err))
				return err;
		}

		if (TGConnWriteAll(&conn, head.bytes, head.length, cancelFlag, &err) != 0 ||
		    (body.length > 0 && TGConnWriteAll(&conn, body.bytes, body.length, cancelFlag, &err) != 0)){
			TGCloseConn(&conn);
			if (reused && !TGIsCancelled(cancelFlag))
				continue; // Stale keep-alive socket: retry once on fresh connection.
			return err;
		}

		NSMutableURLRequest *redir = nil;
		tg_exchange_ctx_t ctx;
		memset(&ctx, 0, sizeof(ctx));
		ctx.url = url;
		ctx.request = request;
		ctx.cookieStorage = cookieStorage;
		ctx.followRedirects = followRedirects;
		ctx.onResponse = onResponse;
		ctx.onData = onData;
		ctx.redirectOut = &redir;

		tg_http_parser_t *parser = tg_http_parser_new(isHeadMethod ? 1 : 0,
		                                              TGOnHTTPHeaders,
		                                              TGOnHTTPBody,
		                                              &ctx);
		if (!parser){
			TGCloseConn(&conn);
			return [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorUnknown userInfo:nil];
		}

		uint8_t buf[16384];
		BOOL gotFirstByte = NO;
		int64_t ttfbMs = 0;
		tg_http_status_t pst = TG_HTTP_OK;

		while (pst == TG_HTTP_OK){
			ssize_t n = TGConnReadSome(&conn, buf, sizeof(buf), cancelFlag, &err);
			if (n < 0)
				break;
			if (n == 0){
				pst = tg_http_parser_eof(parser);
				break;
			}
			if (!gotFirstByte){
				gotFirstByte = YES;
				ttfbMs = (int64_t)((TGMonotonicSec() - startSec) * 1000.0);
			}
			pst = tg_http_parser_feed(parser, buf, (size_t)n);
		}
		tg_http_parser_free(parser);

		if (pst == TG_HTTP_DONE && !err){
			if (ctx.keepAlive && !TGIsCancelled(cancelFlag))
				TGReturnConnToPool(&conn);
			else
				TGCloseConn(&conn);
			if (redirectOut)
				*redirectOut = redir;
			if (outMetrics){
				outMetrics->ttfbMs = ttfbMs;
				outMetrics->bytesReceived = ctx.bytesReceived;
				outMetrics->statusCode = ctx.statusCode;
				outMetrics->reusedConnection = reused;
			}
			return nil;
		}

		TGCloseConn(&conn);
		// Retry once if a reused keep-alive connection closed before any bytes arrived.
		if (reused && !gotFirstByte && !TGIsCancelled(cancelFlag))
			continue;

		if (err)
			return err;
		if (pst == TG_HTTP_ERR_ABORT)
			return [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil];
		return [NSError errorWithDomain:NSURLErrorDomain
		                           code:NSURLErrorCannotParseResponse
		                       userInfo:@{NSLocalizedDescriptionKey : @"Malformed HTTP response"}];
	}

	return [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNetworkConnectionLost userInfo:nil];
}

+ (NSError *)executeRequest:(NSURLRequest *)request
            followRedirects:(BOOL)followRedirects
               maxRedirects:(NSUInteger)maxRedirects
              cookieStorage:(NSHTTPCookieStorage *)cookieStorage
                 cancelFlag:(volatile int32_t *)cancelFlag
                 onResponse:(TGWebTLSResponseBlock)onResponse
                     onData:(TGWebTLSDataBlock)onData
                    metrics:(TGWebTLSMetrics *)outMetrics {
	if (!cookieStorage)
		cookieStorage = [NSHTTPCookieStorage sharedHTTPCookieStorage];

	NSURLRequest *current = request;
	NSUInteger hops = 0;

	for (;;){
		NSMutableURLRequest *redirect = nil;
		NSError *err = [self executeSingleRequest:current
		                          followRedirects:followRedirects
		                            cookieStorage:cookieStorage
		                               cancelFlag:cancelFlag
		                               onResponse:onResponse
		                                   onData:onData
		                              redirectOut:&redirect
		                                  metrics:outMetrics];
		if (err || !followRedirects || !redirect)
			return err;

		hops++;
		if (hops > maxRedirects){
			return [NSError errorWithDomain:NSURLErrorDomain
			                           code:NSURLErrorHTTPTooManyRedirects
			                       userInfo:@{NSLocalizedDescriptionKey : @"Too many HTTP redirects"}];
		}
		current = redirect;
	}
}

static NSString *TGParseContentDispositionFilename(NSString *cd) {
	if (!cd.length)
		return nil;
	NSRange r = [cd rangeOfString:@"filename=" options:NSCaseInsensitiveSearch];
	if (r.location == NSNotFound)
		return nil;
	NSString *tail = [cd substringFromIndex:NSMaxRange(r)];
	tail = [tail stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
	if ([tail hasPrefix:@"\""]){
		tail = [tail substringFromIndex:1];
		NSRange endQ = [tail rangeOfString:@"\""];
		if (endQ.location != NSNotFound)
			tail = [tail substringToIndex:endQ.location];
	} else {
		NSRange semi = [tail rangeOfString:@";"];
		if (semi.location != NSNotFound)
			tail = [tail substringToIndex:semi.location];
	}
	return tail.lastPathComponent.length ? tail.lastPathComponent : nil;
}

+ (NSError *)downloadURL:(NSURL *)url
                  toPath:(NSString *)destPath
              cancelFlag:(volatile int32_t *)cancelFlag
              onProgress:(void (^)(uint64_t received, int64_t expected))onProgress
           suggestedName:(NSString **)outFilename {
	if (!url || !destPath.length){
		return [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadURL userInfo:nil];
	}
	NSString *dir = [destPath stringByDeletingLastPathComponent];
	[[NSFileManager defaultManager] createDirectoryAtPath:dir
	                          withIntermediateDirectories:YES
	                                           attributes:nil
	                                                error:nil];

	__block FILE *fp = NULL;
	__block uint64_t total = 0;
	__block int64_t expected = -1;
	__block NSString *fname = nil;
	__block NSError *ioErr = nil;

	NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
	req.HTTPMethod = @"GET";

	NSError *err = [self executeRequest:req
	                    followRedirects:YES
	                       maxRedirects:TGWebTLSMaxRedirects
	                      cookieStorage:nil
	                         cancelFlag:cancelFlag
	                         onResponse:^BOOL(NSHTTPURLResponse *response, NSURLRequest *redirectRequest){
		if (response.statusCode < 200 || response.statusCode >= 300){
			ioErr = [NSError errorWithDomain:NSURLErrorDomain
			                            code:NSURLErrorBadServerResponse
			                        userInfo:@{NSLocalizedDescriptionKey :
			                                   [NSString stringWithFormat:@"HTTP %ld", (long)response.statusCode]}];
			return NO;
		}
		expected = response.expectedContentLength;
		for (NSString *k in response.allHeaderFields){
			if ([k.lowercaseString isEqualToString:@"content-disposition"]){
				fname = TGParseContentDispositionFilename(response.allHeaderFields[k]);
				break;
			}
		}
		fp = fopen(destPath.fileSystemRepresentation, "wb");
		if (!fp){
			ioErr = [NSError errorWithDomain:NSURLErrorDomain
			                            code:NSURLErrorCannotCreateFile
			                        userInfo:@{NSLocalizedDescriptionKey : @"Cannot create download file"}];
			return NO;
		}
		return YES;
	} onData:^BOOL(const uint8_t *bytes, size_t length){
		if (!fp)
			return NO;
		if (fwrite(bytes, 1, length, fp) != length){
			ioErr = [NSError errorWithDomain:NSURLErrorDomain
			                            code:NSURLErrorCannotWriteToFile
			                        userInfo:@{NSLocalizedDescriptionKey : @"Disk write failed"}];
			return NO;
		}
		total += length;
		if (onProgress)
			onProgress(total, expected);
		return YES;
	} metrics:NULL];

	if (fp){
		fclose(fp);
		fp = NULL;
	}
	if (ioErr || err){
		[[NSFileManager defaultManager] removeItemAtPath:destPath error:nil];
		return ioErr ?: err;
	}
	if (outFilename)
		*outFilename = fname.length ? fname : (url.lastPathComponent.length ? url.lastPathComponent : @"download");
	return nil;
}

@end
