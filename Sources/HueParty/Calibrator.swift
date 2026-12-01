import AVFoundation
import CoreAudio
import HuePartyCore

/// Auto-tune: hears how late the speakers are with the built-in mic, then watches the lights with the camera.
/// Only loudness and average brightness are used, and nothing is saved.
final class Calibrator: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate,
                        AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var played: [Delay.Sample] = [], heard: [Delay.Sample] = [], frames: [Delay.Sample] = []
    private var delivery: [Double] = []
    private var clock: CMClock?

    struct Result {
        var speaker: Double
        var light: Double?
    }

    func run(bridge: Bridge, lights: [HueLight], percent: Double,
             progress: @escaping @MainActor (String) -> Void) async throws -> Result {
        let speaker = try await speakerLag(progress: progress)
        let light: Double?
        do {
            light = try await lightLag(bridge: bridge, lights: lights, percent: percent, progress: progress)
        } catch let error as PartyError {
            await progress(error.message)
            light = nil
        }
        return Result(speaker: speaker, light: light)
    }

    private func append(_ buffer: CMSampleBuffer, start: Double, fromMic: Bool) {
        buffer.withFloats { samples in
            let timed: [Delay.Sample] = samples.enumerated().map { (start + Double($0.offset) / 48000, Double($0.element)) }
            lock.withLock {
                if fromMic { heard.append(contentsOf: timed) } else { played.append(contentsOf: timed) }
            }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let clock else { return }
        let time = CMSyncConvertTime(buffer.presentationTimeStamp, from: clock, to: CMClockGetHostTimeClock()).seconds
        if output is AVCaptureAudioDataOutput { append(buffer, start: time, fromMic: true); return }
        guard let image = CMSampleBufferGetImageBuffer(buffer) else { return }
        CVPixelBufferLockBaseAddress(image, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(image) else { return }
        let width = CVPixelBufferGetWidth(image), height = CVPixelBufferGetHeight(image)
        let row = CVPixelBufferGetBytesPerRow(image), pixels = base.assumingMemoryBound(to: UInt8.self)
        var sum = 0.0, count = 0.0
        for y in stride(from: 0, to: height, by: 8) {
            for x in stride(from: 0, to: width, by: 8) {
                sum += Double(pixels[y * row + x * 4 + 2])      // red: the test flashes red
                count += 1
            }
        }
        lock.withLock { frames.append((time, sum / count)) }
    }

    private func speakerLag(progress: @escaping @MainActor (String) -> Void) async throws -> Double {
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            throw PartyError("Allow Hue Party to use the microphone, then try again.")
        }
        let microphones = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone], mediaType: .audio,
                                                           position: .unspecified).devices
        guard let device = microphones.first(where: { UInt32(bitPattern: $0.transportType) == kAudioDeviceTransportTypeBuiltIn })
        else { throw PartyError("This needs the Mac's built-in microphone.") }
        let capture = AVCaptureSession(), output = AVCaptureAudioDataOutput()
        capture.addInput(try AVCaptureDeviceInput(device: device))
        output.audioSettings = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1,
                                AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
                                AVLinearPCMIsNonInterleaved: false]
        output.setSampleBufferDelegate(self, queue: DispatchQueue(label: "hueparty.mic"))
        capture.addOutput(output)

        let spotify = SpotifyAudio { [self] buffer in
            let start = buffer.presentationTimeStamp.seconds
            lock.withLock { delivery.append(hostTime() - buffer.duration.seconds - start) }
            append(buffer, start: start, fromMic: false)
        }
        capture.startRunning()
        defer { capture.stopRunning() }
        clock = capture.synchronizationClock
        try await spotify.start()
        do {
            for second in stride(from: 45, to: 0, by: -5) {
                await progress("Listening to your speakers… \(second)s. Keep the music playing.")
                try await Task.sleep(for: .seconds(5))
            }
        } catch {
            await spotify.stop()
            throw error
        }
        await spotify.stop()

        await progress("Working out the speaker delay…")
        let (a, b, late) = lock.withLock { (played, heard, delivery) }
        guard let first = a.first?.time, !b.isEmpty, !late.isEmpty else {
            throw PartyError("Didn't hear anything. Is Spotify playing on this Mac?")
        }
        let lags = (0..<3).map { Delay.acousticLag(played: a, heard: b, from: first + 1 + Double($0) * 13.5).lag }
        guard let acoustic = Delay.agreement(lags) else {
            throw PartyError("Couldn't get a clear reading. Turn the music up a bit and try again.")
        }
        return acoustic - Delay.median(late)
    }

    private func lightLag(bridge: Bridge, lights: [HueLight], percent: Double,
                          progress: @escaping @MainActor (String) -> Void) async throws -> Double {
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            throw PartyError("No camera access, so the light delay is estimated.")
        }
        guard let device = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera], mediaType: .video,
                                                            position: .unspecified).devices.first
        else { throw PartyError("No built-in camera, so the light delay is estimated.") }
        let capture = AVCaptureSession(), output = AVCaptureVideoDataOutput()
        capture.addInput(try AVCaptureDeviceInput(device: device))
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.setSampleBufferDelegate(self, queue: DispatchQueue(label: "hueparty.camera"))
        capture.addOutput(output)
        capture.startRunning()
        defer { capture.stopRunning() }
        clock = capture.synchronizationClock

        let high = Effects.ceiling(percent: percent), red = LightColor(hue: 0, saturation: 1)
        let dim = LightCommand(on: true, color: red, brightness: 1, transition: 2)
        let bright = LightCommand(on: true, color: red, brightness: high, transition: 2)
        let subjects = Array(lights.prefix(3))
        await progress("Watching the lights with the camera… point it at them.")
        for light in subjects { try await bridge.send(dim, to: light) }
        try await Task.sleep(for: .seconds(4))                  // let the camera settle

        var lags: [Double] = []
        for (index, light) in subjects.enumerated() {
            await progress("Timing light \(index + 1) of \(subjects.count)…")
            for _ in 0..<4 {
                let sent = hostTime()
                try await bridge.send(bright, to: light)
                try await Task.sleep(for: .seconds(1.5))
                if let lag = Delay.flashLag(frames: lock.withLock({ frames }), sent: sent) { lags.append(lag) }
                try await bridge.send(dim, to: light)
                try await Task.sleep(for: .seconds(1.5))
            }
        }
        guard lags.count >= 3 else { throw PartyError("The camera couldn't see the lights well, so their delay is estimated.") }
        return Delay.median(lags)
    }
}
