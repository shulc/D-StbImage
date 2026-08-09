/**
 * D bindings for stb_image, as this shim compiles it.
 *
 * This module is a 1:1 mirror of the entry points `csrc/stb_image_impl.c`
 * actually instantiates -- not of the upstream header's full surface. Two
 * of that file's `#define`s are visible from here, and both are load-bearing:
 *
 * `STBI_NO_STDIO` removes the file-path overloads from the compiled library
 * entirely, so only the `*_from_memory` entry points exist to bind. That is
 * not a convenience: the decoder's stdio path is `fopen()`, which cannot open
 * a non-ASCII path on Windows, and a missing file should be a real error
 * raised by the caller's own file read rather than a bare null returned from
 * inside a decoder. Because the declarations below stop at what is compiled,
 * a caller reaching for `stbi_load` fails at the LINK, not at runtime.
 *
 * `STBI_MAX_DIMENSIONS` is mirrored below as `STBI_MAX_DIMENSIONS_COMPILED`.
 *
 * Extending the bindings is a copy job: take the declaration from
 * `extern/stb/stb_image.h`, add it here, and -- if it belongs to a format or
 * a code path the `#define`s above switch off -- turn that `#define` off in
 * `csrc/stb_image_impl.c` too, or the new declaration will compile and fail
 * to link.
 */
module stb_image.c;

@nogc nothrow extern (C):

/// Reads width/height/channel count from an image already in memory without
/// decoding a single pixel. Returns non-zero on success. `comp` reports the
/// channel count present in the SOURCE (1 = gray, 2 = gray+alpha, 3 = RGB,
/// 4 = RGBA).
int stbi_info_from_memory(const(ubyte)* buffer, int len, int* x, int* y, int* comp);

/// Decodes an image already in memory. `req_comp` is the channel count you
/// want back (0 = whatever the file has); the returned buffer is
/// `x * y * req_comp` bytes, row-major, top row first, and is owned by the
/// caller until handed to `stbi_image_free`. Returns null on failure --
/// call `stbi_failure_reason` for why.
ubyte* stbi_load_from_memory(const(ubyte)* buffer, int len, int* x, int* y, int* comp, int req_comp);

/// Releases a buffer returned by `stbi_load_from_memory`. Must be called
/// exactly once per successful load: the memory comes from the decoder's own
/// allocator, not the D garbage collector, and nothing else will reclaim it.
void stbi_image_free(void* retval_from_stbi_load);

/// A static, human-readable reason for the most recent failure on this
/// thread, or null if there is none. The storage belongs to the decoder --
/// copy it (`fromStringz(...).idup`) if it has to outlive the next call.
const(char)* stbi_failure_reason();

/**
 * The per-axis dimension cap this shim compiles the decoder with -- a mirror
 * of `STBI_MAX_DIMENSIONS` in `csrc/stb_image_impl.c`, which is the truth. A
 * header claiming a width or height ABOVE this is rejected inside the
 * decoder, before any pixel buffer is allocated.
 *
 * It is exposed so a consumer's own bound can name this value instead of
 * re-typing the literal, which turns a silent cross-repository drift into a
 * single edit. It does NOT make the consumer's own check redundant: this cap
 * is per-axis, so it says nothing about AREA. An image whose width and height
 * are each individually under it (16000 x 16000, say) still decodes to about
 * a gigabyte of RGBA, and only a byte-budget check on the product catches
 * that. Both layers, always -- see `PATCHES.md`.
 *
 * The two adjacent places holding 16384 (here and the `#define`) are both on
 * the re-vendoring checklist in `PATCHES.md`; if they ever disagree, the
 * `#define` is what the compiled library actually enforces.
 */
enum int STBI_MAX_DIMENSIONS_COMPILED = 16_384;
