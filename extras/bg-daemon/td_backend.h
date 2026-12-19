//
// td_backend.h - Optional TDLib (libtdjson) attachment for tg-bgd.
//
// Pure C99, zero UIKit/Foundation. The backend is entirely optional: when no
// libtdjson.dylib is present (host tests, non-jailbreak installs) every entry
// point degrades to a structured "not attached" error instead of failing.
//
#ifndef TG_TD_BACKEND_H
#define TG_TD_BACKEND_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Structured error returned when no dylib is attached. */
#define TG_TD_NOT_ATTACHED_JSON \
	"{\"@type\":\"error\",\"code\":501,\"message\":\"TDLib backend not attached yet\"}"

/* Loads libtdjson from `path` (or the default dylib name when path is NULL) and
 * creates a TDLib client. Returns 1 on success, 0 when unavailable.
 * Safe to call more than once; the first successful load wins. */
int tg_td_backend_load(const char *path);

/* 1 when a libtdjson client is live, 0 otherwise. */
int tg_td_backend_attached(void);

/* Human readable load result / last error, never NULL. */
const char *tg_td_backend_status(void);

/* Fire-and-forget request. `json` is UTF-8 TDLib input JSON.
 * Returns 0 on success (queued or cleanly ignored), -1 on invalid arguments. */
int tg_td_backend_send(const char *json);

/* Synchronous request. On success writes a malloc'd NUL-terminated JSON string
 * into *out_json (caller frees) and returns 0. When no dylib is attached it
 * writes TG_TD_NOT_ATTACHED_JSON and still returns 0 so the caller can reply.
 * Returns -1 only on invalid arguments / allocation failure. */
int tg_td_backend_execute(const char *json, char **out_json);

/* Drains pending TDLib updates and invokes `on_event` for each one.
 * `on_event` receives a NUL-terminated JSON string it must not free.
 * Returns the number of events delivered (0 when nothing is attached). */
typedef void (*tg_td_event_cb)(const char *json, void *user);
int tg_td_backend_poll(tg_td_event_cb on_event, void *user);

/* Releases the TDLib client and the dylib handle. Idempotent. */
void tg_td_backend_unload(void);

#ifdef __cplusplus
}
#endif

#endif /* TG_TD_BACKEND_H */
