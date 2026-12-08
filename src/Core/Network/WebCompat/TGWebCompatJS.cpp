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

	transpile_enter();

	tg_arena_t arena;
	tg_arena_init(&arena);
	tgjs::ParseResult pr = tgjs::parse_js(&arena, js, len);

	char *result = NULL;
	if (!pr.had_error && pr.root){
		tg_sb_t out;
		sb_init(&out, len + len / 4 + 128);
		bool is_mod = pr.is_module || (force_module != 0);
		int wrap_mode = (force_module == 2) ? 2 : (is_mod ? 1 : 0);
		if (tgjs::emit_es5(pr.root, is_mod, wrap_mode, &out) && !out.oom){
			*out_len = out.len;
			result = out.data;
		} else {
			free(out.data);
		}
	}

	tg_arena_destroy(&arena);
	transpile_leave();

	if (!result)
		return copy_passthrough(js, len, out_len);
	return result;
}

extern "C" char *tg_web_rewrite_js(const char *js, size_t len, size_t *out_len) {
	return tg_web_rewrite_js_ex(js, len, 0, out_len);
}
