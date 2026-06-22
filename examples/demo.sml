(* demo.sml - build a wavetable instrument, render a short deterministic
   melody + closing chord, write a 16-bit WAV asset to assets/demo.wav, and
   print a stable textual summary. Deterministic: identical output and an
   identical .wav under both MLton and Poly/ML. *)

structure WT = Synth.Wavetable

fun fmtReal n r =
  let
    val s = Real.fmt (StringCvt.FIX (SOME n)) r
    val s = if String.isPrefix "~" s then "-" ^ String.extract (s, 1, NONE) else s
    val isZero = CharVector.all (fn c => c = #"0" orelse c = #"." orelse c = #"-") s
  in
    if isZero andalso String.isPrefix "-" s then String.extract (s, 1, NONE) else s
  end

val rate = 16000

(* a mellow wavetable: fundamental + a few decaying harmonics *)
val table = WT.fromHarmonics { size = 2048, amps = [1.0, 0.5, 0.25, 0.125] }

val adsr = { attack = 0.01, decay = 0.02, sustain = 0.7, release = 0.03 }
val voice = { osc = WT.render table, adsr = adsr, gain = 0.5 }

(* a short melody (A4, C#5, E5, A5) then a closing A-major triad *)
val melody =
  [ { startSec = 0.00, durSec = 0.12, freq = 440.00, velocity = 1.0 },
    { startSec = 0.12, durSec = 0.12, freq = 554.37, velocity = 0.9 },
    { startSec = 0.24, durSec = 0.12, freq = 659.25, velocity = 0.9 },
    { startSec = 0.36, durSec = 0.12, freq = 880.00, velocity = 1.0 },
    (* closing chord, overlapping *)
    { startSec = 0.50, durSec = 0.30, freq = 440.00, velocity = 0.8 },
    { startSec = 0.50, durSec = 0.30, freq = 554.37, velocity = 0.8 },
    { startSec = 0.50, durSec = 0.30, freq = 659.25, velocity = 0.8 } ]

val buf = Synth.mixdown voice rate melody
val wav = Synth.toWav { rate = rate } buf

val () =
  let val s = BinIO.openOut "assets/demo.wav"
  in BinIO.output (s, wav); BinIO.closeOut s end

fun byteSum v = Word8Vector.foldl (fn (b, acc) => (acc + Word8.toInt b) mod 65536) 0 v

val () = print "sml-synth demo: wavetable instrument, melody + closing chord\n"
val () = print ("  sample rate   = " ^ Int.toString rate ^ " Hz\n")
val () = print ("  channels      = 1 (mono, 16-bit PCM)\n")
val () = print ("  #samples      = " ^ Int.toString (Array.length buf) ^ "\n")
val () = print ("  peak amplitude= " ^ fmtReal 6 (Wav.peak buf) ^ "\n")
val () = print ("  rms level     = " ^ fmtReal 6 (Wav.rms buf) ^ "\n")
val () = print ("  wav byte size = " ^ Int.toString (Word8Vector.length wav) ^ "\n")
val () = print ("  first 12 PCM bytes = ["
  ^ String.concatWith ", "
      (List.tabulate (12, fn i =>
         Int.toString (Word8.toInt (Word8Vector.sub (wav, 44 + i))))) ^ "]\n")
val () = print ("  byte checksum (sum mod 65536) = "
  ^ Int.toString (byteSum wav) ^ "\n")
val () = print "  wrote assets/demo.wav\n"
