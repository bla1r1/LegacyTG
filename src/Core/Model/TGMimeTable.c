//
// TGMimeTable.c - pure C MIME/extension lookup matching TDLib's MimeType.
//
#include "TGMimeTable.h"
#include <stddef.h>
#include <string.h>

typedef struct {
	const char *ext;
	const char *mime;
	int canonicalExt;
} TGMimeEntry;

static const TGMimeEntry kTGMimeTable[] = {
	{ "jpg",  "image/jpeg", 1 },
	{ "jpeg", "image/jpeg", 0 },
	{ "png",  "image/png", 1 },
	{ "gif",  "image/gif", 1 },
	{ "webp", "image/webp", 1 },
	{ "bmp",  "image/bmp", 1 },
	{ "tif",  "image/tiff", 0 },
	{ "tiff", "image/tiff", 1 },
	{ "heic", "image/heic", 1 },
	{ "heif", "image/heif", 1 },
	{ "svg",  "image/svg+xml", 1 },
	{ "ico",  "image/x-icon", 1 },
	{ "mp4",  "video/mp4", 1 },
	{ "m4v",  "video/x-m4v", 1 },
	{ "mov",  "video/quicktime", 1 },
	{ "webm", "video/webm", 1 },
	{ "mkv",  "video/x-matroska", 1 },
	{ "avi",  "video/x-msvideo", 1 },
	{ "3gp",  "video/3gpp", 1 },
	{ "flv",  "video/x-flv", 1 },
	{ "wmv",  "video/x-ms-wmv", 1 },
	{ "ts",   "video/mp2t", 1 },
	{ "mp3",  "audio/mpeg", 1 },
	{ "ogg",  "audio/ogg", 1 },
	{ "oga",  "audio/ogg", 0 },
	{ "opus", "audio/opus", 1 },
	{ "m4a",  "audio/mp4", 1 },
	{ "aac",  "audio/aac", 1 },
	{ "wav",  "audio/x-wav", 1 },
	{ "flac", "audio/flac", 1 },
	{ "mid",  "audio/midi", 1 },
	{ "midi", "audio/midi", 0 },
	{ "amr",  "audio/amr", 1 },
	{ "pdf",  "application/pdf", 1 },
	{ "txt",  "text/plain", 1 },
	{ "log",  "text/plain", 0 },
	{ "md",   "text/markdown", 1 },
	{ "rtf",  "application/rtf", 1 },
	{ "csv",  "text/csv", 1 },
	{ "html", "text/html", 1 },
	{ "htm",  "text/html", 0 },
	{ "xml",  "application/xml", 1 },
	{ "json", "application/json", 1 },
	{ "css",  "text/css", 1 },
	{ "js",   "application/javascript", 1 },
	{ "zip",  "application/zip", 1 },
	{ "rar",  "application/x-rar-compressed", 1 },
	{ "7z",   "application/x-7z-compressed", 1 },
	{ "tar",  "application/x-tar", 1 },
	{ "gz",   "application/gzip", 1 },
	{ "bz2",  "application/x-bzip2", 1 },
	{ "xz",   "application/x-xz", 1 },
	{ "tgs",  "application/x-tgsticker", 1 },
	{ "apk",  "application/vnd.android.package-archive", 1 },
	{ "ipa",  "application/octet-stream", 0 },
	{ "deb",  "application/x-debian-package", 1 },
	{ "dmg",  "application/x-apple-diskimage", 1 },
	{ "doc",  "application/msword", 1 },
	{ "docx", "application/vnd.openxmlformats-officedocument.wordprocessingml.document", 1 },
	{ "xls",  "application/vnd.ms-excel", 1 },
	{ "xlsx", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", 1 },
	{ "ppt",  "application/vnd.ms-powerpoint", 1 },
	{ "pptx", "application/vnd.openxmlformats-officedocument.presentationml.presentation", 1 },
	{ "epub", "application/epub+zip", 1 },
	{ "vcf",  "text/vcard", 1 },
	{ "ics",  "text/calendar", 1 },
	{ "bin",  "application/octet-stream", 1 },
};

const char *TGMimeTypeForExtension(const char *ext) {
	if (!ext || !ext[0])
		return NULL;
	size_t n = sizeof(kTGMimeTable) / sizeof(kTGMimeTable[0]);
	for (size_t i = 0; i < n; i++) {
		if (strcmp(ext, kTGMimeTable[i].ext) == 0)
			return kTGMimeTable[i].mime;
	}
	return NULL;
}

const char *TGExtensionForMimeType(const char *mime) {
	if (!mime || !mime[0])
		return NULL;
	size_t n = sizeof(kTGMimeTable) / sizeof(kTGMimeTable[0]);
	for (size_t i = 0; i < n; i++) {
		if (kTGMimeTable[i].canonicalExt && strcmp(mime, kTGMimeTable[i].mime) == 0)
			return kTGMimeTable[i].ext;
	}
	return NULL;
}
