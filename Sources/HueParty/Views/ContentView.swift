import HuePartyCore
import SwiftUI

extension Mode {
    var title: String {
        switch self {
        case .solid: "Solid"
        case .lava: "Lava"
        case .dusk: "Dusk"
        case .music: "Music"
        }
    }

    var symbol: String {
        switch self {
        case .solid: "circle.fill"
        case .lava: "drop.fill"
        case .dusk: "moon.stars.fill"
        case .music: "music.note"
        }
    }

    var tint: Color {
        switch self {
        case .solid: Bright.blue
        case .lava: Bright.orange
        case .dusk: Bright.purple
        case .music: Bright.green
        }
    }

    var blurb: String {
        switch self {
        case .solid: "One steady look."
        case .lava: "Colours bubble and fade."
        case .dusk: "A slow night-time drift."
        case .music: "Swells with the bass of whatever the Mac is playing."
        }
    }
}

extension Role {
    var title: String {
        switch self {
        case .dance: "Dance"
        case .glow: "Glow"
        case .off: "Off"
        }
    }
}

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.connection == .connected { PartyView() } else { ConnectView() }
        }
        .frame(width: 420)
        .frame(minHeight: 600, idealHeight: 780)
        .background(Ink.g950)
        .foregroundStyle(Ink.g50)
        .preferredColorScheme(.dark)
    }
}

struct ConnectView: View {
    @Environment(AppModel.self) private var model
    @State private var address = ""

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Ripples()
            Text(title).type(.largeTitle).multilineTextAlignment(.center)
            Text(detail).type(.callout).foregroundStyle(Ink.g300).multilineTextAlignment(.center)
            if let message = model.message {
                Text(message).type(.footnote).foregroundStyle(Bright.orange).multilineTextAlignment(.center)
            }
            Spacer()
            if model.hasSavedBridge && model.connection != .connected {
                BigButton(title: "Try my saved bridge again", symbol: "arrow.clockwise", style: .outline) { model.connect() }
            }
            switch model.connection {
            case .found(let host):
                BigButton(title: "Pair with bridge", symbol: "link") { model.pair(host: host) }
            case .searching:
                TextField("Or type the bridge's address", text: $address)
                    .textFieldStyle(.plain).type(.callout).padding(14)
                    .background(Ink.g900, in: .rect(cornerRadius: 12))
                BigButton(title: "Pair", style: .outline) { model.pair(host: address) }
                    .disabled(address.isEmpty)
            default:
                ProgressView().controlSize(.small)
            }
        }
        .padding(28)
    }

    private var title: String {
        switch model.connection {
        case .searching: "Finding your lights"
        case .found: "Found your bridge"
        case .pairing: "Press the button"
        case .connected: ""
        }
    }

    private var detail: String {
        switch model.connection {
        case .searching: "Looking for a Hue bridge on this network."
        case .found(let host): "\(host)\nPair once and Hue Party remembers it."
        case .pairing: "Press the round button on top of your Hue bridge. I'll wait 30 seconds."
        case .connected: ""
        }
    }
}

struct PartyView: View {
    @Environment(AppModel.self) private var model
    @State private var forgetting = false

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                header
                modes
                nowCard
                colours
                settings
                if let message = model.message {
                    Text(message).type(.footnote).foregroundStyle(Ink.g300).softCard()
                }
                lights
                HStack(spacing: 8) {
                    BigButton(title: "All lights off", symbol: "power", style: .outline) { model.allOff() }
                    BigButton(title: "Forget bridge", style: .outline) { forgetting = true }
                }
            }
            .padding(16)
        }
        .scrollIndicators(.never)
        // Stops scrolled content from sliding under the window buttons.
        .padding(.top, 1)
        .clipped()
        .onAppear { model.refresh() }
        .confirmationDialog("Forget this bridge?", isPresented: $forgetting) {
            Button("Forget bridge", role: .destructive) { model.forgetBridge() }
        } message: {
            Text("You'll need to press the bridge's button to pair again.")
        }
    }

    private var header: some View {
        ZStack(alignment: .bottomLeading) {
            LavaBlobs(colors: model.palette.map { Color($0) }, moving: true,
                      swell: model.running && model.mode == .music ? model.level : 0)
                .frame(height: 150)
                .opacity(model.running ? 1 : 0.35)
            Text("Hue Party").type(.largeTitle).shadow(color: .black.opacity(0.6), radius: 8).padding(16)
        }
        .frame(maxWidth: .infinity)
        .background(Ink.g900)
        .clipShape(.rect(cornerRadius: 28))
    }

    private var modes: some View {
        HStack(spacing: 8) {
            ForEach(Mode.allCases) { mode in
                let selected = model.mode == mode
                Button { model.mode = mode } label: {
                    VStack(spacing: 6) {
                        Image(systemName: mode.symbol).font(.system(size: 18)).foregroundStyle(mode.tint)
                        Text(mode.title).type(.footnoteStrong)
                    }
                    .frame(maxWidth: .infinity, minHeight: 66)
                    .background(selected ? Ink.g800 : Ink.g900, in: .rect(cornerRadius: 20))
                    .overlay { if selected { RoundedRectangle(cornerRadius: 20).strokeBorder(mode.tint, lineWidth: 1.5) } }
                    .contentShape(.rect(cornerRadius: 20))
                }
                .buttonStyle(PressStyle())
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private var nowCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.running ? "\(model.mode.title) is on" : "Ready for \(model.mode.title.lowercased())")
                    .type(.headline)
                Text(model.mode.blurb).type(.footnote).foregroundStyle(Ink.g600)
            }
            .foregroundStyle(Ink.g950)
            BigButton(title: model.running ? "Stop" : "Start", symbol: model.running ? "stop.fill" : "play.fill",
                      style: .dark) {
                if model.running { model.stop() } else { model.start() }
            }
            .disabled(model.tuning)
        }
        .brightCard()
    }

    private var colours: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Colours").type(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(Theme.presets) { chip($0.id, $0.name, $0.colors.map { Color($0) }) }
                chip(AppModel.albumID, "Album art",
                     model.albumColors.isEmpty ? [Bright.green, Bright.blue] : model.albumColors.map { Color($0) })
                chip(AppModel.customID, "My own", [Color(hue: model.customHue, saturation: 1, brightness: 1)])
            }
            if model.themeID == AppModel.customID {
                @Bindable var model = model
                Slider(value: $model.customHue, in: 0...1) { Text("Hue") }.labelsHidden()
                    .tint(Color(hue: model.customHue, saturation: 1, brightness: 1))
            }
        }
        .softCard()
    }

    private func chip(_ id: String, _ name: String, _ colors: [Color]) -> some View {
        let selected = model.themeID == id
        return Button { model.themeID = id } label: {
            HStack(spacing: 6) {
                Circle().fill(AngularGradient(colors: colors + [colors[0]], center: .center)).frame(width: 14, height: 14)
                Text(name).type(.footnoteStrong).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 34)
            .background(selected ? Ink.g700 : Ink.g800, in: .capsule)
            .overlay { if selected { Capsule().strokeBorder(Ink.g50.opacity(0.7)) } }
            .contentShape(.capsule)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var settings: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 10) {
            slider("Max brightness", value: "\(Int(model.percent))%", binding: $model.percent, range: 1...100)
            if model.mode == .lava || model.mode == .dusk {
                slider("Speed", value: String(format: "%.1f×", model.speed), binding: $model.speed, range: 0.3...3)
            }
            if model.mode == .music {
                slider("Wait for speakers", value: String(format: "%.2f s", model.delay), binding: $model.delay, range: 0...1)
                BigButton(title: model.tuning ? "Cancel tuning" : "Auto-tune with mic and camera",
                          symbol: "waveform.badge.mic", style: .outline) {
                    if model.tuning { model.stop() } else { model.autoTune() }
                }
                Text("Play something on this Mac first (Spotify, YouTube, anything). It takes about a minute and a half, and flashes the lights red. Nothing is recorded or saved.")
                    .type(.footnote).foregroundStyle(Ink.g400)
            }
        }
        .softCard()
    }

    private func slider(_ title: String, value: String, binding: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).type(.footnoteStrong)
                Spacer()
                Text(value).type(.footnote).foregroundStyle(Ink.g400).monospacedDigit()
            }
            Slider(value: binding, in: range) { Text(title) }.labelsHidden().tint(model.mode.tint)
        }
    }

    private var lights: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Lights").type(.headline)
            ForEach(model.lights) { light in
                HStack(spacing: 10) {
                    Button { model.setPower(!light.isOn, of: light) } label: {
                        Image(systemName: light.isOn ? "lightbulb.fill" : "lightbulb")
                            .foregroundStyle(light.isOn ? Bright.orange : Ink.g400)
                            .frame(width: 36, height: 36)
                            .background(Ink.g800, in: .rect(cornerRadius: 10))
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("Turn \(light.name) \(light.isOn ? "off" : "on")")
                    VStack(alignment: .leading, spacing: 0) {
                        Text(light.name).type(.footnoteStrong).lineLimit(1)
                        if !light.reachable { Text("Not reachable").type(.caption).foregroundStyle(Ink.g400) }
                    }
                    Spacer()
                    Picker("Job for \(light.name)", selection: Binding(get: { model.role(of: light) },
                                                                       set: { model.setRole($0, of: light) })) {
                        ForEach(Role.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
            }
            Text("Dance lights move with the music, Glow lights stay calm, Off lights are left dark.")
                .type(.footnote).foregroundStyle(Ink.g400)
        }
        .softCard()
    }
}
