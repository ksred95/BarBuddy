import Foundation

/// BarBuddy's two gentle sounds, worked out from scratch as WAV data.
public enum SoftSound: Sendable {
    /// A soft sparkle: work is over, or a timer has finished.
    case sparkle
    /// Two soft beeps: rest is over.
    case doubleBeep

    static let rate = 44_100.0

    private struct Note { var at, pitch, level, fadeIn, fadeOut: Double }

    private var notes: [Note] {
        switch self {
        case .sparkle:
            // A rising major chord, each note quieter than the last.
            zip([1046.5, 1318.5, 1568, 2093, 2637], [0.10, 0.09, 0.08, 0.06, 0.035]).enumerated().map { i, n in
                Note(at: Double(i) * 0.085, pitch: n.0, level: n.1, fadeIn: 0.02, fadeOut: 0.42)
            }
        case .doubleBeep:
            [Note(at: 0, pitch: 587.3, level: 0.14, fadeIn: 0.03, fadeOut: 0.09), Note(at: 0.26, pitch: 784, level: 0.14, fadeIn: 0.03, fadeOut: 0.13)]
        }
    }

    public var samples: [Double] {
        let length = notes.map { $0.at + $0.fadeIn + $0.fadeOut * 7 }.max()!
        var out = [Double](repeating: 0, count: Int(length * Self.rate))
        for note in notes {
            for i in Int(note.at * Self.rate)..<out.count {
                let t = Double(i) / Self.rate - note.at
                // Swells in, then dies away, so there is never a click.
                let swell = t < note.fadeIn ? (1 - cos(.pi * t / note.fadeIn)) / 2 : exp(-(t - note.fadeIn) / note.fadeOut)
                let wave = sin(2 * .pi * note.pitch * t) + 0.12 * sin(4 * .pi * note.pitch * t) * exp(-t * 9)
                out[i] += note.level * swell * wave
            }
        }
        let tail = Int(0.05 * Self.rate)
        for i in 0..<tail { out[out.count - 1 - i] *= Double(i) / Double(tail) }
        return out
    }

    public var wav: Data {
        let samples = samples.map { Int16(max(-1, min(1, $0)) * 32_767) }
        var d = Data()
        func add<T: FixedWidthInteger>(_ n: T) { withUnsafeBytes(of: n.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: "RIFF".utf8); add(UInt32(36 + samples.count * 2)); d.append(contentsOf: "WAVEfmt ".utf8)
        add(UInt32(16)); add(UInt16(1)); add(UInt16(1)); add(UInt32(Self.rate)); add(UInt32(Self.rate) * 2); add(UInt16(2)); add(UInt16(16))
        d.append(contentsOf: "data".utf8); add(UInt32(samples.count * 2)); samples.forEach { add($0) }
        return d
    }
}
