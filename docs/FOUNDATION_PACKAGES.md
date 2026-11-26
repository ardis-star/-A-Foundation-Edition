# Foundation packages

The Foundation Edition ships twelve `make.*` packages under `lib/make/`. They are
ordinary -A modules: no compiler support beyond the intrinsics documented in
`INTRINSICS.md`, no external libraries beyond libc and libm, and every one of
them is exercised by the test suite and by an example program.

| Package | What it gives you |
| --- | --- |
| `make.math` | constants, rounding, trigonometry, `Vec2`/`Vec3` geometry, interpolation, easing, bezier curves, statistics, pseudo-random numbers |
| `make.string` | `trim`, `split`, `join`, `replace`, `pad`, `case`, searching, `parse_int`/`parse_double`, number formatting |
| `make.collections` | `StringMap`, `IntMap`, string/int/double/bool lists, stacks, queues, sets, sorting |
| `make.file` | read/write text and bytes, lines, paths, directories, renaming, metadata |
| `make.time` | wall clock, monotonic clock, formatting, parsing, durations, scheduling |
| `make.system` | environment, current directory, `which`, shell commands, process facts |
| `make.json` | parse and build JSON values, encode with stable key order |
| `make.network` | URLs, percent-encoding, TCP client sockets, HTTP GET/POST, DNS resolution |
| `make.image` | pixel buffers, blending, gradients, filters, PNG (read and write) and PPM |
| `make.graphics` | canvas with transforms and clipping, shapes, paths, gradients, bitmap text, layers, animation timelines, PNG export |
| `make.gui` | terminal widget toolkit: panels, labels, buttons, inputs, checkboxes, sliders, dropdowns, lists, tables, tabs, dialogs, notifications, layout, themes, keyboard and mouse events |
| `make.audio` | sample buffers, oscillators, envelopes, effects, notes and chords, WAV read/write, best-effort playback |

## Importing

Import by dotted path; the package declares its own module header, so no
configuration is needed as long as `lib/` sits next to your project (or
`$A_LIB` points at it, or the compiler was installed with `share/-a/lib`):

```
import make.graphics
import make.json

block main(1) {
    aout(A, make.json.encode(make.json.object()))
}
```

## Facts that leak out of the language

Two language rules shape these APIs, and knowing them makes the libraries easier
to read.

**A module's types cannot be named in another module.** Type annotations accept a
single identifier — `Image`, `Canvas` — and a declaration in `make.image` is
spelled `make.image.Image` from outside, which the type grammar cannot express.
Packages therefore exchange *plain data*:

```
setc image = make.image.create(64, 64, make.image.rgb(0, 0, 0))
setc pixels = make.image.pixels_of(image)          // [int] of packed colours
setc again = make.image.from_pixels(64, 64, pixels)
```

`make.graphics` follows the same rule: a `Canvas` owns `width`, `height` and a
`pixels` array, `make.graphics.pixels_of(canvas)` hands that array out, and
`make.image.from_pixels(...)` adopts it. Nothing is copied.

Because a package cannot name another package's struct type, no package returns
one either: `make.graphics.to_image(canvas)` has no annotation at all and lets
the compiler infer the type from the expression it returns.

**Colours are 24-bit ints, `0xRRGGBB`,** with `0xAARRGGBB` accepted where alpha
matters. `make.image.rgb(255, 128, 0)` builds one; `make.image.hex(color)` prints
it as `#ff8000`.

## Example: an image pipeline

```
import make.file
import make.graphics
import make.image

block main(1) {
    setc photo = make.image.load_png("input.png")
    aout("loaded ", A, make.image.describe(photo))

    make.image.greyscale(photo)
    make.image.blur(photo, 2)
    make.image.contrast(photo, 1.2)
    set saved = make.image.save_png(photo, "soft.png")

    setc canvas = make.graphics.canvas(320, 200, make.graphics.background(18, 20, 28))
    make.graphics.circle(canvas, 160.0, 100.0, 80.0, make.graphics.fill_color(255, 140, 40))
    make.graphics.text(canvas, 12.0, 12.0, "Foundation", make.graphics.fill_color(255, 255, 255), 2)
    make.graphics.save_png(canvas, "badge.png")
}
```

`load_png` handles 8-bit colour types 0, 2, 3, 4 and 6 with all five filter
types, and its inflate step (stored, fixed and dynamic Huffman blocks) is shared
with the rest of the package, so a file produced by any PNG encoder can be read
back. Writing uses stored deflate blocks: bigger files, no dependency, byte-exact
output that is easy to verify.

## Example: a terminal interface

```
import make.gui

block main(1) {
    setc ui = make.gui.screen("Settings")
    make.gui.panel(ui, "profile", "Profile")
    make.gui.text_input(ui, "name", "your name")
    make.gui.checkbox(ui, "notify", "Enable notifications", on)
    make.gui.slider(ui, "volume", "Volume", 35.0, 100.0)
    make.gui.button(ui, "save", "Save")

    set activated = make.gui.run(ui, 600, 50)     // 600 frames, 50 ms each
    when activated == "save" {
        aout("saving for ", A, make.gui.value_of(ui, "name"))
    }
}
```

`make.gui` renders with 256-colour ANSI and drives the terminal through the
`@term_raw`, `@term_cols`, `@term_rows`, `@stdin_poll` and `@stdin_read`
intrinsics: it switches to the alternate screen, reports mouse events in SGR
form, restores the terminal on the way out, and lays widgets out vertically with
one call to `layout`. `make.gui.snapshot(ui, width, height)` renders the same
widget tree into a `make.graphics` canvas when a picture is more useful than a
terminal.

## Example: sound

```
import make.audio

block main(1) {
    setc track = make.audio.buffer(2.0, 44100)
    setc env = make.audio.envelope(0.01, 0.1, 0.6, 0.3)
    make.audio.melody(track, "C4:0.25|E4:0.25|G4:0.25|C5:0.5", 0.0, 0.4,
                      make.audio.Wave.triangle, env)
    make.audio.echo(track, 0.25, 0.3, 0.35)
    make.audio.normalize(track, 0.9)
    set saved = make.audio.save_wav(track, "phrase.wav")
    aout(make.audio.describe(track))
}
```

Samples are doubles in `-1.0 .. 1.0`, so a track can be measured (`peak`, `rms`,
`peak_db`, `zero_crossings`, `estimate_frequency`) without a sound card, and WAV
files are written by hand (16-bit PCM mono or stereo) rather than through an
audio library.

## Example: talking to a server

```
import make.network

block main(1) {
    set request = make.network.http_get("http://example.com/")
    when request.ok {
        aout("status ", A, request.status, " bytes ", A, request.body.length)
    }
}
```

`make.network` resolves names with `@net_resolve`, opens sockets with
`@tcp_connect`, and reads and writes with `@tcp_send`/`@tcp_recv`; HTTP is parsed
on top of that (status line, headers as a `StringMap`, `Content-Length` and
chunked bodies, redirects followed up to a limit). `udp_*` exists but is the
least exercised part of the package.

## Cost

Packages are textual inclusion, so importing one adds only the functions you
actually reach after the compiler's dead-code pass. `make.gui` and
`make.graphics` are the largest (a few thousand lines together, including a
380-integer embedded bitmap font), and both compile in well under a second.
