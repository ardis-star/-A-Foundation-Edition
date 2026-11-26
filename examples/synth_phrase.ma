// Sound without a sound card: render a phrase, measure it, write a WAV.
import make.audio
import make.file

block main(1) {
    setc track = make.audio.buffer(2.0, 44100)
    setc pluck = make.audio.pluck()

    make.audio.melody(track, "C4:0.25|E4:0.25|G4:0.25|C5:0.5|G4:0.25|E4:0.25|C4:0.5",
        0.0, 0.35, make.audio.Wave.triangle, pluck)
    make.audio.chord(track, "C3|G3", 0.75, 1.2, 0.18, make.audio.Wave.sine, make.audio.flat())
    make.audio.echo(track, 0.18, 0.28, 0.3)
    make.audio.lowpass(track, 6000.0)
    make.audio.fade(track, 0.02, 0.3)
    make.audio.normalize(track, 0.9)

    aout("track: ", A, make.audio.describe(track))
    aout("peak ", A, make.audio.peak(track), " rms ", A, make.audio.rms(track))
    aout("loudness ", A, make.audio.peak_db(track), " dB")
    aout("A4 is ", A, make.audio.frequency(69), " Hz, C#3 is ", A, make.audio.frequency(49), " Hz")
    aout("note 82 is ", A, make.audio.note_name(82))

    set saved = make.audio.save_wav(track, "phrase.wav")
    aout("wrote phrase.wav: ", A, saved, " (", A, make.file.size("phrase.wav"), " bytes)")
    setc reloaded = make.audio.load_wav("phrase.wav")
    aout("read back ", A, make.audio.wav_info("phrase.wav"))
    aout("reloaded peak ", A, make.audio.peak(reloaded))
    set removed = make.file.delete("phrase.wav")
    aout("cleaned up: ", A, removed)
}
