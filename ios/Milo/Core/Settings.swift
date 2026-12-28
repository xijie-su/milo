import Foundation
import Observation
import Security
import SwiftUI

/// 用户自己的设置。密钥只放系统钥匙串，别的放 UserDefaults。
@MainActor @Observable final class Settings {
    static let shared = Settings()

    enum Look: String, CaseIterable { case system, light, dark
        var title: String { ["system": L("跟随系统"), "light": L("浅色"), "dark": L("深色")][rawValue]! }
    }

    /// 念话的嗓音，和电脑版同一份名单。
    static let voices: [(id: String, name: String)] = [
        ("calm", L("沉稳男声")), ("butler", L("儒雅男声")), ("deep", L("低沉男声")), ("young", L("年轻男声")), ("anchor", L("播音男声")),
        ("gentle", L("温柔女声")), ("bright", L("清亮女声")), ("warm", L("温暖女声")), ("story", L("讲故事")),
    ]

    @ObservationIgnored private let d = UserDefaults.standard
    var base: String { didSet { d.set(base, forKey: "base") } }
    var key: String { didSet { Keychain.save(key) } }
    var model: String { didSet { d.set(model, forKey: "model") } }
    var secretary: Secretary {
        didSet {
            d.set(secretary.rawValue, forKey: Secretary.key)
            if secretary != oldValue { voice = secretary.voice }
        }
    }
    /// 用户给秘书起的名字，每位一个。
    var givenNames: [String: String] { didSet { d.set(givenNames, forKey: GivenName.key) } }
    /// 现在这位叫什么。界面照着它重画。
    var name: String { name(of: secretary) }
    func name(of who: Secretary) -> String { givenNames[who.rawValue] ?? who.born }
    func rename(_ typed: String) {
        let name = GivenName.tidy(typed)
        givenNames[secretary.rawValue] = name.isEmpty || name == secretary.born ? nil : name
    }
    var voice: String { didSet { d.set(voice, forKey: "voice") } }
    var speakReplies: Bool { didSet { d.set(speakReplies, forKey: "speakReplies") } }
    var look: Look { didSet { d.set(look.rawValue, forKey: "look") } }

    static let home = ""  // each person connects their own

    private init() {
        let who = Secretary.saved()
        base = d.string(forKey: "base") ?? Self.home
        key = Keychain.load()
        model = d.string(forKey: "model") ?? "qwen4-35b-a3b"
        secretary = who
        givenNames = GivenName.all()
        voice = d.string(forKey: "voice") ?? who.voice
        speakReplies = d.bool(forKey: "speakReplies")
        look = Look(rawValue: d.string(forKey: "look") ?? "") ?? .system
    }

    var server: Server? { Server(base: base, key: key) }
}

/// 用户自己的 AI 服务器。密钥只发给 https，或者就在这台机器上的地址。
struct Server: Equatable {
    let url: URL, key: String

    init?(base: String, key: String) {
        let t = base.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let u = URL(string: t.hasSuffix("/") ? String(t.dropLast()) : t), let host = u.host() else { return nil }
        guard u.scheme == "https" || (u.scheme == "http" && ["127.0.0.1", "localhost"].contains(host)) else { return nil }
        (url, self.key) = (u, key.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var near: Bool { url.scheme == "http" }

    /// 模拟器里听写、念话各有自己的口；别的时候都在同一个地址下面。
    func at(_ path: String) -> URL {
        if near, path == "audio/transcriptions" { return URL(string: "http://127.0.0.1:8178/v1/\(path)")! }
        if near, path == "audio/speech" { return URL(string: "http://127.0.0.1:8179/v1/\(path)")! }
        return url.appending(path: path)
    }

    func post(_ path: String, timeout: TimeInterval) -> URLRequest {
        var r = URLRequest(url: at(path), timeoutInterval: timeout)
        r.httpMethod = "POST"
        if !key.isEmpty { r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        return r
    }

    func json(_ path: String, _ body: [String: Any], timeout: TimeInterval) throws -> URLRequest {
        var r = post(path, timeout: timeout)
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        return r
    }
}

enum Keychain {
    private static let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "milo.server", kSecAttrAccount: "key"]

    static func load() -> String {
        var q = query, out: CFTypeRef?
        q[kSecReturnData] = true
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return "" }
        return String(decoding: d, as: UTF8.self)
    }

    static func save(_ key: String) {
        SecItemDelete(query as CFDictionary)
        guard !key.isEmpty else { return }
        var q = query
        q[kSecValueData] = Data(key.utf8)
        q[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }
}
