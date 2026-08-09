# Vendored `stb_image` — pin, local configuration, re-vendoring

`extern/stb/stb_image.h` is a **vendored** copy of a single-header image
decoder (`stb_image.h` by Sean Barrett, dual MIT / public-domain licensed).
It carries **zero modifications**: every `#define` that shapes the build lives
in `csrc/stb_image_impl.c`, ahead of the `#include`.

## Upstream pin

| Component | Upstream | Pin |
|-----------|----------|-----|
| `stb_image.h` | `github.com/nothings/stb` | commit `013ac3beddff3dbffafd5177e7972067cd2b5083` (in-file version tag `v2.30`); file unmodified, byte-identical to upstream |

Only `stb_image.h` is vendored — none of the other single-header libraries in
the same upstream repository, and none of its `tests/`, `tools/`, or other
unrelated headers.

## Why vendored, when the sibling shims use a submodule

The other `D-*` shims in this family pin their upstream as a git submodule
under `extern/` and run `git submodule update --init --recursive` from
`preBuildCommands`. This one does not, for two reasons that are specific to
what is being pinned:

- **A submodule here is all-or-nothing.** The upstream repository is a
  collection of unrelated single-header libraries plus its own tests and
  tools. Pinning it as a submodule drags all of that in to obtain one file.
  Copying a single self-contained, public-domain header is how these
  libraries are meant to be consumed.
- **It would put a `git` invocation on every build.** The submodule line runs
  whether or not there is anything to do. This shim exists partly because a
  per-build cost that nobody had measured turned out to dominate a
  dependency's build (see `dub.json`'s `_comment-prebuild`), so adding a new
  unconditional one to fetch a file that cannot change without a commit here
  would be working against the point.

The cost of vendoring is that the pin is prose rather than a gitlink, which is
what the table above and the checklist below are for.

## Why CMake, and not dub's own C compilation

This decoder is a **single translation unit** — `csrc/stb_image_impl.c`
`#define`s the implementation macro and the local configuration, then
`#include`s the unmodified header — so the obvious first try is to skip a
build system entirely and list the `.c` file in dub's `sourceFiles`. That does
not work on a current Linux host: dub's built-in C-source compilation routes
through the D compiler's own C front end (DMD/LDC's ImportC), and ImportC
fails while preprocessing the **system** headers — Fedora 43's glibc headers
(GCC 15) use a C23 `nullptr` construct it does not understand:

```
/usr/lib/gcc/.../stddef.h(465,18): Error: undefined identifier `nullptr`, did
you mean alias `nullptr_t`?
```

That is not an `stb_image`-specific bug — a trivial one-line `.c` file with no
`#include`s compiles fine the same way. It is ImportC failing on real system
headers. So `CMakeLists.txt` invokes the platform's actual C compiler through
CMake, which is the only thing being asked for.

## Local configuration (`csrc/stb_image_impl.c`)

- **`STBI_NO_STDIO`** — the decoder's file-opening path is `fopen()`, which
  cannot open a non-ASCII path on Windows. A consumer reads the file's bytes
  itself and decodes from a memory buffer; a missing file is then a real error
  raised in its own code, not a decoder-internal `fopen()` failure reported as
  a bare null. Only the `*_from_memory` entry points are compiled in, and
  `source/stb_image/c.d` declares only those — so reaching for a file-path
  overload fails at the link rather than at runtime.
- **`STBI_ONLY_PNG` / `STBI_ONLY_JPEG` / `STBI_ONLY_TGA` / `STBI_ONLY_BMP`** —
  restricts the compiled format set. PNG + JPEG are the pair the consuming
  editor's image picker advertises; TGA + BMP decode through the same code for
  free. HDR / EXR / PSD / GIF / WebP are not compiled in.
- **`STBI_MAX_DIMENSIONS 16384`** — the compile-time half of a **two-layer**
  bound on image width/height, the one file-supplied number that scales a
  pixel-buffer allocation.

### The second layer belongs to the consumer, and is not redundant

The consuming application re-checks width, height **and** the resulting byte
count after reading the header and before decoding pixels. In vibe3d that is
`source/io/image_decode.d`. Keep both layers:

- the consumer's check is the one that **survives a re-vendor of this file
  that forgets the define**;
- the two layers differ on **area**, not on aspect ratio. An image whose width
  and height are each individually within this per-axis cap (16000 x 16000,
  say — comfortably under it on both axes) still decodes to a ~1 GiB RGBA
  buffer, which only a byte-budget check on the product catches. A genuinely
  wide-and-short image passes both comfortably and is **not** the case that
  distinguishes them.

`source/stb_image/c.d` mirrors the number as
`STBI_MAX_DIMENSIONS_COMPILED` so a consumer can name it instead of re-typing
the literal. The `#define` remains the truth: it is what the compiled library
enforces, and if the two ever disagree it wins.

## Re-vendoring

To pick up a newer `stb_image.h`: replace `extern/stb/stb_image.h` verbatim,
update the pin table above, and then:

1. **Re-check the two numbers that must agree** — `STBI_MAX_DIMENSIONS` in
   `csrc/stb_image_impl.c` and `STBI_MAX_DIMENSIONS_COMPILED` in
   `source/stb_image/c.d`.
2. **Re-check the four `STBI_ONLY_*` macro names** against the new upstream
   header. They are bare preprocessor tokens: a name that no longer exists
   silently disables that format's decoder with no compile error. This is why
   `examples/decode.d` decodes two different formats rather than one.
3. **Run `dub run -c decode`.** It exercises the three `#define`s above
   against crafted inputs rather than against upstream's documentation.
4. **Sanity-check the cap check itself.** Temporarily delete
   `#define STBI_MAX_DIMENSIONS 16384`, rebuild, and confirm
   `dub run -c decode` now FAILS on the oversized-header check (the decoder
   falls back to its own default of `1 << 24` and accepts the header — it
   reports `width=17384 height=4` for an input it had been rejecting).
   Restore the define and confirm it passes again. Without that step you have
   only shown that the check passes, not that it can fail.

   **Use `dub run -c decode --force` for both halves of that.** dub does not
   treat the CMake-built archive as an input to the D target, so after
   changing anything under `csrc/` it will happily re-run the executable it
   already had, against the old library — which looks exactly like "the break
   did nothing" and then like "the restore did nothing". CI never meets this
   because it always builds cold.

   The same applies to `STBI_ONLY_*`: mistyping one produces **no compile
   error at all** and simply drops that decoder, after which a valid file of
   that format comes back as `unknown image type`.

A note on step 4's input, because it is easy to get wrong: the oversized
header is large on **one** axis only and tiny on the other. `stb_image` has a
second, unconditional total-size guard in its PNG header handler —
`(1 << 30) / img_x / img_n < img_y`, unrelated to `STBI_MAX_DIMENSIONS` — and
a header near the cap on **both** axes trips that one too, so it stays
rejected even with the define deleted. Such an input tells you nothing about
whether the cap still does anything.
