#ifndef LAKEPORT_WEB_CODEC_H
#define LAKEPORT_WEB_CODEC_H
#include "../../lakeport-desktop/linux/lp2_wire_native.h"
/* Internal, per-runtime ownership. Never expose these pointers to JavaScript. */
typedef struct LpWebCodec LpWebCodec;
LpWebCodec *lp_web_codec_new(void);
void lp_web_codec_free(LpWebCodec *);
/* Zero means failure; failure preserves the published bytes and nonce. */
uint32_t lp_web_codec_encode_raw(LpWebCodec *, const LpRawFrame *);
uint32_t lp_web_codec_encode_data(LpWebCodec *, const LpDataPayload *, char *, size_t);
/* Returns a borrowed read-only span only for the current nonzero nonce. */
bool lp_web_codec_output(const LpWebCodec *, uint32_t, const uint8_t **, size_t *);
/* Decoders return owned canonical values. Caller releases them with the
 * canonical free routines. Output must be zero-initialized, not a live value. */
bool lp_web_codec_decode_raw(const uint8_t *, size_t, LpRawFrame *, char *, size_t);
bool lp_web_codec_decode_data(const uint8_t *, size_t, LpDataPayload *, char *, size_t);
#endif
