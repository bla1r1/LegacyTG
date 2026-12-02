//
// TGMimeTable.h - static extension <-> MIME table replacing TDLib round trips.
//
#pragma once

#ifdef __cplusplus
extern "C" {
#endif

/// Lowercase extension (without dot) -> MIME type, or NULL if unknown.
const char *TGMimeTypeForExtension(const char *ext);
/// Lowercase MIME type (without parameters) -> canonical extension, or NULL.
const char *TGExtensionForMimeType(const char *mime);

#ifdef __cplusplus
}
#endif
