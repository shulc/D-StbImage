/// Smoke test for the compiled configuration, not for stb_image itself.
///
/// Upstream is well tested; what is unproven after a re-vendor is whether
/// THIS repository's `#define`s in `csrc/stb_image_impl.c` still did what
/// they say. Three of them are checked here, each by an input chosen so that
/// only the thing under test can explain the result:
///
///   1. a real 3x2 PNG decodes to exactly the bytes it was built from;
///   2. the same six pixels round-trip through a second format (TGA), which
///      is what catches a typo'd `STBI_ONLY_*` -- those are bare
///      preprocessor tokens, so a misspelling silently drops that format's
///      decoder with no compile error at all;
///   3. a header past `STBI_MAX_DIMENSIONS` on ONE axis is rejected.
///
/// The image in 1 and 2 is deliberately 3x2 with six pixels that are pairwise
/// distinct and have four distinct channel values each: a channel swap
/// (RGBA<->BGRA), a row flip, a stride error and a transpose each read a
/// different byte here, where a 1x1 white pixel would pass all four bugs.
///
/// Run: dub run -c decode
module decode;

import std.stdio : writefln, writeln;
import std.bitmanip : nativeToBigEndian;
import std.digest.crc : crc32Of;
import std.format : format;
import std.string : fromStringz;

import stb_image.c;

/// Explicit failure rather than `assert`, so this example still checks
/// something if it is ever built with asserts compiled out.
private void check(bool cond, lazy string what) {
    if (!cond) throw new Exception("FAILED: " ~ what);
}

/// Six pixels, pairwise distinct, four distinct channel values each.
private ubyte[4][] sixDistinctPixels() {
    ubyte[4][] px;
    foreach (i; 0 .. 6) {
        px ~= [
            cast(ubyte)(10 + i * 40),
            cast(ubyte)(20 + i * 40),
            cast(ubyte)(30 + i * 40),
            cast(ubyte)(200 + i * 8),
        ];
    }
    return px;
}

// ---------------------------------------------------------------------------
// A minimal PNG, built byte by byte.
//
// The IDAT payload is a hand-rolled zlib (RFC 1950) stream wrapping DEFLATE
// (RFC 1951) "stored" blocks -- deliberately not `std.zlib.compress`. A
// stored block needs no compression at all, so this is a handful of
// RFC-defined bytes rather than a reimplementation of deflate, and it keeps
// the example from dragging Phobos's bundled zlib into the link next to
// whatever zlib the consuming application already has.
// ---------------------------------------------------------------------------

private ubyte[] zlibStore(const(ubyte)[] raw) {
    ubyte[] out_ = [0x78, 0x01]; // CMF/FLG: deflate, 32K window, valid FCHECK
    size_t off = 0;
    do {
        immutable size_t n = raw.length - off > 65_535 ? 65_535 : raw.length - off;
        immutable bool last = (off + n) == raw.length;
        out_ ~= cast(ubyte)(last ? 1 : 0); // BFINAL | BTYPE(00), byte-aligned
        immutable ushort len = cast(ushort) n;
        immutable ushort nlen = cast(ushort) ~len;
        out_ ~= [cast(ubyte)(len & 0xFF), cast(ubyte)(len >> 8)];
        out_ ~= [cast(ubyte)(nlen & 0xFF), cast(ubyte)(nlen >> 8)];
        out_ ~= raw[off .. off + n];
        off += n;
    } while (off < raw.length);

    uint a = 1, b = 0;
    foreach (v; raw) {
        a = (a + v) % 65_521;
        b = (b + a) % 65_521;
    }
    out_ ~= nativeToBigEndian(cast(uint)((b << 16) | a))[];
    return out_;
}

private ubyte[] chunk(string ctype, const(ubyte)[] data) {
    ubyte[] out_;
    out_ ~= nativeToBigEndian(cast(uint) data.length)[];
    auto typeBytes = cast(const(ubyte)[]) ctype;
    out_ ~= typeBytes;
    out_ ~= data;
    // PNG's chunk CRC is the same CRC-32 (IEEE 802.3) zlib and gzip use.
    // std.digest.crc hands back bytes least-significant-first; PNG wants the
    // raw CRC-32 word big-endian, i.e. those bytes reversed.
    auto digest = crc32Of(typeBytes.dup ~ data);
    out_ ~= [digest[3], digest[2], digest[1], digest[0]];
    return out_;
}

private ubyte[] ihdr(uint w, uint h) {
    ubyte[] d;
    d ~= nativeToBigEndian(w)[];
    d ~= nativeToBigEndian(h)[];
    d ~= [ubyte(8), ubyte(6), ubyte(0), ubyte(0), ubyte(0)]; // 8-bit RGBA, no interlace
    return d;
}

private ubyte[] buildPng(uint w, uint h, const(ubyte)[4][] pixels) {
    ubyte[] png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
    png ~= chunk("IHDR", ihdr(w, h));

    ubyte[] raw;
    foreach (y; 0 .. h)
        foreach (x; 0 .. w) {
            if (x == 0) raw ~= ubyte(0); // per-scanline filter: None
            raw ~= pixels[y * w + x][];
        }
    png ~= chunk("IDAT", zlibStore(raw));
    png ~= chunk("IEND", []);
    return png;
}

private ubyte[] buildTga(ushort w, ushort h, const(ubyte)[4][] pixels) {
    ubyte[] tga;
    tga ~= [ubyte(0), ubyte(0), ubyte(2)];                        // no id, no colormap, uncompressed truecolor
    tga ~= [ubyte(0), ubyte(0), ubyte(0), ubyte(0), ubyte(0)];    // colormap spec, unused
    tga ~= [ubyte(0), ubyte(0), ubyte(0), ubyte(0)];              // x/y origin
    tga ~= [cast(ubyte)(w & 0xFF), cast(ubyte)(w >> 8), cast(ubyte)(h & 0xFF), cast(ubyte)(h >> 8)];
    tga ~= [ubyte(32), ubyte(0x28)];                              // 32bpp, top-left origin + 8 alpha bits
    foreach (p; pixels) tga ~= [p[2], p[1], p[0], p[3]];          // BGRA on disk
    return tga;
}

private void expectPixels(const(ubyte)[] encoded, string label, const(ubyte)[4][] want) {
    int w, h, comp;
    ubyte* px = stbi_load_from_memory(encoded.ptr, cast(int) encoded.length, &w, &h, &comp, 4);
    check(px !is null, label ~ ": decode returned null");
    scope (exit) stbi_image_free(px);

    check(w == 3 && h == 2, label ~ ": wrong dimensions");
    auto got = px[0 .. cast(size_t)(w * h * 4)];
    foreach (i; 0 .. 6) {
        immutable base = i * 4;
        check(got[base .. base + 4] == want[i][],
              label ~ ": pixel mismatch -- the bytes came back different from the bytes that went in");
    }
    writefln("  %-4s 3x2 RGBA decoded, all 6 pixels byte-exact", label);
}

void main() {
    writeln("d-stb-image smoke test");

    const px = sixDistinctPixels();

    // 1 + 2 -- two formats, the same six pixels.
    expectPixels(buildPng(3, 2, px), "PNG", px);
    expectPixels(buildTga(3, 2, px), "TGA", px);

    // 3 -- the compile-time per-axis cap.
    //
    // The shape is asymmetric on purpose: large on ONE axis, tiny on the
    // other. stb_image carries a SECOND, unconditional total-size guard in
    // its PNG header handler -- `(1 << 30) / img_x / img_n < img_y`, nothing
    // to do with STBI_MAX_DIMENSIONS -- and a header near the cap on BOTH
    // axes trips that one as well. Such a header stays rejected even with
    // STBI_MAX_DIMENSIONS deleted outright, so it cannot tell you whether
    // this cap still does anything. At 4 pixels tall the total is a few
    // hundred thousand, nowhere near 2^30, so only the per-axis cap can be
    // the reason.
    enum uint wideW = STBI_MAX_DIMENSIONS_COMPILED + 1_000;
    enum uint wideH = 4;

    ubyte[] oversized = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
    oversized ~= chunk("IHDR", ihdr(wideW, wideH));
    oversized ~= chunk("IEND", []); // stbi_info never reads past IHDR

    int ow, oh, ocomp;
    immutable accepted = stbi_info_from_memory(oversized.ptr, cast(int) oversized.length, &ow, &oh, &ocomp) != 0;
    check(!accepted, format(
          "a header claiming %dx%d was ACCEPTED -- the per-axis cap is not compiled in; "
          ~ "check STBI_MAX_DIMENSIONS in csrc/stb_image_impl.c", wideW, wideH));
    writefln("  cap  %dx%d header rejected by the per-axis cap (%d)",
             wideW, wideH, STBI_MAX_DIMENSIONS_COMPILED);

    // A buffer that is no recognisable format at all fails cleanly rather
    // than surprising the caller with a null further up the stack. byte[1] is
    // past what the TGA probe accepts as a colour-map type (0 or 1), which is
    // its very first structural check -- TGA carries no magic bytes, so
    // without that this could be read as a colour-mapped header.
    ubyte[10] junk = [0, 255, 2, 3, 4, 5, 6, 7, 8, 9];
    int jw, jh, jcomp;
    check(stbi_info_from_memory(junk.ptr, junk.length, &jw, &jh, &jcomp) == 0,
          "a garbage buffer was accepted as an image header");
    writeln("  junk rejected, reason: ", failureText());

    writeln("OK");
}

private string failureText() {
    const(char)* r = stbi_failure_reason();
    return r is null ? "(none)" : fromStringz(r).idup;
}
