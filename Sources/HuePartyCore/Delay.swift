import Accelerate
import Foundation

/// The maths behind auto-tune: how late the speakers are, and how late the lights are.
public enum Delay {
    public typealias Sample = (time: Double, value: Double)

    /// Finds where the played waveform shows up in the microphone signal (phase-weighted cross-correlation).
    /// `ratio` is how far the winning peak stands above the next best one.
    public static func acousticLag(played: [Sample], heard: [Sample], from start: Double, window: Double = 13,
                                   sampleRate: Double = 48000) -> (lag: Double, ratio: Double) {
        let maxLag = 1.5, minLag = -0.1
        let needed = Int((window + maxLag) * sampleRate)
        let log2n = vDSP_Length(Int(ceil(log2(Double(needed))))), size = 1 << Int(log2n)
        guard let setup = vDSP_create_fftsetupD(log2n, FFTRadix(kFFTRadix2)) else { return (0, 0) }
        defer { vDSP_destroy_fftsetupD(setup) }

        func transform(_ real: inout [Double], _ imaginary: inout [Double], _ direction: Int) {
            real.withUnsafeMutableBufferPointer { r in
                imaginary.withUnsafeMutableBufferPointer { i in
                    var split = DSPDoubleSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                    vDSP_fft_zipD(setup, &split, 1, log2n, FFTDirection(direction))
                }
            }
        }
        func spectrum(_ samples: [Sample], seconds: Double) -> ([Double], [Double]) {
            var real = [Double](repeating: 0, count: size), imaginary = real
            let count = Int(seconds * sampleRate)
            for sample in samples {
                let i = Int(((sample.time - start) * sampleRate).rounded())
                if i >= 0 && i < count { real[i] = sample.value }
            }
            transform(&real, &imaginary, Int(kFFTDirection_Forward))
            return (real, imaginary)
        }

        let (xr, xi) = spectrum(played, seconds: window)
        let (yr, yi) = spectrum(heard, seconds: window + maxLag)
        var real = [Double](repeating: 0, count: size), imaginary = real
        let low = Int(150 * Double(size) / sampleRate), high = Int(6000 * Double(size) / sampleRate)
        for k in low...high {
            let r = yr[k] * xr[k] + yi[k] * xi[k], i = yi[k] * xr[k] - yr[k] * xi[k]
            let magnitude = max((r * r + i * i).squareRoot(), 1e-12)
            real[k] = r / magnitude
            imaginary[k] = i / magnitude
        }
        transform(&real, &imaginary, Int(kFFTDirection_Inverse))

        let lags = Int(minLag * sampleRate)...Int(maxLag * sampleRate)
        func value(_ lag: Int) -> Double { abs(real[(lag + size) % size]) }
        let best = lags.max { value($0) < value($1) }!
        let apart = Int(0.02 * sampleRate)
        let second = lags.filter { abs($0 - best) > apart }.map(value).max() ?? 0
        return (Double(best) / sampleRate, second > 0 ? value(best) / second : 0)
    }

    /// The answer at least two windows agree on (within 20 ms), or nil.
    public static func agreement(_ lags: [Double]) -> Double? {
        let clusters = lags.map { lag in lags.filter { abs($0 - lag) <= 0.02 } }
        guard let best = clusters.max(by: { $0.count < $1.count }), best.count >= 2 else { return nil }
        return best.reduce(0, +) / Double(best.count)
    }

    public static func median(_ values: [Double]) -> Double {
        values.sorted()[values.count / 2]
    }

    /// Time from a command to the camera seeing half of the brightness change, or nil if it is too faint.
    public static func flashLag(frames: [Sample], sent: Double) -> Double? {
        let before = frames.filter { $0.time > sent - 0.6 && $0.time <= sent }.map(\.value)
        let after = frames.filter { $0.time > sent + 0.6 && $0.time < sent + 1.4 }.map(\.value)
        guard before.count > 3, after.count > 3 else { return nil }
        let low = median(before), high = median(after), noise = before.max()! - before.min()!
        guard high - low > max(1, noise * 1.5) else { return nil }
        return frames.first { $0.time > sent && $0.value > low + (high - low) * 0.5 }.map { $0.time - sent }
    }

    /// How long the lights should wait. The program also takes about 0.15 s to get round to each light.
    public static func recommended(speaker: Double, light: Double) -> Double {
        let wait = speaker - light - 0.15
        return max(0, (wait * 100).rounded() / 100)
    }
}
