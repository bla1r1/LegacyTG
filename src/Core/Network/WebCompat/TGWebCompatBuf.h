//
// TGWebCompatBuf.h - Shared dynamic string buffer, bump arena, and ASCII helpers
// for WebCompat C/C++ modules.
//
#ifndef TG_WEB_COMPAT_BUF_H
#define TG_WEB_COMPAT_BUF_H

#include <ctype.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
	char *data;
	size_t len;
	size_t cap;
	int oom;
} tg_sb_t;

static inline void sb_init(tg_sb_t *sb, size_t hint) {
	sb->cap = hint < 256 ? 256 : hint;
	sb->data = (char *)malloc(sb->cap);
	sb->len = 0;
	sb->oom = sb->data ? 0 : 1;
	if (sb->data)
		sb->data[0] = '\0';
}

static inline void sb_grow(tg_sb_t *sb, size_t extra) {
	if (sb->oom)
		return;
	if (sb->len + extra + 1 <= sb->cap)
		return;
	size_t ncap = sb->cap * 2;
	while (ncap < sb->len + extra + 1)
		ncap *= 2;
	char *nd = (char *)realloc(sb->data, ncap);
	if (!nd){
		sb->oom = 1;
		return;
	}
	sb->data = nd;
	sb->cap = ncap;
}

static inline void sb_put(tg_sb_t *sb, const char *s, size_t n) {
	if (sb->oom || n == 0)
		return;
	sb_grow(sb, n);
	if (sb->oom)
		return;
	memcpy(sb->data + sb->len, s, n);
	sb->len += n;
	sb->data[sb->len] = '\0';
}

static inline void sb_puts(tg_sb_t *sb, const char *s) {
	sb_put(sb, s, strlen(s));
}

static inline void sb_putc(tg_sb_t *sb, char c) {
	sb_put(sb, &c, 1);
}

static inline int tg_ci_prefix(const char *s, size_t rem, const char *lit) {
	size_t n = strlen(lit);
	if (rem < n)
		return 0;
	for (size_t i = 0; i < n; i++){
		if (tolower((unsigned char)s[i]) != tolower((unsigned char)lit[i]))
			return 0;
	}
	return 1;
}

static inline int tg_ci_eq(const char *s, size_t len, const char *lit) {
	return strlen(lit) == len && tg_ci_prefix(s, len, lit);
}

/// Find matching ')' for '(' at s[open_idx]. Returns index of ')', or len if none.
static inline size_t tg_find_matching_paren(const char *s, size_t len, size_t open_idx) {
	int d = 0;
	for (size_t i = open_idx; i < len; i++){
		if (s[i] == '"' || s[i] == '\''){
			char q = s[i++];
			while (i < len){
				if (s[i] == '\\' && i + 1 < len) i += 2;
				else if (s[i] == q) break;
				else i++;
			}
			continue;
		}
		if (s[i] == '(') d++;
		else if (s[i] == ')'){
			d--;
			if (d == 0) return i;
		}
	}
	return len;
}

// Chunked bump allocator: O(1) alloc, O(chunks) bulk free, zero fragmentation.
typedef struct tg_arena_chunk_s {
	struct tg_arena_chunk_s *next;
	size_t used;
	size_t cap;
	uint8_t data[];
} tg_arena_chunk_t;

typedef struct {
	tg_arena_chunk_t *head;
	int oom;
} tg_arena_t;

static inline void tg_arena_init(tg_arena_t *a) {
	a->head = NULL;
	a->oom = 0;
}

static inline void *tg_arena_alloc(tg_arena_t *a, size_t size) {
	if (a->oom)
		return NULL;
	size_t aligned = (size + 7u) & ~(size_t)7u;
	if (!a->head || a->head->used + aligned > a->head->cap){
		size_t cap = aligned > 32768 ? aligned : 32768;
		tg_arena_chunk_t *c = (tg_arena_chunk_t *)malloc(sizeof(tg_arena_chunk_t) + cap);
		if (!c){
			a->oom = 1;
			return NULL;
		}
		c->next = a->head;
		c->used = 0;
		c->cap = cap;
		a->head = c;
	}
	void *p = a->head->data + a->head->used;
	a->head->used += aligned;
	return p;
}

static inline void *tg_arena_calloc(tg_arena_t *a, size_t size) {
	void *p = tg_arena_alloc(a, size);
	if (p)
		memset(p, 0, size);
	return p;
}

static inline void tg_arena_destroy(tg_arena_t *a) {
	tg_arena_chunk_t *c = a->head;
	while (c){
		tg_arena_chunk_t *next = c->next;
		free(c);
		c = next;
	}
	a->head = NULL;
}

#ifdef __cplusplus
}
#endif

#endif /* TG_WEB_COMPAT_BUF_H */
