(* synth.sml

   Implementation of SYNTH, sealed behind the signature. Built on the vendored
   `Wav` (and transitively `Fft`/`Complex`) structures. Pure and
   deterministic. *)

structure Synth :> SYNTH =
struct
  val pi = Math.pi

  type oscillator = { freq : real, dur : real, rate : int } -> real array

  (* Whole samples in a time span. The product can land just under a whole
     number (0.7 * 44100.0 < 30870.0), so a millionth of a sample is added
     before flooring. *)
  fun nSamples (dur, rate) = Int.max (0, Real.floor (dur * real rate + 1E~6))

  (* ------------------------------------------------------------------ *)
  (* wavetable                                                          *)
  (* ------------------------------------------------------------------ *)

  structure Wavetable =
  struct
    type t = real array

    fun fromArray a =
      if Array.length a = 0 then raise Domain
      else Array.tabulate (Array.length a, fn i => Array.sub (a, i))

    (* does amps have a nonzero entry for a harmonic h with 2h >= size? *)
    fun tooHigh (size, amps) =
      let
        fun go ([], _) = false
          | go (a :: rest, h) =
              (h >= size - h andalso not (Real.== (a, 0.0))) orelse go (rest, h + 1)
      in go (amps, 1) end

    fun fromHarmonics { size, amps } =
      if size <= 0 orelse tooHigh (size, amps) then raise Domain
      else
        let
          fun valueAt i =
            let
              fun loop ([], _, acc) = acc
                | loop (a :: rest, k, acc) =
                    loop (rest, k + 1,
                          acc + a * Math.sin (2.0 * pi * real (k + 1) * real i / real size))
            in
              loop (amps, 0, 0.0)
            end
        in
          Array.tabulate (size, valueAt)
        end

    fun size t = Array.length t

    fun sample t phase =
      let
        val n = Array.length t
        val p = phase - Real.realFloor phase     (* wrap into [0,1) *)
        val x = p * real n
        val i0 = Real.floor x
        val frac = x - real i0
        val a0 = Array.sub (t, i0 mod n)
        val a1 = Array.sub (t, (i0 + 1) mod n)
      in
        a0 + (a1 - a0) * frac
      end

    fun render t { freq, dur, rate } =
      let val n = nSamples (dur, rate)
      in Array.tabulate (n, fn j => sample t (freq * real j / real rate)) end
  end

  (* ------------------------------------------------------------------ *)
  (* basic oscillators                                                  *)
  (* ------------------------------------------------------------------ *)

  fun sineOsc { freq, dur, rate } =
    Array.tabulate
      (nSamples (dur, rate),
       fn j => Math.sin (2.0 * pi * freq * real j / real rate))

  (* ------------------------------------------------------------------ *)
  (* additive synthesis                                                 *)
  (* ------------------------------------------------------------------ *)

  fun additive { freq, dur, rate, partials } =
    let
      val n = nSamples (dur, rate)
      (* partials at or above half the sample rate would alias: leave them out *)
      fun audible k = Real.abs freq * real (k + 1) < real rate / 2.0
      fun valueAt j =
        let
          fun loop ([], _, acc) = acc
            | loop ({ amp, phase } :: rest, k, acc) =
                if not (audible k) then acc    (* and so are all the later ones *)
                else
                  loop (rest, k + 1,
                        acc + amp * Math.sin
                                (2.0 * pi * freq * real (k + 1) * real j / real rate + phase))
        in
          loop (partials, 0, 0.0)
        end
    in
      Array.tabulate (n, valueAt)
    end

  fun additiveOsc partials { freq, dur, rate } =
    additive { freq = freq, dur = dur, rate = rate, partials = partials }

  (* ------------------------------------------------------------------ *)
  (* FM synthesis                                                       *)
  (* ------------------------------------------------------------------ *)

  fun fmN { freq, dur, rate, ops } =
    let
      val n = nSamples (dur, rate)
      fun valueAt j =
        let
          val t = real j / real rate
          val modulation =
            List.foldl
              (fn ({ ratio, index }, acc) =>
                 acc + index * Math.sin (2.0 * pi * freq * ratio * t))
              0.0 ops
        in
          Math.sin (2.0 * pi * freq * t + modulation)
        end
    in
      Array.tabulate (n, valueAt)
    end

  fun fm2 { freq, dur, rate, ratio, index } =
    fmN { freq = freq, dur = dur, rate = rate, ops = [{ ratio = ratio, index = index }] }

  fun fmOsc ops { freq, dur, rate } =
    fmN { freq = freq, dur = dur, rate = rate, ops = ops }

  (* ------------------------------------------------------------------ *)
  (* voice / note                                                       *)
  (* ------------------------------------------------------------------ *)

  type voice = { osc : oscillator, adsr : Wav.Adsr.t, gain : real }

  fun note ({ osc, adsr, gain } : voice) rate { freq, dur, velocity } =
    let
      val raw = osc { freq = freq, dur = dur, rate = rate }
      val shaped = Wav.Adsr.apply adsr rate raw
    in
      Wav.gain (gain * velocity) shaped
    end

  (* ------------------------------------------------------------------ *)
  (* polyphony / mixdown                                                *)
  (* ------------------------------------------------------------------ *)

  type event = { startSec : real, durSec : real, freq : real, velocity : real }

  fun mixdown (v : voice) rate (events : event list) =
    let
      val rendered =
        List.map
          (fn { startSec, durSec, freq, velocity } =>
             let
               val buf = note v rate { freq = freq, dur = durSec, velocity = velocity }
               val off = nSamples (startSec, rate)
             in
               (off, buf)
             end)
          events
      val total =
        List.foldl (fn ((off, buf), m) => Int.max (m, off + Array.length buf)) 0 rendered
      val acc = Array.array (total, 0.0)
      fun place (off, buf) =
        let
          fun loop j =
            if j >= Array.length buf then ()
            else
              (Array.update (acc, off + j, Array.sub (acc, off + j) + Array.sub (buf, j));
               loop (j + 1))
        in
          loop 0
        end
      val () = List.app place rendered
      val pk = Wav.peak acc
    in
      if pk > 1.0 then Wav.normalize 1.0 acc else acc
    end

  (* ------------------------------------------------------------------ *)
  (* WAV asset                                                          *)
  (* ------------------------------------------------------------------ *)

  fun toWav { rate } samples =
    Wav.encode { rate = rate, channels = 1, samples = samples }
end
