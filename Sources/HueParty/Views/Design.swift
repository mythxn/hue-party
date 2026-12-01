import CoreText
import HuePartyCore
import SwiftUI

// The look is borrowed from the NOW app: a fixed dark canvas, quiet cards, one white card for the thing to do,
// four bright colours, Plus Jakarta Sans, and motion that stops under Reduce Motion.

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
                  blue: Double(hex & 255) / 255)
    }

    init(_ light: LightColor) { self.init(hue: light.hue, saturation: light.saturation, brightness: 1) }
}

enum Ink {
    static let g50 = Color(hex: 0xFAFAFA)
    static let g100 = Color(hex: 0xF4F4F5)
    static let g300 = Color(hex: 0xD1D1D6)
    static let g400 = Color(hex: 0xA0A0AB)
    static let g600 = Color(hex: 0x51525C)
    static let g700 = Color(hex: 0x3F3F46)
    static let g800 = Color(hex: 0x26272B)
    static let g900 = Color(hex: 0x18181B)
    static let g950 = Color(hex: 0x131316)
}

enum Bright {
    static let orange = Color(hex: 0xFD853A)
    static let purple = Color(hex: 0x9B8AFB)
    static let green = Color(hex: 0x47CD89)
    static let blue = Color(hex: 0x36BFFA)
}

enum TextStyle {
    case largeTitle, headline, button, callout, footnote, footnoteStrong, caption

    var size: CGFloat {
        switch self {
        case .largeTitle: 28
        case .headline: 17
        case .button: 16
        case .callout: 15
        case .footnote, .footnoteStrong: 13
        case .caption: 12
        }
    }

    var weight: Font.Weight {
        switch self {
        case .largeTitle: .bold
        case .headline, .button, .footnoteStrong, .caption: .semibold
        case .callout, .footnote: .regular
        }
    }
}

enum Fonts {
    static func register() {
        guard let url = Bundle.main.url(forResource: "PlusJakartaSans-Variable", withExtension: "ttf") else { return }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }
}

extension View {
    func type(_ style: TextStyle) -> some View {
        font(.custom("PlusJakartaSans-Regular", size: style.size).weight(style.weight))
            .tracking(style == .largeTitle ? -0.56 : 0)
    }

    /// A quiet dark card.
    func softCard(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Ink.g900, in: .rect(cornerRadius: 22))
    }

    /// The white card: the one thing to do.
    func brightCard() -> some View {
        self.padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Ink.g50, in: .rect(cornerRadius: 28))
    }
}

struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.3), value: configuration.isPressed)
    }
}

/// The 48 pt button, filled (light on dark, or dark on the white card) or outlined.
struct BigButton: View {
    enum Style { case light, dark, outline }
    let title: String
    var symbol: String?
    var style = Style.light
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol) }
                Text(title).type(.button)
            }
            .foregroundStyle(style == .light ? Ink.g950 : Ink.g50)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(style == .light ? Ink.g50 : style == .dark ? Ink.g950 : .clear, in: .rect(cornerRadius: 12))
            .overlay { if style == .outline { RoundedRectangle(cornerRadius: 12).strokeBorder(Ink.g700) } }
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(PressStyle())
    }
}

/// Soft blobs of the chosen colours drifting like a lava lamp; they speed up and swell with the music.
struct LavaBlobs: View {
    var colors: [Color]
    var moving: Bool
    var swell: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !moving || reduceMotion)) { context in
            let time = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            LinearGradient(colors: colors.count > 1 ? colors : colors + colors,
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .mask { blobs(at: time) }
        }
        .accessibilityHidden(true)
    }

    /// Blurred circles cut off at half strength, so they merge where they meet.
    private func blobs(at time: Double) -> some View {
        Canvas { canvas, size in
            canvas.addFilter(.alphaThreshold(min: 0.5, color: .white))
            canvas.addFilter(.blur(radius: 14))
            canvas.drawLayer { layer in
                for i in 0..<7 {
                    let seed = Double(i) * 1.7
                    let x = size.width * (0.5 + 0.42 * sin(time * (0.11 + 0.017 * Double(i)) + seed * 2))
                    let y = size.height * (0.5 + 0.38 * sin(time * (0.19 + 0.013 * Double(i)) + seed))
                    let radius = (22 + 5 * Double(i % 4)) * (1 + 0.45 * swell)
                    layer.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius,
                                                      width: radius * 2, height: radius * 2)), with: .color(.white))
                }
            }
        }
    }
}

/// Rings spreading from the centre while the app looks for the bridge.
struct Ripples: View {
    var color = Bright.purple
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            let time = context.date.timeIntervalSinceReferenceDate / 2.4
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    let phase = reduceMotion ? Double(i + 1) / 4 : (time + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                    Circle().strokeBorder(color, lineWidth: 2)
                        .scaleEffect(0.35 + 0.65 * phase)
                        .opacity(0.8 * (1 - phase))
                }
                Image(systemName: "lightbulb.max.fill").font(.system(size: 34)).foregroundStyle(Ink.g50)
            }
        }
        .frame(width: 180, height: 180)
        .accessibilityHidden(true)
    }
}
