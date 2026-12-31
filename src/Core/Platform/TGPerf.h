//
// TGPerf.h - the two numbers this hardware argues about: milliseconds and
// resident bytes.
//
// An iPod touch 4 has one in-order 800 MHz core and ~40 MB before jetsam, so
// "feels slow" has to become a number before anything is optimised. These
// report only when a budget is blown, which keeps them in the shipping build:
// a quiet log is the normal case and the cost is one mach_absolute_time.
//
#pragma once
#include <stddef.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#endif

#ifdef __cplusplus
extern "C" {
#endif

/// Milliseconds from an arbitrary origin, monotonic.
double TGPerfNow(void);

/// Logs `what` if it took longer than `budgetMs`. `detail` may be NULL.
void TGPerfReport(const char *what, const char *detail, double startMs, double budgetMs);

/// This process's resident size, or 0 if the kernel would not say.
size_t TGPerfResidentBytes(void);

/// Logs the resident size with a label, every time - called at the handful of
/// points worth a line (chat opened, history loaded).
void TGPerfReportMemory(const char *what);

#ifdef __OBJC__
/// NSLog that does not wait for syslogd: on iOS 6 each line is a round trip
/// to it, and main stood 639 ms behind one on an iPod touch 4. The line is in
/// stderr when this returns and in the system log a moment later. build.py
/// puts this header into every Objective-C source of the app.
void TGLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
#define NSLog TGLog
#endif

#ifdef __cplusplus
}
#endif
