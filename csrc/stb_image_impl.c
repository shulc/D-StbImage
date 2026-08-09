/* The single translation unit that instantiates stb_image with this shim's
 * chosen configuration. extern/stb/stb_image.h itself is unmodified upstream
 * source -- every #define that shapes the build lives here, ahead of the
 * #include, so a re-vendor of the header is a straight file replacement.
 * See PATCHES.md for the upstream pin. */

#define STB_IMAGE_IMPLEMENTATION

/* File I/O is disabled on purpose: the caller reads the file's bytes itself
 * and decodes from memory. Two reasons, not one: the decoder's stdio path is
 * fopen(), which cannot open a non-ASCII path on Windows; and a missing file
 * is then a real error raised by the caller's own code, not a
 * decoder-internal fopen() failure reported as a bare null. Only the
 * *_from_memory entry points are compiled in -- source/stb_image/c.d
 * declares exactly those and nothing else, so a caller that reaches for a
 * file-path overload fails at the link, not at runtime. */
#define STBI_NO_STDIO

/* Restricted format set: PNG and JPEG are the pair the consuming editor's
 * image picker advertises; TGA and BMP decode with the same code and cost
 * nothing extra. HDR/EXR/PSD/GIF/WebP are deliberately not compiled in.
 *
 * These are plain preprocessor tokens: a typo silently disables that
 * format's decoder with no compile error, which is why examples/decode.d
 * decodes a real image in two different formats rather than one. */
#define STBI_ONLY_PNG
#define STBI_ONLY_JPEG
#define STBI_ONLY_TGA
#define STBI_ONLY_BMP

/* Compile-time layer of a TWO-layer bound on the one file-supplied number
 * that scales an allocation (image width/height, read from a file this
 * process did not write). This makes a header claiming an enormous image
 * fail inside the decoder before any pixel buffer is allocated.
 *
 * The second layer belongs to the CONSUMER, not to this repository, and it
 * is not redundant. In vibe3d it is source/io/image_decode.d, which
 * re-checks width, height AND the resulting byte count after reading the
 * header and before decoding pixels. Two things follow, and both matter:
 *
 *   - the consumer's check is the one that survives a re-vendor of this file
 *     that forgets this define;
 *   - the two layers differ on AREA, not on aspect ratio. An image whose
 *     width AND height are each individually within this per-axis cap (e.g.
 *     16000x16000, comfortably under it on both axes) still decodes to a
 *     ~1 GiB RGBA buffer, which only a byte-budget check catches. A
 *     genuinely wide-and-short image passes both comfortably and is NOT the
 *     case that distinguishes them.
 *
 * Keep both. If they ever drift, the consumer's byte budget is the
 * load-bearing bound and this one is defence in depth. */
#define STBI_MAX_DIMENSIONS 16384

#include "stb_image.h"
