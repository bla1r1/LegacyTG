//
// TGStreamSegmentPlayer.m - RTMP / broadcast-channel segment player for live stories.
//
#import "TGStreamSegmentPlayer.h"
#import <AVFoundation/AVFoundation.h>

#if TARGET_OS_IPHONE
@interface TGStreamLayerView : UIView
@end

@implementation TGStreamLayerView
+ (Class)layerClass {
	return [AVPlayerLayer class];
}
@end
#endif

@interface TGStreamSegmentPlayer ()
@property (nonatomic, assign) BOOL playing;
@property (nonatomic, assign) int32_t groupCallId;
@property (nonatomic, assign) NSUInteger segmentsPlayed;
@property (nonatomic, strong) UIView *videoView;
#if TARGET_OS_IPHONE
@property (nonatomic, strong) AVQueuePlayer *player;
#endif
@property (nonatomic, strong) NSTimer *pollTimer;
@property (nonatomic, assign) NSInteger channelId;
@property (nonatomic, assign) NSInteger scale;
@property (nonatomic, assign) int64_t nextTimeOffset;
@property (nonatomic, assign) BOOL inFlight;
@property (nonatomic, assign) NSUInteger fileSlot;
@end

@implementation TGStreamSegmentPlayer

+ (NSString *)qualityForDeviceTier:(TGDeviceTier)tier {
	switch (tier) {
		case TGDeviceTierVintage: return @"thumbnail";
		case TGDeviceTierLegacy:  return @"medium";
		case TGDeviceTierModern:
		case TGDeviceTierFull:
		default:                  return @"full";
	}
}

+ (int64_t)segmentDurationMsForScale:(NSInteger)scale {
	if (scale < 0) scale = 0;
	if (scale > 10) scale = 10;
	int64_t ms = 1000 >> scale;
	return ms > 0 ? ms : 100;
}

/// A paid comment is pinned for as long as its level bought, then it is one
/// of the rest.
static BOOL TGStreamCommentIsPinned(NSDictionary *message) {
	NSNumber *until = message[@"pinnedUntil"];
	return [message[@"paidStarCount"] longLongValue] > 0 &&
			(!until || until.doubleValue > [[NSDate date] timeIntervalSince1970]);
}

+ (NSArray *)pinnedPaidMessagesFrom:(NSArray *)messages {
	if (![messages isKindOfClass:[NSArray class]] || !messages.count)
		return @[];
	NSMutableArray *paid = [NSMutableArray array];
	for (NSDictionary *m in messages) {
		if ([m isKindOfClass:[NSDictionary class]] && TGStreamCommentIsPinned(m))
			[paid addObject:m];
	}
	[paid sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
		int64_t sa = [a[@"paidStarCount"] longLongValue];
		int64_t sb = [b[@"paidStarCount"] longLongValue];
		if (sa != sb)
			return sa > sb ? NSOrderedAscending : NSOrderedDescending;
		return [b[@"date"] compare:a[@"date"]];
	}];
	return paid;
}

+ (NSArray *)regularCommentsFrom:(NSArray *)messages {
	if (![messages isKindOfClass:[NSArray class]] || !messages.count)
		return @[];
	NSMutableArray *regular = [NSMutableArray array];
	for (NSDictionary *m in messages) {
		if ([m isKindOfClass:[NSDictionary class]] && !TGStreamCommentIsPinned(m))
			[regular addObject:m];
	}
	return regular;
}

- (instancetype)init {
	if ((self = [super init])) {
#if TARGET_OS_IPHONE
		TGStreamLayerView *view = [[TGStreamLayerView alloc] initWithFrame:CGRectZero];
		view.backgroundColor = [UIColor blackColor];
		_videoView = view;
#endif
	}
	return self;
}

- (void)dealloc {
	[self stop];
}

- (void)startWithGroupCallId:(int32_t)groupCallId {
	[self stop];
	if (!groupCallId || !self.fetchStreams || !self.fetchSegment)
		return;
	self.groupCallId = groupCallId;
	self.playing = YES;
	self.segmentsPlayed = 0;
	self.channelId = 0;
	self.scale = 0;
	self.nextTimeOffset = 0;

#if TARGET_OS_IPHONE
	self.player = [[AVQueuePlayer alloc] init];
	AVPlayerLayer *layer = (AVPlayerLayer *)self.videoView.layer;
	layer.player = self.player;
	layer.videoGravity = AVLayerVideoGravityResizeAspectFill;
	[self.player play];
#endif

	[self discoverStreams];
}

- (void)discoverStreams {
	if (!self.playing || self.inFlight || !self.fetchStreams)
		return;
	self.inFlight = YES;
	int32_t cid = self.groupCallId;
	__weak typeof(self) weakSelf = self;
	self.fetchStreams(cid, ^(NSArray *streams, NSString *error) {
		TGStreamSegmentPlayer *me = weakSelf;
		if (!me || !me.playing || me.groupCallId != cid)
			return;
		me.inFlight = NO;
		if (!streams.count) {
			if (error.length && me.onError)
				me.onError(error);
			[me scheduleNextPoll:1.0];
			return;
		}
		NSDictionary *first = streams[0];
		me.channelId = [first[@"channelId"] integerValue];
		me.scale = [first[@"scale"] integerValue];
		me.nextTimeOffset = [first[@"timeOffset"] longLongValue];
		[me fetchNextSegment];
	});
}

- (void)fetchNextSegment {
	if (!self.playing || self.inFlight || !self.fetchSegment)
		return;
	self.inFlight = YES;
	int32_t cid = self.groupCallId;
	int64_t offset = self.nextTimeOffset;
	NSInteger scale = self.scale;
	NSInteger channel = self.channelId;
	NSString *quality = [[self class] qualityForDeviceTier:[TGDevice tier]];

	__weak typeof(self) weakSelf = self;
	self.fetchSegment(cid, offset, scale, channel, quality, ^(NSData *data, NSString *error) {
		TGStreamSegmentPlayer *me = weakSelf;
		if (!me || !me.playing || me.groupCallId != cid)
			return;
		me.inFlight = NO;
		int64_t stepMs = [[me class] segmentDurationMsForScale:scale];
		if (!data.length) {
			if (error.length && me.onError)
				me.onError(error);
			[me scheduleNextPoll:(NSTimeInterval)stepMs / 1000.0];
			return;
		}
		me.nextTimeOffset = offset + stepMs;
		[me enqueueSegmentData:data];
		[me scheduleNextPoll:MAX(0.25, (NSTimeInterval)stepMs / 1000.0 * 0.8)];
	});
}

- (void)enqueueSegmentData:(NSData *)data {
	NSUInteger slot = self.fileSlot % 2;
	self.fileSlot++;
	NSString *name = [NSString stringWithFormat:@"tg-live-seg-%d-%lu.mp4",
	                  self.groupCallId, (unsigned long)slot];
	NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:name];
	if (![data writeToFile:path atomically:YES])
		return;
	self.segmentsPlayed++;
#if TARGET_OS_IPHONE
	AVPlayerItem *item = [AVPlayerItem playerItemWithURL:[NSURL fileURLWithPath:path]];
	if (self.player && [self.player canInsertItem:item afterItem:nil]) {
		[self.player insertItem:item afterItem:nil];
		if (self.player.rate == 0.0f)
			[self.player play];
	}
#endif
	if (self.onSegmentPlayed)
		self.onSegmentPlayed(self.segmentsPlayed);
}

- (void)scheduleNextPoll:(NSTimeInterval)delay {
	[self.pollTimer invalidate];
	if (!self.playing) return;
	self.pollTimer = [NSTimer scheduledTimerWithTimeInterval:delay
	                                                  target:self
	                                                selector:@selector(pollTick)
	                                                userInfo:nil
	                                                 repeats:NO];
}

- (void)pollTick {
	if (!self.playing) return;
	if (self.nextTimeOffset == 0)
		[self discoverStreams];
	else
		[self fetchNextSegment];
}

- (void)stop {
	self.playing = NO;
	self.inFlight = NO;
	[self.pollTimer invalidate];
	self.pollTimer = nil;
#if TARGET_OS_IPHONE
	[self.player pause];
	[self.player removeAllItems];
	AVPlayerLayer *layer = (AVPlayerLayer *)self.videoView.layer;
	layer.player = nil;
	self.player = nil;
#endif
	for (NSUInteger slot = 0; slot < 2; slot++) {
		NSString *name = [NSString stringWithFormat:@"tg-live-seg-%d-%lu.mp4",
		                  self.groupCallId, (unsigned long)slot];
		NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:name];
		[[NSFileManager defaultManager] removeItemAtPath:path error:nil];
	}
	self.groupCallId = 0;
}

@end
