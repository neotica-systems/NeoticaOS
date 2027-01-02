/*
 * NeoticaOS Color Emoji & Emoji Sequence Engine for Legacy Skia (Donut / Froyo)
 *
 * Reads CBLC/CBDT (format 17 PNG strikes) and NEMO v1 sequence tables directly
 * from SFNT font faces via FreeType 2.3 + libpng, provides fast-path UTF-16
 * emoji sequence shaping, live persist.neotica.emoji_style switching, and
 * ARGB32 color glyph mask blitters for ARGB_8888, RGB_565, ARGB_4444, and A8.
 */

#ifndef SkNeoticaColorEmoji_DEFINED
#define SkNeoticaColorEmoji_DEFINED

#include "SkTypes.h"
#include "SkMask.h"

class SkBitmap;
class SkBlitter;
class SkGlyphCache;
struct SkIRect;

class SkNeoticaEmojiFace {
public:
    /** Inspect an FT_Face (passed as void* to keep FreeType headers out of
        src/core). Returns NULL if the face has neither CBLC/CBDT nor NEMO.
    */
    static SkNeoticaEmojiFace* Create(void* ftFace);
    ~SkNeoticaEmojiFace();

    bool hasColorBitmaps() const { return fCbdtData != NULL; }
    bool hasSequences() const { return fNemoData != NULL; }

    bool hasColorGlyph(uint16_t localGlyphID) const;

    bool getColorGlyphMetrics(uint16_t localGlyphID,
                              int* outSrcWidth,
                              int* outSrcHeight,
                              int* outBearingX,
                              int* outBearingY,
                              int* outAdvance,
                              int* outPpemX,
                              int* outPpemY) const;

    /** Decode PNG from CBDT and scale/premultiply into ARGB32 SkPMColor
        pixels at (dstWidth x dstHeight) with stride dstRowBytes.
    */
    bool renderColorGlyph(uint16_t localGlyphID,
                          int dstWidth,
                          int dstHeight,
                          uint32_t* dstPixels,
                          size_t dstRowBytes) const;

    /** Longest-match lookup in the sorted NEMO v1 sequence table.
        `cps` must be normalized (U+FE0F stripped).
    */
    bool matchSequence(const uint32_t* cps,
                       int maxLen,
                       int* outConsumedCps,
                       uint16_t* outLocalGlyphID) const;

private:
    SkNeoticaEmojiFace();
    SkNeoticaEmojiFace(const SkNeoticaEmojiFace&);
    SkNeoticaEmojiFace& operator=(const SkNeoticaEmojiFace&);

    // CBLC/CBDT strike state
    uint16_t  fPpemX;
    uint16_t  fPpemY;
    uint16_t  fFirstGlyph;
    uint16_t  fLastGlyph;
    uint32_t  fImageDataOffset;
    uint32_t* fLocOffsets;
    uint32_t  fLocOffsetCount;
    uint8_t*  fCbdtData;
    size_t    fCbdtLen;

    // NEMO v1 sequence table state
    uint8_t*  fNemoData;
    size_t    fNemoLen;
    uint32_t  fNemoEntryCount;
    uint32_t  fNemoPoolOffset;
    uint32_t  fNemoPoolLen;
};

/** Returns true when live Color Emoji rendering is active
    (persist.neotica.emoji_style != "mono").
*/
bool SkNeotica_IsColorEmojiEnabled();

#ifndef ANDROID
/** Host test hook to toggle Color vs Monochrome mode at runtime. */
void SkNeotica_SetColorEmojiEnabledForTest(bool enabled);
#endif

/** Fast-path UTF-16 scan: returns true only if the buffer contains a code unit
    that can participate in an emoji sequence (ZWJ, Keycap, Regional Indicator,
    Fitzpatrick skin-tone modifier, or Subdivision Tag).
*/
bool SkNeotica_MayHaveEmojiSequenceUTF16(const uint16_t* utf16, int count);

/** Shape a UTF-16 run into Skia glyph IDs using the cache's fallback chain
    NEMO tables + unicharToGlyph().
    - outGlyphs must have capacity >= count.
    - outCharSpans (optional) receives the UTF-16 code-unit span for each
      emitted glyph (1..255); sum(outCharSpans[0..ret-1]) == count.
    - outDidMerge (optional) is set true iff >= 1 multi-codepoint sequence was
      collapsed into a single glyph.
    Returns the number of emitted glyphs.
*/
int SkNeotica_ShapeUTF16(SkGlyphCache* cache,
                         const uint16_t* utf16,
                         int count,
                         uint16_t* outGlyphs,
                         uint8_t* outCharSpans,
                         bool* outDidMerge);

/** Blit a premultiplied kARGB32_Format glyph mask onto raster targets.
    `scale256` is the paint's alpha scaled to 0..256 (SkAlpha255To256(alpha)).
*/
void SkNeotica_BlitColorMaskToARGB32(const SkBitmap& device,
                                     const SkMask& mask,
                                     const SkIRect& clip,
                                     unsigned scale256);

void SkNeotica_BlitColorMaskToRGB16(const SkBitmap& device,
                                    const SkMask& mask,
                                    const SkIRect& clip,
                                    unsigned scale256);

void SkNeotica_BlitColorMaskTo4444(const SkBitmap& device,
                                   const SkMask& mask,
                                   const SkIRect& clip,
                                   unsigned scale256);

void SkNeotica_BlitColorMaskToA8(const SkBitmap& device,
                                 const SkMask& mask,
                                 const SkIRect& clip,
                                 unsigned scale256);

/** Fallback alpha-mask blit for arbitrary/shader SkBlitter subclasses. */
void SkNeotica_BlitColorMaskGeneric(SkBlitter* blitter,
                                    const SkMask& mask,
                                    const SkIRect& clip);

#endif // SkNeoticaColorEmoji_DEFINED
