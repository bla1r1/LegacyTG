//
// TGGroupCallMixer.h - multi-SSRC Opus decoder, jitter playout and PCM mixer.
//
// Pure C. Bounded slot pool (6 on Vintage/Legacy, 12 on Modern/Full) keeps
// RAM and CPU predictable on 32-bit hardware.
//
#ifndef TG_GROUP_CALL_MIXER_H
#define TG_GROUP_CALL_MIXER_H

#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define TG_GROUP_MIXER_SAMPLE_RATE 48000
#define TG_GROUP_MIXER_MAX_SLOTS   12
#define TG_GROUP_MIXER_MAX_GAINS   32

typedef struct TGGroupCallMixer TGGroupCallMixer;

/// Creates a mixer with at most `maxSlots` simultaneous Opus decoders (clamped 1..12).
TGGroupCallMixer *TGGroupCallMixerCreate(int maxSlots);
void TGGroupCallMixerDestroy(TGGroupCallMixer *mixer);

/// Sets per-participant volume (TDLib scale 1..20000, 10000 = 100%) and mute flag.
/// Stored even if the SSRC is currently silent.
void TGGroupCallMixerSetGain(TGGroupCallMixer *mixer, uint32_t ssrc,
                             int volumeLevel, int muted);

/// Feeds one decrypted Opus RTP payload for `ssrc` into its playout buffer.
/// Safe to call from the network reader thread.
void TGGroupCallMixerPutPacket(TGGroupCallMixer *mixer, uint32_t ssrc,
                               uint16_t seq, uint32_t timestamp,
                               const uint8_t *opusBytes, size_t opusLen,
                               int64_t nowMs);

/// Decodes and mixes up to `numSamples` (max 2880) of 48 kHz mono PCM into `outPcm`.
/// Returns `numSamples`. Sets `*outActiveSpeakerSsrc` (when non-NULL) to the loudest
/// active speaker SSRC, or 0 if all speakers are silent.
size_t TGGroupCallMixerMix(TGGroupCallMixer *mixer, int16_t *outPcm,
                           size_t numSamples, int64_t nowMs,
                           uint32_t *outActiveSpeakerSsrc);

/// Number of currently active speaker slots (for diagnostics & tests).
int TGGroupCallMixerActiveSlotCount(TGGroupCallMixer *mixer);

/// Computes RMS amplitude (0..32767) of a mono PCM frame (used for local VAD).
int TGGroupCallMixerComputeRms(const int16_t *pcm, size_t count);

/// The microphone frame to send. Muted still sends, as silence: Telegram's
/// SFU stops forwarding the others' audio to an endpoint that sends nothing,
/// so a muted listener heard no one. Returns the frame's RMS (0 when muted).
int TGGroupCallMixerMicFrame(int16_t *pcm, size_t count, int muted);

#ifdef __cplusplus
}
#endif

#endif
