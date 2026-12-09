//
// TGGroupCallSignaling.m - Telegram SFU group-call JSON join payload builder & parser.
//
#import "TGGroupCallSignaling.h"
#include <stdlib.h>

@interface TGGroupCallServerParams ()
@property (nonatomic, copy) NSString *peerUfrag;
@property (nonatomic, copy) NSString *peerPwd;
@property (nonatomic, copy) NSString *peerFingerprint;
@property (nonatomic, assign) BOOL localDtlsClient;
@property (nonatomic, copy) NSArray<NSString *> *iceCandidateLines;
@property (nonatomic, assign) uint8_t audioPayloadType;
@property (nonatomic, assign) uint8_t audioLevelExtId;
@property (nonatomic, assign) uint8_t videoH264PayloadType;
@property (nonatomic, assign) uint8_t videoVP8PayloadType;
@property (nonatomic, copy) NSString *videoEndpoint;
@end

@implementation TGGroupCallServerParams
@end

@implementation TGGroupCallSignaling

+ (NSString *)randomIceStringOfLength:(NSUInteger)length {
	static NSString *const alphabet = @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789";
	NSMutableString *out = [NSMutableString stringWithCapacity:length];
	for (NSUInteger i = 0; i < length; i++) {
		[out appendFormat:@"%C", [alphabet characterAtIndex:arc4random_uniform((uint32_t)alphabet.length)]];
	}
	return out;
}

+ (int32_t)randomAudioSourceId {
	// Keep positive non-zero 31-bit value so both signed int32_t TDLib fields
	// and unsigned uint32_t RTP SSRC headers agree without sign mismatch.
	int32_t v = (int32_t)(arc4random() & 0x7FFFFFFFu);
	return v ? v : 1;
}

+ (NSString *)buildJoinPayloadWithUfrag:(NSString *)ufrag
                                    pwd:(NSString *)pwd
                            fingerprint:(NSString *)sha256Fingerprint
                          audioSourceId:(int32_t)audioSourceId
                              videoSsrc:(uint32_t)videoSsrc
                           videoFecSsrc:(uint32_t)videoFecSsrc {
	if (!ufrag.length || !pwd.length || !sha256Fingerprint.length)
		return nil;

	NSMutableDictionary *payload = [NSMutableDictionary dictionary];
	payload[@"ufrag"] = ufrag;
	payload[@"pwd"] = pwd;
	payload[@"fingerprints"] = @[
		@{
			@"hash" : @"sha-256",
			@"setup" : @"active",
			@"fingerprint" : sha256Fingerprint,
		}
	];
	payload[@"ssrc"] = @(audioSourceId);

	if (videoSsrc != 0) {
		NSMutableArray *groups = [NSMutableArray array];
		if (videoFecSsrc != 0) {
			[groups addObject:@{
				@"semantics" : @"FID",
				@"sources" : @[@(videoSsrc), @(videoFecSsrc)],
			}];
		} else {
			[groups addObject:@{
				@"semantics" : @"SIM",
				@"sources" : @[@(videoSsrc)],
			}];
		}
		payload[@"ssrc-groups"] = groups;
	}

	NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
	if (!data.length)
		return nil;
	return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

static NSDictionary *TGGCSDict(id obj) {
	return [obj isKindOfClass:[NSDictionary class]] ? obj : nil;
}

static NSArray *TGGCSArray(id obj) {
	return [obj isKindOfClass:[NSArray class]] ? obj : nil;
}

static NSString *TGGCSString(id obj) {
	if ([obj isKindOfClass:[NSString class]])
		return obj;
	if ([obj isKindOfClass:[NSNumber class]])
		return [obj stringValue];
	return nil;
}

+ (TGGroupCallServerParams *)parseServerPayload:(NSString *)jsonString
                                          error:(NSString **)outError {
	if (!jsonString.length) {
		if (outError) *outError = @"Empty group-call join payload.";
		return nil;
	}
	NSData *data = [jsonString dataUsingEncoding:NSUTF8StringEncoding];
	NSError *jsonErr = nil;
	NSDictionary *root = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonErr];
	if (![root isKindOfClass:[NSDictionary class]]) {
		if (outError) *outError = jsonErr.localizedDescription ?: @"Invalid group-call join payload JSON.";
		return nil;
	}

	// Telegram SFU nests ICE/DTLS under "transport", while some test fixtures
	// place them at the root. Accept both.
	NSDictionary *transport = TGGCSDict(root[@"transport"]) ?: root;
	NSString *ufrag = TGGCSString(transport[@"ufrag"]);
	NSString *pwd = TGGCSString(transport[@"pwd"]);
	if (!ufrag.length || !pwd.length) {
		if (outError) *outError = @"Missing ICE credentials in group-call payload.";
		return nil;
	}

	NSString *fingerprint = nil;
	BOOL localClient = YES;
	for (NSDictionary *fp in TGGCSArray(transport[@"fingerprints"])) {
		NSDictionary *entry = TGGCSDict(fp);
		if (!entry) continue;
		NSString *val = TGGCSString(entry[@"fingerprint"]);
		if (!val.length) continue;
		fingerprint = val;
		NSString *setup = [TGGCSString(entry[@"setup"]) lowercaseString];
		if ([setup isEqualToString:@"active"])
			localClient = NO;
		else
			localClient = YES;
		break;
	}
	if (!fingerprint.length) {
		if (outError) *outError = @"Missing DTLS fingerprint in group-call payload.";
		return nil;
	}

	NSMutableArray<NSString *> *candidateLines = [NSMutableArray array];
	for (id item in TGGCSArray(transport[@"candidates"])) {
		if ([item isKindOfClass:[NSString class]]) {
			if ([(NSString *)item length])
				[candidateLines addObject:item];
			continue;
		}
		NSDictionary *cand = TGGCSDict(item);
		if (!cand) continue;
		NSString *protocol = [TGGCSString(cand[@"protocol"]) lowercaseString] ?: @"udp";
		if (![protocol isEqualToString:@"udp"])
			continue;
		NSString *ip = TGGCSString(cand[@"ip"]);
		NSString *port = TGGCSString(cand[@"port"]);
		if (!ip.length || !port.length || [port intValue] <= 0)
			continue;
		NSString *foundation = TGGCSString(cand[@"foundation"]) ?: @"1";
		NSString *component = TGGCSString(cand[@"component"]) ?: @"1";
		NSString *priority = TGGCSString(cand[@"priority"]) ?: @"2130706431";
		NSString *type = TGGCSString(cand[@"type"]) ?: @"host";
		NSString *gen = TGGCSString(cand[@"generation"]) ?: @"0";
		NSString *line = [NSString stringWithFormat:@"candidate:%@ %@ %@ %@ %@ %@ typ %@ generation %@",
		                  foundation, component, protocol, priority, ip, port, type, gen];
		[candidateLines addObject:line];
	}
	if (!candidateLines.count) {
		if (outError) *outError = @"No usable UDP ICE candidates in group-call payload.";
		return nil;
	}

	uint8_t audioPt = 111;
	uint8_t audioLevelExt = 0;
	NSDictionary *audio = TGGCSDict(root[@"audio"]);
	for (NSDictionary *pt in TGGCSArray(audio[@"payload-types"])) {
		NSDictionary *entry = TGGCSDict(pt);
		if (!entry) continue;
		NSString *name = [TGGCSString(entry[@"name"]) lowercaseString];
		if ([name isEqualToString:@"opus"]) {
			int ptId = [entry[@"id"] intValue];
			if (ptId > 0 && ptId < 128) {
				audioPt = (uint8_t)ptId;
				break;
			}
		}
	}
	for (NSDictionary *ext in TGGCSArray(audio[@"rtp-hdrexts"])) {
		NSDictionary *entry = TGGCSDict(ext);
		if (!entry) continue;
		NSString *uri = TGGCSString(entry[@"uri"]);
		if ([uri rangeOfString:@"ssrc-audio-level"].location != NSNotFound) {
			int extId = [entry[@"id"] intValue];
			if (extId > 0 && extId < 15) {
				audioLevelExt = (uint8_t)extId;
				break;
			}
		}
	}

	uint8_t h264Pt = 0;
	uint8_t vp8Pt = 0;
	NSDictionary *video = TGGCSDict(root[@"video"]);
	for (NSDictionary *pt in TGGCSArray(video[@"payload-types"])) {
		NSDictionary *entry = TGGCSDict(pt);
		if (!entry) continue;
		NSString *name = [TGGCSString(entry[@"name"]) lowercaseString];
		int ptId = [entry[@"id"] intValue];
		if (ptId <= 0 || ptId >= 128) continue;
		if ([name isEqualToString:@"h264"] && h264Pt == 0)
			h264Pt = (uint8_t)ptId;
		else if ([name isEqualToString:@"vp8"] && vp8Pt == 0)
			vp8Pt = (uint8_t)ptId;
	}

	TGGroupCallServerParams *params = [[TGGroupCallServerParams alloc] init];
	params.peerUfrag = ufrag;
	params.peerPwd = pwd;
	params.peerFingerprint = fingerprint;
	params.localDtlsClient = localClient;
	params.iceCandidateLines = candidateLines;
	params.audioPayloadType = audioPt;
	params.audioLevelExtId = audioLevelExt;
	params.videoH264PayloadType = h264Pt;
	params.videoVP8PayloadType = vp8Pt;
	params.videoEndpoint = TGGCSString(video[@"endpoint"]) ?: @"";
	return params;
}

@end
