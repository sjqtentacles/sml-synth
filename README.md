# sml-synth

[![CI](https://github.com/sjqtentacles/sml-synth/actions/workflows/ci.yml/badge.svg)](https://github.com/sjqtentacles/sml-synth/actions/workflows/ci.yml)

A higher-level **music-synthesis engine** in pure Standard ML: wavetable
oscillators, additive and FM synthesis, a voice/instrument abstraction with
ADSR, polyphonic mixdown of timed note events, and WAV asset export — built on
the vendored [`sml-wav`](https://github.com/sjqtentacles/sml-wav) library (which
transitively vendors [`sml-fft`](https://github.com/sjqtentacles/sml-fft) and
[`sml-complex`](https://github.com/sjqtentacles/sml-complex)).

Where `Wav` provides primitive oscillators (`sine`/`saw`/`square`) and an ADSR
envelope, `Synth` builds a genuine instrument layer on top: harmonic wavetables,
additive/FM voices, and a polyphonic sequencer that renders timed notes into a
single mono buffer.

No FFI, no threads, no clock, no randomness: the same inputs always produce the
same outputs under **MLton** and **Poly/ML**. Samples are `real` in `[~1, 1]`,
WAV quantization uses `Wav.encode`'s `floor (x + 0.5)` discipline, and the only
transcendentals are `Math.sin`/`cos` (shared `libm`), so **rendered audio and
the encoded `.wav` bytes are byte-identical across both compilers** (verified:
the demo asset is bit-for-bit equal under MLton and Poly/ML).

- **`Synth.Wavetable`** — build a one-cycle table from harmonic amplitudes,
  `sample` it with linear interpolation, and `render` at a frequency.
- **`Synth.additive`** / **`additiveOsc`** — sum of harmonic partials; those at
  or above half the sample rate are left out rather than aliased.
- **`Synth.fm2`** / **`fmN`** / **`fmOsc`** — 2- and N-operator FM.
- **`Synth.voice`** / **`note`** — oscillator + `Wav.Adsr` + gain → a note.
- **`Synth.mixdown`** — polyphonic render of timed `event`s into one buffer.
- **`Synth.toWav`** — 16-bit PCM WAVE export via `Wav.encode`.

## API

```sml
structure Synth : sig
  type oscillator = { freq:real, dur:real, rate:int } -> real array

  structure Wavetable : sig
    type t
    val fromHarmonics : { size:int, amps:real list } -> t
    val fromArray : real array -> t
    val size   : t -> int
    val sample : t -> real -> real          (* phase in cycles, wrapped *)
    val render : t -> oscillator
  end

  val sineOsc : oscillator

  val additive    : { freq:real, dur:real, rate:int,
                      partials : { amp:real, phase:real } list } -> real array
  val additiveOsc : { amp:real, phase:real } list -> oscillator

  val fm2   : { freq:real, dur:real, rate:int, ratio:real, index:real } -> real array
  val fmN   : { freq:real, dur:real, rate:int,
                ops : { ratio:real, index:real } list } -> real array
  val fmOsc : { ratio:real, index:real } list -> oscillator

  type voice = { osc:oscillator, adsr:Wav.Adsr.t, gain:real }
  val note : voice -> int -> { freq:real, dur:real, velocity:real } -> real array

  type event = { startSec:real, durSec:real, freq:real, velocity:real }
  val mixdown : voice -> int -> event list -> real array

  val toWav : { rate:int } -> real array -> Word8Vector.vector
end
```

A single unit additive partial, FM with `index = 0.0`, and a single-harmonic
wavetable all reduce exactly (or up to interpolation) to a pure sine. `mixdown`
sums rendered notes at their sample offsets and peak-limits to `[~1, 1]` only if
the sum would clip, so non-overlapping notes concatenate exactly.

## Example

```sml
val rate = 16000
val table = Synth.Wavetable.fromHarmonics { size = 2048, amps = [1.0, 0.5, 0.25] }
val voice = { osc = Synth.Wavetable.render table,
              adsr = { attack = 0.01, decay = 0.02, sustain = 0.7, release = 0.03 },
              gain = 0.5 }
val buf = Synth.mixdown voice rate
            [ { startSec = 0.0, durSec = 0.12, freq = 440.0, velocity = 1.0 },
              { startSec = 0.12, durSec = 0.12, freq = 660.0, velocity = 0.9 } ]
val wav = Synth.toWav { rate = rate } buf   (* Word8Vector.vector, 16-bit PCM *)
```

Running [`examples/demo.sml`](examples/demo.sml) with `make example` renders a
short melody + closing chord, writes [`assets/demo.wav`](assets/demo.wav), and
prints:

```
sml-synth demo: wavetable instrument, melody + closing chord
  sample rate   = 16000 Hz
  channels      = 1 (mono, 16-bit PCM)
  #samples      = 12800
  peak amplitude= 1.000000
  rms level     = 0.212146
  wav byte size = 25644
  first 12 PCM bytes = [0, 0, 38, 0, 140, 0, 14, 1, 135, 1, 216, 1]
  byte checksum (sum mod 65536) = 22724
  wrote assets/demo.wav
```

The `assets/demo.wav` file is byte-identical under MLton and Poly/ML.

## Build & test

Requires [MLton](http://mlton.org/) and/or [Poly/ML](https://polyml.org/).

```sh
make test        # build + run the suite under MLton
make test-poly   # run the suite under Poly/ML
make all-tests   # both
make example     # render assets/demo.wav + print the summary
make clean
```

## Installing with smlpkg

```sh
smlpkg add github.com/sjqtentacles/sml-synth
smlpkg sync
```

Reference `lib/github.com/sjqtentacles/sml-synth/synth.mlb` from your own `.mlb`
(MLton / MLKit), or feed `sources.mlb` to `tools/polybuild` (Poly/ML).

## Vendored dependencies

`sml-wav`, `sml-fft` and `sml-complex` are vendored under
`lib/github.com/sjqtentacles/` and listed in dependency order in `sources.mlb`
(complex, then fft, then wav) ahead of `synth.sig`/`synth.sml`. A single shared
copy of `sml-complex` serves both `sml-fft` and `sml-wav`. The copied
`.sig`/`.sml` files are byte-identical to their upstream canonical sources.

## Layout

```
sml.pkg                                       smlpkg manifest (requires wav, fft, complex)
Makefile                                      MLton + Poly/ML targets
.github/workflows/ci.yml                      CI: MLton + Poly/ML 5.9.1
lib/github.com/sjqtentacles/
  sml-complex/  complex.sig complex.sml       (vendored, shared)
  sml-fft/      fft.sig fft.sml               (vendored)
  sml-wav/      wav.sig wav.sml               (vendored)
  sml-synth/
    synth.sig  SYNTH signature
    synth.sml  Synth implementation
    sources.mlb  vendored deps, then own sources
    synth.mlb    public basis
assets/
  demo.wav       rendered melody + chord (byte-identical across compilers)
examples/
  demo.sml       wavetable instrument + melody/chord + WAV export
test/
  harness.sml    shared assertion harness
  test.sml       sine-reduction, voice, mixdown & WAV vectors (39 checks)
  entry.sml / main.sml
tools/polybuild  Poly/ML build wrapper
```

## Tests

39 deterministic checks: wavetable interpolation (hand vectors); a single unit
additive partial, FM with index 0, empty FM, and a single-harmonic wavetable all
reducing to `Wav.sine`; a two-partial additive matching a manual harmonic mix;
note length = `floor (dur*rate)` (whole-sample durations not cut short by
rounding), partials above half the sample rate left out, wavetable harmonic limits, ADSR shaping, and velocity scaling; mixdown of
non-overlapping notes equalling their concatenation and overlapping notes
peak-limiting to `[~1, 1]`; and a 16-bit WAV asset checked structurally (RIFF/
WAVE markers, byte length) plus a **fixed byte checksum** that both compilers
must reproduce, proving byte-identical encoding. `make all-tests` verifies
identical output under both compilers.

## License

MIT. See [LICENSE](LICENSE).
