// -A Foundation :: make.audio
//
// Sound synthesis and WAV files. Samples are doubles in the range -1.0 .. 1.0,
// so every operation is ordinary arithmetic and nothing needs an audio device to
// be tested: buffers can be rendered, mixed, measured and written to disk.
//
//     import make.audio
//     block main(1) {
//         setc track = make.audio.buffer(2.0, 44100)
//         setc env = make.audio.envelope(0.01, 0.1, 0.6, 0.3)
//         make.audio.tone(track, 440.0, 0.0, 1.0, 0.5, make.audio.Wave.sine, env)
//         make.audio.tone(track, 660.0, 1.0, 1.0, 0.5, make.audio.Wave.sine, env)
//         set ok = make.audio.save_wav(track, "beep.wav")
//     }

module make.audio

import make.collections
import make.file
import make.math
import make.string
import make.system

/// A mono sample buffer.
pub struct Buffer {
    rate: int
    samples: [double]
}

pub enum Wave {
    sine
    square
    triangle
    saw
    noise
}

/// Attack / decay / sustain / release, all in seconds except `sustain` (a level).
pub struct Envelope {
    attack: double
    decay: double
    sustain: double
    release: double
}

reuse new_double_list() -> [double] { return make.collections.double_list() }

pub reuse rate_of(b: Buffer) -> int { return b.rate }

pub reuse samples_of(b: Buffer) -> [double] { return b.samples }

pub reuse sample_count(b: Buffer) -> int { return b.samples.length }

pub reuse seconds_of(b: Buffer) -> double {
    when b.rate <= 0 { return 0.0 }
    return @to_double(b.samples.length) / @to_double(b.rate)
}

/// A silent buffer of `seconds` at `rate` samples per second.
pub reuse buffer(seconds: double, rate: int) -> Buffer {
    setc safe_rate = rate
    when safe_rate < 1000 { safe_rate = 44100 }
    setc count = @to_int(seconds * @to_double(safe_rate))
    when count < 0 { count = 0 }
    setc samples = new_double_list()
    setc i = 0
    loop {
        while i < count {
            insert samples = 0.0
            i = i + 1
        }
    }
    return Buffer { rate = safe_rate, samples = samples }
}

pub reuse describe(b: Buffer) -> string {
    setc out = @str_concat(@str_from_int(b.samples.length), " samples at ")
    out = @str_concat(out, @str_from_int(b.rate))
    out = @str_concat(out, " Hz, ")
    out = @str_concat(out, make.string.from_double_fixed(seconds_of(b), 3))
    out = @str_concat(out, " s")
    return out
}

// ------------------------------------------------------------------ envelopes

pub reuse envelope(attack: double, decay: double, sustain: double, release: double) -> Envelope {
    setc level = sustain
    when level < 0.0 { level = 0.0 }
    when level > 1.0 { level = 1.0 }
    return Envelope { attack = attack, decay = decay, sustain = level, release = release }
}

/// A short percussive envelope.
pub reuse pluck() -> Envelope { return envelope(0.005, 0.15, 0.0, 0.1) }

/// A flat envelope: full level, no ramps.
pub reuse flat() -> Envelope { return envelope(0.0, 0.0, 1.0, 0.0) }

/// The envelope level `t` seconds into a note that lasts `duration` seconds.
pub reuse envelope_at(env: Envelope, t: double, duration: double) -> double {
    when t < 0.0 { return 0.0 }
    when t > duration { return 0.0 }
    setc attack = env.attack
    when attack < 0.0 { attack = 0.0 }
    setc decay = env.decay
    when decay < 0.0 { decay = 0.0 }
    setc release = env.release
    when release < 0.0 { release = 0.0 }
    setc release_start = duration - release
    when release_start < 0.0 { release_start = 0.0 }
    // Release first: it wins over the attack on very short notes.
    when release > 0.0 {
        when t > release_start {
            setc span = duration - release_start
            when span <= 0.0 { return 0.0 }
            setc remaining = (duration - t) / span
            when remaining < 0.0 { remaining = 0.0 }
            return env.sustain * remaining
        }
    }
    when attack > 0.0 {
        when t < attack { return t / attack }
    }
    when decay > 0.0 {
        setc after = t - attack
        when after < decay {
            setc span = decay
            setc shape = 1.0 - after / span
            return env.sustain + (1.0 - env.sustain) * shape
        }
    }
    return env.sustain
}

// ----------------------------------------------------------------- waveforms

/// One cycle of `wave` at phase `phase` (0.0 .. 1.0).
pub reuse wave_at(wave: Wave, phase: double) -> double {
    setc p = phase
    loop {
        while p >= 1.0 { p = p - 1.0 }
    }
    loop {
        while p < 0.0 { p = p + 1.0 }
    }
    when wave == Wave.sine { return @sin(p * 6.283185307179586) }
    when wave == Wave.square {
        when p < 0.5 { return 1.0 }
        return -1.0
    }
    when wave == Wave.triangle {
        when p < 0.25 { return p * 4.0 }
        when p < 0.75 { return 2.0 - p * 4.0 }
        return p * 4.0 - 4.0
    }
    when wave == Wave.saw { return p * 2.0 - 1.0 }
    return 0.0
}

/// Deterministic pseudo-noise in -1.0 .. 1.0 (a 32-bit LCG).
reuse noise_at(state: int) -> double {
    setc next = state * 1103515245 + 12345
    when next < 0 { next = next + 2147483647 }
    setc masked = next % 65536
    return @to_double(masked) / 32768.0 - 1.0
}

// --------------------------------------------------------------------- notes

/// Equal-tempered frequency of a MIDI note number (69 = A4 = 440 Hz).
pub reuse frequency(midi: int) -> double {
    return 440.0 * @pow(2.0, @to_double(midi - 69) / 12.0)
}

/// MIDI number for a name such as "A4", "C#3" or "Bb5".
pub reuse parse_note(text: string) -> int {
    setc source = make.string.trim(text)
    when source.length < 2 { return -1 }
    setc letter = @str_byte(source, 0)
    setc base = -1
    when letter == 67 { base = 0 }
    when letter == 68 { base = 2 }
    when letter == 69 { base = 4 }
    when letter == 70 { base = 5 }
    when letter == 71 { base = 7 }
    when letter == 65 { base = 9 }
    when letter == 66 { base = 11 }
    when base < 0 {
        setc parsed = make.string.parse_int(source)
        when parsed.ok { return parsed.value }
        return -1
    }
    setc position = 1
    setc accidental = 0
    loop {
        while position < source.length {
            setc code = @str_byte(source, position)
            when code == 35 { accidental = accidental + 1 }
            when code == 98 { accidental = accidental - 1 }
            position = position + 1
        }
    }
    setc digit_start = 1
    setc first_after = @str_byte(source, 1)
    when first_after == 35 { digit_start = 2 }
    when first_after == 98 { digit_start = 2 }
    setc octave_text = @str_slice(source, digit_start, source.length - digit_start)
    setc octave = make.string.parse_int(octave_text)
    when octave.ok == off { return -1 }
    return (octave.value + 1) * 12 + base + accidental
}

/// Note names for MIDI numbers, e.g. `note_name(69)` is "A4".
pub reuse note_name(midi: int) -> string {
    setc names = make.string.split("C|C#|D|D#|E|F|F#|G|G#|A|A#|B", "|")
    setc number = midi
    when number < 0 { number = 0 }
    when number > 127 { number = 127 }
    setc step = number % 12
    setc octave = number / 12 - 1
    return @str_concat(names[step + 1], @str_from_int(octave))
}

/// A `|`-separated melody such as "C4:0.25|E4:0.25|G4:0.5" rendered in order.
pub reuse melody(b: Buffer, notes: string, start: double, amplitude: double, wave: Wave, env: Envelope) {
    setc entries = make.string.split(notes, "|")
    setc time = start
    setc e = 1
    loop {
        while e <= entries.length {
            setc parts = make.string.split(entries[e], ":")
            setc midi = parse_note(parts[1])
            setc length = 0.25
            when parts.length > 1 {
                setc parsed = make.string.parse_double(parts[2])
                when parsed.ok { length = parsed.value }
            }
            when midi >= 0 { tone(b, frequency(midi), time, length, amplitude, wave, env) }
            time = time + length
            e = e + 1
        }
    }
}

// ------------------------------------------------------------------ rendering

/// Mix `duration` seconds of `freq` into the buffer at `start`.
pub reuse tone(b: Buffer, freq: double, start: double, duration: double, amplitude: double, wave: Wave, env: Envelope) {
    when b.rate <= 0 { return 0 }
    setc samples = b.samples
    setc total = samples.length
    setc first = @to_int(start * @to_double(b.rate))
    setc count = @to_int(duration * @to_double(b.rate))
    when count <= 0 { return 0 }
    setc i = 0
    loop {
        while i < count {
            setc index = first + i + 1
            when index >= 1 {
                when index <= total {
                    setc t = @to_double(i) / @to_double(b.rate)
                    setc phase = freq * t
                    setc value = wave_at(wave, phase)
                    when wave == Wave.noise { value = noise_at(i + 7919) }
                    setc level = envelope_at(env, t, duration)
                    samples[index] = samples[index] + value * level * amplitude
                }
            }
            i = i + 1
        }
    }
    return 1
}

/// Mix a chord: MIDI numbers separated by `|`, starting together.
pub reuse chord(b: Buffer, notes: string, start: double, duration: double, amplitude: double, wave: Wave, env: Envelope) {
    setc entries = make.string.split(notes, "|")
    setc e = 1
    loop {
        while e <= entries.length {
            setc midi = parse_note(entries[e])
            when midi >= 0 { tone(b, frequency(midi), start, duration, amplitude, wave, env) }
            e = e + 1
        }
    }
}

/// Mix `other` into `b`, starting at `offset` seconds.
pub reuse mix(b: Buffer, other: Buffer, offset: double) {
    setc samples = b.samples
    setc other_samples = other.samples
    setc first = @to_int(offset * @to_double(b.rate))
    setc i = 1
    loop {
        while i <= other_samples.length {
            setc index = first + i
            when index >= 1 {
                when index <= samples.length {
                    samples[index] = samples[index] + other_samples[i]
                }
            }
            i = i + 1
        }
    }
}

pub reuse scale_volume(b: Buffer, factor: double) {
    setc samples = b.samples
    setc i = 1
    loop {
        while i <= samples.length {
            samples[i] = samples[i] * factor
            i = i + 1
        }
    }
}

/// Hard-clip every sample into -1.0 .. 1.0.
pub reuse clip(b: Buffer) {
    setc samples = b.samples
    setc i = 1
    loop {
        while i <= samples.length {
            setc value = samples[i]
            when value > 1.0 { value = 1.0 }
            when value < -1.0 { value = -1.0 }
            samples[i] = value
            i = i + 1
        }
    }
}

/// Scale so the loudest sample sits at `target` (0 .. 1).
pub reuse normalize(b: Buffer, target: double) {
    setc peak_value = peak(b)
    when peak_value <= 0.0 { return 0 }
    setc gain = target / peak_value
    scale_volume(b, gain)
    return 1
}

pub reuse fade(b: Buffer, fade_in: double, fade_out: double) {
    setc samples = b.samples
    setc total = samples.length
    setc in_samples = @to_int(fade_in * @to_double(b.rate))
    setc out_samples = @to_int(fade_out * @to_double(b.rate))
    setc i = 1
    loop {
        while i <= total {
            setc gain = 1.0
            when in_samples > 0 {
                when i <= in_samples {
                    gain = @to_double(i) / @to_double(in_samples)
                }
            }
            when out_samples > 0 {
                setc remaining = total - i
                when remaining < out_samples {
                    setc ramp = @to_double(remaining) / @to_double(out_samples)
                    when ramp < gain { gain = ramp }
                }
            }
            samples[i] = samples[i] * gain
            i = i + 1
        }
    }
}

// -------------------------------------------------------------------- effects

/// One-pole low-pass filter; `cutoff` is in Hz.
pub reuse lowpass(b: Buffer, cutoff: double) {
    when b.rate <= 0 { return 0 }
    setc samples = b.samples
    setc dt = 1.0 / @to_double(b.rate)
    setc rc = 1.0 / (6.283185307179586 * cutoff)
    setc alpha = dt / (rc + dt)
    setc previous = 0.0
    setc i = 1
    loop {
        while i <= samples.length {
            previous = previous + alpha * (samples[i] - previous)
            samples[i] = previous
            i = i + 1
        }
    }
    return 1
}

/// One-pole high-pass filter; `cutoff` is in Hz.
pub reuse highpass(b: Buffer, cutoff: double) {
    when b.rate <= 0 { return 0 }
    setc samples = b.samples
    setc dt = 1.0 / @to_double(b.rate)
    setc rc = 1.0 / (6.283185307179586 * cutoff)
    setc alpha = rc / (rc + dt)
    setc previous_in = 0.0
    setc previous_out = 0.0
    setc i = 1
    loop {
        while i <= samples.length {
            setc input = samples[i]
            previous_out = alpha * (previous_out + input - previous_in)
            previous_in = input
            samples[i] = previous_out
            i = i + 1
        }
    }
    return 1
}

/// Soft saturation: `drive` above 1.0 distorts more.
pub reuse distortion(b: Buffer, drive: double) {
    setc samples = b.samples
    setc i = 1
    loop {
        while i <= samples.length {
            setc value = samples[i] * drive
            samples[i] = value / (1.0 + @fabs(value))
            i = i + 1
        }
    }
}

/// A feedback echo.
pub reuse echo(b: Buffer, delay_seconds: double, feedback: double, wet: double) {
    setc samples = b.samples
    setc delay = @to_int(delay_seconds * @to_double(b.rate))
    when delay <= 0 { return 0 }
    setc i = delay + 1
    loop {
        while i <= samples.length {
            setc echo_sample = samples[i - delay] * wet
            samples[i] = samples[i] + echo_sample
            samples[i - delay] = samples[i - delay] + echo_sample * feedback
            i = i + 1
        }
    }
    return 1
}

// ------------------------------------------------------------------ measuring

pub reuse peak(b: Buffer) -> double {
    setc best = 0.0
    setc i = 1
    loop {
        while i <= b.samples.length {
            setc magnitude = @fabs(b.samples[i])
            when magnitude > best { best = magnitude }
            i = i + 1
        }
    }
    return best
}

pub reuse rms(b: Buffer) -> double {
    when b.samples.length == 0 { return 0.0 }
    setc total = 0.0
    setc i = 1
    loop {
        while i <= b.samples.length {
            total = total + b.samples[i] * b.samples[i]
            i = i + 1
        }
    }
    return @sqrt(total / @to_double(b.samples.length))
}

/// Peak level in decibels (-infinity becomes -120 dB).
pub reuse peak_db(b: Buffer) -> double {
    setc value = peak(b)
    when value <= 0.000001 { return -120.0 }
    return 20.0 * @log10(value)
}

/// Zero-crossing count, a cheap pitch hint for pure tones.
pub reuse zero_crossings(b: Buffer) -> int {
    setc count = 0
    setc i = 2
    loop {
        while i <= b.samples.length {
            setc previous = b.samples[i - 1]
            setc current = b.samples[i]
            when previous <= 0.0 {
                when current > 0.0 { count = count + 1 }
            }
            i = i + 1
        }
    }
    return count
}

/// Estimated frequency from zero crossings (accurate for simple tones).
pub reuse estimate_frequency(b: Buffer) -> double {
    setc seconds = seconds_of(b)
    when seconds <= 0.0 { return 0.0 }
    return @to_double(zero_crossings(b)) / seconds
}

// ----------------------------------------------------------------- WAV files

reuse put16(bytes: ptr<int>, offset: int, value: int) {
    setc v = value
    when v < 0 { v = v + 65536 }
    @mem_write8_at(bytes, offset, v % 256)
    @mem_write8_at(bytes, offset + 1, (v / 256) % 256)
}

reuse put32(bytes: ptr<int>, offset: int, value: int) {
    setc v = value
    when v < 0 { v = v + 4294967296 }
    @mem_write8_at(bytes, offset, v % 256)
    @mem_write8_at(bytes, offset + 1, (v / 256) % 256)
    @mem_write8_at(bytes, offset + 2, (v / 65536) % 256)
    @mem_write8_at(bytes, offset + 3, (v / 16777216) % 256)
}

reuse put_ascii(bytes: ptr<int>, offset: int, text: string) {
    setc i = 0
    loop {
        while i < text.length {
            @mem_write8_at(bytes, offset + i, @str_byte(text, i))
            i = i + 1
        }
    }
}

reuse read16(bytes: ptr<int>, offset: int) -> int {
    setc low = @mem_read8_at(bytes, offset)
    setc high = @mem_read8_at(bytes, offset + 1)
    return low + high * 256
}

reuse read32(bytes: ptr<int>, offset: int) -> int {
    setc b0 = @mem_read8_at(bytes, offset)
    setc b1 = @mem_read8_at(bytes, offset + 1)
    setc b2 = @mem_read8_at(bytes, offset + 2)
    setc b3 = @mem_read8_at(bytes, offset + 3)
    return b0 + b1 * 256 + b2 * 65536 + b3 * 16777216
}

/// Write 16-bit PCM mono. Returns `on` when the file was written.
pub reuse save_wav(b: Buffer, path: string) -> bool {
    setc count = b.samples.length
    setc bytes = 44 + count * 2
    setc memory = @alloc(bytes)
    put_ascii(memory, 0, "RIFF")
    put32(memory, 4, bytes - 8)
    put_ascii(memory, 8, "WAVE")
    put_ascii(memory, 12, "fmt ")
    put32(memory, 16, 16)
    put16(memory, 20, 1)
    put16(memory, 22, 1)
    put32(memory, 24, b.rate)
    put32(memory, 28, b.rate * 2)
    put16(memory, 32, 2)
    put16(memory, 34, 16)
    put_ascii(memory, 36, "data")
    put32(memory, 40, count * 2)
    setc i = 1
    loop {
        while i <= count {
            setc value = b.samples[i]
            when value > 1.0 { value = 1.0 }
            when value < -1.0 { value = -1.0 }
            setc scaled = @to_int(value * 32767.0)
            put16(memory, 44 + (i - 1) * 2, scaled)
            i = i + 1
        }
    }
    setc ok = make.file.write_bytes(path, memory, bytes)
    @free(memory)
    return ok
}

/// Write two buffers as 16-bit stereo (the shorter one is padded with silence).
pub reuse save_wav_stereo(left: Buffer, right: Buffer, path: string) -> bool {
    setc count = make.math.max_int(left.samples.length, right.samples.length)
    setc bytes = 44 + count * 4
    setc memory = @alloc(bytes)
    put_ascii(memory, 0, "RIFF")
    put32(memory, 4, bytes - 8)
    put_ascii(memory, 8, "WAVE")
    put_ascii(memory, 12, "fmt ")
    put32(memory, 16, 16)
    put16(memory, 20, 1)
    put16(memory, 22, 2)
    put32(memory, 24, left.rate)
    put32(memory, 28, left.rate * 4)
    put16(memory, 32, 4)
    put16(memory, 34, 16)
    put_ascii(memory, 36, "data")
    put32(memory, 40, count * 4)
    setc i = 1
    loop {
        while i <= count {
            setc l = 0.0
            setc r = 0.0
            when i <= left.samples.length { l = left.samples[i] }
            when i <= right.samples.length { r = right.samples[i] }
            when l > 1.0 { l = 1.0 }
            when l < -1.0 { l = -1.0 }
            when r > 1.0 { r = 1.0 }
            when r < -1.0 { r = -1.0 }
            put16(memory, 44 + (i - 1) * 4, @to_int(l * 32767.0))
            put16(memory, 44 + (i - 1) * 4 + 2, @to_int(r * 32767.0))
            i = i + 1
        }
    }
    setc ok = make.file.write_bytes(path, memory, bytes)
    @free(memory)
    return ok
}

/// Read a PCM WAV file (8 or 16 bit, mono or stereo, first data chunk).
pub reuse load_wav(path: string) -> Buffer {
    setc size = make.file.size(path)
    when size < 44 { return buffer(0.0, 44100) }
    setc memory = make.file.read_bytes(path, size)
    setc rate = 44100
    setc channels = 1
    setc bits = 16
    setc data_offset = 0
    setc data_size = 0
    setc position = 12
    setc scanning = on
    loop {
        while scanning {
            when position + 8 > size {
                scanning = off
            }
            anyelse {
                setc chunk = read32(memory, position)
                setc length = read32(memory, position + 4)
                // "fmt "
                when chunk == 544501094 {
                    setc format = read16(memory, position + 8)
                    when format == 1 {
                        channels = read16(memory, position + 10)
                        rate = read32(memory, position + 12)
                        bits = read16(memory, position + 22)
                    }
                }
                // "data"
                when chunk == 1635017060 {
                    data_offset = position + 8
                    data_size = length
                    scanning = off
                }
                when scanning { position = position + 8 + length }
                when position > size { scanning = off }
            }
        }
    }
    setc frames = 0
    when bits == 16 { frames = data_size / (2 * channels) }
    when bits == 8 { frames = data_size / channels }
    when data_offset > 0 {
        when data_offset + data_size > size { data_size = size - data_offset }
    }
    setc samples = new_double_list()
    setc i = 0
    loop {
        while i < frames {
            setc total = 0.0
            setc c = 0
            loop {
                while c < channels {
                    when bits == 16 {
                        setc raw = read16(memory, data_offset + (i * channels + c) * 2)
                        setc signed = raw
                        when signed > 32767 { signed = signed - 65536 }
                        total = total + @to_double(signed) / 32768.0
                    }
                    anyelse {
                        setc raw8 = @mem_read8_at(memory, data_offset + i * channels + c)
                        total = total + (@to_double(raw8) - 128.0) / 128.0
                    }
                    c = c + 1
                }
            }
            insert samples = total / @to_double(channels)
            i = i + 1
        }
    }
    @free(memory)
    return Buffer { rate = rate, samples = samples }
}

/// Header facts as "rate channels bits frames", handy for diagnostics.
pub reuse wav_info(path: string) -> string {
    setc b = load_wav(path)
    setc out = @str_from_int(b.rate)
    out = @str_concat(out, " Hz, ")
    out = @str_concat(out, @str_from_int(b.samples.length))
    out = @str_concat(out, " frames, ")
    out = @str_concat(out, make.string.from_double_fixed(seconds_of(b), 3))
    out = @str_concat(out, " s")
    return out
}

// ------------------------------------------------------------------ playback

/// Play a file through the first audio player that exists on the machine.
/// Returns the player name, or "" when none is installed.
pub reuse play(path: string) -> bool {
    setc players = make.string.split("aplay -q|paplay|ffplay -nodisp -autoexit -loglevel quiet|play -q", "|")
    setc i = 1
    setc played = off
    loop {
        while i <= players.length {
            when played == off {
                setc command = @str_concat(players[i], " ")
                setc full = @str_concat(command, path)
                when make.system.command_ok(full) { played = on }
            }
            i = i + 1
        }
    }
    return played
}

/// True when some audio player is installed.
pub reuse can_play() -> bool {
    setc names = make.string.split("aplay|paplay|ffplay|play", "|")
    setc i = 1
    setc found = off
    loop {
        while i <= names.length {
            when found == off {
                when make.system.has_program(names[i]) { found = on }
            }
            i = i + 1
        }
    }
    return found
}
