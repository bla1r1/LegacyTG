//
// TGGroupCallSrtp.c - multi-SSRC SRTP/SRTCP demuxer for Telegram SFU group calls.
//
#include "TGGroupCallSrtp.h"
#include <string.h>

void TGGroupSrtpInit(TGGroupSrtp *s, const uint8_t exporter[60], int isClient) {
	if (!s || !exporter) return;
	memset(s, 0, sizeof(*s));

	uint8_t sendKey[TGSrtpKeyLength], sendSalt[TGSrtpSaltLength];
	TGSrtpSplitExporter(exporter, isClient, sendKey, sendSalt, s->recvKey, s->recvSalt);

	TGSrtpContextInit(&s->sendAudio, sendKey, sendSalt);
	TGSrtpContextInit(&s->sendVideo, sendKey, sendSalt);
	TGSrtcpContextInit(&s->sendRtcp, sendKey, sendSalt);
	TGSrtcpContextInit(&s->recvRtcp, s->recvKey, s->recvSalt);
	s->initialized = 1;
}

int TGGroupSrtpProtectAudio(TGGroupSrtp *s, uint8_t *packet, size_t length,
                            size_t capacity, size_t *outLength) {
	if (!s || !s->initialized) return -1;
	return TGSrtpProtect(&s->sendAudio, packet, length, capacity, outLength);
}

int TGGroupSrtpProtectVideo(TGGroupSrtp *s, uint8_t *packet, size_t length,
                            size_t capacity, size_t *outLength) {
	if (!s || !s->initialized) return -1;
	return TGSrtpProtect(&s->sendVideo, packet, length, capacity, outLength);
}

static TGGroupSrtpSlot *TGGroupSrtpSlotForSsrc(TGGroupSrtp *s, uint32_t ssrc, int64_t nowMs) {
	int freeIdx = -1;
	int oldestIdx = 0;
	int64_t oldestMs = s->recvSlots[0].lastUsedMs;

	for (int i = 0; i < TG_GROUP_SRTP_MAX_STREAMS; i++) {
		if (s->recvSlots[i].active) {
			if (s->recvSlots[i].ssrc == ssrc) {
				s->recvSlots[i].lastUsedMs = nowMs;
				return &s->recvSlots[i];
			}
			if (s->recvSlots[i].lastUsedMs < oldestMs) {
				oldestMs = s->recvSlots[i].lastUsedMs;
				oldestIdx = i;
			}
		} else if (freeIdx < 0) {
			freeIdx = i;
		}
	}

	int idx = (freeIdx >= 0) ? freeIdx : oldestIdx;
	TGGroupSrtpSlot *slot = &s->recvSlots[idx];
	memset(slot, 0, sizeof(*slot));
	slot->ssrc = ssrc;
	slot->lastUsedMs = nowMs;
	slot->active = 1;
	TGSrtpContextInit(&slot->ctx, s->recvKey, s->recvSalt);
	return slot;
}

int TGGroupSrtpUnprotectRtp(TGGroupSrtp *s, uint8_t *packet, size_t length,
                            int64_t nowMs, size_t *outLength,
                            uint32_t *outSsrc, uint8_t *outPayloadType) {
	if (!s || !s->initialized || !packet || length < 12 + TGSrtpTagLength)
		return -1;
	uint32_t ssrc = ((uint32_t)packet[8] << 24) |
	                ((uint32_t)packet[9] << 16) |
	                ((uint32_t)packet[10] << 8) |
	                (uint32_t)packet[11];
	uint8_t pt = packet[1] & 0x7F;

	TGGroupSrtpSlot *slot = TGGroupSrtpSlotForSsrc(s, ssrc, nowMs);
	int rc = TGSrtpUnprotect(&slot->ctx, packet, length, outLength);
	if (rc == 0) {
		if (outSsrc) *outSsrc = ssrc;
		if (outPayloadType) *outPayloadType = pt;
	}
	return rc;
}

int TGGroupSrtpProtectRtcp(TGGroupSrtp *s, uint8_t *packet, size_t length,
                           size_t capacity, size_t *outLength) {
	if (!s || !s->initialized) return -1;
	return TGSrtcpProtect(&s->sendRtcp, packet, length, capacity, ++s->srtcpIndex, outLength);
}

int TGGroupSrtpUnprotectRtcp(TGGroupSrtp *s, uint8_t *packet, size_t length,
                             size_t *outLength) {
	if (!s || !s->initialized) return -1;
	return TGSrtcpUnprotect(&s->recvRtcp, packet, length, outLength);
}
