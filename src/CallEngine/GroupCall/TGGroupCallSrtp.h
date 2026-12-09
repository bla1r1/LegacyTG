//
// TGGroupCallSrtp.h - multi-SSRC SRTP/SRTCP demuxer for Telegram SFU group calls.
//
// Pure C, zero allocations per packet. Each incoming SSRC keeps its own
// TGSrtpContext (ROC + replay window) derived from the shared DTLS exporter key.
//
#ifndef TG_GROUP_CALL_SRTP_H
#define TG_GROUP_CALL_SRTP_H

#include "TGCallSrtp.h"
#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define TG_GROUP_SRTP_MAX_STREAMS 16

typedef struct {
	uint32_t ssrc;
	int64_t  lastUsedMs;
	int      active;
	TGSrtpContext ctx;
} TGGroupSrtpSlot;

typedef struct {
	int      initialized;
	uint8_t  recvKey[TGSrtpKeyLength];
	uint8_t  recvSalt[TGSrtpSaltLength];
	TGSrtpContext sendAudio;
	TGSrtpContext sendVideo;
	TGSrtpContext sendRtcp;
	TGSrtpContext recvRtcp;
	uint32_t srtcpIndex;
	TGGroupSrtpSlot recvSlots[TG_GROUP_SRTP_MAX_STREAMS];
} TGGroupSrtp;

void TGGroupSrtpInit(TGGroupSrtp *s, const uint8_t exporter[60], int isClient);

int TGGroupSrtpProtectAudio(TGGroupSrtp *s, uint8_t *packet, size_t length,
                            size_t capacity, size_t *outLength);

int TGGroupSrtpProtectVideo(TGGroupSrtp *s, uint8_t *packet, size_t length,
                            size_t capacity, size_t *outLength);

/// Decrypts and verifies an incoming SRTP packet for any SSRC, creating or
/// LRU-evicting a per-SSRC TGSrtpContext as needed.
int TGGroupSrtpUnprotectRtp(TGGroupSrtp *s, uint8_t *packet, size_t length,
                            int64_t nowMs, size_t *outLength,
                            uint32_t *outSsrc, uint8_t *outPayloadType);

int TGGroupSrtpProtectRtcp(TGGroupSrtp *s, uint8_t *packet, size_t length,
                           size_t capacity, size_t *outLength);

int TGGroupSrtpUnprotectRtcp(TGGroupSrtp *s, uint8_t *packet, size_t length,
                             size_t *outLength);

#ifdef __cplusplus
}
#endif

#endif
