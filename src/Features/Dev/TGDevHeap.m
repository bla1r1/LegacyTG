//
// TGDevHeap.m - see TGDevHeap.h.
//
#import "TGDevHeap.h"
#import <objc/runtime.h>
#include <malloc/malloc.h>
#include <mach/mach.h>
#include <stdlib.h>
#include <pthread.h>
#include <unistd.h>
#include <execinfo.h>
#include <mach-o/dyld.h>
#import "TGSampler.h"

#if TG_DEV

// Everything is allocated before the walk: the zones are locked during it.
static uintptr_t *sClasses;        // sorted
static uint32_t *sSizes, *sCounts, *sMarked;
static int sClassCount;
static size_t sMarkedBytes;

static int TGByAddress(const void *a, const void *b) {
	uintptr_t x = *(const uintptr_t *)a, y = *(const uintptr_t *)b;
	return x < y ? -1 : x > y;
}

static kern_return_t TGHeapRead(task_t task, vm_address_t address, vm_size_t size, void **local) {
	*local = (void *)address;      // our own memory
	return KERN_SUCCESS;
}

static void TGHeapVisit(task_t task, void *context, unsigned type, vm_range_t *ranges, unsigned count) {
	for (unsigned i = 0; i < count; i++){
		if (ranges[i].size < sizeof(uintptr_t))
			continue;
		uintptr_t isa = *(uintptr_t *)ranges[i].address;
#if __LP64__
		isa &= 0x0000000ffffffff8ULL;
#endif
		int low = 0, high = sClassCount - 1;
		while (low <= high){
			int mid = (low + high) / 2;
			if (sClasses[mid] == isa){
				if (ranges[i].size >= sSizes[mid])
					sCounts[mid]++;
				break;
			}
			if (sClasses[mid] < isa)
				low = mid + 1;
			else
				high = mid - 1;
		}
	}
}

// Who points at one object: the last live instance of a class, then every
// heap block holding its address.
static uintptr_t sWantedClass, sWanted;
static struct { uintptr_t address, size, offset; } sHolders[64];
static int sHolderCount;

static void TGHeapFind(task_t task, void *context, unsigned type, vm_range_t *ranges, unsigned count) {
	for (unsigned i = 0; i < count; i++){
		uintptr_t *words = (uintptr_t *)ranges[i].address;
		size_t length = ranges[i].size / sizeof(uintptr_t);
		if (!sWanted){
			if (length && words[0] == sWantedClass)
				*(uintptr_t *)context = ranges[i].address;
			continue;
		}
		for (size_t w = 0; w < length && sHolderCount < 64; w++)
			if (words[w] == sWanted){
				sHolders[sHolderCount].address = ranges[i].address;
				sHolders[sHolderCount].size = ranges[i].size;
				sHolders[sHolderCount++].offset = w * sizeof(uintptr_t);
			}
	}
}

static void TGHeapWalk(void (*visit)(task_t, void *, unsigned, vm_range_t *, unsigned), void *context) {
	vm_address_t *zones = NULL;
	unsigned zoneCount = 0;
	if (malloc_get_all_zones(mach_task_self(), TGHeapRead, &zones, &zoneCount) != KERN_SUCCESS)
		return;
	for (unsigned i = 0; i < zoneCount; i++){
		malloc_zone_t *zone = (malloc_zone_t *)zones[i];
		if (!zone || !zone->introspect || !zone->introspect->enumerator)
			continue;
		zone->introspect->force_lock(zone);
		zone->introspect->enumerator(mach_task_self(), context, MALLOC_PTR_IN_USE_RANGE_TYPE,
				(vm_address_t)zone, TGHeapRead, visit);
		zone->introspect->force_unlock(zone);
	}
}

void TGDevHeapWho(NSString *className) {
	uintptr_t found = 0;
	sWantedClass = (uintptr_t)(__bridge void *)NSClassFromString(className);
	sWanted = 0;
	sHolderCount = 0;
	if (sWantedClass)
		TGHeapWalk(TGHeapFind, &found);
	if (!found){
		NSLog(@"[heap] who %@: none alive", className);
		return;
	}
	sWanted = found;
	TGHeapWalk(TGHeapFind, NULL);
	NSLog(@"[heap] who %@ %p, retain count %ld, %d holders", className, (void *)found,
			(long)CFGetRetainCount((CFTypeRef)found), sHolderCount);
	for (int i = 0; i < sHolderCount; i++){
		uintptr_t *words = (uintptr_t *)sHolders[i].address;
		const char *name = "?";
		for (int c = 0; c < sClassCount; c++)
			if (sClasses[c] == words[0])
				name = class_getName((__bridge Class)(void *)sClasses[c]);
		// The fourth word of a block is its function: scripts name it.
		NSLog(@"[heap] who   %p +%lu of %lu %s code %p", (void *)words, (unsigned long)sHolders[i].offset,
				(unsigned long)sHolders[i].size, name,
				strstr(name, "Block__") ? (void *)words[sizeof(void *) == 4 ? 3 : 2] : NULL);
	}
}

/// Counts into sCounts; returns the bytes in use.
static size_t TGHeapCount(void) {
	if (!sClasses){
		// The list is taken once, at the mark: the warm-up opened every screen.
		sClassCount = objc_getClassList(NULL, 0);
		Class *list = (Class *)calloc((size_t)sClassCount, sizeof(Class));
		int got = objc_getClassList((__unsafe_unretained Class *)(void *)list, sClassCount);
		sClassCount = MIN(got, sClassCount);
		sClasses = (uintptr_t *)(void *)list;
		qsort(sClasses, (size_t)sClassCount, sizeof(uintptr_t), TGByAddress);
		sSizes = calloc((size_t)sClassCount, sizeof(uint32_t));
		sCounts = calloc((size_t)sClassCount, sizeof(uint32_t));
		sMarked = calloc((size_t)sClassCount, sizeof(uint32_t));
		for (int i = 0; i < sClassCount; i++)
			sSizes[i] = (uint32_t)class_getInstanceSize((__bridge Class)(void *)sClasses[i]);
	}
	memset(sCounts, 0, (size_t)sClassCount * sizeof(uint32_t));
	TGHeapWalk(TGHeapVisit, NULL);
	vm_address_t *zones = NULL;
	unsigned zoneCount = 0;
	size_t bytes = 0;
	if (malloc_get_all_zones(mach_task_self(), TGHeapRead, &zones, &zoneCount) != KERN_SUCCESS)
		return 0;
	for (unsigned i = 0; i < zoneCount; i++){
		malloc_statistics_t stats = {0};
		malloc_zone_statistics((malloc_zone_t *)zones[i], &stats);
		bytes += stats.size_in_use;
	}
	return bytes;
}

void TGDevHeapMark(void) {
	sMarkedBytes = TGHeapCount();
	if (sClasses)
		memcpy(sMarked, sCounts, (size_t)sClassCount * sizeof(uint32_t));
	NSLog(@"[heap] mark %.2f MB", sMarkedBytes / 1048576.0);
}

void TGDevHeapLog(NSString *label) {
	size_t bytes = TGHeapCount();
	NSLog(@"[heap] %@ total %.2f MB, %+.2f since mark", label, bytes / 1048576.0,
			((double)bytes - (double)sMarkedBytes) / 1048576.0);
	for (int i = 0; i < sClassCount; i++){
		int grew = (int)sCounts[i] - (int)sMarked[i];
		const char *name = class_getName((__bridge Class)(void *)sClasses[i]);
		// Ours from 3 up; the system's only in numbers, it keeps caches.
		if (grew >= (strncmp(name, "TG", 2) ? 25 : 3))
			NSLog(@"[heap] %@ %+d %s (%u)", label, grew, name, sCounts[i]);
	}
}

// The highest resident size since the start, looked at every 50 ms off the
// main thread: the kernel kills by this number, and a screen's worst moment
// (a decode, a first layout) is gone by the time it stands still.
static volatile double sPeakMB, sPeakStartMB;
static char sPeakLine[512];
static pthread_mutex_t sPeakLock = PTHREAD_MUTEX_INITIALIZER;

static double TGResidentMB(void) {
	struct mach_task_basic_info info;
	mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
	return task_info(mach_task_self(), MACH_TASK_BASIC_INFO, (task_info_t)&info, &count) == KERN_SUCCESS
			? info.resident_size / 1048576.0 : 0;
}

static void *TGPeakLoop(void *unused) {
	pthread_setname_np("heap-peak");
	double described = 0;
	for (;;){
		double now = TGResidentMB();
		pthread_mutex_lock(&sPeakLock);
		if (now > sPeakMB)
			sPeakMB = now;
		// What it was made of, again only once it has grown by 2 MB.
		if (sPeakMB < described)
			described = 0;
		if (now > described + 2){
			described = now;
			TGMemoryBreakdown(sPeakLine, sizeof(sPeakLine));
		}
		pthread_mutex_unlock(&sPeakLock);
		usleep(50000);
	}
	return NULL;
}

// libmalloc calls this after every allocation; whoever asks for 2 MB at once
// is named in the log.
extern void (*malloc_logger)(uint32_t type, uintptr_t zone, uintptr_t size, uintptr_t third,
		uintptr_t result, uint32_t skip);

static void TGBigAllocation(uint32_t type, uintptr_t zone, uintptr_t size, uintptr_t third,
		uintptr_t result, uint32_t skip) {
	// 2: an allocation, 4: a free (both: realloc, its size is the third).
	uintptr_t bytes = (type & 6) == 6 ? third : size;
	if (!(type & 2) || bytes < 2 * 1024 * 1024)
		return;
	void *frames[40];
	int count = backtrace(frames, 40);
	char line[900];
	int length = 0;
	for (int i = 1; i < count && length < (int)sizeof(line) - 12; i++)
		length += snprintf(line + length, sizeof(line) - (size_t)length, " %p", frames[i]);
	NSLog(@"[alloc] %lu KB main=%d:%s", (unsigned long)(bytes / 1024), pthread_main_np(), line);
}

void TGDevPeakStart(void) {
	malloc_logger = TGBigAllocation;
	static dispatch_once_t once;
	pthread_mutex_lock(&sPeakLock);
	sPeakStartMB = sPeakMB = TGResidentMB();
	pthread_mutex_unlock(&sPeakLock);
	dispatch_once(&once, ^{
		NSLog(@"[alloc] app at %p", (void *)_dyld_get_image_header(0));
		pthread_t thread;
		pthread_create(&thread, NULL, TGPeakLoop, NULL);
		pthread_detach(thread);
	});
}

void TGDevPeakLog(NSString *label) {
	double now = TGResidentMB();
	pthread_mutex_lock(&sPeakLock);
	// The watcher may not have run on the one core just before this.
	sPeakMB = MAX(sPeakMB, now);
	NSLog(@"[peak] %@ start %.1f peak %.1f now %.1f | %s", label, sPeakStartMB, sPeakMB,
			now, sPeakLine);
	pthread_mutex_unlock(&sPeakLock);
}

#endif
