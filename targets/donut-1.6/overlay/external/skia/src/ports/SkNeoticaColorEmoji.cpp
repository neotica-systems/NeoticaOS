/*
 * NeoticaOS Color Emoji & Emoji Sequence Engine for Legacy Skia (Donut / Froyo)
 *
 * Strict C++98/03 for GCC 4.4 (AOSP 1.6 / 2.2 toolchain) compatibility.
 */

#include "SkNeoticaColorEmoji.h"

#include "SkBitmap.h"
#include "SkBlitter.h"
#include "SkColorPriv.h"
#include "SkGlyphCache.h"
#include "SkScalerContext.h"
#include "SkTemplates.h"
#include "SkUtils.h"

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
// Big-endian binary readers

static inline uint16_t read_be16(const uint8_t* p) {
    return (uint16_t)(((uint16_t)p[0] << 8) | (uint16_t)p[1]);
}

static inline uint32_t read_be32(const uint8_t* p) {
    return ((uint32_t)p[0] << 24) |
           ((uint32_t)p[1] << 16) |
           ((uint32_t)p[2] << 8)  |
           ((uint32_t)p[3]);
}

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

    // Parse CBLC + CBDT (indexFormat 1, imageFormat 17)
    if (hasCblcCbdt) {
        size_t cblcLen = 0;
        uint8_t* cblc = load_sfnt_table(face, FT_MAKE_TAG('C','B','L','C'), &cblcLen);
        if (cblc && cblcLen >= 8 + 48) {
            uint32_t numSizes = read_be32(cblc + 4);
            if (numSizes >= 1) {
                // BitmapSize record at offset 8 (48 bytes)
                const uint8_t* bsr = cblc + 8;
                uint32_t indexSubTableArrayOffset = read_be32(bsr + 0);
                uint32_t numSubTables = read_be32(bsr + 8);
                uint8_t ppemX = bsr[44];
                uint8_t ppemY = bsr[45];
                uint8_t bitDepth = bsr[46];

                if (numSubTables >= 1 && ppemX > 0 && ppemY > 0 && bitDepth == 32 &&
                    indexSubTableArrayOffset + 8 <= cblcLen) {
                    const uint8_t* sta = cblc + indexSubTableArrayOffset;
                    uint16_t firstGlyph = read_be16(sta + 0);
                    uint16_t lastGlyph = read_be16(sta + 2);
                    uint32_t additionalOffset = read_be32(sta + 4);
                    uint32_t subTableOff = indexSubTableArrayOffset + additionalOffset;

                    if (lastGlyph >= firstGlyph && subTableOff + 8 <= cblcLen) {
                        const uint8_t* st = cblc + subTableOff;
                        uint16_t indexFormat = read_be16(st + 0);
                        uint16_t imageFormat = read_be16(st + 2);
                        uint32_t imageDataOffset = read_be32(st + 4);
                        uint32_t offsetCount = (uint32_t)(lastGlyph - firstGlyph) + 2u;

                        if (indexFormat == 1 && imageFormat == 17 &&
                            subTableOff + 8u + offsetCount * 4u <= cblcLen) {
                            size_t cbdtLen = 0;
                            uint8_t* cbdt = load_sfnt_table(face, FT_MAKE_TAG('C','B','D','T'), &cbdtLen);
                            if (cbdt && imageDataOffset < cbdtLen) {
                                uint32_t* locs = (uint32_t*)sk_malloc_flags(offsetCount * sizeof(uint32_t), 0);
                                if (locs) {
                                    const uint8_t* offPtr = st + 8;
                                    for (uint32_t i = 0; i < offsetCount; ++i) {
                                        locs[i] = read_be32(offPtr + i * 4u);
                                    }
                                    ef->fPpemX = ppemX;
                                    ef->fPpemY = ppemY;
                                    ef->fFirstGlyph = firstGlyph;
                                    ef->fLastGlyph = lastGlyph;
                                    ef->fImageDataOffset = imageDataOffset;
                                    ef->fLocOffsets = locs;
                                    ef->fLocOffsetCount = offsetCount;
                                    ef->fCbdtData = cbdt;
                                    ef->fCbdtLen = cbdtLen;
                                } else {
                                    sk_free(cbdt);
                                }
                            } else if (cbdt) {
                                sk_free(cbdt);
                            }
                        }
                    }
                }
            }
        }
        sk_free(cblc);
    }

    // Parse NEMO v1 sequence table
    if (hasNemo) {
        size_t nemoLen = 0;
        uint8_t* nemo = load_sfnt_table(face, FT_MAKE_TAG('N','E','M','O'), &nemoLen);
        if (nemo && nemoLen >= 16) {
            uint16_t version = read_be16(nemo + 0);
            uint32_t numEntries = read_be32(nemo + 4);
            uint32_t poolOffset = read_be32(nemo + 8);
            uint32_t poolLen = read_be32(nemo + 12);

            if (version == 1 &&
                numEntries > 0 &&
                16u + numEntries * 12u <= poolOffset &&
                poolOffset <= nemoLen &&
                poolLen <= (nemoLen - poolOffset) / 4u) {
                ef->fNemoData = nemo;
                ef->fNemoLen = nemoLen;
                ef->fNemoEntryCount = numEntries;
                ef->fNemoPoolOffset = poolOffset;
                ef->fNemoPoolLen = poolLen;
            } else {
                sk_free(nemo);
            }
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

bool SkNeoticaEmojiFace::hasColorGlyph(uint16_t localGlyphID) const {
    if (!fCbdtData || !fLocOffsets) {
        return false;
    }
    if (localGlyphID < fFirstGlyph || localGlyphID > fLastGlyph) {
        return false;
    }
    uint32_t idx = (uint32_t)(localGlyphID - fFirstGlyph);
    uint32_t startOff = fLocOffsets[idx];
    uint32_t endOff = fLocOffsets[idx + 1];
    if (endOff <= startOff + 9u) {
        return false;
    }
    if (fImageDataOffset + endOff > fCbdtLen) {
        return false;
    }
    return true;
}

bool SkNeoticaEmojiFace::getColorGlyphMetrics(uint16_t localGlyphID,
                                              int* outSrcWidth,
                                              int* outSrcHeight,
                                              int* outBearingX,
                                              int* outBearingY,
                                              int* outAdvance,
                                              int* outPpemX,
                                              int* outPpemY) const {
    if (!this->hasColorGlyph(localGlyphID)) {
        return false;
    }
    uint32_t idx = (uint32_t)(localGlyphID - fFirstGlyph);
    const uint8_t* p = fCbdtData + fImageDataOffset + fLocOffsets[idx];
    // CBDT SmallGlyphMetrics: height(u8), width(u8), bearingX(s8), bearingY(s8), advance(u8)
    int h = (int)p[0];
    int w = (int)p[1];
    int bx = (int)(signed char)p[2];
    int by = (int)(signed char)p[3];
    int adv = (int)p[4];
    if (w <= 0 || h <= 0) {
        return false;
    }
    if (outSrcWidth)  *outSrcWidth  = w;
    if (outSrcHeight) *outSrcHeight = h;
    if (outBearingX)  *outBearingX  = bx;
    if (outBearingY)  *outBearingY  = by;
    if (outAdvance)   *outAdvance   = adv;
    if (outPpemX)     *outPpemX     = (int)fPpemX;
    if (outPpemY)     *outPpemY     = (int)fPpemY;
    return true;
}

///////////////////////////////////////////////////////////////////////////////
// In-memory libpng decode + premultiplied area/bilinear resampler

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

static inline uint8_t premul_channel(uint8_t c, uint8_t a) {
    return (uint8_t)(((unsigned)c * (unsigned)a + 127u) / 255u);
}

bool SkNeoticaEmojiFace::renderColorGlyph(uint16_t localGlyphID,
                                          int dstWidth,
                                          int dstHeight,
                                          uint32_t* dstPixels,
                                          size_t dstRowBytes) const {
    if (!dstPixels || dstWidth <= 0 || dstHeight <= 0 || !this->hasColorGlyph(localGlyphID)) {
        return false;
    }

    uint32_t idx = (uint32_t)(localGlyphID - fFirstGlyph);
    uint32_t startOff = fLocOffsets[idx];
    uint32_t endOff = fLocOffsets[idx + 1];
    const uint8_t* rec = fCbdtData + fImageDataOffset + startOff;
    uint32_t pngLen = read_be32(rec + 5);
    if (pngLen < 8u || startOff + 9u + pngLen > endOff) {
        return false;
    }

    const uint8_t* pngData = rec + 9;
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

    // Premultiply RGBA in-place before resampling so transparent borders never bleed.
    {
        uint8_t* p = rgbaBuf;
        int totalPx = srcW * srcH;
        for (int i = 0; i < totalPx; ++i) {
            uint8_t a = p[3];
            if (a == 0) {
                p[0] = 0;
                p[1] = 0;
                p[2] = 0;
            } else if (a < 255) {
                p[0] = premul_channel(p[0], a);
                p[1] = premul_channel(p[1], a);
                p[2] = premul_channel(p[2], a);
            }
            p += 4;
        }
    }

    // Resample premultiplied RGBA into SkPMColor dstPixels
    if (dstWidth == srcW && dstHeight == srcH) {
        for (int y = 0; y < dstHeight; ++y) {
            uint32_t* dstRow = (uint32_t*)((uint8_t*)dstPixels + (size_t)y * dstRowBytes);
            const uint8_t* srcRow = rgbaBuf + (size_t)y * (size_t)srcW * 4u;
            for (int x = 0; x < dstWidth; ++x) {
                dstRow[x] = SkPackARGB32(srcRow[3], srcRow[0], srcRow[1], srcRow[2]);
                srcRow += 4;
            }
        }
    } else if (dstWidth < srcW && dstHeight < srcH) {
        // Exact fixed-point (8-bit subpixel) area-box downsampling for sharp HVGA text sizes.
        const uint32_t scaleX = ((uint32_t)srcW << 8) / (uint32_t)dstWidth;
        const uint32_t scaleY = ((uint32_t)srcH << 8) / (uint32_t)dstHeight;
        for (int dy = 0; dy < dstHeight; ++dy) {
            uint32_t* dstRow = (uint32_t*)((uint8_t*)dstPixels + (size_t)dy * dstRowBytes);
            uint32_t sy0 = (uint32_t)dy * scaleY;
            uint32_t sy1 = (dy + 1 == dstHeight) ? ((uint32_t)srcH << 8) : ((uint32_t)(dy + 1) * scaleY);
            int yStart = (int)(sy0 >> 8);
            int yEnd = (int)((sy1 + 255u) >> 8);
            if (yEnd > srcH) yEnd = srcH;

            for (int dx = 0; dx < dstWidth; ++dx) {
                uint32_t sx0 = (uint32_t)dx * scaleX;
                uint32_t sx1 = (dx + 1 == dstWidth) ? ((uint32_t)srcW << 8) : ((uint32_t)(dx + 1) * scaleX);
                int xStart = (int)(sx0 >> 8);
                int xEnd = (int)((sx1 + 255u) >> 8);
                if (xEnd > srcW) xEnd = srcW;

                uint32_t sumR = 0, sumG = 0, sumB = 0, sumA = 0, sumW = 0;
                for (int sy = yStart; sy < yEnd; ++sy) {
                    uint32_t py0 = (uint32_t)sy << 8;
                    uint32_t py1 = py0 + 256u;
                    uint32_t wy = (py1 < sy1 ? py1 : sy1) - (py0 > sy0 ? py0 : sy0);
                    const uint8_t* srcRow = rgbaBuf + (size_t)sy * (size_t)srcW * 4u;
                    for (int sx = xStart; sx < xEnd; ++sx) {
                        uint32_t px0 = (uint32_t)sx << 8;
                        uint32_t px1 = px0 + 256u;
                        uint32_t wx = (px1 < sx1 ? px1 : sx1) - (px0 > sx0 ? px0 : sx0);
                        uint32_t w = (wx * wy + 128u) >> 8;
                        const uint8_t* sp = srcRow + (size_t)sx * 4u;
                        sumR += (uint32_t)sp[0] * w;
                        sumG += (uint32_t)sp[1] * w;
                        sumB += (uint32_t)sp[2] * w;
                        sumA += (uint32_t)sp[3] * w;
                        sumW += w;
                    }
                }
                if (sumW > 0) {
                    uint32_t half = sumW >> 1;
                    unsigned a = (sumA + half) / sumW;
                    unsigned r = (sumR + half) / sumW;
                    unsigned g = (sumG + half) / sumW;
                    unsigned b = (sumB + half) / sumW;
                    if (a > 255u) a = 255u;
                    if (r > a) r = a;
                    if (g > a) g = a;
                    if (b > a) b = a;
                    dstRow[dx] = SkPackARGB32(a, r, g, b);
                } else {
                    dstRow[dx] = 0;
                }
            }
        }
    } else {
        // Bilinear interpolation (upscaling or mixed aspect)
        for (int dy = 0; dy < dstHeight; ++dy) {
            uint32_t* dstRow = (uint32_t*)((uint8_t*)dstPixels + (size_t)dy * dstRowBytes);
            int fy = ((2 * dy + 1) * srcH * 128) / dstHeight - 128;
            if (fy < 0) fy = 0;
            int y0 = fy >> 8;
            int wy = fy & 255;
            if (y0 >= srcH - 1) {
                y0 = srcH - 1;
                wy = 0;
            }
            int y1 = (y0 + 1 < srcH) ? (y0 + 1) : y0;
            const uint8_t* row0 = rgbaBuf + (size_t)y0 * (size_t)srcW * 4u;
            const uint8_t* row1 = rgbaBuf + (size_t)y1 * (size_t)srcW * 4u;

            for (int dx = 0; dx < dstWidth; ++dx) {
                int fx = ((2 * dx + 1) * srcW * 128) / dstWidth - 128;
                if (fx < 0) fx = 0;
                int x0 = fx >> 8;
                int wx = fx & 255;
                if (x0 >= srcW - 1) {
                    x0 = srcW - 1;
                    wx = 0;
                }
                int x1 = (x0 + 1 < srcW) ? (x0 + 1) : x0;

                const uint8_t* p00 = row0 + (size_t)x0 * 4u;
                const uint8_t* p10 = row0 + (size_t)x1 * 4u;
                const uint8_t* p01 = row1 + (size_t)x0 * 4u;
                const uint8_t* p11 = row1 + (size_t)x1 * 4u;

                unsigned w00 = (unsigned)(256 - wx) * (unsigned)(256 - wy);
                unsigned w10 = (unsigned)wx * (unsigned)(256 - wy);
                unsigned w01 = (unsigned)(256 - wx) * (unsigned)wy;
                unsigned w11 = (unsigned)wx * (unsigned)wy;

                unsigned r = (p00[0] * w00 + p10[0] * w10 + p01[0] * w01 + p11[0] * w11 + 32768u) >> 16;
                unsigned g = (p00[1] * w00 + p10[1] * w10 + p01[1] * w01 + p11[1] * w11 + 32768u) >> 16;
                unsigned b = (p00[2] * w00 + p10[2] * w10 + p01[2] * w01 + p11[2] * w11 + 32768u) >> 16;
                unsigned a = (p00[3] * w00 + p10[3] * w10 + p01[3] * w01 + p11[3] * w11 + 32768u) >> 16;
                if (a > 255u) a = 255u;
                if (r > a) r = a;
                if (g > a) g = a;
                if (b > a) b = a;
                dstRow[dx] = SkPackARGB32(a, r, g, b);
            }
        }
    }

    if (rgbaBuf != stackRgba) {
        sk_free(rgbaBuf);
    }
    return true;
}

///////////////////////////////////////////////////////////////////////////////
// NEMO v1 longest-match sequence lookup

bool SkNeoticaEmojiFace::matchSequence(const uint32_t* cps,
                                       int maxLen,
                                       int* outConsumedCps,
                                       uint16_t* outLocalGlyphID) const {
    if (!fNemoData || !cps || maxLen < 2) {
        return false;
    }

    uint32_t firstCp = cps[0];
    // Lower-bound binary search for firstCp
    uint32_t lo = 0;
    uint32_t hi = fNemoEntryCount;
    while (lo < hi) {
        uint32_t mid = lo + ((hi - lo) >> 1);
        uint32_t midCp = read_be32(fNemoData + 16u + mid * 12u);
        if (midCp < firstCp) {
            lo = mid + 1;
        } else {
            hi = mid;
        }
    }

    // Entries sharing firstCp are ordered by seqLen DESC, so the first full
    // match is guaranteed to be the longest match.
    const uint8_t* poolBase = fNemoData + fNemoPoolOffset;
    for (uint32_t i = lo; i < fNemoEntryCount; ++i) {
        const uint8_t* ent = fNemoData + 16u + i * 12u;
        uint32_t eFirst = read_be32(ent + 0);
        if (eFirst != firstCp) {
            break;
        }
        uint32_t poolIndex = read_be32(ent + 4);
        uint16_t seqLen = read_be16(ent + 8);
        uint16_t gid = read_be16(ent + 10);

        if ((int)seqLen > maxLen || seqLen < 2 || poolIndex + seqLen > fNemoPoolLen) {
            continue;
        }

        bool match = true;
        const uint8_t* p = poolBase + (poolIndex + 1u) * 4u;
        for (uint16_t k = 1; k < seqLen; ++k) {
            if (read_be32(p) != cps[k]) {
                match = false;
                break;
            }
            p += 4;
        }
        if (match && gid != 0) {
            *outConsumedCps = (int)seqLen;
            *outLocalGlyphID = gid;
            return true;
        }
    }
    return false;
}

///////////////////////////////////////////////////////////////////////////////
// Fast-path UTF-16 sequence detection & shaping

bool SkNeotica_MayHaveEmojiSequenceUTF16(const uint16_t* utf16, int count) {
    if (!utf16 || count < 2) {
        return false;
    }
    for (int i = 0; i < count; ++i) {
        uint16_t c = utf16[i];
        if (c == 0x200D || c == 0x20E3 || c == 0xDB40) {
            return true;
        }
        if (c == 0xD83C && i + 1 < count) {
            uint16_t lo = utf16[i + 1];
            if ((lo >= 0xDDE6 && lo <= 0xDDFF) || (lo >= 0xDFFB && lo <= 0xDFFF)) {
                return true;
            }
        }
    }
    return false;
}

static inline uint32_t decode_utf16_cp(const uint16_t* utf16, int index, int count, int* outStep) {
    uint16_t c = utf16[index];
    if ((c & 0xFC00) == 0xD800 && index + 1 < count) {
        uint16_t lo = utf16[index + 1];
        if ((lo & 0xFC00) == 0xDC00) {
            *outStep = 2;
            return 0x10000u + (((uint32_t)(c - 0xD800u) << 10) | (uint32_t)(lo - 0xDC00u));
        }
    }
    *outStep = 1;
    return (uint32_t)c;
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
        uint32_t cp0 = decode_utf16_cp(utf16, i, count, &step0);

        if (can_start_nemo_sequence(cp0) && i + step0 < count) {
            int nCps = 0;
            int scan = i;
            while (scan < count && nCps < kMaxSeqCps) {
                int st = 1;
                uint32_t cp = decode_utf16_cp(utf16, scan, count, &st);
                scan += st;
                if (cp == 0xFE0Fu) {
                    // Attach variation selector-16 to the preceding codepoint
                    if (nCps > 0) {
                        endPos[nCps - 1] = scan;
                    }
                    continue;
                }
                cps[nCps] = cp;
                endPos[nCps] = scan;
                nCps++;
                // Absorb an immediately following U+FE0F onto this codepoint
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
// kARGB32_Format Color Glyph Blitters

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
