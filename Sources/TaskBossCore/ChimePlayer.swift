import AppKit
import Foundation

/// Synthesizes a gentle, warm two-tone acoustic chime as standard 16-bit PCM WAV data.
/// Avoids harsh system beeps and requires no bundled external audio files.
public enum ChimeWaveGenerator {
    public static func generateGentleChimeWAV(sampleRate: Double = 44_100) -> Data {
        let durationSeconds: Double = 1.65
        let totalSamples = Int(sampleRate * durationSeconds)
        var pcmSamples = [Int16](repeating: 0, count: totalSamples)

        // Two-note ascending fifth (C5 = 523.25 Hz, G5 = 783.99 Hz) with warm soft overtone
        let note1Freq = 523.25
        let note2Freq = 783.99
        let note2Start = 0.24

        for i in 0..<totalSamples {
            let t = Double(i) / sampleRate
            var sample = 0.0

            // Note 1: soft bell envelope
            if t >= 0 {
                let attack = min(1.0, t / 0.018)
                let decay = exp(-t * 3.1)
                let fundamental = sin(2.0 * .pi * note1Freq * t)
                let overtone = 0.22 * sin(2.0 * .pi * (note1Freq * 2.0) * t) * exp(-t * 5.5)
                sample += (fundamental + overtone) * attack * decay * 0.42
            }

            // Note 2: gentle harmonic bloom
            if t >= note2Start {
                let localT = t - note2Start
                let attack = min(1.0, localT / 0.022)
                let decay = exp(-localT * 2.6)
                let fundamental = sin(2.0 * .pi * note2Freq * localT)
                let overtone = 0.18 * sin(2.0 * .pi * (note2Freq * 2.0) * localT) * exp(-localT * 5.0)
                sample += (fundamental + overtone) * attack * decay * 0.38
            }

            let clamped = max(-0.95, min(0.95, sample))
            pcmSamples[i] = Int16(clamped * Double(Int16.max))
        }

        return encodeWAV(samples: pcmSamples, sampleRate: UInt32(sampleRate))
    }

    private static func encodeWAV(samples: [Int16], sampleRate: UInt32) -> Data {
        let numChannels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let byteRate: UInt32 = sampleRate * UInt32(numChannels) * UInt32(bitsPerSample / 8)
        let blockAlign: UInt16 = numChannels * (bitsPerSample / 8)
        let dataSize: UInt32 = UInt32(samples.count * MemoryLayout<Int16>.size)
        let chunkSize: UInt32 = 36 + dataSize

        var data = Data()
        data.append(contentsOf: [0x52, 0x49, 0x46, 0x46]) // "RIFF"
        data.append(littleEndian: chunkSize)
        data.append(contentsOf: [0x57, 0x41, 0x56, 0x45]) // "WAVE"
        data.append(contentsOf: [0x66, 0x6D, 0x74, 0x20]) // "fmt "
        data.append(littleEndian: UInt32(16))             // Subchunk1Size (PCM)
        data.append(littleEndian: UInt16(1))              // AudioFormat (PCM)
        data.append(littleEndian: numChannels)
        data.append(littleEndian: sampleRate)
        data.append(littleEndian: byteRate)
        data.append(littleEndian: blockAlign)
        data.append(littleEndian: bitsPerSample)
        data.append(contentsOf: [0x64, 0x61, 0x74, 0x61]) // "data"
        data.append(littleEndian: dataSize)

        samples.withUnsafeBytes { rawBuffer in
            data.append(contentsOf: rawBuffer)
        }
        return data
    }
}

private extension Data {
    mutating func append<T: FixedWidthInteger>(littleEndian value: T) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}

/// Plays the gentle time-up chime while respecting Do Not Disturb / Focus mode settings.
@MainActor
public final class ChimePlayer {
    private let focusDetector: any FocusModeDetecting
    private let wavData: Data
    private var activeSound: NSSound?

    public init(focusDetector: any FocusModeDetecting = SystemFocusModeDetector()) {
        self.focusDetector = focusDetector
        self.wavData = ChimeWaveGenerator.generateGentleChimeWAV()
    }

    public func shouldPlayChime(playEnabled: Bool, respectDoNotDisturb: Bool) -> Bool {
        guard playEnabled else { return false }
        if respectDoNotDisturb && focusDetector.isDoNotDisturbActive() {
            return false
        }
        return true
    }

    /// Plays the chime if permitted by settings and Do Not Disturb state. Returns true if played.
    @discardableResult
    public func playIfAllowed(playEnabled: Bool, respectDoNotDisturb: Bool, volume: Double) -> Bool {
        guard shouldPlayChime(playEnabled: playEnabled, respectDoNotDisturb: respectDoNotDisturb) else {
            return false
        }
        return playPreview(volume: volume)
    }

    /// Plays the chime directly (used for Settings preview button).
    @discardableResult
    public func playPreview(volume: Double) -> Bool {
        stop()
        guard let sound = NSSound(data: wavData) else { return false }
        sound.volume = Float(max(0.05, min(1.0, volume)))
        activeSound = sound
        return sound.play()
    }

    /// Immediately silences any currently playing chime.
    public func stop() {
        activeSound?.stop()
        activeSound = nil
    }
}
