//
// alert_filter.h - Pure-C classifier for incoming TDLib alerts in tg-bgd.
//
// Zero UIKit/Foundation, zero heap allocations: the daemon only needs to know
// whether a TDLib update is worth waking the UI (or SpringBoard) for.
//
#ifndef TG_ALERT_FILTER_H
#define TG_ALERT_FILTER_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum TGAlertKind {
	TGAlertNone          = 0,
	TGAlertMessage       = 1, /* incoming updateNewMessage */
	TGAlertIncomingCall  = 2  /* incoming ringing updateCall */
} TGAlertKind;

/* Classifies one TDLib update JSON. On a match writes the chat_id (messages) or
 * call id (calls) into *out_id (0 when the field is absent) and returns the kind;
 * otherwise returns TGAlertNone and leaves *out_id untouched. NULL-safe. */
TGAlertKind tg_alert_classify_json(const char *json, int64_t *out_id);

#ifdef __cplusplus
}
#endif

#endif /* TG_ALERT_FILTER_H */
