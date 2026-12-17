//
// TGWebPageMedia.m
//
#import "TGWebPageMedia.h"
#import "TGWebTLSClient.h"

static const uint64_t kPhotoMaxBytes = 32ULL << 20;
static const uint64_t kVideoMaxBytes = 256ULL << 20;
static const NSUInteger kMaxItems = 100;

@implementation TGWebMediaFile {
	NSURL *_url;
	uint64_t _maxBytes;
	NSString *_folder;
	NSString *_path;
	NSMutableArray *_waiting;       // blocks, while a download is running
	NSMutableData *_cancel;         // its int32_t flag, shared with the worker
}

- (instancetype)initWithURL:(NSURL *)url maxBytes:(uint64_t)maxBytes {
	static dispatch_once_t once;
	dispatch_once(&once, ^{      // left by a run that did not end cleanly
		NSFileManager *files = [NSFileManager defaultManager];
		for (NSString *name in [files contentsOfDirectoryAtPath:NSTemporaryDirectory() error:nil])
			if ([name hasPrefix:@"webmedia-"])
				[files removeItemAtPath:[NSTemporaryDirectory() stringByAppendingPathComponent:name] error:nil];
	});
	if ((self = [super init])){
		_url = url;
		_maxBytes = maxBytes;
		_folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
				[@"webmedia-" stringByAppendingString:[[NSProcessInfo processInfo] globallyUniqueString]]];
	}
	return self;
}

- (void)dealloc {
	if (_cancel)
		__sync_fetch_and_or((volatile int32_t *)_cancel.mutableBytes, 1);
	[[NSFileManager defaultManager] removeItemAtPath:_folder error:nil];
}

/// UIKit and AVFoundation go by the name's extension, and a page's URL often
/// has none or a wrong one, so the name comes from the first bytes.
static NSString *TGWebMediaExtension(NSString *path) {
	NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
	NSData *head = [file readDataOfLength:12];
	[file closeFile];
	const char *b = head.bytes;
	if (head.length < 12)
		return nil;
	if (!memcmp(b, "\xff\xd8\xff", 3)) return @"jpg";
	if (!memcmp(b, "\x89PNG", 4)) return @"png";
	if (!memcmp(b, "GIF8", 4)) return @"gif";
	if (!memcmp(b, "RIFF", 4) && !memcmp(b + 8, "WEBP", 4)) return @"webp";
	if (!memcmp(b + 4, "ftypqt", 6)) return @"mov";
	if (!memcmp(b + 4, "ftypavi", 7)) return nil;      // AVIF: nothing here decodes it
	if (!memcmp(b + 4, "ftyp", 4)) return @"mp4";
	return nil;
}

- (void)fetch:(void (^)(NSString *path))done {
	if (_path){
		NSString *path = _path;
		dispatch_async(dispatch_get_main_queue(), ^{ done(path); });
		return;
	}
	if (_waiting){
		[_waiting addObject:[done copy]];
		return;
	}
	_waiting = [NSMutableArray arrayWithObject:[done copy]];
	NSMutableData *cancel = [NSMutableData dataWithLength:sizeof(int32_t)];
	_cancel = cancel;

	// The worker holds the flag and the names, never the object: letting go of
	// the object is what stops it.
	NSURL *url = _url;
	NSString *folder = _folder;
	uint64_t maxBytes = _maxBytes;
	__weak typeof(self) weakSelf = self;
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		volatile int32_t *flag = (volatile int32_t *)cancel.mutableBytes;
		NSString *part = [folder stringByAppendingPathComponent:@"part"];
		NSError *error = [TGWebTLSClient downloadURL:url toPath:part cancelFlag:flag
				onProgress:^(uint64_t received, int64_t expected){
			if (received > maxBytes || (expected > 0 && (uint64_t)expected > maxBytes))
				__sync_fetch_and_or(flag, 1);
		} suggestedName:NULL];
		NSString *extension = error || *flag ? nil : TGWebMediaExtension(part);
		NSString *path = extension ? [[folder stringByAppendingPathComponent:@"media"]
				stringByAppendingPathExtension:extension] : nil;
		if (path && ![[NSFileManager defaultManager] moveItemAtPath:part toPath:path error:nil])
			path = nil;
		NSLog(@"TGWebMediaFile: %@ %@", url.host, path ? extension : (error.localizedDescription ?: @"not media"));
		dispatch_async(dispatch_get_main_queue(), ^{
			TGWebMediaFile *me = weakSelf;
			if (!me || !path)      // released meanwhile, or nothing worth keeping
				[[NSFileManager defaultManager] removeItemAtPath:folder error:nil];
			if (!me)
				return;
			NSArray *waiting = me->_waiting;
			me->_waiting = nil;
			me->_path = path;
			for (void (^each)(NSString *) in waiting)
				each(path);
		});
	});
}

@end

NSString *TGWebPageMediaScript(double x, double y) {
	// ES5 only: this runs in the WebKit of iOS 6.
	return [NSString stringWithFormat:@"(function(x,y){"
		"var out={photos:[],videos:[],hit:''},seen={},i,e;"
		"function http(u){return typeof u==='string'&&/^https?:/i.test(u)}"
		"function movie(v){"
			"var all=[{src:v.currentSrc,type:''},{src:v.src,type:''}],s=v.getElementsByTagName('source'),k,c;"
			"for(k=0;k<s.length;k++)all.push({src:s[k].src,type:s[k].type||''});"
			"for(k=0;k<all.length;k++){c=all[k];"
				"if(http(c.src)&&(/mp4|quicktime/i.test(c.type)||/\\.(mp4|m4v|mov)([?#]|$)/i.test(c.src)))return c.src;}"
			"return '';}"
		"function add(list,u,w,h){if(!http(u)||seen[u])return;seen[u]=1;"
			"if(list.length<%lu)list.push({url:u,w:w||0,h:h||0});}"
		"var im=document.images;"
		"for(i=0;i<im.length;i++){e=im[i];"
			"if(e.offsetWidth>=100&&e.offsetHeight>=100)add(out.photos,e.currentSrc||e.src,e.naturalWidth,e.naturalHeight);}"
		"var vs=document.getElementsByTagName('video');"
		"for(i=0;i<vs.length;i++)add(out.videos,movie(vs[i]),vs[i].videoWidth,vs[i].videoHeight);"
		"if(x>=0){e=document.elementFromPoint(x*window.innerWidth,y*window.innerHeight);"
			"var n=e,own=false;"
			"while(n&&n.tagName){if(/^(A|BUTTON|LABEL)$/i.test(n.tagName)||n.onclick){own=true;break;}n=n.parentNode;}"
			"if(e&&!own){if(/^IMG$/i.test(e.tagName))out.hit=e.currentSrc||e.src;"
				"else if(/^VIDEO$/i.test(e.tagName)){out.hit=movie(e);if(out.hit)e.pause();}}}"
		"return JSON.stringify(out);})(%f,%f)", (unsigned long)kMaxItems, x, y];
}

NSArray *TGWebPageMediaItems(NSString *answer, BOOL videos, NSString *pageHost, NSInteger *index) {
	if (index)
		*index = NSNotFound;
	NSData *data = [answer dataUsingEncoding:NSUTF8StringEncoding];
	NSDictionary *page = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
	if (![page isKindOfClass:NSDictionary.class])
		return @[];
	NSArray *list = page[videos ? @"videos" : @"photos"];
	if (![list isKindOfClass:NSArray.class])
		return @[];

	NSMutableArray *items = [NSMutableArray array];
	for (NSDictionary *entry in list){
		if (items.count >= kMaxItems)
			break;
		if (![entry isKindOfClass:NSDictionary.class] || ![entry[@"url"] isKindOfClass:NSString.class])
			continue;
		NSURL *url = [NSURL URLWithString:entry[@"url"]];
		NSString *scheme = url.scheme.lowercaseString;
		if (!url.host.length || !([scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"]))
			continue;
		if (index && [entry[@"url"] isEqual:page[@"hit"]])
			*index = (NSInteger)items.count;
		NSNumber *w = [entry[@"w"] isKindOfClass:NSNumber.class] ? entry[@"w"] : @0;
		NSNumber *h = [entry[@"h"] isKindOfClass:NSNumber.class] ? entry[@"h"] : @0;
		[items addObject:@{
			@"kind" : videos ? @"messageVideo" : @"messagePhoto",
			@"webFile" : [[TGWebMediaFile alloc] initWithURL:url
					maxBytes:videos ? kVideoMaxBytes : kPhotoMaxBytes],
			@"name" : pageHost ?: @"",
			@"mediaWidth" : w,
			@"mediaHeight" : h,
		}];
	}
	return items;
}
