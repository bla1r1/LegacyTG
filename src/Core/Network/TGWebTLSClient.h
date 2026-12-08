//
// TGWebTLSClient.h - OpenSSL 1.1.1w TLS 1.2/1.3 + HTTP/1.1 client with
// keep-alive connection pooling, certificate verification against the bundled
// Mozilla CA store, cookie integration, and streaming response delivery.
//
// Pure Foundation + OpenSSL + POSIX sockets; no UIKit.
//
#import <Foundation/Foundation.h>

extern NSString * const TGWebTLSErrorDomain;
extern const NSUInteger TGWebTLSMaxRedirects;

typedef struct {
	int64_t ttfbMs;
	uint64_t bytesReceived;
	int statusCode;
	BOOL reusedConnection;
} TGWebTLSMetrics;

/// Called when response headers are parsed. Return NO to abort the transfer.
/// When `followRedirects` is NO and the server responded with a 3xx redirect,
/// `redirectRequest` is non-nil and the caller should handle the redirect.
typedef BOOL (^TGWebTLSResponseBlock)(NSHTTPURLResponse *response,
                                      NSURLRequest *redirectRequest);

/// Called for each decoded (dechunked, gunzipped) body chunk. Return NO to abort.
typedef BOOL (^TGWebTLSDataBlock)(const uint8_t *bytes, size_t length);

@interface TGWebTLSClient : NSObject

/// Override the CA bundle path (used by host tests to inject a test root CA).
/// Pass nil to restore the bundled `cacert.pem`.
+ (void)setCustomCAPath:(NSString *)pemPath;
+ (NSString *)effectiveCAPath;

/// Close and discard all idle pooled connections (e.g. on memory warning).
+ (void)clearConnectionPool;

/// Number of currently pooled idle connections (for diagnostics/tests).
+ (NSUInteger)pooledConnectionCount;

/// Build a redirect request for `location` relative to `request.URL` following
/// RFC 7231 method/body semantics (301/302/303 -> GET without body; 307/308 preserve).
+ (NSMutableURLRequest *)redirectRequestForRequest:(NSURLRequest *)request
                                        statusCode:(NSInteger)statusCode
                                          location:(NSString *)location;

/// Execute an HTTP/1.1 or HTTPS (TLS 1.2–1.3) request synchronously on the
/// caller's thread (always call off the main thread).
///
/// `cancelFlag`: optional pointer to an atomic int32_t; setting it non-zero
/// aborts the connection promptly.
/// `cookieStorage`: optional; defaults to `[NSHTTPCookieStorage sharedHTTPCookieStorage]`.
/// Returns nil on success, or an NSError (NSURLErrorDomain) on failure.
+ (NSError *)executeRequest:(NSURLRequest *)request
            followRedirects:(BOOL)followRedirects
               maxRedirects:(NSUInteger)maxRedirects
              cookieStorage:(NSHTTPCookieStorage *)cookieStorage
                 cancelFlag:(volatile int32_t *)cancelFlag
                 onResponse:(TGWebTLSResponseBlock)onResponse
                     onData:(TGWebTLSDataBlock)onData
                    metrics:(TGWebTLSMetrics *)outMetrics;

/// Stream a file download (following up to 10 redirects, e.g. GitHub Releases)
/// directly to `destPath` without buffering the whole file in RAM.
+ (NSError *)downloadURL:(NSURL *)url
                  toPath:(NSString *)destPath
              cancelFlag:(volatile int32_t *)cancelFlag
              onProgress:(void (^)(uint64_t received, int64_t expected))onProgress
           suggestedName:(NSString **)outFilename;

@end
