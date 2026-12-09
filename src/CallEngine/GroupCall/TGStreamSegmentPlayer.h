//
// TGStreamSegmentPlayer.h - RTMP / broadcast-channel segment player for live stories.
//
// Polls TDLib getGroupCallStreams / getGroupCallStreamSegment via injected blocks
// (keeping CallEngine independent of Stores) and plays chunks through AVQueuePlayer.
//
#import <Foundation/Foundation.h>
#import "TGDevice.h"

#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
#else
@class UIView;
#endif

@interface TGStreamSegmentPlayer : NSObject

@property (nonatomic, readonly) BOOL playing;
@property (nonatomic, readonly) int32_t groupCallId;
@property (nonatomic, readonly) NSUInteger segmentsPlayed;
@property (nonatomic, strong, readonly) UIView *videoView;

@property (nonatomic, copy) void (^fetchStreams)(int32_t groupCallId, void (^done)(NSArray *streams, NSString *error));
@property (nonatomic, copy) void (^fetchSegment)(int32_t groupCallId, int64_t timeOffset, NSInteger scale,
                                             NSInteger channelId, NSString *quality,
                                             void (^done)(NSData *data, NSString *error));
@property (nonatomic, copy) void (^onError)(NSString *error);
@property (nonatomic, copy) void (^onSegmentPlayed)(NSUInteger count);

/// Selects stream segment video quality appropriate for the device tier.
+ (NSString *)qualityForDeviceTier:(TGDeviceTier)tier;

/// Duration in milliseconds of one TDLib stream segment at `scale`.
+ (int64_t)segmentDurationMsForScale:(NSInteger)scale;

/// Splits flattened group-call messages into pinned paid messages (sorted by
/// paidStarCount desc, then date desc) and regular live comments (chronological).
+ (NSArray *)pinnedPaidMessagesFrom:(NSArray *)messages;
+ (NSArray *)regularCommentsFrom:(NSArray *)messages;

- (void)startWithGroupCallId:(int32_t)groupCallId;
- (void)stop;

@end
