//
// TGGroupCallEngineTests.m — unit tests for SFU join payload, multi-SSRC SRTP,
// multi-stream Opus mixer and TGGroupCallEngine lifecycle.
//
#import <Foundation/Foundation.h>
#import "TGTestRunner.h"
#import "TGGroupCallSignaling.h"
#import "TGGroupCallSrtp.h"
#import "TGGroupCallMixer.h"
#import "TGGroupCallEngine.h"
#import <objc/runtime.h>
#import "TGStreamSegmentPlayer.h"
#include <opus.h>
#include <math.h>
#include <string.h>

@interface TGGroupCallEngineTests : XCTestCase
@end

@implementation TGGroupCallEngineTests

- (void)testJoinPayloadBuildAndServerParseRoundTrip {
	NSString *fp = @"AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99:AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99";
	NSString *json = [TGGroupCallSignaling buildJoinPayloadWithUfrag:@"abcd"
	                                                             pwd:@"012345678901234567890123"
	                                                     fingerprint:fp
	                                                   audioSourceId:1234567
	                                                       videoSsrc:2345678
	                                                    videoFecSsrc:2345679];
	XCTAssertNotNil(json);
	NSDictionary *dict = [NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding]
	                                                     options:0 error:nil];
	XCTAssertEqualObjects(dict[@"ufrag"], @"abcd");
	XCTAssertEqualObjects(dict[@"pwd"], @"012345678901234567890123");
	XCTAssertEqual([dict[@"ssrc"] intValue], 1234567);
	XCTAssertEqual((int)[dict[@"ssrc-groups"] count], 1);

	NSString *serverJson = @"{"
		"\"transport\":{"
			"\"ufrag\":\"sfu1\","
			"\"pwd\":\"sfupassword12345678901234\","
			"\"fingerprints\":[{\"hash\":\"sha-256\",\"setup\":\"passive\",\"fingerprint\":\"11:22:33:44\"}],"
			"\"candidates\":["
				"{\"generation\":\"0\",\"component\":\"1\",\"protocol\":\"tcp\",\"port\":\"443\",\"ip\":\"149.154.167.50\",\"foundation\":\"1\",\"priority\":\"100\",\"type\":\"host\"},"
				"{\"generation\":\"0\",\"component\":\"1\",\"protocol\":\"udp\",\"port\":\"1400\",\"ip\":\"149.154.167.50\",\"foundation\":\"2\",\"priority\":\"2130706431\",\"type\":\"host\"}"
			"]"
		"},"
		"\"audio\":{"
			"\"payload-types\":[{\"id\":111,\"name\":\"opus\",\"clockrate\":48000,\"channels\":2}],"
			"\"rtp-hdrexts\":[{\"id\":1,\"uri\":\"urn:ietf:params:rtp-hdrext:ssrc-audio-level\"}]"
		"},"
		"\"video\":{"
			"\"endpoint\":\"ep-42\","
			"\"payload-types\":[{\"id\":100,\"name\":\"H264\"},{\"id\":96,\"name\":\"VP8\"}]"
		"}"
	"}";

	NSString *err = nil;
	TGGroupCallServerParams *params = [TGGroupCallSignaling parseServerPayload:serverJson error:&err];
	XCTAssertNotNil(params);
	XCTAssertNil(err);
	XCTAssertEqualObjects(params.peerUfrag, @"sfu1");
	XCTAssertEqualObjects(params.peerPwd, @"sfupassword12345678901234");
	XCTAssertEqualObjects(params.peerFingerprint, @"11:22:33:44");
	XCTAssertTrue(params.localDtlsClient);
	XCTAssertEqual((int)params.iceCandidateLines.count, 1, @"TCP candidate must be skipped");
	XCTAssertTrue([params.iceCandidateLines[0] rangeOfString:@"149.154.167.50 1400"].location != NSNotFound);
	XCTAssertEqual(params.audioPayloadType, 111);
	XCTAssertEqual(params.audioLevelExtId, 1);
	XCTAssertEqual(params.videoH264PayloadType, 100);
	XCTAssertEqual(params.videoVP8PayloadType, 96);
	XCTAssertEqualObjects(params.videoEndpoint, @"ep-42");

	NSString *badErr = nil;
	XCTAssertNil([TGGroupCallSignaling parseServerPayload:@"{}" error:&badErr]);
	XCTAssertNotNil(badErr);
}

- (void)testMultiSsrcSrtpProtectAndDemux {
	uint8_t exporter[60];
	for (int i = 0; i < 60; i++) exporter[i] = (uint8_t)(i * 7 + 3);

	TGGroupSrtp clientSrtp, serverSrtp;
	TGGroupSrtpInit(&clientSrtp, exporter, 1);
	TGGroupSrtpInit(&serverSrtp, exporter, 0);

	// Protect RTP from 3 distinct SSRCs on the server side (each using its own SrtpContext
	// derived from the server's send key) and verify client demuxes all 3 cleanly.
	uint8_t sendKey[16], sendSalt[14], rKey[16], rSalt[14];
	TGSrtpSplitExporter(exporter, 0, sendKey, sendSalt, rKey, rSalt);

	uint32_t ssrcs[3] = { 0x1001, 0x2002, 0x3003 };
	uint8_t pts[3] = { 111, 111, 100 };
	for (int s = 0; s < 3; s++) {
		TGSrtpContext senderCtx;
		TGSrtpContextInit(&senderCtx, sendKey, sendSalt);
		for (uint16_t seq = 1; seq <= 4; seq++) {
			uint8_t pkt[64];
			memset(pkt, 0, sizeof(pkt));
			pkt[0] = 0x80;
			pkt[1] = pts[s];
			pkt[2] = (uint8_t)(seq >> 8);
			pkt[3] = (uint8_t)seq;
			pkt[7] = (uint8_t)seq;
			pkt[8]  = (uint8_t)(ssrcs[s] >> 24);
			pkt[9]  = (uint8_t)(ssrcs[s] >> 16);
			pkt[10] = (uint8_t)(ssrcs[s] >> 8);
			pkt[11] = (uint8_t)ssrcs[s];
			for (int k = 12; k < 32; k++) pkt[k] = (uint8_t)(s * 31 + k);

			size_t encLen = 0;
			XCTAssertEqual(TGSrtpProtect(&senderCtx, pkt, 32, sizeof(pkt), &encLen), 0);
			XCTAssertEqual((int)encLen, 32 + TGSrtpTagLength);

			size_t decLen = 0;
			uint32_t outSsrc = 0;
			uint8_t outPt = 0;
			XCTAssertEqual(TGGroupSrtpUnprotectRtp(&clientSrtp, pkt, encLen, 1000 + seq,
			                                       &decLen, &outSsrc, &outPt), 0);
			XCTAssertEqual((int)decLen, 32);
			XCTAssertEqual(outSsrc, ssrcs[s]);
			XCTAssertEqual(outPt, pts[s]);
			XCTAssertEqual(pkt[12], (uint8_t)(s * 31 + 12));
		}
	}

	// Client-to-server audio + RTCP round trip
	uint8_t outPkt[64] = { 0x80, 111, 0, 1, 0, 0, 0, 1, 0, 0, 0, 99, 0xAA, 0xBB, 0xCC, 0xDD };
	size_t encLen = 0;
	XCTAssertEqual(TGGroupSrtpProtectAudio(&clientSrtp, outPkt, 16, sizeof(outPkt), &encLen), 0);
	size_t decLen = 0;
	uint32_t outSsrc = 0;
	uint8_t outPt = 0;
	XCTAssertEqual(TGGroupSrtpUnprotectRtp(&serverSrtp, outPkt, encLen, 2000,
	                                       &decLen, &outSsrc, &outPt), 0);
	XCTAssertEqual(outSsrc, 99u);
	XCTAssertEqual(outPkt[12], 0xAA);
}

static NSData *TGTestEncodeSineOpus(OpusEncoder *enc, float freqHz, float amplitude, int frameIdx) {
	int16_t pcm[960];
	for (int i = 0; i < 960; i++) {
		double t = (double)(frameIdx * 960 + i) / 48000.0;
		pcm[i] = (int16_t)(sin(2.0 * M_PI * freqHz * t) * amplitude);
	}
	uint8_t out[512];
	int n = opus_encode(enc, pcm, 960, out, sizeof(out));
	return n > 0 ? [NSData dataWithBytes:out length:(NSUInteger)n] : nil;
}

- (void)testMultiStreamOpusMixerAndPerParticipantGainMute {
	TGGroupCallMixer *mixer = TGGroupCallMixerCreate(6);
	XCTAssertTrue(mixer != NULL);

	int err1 = 0, err2 = 0;
	OpusEncoder *enc1 = opus_encoder_create(48000, 1, OPUS_APPLICATION_VOIP, &err1);
	OpusEncoder *enc2 = opus_encoder_create(48000, 1, OPUS_APPLICATION_VOIP, &err2);
	XCTAssertEqual(err1, OPUS_OK);
	XCTAssertEqual(err2, OPUS_OK);

	// Feed 6 frames (120 ms) from two speakers: SSRC 101 (loud) and SSRC 202 (quieter).
	for (int f = 0; f < 6; f++) {
		NSData *p1 = TGTestEncodeSineOpus(enc1, 440.0f, 12000.0f, f);
		NSData *p2 = TGTestEncodeSineOpus(enc2, 880.0f, 4000.0f, f);
		TGGroupCallMixerPutPacket(mixer, 101, (uint16_t)(f + 1), (uint32_t)(f * 960),
		                          (const uint8_t *)p1.bytes, p1.length, 1000 + f * 20);
		TGGroupCallMixerPutPacket(mixer, 202, (uint16_t)(f + 1), (uint32_t)(f * 960),
		                          (const uint8_t *)p2.bytes, p2.length, 1000 + f * 20);
	}
	XCTAssertEqual(TGGroupCallMixerActiveSlotCount(mixer), 2);

	int16_t mixed[960];
	uint32_t activeSpeaker = 0;
	int peakRms = 0;
	for (int step = 0; step < 5; step++) {
		TGGroupCallMixerMix(mixer, mixed, 960, 1120 + step * 20, &activeSpeaker);
		int rms = TGGroupCallMixerComputeRms(mixed, 960);
		if (rms > peakRms) peakRms = rms;
	}
	XCTAssertGreaterThan(peakRms, 1000, @"mixed audio must contain audible signal");
	XCTAssertEqual(activeSpeaker, 101u, @"louder speaker must be selected as active");

	// Mute SSRC 101 -> SSRC 202 becomes active speaker.
	TGGroupCallMixerSetGain(mixer, 101, 10000, 1);
	for (int f = 6; f < 10; f++) {
		NSData *p1 = TGTestEncodeSineOpus(enc1, 440.0f, 12000.0f, f);
		NSData *p2 = TGTestEncodeSineOpus(enc2, 880.0f, 6000.0f, f);
		TGGroupCallMixerPutPacket(mixer, 101, (uint16_t)(f + 1), (uint32_t)(f * 960),
		                          (const uint8_t *)p1.bytes, p1.length, 1200 + f * 20);
		TGGroupCallMixerPutPacket(mixer, 202, (uint16_t)(f + 1), (uint32_t)(f * 960),
		                          (const uint8_t *)p2.bytes, p2.length, 1200 + f * 20);
	}
	TGGroupCallMixerMix(mixer, mixed, 960, 1400, &activeSpeaker);
	XCTAssertEqual(activeSpeaker, 202u, @"unmuted speaker becomes active");

	// Mute both -> output must be exact silence.
	TGGroupCallMixerSetGain(mixer, 202, 10000, 1);
	TGGroupCallMixerMix(mixer, mixed, 960, 1420, &activeSpeaker);
	XCTAssertEqual(TGGroupCallMixerComputeRms(mixed, 960), 0);
	XCTAssertEqual(activeSpeaker, 0u);

	// Advance clock past idle timeout (1500 ms) -> slots retired.
	TGGroupCallMixerMix(mixer, mixed, 960, 5000, &activeSpeaker);
	XCTAssertEqual(TGGroupCallMixerActiveSlotCount(mixer), 0);

	opus_encoder_destroy(enc1);
	opus_encoder_destroy(enc2);
	TGGroupCallMixerDestroy(mixer);
}

/// The audio thread sends through these while -stop clears them on main; with
/// a nonatomic getter it could be handed an object already freed.
- (void)testReferencesSharedWithTheAudioThreadAreAtomic {
	for (NSString *name in @[@"ice", @"dtls", @"videoEngine", @"serverParams"]){
		objc_property_t property = class_getProperty([TGGroupCallEngine class], name.UTF8String);
		XCTAssertTrue(property != NULL, @"%@", name);
		NSArray *flags = [@(property_getAttributes(property)) componentsSeparatedByString:@","];
		XCTAssertFalse([flags containsObject:@"N"], @"%@", name);
	}
}

- (void)testGroupCallEnginePrepareAndInvalidServerPayload {
	TGGroupCallEngine *engine = [TGGroupCallEngine shared];
	[engine stop];
	XCTAssertEqual(engine.state, TGGroupCallEngineStateIdle);

	int32_t audioSourceId = 0;
	NSString *payload = nil;
	NSString *err = nil;
	XCTAssertTrue([engine prepareJoinWithVideo:NO audioSourceId:&audioSourceId
	                                   payload:&payload error:&err]);
	XCTAssertGreaterThan(audioSourceId, 0);
	XCTAssertGreaterThan((int)payload.length, 20);
	XCTAssertNil(err);

	NSString *startErr = nil;
	XCTAssertFalse([engine startWithServerPayload:@"not-json" groupCallId:77 error:&startErr]);
	XCTAssertNotNil(startErr);
	XCTAssertEqual(engine.state, TGGroupCallEngineStateFailed);

	[engine stop];
	XCTAssertEqual(engine.state, TGGroupCallEngineStateIdle);
	XCTAssertEqual(engine.groupCallId, 0);
}

- (void)testStreamSegmentPlayerQualityDurationAndComments {
	XCTAssertEqualObjects([TGStreamSegmentPlayer qualityForDeviceTier:TGDeviceTierVintage], @"thumbnail");
	XCTAssertEqualObjects([TGStreamSegmentPlayer qualityForDeviceTier:TGDeviceTierLegacy], @"medium");
	XCTAssertEqualObjects([TGStreamSegmentPlayer qualityForDeviceTier:TGDeviceTierModern], @"full");
	XCTAssertEqualObjects([TGStreamSegmentPlayer qualityForDeviceTier:TGDeviceTierFull], @"full");

	XCTAssertEqual([TGStreamSegmentPlayer segmentDurationMsForScale:0], 1000LL);
	XCTAssertEqual([TGStreamSegmentPlayer segmentDurationMsForScale:1], 500LL);
	XCTAssertEqual([TGStreamSegmentPlayer segmentDurationMsForScale:2], 250LL);

	NSArray *messages = @[
		@{@"messageId" : @(1), @"senderName" : @"Alice", @"text" : @"hi", @"paidStarCount" : @(0), @"date" : @(10)},
		@{@"messageId" : @(2), @"senderName" : @"Bob", @"text" : @"pin 50", @"paidStarCount" : @(50), @"date" : @(11)},
		@{@"messageId" : @(3), @"senderName" : @"Cara", @"text" : @"pin 200", @"paidStarCount" : @(200), @"date" : @(12)},
		@{@"messageId" : @(4), @"senderName" : @"Dan", @"text" : @"hello", @"paidStarCount" : @(0), @"date" : @(13)},
	];
	NSArray *pinned = [TGStreamSegmentPlayer pinnedPaidMessagesFrom:messages];
	NSArray *regular = [TGStreamSegmentPlayer regularCommentsFrom:messages];
	XCTAssertEqual((int)pinned.count, 2);
	XCTAssertEqualObjects(pinned[0][@"senderName"], @"Cara", @"highest paid stars pin comes first");
	XCTAssertEqualObjects(pinned[1][@"senderName"], @"Bob");
	XCTAssertEqual((int)regular.count, 2);
	XCTAssertEqualObjects(regular[0][@"senderName"], @"Alice");
	XCTAssertEqualObjects(regular[1][@"senderName"], @"Dan");

	// A pin whose time ran out goes back among the rest.
	NSArray *over = @[@{@"paidStarCount" : @10, @"date" : @1, @"pinnedUntil" : @61}];
	XCTAssertEqual((int)[TGStreamSegmentPlayer pinnedPaidMessagesFrom:over].count, 0);
	XCTAssertEqual((int)[TGStreamSegmentPlayer regularCommentsFrom:over].count, 1);
}

- (void)testStreamSegmentPlayerFetchesAndAdvancesOffset {
	TGStreamSegmentPlayer *player = [[TGStreamSegmentPlayer alloc] init];
	__block int64_t fetchedOffset = -1;
	__block NSUInteger playedCount = 0;
	player.fetchStreams = ^(int32_t cid, void (^done)(NSArray *, NSString *)) {
		done(@[@{@"channelId" : @(1), @"scale" : @(1), @"timeOffset" : @(5000)}], nil);
	};
	player.fetchSegment = ^(int32_t cid, int64_t timeOffset, NSInteger scale,
	                        NSInteger channelId, NSString *quality,
	                        void (^done)(NSData *, NSString *)) {
		fetchedOffset = timeOffset;
		done([@"segment-bytes" dataUsingEncoding:NSUTF8StringEncoding], nil);
	};
	player.onSegmentPlayed = ^(NSUInteger count) {
		playedCount = count;
	};

	[player startWithGroupCallId:99];
	XCTAssertTrue(player.playing);
	XCTAssertEqual(fetchedOffset, 5000LL);
	XCTAssertEqual(playedCount, 1u);
	XCTAssertEqual(player.segmentsPlayed, 1u);

	[player stop];
	XCTAssertFalse(player.playing);
}

- (void)testMutedMicStillSendsSilence {
	int16_t frame[960];
	for (int i = 0; i < 960; i++)
		frame[i] = (int16_t)((i % 2) ? 8000 : -8000);
	XCTAssertTrue(TGGroupCallMixerMicFrame(frame, 960, 0) > 350);
	XCTAssertEqual(frame[1], 8000);
	// Muted: the frame goes out as silence, not dropped.
	XCTAssertEqual(TGGroupCallMixerMicFrame(frame, 960, 1), 0);
	XCTAssertEqual(frame[1], 0);
	XCTAssertEqual(frame[959], 0);
}

@end
