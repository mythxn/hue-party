import AppKit
import HuePartyCore
import Observation

@MainActor @Observable
final class AppModel {
    enum Connection: Equatable {
        case searching
        case found(String)
        case pairing(String)
        case connected
    }

    private(set) var connection = Connection.searching
    private(set) var lights: [HueLight] = []
    private(set) var running = false
    private(set) var level = 0.0
    private(set) var albumColors: [LightColor] = []
    private(set) var tuning = false
    var message: String?

    var mode: Mode = Mode(rawValue: UserDefaults.standard.string(forKey: "mode") ?? "") ?? .lava {
        didSet { changed(); defaults.set(mode.rawValue, forKey: "mode") }
    }
    var themeID: String = UserDefaults.standard.string(forKey: "theme") ?? Theme.reds.id {
        didSet { changed(); defaults.set(themeID, forKey: "theme") }
    }
    var customHue: Double = UserDefaults.standard.object(forKey: "customHue") as? Double ?? 0.75 {
        didSet { changed(); defaults.set(customHue, forKey: "customHue") }
    }
    var percent: Double = UserDefaults.standard.object(forKey: "percent") as? Double ?? 30 {
        didSet { changed(); defaults.set(percent, forKey: "percent") }
    }
    var speed: Double = UserDefaults.standard.object(forKey: "speed") as? Double ?? 1 {
        didSet { changed(); defaults.set(speed, forKey: "speed") }
    }
    var delay: Double = UserDefaults.standard.double(forKey: "delay") {
        didSet { defaults.set(delay, forKey: "delay") }
    }
    private(set) var roles = UserDefaults.standard.dictionary(forKey: "roles") as? [String: String] ?? [:]

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var bridge: Bridge?
    @ObservationIgnored private let finder = BridgeFinder()
    @ObservationIgnored private var effect: Task<Void, Never>?
    @ObservationIgnored private var tuner: Task<Void, Never>?
    @ObservationIgnored private var pairing: Task<Void, Never>?
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var activity: NSObjectProtocol?

    static let albumID = "album", customID = "custom"

    var palette: [LightColor] {
        switch themeID {
        case Self.albumID: albumColors.isEmpty ? Theme.dusk.colors : albumColors
        case Self.customID: [LightColor(hue: customHue, saturation: 1), LightColor(hue: customHue, saturation: 0.75)]
        default: (Theme.presets.first { $0.id == themeID } ?? .reds).colors
        }
    }

    func role(of light: HueLight) -> Role {
        roles[light.id].flatMap(Role.init) ?? .suggested(forName: light.name)
    }

    func setRole(_ role: Role, of light: HueLight) {
        roles[light.id] = role.rawValue
        defaults.set(roles, forKey: "roles")
        changed()
        if role == .off { send(LightCommand(on: false), to: [light]) }
    }

    private func changed() { revision += 1 }

    // MARK: Connecting

    var hasSavedBridge: Bool { BridgeCredentials.load() != nil }

    func connect() {
        if let saved = BridgeCredentials.load() {
            Task { await use(saved) }
        } else {
            search()
        }
    }

    private func search() {
        connection = .searching
        finder.search { [weak self] host in
            guard let self, self.connection == .searching else { return }
            self.connection = .found(host)
        }
    }

    private func use(_ credentials: BridgeCredentials) async {
        let bridge = Bridge(credentials)
        do {
            lights = try await bridge.lights()
            self.bridge = bridge
            await bridge.credentials.save()
            connection = .connected
            message = nil
        } catch {
            message = "Can't reach your bridge: \(error.localizedDescription)"
            search()
        }
    }

    /// Keeps asking for 30 seconds, while the member walks over to press the button.
    func pair(host: String) {
        pairing?.cancel()
        connection = .pairing(host)
        message = nil
        pairing = Task {
            for _ in 0..<15 {
                do {
                    let credentials = try await Bridge.pair(host: host)
                    credentials.save()
                    await use(credentials)
                    return
                } catch BridgeError.linkButton {
                    try? await Task.sleep(for: .seconds(2))
                } catch {
                    message = error.localizedDescription
                    break
                }
                if Task.isCancelled { return }
            }
            message = message ?? "The button wasn't pressed in time."
            connection = .found(host)
        }
    }

    func forgetBridge() {
        stop()
        BridgeCredentials.forget()
        bridge = nil
        lights = []
        search()
    }

    func refresh() {
        guard let bridge else { return }
        Task { if let fresh = try? await bridge.lights() { lights = fresh } }
    }

    // MARK: Lights

    private func send(_ command: LightCommand, to targets: [HueLight]) {
        guard let bridge else { return }
        Task {
            for light in targets {
                do { try await bridge.send(command, to: light) } catch { message = error.localizedDescription }
            }
            refresh()
        }
    }

    func setPower(_ on: Bool, of light: HueLight) {
        if let i = lights.firstIndex(of: light) { lights[i].isOn = on }
        send(LightCommand(on: on, brightness: Effects.ceiling(percent: percent)), to: [light])
    }

    func allOff() {
        let previous = effect
        stop()
        Task {
            await previous?.value
            send(LightCommand(on: false), to: lights)
        }
    }

    // MARK: Effects

    func start() {
        guard let bridge, !tuning else { return }
        let previous = effect
        previous?.cancel()
        running = true
        message = nil
        if activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                             reason: "Running a light effect")
        }
        effect = Task {
            await previous?.value
            do {
                try await play(on: bridge)
            } catch is CancellationError {
            } catch {
                if !Task.isCancelled {
                    message = error.localizedDescription
                    finished()
                }
            }
        }
    }

    func stop() {
        effect?.cancel()
        tuner?.cancel()
        finished()
    }

    private func finished() {
        running = false
        level = 0
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    /// Sends one effect command. A dropped request or a light that refuses it shouldn't end the party.
    private func push(_ command: LightCommand, to light: HueLight, on bridge: Bridge) async throws {
        do {
            try await bridge.send(command, to: light)
        } catch {
            try Task.checkCancellation()
            message = "\(light.name): \(error.localizedDescription)"
            try await Task.sleep(for: .seconds(1))
        }
    }

    private func play(on bridge: Bridge) async throws {
        var rng = SystemRandomNumberGenerator()
        var due: [String: Date] = [:]
        var seen = -1, tick = 0, dancer = 0, glower = 0
        var audio: SpotifyAudio?
        var feed = BassFeed()
        var artwork: Task<Void, Never>?
        var playingMode: Mode?
        defer {
            artwork?.cancel()
            if let audio { Task { await audio.stop() } }
        }

        while !Task.isCancelled {
            if mode != playingMode {
                await audio?.stop()
                audio = nil
                if mode == .music {
                    feed = BassFeed()
                    let capture = SpotifyAudio(onBuffer: { [feed] in feed.add($0) }, onStop: { [weak self] error in
                        Task { @MainActor in
                            self?.message = "Lost Spotify's sound: \(error.localizedDescription)"
                            self?.stop()
                        }
                    })
                    audio = capture
                    try await capture.start()
                }
                playingMode = mode
            }
            if themeID == Self.albumID, artwork == nil {
                artwork = Task { await watchArtwork() }
            }

            let fresh = seen != revision
            if fresh {
                seen = revision
                due = [:]
                for light in lights where role(of: light) == .off && light.isOn {
                    try await push(LightCommand(on: false), to: light, on: bridge)
                    if let i = lights.firstIndex(where: { $0.id == light.id }) { lights[i].isOn = false }
                }
            }
            let active = lights.filter { role(of: $0) != .off }
            guard !active.isEmpty else { throw PartyError("Every light is set to Off. Give one a job first.") }
            let colors = palette

            switch mode {
            case .solid:
                if fresh {
                    for (i, light) in active.enumerated() {
                        try await push(Effects.solid(color: colors[i % colors.count], percent: percent), to: light, on: bridge)
                    }
                }
                try await Task.sleep(for: .milliseconds(250))
            case .lava, .dusk:
                for light in active where (due[light.id] ?? .distantPast) <= Date() {
                    var (command, hold) = mode == .lava
                        ? Effects.lava(palette: colors, percent: percent, speed: speed, using: &rng)
                        : Effects.dusk(role: role(of: light), palette: colors, percent: percent, speed: speed, using: &rng)
                    if fresh { command.transition = 30 }      // show a change quickly
                    due[light.id] = Date().addingTimeInterval(fresh ? Double.random(in: 3...6) : hold)
                    try await push(command, to: light, on: bridge)
                    if seen != revision { break }
                }
                try await Task.sleep(for: .milliseconds(200))
            case .music:
                // Most commands go to the dancing lights; every tenth one to a glowing light.
                var dancing = active.filter { role(of: $0) == .dance }
                let glowing = dancing.isEmpty ? [] : active.filter { role(of: $0) == .glow }
                if dancing.isEmpty { dancing = active }
                let useGlow = !glowing.isEmpty && tick % 10 == 9
                let light: HueLight
                if useGlow {
                    light = glowing[glower % glowing.count]
                    glower += 1
                } else {
                    light = dancing[dancer % dancing.count]
                    dancer += 1
                }
                tick += 1
                let (bass, playing) = feed.read(delay: delay)
                level = bass
                let index = (active.firstIndex(of: light) ?? 0) + Int(Date().timeIntervalSince1970 / 12)
                try await push(Effects.music(role: useGlow ? .glow : role(of: light), level: bass,
                                             color: colors[index % colors.count], percent: percent,
                                             playing: playing), to: light, on: bridge)
                if let i = lights.firstIndex(where: { $0.id == light.id }), !lights[i].isOn { lights[i].isOn = true }
                if !playing { try await Task.sleep(for: .milliseconds(500)) }
            }
        }
    }

    private func watchArtwork() async {
        var last: URL?
        while !Task.isCancelled {
            if themeID == Self.albumID, let url = await SpotifyArtwork.currentURL(), url != last {
                let colors = await SpotifyArtwork.colors(at: url)
                last = url
                albumColors = colors
                changed()
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    // MARK: Auto-tune

    func autoTune() {
        guard let bridge, !tuning else { return }
        let previous = effect
        stop()
        tuning = true
        tuner = Task {
            await previous?.value
            let subjects = lights.filter { role(of: $0) == .dance && $0.reachable }
            do {
                let result = try await Calibrator().run(bridge: bridge, lights: subjects.isEmpty ? lights : subjects,
                                                        percent: percent) { self.message = $0 }
                delay = Delay.recommended(speaker: result.speaker, light: result.light ?? 0.3)
                message = String(format: "Tuned. Speakers %.2fs behind, lights %.2fs%@. Waiting %.2fs.",
                                 result.speaker, result.light ?? 0.3, result.light == nil ? " (estimated)" : "", delay)
            } catch is CancellationError {
                message = nil
            } catch {
                message = error.localizedDescription
            }
            tuning = false
        }
    }
}
