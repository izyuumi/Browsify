// Synthesizes the film's stereo soundtrack: a soft pad, a plucked pattern, and sounds tied to on-screen events.
import Foundation

enum Soundtrack {
    private static let rate = 48_000.0
    private static let length = Int(Cut.end * rate)

    static func wav() -> Data {
        var mix = Mix()
        music(&mix)
        effects(&mix)
        return mix.wav()
    }

    private static func music(_ mix: inout Mix) {
        // Chords as MIDI notes; changes land on the cuts.
        let chords: [(start: Double, notes: [Int])] = [
            (0, [50, 57, 62, 66, 69]), (Cut.rules, [47, 54, 62, 66, 69]), (7, [43, 55, 59, 62, 66]),
            (Cut.picker, [45, 57, 61, 64, 69]), (12, [50, 57, 62, 66, 69]), (Cut.profile, [47, 54, 62, 66, 69]),
            (Cut.meetings, [43, 55, 59, 62, 66]), (Cut.trackers, [45, 57, 61, 64, 71]), (Cut.close + 0.5, [38, 50, 57, 62, 66, 69])
        ]
        for (index, chord) in chords.enumerated() {
            let end = index + 1 < chords.count ? chords[index + 1].start : Cut.end
            for (voice, note) in chord.notes.enumerated() {
                let pan = Double(voice) / Double(chord.notes.count - 1) - 0.5
                mix.add(at: chord.start, duration: end - chord.start + 0.8, pan: pan) { t in
                    let attack = min(t / 0.5, 1), release = min(max((end - chord.start + 0.8 - t) / 0.8, 0), 1)
                    let f = hertz(note)
                    let tone = sin(2 * .pi * f * 0.998 * t) + sin(2 * .pi * f * 1.002 * t) + 0.25 * sin(4 * .pi * f * t)
                    return 0.028 * tone * attack * release
                }
            }
            // Eighth notes at 120 bpm.
            let pattern = [0, 2, 1, 3, 2, 4, 3, 1]
            var step = 0
            while chord.start + Double(step) * 0.25 < min(end, Cut.end - 2) {
                let start = chord.start + Double(step) * 0.25
                if start >= 1.5 {
                    pluck(&mix, at: start, note: chord.notes[pattern[step % 8] % chord.notes.count] + 12, level: step % 4 == 0 ? 0.075 : 0.045,
                          pan: step % 2 == 0 ? -0.45 : 0.45)
                }
                step += 1
            }
        }
        // A soft low pulse on each beat from the rules scene until the close.
        for beat in stride(from: Cut.rules, to: Cut.close, by: 0.5) {
            mix.add(at: beat, duration: 0.3, pan: 0) { t in
                0.13 * sin(2 * .pi * (48 * t + 3 * (1 - exp(-t * 30)))) * exp(-t * 14)
            }
        }
    }

    private static func effects(_ mix: inout Mix) {
        tap(&mix, at: ClickScene.click)
        tap(&mix, at: Cut.picker + PickerScene.press)
        tap(&mix, at: Cut.trackers + TrackersScene.toggle)

        for (index, start) in ClickScene.arrivals.enumerated() { chime(&mix, at: start, note: [74, 78, 81][index]) }
        for (index, start) in RulesScene.steps.enumerated() { chime(&mix, at: Cut.rules + start + 1.37, note: [74, 78, 81][index]) }
        chime(&mix, at: Cut.picker + 3.05, note: 81)
        chime(&mix, at: Cut.profile + ProfileScene.highlight, note: 78)
        for (index, start) in MeetingsScene.arrivals.enumerated() { chime(&mix, at: Cut.meetings + start, note: [74, 78, 81][index]) }
        for note in [74, 78, 81, 86] { chime(&mix, at: Cut.close + CloseScene.join - 0.1, note: note) }

        for cut in [1.3, Cut.rules, Cut.picker, Cut.profile, Cut.meetings, Cut.trackers, Cut.close] { whoosh(&mix, at: cut - 0.1) }
    }

    private static func hertz(_ note: Int) -> Double { 440 * pow(2, Double(note - 69) / 12) }

    private static func pluck(_ mix: inout Mix, at start: Double, note: Int, level: Double, pan: Double) {
        let f = hertz(note)
        // The note, then two quieter echoes on alternating sides.
        for echo in 0..<3 {
            mix.add(at: start + Double(echo) * 0.375, duration: 0.7, pan: echo % 2 == 0 ? pan : -pan) { t in
                level * pow(0.38, Double(echo)) * min(t / 0.004, 1) * exp(-t * 8) * (sin(2 * .pi * f * t) + 0.3 * sin(4 * .pi * f * t) * exp(-t * 10))
            }
        }
    }

    private static func chime(_ mix: inout Mix, at start: Double, note: Int) {
        let f = hertz(note)
        mix.add(at: start, duration: 1.4, pan: 0.15) { t in
            0.085 * min(t / 0.003, 1) * exp(-t * 4) * (sin(2 * .pi * f * t) + 0.35 * sin(2 * .pi * f * 2.76 * t) * exp(-t * 9))
        }
    }

    private static func tap(_ mix: inout Mix, at start: Double) {
        var noise = Noise()
        mix.add(at: start, duration: 0.09, pan: 0) { t in
            0.3 * exp(-t * 130) * noise.next() + 0.25 * sin(2 * .pi * 210 * t) * exp(-t * 60)
        }
    }

    private static func whoosh(_ mix: inout Mix, at start: Double) {
        var noise = Noise(), low = 0.0, band = 0.0
        mix.add(at: start, duration: 0.6, pan: 0) { t in
            // A band-pass filter sweeping up then down over white noise.
            let x = sin(t / 0.6 * .pi), cutoff = 2 * sin(.pi * (300 + 1_500 * x) / rate)
            low += cutoff * band
            band += cutoff * (noise.next() - low - 0.9 * band)
            return 0.09 * x * x * band
        }
    }

    /// Repeatable white noise, so every render is the same.
    private struct Noise {
        private var state: UInt32 = 0x2545F491
        mutating func next() -> Double {
            state ^= state << 13; state ^= state >> 17; state ^= state << 5
            return Double(state) / Double(UInt32.max) * 2 - 1
        }
    }

    private struct Mix {
        private var left = [Double](repeating: 0, count: length), right = [Double](repeating: 0, count: length)

        mutating func add(at start: Double, duration: Double, pan: Double, _ sample: (Double) -> Double) {
            let first = Int(start * rate)
            let gains = (cos((pan + 1) * .pi / 4), sin((pan + 1) * .pi / 4))
            for index in 0..<Int(duration * rate) where first + index < length {
                let value = sample(Double(index) / rate)
                left[first + index] += value * gains.0
                right[first + index] += value * gains.1
            }
        }

        /// 16-bit stereo WAV, faded at the end and peaking at -6 dBFS.
        func wav() -> Data {
            let peak = max(left.map(abs).max()!, right.map(abs).max()!)
            var samples = [Int16]()
            samples.reserveCapacity(length * 2)
            for index in 0..<length {
                let gain = 0.5 / peak * min(Double(length - index) / (1.2 * rate), 1) * 32_767
                samples += [Int16(left[index] * gain), Int16(right[index] * gain)]
            }
            let body = samples.withUnsafeBytes { Data($0) }
            var data = Data("RIFF".utf8)
            func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
            append(UInt32(36 + body.count)); data += Data("WAVEfmt ".utf8)
            append(UInt32(16)); append(UInt16(1)); append(UInt16(2))
            append(UInt32(rate)); append(UInt32(rate) * 4); append(UInt16(4)); append(UInt16(16))
            data += Data("data".utf8); append(UInt32(body.count))
            return data + body
        }
    }
}
