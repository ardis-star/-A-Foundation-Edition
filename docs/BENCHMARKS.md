# Benchmarks

Numbers measured on the development machine (x86-64 Linux, `cargo build` without
`--release` for the compiler itself; generated programs are unoptimised machine
code produced by the backend). Every figure is the median of five runs of a
program built with `-a build`, so process start-up is included.

## The compiler itself

| Workload | Core v2.3 | Foundation Edition |
| --- | --- | --- |
| compile `loops.ma` (30M-iteration loop) | 3 ms | 3 ms |
| compile `arrays.ma` (nested array loop) | 3 ms | 3 ms |
| `cargo test --workspace` | 2.4 s | 2.7 s |

Code generation did not get slower. The extra runtime helpers (terminal, stdio,
network) add to the emitted assembly, so a trivial program is bigger — 32 KB
instead of 18 KB for a hello-world-sized binary. That is the whole cost of the
intrinsics: they are always linked, never inlined into user code.

## Generated code

Identical programs, built with the Core v2.3 compiler and with the Foundation
Edition:

| Program | Core v2.3 | Foundation Edition |
| --- | --- | --- |
| 30M integer loop iterations (`i % 7` accumulate) | 89 ms | 88 ms |
| 8M reuse calls | 50 ms | 53 ms |
| 2M signed-array reads | 6 ms | 8 ms |

Within run-to-run noise of ±5 %; the back end emits the same instructions. One
change did land in code generation: **owned locals are now zeroed in the
prologue**, so a branch that never executes cannot make the epilogue free stack
litter (that bug caused a segfault in roughly half of all runs of a program with
an array local inside an untaken `when`). The prologue costs one `mov` per owned
local, which is invisible in these numbers.

## Foundation packages

Single-image and single-track workloads, 10 repetitions where noted:

| Workload | Time |
| --- | --- |
| PNG encode, 320×220 RGBA (write + stored deflate + CRC) | 49 ms |
| PNG decode, 320×220 (inflate + all five filters) | 14 ms |
| `blur` + `grayscale` + `contrast`, 200×200 | 34 ms |
| synthesise 441 000 samples (melody + echo + normalise) | 36 ms |
| WAV encode + decode, 2 s at 44.1 kHz | 6 ms |
| JSON parse, 1.5 KB document with 40 objects | < 1 ms |
| `make.gui` render, 12 widgets, 80×24 terminal | 0.12 ms per frame |
| 20 000 `StringMap` updates | 7 ms |

Two facts worth knowing when reading these:

* **PNG writing is dominated by checksums.** With no bitwise operators in the
  language, XOR is a 4-bit table lookup and CRC-32 runs at roughly 0.17 µs per
  byte. A 320×220 image is 281 600 bytes of scanlines, so the CRC alone is
  ~48 ms of the 49 ms. Decoding is much faster because inflating stored blocks
  and reversing filters is plain arithmetic. The checksum path is 18× faster
  than the bit-by-bit version it replaced (1.38 s → 49 ms per image) and matches
  the published CRC-32/Adler-32 test vectors exactly.
* **`make.gui` is cheap** because a frame is a few hundred string operations; the
  cost that matters for a terminal UI is the terminal, not the toolkit.

## What is not measured here

* `make.network` against real servers (latency dominates everything).
* Anything that needs an audio device: `make.audio` is measured on buffers, which
  is the part that can be reproduced.
