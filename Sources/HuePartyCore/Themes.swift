import Foundation

/// A colour as the lights understand it: hue and saturation, both 0...1. Brightness is separate.
public struct LightColor: Equatable, Sendable {
    public var hue: Double
    public var saturation: Double

    public init(hue: Double, saturation: Double) {
        self.hue = hue
        self.saturation = saturation
    }

    public init(red: Double, green: Double, blue: Double) {
        let high = max(red, green, blue), spread = high - min(red, green, blue)
        guard spread > 0 else { self.init(hue: 0, saturation: 0); return }
        let sector = high == red ? (green - blue) / spread
            : high == green ? (blue - red) / spread + 2
            : (red - green) / spread + 4
        self.init(hue: (sector / 6 + 1).truncatingRemainder(dividingBy: 1), saturation: spread / high)
    }

    public init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

public struct Theme: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let colors: [LightColor]

    public init(id: String, name: String, colors: [LightColor]) {
        self.id = id
        self.name = name
        self.colors = colors
    }

    public static let reds = Theme(id: "reds", name: "Ruby", colors: [
        LightColor(hue: 0.977, saturation: 1), LightColor(hue: 0.989, saturation: 0.9),
        LightColor(hue: 0, saturation: 1), LightColor(hue: 0.011, saturation: 0.94),
    ])
    public static let dusk = Theme(id: "dusk", name: "Dusk", colors: [
        LightColor(hue: 0.114, saturation: 0.9), LightColor(hue: 0.053, saturation: 0.96),
        LightColor(hue: 0.961, saturation: 0.83), LightColor(hue: 0.763, saturation: 0.71),
    ])
    public static let nightYellow = Theme(id: "yellow", name: "Night light", colors: [
        LightColor(hue: 0.139, saturation: 1),
    ])
    public static let lava = Theme(id: "lava", name: "Molten", colors: [
        0xAA0814, 0xFF2D0A, 0xFF690A, 0xEB1E5F, 0x960F82,
    ].map { LightColor(hex: $0) })
    public static let speakeasy = Theme(id: "speakeasy", name: "Speakeasy", colors: [
        0xFF5F0A, 0xFF3C05, 0xFF821E, 0xEB2D08,
    ].map { LightColor(hex: $0) })
    public static let cyberpunk = Theme(id: "cyberpunk", name: "Cyberpunk", colors: [
        0xFF008C, 0x8C00FF, 0x0046FF, 0x00D2FF,
    ].map { LightColor(hex: $0) })
    public static let twilight = Theme(id: "twilight", name: "Twilight", colors: [
        0xFF6E14, 0xC8286E, 0x6E28BE, 0x1E46DC, 0x1482AA,
    ].map { LightColor(hex: $0) })

    public static let presets = [reds, dusk, nightYellow, lava, speakeasy, cyberpunk, twilight]
}
