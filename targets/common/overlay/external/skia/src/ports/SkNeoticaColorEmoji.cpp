/*
 * NeoticaOS Color Emoji & Emoji Sequence Engine for Legacy Skia (Donut / Froyo)
 *
 * Thin C++98 Skia glue backed by NeoticaCore (#![no_std] Rust C99 staticlib)
 * for memory-safe CBLC/CBDT/NEMO binary parsing, UTF-16 sequence scanning &
 * decoding, and premultiplied area-box / bilinear RGBA resampling.
 */

#include "SkNeoticaColorEmoji.h"

#include "SkBitmap.h"
#include "SkBlitter.h"
#include "SkColorPriv.h"
#include "SkGlyphCache.h"
#include "SkScalerContext.h"
#include "SkTemplates.h"
#include "SkUtils.h"

#include "neotica_core.h"

#include <stdlib.h>
#include <string.h>
#include <setjmp.h>

#include <ft2build.h>
#include FT_FREETYPE_H
#include FT_TRUETYPE_TABLES_H

extern "C" {
#include "png.h"
}

#ifdef ANDROID
#include <cutils/properties.h>
#endif

#ifndef png_jmpbuf
#define png_jmpbuf(png_ptr) ((png_ptr)->jmpbuf)
#endif

///////////////////////////////////////////////////////////////////////////////
// Live Color <-> Monochrome switch

#ifndef ANDROID
static bool gNeoticaColorEmojiTestEnabled = true;

void SkNeotica_SetColorEmojiEnabledForTest(bool enabled) {
    gNeoticaColorEmojiTestEnabled = enabled;
}
#endif

bool SkNeotica_IsColorEmojiEnabled() {
#ifdef ANDROID
    char value[PROPERTY_VALUE_MAX];
    value[0] = '\0';
    property_get("persist.neotica.emoji_style", value, "color");
    if (value[0] == 'm' || value[0] == 'M' ||
        value[0] == '0' || value[0] == 'f' || value[0] == 'F') {
        return false;
    }
    return true;
#else
    return gNeoticaColorEmojiTestEnabled;
#endif
}

///////////////////////////////////////////////////////////////////////////////
// SkNeoticaEmojiFace

SkNeoticaEmojiFace::SkNeoticaEmojiFace()
    : fPpemX(0),
      fPpemY(0),
      fFirstGlyph(0),
      fLastGlyph(0),
      fImageDataOffset(0),
      fLocOffsets(NULL),
      fLocOffsetCount(0),
      fCbdtData(NULL),
      fCbdtLen(0),
      fNemoData(NULL),
      fNemoLen(0),
      fNemoEntryCount(0),
      fNemoPoolOffset(0),
      fNemoPoolLen(0) {
}

SkNeoticaEmojiFace::~SkNeoticaEmojiFace() {
    sk_free(fLocOffsets);
    sk_free(fCbdtData);
    sk_free(fNemoData);
}

static uint8_t* load_sfnt_table(FT_Face face, FT_ULong tag, size_t* outLen) {
    FT_ULong len = 0;
    if (FT_Load_Sfnt_Table(face, tag, 0, NULL, &len) != 0 || len == 0) {
        return NULL;
    }
    // Sanity cap: 16 MB max per table
    if (len > (16u * 1024u * 1024u)) {
        return NULL;
    }
    uint8_t* buf = (uint8_t*)sk_malloc_flags(len, 0);
    if (!buf) {
        return NULL;
    }
    if (FT_Load_Sfnt_Table(face, tag, 0, buf, &len) != 0) {
        sk_free(buf);
        return NULL;
    }
    *outLen = (size_t)len;
    return buf;
}

SkNeoticaEmojiFace* SkNeoticaEmojiFace::Create(void* ftFacePtr) {
    if (neotica_core_abi_version() != NEOTICA_CORE_ABI_VERSION) {
        return NULL;
    }
    FT_Face face = (FT_Face)ftFacePtr;
    if (!face) {
        return NULL;
    }

    FT_ULong cblcProbe = 0;
    FT_ULong cbdtProbe = 0;
    FT_ULong nemoProbe = 0;
    const bool hasCblcCbdt =
        (FT_Load_Sfnt_Table(face, FT_MAKE_TAG('C','B','L','C'), 0, NULL, &cblcProbe) == 0 && cblcProbe >= 8) &&
        (FT_Load_Sfnt_Table(face, FT_MAKE_TAG('C','B','D','T'), 0, NULL, &cbdtProbe) == 0 && cbdtProbe >= 4);
    const bool hasNemo =
        (FT_Load_Sfnt_Table(face, FT_MAKE_TAG('N','E','M','O'), 0, NULL, &nemoProbe) == 0 && nemoProbe >= 16);

    if (!hasCblcCbdt && !hasNemo) {
        return NULL;
    }

    SkNeoticaEmojiFace* ef = SkNEW(SkNeoticaEmojiFace);

    // Parse CBLC + CBDT (indexFormat 1, imageFormat 17) via Rust NeoticaCore
    if (hasCblcCbdt) {
        size_t cblcLen = 0;
        uint8_t* cblc = load_sfnt_table(face, FT_MAKE_TAG('C','B','L','C'), &cblcLen);
        if (cblc) {
            size_t cbdtLen = 0;
            uint8_t* cbdt = load_sfnt_table(face, FT_MAKE_TAG('C','B','D','T'), &cbdtLen);
            NeoticaCblcStrike strike;
            if (cbdt && neotica_cblc_parse_header(cblc, cblcLen, cbdtLen, &strike)) {
                uint32_t* locs = (uint32_t*)sk_malloc_flags(
                    (size_t)strike.offset_count * sizeof(uint32_t), 0);
                if (locs && neotica_cblc_read_offsets(cblc, cblcLen, locs, strike.offset_count)) {
                    ef->fPpemX = strike.ppem_x;
                    ef->fPpemY = strike.ppem_y;
                    ef->fFirstGlyph = strike.first_glyph;
                    ef->fLastGlyph = strike.last_glyph;
                    ef->fImageDataOffset = strike.image_data_offset;
                    ef->fLocOffsets = locs;
                    ef->fLocOffsetCount = strike.offset_count;
                    ef->fCbdtData = cbdt;
                    ef->fCbdtLen = cbdtLen;
                } else {
                    if (locs) sk_free(locs);
                    sk_free(cbdt);
                }
            } else if (cbdt) {
                sk_free(cbdt);
            }
            sk_free(cblc);
        }
    }

    // Validate NEMO v1 sequence table via Rust NeoticaCore
    if (hasNemo) {
        size_t nemoLen = 0;
        uint8_t* nemo = load_sfnt_table(face, FT_MAKE_TAG('N','E','M','O'), &nemoLen);
        NeoticaNemoHeader hdr;
        if (nemo && neotica_nemo_validate(nemo, nemoLen, &hdr)) {
            ef->fNemoData = nemo;
            ef->fNemoLen = nemoLen;
            ef->fNemoEntryCount = hdr.entry_count;
            ef->fNemoPoolOffset = hdr.pool_offset;
            ef->fNemoPoolLen = hdr.pool_length;
        } else if (nemo) {
            sk_free(nemo);
        }
    }

    if (!ef->fCbdtData && !ef->fNemoData) {
        SkDELETE(ef);
        return NULL;
    }
    return ef;
}

static inline void fill_cblc_strike(const SkNeoticaEmojiFace* ef,
                                    uint16_t ppemX, uint16_t ppemY,
                                    uint16_t firstG, uint16_t lastG,
                                    uint32_t imgOff, uint32_t offCnt,
                                    NeoticaCblcStrike* out) {
    (void)ef;
    out->ppem_x = ppemX;
    out->ppem_y = ppemY;
    out->first_glyph = firstG;
    out->last_glyph = lastG;
    out->image_data_offset = imgOff;
    out->offset_count = offCnt;
}

bool SkNeoticaEmojiFace::hasColorGlyph(uint16_t localGlyphID) const {
    if (!fCbdtData || !fLocOffsets) {
        return false;
    }
    NeoticaCblcStrike strike;
    fill_cblc_strike(this, fPpemX, fPpemY, fFirstGlyph, fLastGlyph,
                     fImageDataOffset, fLocOffsetCount, &strike);
    NeoticaCbdtGlyphInfo info;
    return neotica_cbdt_glyph_info(fCbdtData, fCbdtLen, &strike, fLocOffsets,
                                   localGlyphID, &info) != 0;
}

bool SkNeoticaEmojiFace::getColorGlyphMetrics(uint16_t localGlyphID,
                                              int* outSrcWidth,
                                              int* outSrcHeight,
                                              int* outBearingX,
                                              int* outBearingY,
                                              int* outAdvance,
                                              int* outPpemX,
                                              int* outPpemY) const {
    if (!fCbdtData || !fLocOffsets) {
        return false;
    }
    NeoticaCblcStrike strike;
    fill_cblc_strike(this, fPpemX, fPpemY, fFirstGlyph, fLastGlyph,
                     fImageDataOffset, fLocOffsetCount, &strike);
    NeoticaCbdtGlyphInfo info;
    if (!neotica_cbdt_glyph_info(fCbdtData, fCbdtLen, &strike, fLocOffsets,
                                 localGlyphID, &info)) {
        return false;
    }
    if (outSrcWidth)  *outSrcWidth  = (int)info.width;
    if (outSrcHeight) *outSrcHeight = (int)info.height;
    if (outBearingX)  *outBearingX  = (int)info.bearing_x;
    if (outBearingY)  *outBearingY  = (int)info.bearing_y;
    if (outAdvance)   *outAdvance   = (int)info.advance;
    if (outPpemX)     *outPpemX     = (int)fPpemX;
    if (outPpemY)     *outPpemY     = (int)fPpemY;
    return true;
}

///////////////////////////////////////////////////////////////////////////////
// In-memory libpng decode -> NeoticaCore Rust premultiplied resampler

struct NeoticaPngReader {
    const uint8_t* data;
    size_t size;
    size_t offset;
};

static void neotica_png_read_fn(png_structp png_ptr, png_bytep outBytes, png_size_t byteCount) {
    NeoticaPngReader* r = (NeoticaPngReader*)png_get_io_ptr(png_ptr);
    if (!r || r->offset + byteCount > r->size) {
        png_error(png_ptr, "NeoticaEmoji PNG truncated");
        return;
    }
    memcpy(outBytes, r->data + r->offset, byteCount);
    r->offset += byteCount;
}

static void neotica_png_error_fn(png_structp png_ptr, png_const_charp /*msg*/) {
    longjmp(png_jmpbuf(png_ptr), 1);
}

static void neotica_png_warn_fn(png_structp /*png_ptr*/, png_const_charp /*msg*/) {
}

bool SkNeoticaEmojiFace::renderColorGlyph(uint16_t localGlyphID,
                                          int dstWidth,
                                          int dstHeight,
                                          uint32_t* dstPixels,
                                          size_t dstRowBytes) const {
    if (!dstPixels || dstWidth <= 0 || dstHeight <= 0 || !fCbdtData || !fLocOffsets) {
        return false;
    }

    NeoticaCblcStrike strike;
    fill_cblc_strike(this, fPpemX, fPpemY, fFirstGlyph, fLastGlyph,
                     fImageDataOffset, fLocOffsetCount, &strike);
    NeoticaCbdtGlyphInfo info;
    if (!neotica_cbdt_glyph_info(fCbdtData, fCbdtLen, &strike, fLocOffsets,
                                 localGlyphID, &info)) {
        return false;
    }

    const uint8_t* pngData = fCbdtData + info.png_offset;
    const size_t pngLen = (size_t)info.png_length;
    if (png_sig_cmp((png_bytep)pngData, 0, 8) != 0) {
        return false;
    }

    png_structp png_ptr = png_create_read_struct(PNG_LIBPNG_VER_STRING,
                                                 NULL,
                                                 neotica_png_error_fn,
                                                 neotica_png_warn_fn);
    if (!png_ptr) {
        return false;
    }
    png_infop info_ptr = png_create_info_struct(png_ptr);
    if (!info_ptr) {
        png_destroy_read_struct(&png_ptr, NULL, NULL);
        return false;
    }

    uint8_t* rgbaBuf = NULL;
    png_bytep* rowPtrs = NULL;
    uint8_t stackRgba[64 * 64 * 4];
    png_bytep stackRows[64];
    int srcW = 0;
    int srcH = 0;

    if (setjmp(png_jmpbuf(png_ptr))) {
        if (rgbaBuf && rgbaBuf != stackRgba) sk_free(rgbaBuf);
        if (rowPtrs && rowPtrs != stackRows) sk_free(rowPtrs);
        png_destroy_read_struct(&png_ptr, &info_ptr, NULL);
        return false;
    }

    NeoticaPngReader reader;
    reader.data = pngData;
    reader.size = pngLen;
    reader.offset = 0;
    png_set_read_fn(png_ptr, &reader, neotica_png_read_fn);

    png_read_info(png_ptr, info_ptr);

    png_uint_32 pw = 0, ph = 0;
    int bitDepth = 0, colorType = 0;
    png_get_IHDR(png_ptr, info_ptr, &pw, &ph, &bitDepth, &colorType, NULL, NULL, NULL);
    if (pw == 0 || ph == 0 || pw > 256 || ph > 256) {
        png_destroy_read_struct(&png_ptr, &info_ptr, NULL);
        return false;
    }
    srcW = (int)pw;
    srcH = (int)ph;

    if (bitDepth == 16) {
        png_set_strip_16(png_ptr);
    }
    if (colorType == PNG_COLOR_TYPE_PALETTE) {
        png_set_palette_to_rgb(png_ptr);
    }
    if (colorType == PNG_COLOR_TYPE_GRAY && bitDepth < 8) {
        png_set_expand(png_ptr);
    }
    if (png_get_valid(png_ptr, info_ptr, PNG_INFO_tRNS)) {
        png_set_tRNS_to_alpha(png_ptr);
    }
    if (colorType == PNG_COLOR_TYPE_GRAY || colorType == PNG_COLOR_TYPE_GRAY_ALPHA) {
        png_set_gray_to_rgb(png_ptr);
    }
    if (colorType == PNG_COLOR_TYPE_RGB || colorType == PNG_COLOR_TYPE_GRAY ||
        (colorType == PNG_COLOR_TYPE_PALETTE && !png_get_valid(png_ptr, info_ptr, PNG_INFO_tRNS))) {
        png_set_filler(png_ptr, 0xFF, PNG_FILLER_AFTER);
    }

    png_read_update_info(png_ptr, info_ptr);

    size_t srcBytes = (size_t)srcW * (size_t)srcH * 4u;
    if (srcBytes <= sizeof(stackRgba)) {
        rgbaBuf = stackRgba;
    } else {
        rgbaBuf = (uint8_t*)sk_malloc_flags(srcBytes, 0);
        if (!rgbaBuf) {
            png_destroy_read_struct(&png_ptr, &info_ptr, NULL);
            return false;
        }
    }

    if (srcH <= 64) {
        rowPtrs = stackRows;
    } else {
        rowPtrs = (png_bytep*)sk_malloc_flags((size_t)srcH * sizeof(png_bytep), 0);
        if (!rowPtrs) {
            if (rgbaBuf != stackRgba) sk_free(rgbaBuf);
            png_destroy_read_struct(&png_ptr, &info_ptr, NULL);
            return false;
        }
    }

    for (int y = 0; y < srcH; ++y) {
        rowPtrs[y] = rgbaBuf + (size_t)y * (size_t)srcW * 4u;
    }

    png_read_image(png_ptr, rowPtrs);
    png_read_end(png_ptr, NULL);
    png_destroy_read_struct(&png_ptr, &info_ptr, NULL);

    if (rowPtrs != stackRows) {
        sk_free(rowPtrs);
        rowPtrs = NULL;
    }

    // Premultiply and resample via memory-safe NeoticaCore Rust engine
    bool ok = neotica_rgba_premul_resample(
        rgbaBuf, srcW, srcH,
        dstWidth, dstHeight,
        dstPixels, dstRowBytes,
        (uint8_t)SK_R32_SHIFT,
        (uint8_t)SK_G32_SHIFT,
        (uint8_t)SK_B32_SHIFT,
        (uint8_t)SK_A32_SHIFT) != 0;

    if (rgbaBuf != stackRgba) {
        sk_free(rgbaBuf);
    }
    return ok;
}

///////////////////////////////////////////////////////////////////////////////
// NEMO v1 longest-match sequence lookup (delegated to NeoticaCore Rust)

bool SkNeoticaEmojiFace::matchSequence(const uint32_t* cps,
                                       int maxLen,
                                       int* outConsumedCps,
                                       uint16_t* outLocalGlyphID) const {
    if (!fNemoData || !cps || maxLen < 2) {
        return false;
    }
    NeoticaNemoHeader hdr;
    hdr.entry_count = fNemoEntryCount;
    hdr.pool_offset = fNemoPoolOffset;
    hdr.pool_length = fNemoPoolLen;
    return neotica_nemo_match(fNemoData, fNemoLen, &hdr,
                              cps, maxLen,
                              outConsumedCps, outLocalGlyphID) != 0;
}

///////////////////////////////////////////////////////////////////////////////
// Fast-path UTF-16 sequence detection & shaping (delegated to NeoticaCore Rust)

bool SkNeotica_MayHaveEmojiSequenceUTF16(const uint16_t* utf16, int count) {
    return neotica_utf16_may_have_seq(utf16, count) != 0;
}

static inline bool can_start_nemo_sequence(uint32_t cp) {
    if (cp < 0x80u) {
        return (cp == '#' || cp == '*' || (cp >= '0' && cp <= '9'));
    }
    return cp != 0xFE0Fu && cp != 0x200Du;
}

int SkNeotica_ShapeUTF16(SkGlyphCache* cache,
                         const uint16_t* utf16,
                         int count,
                         uint16_t* outGlyphs,
                         uint8_t* outCharSpans,
                         bool* outDidMerge) {
    static const int kMaxSeqCps = 12;
    uint32_t cps[kMaxSeqCps];
    int endPos[kMaxSeqCps];

    int outCount = 0;
    bool merged = false;
    int i = 0;

    while (i < count) {
        int step0 = 1;
        uint32_t cp0 = neotica_utf16_decode_next(utf16, i, count, &step0);
        if (step0 <= 0) {
            break;
        }

        if (can_start_nemo_sequence(cp0) && i + step0 < count) {
            int nCps = 0;
            int scan = i;
            while (scan < count && nCps < kMaxSeqCps) {
                int st = 1;
                uint32_t cp = neotica_utf16_decode_next(utf16, scan, count, &st);
                if (st <= 0) {
                    break;
                }
                scan += st;
                if (cp == 0xFE0Fu) {
                    if (nCps > 0) {
                        endPos[nCps - 1] = scan;
                    }
                    continue;
                }
                cps[nCps] = cp;
                endPos[nCps] = scan;
                nCps++;
                if (scan < count && utf16[scan] == 0xFE0Fu) {
                    scan++;
                    endPos[nCps - 1] = scan;
                }
            }

            int consumedCps = 0;
            uint16_t seqGlyph = 0;
            if (nCps >= 2 &&
                cache->matchEmojiSequence(cps, nCps, &consumedCps, &seqGlyph)) {
                int nextIdx = endPos[consumedCps - 1];
                int span = nextIdx - i;
                outGlyphs[outCount] = seqGlyph;
                if (outCharSpans) {
                    outCharSpans[outCount] = (uint8_t)(span > 255 ? 255 : span);
                }
                outCount++;
                i = nextIdx;
                merged = true;
                continue;
            }
        }

        outGlyphs[outCount] = cache->unicharToGlyph((SkUnichar)cp0);
        if (outCharSpans) {
            outCharSpans[outCount] = (uint8_t)step0;
        }
        outCount++;
        i += step0;
    }

    if (outDidMerge) {
        *outDidMerge = merged;
    }
    return outCount;
}

///////////////////////////////////////////////////////////////////////////////
// kARGB32_Format Color Glyph Blitters (Skia pixel-layout macros)

void SkNeotica_BlitColorMaskToARGB32(const SkBitmap& device,
                                     const SkMask& mask,
                                     const SkIRect& clip,
                                     unsigned scale256) {
    if (scale256 == 0) {
        return;
    }
    int width = clip.width();
    int height = clip.height();
    uint32_t* dst = device.getAddr32(clip.fLeft, clip.fTop);
    const uint32_t* src = mask.getAddr32(clip.fLeft, clip.fTop);
    size_t dstRB = device.rowBytes();
    size_t srcRB = mask.fRowBytes;

    if (scale256 >= 256) {
        for (int y = 0; y < height; ++y) {
            for (int x = 0; x < width; ++x) {
                SkPMColor s = src[x];
                if (s == 0) {
                    continue;
                }
                unsigned sa = SkGetPackedA32(s);
                if (sa == 255) {
                    dst[x] = s;
                } else {
                    dst[x] = SkPMSrcOver(s, dst[x]);
                }
            }
            dst = (uint32_t*)((char*)dst + dstRB);
            src = (const uint32_t*)((const char*)src + srcRB);
        }
    } else {
        for (int y = 0; y < height; ++y) {
            for (int x = 0; x < width; ++x) {
                SkPMColor s = src[x];
                if (s == 0) {
                    continue;
                }
                SkPMColor scaled = SkAlphaMulQ(s, scale256);
                dst[x] = SkPMSrcOver(scaled, dst[x]);
            }
            dst = (uint32_t*)((char*)dst + dstRB);
            src = (const uint32_t*)((const char*)src + srcRB);
        }
    }
}

void SkNeotica_BlitColorMaskToRGB16(const SkBitmap& device,
                                    const SkMask& mask,
                                    const SkIRect& clip,
                                    unsigned scale256) {
    if (scale256 == 0) {
        return;
    }
    int width = clip.width();
    int height = clip.height();
    uint16_t* dst = device.getAddr16(clip.fLeft, clip.fTop);
    const uint32_t* src = mask.getAddr32(clip.fLeft, clip.fTop);
    size_t dstRB = device.rowBytes();
    size_t srcRB = mask.fRowBytes;

    if (scale256 >= 256) {
        for (int y = 0; y < height; ++y) {
            for (int x = 0; x < width; ++x) {
                SkPMColor s = src[x];
                if (s == 0) {
                    continue;
                }
                unsigned sa = SkGetPackedA32(s);
                if (sa == 255) {
                    dst[x] = SkPixel32ToPixel16_ToU16(s);
                } else {
                    dst[x] = (uint16_t)SkSrcOver32To16(s, dst[x]);
                }
            }
            dst = (uint16_t*)((char*)dst + dstRB);
            src = (const uint32_t*)((const char*)src + srcRB);
        }
    } else {
        for (int y = 0; y < height; ++y) {
            for (int x = 0; x < width; ++x) {
                SkPMColor s = src[x];
                if (s == 0) {
                    continue;
                }
                SkPMColor scaled = SkAlphaMulQ(s, scale256);
                dst[x] = (uint16_t)SkSrcOver32To16(scaled, dst[x]);
            }
            dst = (uint16_t*)((char*)dst + dstRB);
            src = (const uint32_t*)((const char*)src + srcRB);
        }
    }
}

void SkNeotica_BlitColorMaskTo4444(const SkBitmap& device,
                                   const SkMask& mask,
                                   const SkIRect& clip,
                                   unsigned scale256) {
    if (scale256 == 0) {
        return;
    }
    int width = clip.width();
    int height = clip.height();
    SkPMColor16* dst = device.getAddr16(clip.fLeft, clip.fTop);
    const uint32_t* src = mask.getAddr32(clip.fLeft, clip.fTop);
    size_t dstRB = device.rowBytes();
    size_t srcRB = mask.fRowBytes;

    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width; ++x) {
            SkPMColor s = src[x];
            if (s == 0) {
                continue;
            }
            if (scale256 < 256) {
                s = SkAlphaMulQ(s, scale256);
            }
            SkPMColor d32 = SkPixel4444ToPixel32(dst[x]);
            dst[x] = SkPixel32ToPixel4444(SkPMSrcOver(s, d32));
        }
        dst = (SkPMColor16*)((char*)dst + dstRB);
        src = (const uint32_t*)((const char*)src + srcRB);
    }
}

void SkNeotica_BlitColorMaskToA8(const SkBitmap& device,
                                 const SkMask& mask,
                                 const SkIRect& clip,
                                 unsigned scale256) {
    if (scale256 == 0) {
        return;
    }
    int width = clip.width();
    int height = clip.height();
    uint8_t* dst = device.getAddr8(clip.fLeft, clip.fTop);
    const uint32_t* src = mask.getAddr32(clip.fLeft, clip.fTop);
    size_t dstRB = device.rowBytes();
    size_t srcRB = mask.fRowBytes;

    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width; ++x) {
            unsigned aa = SkGetPackedA32(src[x]);
            if (aa == 0) {
                continue;
            }
            if (scale256 < 256) {
                aa = (aa * scale256) >> 8;
                if (aa == 0) {
                    continue;
                }
            }
            if (aa == 255) {
                dst[x] = 255;
            } else {
                dst[x] = SkToU8(aa + SkAlphaMul(dst[x], SkAlpha255To256(255 - aa)));
            }
        }
        dst += dstRB;
        src = (const uint32_t*)((const char*)src + srcRB);
    }
}

void SkNeotica_BlitColorMaskGeneric(SkBlitter* blitter,
                                    const SkMask& mask,
                                    const SkIRect& clip) {
    int width = clip.width();
    int height = clip.height();
    SkAutoSTMalloc<64, int16_t> runStorage(width + 1);
    SkAutoSTMalloc<64, uint8_t> aaStorage(width);
    int16_t* runs = runStorage.get();
    uint8_t* aa = aaStorage.get();

    sk_memset16((uint16_t*)runs, 1, width);
    runs[width] = 0;

    const uint32_t* src = mask.getAddr32(clip.fLeft, clip.fTop);
    size_t srcRB = mask.fRowBytes;
    int y = clip.fTop;

    for (int row = 0; row < height; ++row) {
        for (int x = 0; x < width; ++x) {
            aa[x] = SkToU8(SkGetPackedA32(src[x]));
        }
        blitter->blitAntiH(clip.fLeft, y, aa, runs);
        src = (const uint32_t*)((const char*)src + srcRB);
        y += 1;
    }
}
