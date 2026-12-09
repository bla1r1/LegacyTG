//
// TGGroupCallSignaling.h - Telegram SFU group-call JSON join payload builder & parser.
//
#import <Foundation/Foundation.h>

@interface TGGroupCallServerParams : NSObject
@property (nonatomic, copy, readonly) NSString *peerUfrag;
@property (nonatomic, copy, readonly) NSString *peerPwd;
@property (nonatomic, copy, readonly) NSString *peerFingerprint;
/// YES when our client should act as DTLS client (server setup is passive/actpass).
@property (nonatomic, assign, readonly) BOOL localDtlsClient;
/// ICE candidate lines formatted for TGCallIce -addPeerCandidate:.
@property (nonatomic, copy, readonly) NSArray<NSString *> *iceCandidateLines;
@property (nonatomic, assign, readonly) uint8_t audioPayloadType;
@property (nonatomic, assign, readonly) uint8_t audioLevelExtId;
@property (nonatomic, assign, readonly) uint8_t videoH264PayloadType;
@property (nonatomic, assign, readonly) uint8_t videoVP8PayloadType;
@property (nonatomic, copy, readonly) NSString *videoEndpoint;
@end

@interface TGGroupCallSignaling : NSObject

/// Generates a random ICE credential string of the requested length.
+ (NSString *)randomIceStringOfLength:(NSUInteger)length;

/// Generates a non-zero signed 32-bit audio source id (SSRC) for TDLib.
+ (int32_t)randomAudioSourceId;

/// Builds the JSON join_payload string sent in joinVideoChat / joinGroupCall / joinLiveStory.
/// Pass videoSsrc == 0 for audio-only join.
+ (NSString *)buildJoinPayloadWithUfrag:(NSString *)ufrag
                                    pwd:(NSString *)pwd
                            fingerprint:(NSString *)sha256Fingerprint
                          audioSourceId:(int32_t)audioSourceId
                              videoSsrc:(uint32_t)videoSsrc
                           videoFecSsrc:(uint32_t)videoFecSsrc;

/// Parses the JSON join_payload returned by Telegram's SFU.
+ (TGGroupCallServerParams *)parseServerPayload:(NSString *)jsonString
                                          error:(NSString **)outError;

@end
