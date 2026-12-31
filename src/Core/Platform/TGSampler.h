//
// TGSampler.h - a main-thread stack sampler for devices Instruments cannot
// reach (no Developer Disk Image exists for iOS 6/7 in current Xcode).
//
// A background thread suspends the main thread every `intervalUs`, walks its
// frame-pointer chain and stores raw return addresses into a buffer allocated
// up front: the suspended thread may hold the malloc lock, so nothing between
// suspend and resume may allocate. scripts/bench.sh turns the dump into a
// ranked list of functions.
//
#pragma once
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Must be called on the main thread. Returns 0 if a run is already going.
int TGSamplerStart(unsigned intervalUs, unsigned maxSamples);

/// Stops sampling and writes the dump to `path`. Returns the sample count.
int TGSamplerStopAndWrite(const char *path);

/// Where the single core went between two calls: this process per thread
/// (by name), the rest of the system, and idle. The main thread sampling
/// idle while frames drop means the time went to one of the other two.
/// The first call only takes the baseline and returns 0; each later call
/// writes one line into `out` and starts the next interval.
int TGCpuSplit(char *out, size_t cap);

#ifdef __cplusplus
}
#endif

#ifdef __cplusplus
extern "C" {
#endif

/// One line on where resident memory sits, vmmap-style: by VM tag (malloc,
/// CoreAnimation, CGImage...), mapped files apart, plus malloc's own count of
/// live bytes. Resident is what jetsam weighs; virtual size is not.
void TGMemoryBreakdown(char *out, size_t cap);

/// Sizes of live malloc blocks of 64 KB and up, largest first.
void TGMallocBigBlocks(char *out, size_t cap);

#ifdef __cplusplus
}
#endif

#if TG_DEV
#ifdef __cplusplus
extern "C" {
#endif

/// Records every pass of the main run loop that takes `budgetMs` or more: no
/// frame, tap or key gets through during one, so each is a freeze somebody
/// saw. Main's stack is kept every 10 ms of it, and main's own CPU time apart
/// from the clock's: the difference is waiting, for a lock, a file or the one
/// core. Safe from a constructor; the launch then counts as the first pass.
void TGHangsStart(double budgetMs);

int TGHangsRecording(void);

/// What the passes that follow are filed under: the route being driven.
void TGHangsLabel(const char *label);

/// Writes the dump for scripts/bench_report.py and stops. Returns the count.
int TGHangsStopAndWrite(const char *path);

#ifdef __cplusplus
}
#endif
#endif
