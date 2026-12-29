(* synth.sig

   A higher-level music-synthesis engine in pure Standard ML, built on the
   vendored `sml-wav` library (which itself vendors `sml-fft` and
   `sml-complex`). Where `Wav` offers primitive oscillators and an ADSR
   envelope, `Synth` adds wavetable oscillators, additive and FM synthesis, a
   voice/instrument abstraction, polyphonic mixdown of timed note events, and
   WAV asset export.

   Everything is pure and deterministic: no FFI, threads, clock or randomness.
   Samples are `real` in [~1.0, 1.0]; the only transcendentals are
   `Math.sin`/`Math.cos` (both compilers defer to the same `libm`), and WAV
   quantization uses `Wav.encode`'s `floor (x + 0.5)` discipline, so rendered
   audio and encoded bytes are byte-identical under MLton and Poly/ML. *)

signature SYNTH =
sig
  (* A sample generator: given a frequency (Hz), duration (s) and sample rate
     (Hz), produce `floor (dur * rate)` mono samples. Here and below a product
     within a millionth of a sample under a whole number counts as that whole
     number, so 0.7 s at 44100 Hz is 30870 samples. *)
  type oscillator = { freq : real, dur : real, rate : int } -> real array

  (* ---- Wavetable oscillators ---- *)
  structure Wavetable :
  sig
    type t

    (* Build a one-cycle table of `size` samples whose harmonic content is the
       given amplitude list: partial k (0-based) is a sine of frequency
       (k+1)/size cycles per sample with amplitude `List.nth (amps, k)`.
       `[1.0]` yields a single-cycle sine. Raises `Domain` if `size <= 0`, or
       if a harmonic the table cannot hold (2 * (k+1) >= size) has a nonzero
       amplitude. *)
    val fromHarmonics : { size : int, amps : real list } -> t

    (* Copy an existing one-cycle table (must be non-empty, else `Domain`). *)
    val fromArray : real array -> t

    val size : t -> int

    (* Read the table at a normalized phase (cycles, wrapped into [0,1)) using
       linear interpolation between adjacent table entries. *)
    val sample : t -> real -> real

    (* Render the table at a frequency with linear interpolation. *)
    val render : t -> oscillator
  end

  (* A pure sine oscillator (sample 0 = 0.0): the samples of `Wav.sine`, with
     the length rule above. *)
  val sineOsc : oscillator

  (* ---- Additive synthesis ----

     Sum of harmonic partials: partial k (0-based) has frequency
     `freq * (k+1)`, amplitude `amp` and a phase offset `phase` (radians):

         y[n] = sum_k amp_k * sin (2*pi*freq*(k+1)*n/rate + phase_k).

     Partials at or above half the sample rate (`freq * (k+1) >= rate / 2`)
     cannot be represented and are left out. Amplitudes are absolute (no
     normalization), so a single unit partial below that limit is exactly a
     sine. *)
  val additive : { freq : real, dur : real, rate : int,
                   partials : { amp : real, phase : real } list } -> real array
  val additiveOsc : { amp : real, phase : real } list -> oscillator

  (* ---- FM synthesis ----

     `fm2` is the classic 2-operator pair: a carrier at `freq` phase-modulated
     by one operator at `freq*ratio` with modulation index `index`:

         y[n] = sin (2*pi*freq*n/rate + index * sin (2*pi*freq*ratio*n/rate)).

     With `index = 0.0` this is exactly the carrier sine. `fmN` sums several
     modulators into the carrier phase. *)
  val fm2 : { freq : real, dur : real, rate : int,
              ratio : real, index : real } -> real array
  val fmN : { freq : real, dur : real, rate : int,
              ops : { ratio : real, index : real } list } -> real array
  val fmOsc : { ratio : real, index : real } list -> oscillator

  (* ---- Voice / instrument model ----

     A `voice` couples an oscillator with an ADSR envelope (reusing
     `Wav.Adsr`) and a constant linear gain. *)
  type voice = { osc : oscillator, adsr : Wav.Adsr.t, gain : real }

  (* Render one note of a voice at `rate`: the oscillator over `dur` seconds,
     shaped by the ADSR envelope for that length, scaled by `gain * velocity`.
     Output length = floor (dur * rate). *)
  val note : voice -> int -> { freq : real, dur : real, velocity : real }
                          -> real array

  (* ---- Polyphony / mixdown ---- *)
  type event = { startSec : real, durSec : real, freq : real, velocity : real }

  (* Render a list of timed note events for one voice into a single mono buffer
     at `rate`: each event is rendered with `note` and summed at sample offset
     `floor (startSec * rate)`. The sum is peak-limited (normalized to 1.0)
     only if it would otherwise exceed [~1, 1]; in-range sums are left exactly
     as summed. Buffer length spans the last event's end. *)
  val mixdown : voice -> int -> event list -> real array

  (* ---- WAV asset export ---- *)

  (* Encode mono samples as a 16-bit PCM WAVE blob via `Wav.encode`. *)
  val toWav : { rate : int } -> real array -> Word8Vector.vector
end
