//
// TGGroupCallEngine.h - SFU audio (and optional video) engine for group calls & live stories.
//
// Objective-C header with no C++ so UIKit ViewControllers can import it safely.
//
#import <Foundation/Foundation.h>

@class TGCallVideoEngine;

typedef NS_ENUM(NSInteger, TGGroupCallEngineState) {
	TGGroupCallEngineStateIdle = 0,
	TGGroupCallEngineStateConnecting,
	TGGroupCallEngineStateConnected,
	TGGroupCallEngineStateReconnecting,
	TGGroupCallEngineStateFailed,
};

extern NSString *const TGGroupCallEngineStateChangedNotification;

@interface TGGroupCallEngine : NSObject

+ (instancetype)shared;

@property (nonatomic, readonly) TGGroupCallEngineState state;
@property (nonatomic, readonly) int32_t groupCallId;
@property (nonatomic, readonly) int32_t localAudioSourceId;
@property (nonatomic, readonly) BOOL muted;
@property (nonatomic, readonly) BOOL speakerEnabled;
@property (nonatomic, readonly) BOOL videoBroadcastActive;
@property (nonatomic, readonly) BOOL remoteVideoActive;
@property (nonatomic, readonly) uint32_t activeSpeakerSsrc;
@property (nonatomic, strong, readonly) TGCallVideoEngine *videoEngine;

/// Called on the main queue when engine state changes.
@property (nonatomic, copy) void (^onStateChanged)(TGGroupCallEngineState state);
/// Called on the main queue when local microphone speech activity changes.
@property (nonatomic, copy) void (^onLocalSpeakingChanged)(BOOL speaking);
/// Called on the main queue when remote active speaker SSRC changes.
@property (nonatomic, copy) void (^onActiveSpeakerChanged)(uint32_t ssrc);
/// Called on the main queue when remote video availability changes.
@property (nonatomic, copy) void (^onRemoteVideoChanged)(BOOL active);

/// Generates DTLS certificate, ICE credentials and join_payload JSON to send to TDLib.
- (BOOL)prepareJoinWithVideo:(BOOL)withVideo
               audioSourceId:(int32_t *)outAudioSourceId
                     payload:(NSString **)outPayload
                       error:(NSString **)outError;

/// Connects ICE -> DTLS -> SRTP -> Opus mixer & AudioUnit using the server's join_payload.
- (BOOL)startWithServerPayload:(NSString *)serverPayload
                   groupCallId:(int32_t)groupCallId
                         error:(NSString **)outError;

/// Tears down transport, AudioUnit, mixer and video engine cleanly.
- (void)stop;

- (void)setMuted:(BOOL)muted;
- (void)setSpeaker:(BOOL)speaker;

/// Applies per-participant volume (1..20000, 10000 = 100%) and mute to the mixer.
- (void)setVolumeLevel:(NSInteger)volumeLevel
                 muted:(BOOL)muted
      forAudioSourceId:(int32_t)audioSourceId;

/// Syncs an array of flattened TGCallStore participant dicts into the mixer.
- (void)syncParticipants:(NSArray *)participants;

/// Ensures the video engine exists so remoteVideoView can be attached before
/// the first incoming video RTP packet arrives.
- (void)prepareVideoReceiver;

/// Starts/stops camera capture and video RTP broadcast over the SFU transport.
- (BOOL)startVideoBroadcast;
- (void)stopVideoBroadcast;
- (void)switchCamera;

@end
