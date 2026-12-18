//
// TGDevHeap.h - live objects by class, to find what a closed screen leaves
// behind. A leak is a class whose count grows with every opening.
//
//   itglegacy://bench/heap/mark      remember the counts
//   itglegacy://bench/heap/<label>   log what grew since, see scripts/leaks.sh
//   itglegacy://bench/heap/who/<Class>  log what points at its last live instance
//   itglegacy://bench/peak/start     watch the resident size from here
//   itglegacy://bench/peak/<label>   log its highest, see scripts/leaks.sh --peak
//
#import <Foundation/Foundation.h>

void TGDevHeapMark(void);
void TGDevHeapWho(NSString *className);
void TGDevHeapLog(NSString *label);
void TGDevPeakStart(void);
void TGDevPeakLog(NSString *label);
