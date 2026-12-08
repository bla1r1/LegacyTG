//
// TGWebCompatFont.mm - On-the-fly WOFF2 -> TTF decoder for iOS 6-9 WebKit.
// Wraps google/woff2 decoder-only with strict input/output RAM ceilings.
//
#include "../TGWebCompat.h"
#include <woff2/decode.h>
#include <woff2/output.h>

#include <stdlib.h>
#include <string.h>

int tg_web_woff2_to_ttf(const uint8_t *in, size_t in_len,
                        uint8_t **out, size_t *out_len) {
	if (!in || !out || !out_len)
		return 0;
	*out = NULL;
	*out_len = 0;

	if (in_len < 48 || in_len > TG_WEB_COMPAT_MAX_WOFF2_IN_BYTES)
		return 0;
	// Verify WOFF2 signature "wOF2"
	if (in[0] != 'w' || in[1] != 'O' || in[2] != 'F' || in[3] != '2')
		return 0;

	size_t final_size = woff2::ComputeWOFF2FinalSize(in, in_len);
	if (final_size == 0 || final_size > TG_WEB_COMPAT_MAX_TTF_OUT_BYTES)
		return 0;

	uint8_t *buf = (uint8_t *)malloc(final_size);
	if (!buf)
		return 0;

	woff2::WOFF2MemoryOut mem_out(buf, final_size);
	if (!woff2::ConvertWOFF2ToTTF(in, in_len, &mem_out) || mem_out.Size() == 0){
		free(buf);
		return 0;
	}

	*out = buf;
	*out_len = mem_out.Size();
	return 1;
}
