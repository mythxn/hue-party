import Foundation

/// Turns raw audio into a 0...1 bass level that rises fast and falls softly.
public struct BassMeter: Sendable {
    private var low = 0.0, peak = 0.0, envelope = 0.0

    public init() {}

    /// Returns nil for silence.
    public mutating func level(of samples: UnsafeBufferPointer<Float>, sampleRate: Double = 48000) -> Double? {
        guard !samples.isEmpty else { return nil }
        let smoothing = 1 - exp(-2 * Double.pi * 150 / sampleRate)   // low-pass at about 150 Hz
        var sum = 0.0
        for sample in samples {
            low += smoothing * (Double(sample) - low)
            sum += low * low
        }
        let rms = (sum / Double(samples.count)).squareRoot()
        peak = max(rms, peak * 0.998, 0.01)                          // adapts to how loud the song is
        let now = min(rms / peak, 1)
        envelope = now > envelope ? now : envelope * 0.88 + now * 0.12
        return rms > 0.0005 ? envelope : nil
    }
}

/// Recent levels, so the lights can wait for speakers that play late.
public struct LevelHistory: Sendable {
    private var entries: [(time: Double, level: Double)] = []
    public private(set) var lastHeard = -Double.infinity

    public init() {}

    public mutating func add(_ level: Double, at time: Double) {
        entries.append((time, level))
        lastHeard = time
        if let first = entries.firstIndex(where: { time - $0.time <= 3 }), first > 0 { entries.removeFirst(first) }
    }

    public func level(at time: Double) -> Double {
        entries.last { $0.time <= time }?.level ?? 0
    }
}

public enum AlbumPalette {
    /// Up to four distinct, colourful hues from RGBA pixels. Empty for a black-and-white cover.
    public static func colors(rgba pixels: [UInt8]) -> [LightColor] {
        var weight = [Double](repeating: 0, count: 24), hueSum = weight, saturationSum = weight
        for i in stride(from: 0, to: pixels.count - 3, by: 4) {
            let r = Double(pixels[i]) / 255, g = Double(pixels[i + 1]) / 255, b = Double(pixels[i + 2]) / 255
            let value = max(r, g, b)
            let color = LightColor(red: r, green: g, blue: b)
            guard value > 0.2, color.saturation > 0.25 else { continue }
            let w = color.saturation * value, bin = min(Int(color.hue * 24), 23)
            weight[bin] += w
            hueSum[bin] += color.hue * w
            saturationSum[bin] += color.saturation * w
        }
        let enough = Double(pixels.count / 4) * 0.003
        var picked: [Int] = []
        for bin in weight.indices.sorted(by: { weight[$0] > weight[$1] }) where weight[bin] > enough {
            if picked.allSatisfy({ min(abs($0 - bin), 24 - abs($0 - bin)) > 1 }) { picked.append(bin) }
            if picked.count == 4 { break }
        }
        return picked.map {
            LightColor(hue: hueSum[$0] / weight[$0], saturation: max(0.7, saturationSum[$0] / weight[$0]))
        }
    }
}
