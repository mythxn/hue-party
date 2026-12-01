import CryptoKit
import Foundation
import HuePartyCore

struct BridgeCredentials: Codable {
    var host: String
    var key: String
    /// SHA-256 of the bridge's certificate, remembered the first time we connect.
    var fingerprint: String?

    private static var file: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("HueParty/bridge.json")
    }

    static func load() -> BridgeCredentials? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
    }

    func save() {
        let folder = Self.file.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(self) else { return }
        FileManager.default.createFile(atPath: Self.file.path, contents: data, attributes: [.posixPermissions: 0o600])
    }

    static func forget() { try? FileManager.default.removeItem(at: file) }
}

struct HueLight: Identifiable, Equatable {
    var id: String
    var name: String
    var isOn: Bool
    var reachable: Bool
    var hasColor: Bool
}

enum BridgeError: LocalizedError {
    case linkButton
    case refused(String)
    case badAnswer

    var errorDescription: String? {
        switch self {
        case .linkButton: "Press the round button on the bridge."
        case .refused(let why): why
        case .badAnswer: "The bridge sent something unexpected."
        }
    }
}

/// The bridge's certificate is self-signed, so it is trusted for the bridge's own host only, and only while it
/// stays the same certificate we saw first.
private final class PinnedTrust: NSObject, URLSessionDelegate, @unchecked Sendable {
    let host: String
    private let lock = NSLock()
    private var pinned: String?

    init(host: String, fingerprint: String?) {
        self.host = host
        pinned = fingerprint
    }

    var fingerprint: String? { lock.withLock { pinned } }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.host == host, let trust = challenge.protectionSpace.serverTrust,
              let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first
        else { completionHandler(.performDefaultHandling, nil); return }
        let seen = SHA256.hash(data: SecCertificateCopyData(leaf) as Data).map { String(format: "%02x", $0) }.joined()
        let matches = lock.withLock {
            if pinned == nil { pinned = seen }
            return pinned == seen
        }
        completionHandler(matches ? .useCredential : .cancelAuthenticationChallenge,
                          matches ? URLCredential(trust: trust) : nil)
    }
}

/// Talks to the Hue bridge on the local network. Light commands are spaced out: the bridge takes about ten a second.
actor Bridge {
    nonisolated let host: String
    private let key: String
    private let trust: PinnedTrust
    private let session: URLSession
    private var nextSlot = Date.distantPast

    init(_ credentials: BridgeCredentials) {
        host = credentials.host
        key = credentials.key
        trust = PinnedTrust(host: credentials.host, fingerprint: credentials.fingerprint)
        session = URLSession(configuration: .ephemeral, delegate: trust, delegateQueue: nil)
    }

    var credentials: BridgeCredentials { BridgeCredentials(host: host, key: key, fingerprint: trust.fingerprint) }

    /// Asks for a new key. Fails with `.linkButton` until someone presses the bridge's button.
    static func pair(host: String) async throws -> BridgeCredentials {
        let trust = PinnedTrust(host: host, fingerprint: nil)
        let session = URLSession(configuration: .ephemeral, delegate: trust, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        guard let url = URL(string: "https://\(host)/api") else { throw BridgeError.badAnswer }
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: ["devicetype": "hue_party#mac"])
        let (data, _) = try await session.data(for: request)
        let answer = (try JSONSerialization.jsonObject(with: data) as? [[String: Any]])?.first
        if let key = (answer?["success"] as? [String: Any])?["username"] as? String {
            return BridgeCredentials(host: host, key: key, fingerprint: trust.fingerprint)
        }
        let error = answer?["error"] as? [String: Any]
        if error?["type"] as? Int == 101 { throw BridgeError.linkButton }
        throw BridgeError.refused(error?["description"] as? String ?? "Pairing failed.")
    }

    private func request(_ path: String, method: String = "GET", body: [String: Any]? = nil) async throws -> Any {
        guard let url = URL(string: "https://\(host)/api/\(key)\(path)") else { throw BridgeError.badAnswer }
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.httpMethod = method
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, _) = try await session.data(for: request)
        let json = try JSONSerialization.jsonObject(with: data)
        if let error = (json as? [[String: Any]])?.compactMap({ $0["error"] as? [String: Any] }).first {
            throw BridgeError.refused(error["description"] as? String ?? "The bridge refused.")
        }
        return json
    }

    func lights() async throws -> [HueLight] {
        guard let all = try await request("/lights") as? [String: [String: Any]] else { throw BridgeError.badAnswer }
        return all.compactMap { id, info in
            guard let name = info["name"] as? String, let state = info["state"] as? [String: Any] else { return nil }
            return HueLight(id: id, name: name, isOn: state["on"] as? Bool ?? false,
                            reachable: state["reachable"] as? Bool ?? true, hasColor: state["hue"] != nil)
        }
        .sorted { (Int($0.id) ?? 0) < (Int($1.id) ?? 0) }
    }

    /// Sends one command, waiting for its turn.
    func send(_ command: LightCommand, to light: HueLight) async throws {
        let slot = max(nextSlot, Date())
        nextSlot = slot.addingTimeInterval(0.105)
        try await Task.sleep(for: .seconds(max(0, slot.timeIntervalSinceNow)))
        var body: [String: Any] = ["on": command.on, "transitiontime": command.transition]
        if command.on {
            body["bri"] = command.brightness
            if light.hasColor, let color = command.color {
                body["hue"] = Int(color.hue * 65535)
                body["sat"] = Int(color.saturation * 254)
            }
        }
        _ = try await request("/lights/\(light.id)/state", method: "PUT", body: body)
    }
}

/// Looks for Hue bridges with Bonjour.
@MainActor
final class BridgeFinder: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    private let browser = NetServiceBrowser()
    private var resolving: [NetService] = []
    private var found: ((String) -> Void)?

    func search(_ found: @escaping (String) -> Void) {
        self.found = found
        browser.stop()
        browser.delegate = self
        browser.searchForServices(ofType: "_hue._tcp.", inDomain: "local.")
    }

    func stop() { browser.stop() }

    nonisolated func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        MainActor.assumeIsolated {
            resolving.append(service)
            service.delegate = self
            service.resolve(withTimeout: 5)
        }
    }

    nonisolated func netServiceDidResolveAddress(_ sender: NetService) {
        MainActor.assumeIsolated {
            guard let name = sender.hostName else { return }
            found?(name.hasSuffix(".") ? String(name.dropLast()) : name)
        }
    }
}
