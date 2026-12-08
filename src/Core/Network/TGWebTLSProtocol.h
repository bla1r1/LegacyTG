//
// TGWebTLSProtocol.h - Scoped NSURLProtocol that routes HTTP/HTTPS requests
// from our in-app UIWebViews through TGWebTLSClient (OpenSSL 1.1.1w TLS 1.2/1.3)
// on iOS 6-8, while leaving TDLib and all other requests on their own paths.
//
// Pure Foundation; no UIKit.
//
#import <Foundation/Foundation.h>

extern NSString * const TGWebTLSRequestMarkerKey;
extern NSString * const TGWebTLSRedirectCountKey;

@interface TGWebTLSProtocol : NSURLProtocol

/// Register this protocol class when the OS needs our TLS stack (iOS < 9).
/// Safe to call multiple times; no-op on iOS 9+.
+ (void)registerIfNeeded;

/// Explicit registration hooks for host tests on macOS.
+ (void)registerForTesting;
+ (void)unregisterForTesting;

/// Mark an outgoing request so TGWebTLSProtocol handles it (and tracks its URL
/// so subresources loaded by the same UIWebView also pass through).
+ (NSMutableURLRequest *)markedRequestForURL:(NSURL *)url;
+ (void)markRequest:(NSMutableURLRequest *)request;

/// Track active UIWebView sessions so subresources with matching mainDocumentURL
/// are routed through our TLS stack and cleaned up when all webviews close.
+ (void)beginWebViewSession;
+ (void)endWebViewSession;
+ (void)registerActiveDocumentURL:(NSURL *)url;

@end
