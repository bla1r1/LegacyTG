//
// TGWebCompatJS.cpp - C API entry point for the C++17 ES6-ES2023 -> ES5 AST
// transpiler, with concurrency gating to bound peak RAM on 256 MB 32-bit iOS.
//
#include "../TGWebCompat.h"
#include "TGWebJSAST.h"

#include <pthread.h>
#include <stdlib.h>
#include <string.h>

// Bound concurrent JS AST transpiles so 6 parallel HTTP responses never spike
// 32-bit RAM past ~4 MB (1 concurrent job on 32-bit, 2 on 64-bit).
static pthread_mutex_t gTranspileLock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t gTranspileCond = PTHREAD_COND_INITIALIZER;
static int gActiveTranspiles = 0;
#if defined(__LP64__) || defined(__aarch64__) || defined(__x86_64__)
static const int kMaxConcurrentTranspiles = 2;
#else
static const int kMaxConcurrentTranspiles = 1;
#endif

static void transpile_enter(void) {
	pthread_mutex_lock(&gTranspileLock);
	while (gActiveTranspiles >= kMaxConcurrentTranspiles)
		pthread_cond_wait(&gTranspileCond, &gTranspileLock);
	gActiveTranspiles++;
	pthread_mutex_unlock(&gTranspileLock);
}

static void transpile_leave(void) {
	pthread_mutex_lock(&gTranspileLock);
	if (gActiveTranspiles > 0)
		gActiveTranspiles--;
	pthread_cond_signal(&gTranspileCond);
	pthread_mutex_unlock(&gTranspileLock);
}

// The emitter recurses per tree level: 256 nested functions and a chain of 1000
// operators need about 1 MB, and a GCD worker has 512 KB. Only touched pages
// cost memory.
static const size_t kTranspileStackBytes = 2 * 1024 * 1024;

struct TranspileJob {
	const char *js;
	size_t len;
	int force_module;
	char *result;       // NULL: the script goes through untouched
	size_t result_len;
};

static void *transpile_main(void *arg) {
	TranspileJob *job = (TranspileJob *)arg;
	tg_arena_t arena;
	tg_arena_init(&arena);
	tgjs::ParseResult pr = tgjs::parse_js(&arena, job->js, job->len);
	if (!pr.had_error && pr.root){
		tg_sb_t out;
		sb_init(&out, job->len + job->len / 4 + 128);
		bool is_mod = pr.is_module || (job->force_module != 0);
		int wrap_mode = (job->force_module == 2) ? 2 : (is_mod ? 1 : 0);
		if (tgjs::emit_es5(pr.root, is_mod, wrap_mode, &out) && !out.oom){
			job->result_len = out.len;
			job->result = out.data;
		} else {
			free(out.data);
		}
	}
	tg_arena_destroy(&arena);
	return NULL;
}

static char *copy_passthrough(const char *js, size_t len, size_t *out_len) {
	char *copy = (char *)malloc(len + 1);
	if (!copy) return NULL;
	memcpy(copy, js, len);
	copy[len] = '\0';
	*out_len = len;
	return copy;
}

extern "C" char *tg_web_rewrite_js_ex(const char *js, size_t len, int force_module, size_t *out_len) {
	if (!js || !out_len)
		return NULL;
	if (len == 0 || len > TG_WEB_COMPAT_MAX_JS_BYTES)
		return copy_passthrough(js, len, out_len);

	// Without a thread the script still loads, only untouched.
	TranspileJob job = { js, len, force_module, NULL, 0 };
	transpile_enter();
	pthread_attr_t attr;
	pthread_attr_init(&attr);
	pthread_attr_setstacksize(&attr, kTranspileStackBytes);
	pthread_t thread;
	if (pthread_create(&thread, &attr, transpile_main, &job) == 0)
		pthread_join(thread, NULL);
	pthread_attr_destroy(&attr);
	transpile_leave();

	if (!job.result)
		return copy_passthrough(js, len, out_len);
	*out_len = job.result_len;
	return job.result;
}

extern "C" char *tg_web_rewrite_js(const char *js, size_t len, size_t *out_len) {
	return tg_web_rewrite_js_ex(js, len, 0, out_len);
}
