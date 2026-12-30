(* Tests for sml-synth. Reference identities: a single unit additive partial,
   FM with index 0, and a single-harmonic wavetable all reduce to a pure sine
   (Wav.sine); a note has the expected length; mixdown of non-overlapping notes
   equals their concatenation. Reals are compared with an epsilon, and the WAV
   asset is checked structurally + by a deterministic byte checksum (identical
   across both compilers, which proves byte-identical encoding). *)

structure Tests =
struct
  open Harness

  fun approx e (a, b) = Real.abs (a - b) <= e
  fun arrEq e (a, b) =
    Array.length a = Array.length b
    andalso List.all (fn i => approx e (Array.sub (a, i), Array.sub (b, i)))
                     (List.tabulate (Array.length a, fn i => i))

  val rate = 16000

  fun tag (v, off) =
    String.implode (List.tabulate (4, fn i =>
      Char.chr (Word8.toInt (Word8Vector.sub (v, off + i)))))

  fun byteSum v =
    Word8Vector.foldl (fn (b, acc) => (acc + Word8.toInt b) mod 65536) 0 v

  fun runAll () =
    let
      (* ------------- wavetable basics (hand vectors) ------------- *)
      val () = section "Wavetable: sample interpolation"
      val ramp = Synth.Wavetable.fromArray (Array.fromList [0.0, 1.0, 2.0, 3.0])
      val () = checkInt "size" (4, Synth.Wavetable.size ramp)
      val () = check "phase 0.0 -> 0" (approx 1e~12 (0.0, Synth.Wavetable.sample ramp 0.0))
      val () = check "phase 0.25 -> 1" (approx 1e~12 (1.0, Synth.Wavetable.sample ramp 0.25))
      val () = check "phase 0.125 -> 0.5 (lerp)" (approx 1e~12 (0.5, Synth.Wavetable.sample ramp 0.125))
      val () = check "phase wraps (1.25 == 0.25)" (approx 1e~12 (1.0, Synth.Wavetable.sample ramp 1.25))

      (* ------------- reductions to a pure sine ------------- *)
      val sref = Wav.sine { freq = 440.0, dur = 0.02, rate = rate }

      val () = section "Additive: single unit partial == sine"
      val add1 = Synth.additive { freq = 440.0, dur = 0.02, rate = rate,
                                  partials = [{ amp = 1.0, phase = 0.0 }] }
      val () = check "additive [1] == Wav.sine" (arrEq 1e~12 (sref, add1))

      val () = section "Additive: two partials == sine(f) + 0.5 sine(2f)"
      val add2 = Synth.additive { freq = 440.0, dur = 0.02, rate = rate,
                                  partials = [{ amp = 1.0, phase = 0.0 },
                                              { amp = 0.5, phase = 0.0 }] }
      val manual = Wav.mix [ Wav.sine { freq = 440.0, dur = 0.02, rate = rate },
                             Wav.gain 0.5 (Wav.sine { freq = 880.0, dur = 0.02, rate = rate }) ]
      val () = check "additive 2-partial == manual mix" (arrEq 1e~9 (manual, add2))

      val () = section "FM: index 0 == carrier sine"
      val fm0 = Synth.fm2 { freq = 440.0, dur = 0.02, rate = rate, ratio = 2.0, index = 0.0 }
      val () = check "fm2 index 0 == Wav.sine" (arrEq 1e~12 (sref, fm0))
      val fmEmpty = Synth.fmN { freq = 440.0, dur = 0.02, rate = rate, ops = [] }
      val () = check "fmN [] == Wav.sine" (arrEq 1e~12 (sref, fmEmpty))
      val () = check "fm2 index>0 differs from sine"
                 (not (arrEq 1e~6 (sref,
                    Synth.fm2 { freq = 440.0, dur = 0.02, rate = rate, ratio = 2.0, index = 3.0 })))

      val () = section "Wavetable: single-harmonic table ~ sine"
      val wt = Synth.Wavetable.fromHarmonics { size = 4096, amps = [1.0] }
      val wtsig = Synth.Wavetable.render wt { freq = 440.0, dur = 0.02, rate = rate }
      val () = check "wavetable render ~ sine (1e~4)" (arrEq 1e~4 (sref, wtsig))

      (* ------------- voice / note ------------- *)
      val () = section "Voice / note"
      val flatAdsr = { attack = 0.0, decay = 0.0, sustain = 1.0, release = 0.0 }
      val v = { osc = Synth.sineOsc, adsr = flatAdsr, gain = 1.0 }
      val nb = Synth.note v rate { freq = 440.0, dur = 0.03, velocity = 1.0 }
      val () = checkInt "note length = floor(dur*rate)" (480, Array.length nb)
      val () = check "flat-ADSR unit note == sine" (arrEq 1e~12 (Wav.sine { freq = 440.0, dur = 0.03, rate = rate }, nb))
      val nbHalf = Synth.note v rate { freq = 440.0, dur = 0.03, velocity = 0.5 }
      val () = check "velocity 0.5 scales note by 0.5" (arrEq 1e~12 (Wav.gain 0.5 nb, nbHalf))

      val () = section "Voice / note with real ADSR"
      val env = { attack = 0.005, decay = 0.005, sustain = 0.6, release = 0.01 }
      val v2 = { osc = Synth.sineOsc, adsr = env, gain = 0.8 }
      val nb2 = Synth.note v2 8000 { freq = 220.0, dur = 0.05, velocity = 1.0 }
      val () = checkInt "ADSR note length" (400, Array.length nb2)
      val () = check "ADSR note starts near silence (attack)" (approx 1e~9 (0.0, Array.sub (nb2, 0)))

      (* ------------- mixdown ------------- *)
      val () = section "Mixdown: non-overlapping == concatenation"
      val d = 0.02
      val r2 = 8000
      val n0 = Synth.note v r2 { freq = 330.0, dur = d, velocity = 1.0 }
      val n1 = Synth.note v r2 { freq = 440.0, dur = d, velocity = 1.0 }
      val concat = Array.tabulate (Array.length n0 + Array.length n1,
                     fn i => if i < Array.length n0 then Array.sub (n0, i)
                             else Array.sub (n1, i - Array.length n0))
      val mixed = Synth.mixdown v r2
                    [ { startSec = 0.0, durSec = d, freq = 330.0, velocity = 1.0 },
                      { startSec = d,   durSec = d, freq = 440.0, velocity = 1.0 } ]
      val () = checkInt "mixdown length" (Array.length n0 + Array.length n1, Array.length mixed)
      val () = check "mixdown == concatenation" (arrEq 1e~12 (concat, mixed))

      val () = section "Mixdown: overlapping sums then peak-limits"
      val ov = Synth.mixdown v r2
                 [ { startSec = 0.0, durSec = d, freq = 330.0, velocity = 1.0 },
                   { startSec = 0.0, durSec = d, freq = 440.0, velocity = 1.0 } ]
      val () = check "overlap peak within [~1,1]" (Wav.peak ov <= 1.0 + 1e~9)

      (* ------------- WAV asset ------------- *)
      val () = section "toWav: 16-bit PCM WAVE"
      val tone = Synth.note v 8000 { freq = 440.0, dur = 0.01, velocity = 0.9 }
      val wav = Synth.toWav { rate = 8000 } tone
      val nsamp = Array.length tone
      val () = checkInt "byte length = 44 + 2*n" (44 + 2 * nsamp, Word8Vector.length wav)
      val () = checkString "RIFF marker" ("RIFF", tag (wav, 0))
      val () = checkString "WAVE marker" ("WAVE", tag (wav, 8))
      val () = checkInt "fixed byte checksum (cross-compiler invariant)" (19773, byteSum wav)
      val () = check "decode round-trips samples"
                 (let val { samples, ... } = Wav.decode wav
                  in arrEq 1.0e~3 (tone, samples) end)

      (* ------------- aliasing ------------- *)
      val () = section "Additive: partials at or above rate/2 are left out"
      fun silent a = Array.all (fn x => Real.== (x, 0.0)) a
      val unit = { amp = 1.0, phase = 0.0 }
      val none = { amp = 0.0, phase = 0.0 }
      fun add (freq, partials) =
        Synth.additive { freq = freq, dur = 0.0005, rate = rate, partials = partials }
      val () = check "12 kHz partial at 16 kHz" (silent (add (6000.0, [none, unit])))
      val () = check "partial exactly at rate/2"
                 (silent (add (4000.0, [none, { amp = 1.0, phase = 1.0 }])))
      val () = check "partial just below rate/2 is kept" (not (silent (add (3999.0, [none, unit]))))
      val () = check "lower partials are unaffected"
                 (arrEq 1e~12 (add (6000.0, [unit]), add (6000.0, [unit, unit, unit])))

      (* ------------- lengths ------------- *)
      val () = section "Lengths: whole-sample durations are not cut short"
      fun len (r, dur) =
        Array.length (Synth.note v r { freq = 440.0, dur = dur, velocity = 1.0 })
      val () = checkInt "0.7 s at 44100" (30870, len (44100, 0.7))
      val () = checkInt "2.01 s at 8000" (16080, len (8000, 2.01))
      val () = checkInt "partial samples are still dropped" (7, len (8000, 0.00099))
      val () = checkInt "negative duration is empty" (0, len (8000, ~1.0))
      val () = checkInt "mixdown offset 2.01 s at 8000" (16160,
                 Array.length (Synth.mixdown v 8000
                   [{ startSec = 2.01, durSec = 0.01, freq = 440.0, velocity = 1.0 }]))

      (* ------------- wavetable input ------------- *)
      val () = section "Wavetable: harmonic limit and copying"
      fun rejects (size, amps) =
        (ignore (Synth.Wavetable.fromHarmonics { size = size, amps = amps }); false)
        handle Domain => true | _ => false
      val () = check "harmonic 3 in a 4-sample table" (rejects (4, [0.0, 0.0, 1.0]))
      val () = check "harmonic 2 in a 4-sample table" (rejects (4, [0.0, 1.0]))
      val () = check "harmonic 1 in a 4-sample table is fine" (not (rejects (4, [1.0])))
      val () = check "harmonic 2 in a 5-sample table is fine" (not (rejects (5, [0.0, 1.0])))
      val () = check "zero amplitudes past the limit are fine" (not (rejects (4, [1.0, 0.0, 0.0])))
      val source = Array.fromList [0.0, 1.0, 2.0, 3.0]
      val copied = Synth.Wavetable.fromArray source
      val () = Array.update (source, 0, 9.0)
      val () = check "fromArray copies its argument"
                 (approx 1e~12 (0.0, Synth.Wavetable.sample copied 0.0))
    in
      Harness.run ()
    end

  val run = runAll
end
