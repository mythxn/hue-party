import AVFoundation
import HuePartyCore
import ImageIO
import ScreenCaptureKit

struct PartyError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

func hostTime() -> Double { CMClockGetTime(CMClockGetHostTimeClock()).seconds }

extension CMSampleBuffer {
    func withFloats(_ body: (UnsafeBufferPointer<Float>) -> Void) {
        try? withAudioBufferList { list, _ in
            guard let buffer = list.first, let data = buffer.mData else { return }
            body(UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self),
                                     count: Int(buffer.mDataByteSize) / MemoryLayout<Float>.size))
        }
    }
}

/// Everything the Mac is playing (Spotify, YouTube in a browser, any app), whatever speakers it ends up on.
/// Hue Party's own sound is left out. Nothing is stored.
final class SystemAudio: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private var stream: SCStream?
    private let queue = DispatchQueue(label: "hueparty.audio")
    private let onBuffer: (CMSampleBuffer) -> Void
    private let onStop: (Error) -> Void

    init(onBuffer: @escaping (CMSampleBuffer) -> Void, onStop: @escaping (Error) -> Void = { _ in }) {
        self.onBuffer = onBuffer
        self.onStop = onStop
    }

    func start() async throws {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        } catch {
            throw PartyError("Allow Hue Party under System Settings › Privacy & Security › Screen & System Audio Recording, then reopen the app.")
        }
        guard let display = content.displays.first else { throw PartyError("No display found to capture sound from.") }
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.sampleRate = 48000
        config.channelCount = 1
        config.excludesCurrentProcessAudio = true
        config.width = 2                  // the picture is never used
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await stream.startCapture()
        self.stream = stream
    }

    func stop() async {
        try? await stream?.stopCapture()
        stream = nil
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        if type == .audio { onBuffer(buffer) }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) { onStop(error) }
}

/// The bass level over the last few seconds, filled on the audio queue and read by the lights.
final class BassFeed: @unchecked Sendable {
    private let lock = NSLock()
    private var meter = BassMeter()
    private var history = LevelHistory()

    func add(_ buffer: CMSampleBuffer) {
        buffer.withFloats { samples in
            lock.withLock {
                if let level = meter.level(of: samples) { history.add(level, at: hostTime()) }
            }
        }
    }

    func read(delay: Double) -> (level: Double, playing: Bool) {
        lock.withLock {
            let now = hostTime(), playing = now - history.lastHeard < 3
            return (playing ? history.level(at: now - delay) : 0, playing)
        }
    }
}

enum SpotifyArtwork {
    /// The current track's cover address, or nil when nothing is playing.
    static func currentURL() async -> URL? {
        await Task.detached {
            let script = """
            if application "Spotify" is running then
                tell application "Spotify"
                    if player state is playing then return artwork url of current track
                end tell
            end if
            return ""
            """
            let process = Process(), output = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            process.standardOutput = output
            process.standardError = Pipe()
            guard (try? process.run()) != nil else { return nil }
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return text.hasPrefix("https://") ? URL(string: text) : nil
        }.value
    }

    static func colors(at url: URL) async -> [LightColor] {
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return [] }
        let side = 48
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                    bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        return AlbumPalette.colors(rgba: pixels)
    }
}
