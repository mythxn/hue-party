import Foundation

public enum Mode: String, CaseIterable, Identifiable, Sendable {
    case solid, lava, dusk, music
    public var id: String { rawValue }
}

/// What a light does while an effect runs.
public enum Role: String, CaseIterable, Identifiable, Sendable {
    case dance   // carries the effect, moves with the bass
    case glow    // calmer, steady in music mode
    case off     // switched off and left alone
    public var id: String { rawValue }

    /// A first guess from the light's name; the member can change it.
    public static func suggested(forName name: String) -> Role {
        let name = name.lowercased()
        if name.contains("ceiling") { return .off }
        if ["strip", "accent", "play", "bed"].contains(where: name.contains) { return .dance }
        return .glow
    }
}

public struct LightCommand: Equatable, Sendable {
    public var on: Bool
    public var color: LightColor?
    public var brightness: Int       // 1...254, the bridge's scale
    public var transition: Int       // tenths of a second

    public init(on: Bool, color: LightColor? = nil, brightness: Int = 1, transition: Int = 10) {
        self.on = on
        self.color = color
        self.brightness = brightness
        self.transition = transition
    }
}

public enum Effects {
    /// The bridge brightness (1...254) for a "max brightness" percentage.
    public static func ceiling(percent: Double) -> Int {
        max(1, min(254, Int((percent / 100 * 254).rounded())))
    }

    public static func solid(color: LightColor, percent: Double) -> LightCommand {
        LightCommand(on: true, color: color, brightness: ceiling(percent: percent))
    }

    /// One lava lamp move: a new colour and brightness, and how long to wait before the next one.
    /// Brightness leans dim, and a light that lands on zero fades all the way out.
    public static func lava(palette: [LightColor], percent: Double, speed: Double,
                            using rng: inout some RandomNumberGenerator) -> (LightCommand, TimeInterval) {
        let fade = Double.random(in: 7...16, using: &rng) / max(speed, 0.1)
        let level = pow(Double.random(in: 0...1, using: &rng), 1.5)
        let brightness = Int((Double(ceiling(percent: percent)) * level).rounded())
        let command = LightCommand(on: brightness > 0, color: palette.randomElement(using: &rng),
                                   brightness: max(1, brightness), transition: Int(fade * 10))
        return (command, fade + Double.random(in: 0...4, using: &rng) / max(speed, 0.1))
    }

    /// One dusk move: a very slow drift that never switches a light off.
    public static func dusk(role: Role, palette: [LightColor], percent: Double, speed: Double,
                            using rng: inout some RandomNumberGenerator) -> (LightCommand, TimeInterval) {
        let fade = Double.random(in: 40...60, using: &rng) / max(speed, 0.1)
        let level = Double.random(in: role == .dance ? 0.35...1 : 0.4...0.55, using: &rng)
        let command = LightCommand(on: true, color: palette.randomElement(using: &rng),
                                   brightness: max(1, Int(Double(ceiling(percent: percent)) * level)),
                                   transition: Int(fade * 10))
        return (command, fade + Double.random(in: 1...8, using: &rng) / max(speed, 0.1))
    }

    /// Music: dancing lights swell with the bass (0...1), glowing lights hold steady.
    public static func music(role: Role, level: Double, color: LightColor, percent: Double, playing: Bool) -> LightCommand {
        let high = Double(ceiling(percent: percent)), low = min(5, high)
        let strength = role == .dance ? pow(min(max(level, 0), 1), 2) : 0.35
        return LightCommand(on: true, color: color, brightness: max(1, Int(low + (high - low) * strength)),
                            transition: role == .dance && playing ? 1 : 15)
    }
}
