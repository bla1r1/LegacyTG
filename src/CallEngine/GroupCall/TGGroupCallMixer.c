//
// TGGroupCallMixer.c - multi-SSRC Opus decoder, jitter playout and PCM mixer.
//
#include "TGGroupCallMixer.h"
#include "TGCallJitter.h"
#include "TGCallExpand.h"
#include "TGCallPlayout.h"
#include <opus.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

#define TG_MIXER_SLOT_IDLE_MS 1500
#define TG_MIXER_FIFO_CAP     6720

typedef struct {
	uint32_t ssrc;
	int      active;
	int64_t  lastPacketMs;
	OpusDecoder *decoder;
	TGJitter    *jitter;
	TGExpand     expand;
	int16_t      fifo[TG_MIXER_FIFO_CAP];
	size_t       fifoLen;
	int          lastRms;
} TGMixerSlot;

typedef struct {
	uint32_t ssrc;
	int      used;
	int      muted;
	float    gain;
} TGMixerGain;

struct TGGroupCallMixer {
	pthread_mutex_t lock;
	int maxSlots;
	TGMixerSlot slots[TG_GROUP_MIXER_MAX_SLOTS];
	TGMixerGain gains[TG_GROUP_MIXER_MAX_GAINS];
	int gainCursor;
};

static float TGMixerGainForSsrcLocked(TGGroupCallMixer *m, uint32_t ssrc) {
	for (int i = 0; i < TG_GROUP_MIXER_MAX_GAINS; i++) {
		if (m->gains[i].used && m->gains[i].ssrc == ssrc) {
			return m->gains[i].muted ? 0.0f : m->gains[i].gain;
		}
	}
	return 1.0f;
}

static void TGMixerResetSlotLocked(TGMixerSlot *slot) {
	if (slot->decoder) {
		opus_decoder_destroy(slot->decoder);
		slot->decoder = NULL;
	}
	if (slot->jitter) {
		TGJitterFree(slot->jitter);
		slot->jitter = NULL;
	}
	slot->ssrc = 0;
	slot->active = 0;
	slot->lastPacketMs = 0;
	slot->fifoLen = 0;
	slot->lastRms = 0;
}

TGGroupCallMixer *TGGroupCallMixerCreate(int maxSlots) {
	if (maxSlots < 1) maxSlots = 1;
	if (maxSlots > TG_GROUP_MIXER_MAX_SLOTS) maxSlots = TG_GROUP_MIXER_MAX_SLOTS;
	TGGroupCallMixer *m = (TGGroupCallMixer *)calloc(1, sizeof(TGGroupCallMixer));
	if (!m) return NULL;
	pthread_mutex_init(&m->lock, NULL);
	m->maxSlots = maxSlots;
	return m;
}

void TGGroupCallMixerDestroy(TGGroupCallMixer *m) {
	if (!m) return;
	pthread_mutex_lock(&m->lock);
	for (int i = 0; i < m->maxSlots; i++) {
		TGMixerResetSlotLocked(&m->slots[i]);
	}
	pthread_mutex_unlock(&m->lock);
	pthread_mutex_destroy(&m->lock);
	free(m);
}

void TGGroupCallMixerSetGain(TGGroupCallMixer *m, uint32_t ssrc,
                             int volumeLevel, int muted) {
	if (!m || ssrc == 0) return;
	if (volumeLevel < 0) volumeLevel = 0;
	if (volumeLevel > 20000) volumeLevel = 20000;
	float gain = (float)volumeLevel / 10000.0f;

	pthread_mutex_lock(&m->lock);
	int freeIdx = -1;
	for (int i = 0; i < TG_GROUP_MIXER_MAX_GAINS; i++) {
		if (m->gains[i].used && m->gains[i].ssrc == ssrc) {
			m->gains[i].gain = gain;
			m->gains[i].muted = muted ? 1 : 0;
			pthread_mutex_unlock(&m->lock);
			return;
		}
		if (!m->gains[i].used && freeIdx < 0)
			freeIdx = i;
	}
	int idx = (freeIdx >= 0) ? freeIdx : (m->gainCursor++ % TG_GROUP_MIXER_MAX_GAINS);
	m->gains[idx].ssrc = ssrc;
	m->gains[idx].used = 1;
	m->gains[idx].gain = gain;
	m->gains[idx].muted = muted ? 1 : 0;
	pthread_mutex_unlock(&m->lock);
}

static TGMixerSlot *TGMixerSlotForSsrcLocked(TGGroupCallMixer *m, uint32_t ssrc, int64_t nowMs) {
	int freeIdx = -1;
	int oldestIdx = 0;
	int64_t oldestMs = m->slots[0].lastPacketMs;

	for (int i = 0; i < m->maxSlots; i++) {
		if (m->slots[i].active) {
			if (m->slots[i].ssrc == ssrc) {
				m->slots[i].lastPacketMs = nowMs;
				return &m->slots[i];
			}
			if (m->slots[i].lastPacketMs < oldestMs) {
				oldestMs = m->slots[i].lastPacketMs;
				oldestIdx = i;
			}
		} else if (freeIdx < 0) {
			freeIdx = i;
		}
	}

	int idx = (freeIdx >= 0) ? freeIdx : oldestIdx;
	TGMixerSlot *slot = &m->slots[idx];
	TGMixerResetSlotLocked(slot);

	int err = 0;
	slot->decoder = opus_decoder_create(TG_GROUP_MIXER_SAMPLE_RATE, 1, &err);
	if (err != OPUS_OK || !slot->decoder) {
		slot->decoder = NULL;
		return NULL;
	}
	slot->jitter = TGJitterCreate();
	if (!slot->jitter) {
		opus_decoder_destroy(slot->decoder);
		slot->decoder = NULL;
		return NULL;
	}
	TGExpandInit(&slot->expand);
	slot->ssrc = ssrc;
	slot->active = 1;
	slot->lastPacketMs = nowMs;
	slot->fifoLen = 0;
	slot->lastRms = 0;
	return slot;
}

void TGGroupCallMixerPutPacket(TGGroupCallMixer *m, uint32_t ssrc,
                               uint16_t seq, uint32_t timestamp,
                               const uint8_t *opusBytes, size_t opusLen,
                               int64_t nowMs) {
	if (!m || ssrc == 0 || !opusBytes || opusLen == 0)
		return;
	int samples = opus_packet_get_nb_samples(opusBytes, (opus_int32)opusLen,
	                                         TG_GROUP_MIXER_SAMPLE_RATE);
	if (samples <= 0)
		samples = 960;

	pthread_mutex_lock(&m->lock);
	TGMixerSlot *slot = TGMixerSlotForSsrcLocked(m, ssrc, nowMs);
	if (slot && slot->jitter) {
		TGJitterPut(slot->jitter, seq, timestamp, samples, opusBytes, opusLen, nowMs);
	}
	pthread_mutex_unlock(&m->lock);
}

int TGGroupCallMixerMicFrame(int16_t *pcm, size_t count, int muted) {
	if (!pcm)
		return 0;
	if (muted) {
		memset(pcm, 0, count * sizeof(int16_t));
		return 0;
	}
	return TGGroupCallMixerComputeRms(pcm, count);
}

int TGGroupCallMixerComputeRms(const int16_t *pcm, size_t count) {
	if (!pcm || count == 0) return 0;
	double sum = 0.0;
	for (size_t i = 0; i < count; i++) {
		double v = (double)pcm[i];
		sum += v * v;
	}
	return (int)sqrt(sum / (double)count);
}

size_t TGGroupCallMixerMix(TGGroupCallMixer *m, int16_t *outPcm,
                           size_t numSamples, int64_t nowMs,
                           uint32_t *outActiveSpeakerSsrc) {
	if (!outPcm || numSamples == 0)
		return 0;
	if (numSamples > 2880)
		numSamples = 2880;
	if (!m) {
		memset(outPcm, 0, numSamples * sizeof(int16_t));
		if (outActiveSpeakerSsrc) *outActiveSpeakerSsrc = 0;
		return numSamples;
	}

	int32_t acc[2880];
	memset(acc, 0, numSamples * sizeof(int32_t));
	int16_t decoded[5760];

	uint32_t loudestSsrc = 0;
	int loudestRms = 180; // noise floor threshold

	pthread_mutex_lock(&m->lock);
	for (int i = 0; i < m->maxSlots; i++) {
		TGMixerSlot *slot = &m->slots[i];
		if (!slot->active) continue;

		// Retire silent speakers so slots and Opus decoders stay free.
		if (nowMs > slot->lastPacketMs && (nowMs - slot->lastPacketMs) > TG_MIXER_SLOT_IDLE_MS) {
			TGMixerResetSlotLocked(slot);
			continue;
		}

		while (slot->fifoLen < numSamples) {
			TGJitterAction action = TGJitterSilence;
			int n = TGPlayoutStep(slot->jitter, slot->decoder, &slot->expand, decoded, &action);
			if (n <= 0) break;
			if (slot->fifoLen + (size_t)n > TG_MIXER_FIFO_CAP) {
				n = (int)(TG_MIXER_FIFO_CAP - slot->fifoLen);
			}
			if (n > 0) {
				memcpy(slot->fifo + slot->fifoLen, decoded, (size_t)n * sizeof(int16_t));
				slot->fifoLen += (size_t)n;
			}
		}

		size_t take = slot->fifoLen < numSamples ? slot->fifoLen : numSamples;
		if (take == 0) continue;

		float gain = TGMixerGainForSsrcLocked(m, slot->ssrc);
		if (gain > 0.0001f) {
			int32_t gainQ12 = (int32_t)(gain * 4096.0f + 0.5f);
			for (size_t k = 0; k < take; k++) {
				acc[k] += ((int32_t)slot->fifo[k] * gainQ12) >> 12;
			}
			int rms = TGGroupCallMixerComputeRms(slot->fifo, take);
			slot->lastRms = rms;
			if (rms > loudestRms) {
				loudestRms = rms;
				loudestSsrc = slot->ssrc;
			}
		} else {
			slot->lastRms = 0;
		}

		if (take < slot->fifoLen) {
			memmove(slot->fifo, slot->fifo + take, (slot->fifoLen - take) * sizeof(int16_t));
		}
		slot->fifoLen -= take;
	}
	pthread_mutex_unlock(&m->lock);

	for (size_t k = 0; k < numSamples; k++) {
		int32_t s = acc[k];
		if (s > 32767) s = 32767;
		else if (s < -32768) s = -32768;
		outPcm[k] = (int16_t)s;
	}

	if (outActiveSpeakerSsrc)
		*outActiveSpeakerSsrc = loudestSsrc;
	return numSamples;
}

int TGGroupCallMixerActiveSlotCount(TGGroupCallMixer *m) {
	if (!m) return 0;
	int count = 0;
	pthread_mutex_lock(&m->lock);
	for (int i = 0; i < m->maxSlots; i++) {
		if (m->slots[i].active) count++;
	}
	pthread_mutex_unlock(&m->lock);
	return count;
}
