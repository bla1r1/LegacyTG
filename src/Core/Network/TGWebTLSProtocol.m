//
// TGWebTLSProtocol.m - Scoped NSURLProtocol backed by TGWebTLSClient.
//
#import "TGWebTLSProtocol.h"
#import "TGWebTLSClient.h"
#import "TGWebCompat.h"
#import "TGCapabilities.h"

#include <pthread.h>

NSString * const TGWebTLSRequestMarkerKey = @"org.legacytg.webtls.marked";
NSString * const TGWebTLSRedirectCountKey = @"org.legacytg.webtls.redirects";

static const NSInteger kMaxConcurrentWebRequests = 6;

static pthread_mutex_t gSessionLock = PTHREAD_MUTEX_INITIALIZER;
static NSInteger gActiveSessionCount = 0;
static NSMutableSet *gActiveDocumentURLs = nil;
static NSMutableSet *gActiveDocumentHosts = nil;
static BOOL gRegistered = NO;

/// Requests wait in the queue and not in a thread: 64 of them blocked on a
/// semaphore used up GCD's pool and nothing else in the app could run.
static NSOperationQueue *TGWebTLSWorkQueue(void) {
	static NSOperationQueue *q = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		q = [[NSOperationQueue alloc] init];
		q.name = @"org.legacytg.webtls";
		q.maxConcurrentOperationCount = kMaxConcurrentWebRequests;
	});
	return q;
}

static NSString *TGNormalizeDocKey(NSURL *url) {
	if (!url)
		return nil;
	NSString *abs = url.absoluteString;
	if (!abs.length)
		return nil;
	NSRange hash = [abs rangeOfString:@"#"];
	if (hash.location != NSNotFound)
		abs = [abs substringToIndex:hash.location];
	while (abs.length > 1 && [abs hasSuffix:@"/"])
		abs = [abs substringToIndex:abs.length - 1];
	return abs;
}

@implementation TGWebTLSProtocol {
	volatile int32_t _cancelled;
	BOOL _redirected;
	NSThread *_clientThread;
	NSArray *_clientModes;
}

+ (void)registerIfNeeded {
	if (![TGCapabilities usesWebProtocol])
		return;
	pthread_mutex_lock(&gSessionLock);
	if (!gRegistered){
		[NSURLProtocol registerClass:self];
		gRegistered = YES;
	}
	pthread_mutex_unlock(&gSessionLock);
}

+ (void)registerForTesting {
	pthread_mutex_lock(&gSessionLock);
	if (!gRegistered){
		[NSURLProtocol registerClass:self];
		gRegistered = YES;
	}
	pthread_mutex_unlock(&gSessionLock);
}

+ (void)unregisterForTesting {
	pthread_mutex_lock(&gSessionLock);
	if (gRegistered){
		[NSURLProtocol unregisterClass:self];
		gRegistered = NO;
	}
	[gActiveDocumentURLs removeAllObjects];
	[gActiveDocumentHosts removeAllObjects];
	gActiveSessionCount = 0;
	pthread_mutex_unlock(&gSessionLock);
}

+ (NSMutableURLRequest *)markedRequestForURL:(NSURL *)url {
	NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
	if ([TGCapabilities usesWebProtocol])
		[self markRequest:req];
	return req;
}

+ (void)markRequest:(NSMutableURLRequest *)request {
	if (!request)
		return;
	[NSURLProtocol setProperty:@YES forKey:TGWebTLSRequestMarkerKey inRequest:request];
	[self registerActiveDocumentURL:request.URL];
}

+ (void)beginWebViewSession {
	pthread_mutex_lock(&gSessionLock);
	gActiveSessionCount++;
	if (!gActiveDocumentURLs)
		gActiveDocumentURLs = [NSMutableSet set];
	if (!gActiveDocumentHosts)
		gActiveDocumentHosts = [NSMutableSet set];
	pthread_mutex_unlock(&gSessionLock);
}

+ (void)endWebViewSession {
	pthread_mutex_lock(&gSessionLock);
	if (gActiveSessionCount > 0)
		gActiveSessionCount--;
	if (gActiveSessionCount == 0){
		[gActiveDocumentURLs removeAllObjects];
		[gActiveDocumentHosts removeAllObjects];
	}
	pthread_mutex_unlock(&gSessionLock);
}

+ (void)registerActiveDocumentURL:(NSURL *)url {
	NSString *key = TGNormalizeDocKey(url);
	NSString *host = url.host.lowercaseString;
	if (!key.length)
		return;
	pthread_mutex_lock(&gSessionLock);
	if (!gActiveDocumentURLs)
		gActiveDocumentURLs = [NSMutableSet set];
	if (!gActiveDocumentHosts)
		gActiveDocumentHosts = [NSMutableSet set];
	// Cap tracked document URLs so a long browsing session never grows unbounded.
	if (gActiveDocumentURLs.count > 256)
		[gActiveDocumentURLs removeAllObjects];
	if (gActiveDocumentHosts.count > 128)
		[gActiveDocumentHosts removeAllObjects];
	[gActiveDocumentURLs addObject:key];
	if (host.length)
		[gActiveDocumentHosts addObject:host];
	pthread_mutex_unlock(&gSessionLock);
}

+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
	NSString *scheme = request.URL.scheme.lowercaseString;
	if (![scheme isEqualToString:@"http"] && ![scheme isEqualToString:@"https"])
		return NO;

	if ([[NSURLProtocol propertyForKey:TGWebTLSRequestMarkerKey inRequest:request] boolValue])
		return YES;

	// Subresources (CSS, JS, images, fonts, XHR, iframes) issued by our UIWebView
	// do not copy custom NSURLProtocol properties, and on iOS 6 may normalize
	// trailing slashes, navigate via history.pushState, or omit mainDocumentURL
	// for CSS url(...) fetches while carrying UIWebView's AppleWebKit User-Agent.
	NSString *docKey = TGNormalizeDocKey(request.mainDocumentURL);
	NSString *docHost = request.mainDocumentURL.host.lowercaseString;
	NSString *ua = [request valueForHTTPHeaderField:@"User-Agent"];
	BOOL isWebKitUA = (ua.length > 0 && [ua rangeOfString:@"AppleWebKit"].location != NSNotFound);

	pthread_mutex_lock(&gSessionLock);
	BOOL active = (gActiveSessionCount > 0);
	BOOL matched = NO;
	if (active){
		if (docKey.length && [gActiveDocumentURLs containsObject:docKey])
			matched = YES;
		else if (docHost.length && [gActiveDocumentHosts containsObject:docHost])
			matched = YES;
		else if (isWebKitUA)
			matched = YES;
	}
	pthread_mutex_unlock(&gSessionLock);
	return matched;
}

+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {
	return request;
}

/// The client may be called only on the thread that started the load. That is
/// also where stopLoading comes, so a stopped load can no longer reach a client
/// WebKit has freed, which crashed when the browser closed mid-page.
- (void)tellClient:(void (^)(id<NSURLProtocolClient> client))call {
	[self performSelector:@selector(runOnClientThread:) onThread:_clientThread
			withObject:[call copy] waitUntilDone:NO modes:_clientModes];
}

- (void)runOnClientThread:(void (^)(id<NSURLProtocolClient> client))call {
	if (__sync_fetch_and_add(&_cancelled, 0) == 0)
		call(self.client);
}

- (void)tellClientData:(NSData *)data {
	[self tellClient:^(id<NSURLProtocolClient> client){
		[client URLProtocol:self didLoadData:data];
	}];
}

- (void)tellClientError:(NSError *)error {
	[self tellClient:^(id<NSURLProtocolClient> client){
		[client URLProtocol:self didFailWithError:error];
	}];
}

- (void)startLoading {
	_cancelled = 0;
	_redirected = NO;
	_clientThread = [NSThread currentThread];
	NSString *mode = [NSRunLoop currentRunLoop].currentMode;
	_clientModes = mode && ![mode isEqualToString:NSDefaultRunLoopMode]
			? @[NSDefaultRunLoopMode, mode] : @[NSDefaultRunLoopMode];

	NSURLRequest *req = self.request;
	NSUInteger redirectCount = [[NSURLProtocol propertyForKey:TGWebTLSRedirectCountKey
	                                                inRequest:req] unsignedIntegerValue];
	BOOL isMainDoc = (!req.mainDocumentURL ||
	                  [req.URL.absoluteString isEqualToString:req.mainDocumentURL.absoluteString]);

	[TGWebTLSWorkQueue() addOperationWithBlock:^{
		if (__sync_fetch_and_add(&self->_cancelled, 0) != 0)
			return;

		__block NSError *redirectLimitError = nil;
		__block int compatKind = 0; // 1=HTML, 2=CSS, 3=JS, 4=WOFF2
		__block size_t compatCap = 0;
		__block NSMutableData *compatBuf = nil;
		BOOL compatOn = [TGCapabilities webCompatEnabled];
		BOOL woff2On = [TGCapabilities needsWoff2Transcode];
		int effectiveVer = [TGCapabilities effectiveWebKitVersionX100];
		tg_web_compat_set_ios_version(effectiveVer);
		tg_web_compat_set_woff2_rewrite(woff2On ? 1 : 0);
		TGWebTLSMetrics metrics;
		memset(&metrics, 0, sizeof(metrics));

		NSError *err = [TGWebTLSClient executeRequest:req
		                              followRedirects:NO
		                                 maxRedirects:TGWebTLSMaxRedirects
		                                cookieStorage:nil
		                                   cancelFlag:&self->_cancelled
		                                   onResponse:^BOOL(NSHTTPURLResponse *response,
		                                                    NSURLRequest *redirectRequest){
			if (__sync_fetch_and_add(&self->_cancelled, 0) != 0)
				return NO;
			if (redirectRequest){
				if (redirectCount >= TGWebTLSMaxRedirects){
					redirectLimitError = [NSError errorWithDomain:NSURLErrorDomain
					                                         code:NSURLErrorHTTPTooManyRedirects
					                                     userInfo:@{NSLocalizedDescriptionKey : @"Too many HTTP redirects"}];
					return NO;
				}
				NSMutableURLRequest *next = [redirectRequest mutableCopy];
				[TGWebTLSProtocol markRequest:next];
				[NSURLProtocol setProperty:@(redirectCount + 1)
				                    forKey:TGWebTLSRedirectCountKey
				                 inRequest:next];
				self->_redirected = YES;
				[self tellClient:^(id<NSURLProtocolClient> client){
					[client URLProtocol:self wasRedirectedToRequest:next redirectResponse:response];
				}];
				return NO;
			}
			NSHTTPURLResponse *deliveredResp = response;
			if (compatOn && response.statusCode == 200){
				NSString *mime = response.MIMEType.lowercaseString ?: @"";
				if ([mime isEqualToString:@"text/html"] || [mime isEqualToString:@"application/xhtml+xml"]){
					compatKind = 1;
					compatCap = TG_WEB_COMPAT_MAX_HTML_BYTES;
				} else if ([mime isEqualToString:@"text/css"]){
					compatKind = 2;
					compatCap = TG_WEB_COMPAT_MAX_CSS_BYTES;
				} else if ([mime isEqualToString:@"application/javascript"] ||
				           [mime isEqualToString:@"text/javascript"] ||
				           [mime isEqualToString:@"application/x-javascript"]){
					compatKind = 3;
					compatCap = TG_WEB_COMPAT_MAX_JS_BYTES;
				} else if (woff2On &&
				           ([mime isEqualToString:@"font/woff2"] ||
				            [mime isEqualToString:@"application/font-woff2"] ||
				            [req.URL.path.lowercaseString hasSuffix:@".woff2"])){
					compatKind = 4;
					compatCap = TG_WEB_COMPAT_MAX_WOFF2_IN_BYTES;
				}
				if (compatKind != 0){
					compatBuf = [NSMutableData data];
					// Rewritten body length differs from original Content-Length.
					NSMutableDictionary *hdrs = [response.allHeaderFields mutableCopy] ?: [NSMutableDictionary dictionary];
					for (NSString *k in [hdrs.allKeys copy]){
						NSString *kl = k.lowercaseString;
						if ([kl isEqualToString:@"content-length"] ||
						    (compatKind == 4 && [kl isEqualToString:@"content-type"]))
							[hdrs removeObjectForKey:k];
					}
					if (compatKind == 4)
						hdrs[@"Content-Type"] = @"font/ttf";
					deliveredResp = [[NSHTTPURLResponse alloc] initWithURL:response.URL
					                                            statusCode:response.statusCode
					                                           HTTPVersion:@"HTTP/1.1"
					                                          headerFields:hdrs];
				}
			}
			// Do not persist rewritten CSS across launches on iOS < 10: cross-stylesheet
			// var(--x) resolution depends on theme sheets (e.g. light.css) passing through
			// TGWebCompatCSS to populate the shared token cache.
			NSURLCacheStoragePolicy cachePolicy = (compatKind == 2 && effectiveVer < 1000)
				? NSURLCacheStorageNotAllowed
				: NSURLCacheStorageAllowed;
			[self tellClient:^(id<NSURLProtocolClient> client){
				[client URLProtocol:self
				 didReceiveResponse:deliveredResp
				 cacheStoragePolicy:cachePolicy];
			}];
			return YES;
		} onData:^BOOL(const uint8_t *bytes, size_t length){
			if (__sync_fetch_and_add(&self->_cancelled, 0) != 0)
				return NO;
			if (length > 0){
				if (compatKind != 0){
					if (compatBuf.length + length <= compatCap){
						[compatBuf appendBytes:bytes length:length];
						return YES;
					}
					// Exceeds rewrite ceiling: flush buffered bytes and stream untouched.
					if (compatBuf.length > 0)
						[self tellClientData:compatBuf];
					compatBuf = nil;
					compatKind = 0;
				}
				NSData *chunk = [NSData dataWithBytes:bytes length:length];
				[self tellClientData:chunk];
			}
			return YES;
		} metrics:&metrics];

		if (__sync_fetch_and_add(&self->_cancelled, 0) != 0)
			return;
		if (self->_redirected)
			return;
		if (redirectLimitError){
			[self tellClientError:redirectLimitError];
			return;
		}
		if (err){
			NSLog(@"TGWebTLS: FAIL %@ err=%ld (%@)", req.URL.absoluteString, (long)err.code, err.localizedDescription);
			[self tellClientError:err];
			return;
		}
		if (compatKind != 0 && compatBuf.length > 0){
			if (compatKind == 4){
				uint8_t *ttf = NULL;
				size_t ttfLen = 0;
				if (tg_web_woff2_to_ttf((const uint8_t *)compatBuf.bytes, compatBuf.length, &ttf, &ttfLen)){
					NSData *outData = [NSData dataWithBytesNoCopy:ttf length:ttfLen freeWhenDone:YES];
					[self tellClientData:outData];
				} else {
					[self tellClientData:compatBuf];
				}
			} else {
				size_t outLen = 0;
				char *rewritten = NULL;
				if (compatKind == 1)
					rewritten = tg_web_rewrite_html((const char *)compatBuf.bytes, compatBuf.length, &outLen);
				else if (compatKind == 2)
					rewritten = tg_web_rewrite_css((const char *)compatBuf.bytes, compatBuf.length, &outLen);
				else if (compatKind == 3)
					rewritten = tg_web_rewrite_js((const char *)compatBuf.bytes, compatBuf.length, &outLen);
				if (rewritten){
					NSData *outData = [NSData dataWithBytesNoCopy:rewritten length:outLen freeWhenDone:YES];
					[self tellClientData:outData];
				} else {
					[self tellClientData:compatBuf];
				}
			}
			compatBuf = nil;
		}
		if (isMainDoc)
			NSLog(@"TGWebTLS: %d %@ ttfb=%lldms bytes=%llu reused=%d",
			      metrics.statusCode, req.URL.host, metrics.ttfbMs,
			      (unsigned long long)metrics.bytesReceived, metrics.reusedConnection ? 1 : 0);
		[self tellClient:^(id<NSURLProtocolClient> client){
			[client URLProtocolDidFinishLoading:self];
		}];
	}];
}

- (void)stopLoading {
	__sync_fetch_and_or(&_cancelled, 1);
}

@end
