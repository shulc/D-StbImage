# D-StbImage

D bindings for **[stb_image](https://github.com/nothings/stb)** v2.30 — Sean
Barrett's single-header image decoder (dual MIT / public domain), compiled
into a static library through CMake and linked into your executable.

This is a **configured** build, not a plain binding. Three compile-time
choices are baked in, each for a stated reason (see `PATCHES.md`):

| Choice | Effect |
|---|---|
| `STBI_NO_STDIO` | no file-path entry points at all — you read the bytes, the decoder works from memory |
| `STBI_ONLY_PNG` / `JPEG` / `TGA` / `BMP` | only those four decoders are compiled in |
| `STBI_MAX_DIMENSIONS 16384` | a header claiming a larger width or height is rejected before any pixel buffer is allocated |

The header itself is vendored **unmodified** at `extern/stb/stb_image.h`.

## Layout

```
extern/stb/stb_image.h      vendored upstream header, byte-identical, pinned in PATCHES.md
extern/stb/LICENSE          upstream's dual MIT / public-domain notice
csrc/stb_image_impl.c       the one translation unit: the #defines, then the #include
CMakeLists.txt              builds static lib stb_image_c (PIC, C, no shared)
source/stb_image/c.d        D bindings — the entry points that are actually compiled
examples/decode.d           smoke test: two formats decode byte-exact, the size cap holds
dub.json                    dub package (library + decode executable configs)
```

## First build

```sh
dub build                  # library config (produces libd-stb-image.a)
dub run --config=decode    # build + run the smoke test
```

CMake and Ninja must be on `PATH`. There is no submodule to initialise — the
one upstream file is vendored; `PATCHES.md` explains why this shim departs
from its siblings there.

## Smoke test

```sh
dub run --config=decode
```

```
d-stb-image smoke test
  PNG  3x2 RGBA decoded, all 6 pixels byte-exact
  TGA  3x2 RGBA decoded, all 6 pixels byte-exact
  cap  17384x4 header rejected by the per-axis cap (16384)
  junk rejected, reason: unknown image type
OK
```

## Consuming from another dub project

```json
"dependencies": {
    "d-stb-image": { "path": "../D-StbImage" }
}
```

or by pinned commit:

```json
"dependencies": {
    "d-stb-image": {
        "version": "<commit sha>",
        "repository": "git+https://github.com/shulc/D-StbImage.git"
    }
}
```

## API quick start

```d
import stb_image.c;
import std.file : read;
import std.string : fromStringz;

auto bytes = cast(ubyte[]) read("picture.png");

// Header only — no allocation proportional to image size.
int w, h, comp;
if (!stbi_info_from_memory(bytes.ptr, cast(int) bytes.length, &w, &h, &comp))
    throw new Exception(fromStringz(stbi_failure_reason()).idup);

// Pixels, forced to RGBA.
ubyte* px = stbi_load_from_memory(bytes.ptr, cast(int) bytes.length, &w, &h, &comp, 4);
if (px is null)
    throw new Exception(fromStringz(stbi_failure_reason()).idup);
scope (exit) stbi_image_free(px);

auto pixels = px[0 .. cast(size_t)(w * h * 4)];
```

There is no `stbi_load(const char*)` to call — `STBI_NO_STDIO` removes it, so
the file read is yours and so is the error when the file is not there.

### Bound the size yourself as well

`STBI_MAX_DIMENSIONS` is **per axis**, so it says nothing about area. Check
the product too, before you decode:

```d
enum size_t MAX_IMAGE_BYTES = 256UL * 1024 * 1024;

immutable bytesNeeded = cast(ulong) w * cast(ulong) h * 4;
if (w <= 0 || h <= 0
    || w > STBI_MAX_DIMENSIONS_COMPILED || h > STBI_MAX_DIMENSIONS_COMPILED
    || bytesNeeded > MAX_IMAGE_BYTES)
    throw new Exception("image too large to decode");
```

A 16000 x 16000 image is inside the per-axis cap on both axes and still
decodes to about a gigabyte of RGBA. The check above is the layer that catches
it — and the layer that still protects you if a future re-vendor of the header
drops the compile-time define.

## Binding scope

A curated subset: the four entry points the configuration above actually
compiles.

| What | Status |
|---|---|
| `stbi_info_from_memory` | bound |
| `stbi_load_from_memory` | bound |
| `stbi_image_free` | bound |
| `stbi_failure_reason` | bound |
| 16-bit / float loads, callbacks, `stbi_set_*` options | not yet bound |
| anything on the stdio path (`stbi_load`, `stbi_info`, …) | **not compiled** — see above |

Extending is a copy job: take the declaration from
`extern/stb/stb_image.h`, add it to `source/stb_image/c.d`, and — if it
belongs to a format or code path a `#define` switches off — turn that
`#define` off in `csrc/stb_image_impl.c` too, or it will compile and fail to
link.

## Static link verification

`stb_image` is linked statically; nothing named after it should appear as a
shared object:

```sh
ldd decode | grep -i stb    # should print nothing
```

## License

The D bindings, the C translation unit, `CMakeLists.txt` and `dub.json` are
MIT — see `LICENSE`. `extern/stb/stb_image.h` is dual-licensed MIT / public
domain (Unlicense) by Sean Barrett; both texts are reproduced verbatim in
`extern/stb/LICENSE`, and this repository exercises the MIT alternative.
