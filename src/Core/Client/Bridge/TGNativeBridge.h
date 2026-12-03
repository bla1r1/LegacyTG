//
// TGNativeBridge.h - Pure C-ABI bridge over td::ClientManager.
//
// Lives inside libtdjson.dylib on armv7 (keeping __TEXT under the 16 MB Thumb
// limit) and is linked statically on arm64. Exposes zero C++ types across the
// dylib boundary so Objective-C / Objective-C++ callers in src/Core/Client can
// exchange typed structs and arenas with TDLib without JSON or NSDictionary.
//
#ifndef TG_NATIVE_BRIDGE_H
#define TG_NATIVE_BRIDGE_H

#include <stddef.h>
#include <stdint.h>
#include "TGNativeTypes.h"

#ifdef __cplusplus
extern "C" {
#endif

/// Event returned by tg_td_receive / tg_td_execute.
/// Memory referenced by `data` is owned by `_arena` and must be released with
/// `tg_td_event_free`.
typedef struct TGNativeEvent {
	int32_t client_id;
	uint64_t request_id;     // 0 for incoming updates, non-zero for responses
	int32_t type_id;         // td_api::<Type>::ID
	const void *data;        // Typed C struct in _arena when type_id != 0
	void *_arena;            // Opaque arena buffer; pass to tg_td_event_free
} TGNativeEvent;

typedef int32_t (*tg_td_create_client_id_fn)(void);
typedef int (*tg_td_send_fn)(int32_t client_id, uint64_t request_id, int32_t fn_id, const void *args);
typedef int (*tg_td_receive_fn)(double timeout, TGNativeEvent *out_event);
typedef int (*tg_td_execute_fn)(int32_t fn_id, const void *args, TGNativeEvent *out_event);
typedef void (*tg_td_event_free_fn)(TGNativeEvent *event);
typedef void (*tg_td_set_log_verbosity_fn)(int level);

int32_t tg_td_create_client_id(void);
int tg_td_send(int32_t client_id, uint64_t request_id, int32_t fn_id, const void *args);
int tg_td_receive(double timeout, TGNativeEvent *out_event);
int tg_td_execute(int32_t fn_id, const void *args, TGNativeEvent *out_event);
void tg_td_event_free(TGNativeEvent *event);
void tg_td_set_log_verbosity(int level);

#ifdef __cplusplus
}
#endif

#endif // TG_NATIVE_BRIDGE_H
