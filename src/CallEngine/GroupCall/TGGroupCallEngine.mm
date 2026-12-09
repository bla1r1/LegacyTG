//
// TGGroupCallEngine.mm - SFU audio & video engine for group calls and live stories.
//
// Wires TGGroupCallSignaling + TGCallIce + TGCallDtls + TGGroupCallSrtp +
// TGGroupCallMixer + VoiceProcessingIO AudioUnit + optional TGCallVideoEngine.
//
#import "TGGroupCallEngine.h"
#import "TGGroupCallSignaling.h"
#import "TGGroupCallSrtp.h"
#import "TGGroupCallMixer.h"
#import "TGCallIce.h"
#import "TGCallDtls.h"
#import "TGCallAudioRoute.h"
#import "TGCallVideoEngine.h"
#import "TGLocklessRingBuffer.hpp"
#import "TGDevice.h"
#import "TGCapabilities.h"
#import <AudioToolbox/AudioToolbox.h>
#import <AVFoundation/AVFoundation.h>
#include <opus.h>
#include <pthread.h>

NSString *const TGGroupCallEngineStateChangedNotification = @"TGGroupCallEngineStateChanged";

enum {
	kGroupSampleRate   = 48000,
	kGroupChannels     = 1,
	// 20 ms Opus frames are universal across Telegram SFU clients and keep
	// multi-speaker mixing latency low.
	kGroupFrameSamples = 960,
	kGroupPCMBytes     = kGroupFrameSamples * sizeof(int16_t),
	kGroupSpeakerAhead = 2880,
};

static inline int64_t TGGroupNowMs(void) {
	return (int64_t)([NSProcessInfo processInfo].systemUptime * 1000.0);
}

@interface TGGroupCallEngine () {
	TGGroupSrtp _srtp;
	TGGroupCallMixer *_mixer;
	OpusEncoder *_encoder;

	AudioComponentInstance _audioUnit;
	BOOL _audioRunning;
	TGLocklessRingBuffer<int16_t, 16384> _micRing;
	TGLocklessRingBuffer<int16_t, 16384> _speakerRing;
	dispatch_semaphore_t _micReady;
	dispatch_semaphore_t _speakerWanted;
	volatile BOOL _workersRun;
	pthread_t _encodeThread;
	pthread_t _decodeThread;
	NSMutableData *_inputPCM;

	NSObject *_dtlsLock;
	NSObject *_srtpLock;
	uint16_t _audioSeq;
	uint32_t _audioTimestamp;
	uint8_t _audioPayloadType;
	uint8_t _videoPayloadType;
	uint32_t _localVideoSsrc;
	uint32_t _localVideoFecSsrc;
	uint8_t _audioOut[1500];
	uint8_t _videoOut[1500];
	uint8_t _recvScratch[2048];

	BOOL _localSpeaking;
	int _speechHangoverFrames;
	uint32_t _lastActiveSpeakerSsrc;
	double _lastPacketIn;
	BOOL _iceConnected;
	BOOL _haveKeys;
}

@property (nonatomic, assign) TGGroupCallEngineState state;
@property (nonatomic, assign) int32_t groupCallId;
@property (nonatomic, assign) int32_t localAudioSourceId;
@property (nonatomic, assign) BOOL muted;
@property (nonatomic, assign) BOOL speakerEnabled;
@property (nonatomic, assign) BOOL videoBroadcastActive;
@property (nonatomic, assign) BOOL remoteVideoActive;
@property (nonatomic, assign) uint32_t activeSpeakerSsrc;
@property (nonatomic, strong) TGCallVideoEngine *videoEngine;

@property (nonatomic, copy) NSString *localUfrag;
@property (nonatomic, copy) NSString *localPwd;
@property (nonatomic, strong) TGCallDtls *dtls;
@property (nonatomic, strong) TGCallIce *ice;
@property (nonatomic, strong) TGCallAudioRoute *audioRoute;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, strong) TGGroupCallServerParams *serverParams;

- (OSStatus)renderPlayback:(AudioBufferList *)ioData numFrames:(UInt32)numFrames;
- (OSStatus)renderRecord:(AudioUnitRenderActionFlags *)ioActionFlags
               timeStamp:(const AudioTimeStamp *)inTimeStamp
               busNumber:(UInt32)inBusNumber
               numFrames:(UInt32)inNumberFrames;
- (void)decodeLoop;
- (void)encodeLoop;

@end

static OSStatus TGGroupPlaybackCallback(void *inRefCon,
                                        AudioUnitRenderActionFlags *ioActionFlags,
                                        const AudioTimeStamp *inTimeStamp,
                                        UInt32 inBusNumber,
                                        UInt32 inNumberFrames,
                                        AudioBufferList *ioData) {
	TGGroupCallEngine *engine = (__bridge TGGroupCallEngine *)inRefCon;
	return [engine renderPlayback:ioData numFrames:inNumberFrames];
}

static OSStatus TGGroupRecordCallback(void *inRefCon,
                                      AudioUnitRenderActionFlags *ioActionFlags,
                                      const AudioTimeStamp *inTimeStamp,
                                      UInt32 inBusNumber,
                                      UInt32 inNumberFrames,
                                      AudioBufferList *ioData) {
	TGGroupCallEngine *engine = (__bridge TGGroupCallEngine *)inRefCon;
	return [engine renderRecord:ioActionFlags timeStamp:inTimeStamp
	                  busNumber:inBusNumber numFrames:inNumberFrames];
}

static void *TGGroupDecodeThread(void *ctx) {
	TGGroupCallEngine *engine = (__bridge TGGroupCallEngine *)ctx;
	pthread_setname_np("tg.group.decode");
	[engine decodeLoop];
	return NULL;
}

static void *TGGroupEncodeThread(void *ctx) {
	TGGroupCallEngine *engine = (__bridge TGGroupCallEngine *)ctx;
	pthread_setname_np("tg.group.encode");
	[engine encodeLoop];
	return NULL;
}

@implementation TGGroupCallEngine

+ (instancetype)shared {
	static TGGroupCallEngine *s = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		s = [[TGGroupCallEngine alloc] init];
	});
	return s;
}

- (instancetype)init {
	if ((self = [super init])) {
		_dtlsLock = [[NSObject alloc] init];
		_srtpLock = [[NSObject alloc] init];
		_inputPCM = [NSMutableData data];
		_audioPayloadType = 111;
		_muted = YES;
		_speakerEnabled = YES;
	}
	return self;
}

- (void)dealloc {
	[self stop];
}

- (void)setState:(TGGroupCallEngineState)state {
	if (_state == state) return;
	_state = state;
	void (^notify)(void) = ^{
		if (self.onStateChanged)
			self.onStateChanged(state);
		[[NSNotificationCenter defaultCenter]
			postNotificationName:TGGroupCallEngineStateChangedNotification object:self];
	};
	if ([NSThread isMainThread])
		notify();
	else
		dispatch_async(dispatch_get_main_queue(), notify);
}

#pragma mark - Signaling & Connection Lifecycle

- (BOOL)prepareJoinWithVideo:(BOOL)withVideo
               audioSourceId:(int32_t *)outAudioSourceId
                     payload:(NSString **)outPayload
                       error:(NSString **)outError {
	[self stop];

	self.localUfrag = [TGGroupCallSignaling randomIceStringOfLength:4];
	self.localPwd = [TGGroupCallSignaling randomIceStringOfLength:24];
	self.localAudioSourceId = [TGGroupCallSignaling randomAudioSourceId];
	_localVideoSsrc = withVideo ? (uint32_t)[TGGroupCallSignaling randomAudioSourceId] : 0;
	_localVideoFecSsrc = withVideo ? (uint32_t)[TGGroupCallSignaling randomAudioSourceId] : 0;

	TGCallDtls *dtls = [[TGCallDtls alloc] initWithClient:YES];
	NSString *dtlsErr = nil;
	if (![dtls setupWithError:&dtlsErr]) {
		if (outError) *outError = dtlsErr ?: @"DTLS setup failed.";
		return NO;
	}
	self.dtls = dtls;

	NSString *json = [TGGroupCallSignaling buildJoinPayloadWithUfrag:self.localUfrag
	                                                             pwd:self.localPwd
	                                                     fingerprint:dtls.fingerprint
	                                                   audioSourceId:self.localAudioSourceId
	                                                       videoSsrc:_localVideoSsrc
	                                                    videoFecSsrc:_localVideoFecSsrc];
	if (!json.length) {
		if (outError) *outError = @"Could not build group-call join payload.";
		return NO;
	}
	if (outAudioSourceId) *outAudioSourceId = self.localAudioSourceId;
	if (outPayload) *outPayload = json;
	return YES;
}

- (BOOL)startWithServerPayload:(NSString *)serverPayload
                   groupCallId:(int32_t)groupCallId
                         error:(NSString **)outError {
	NSString *parseErr = nil;
	TGGroupCallServerParams *params = [TGGroupCallSignaling parseServerPayload:serverPayload
	                                                                     error:&parseErr];
	if (!params) {
		if (outError) *outError = parseErr ?: @"Invalid server join payload.";
		self.state = TGGroupCallEngineStateFailed;
		return NO;
	}

	if (!self.dtls || !self.localUfrag.length || !self.localPwd.length) {
		if (outError) *outError = @"Call prepareJoinWithVideo: before startWithServerPayload:.";
		self.state = TGGroupCallEngineStateFailed;
		return NO;
	}

	self.groupCallId = groupCallId;
	self.serverParams = params;
	_audioPayloadType = params.audioPayloadType ?: 111;
	BOOL preferH264 = [TGCapabilities hasHardwareH264] && params.videoH264PayloadType != 0;
	_videoPayloadType = preferH264 ? params.videoH264PayloadType
	                               : (params.videoVP8PayloadType ?: params.videoH264PayloadType);

	self.dtls.expectedPeerFingerprint = params.peerFingerprint;
	__weak __typeof__(self) weakSelf = self;
	self.dtls.sendRecord = ^(const uint8_t *bytes, size_t length) {
		TGGroupCallEngine *me = weakSelf;
		if (!me || !bytes || !length) return;
		[me.ice sendMedia:[NSData dataWithBytes:bytes length:length]];
	};
	self.dtls.onConnected = ^{
		[weakSelf dtlsConnected];
	};
	self.dtls.onFailure = ^(NSString *reason) {
		NSLog(@"TGGroupCallEngine: DTLS failed: %@", reason);
		weakSelf.state = TGGroupCallEngineStateFailed;
	};

	TGCallIce *ice = [[TGCallIce alloc] init];
	ice.localUfrag = self.localUfrag;
	ice.localPwd = self.localPwd;
	ice.peerUfrag = params.peerUfrag;
	ice.peerPwd = params.peerPwd;
	ice.controlling = YES;
	ice.onConnected = ^(NSString *address, uint16_t port) {
		TGGroupCallEngine *me = weakSelf;
		if (!me || me->_iceConnected) return;
		me->_iceConnected = YES;
		NSLog(@"TGGroupCallEngine: ICE connected to %@:%u", address, port);
		@synchronized (me->_dtlsLock) {
			[me.dtls beginHandshake];
		}
	};
	ice.onMedia = ^(NSData *packet) {
		[weakSelf handleIncomingDatagram:(const uint8_t *)packet.bytes length:packet.length];
	};
	for (NSString *line in params.iceCandidateLines) {
		[ice addPeerCandidate:line];
	}

	self.ice = ice;
	self.state = TGGroupCallEngineStateConnecting;
	if (![ice start]) {
		if (outError) *outError = @"Could not open UDP socket for group call.";
		self.state = TGGroupCallEngineStateFailed;
		return NO;
	}

	self.timer = [NSTimer scheduledTimerWithTimeInterval:0.5
	                                              target:self
	                                            selector:@selector(tick)
	                                            userInfo:nil
	                                             repeats:YES];
	return YES;
}

- (void)tick {
	@synchronized (_dtlsLock) {
		if (self.dtls && !self.dtls.isConnected) {
			[self.dtls handleTimeout];
		}
	}
	if (_haveKeys && _lastPacketIn > 0) {
		double gap = [NSProcessInfo processInfo].systemUptime - _lastPacketIn;
		if (gap > 5.0 && self.state == TGGroupCallEngineStateConnected) {
			self.state = TGGroupCallEngineStateReconnecting;
		} else if (gap <= 2.0 && self.state == TGGroupCallEngineStateReconnecting) {
			self.state = TGGroupCallEngineStateConnected;
		}
	}
}

- (void)dtlsConnected {
	uint8_t exporter[60];
	BOOL ok = NO;
	@synchronized (_dtlsLock) {
		ok = [self.dtls exportKeyingMaterial:exporter length:sizeof(exporter)];
	}
	if (!ok) {
		self.state = TGGroupCallEngineStateFailed;
		return;
	}
	@synchronized (_srtpLock) {
		TGGroupSrtpInit(&_srtp, exporter, self.serverParams.localDtlsClient ? 1 : 0);
		_haveKeys = YES;
	}
	[self startAudioPipeline];
	self.state = TGGroupCallEngineStateConnected;
	NSLog(@"TGGroupCallEngine: connected for groupCallId=%d (ssrc=%d)",
	      self.groupCallId, self.localAudioSourceId);
}

#pragma mark - Incoming Packet Demux (DTLS / SRTP / SRTCP)

- (void)handleIncomingDatagram:(const uint8_t *)bytes length:(size_t)length {
	if (!bytes || length < 2) return;
	uint8_t first = bytes[0];

	// RFC 5764 demux: 20..63 is DTLS, 128..191 is RTP/RTCP.
	if (first >= 20 && first <= 63) {
		@synchronized (_dtlsLock) {
			[self.dtls feed:bytes length:length];
		}
		return;
	}
	if (first < 128 || first > 191 || !_haveKeys || length > sizeof(_recvScratch))
		return;

	uint8_t ptByte = bytes[1];
	BOOL isRtcp = (ptByte >= 192 && ptByte <= 223);
	size_t outLen = 0;
	uint32_t ssrc = 0;
	uint8_t pt = 0;

	@synchronized (_srtpLock) {
		memcpy(_recvScratch, bytes, length);
		if (isRtcp) {
			TGGroupSrtpUnprotectRtcp(&_srtp, _recvScratch, length, &outLen);
			return;
		}
		if (TGGroupSrtpUnprotectRtp(&_srtp, _recvScratch, length, TGGroupNowMs(),
		                            &outLen, &ssrc, &pt) != 0) {
			return;
		}
	}

	_lastPacketIn = [NSProcessInfo processInfo].systemUptime;
	if (outLen < 12) return;

	if (pt == _audioPayloadType) {
		uint8_t cc = _recvScratch[0] & 0x0F;
		BOOL hasExt = (_recvScratch[0] & 0x10) != 0;
		size_t hdrLen = 12 + 4 * cc;
		if (hasExt && outLen >= hdrLen + 4) {
			uint16_t extWords = ((uint16_t)_recvScratch[hdrLen + 2] << 8) | _recvScratch[hdrLen + 3];
			hdrLen += 4 + 4 * extWords;
		}
		if (outLen <= hdrLen) return;
		uint16_t seq = ((uint16_t)_recvScratch[2] << 8) | _recvScratch[3];
		uint32_t ts = ((uint32_t)_recvScratch[4] << 24) | ((uint32_t)_recvScratch[5] << 16) |
		              ((uint32_t)_recvScratch[6] << 8) | _recvScratch[7];
		TGGroupCallMixerPutPacket(_mixer, ssrc, seq, ts,
		                          _recvScratch + hdrLen, outLen - hdrLen, TGGroupNowMs());
	} else if (self.videoEngine && _videoPayloadType != 0 && pt == _videoPayloadType) {
		[self.videoEngine handleIncomingVideoRtp:_recvScratch length:outLen];
	}
}

#pragma mark - AudioUnit & Opus Workers

- (void)startAudioPipeline {
	if (_audioRunning) return;

	int maxSlots = ([TGDevice tier] <= TGDeviceTierLegacy) ? 6 : 12;
	if (!_mixer)
		_mixer = TGGroupCallMixerCreate(maxSlots);

	int err = 0;
	_encoder = opus_encoder_create(kGroupSampleRate, kGroupChannels, OPUS_APPLICATION_VOIP, &err);
	if (err == OPUS_OK && _encoder) {
		opus_encoder_ctl(_encoder, OPUS_SET_BITRATE(24000));
		opus_encoder_ctl(_encoder, OPUS_SET_COMPLEXITY([TGDevice tier] <= TGDeviceTierVintage ? 3 : 5));
		opus_encoder_ctl(_encoder, OPUS_SET_SIGNAL(OPUS_SIGNAL_VOICE));
		opus_encoder_ctl(_encoder, OPUS_SET_INBAND_FEC(1));
		opus_encoder_ctl(_encoder, OPUS_SET_PACKET_LOSS_PERC(10));
	}

	_micRing.clear();
	_speakerRing.clear();
	[_inputPCM setLength:0];

#if TARGET_OS_IPHONE
	AVAudioSession *session = [AVAudioSession sharedInstance];
	[session setCategory:AVAudioSessionCategoryPlayAndRecord
	         withOptions:AVAudioSessionCategoryOptionAllowBluetooth | AVAudioSessionCategoryOptionDefaultToSpeaker
	               error:nil];
	[session setMode:AVAudioSessionModeVoiceChat error:nil];
	[session setActive:YES error:nil];

	__weak __typeof__(self) weakSelf = self;
	self.audioRoute = [[TGCallAudioRoute alloc] init];
	self.audioRoute.onResume = ^{
		TGGroupCallEngine *me = weakSelf;
		if (me && me->_audioRunning && me->_audioUnit)
			AudioOutputUnitStart(me->_audioUnit);
	};
	self.audioRoute.onHeadset = ^(BOOL attached) {
		[weakSelf setSpeaker:!attached];
	};
	[self.audioRoute start];
	[TGCallAudioRoute setSpeaker:self.speakerEnabled];

	AudioComponentDescription desc = {0};
	desc.componentType = kAudioUnitType_Output;
	desc.componentSubType = kAudioUnitSubType_VoiceProcessingIO;
	desc.componentManufacturer = kAudioUnitManufacturer_Apple;
	AudioComponent comp = AudioComponentFindNext(NULL, &desc);
	if (comp && AudioComponentInstanceNew(comp, &_audioUnit) == noErr) {
		UInt32 enableIO = 1;
		AudioUnitSetProperty(_audioUnit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, &enableIO, sizeof(enableIO));
		AudioUnitSetProperty(_audioUnit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, &enableIO, sizeof(enableIO));

		AudioStreamBasicDescription fmt = {0};
		fmt.mSampleRate = kGroupSampleRate;
		fmt.mFormatID = kAudioFormatLinearPCM;
		fmt.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked;
		fmt.mBytesPerPacket = sizeof(int16_t);
		fmt.mFramesPerPacket = 1;
		fmt.mBytesPerFrame = sizeof(int16_t);
		fmt.mChannelsPerFrame = kGroupChannels;
		fmt.mBitsPerChannel = 16;

		AudioUnitSetProperty(_audioUnit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &fmt, sizeof(fmt));
		AudioUnitSetProperty(_audioUnit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, &fmt, sizeof(fmt));
		UInt32 maxFrames = 4096;
		AudioUnitSetProperty(_audioUnit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &maxFrames, sizeof(maxFrames));

		AURenderCallbackStruct renderCb = { TGGroupPlaybackCallback, (__bridge void *)self };
		AudioUnitSetProperty(_audioUnit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &renderCb, sizeof(renderCb));
		AURenderCallbackStruct recordCb = { TGGroupRecordCallback, (__bridge void *)self };
		AudioUnitSetProperty(_audioUnit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 1, &recordCb, sizeof(recordCb));

		if (AudioUnitInitialize(_audioUnit) == noErr && AudioOutputUnitStart(_audioUnit) == noErr) {
			_audioRunning = YES;
			[self startWorkers];
		}
	}
#else
	_audioRunning = YES;
#endif
}

- (void)startWorkers {
	_workersRun = YES;
	_micReady = dispatch_semaphore_create(0);
	_speakerWanted = dispatch_semaphore_create(0);
	pthread_attr_t attr;
	pthread_attr_init(&attr);
	struct sched_param param = { .sched_priority = 45 };
	pthread_attr_setinheritsched(&attr, PTHREAD_EXPLICIT_SCHED);
	pthread_attr_setschedpolicy(&attr, SCHED_RR);
	pthread_attr_setschedparam(&attr, &param);
	pthread_create(&_decodeThread, &attr, TGGroupDecodeThread, (__bridge void *)self);
	pthread_create(&_encodeThread, &attr, TGGroupEncodeThread, (__bridge void *)self);
	pthread_attr_destroy(&attr);
}

- (void)stopWorkers {
	if (!_workersRun) return;
	_workersRun = NO;
	if (_micReady) dispatch_semaphore_signal(_micReady);
	if (_speakerWanted) dispatch_semaphore_signal(_speakerWanted);
	pthread_join(_encodeThread, NULL);
	pthread_join(_decodeThread, NULL);
}

- (OSStatus)renderPlayback:(AudioBufferList *)ioData numFrames:(UInt32)numFrames {
	if (!_audioRunning) {
		memset(ioData->mBuffers[0].mData, 0, ioData->mBuffers[0].mDataByteSize);
		return noErr;
	}
	int16_t *outPCM = (int16_t *)ioData->mBuffers[0].mData;
	size_t got = _speakerRing.read(outPCM, numFrames);
	if (got < numFrames) {
		memset(outPCM + got, 0, (numFrames - got) * sizeof(int16_t));
	}
	dispatch_semaphore_signal(_speakerWanted);
	return noErr;
}

- (OSStatus)renderRecord:(AudioUnitRenderActionFlags *)ioActionFlags
               timeStamp:(const AudioTimeStamp *)inTimeStamp
               busNumber:(UInt32)inBusNumber
               numFrames:(UInt32)inNumberFrames {
	if (!_audioRunning || inNumberFrames > 4096) return noErr;
	int16_t buf[4096];
	AudioBufferList bl;
	bl.mNumberBuffers = 1;
	bl.mBuffers[0].mNumberChannels = kGroupChannels;
	bl.mBuffers[0].mData = buf;
	bl.mBuffers[0].mDataByteSize = inNumberFrames * sizeof(int16_t);
	OSStatus status = AudioUnitRender(_audioUnit, ioActionFlags, inTimeStamp, inBusNumber, inNumberFrames, &bl);
	if (status != noErr) return status;
	if (bl.mBuffers[0].mDataByteSize > 0) {
		_micRing.write(buf, bl.mBuffers[0].mDataByteSize / sizeof(int16_t));
		dispatch_semaphore_signal(_micReady);
	}
	return noErr;
}

- (void)decodeLoop {
	int16_t pcm[kGroupFrameSamples];
	while (_workersRun) {
		@autoreleasepool {
			while (_workersRun && _speakerRing.available_read() < kGroupSpeakerAhead) {
				uint32_t speaker = 0;
				size_t n = TGGroupCallMixerMix(_mixer, pcm, kGroupFrameSamples, TGGroupNowMs(), &speaker);
				_speakerRing.write(pcm, n);
				if (speaker != _lastActiveSpeakerSsrc) {
					_lastActiveSpeakerSsrc = speaker;
					__weak __typeof__(self) weakSelf = self;
					dispatch_async(dispatch_get_main_queue(), ^{
						weakSelf.activeSpeakerSsrc = speaker;
						if (weakSelf.onActiveSpeakerChanged)
							weakSelf.onActiveSpeakerChanged(speaker);
					});
				}
			}
		}
		dispatch_semaphore_wait(_speakerWanted, dispatch_time(DISPATCH_TIME_NOW, 40 * NSEC_PER_MSEC));
	}
}

- (void)encodeLoop {
	int16_t pcm[2048];
	while (_workersRun) {
		dispatch_semaphore_wait(_micReady, dispatch_time(DISPATCH_TIME_NOW, 40 * NSEC_PER_MSEC));
		@autoreleasepool {
			size_t n;
			while ((n = _micRing.read(pcm, 2048)) > 0) {
				[self processCapturedPCM:pcm count:n];
			}
		}
	}
}

- (void)processCapturedPCM:(const int16_t *)pcm count:(size_t)count {
	if (!_audioRunning || !_encoder) return;
	[_inputPCM appendBytes:pcm length:count * sizeof(int16_t)];
	while (_inputPCM.length >= kGroupPCMBytes) {
		int16_t frame[kGroupFrameSamples];
		memcpy(frame, _inputPCM.bytes, kGroupPCMBytes);
		[_inputPCM replaceBytesInRange:NSMakeRange(0, kGroupPCMBytes) withBytes:NULL length:0];

		if (self.muted) {
			if (_localSpeaking) {
				_localSpeaking = NO;
				_speechHangoverFrames = 0;
				__weak __typeof__(self) weakSelf = self;
				dispatch_async(dispatch_get_main_queue(), ^{
					if (weakSelf.onLocalSpeakingChanged)
						weakSelf.onLocalSpeakingChanged(NO);
				});
			}
			continue;
		}

		int rms = TGGroupCallMixerComputeRms(frame, kGroupFrameSamples);
		BOOL speechNow = (rms > 350);
		if (speechNow) {
			_speechHangoverFrames = 15; // ~300 ms hangover
			if (!_localSpeaking) {
				_localSpeaking = YES;
				__weak __typeof__(self) weakSelf = self;
				dispatch_async(dispatch_get_main_queue(), ^{
					if (weakSelf.onLocalSpeakingChanged)
						weakSelf.onLocalSpeakingChanged(YES);
				});
			}
		} else if (_localSpeaking && --_speechHangoverFrames <= 0) {
			_localSpeaking = NO;
			__weak __typeof__(self) weakSelf = self;
			dispatch_async(dispatch_get_main_queue(), ^{
				if (weakSelf.onLocalSpeakingChanged)
					weakSelf.onLocalSpeakingChanged(NO);
			});
		}

		uint8_t opusBuf[1275];
		int encoded = opus_encode(_encoder, frame, kGroupFrameSamples, opusBuf, sizeof(opusBuf));
		if (encoded > 0) {
			[self sendOutgoingOpusBytes:opusBuf length:(size_t)encoded];
		}
	}
}

- (void)sendOutgoingOpusBytes:(const uint8_t *)opus length:(size_t)length {
	if (!_haveKeys || !opus || length == 0 || 12 + length + TGSrtpTagLength > sizeof(_audioOut))
		return;
	size_t outLen = 0;
	@synchronized (_srtpLock) {
		uint16_t seq = _audioSeq++;
		uint32_t ts = _audioTimestamp;
		_audioTimestamp += kGroupFrameSamples;
		uint32_t ssrc = (uint32_t)self.localAudioSourceId;

		_audioOut[0] = 0x80;
		_audioOut[1] = _audioPayloadType & 0x7F;
		_audioOut[2] = (uint8_t)(seq >> 8);
		_audioOut[3] = (uint8_t)seq;
		_audioOut[4] = (uint8_t)(ts >> 24);
		_audioOut[5] = (uint8_t)(ts >> 16);
		_audioOut[6] = (uint8_t)(ts >> 8);
		_audioOut[7] = (uint8_t)ts;
		_audioOut[8] = (uint8_t)(ssrc >> 24);
		_audioOut[9] = (uint8_t)(ssrc >> 16);
		_audioOut[10] = (uint8_t)(ssrc >> 8);
		_audioOut[11] = (uint8_t)ssrc;
		memcpy(_audioOut + 12, opus, length);

		if (TGGroupSrtpProtectAudio(&_srtp, _audioOut, 12 + length, sizeof(_audioOut), &outLen) != 0)
			return;
		[self.ice sendMedia:[NSData dataWithBytes:_audioOut length:outLen]];
	}
}

#pragma mark - Controls & Per-Participant Mixing

- (void)setMuted:(BOOL)muted {
	_muted = muted;
}

- (void)setSpeaker:(BOOL)speaker {
	_speakerEnabled = speaker;
#if TARGET_OS_IPHONE
	[TGCallAudioRoute setSpeaker:speaker];
#endif
}

- (void)setVolumeLevel:(NSInteger)volumeLevel
                 muted:(BOOL)muted
      forAudioSourceId:(int32_t)audioSourceId {
	if (audioSourceId == 0) return;
	if (!_mixer) {
		int maxSlots = ([TGDevice tier] <= TGDeviceTierLegacy) ? 6 : 12;
		_mixer = TGGroupCallMixerCreate(maxSlots);
	}
	TGGroupCallMixerSetGain(_mixer, (uint32_t)audioSourceId, (int)volumeLevel, muted ? 1 : 0);
}

- (void)syncParticipants:(NSArray *)participants {
	for (NSDictionary *p in participants) {
		if (![p isKindOfClass:[NSDictionary class]]) continue;
		if ([p[@"isCurrentUser"] boolValue]) continue;
		int32_t src = [p[@"audioSourceId"] intValue];
		if (!src) continue;
		NSInteger vol = [p[@"volumeLevel"] integerValue];
		if (vol <= 0) vol = 10000;
		BOOL muted = [p[@"isMutedForCurrentUser"] boolValue] || [p[@"isMutedForAllUsers"] boolValue];
		[self setVolumeLevel:vol muted:muted forAudioSourceId:src];
	}
}

#pragma mark - Optional Video (Live Stories & Video Chats)

- (void)ensureVideoEngine {
	if (self.videoEngine) return;
	TGCallVideoEngine *ve = [[TGCallVideoEngine alloc] initWithSsrc:_localVideoSsrc ?: 1];
	BOOL useH264 = [TGCapabilities hasHardwareH264] &&
	               (self.serverParams == nil || self.serverParams.videoH264PayloadType != 0);
	ve.sendCodec = useH264 ? TGCallVideoCodecH264 : TGCallVideoCodecVP8;
	ve.receiveCodec = (self.serverParams && self.serverParams.videoH264PayloadType == 0 &&
	                   self.serverParams.videoVP8PayloadType != 0)
	                  ? TGCallVideoCodecVP8 : TGCallVideoCodecH264;
	__weak __typeof__(self) weakSelf = self;
	ve.sendVideoRtpBlock = ^(NSData *rtpPacket) {
		[weakSelf sendOutgoingVideoRtp:rtpPacket];
	};
	ve.onRemoteVideoStateChanged = ^(BOOL active) {
		weakSelf.remoteVideoActive = active;
		if (weakSelf.onRemoteVideoChanged)
			weakSelf.onRemoteVideoChanged(active);
	};
	self.videoEngine = ve;
}

- (void)sendOutgoingVideoRtp:(NSData *)rtpPacket {
	if (!self.videoBroadcastActive || !_haveKeys || rtpPacket.length < 12 ||
	    rtpPacket.length + TGSrtpTagLength > sizeof(_videoOut))
		return;
	size_t outLen = 0;
	@synchronized (_srtpLock) {
		memcpy(_videoOut, rtpPacket.bytes, rtpPacket.length);
		if (_videoPayloadType != 0) {
			_videoOut[1] = (_videoOut[1] & 0x80) | (_videoPayloadType & 0x7F);
		}
		if (_localVideoSsrc != 0) {
			_videoOut[8] = (uint8_t)(_localVideoSsrc >> 24);
			_videoOut[9] = (uint8_t)(_localVideoSsrc >> 16);
			_videoOut[10] = (uint8_t)(_localVideoSsrc >> 8);
			_videoOut[11] = (uint8_t)_localVideoSsrc;
		}
		if (TGGroupSrtpProtectVideo(&_srtp, _videoOut, rtpPacket.length, sizeof(_videoOut), &outLen) != 0)
			return;
		[self.ice sendMedia:[NSData dataWithBytes:_videoOut length:outLen]];
	}
}

- (void)prepareVideoReceiver {
	[self ensureVideoEngine];
}

- (BOOL)startVideoBroadcast {
	if (![TGCapabilities canEncodeVideoCall])
		return NO;
	[self ensureVideoEngine];
	if (![self.videoEngine startCapture])
		return NO;
	self.videoBroadcastActive = YES;
	[self.videoEngine requestKeyframe];
	return YES;
}

- (void)stopVideoBroadcast {
	self.videoBroadcastActive = NO;
	[self.videoEngine stopCapture];
}

- (void)switchCamera {
	[self.videoEngine switchCamera];
}

#pragma mark - Teardown

- (void)stop {
	[self.timer invalidate];
	self.timer = nil;

	self.videoBroadcastActive = NO;
	self.remoteVideoActive = NO;
	if (self.videoEngine) {
		[self.videoEngine stop];
		self.videoEngine = nil;
	}

	[self.ice stop];
	self.ice = nil;

	@synchronized (_dtlsLock) {
		[self.dtls stop];
		self.dtls = nil;
	}

	_audioRunning = NO;
#if TARGET_OS_IPHONE
	[self.audioRoute stop];
	self.audioRoute = nil;
	if (_audioUnit) {
		AudioOutputUnitStop(_audioUnit);
		AudioUnitUninitialize(_audioUnit);
		AudioComponentInstanceDispose(_audioUnit);
		_audioUnit = NULL;
	}
#endif
	[self stopWorkers];

	if (_encoder) {
		opus_encoder_destroy(_encoder);
		_encoder = NULL;
	}
	if (_mixer) {
		TGGroupCallMixerDestroy(_mixer);
		_mixer = NULL;
	}
	[_inputPCM setLength:0];

	@synchronized (_srtpLock) {
		memset(&_srtp, 0, sizeof(_srtp));
		_haveKeys = NO;
	}
	_iceConnected = NO;
	_lastPacketIn = 0;
	_localSpeaking = NO;
	_speechHangoverFrames = 0;
	_lastActiveSpeakerSsrc = 0;
	self.activeSpeakerSsrc = 0;
	self.groupCallId = 0;
	self.serverParams = nil;
	self.state = TGGroupCallEngineStateIdle;
#if TARGET_OS_IPHONE
	[[AVAudioSession sharedInstance] setActive:NO error:nil];
#endif
}

@end
