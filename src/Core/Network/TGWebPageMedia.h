//
// TGWebPageMedia.h - the pictures and videos of a web page, for the media
// viewer: what the page holds, and one file of it fetched to disk.
//
#import <Foundation/Foundation.h>

/// One file of a page. It is fetched with our own TLS, because the system
/// player and the system loader on iOS 6-8 cannot open most https hosts.
/// Releasing it stops the download and deletes the file.
@interface TGWebMediaFile : NSObject

- (instancetype)initWithURL:(NSURL *)url maxBytes:(uint64_t)maxBytes;

/// `done` runs on the main queue with a path, or nil when the file could not
/// be had. Asked again while loading or after it, it answers with the same file.
- (void)fetch:(void (^)(NSString *path))done;

@end

/// Run in the page: a JSON string {"photos":[{url,w,h}],"videos":[...],"hit":url}.
/// With a point (0..1 of the visible page) "hit" is the picture or video under
/// it, unless it sits in a link or a button, which keep their own tap.
FOUNDATION_EXPORT NSString *TGWebPageMediaScript(double x, double y);

/// Media viewer items out of that answer. The page can make the script return
/// anything, so every field is checked here. `index` gets the tapped item's
/// place, or NSNotFound.
FOUNDATION_EXPORT NSArray *TGWebPageMediaItems(NSString *answer, BOOL videos, NSString *pageHost, NSInteger *index);
