import XCTest
@testable import HuePartyCore

final class CoreTests: XCTestCase {
    struct Seeded: RandomNumberGenerator {
        var state: UInt64 = 42
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }

    func testNoEffectGoesOverTheBrightnessCap() {
        var rng = Seeded()
        let cap = Effects.ceiling(percent: 30)
        XCTAssertEqual(cap, 76)
        for _ in 0..<2000 {
            XCTAssertLessThanOrEqual(Effects.lava(palette: Theme.reds.colors, percent: 30, speed: 1, using: &rng).0.brightness, cap)
            XCTAssertLessThanOrEqual(Effects.dusk(role: .dance, palette: Theme.dusk.colors, percent: 30, speed: 1, using: &rng).0.brightness, cap)
        }
        for level in [-1.0, 0, 0.5, 1, 9] {
            let command = Effects.music(role: .dance, level: level, color: Theme.reds.colors[0], percent: 30, playing: true)
            XCTAssertTrue((1...cap).contains(command.brightness))
        }
    }

    func testDuskNeverSwitchesOff() {
        var rng = Seeded()
        for _ in 0..<500 {
            XCTAssertTrue(Effects.dusk(role: .glow, palette: Theme.dusk.colors, percent: 1, speed: 1, using: &rng).0.on)
        }
    }

    func testSuggestedRoles() {
        XCTAssertEqual(Role.suggested(forName: "Ceiling"), .off)
        XCTAssertEqual(Role.suggested(forName: "Hue play gradient lightstrip 1"), .dance)
        XCTAssertEqual(Role.suggested(forName: "kitchen"), .glow)
    }

    func testAlbumPaletteFindsColoursAndIgnoresGrey() {
        let red: [UInt8] = [220, 20, 20, 255], blue: [UInt8] = [20, 40, 220, 255], grey: [UInt8] = [128, 128, 128, 255]
        let colors = AlbumPalette.colors(rgba: Array([[UInt8]](repeating: red, count: 60).joined())
                                         + Array([[UInt8]](repeating: blue, count: 40).joined()))
        XCTAssertEqual(colors.count, 2)
        XCTAssertEqual(colors[0].hue, 0, accuracy: 0.02)
        XCTAssertEqual(colors[1].hue, 0.65, accuracy: 0.03)
        XCTAssertTrue(AlbumPalette.colors(rgba: Array([[UInt8]](repeating: grey, count: 100).joined())).isEmpty)
    }

    func testBassMeterIgnoresSilenceAndHearsBass() {
        var meter = BassMeter()
        let silence = [Float](repeating: 0, count: 960)
        XCTAssertNil(silence.withUnsafeBufferPointer { meter.level(of: $0) })
        let bass = (0..<4800).map { Float(sin(2 * .pi * 60 * Double($0) / 48000)) }
        XCTAssertGreaterThan(bass.withUnsafeBufferPointer { meter.level(of: $0) } ?? 0, 0.9)
    }

    func testLevelHistoryDelays() {
        var history = LevelHistory()
        history.add(0.2, at: 10)
        history.add(0.9, at: 10.5)
        XCTAssertEqual(history.level(at: 10.4), 0.2)
        XCTAssertEqual(history.level(at: 10.6), 0.9)
        XCTAssertEqual(history.level(at: 9), 0)
    }

    func testAcousticLagFindsAKnownShift() {
        var rng = Seeded()
        let rate = 16000.0
        let noise = (0..<Int(3 * rate)).map { _ in Double.random(in: -1...1, using: &rng) }
        let played = noise.enumerated().map { (time: Double($0.offset) / rate, value: $0.element) }
        let heard = played.map { (time: $0.time + 0.25, value: $0.value * 0.3) }
        let result = Delay.acousticLag(played: played, heard: heard, from: 0, window: 3, sampleRate: rate)
        XCTAssertEqual(result.lag, 0.25, accuracy: 0.001)
        XCTAssertGreaterThan(result.ratio, 2)
    }

    func testAgreementIgnoresAnOutlier() {
        XCTAssertEqual(Delay.agreement([0.715, 0.3448, 0.3444]) ?? 0, 0.3446, accuracy: 0.0001)
        XCTAssertNil(Delay.agreement([0.9, 1.2, 0.07]))
    }

    func testFlashLag() {
        let frames = (0..<90).map { i -> Delay.Sample in
            let t = Double(i) / 30
            return (t, t < 1.35 ? 10 : 60)
        }
        XCTAssertEqual(Delay.flashLag(frames: frames, sent: 1) ?? 0, 0.367, accuracy: 0.01)
        XCTAssertNil(Delay.flashLag(frames: frames.map { ($0.time, 10) }, sent: 1))
    }

    func testRecommendedDelayIsNeverNegative() {
        XCTAssertEqual(Delay.recommended(speaker: 0.33, light: 0.34), 0)
        XCTAssertEqual(Delay.recommended(speaker: 0.8, light: 0.34), 0.31, accuracy: 0.001)
    }
}
