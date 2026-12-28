import Foundation
import Observation

/// 派给别的设备的一件活。
struct Work: Codable, Identifiable, Equatable {
    enum State: String, Codable { case running, done, failed, stopped }
    var id = UUID()
    let device: String
    let task: String
    var state = State.running
    var result = ""
    var began = Date()
    var ended: Date?
}

struct Message: Codable, Identifiable, Equatable {
    enum Role: String, Codable { case user, assistant }
    var id = UUID()
    let role: Role
    var text = ""
    var pictures: [String] = []
    var work: [Work] = []
    var notes: [String] = []
    var input = 0
    var output = 0
    var at = Date()
    var trouble: String?
    var tokens: Int { input + output }
}

struct Chat: Codable, Identifiable, Equatable {
    var id = UUID(), title = "", updated = Date(), messages: [Message] = []
    var tokens: Int { messages.reduce(0) { $0 + $1.tokens } }
}

/// 聊天、记住的事、用量，都只存在这台手机里。
@MainActor @Observable final class Store {
    static let shared = Store()
    private(set) var chats: [Chat] = []
    private(set) var facts: [String] = []
    private(set) var usage = TokenBook()

    @ObservationIgnored let folder: URL

    init(folder: URL? = nil) {
        self.folder = folder ?? URL.applicationSupportDirectory.appending(path: "Milo")
        for sub in ["chats", "pictures"] { try? FileManager.default.createDirectory(at: self.folder.appending(path: sub), withIntermediateDirectories: true) }
        let files = (try? FileManager.default.contentsOfDirectory(at: self.folder.appending(path: "chats"), includingPropertiesForKeys: nil)) ?? []
        chats = files.compactMap { read(Chat.self, $0) }.sorted { $0.updated > $1.updated }
        facts = read([String].self, self.folder.appending(path: "facts.json")) ?? []
        usage = TokenBook.read(self.folder.appending(path: "usage.json"))
    }

    private func read<T: Decodable>(_ t: T.Type, _ u: URL) -> T? { (try? Data(contentsOf: u)).flatMap { try? JSONDecoder().decode(t, from: $0) } }
    private func write(_ v: some Encodable, _ name: String) {
        try? JSONEncoder().encode(v).write(to: folder.appending(path: name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func save(_ c: Chat) {
        chats.removeAll { $0.id == c.id }
        guard !c.messages.isEmpty else { return }
        chats.insert(c, at: chats.firstIndex { $0.updated <= c.updated } ?? chats.endIndex)
        write(c, "chats/\(c.id).json")
    }

    func delete(_ c: Chat) {
        chats.removeAll { $0.id == c.id }
        try? FileManager.default.removeItem(at: folder.appending(path: "chats/\(c.id).json"))
        for p in c.messages.flatMap(\.pictures) { try? FileManager.default.removeItem(at: picture(p)) }
    }

    func picture(_ name: String) -> URL { folder.appending(path: "pictures/\(name)") }

    func keep(_ jpeg: Data) -> String {
        let name = UUID().uuidString + ".jpg"
        try? jpeg.write(to: picture(name), options: .atomic)
        return name
    }

    func remember(_ fact: String) {
        let f = fact.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !f.isEmpty, !facts.contains(f) else { return }
        facts.append(f)
        write(facts, "facts.json")
    }

    func forget(_ i: Int) {
        guard facts.indices.contains(i) else { return }
        facts.remove(at: i)
        write(facts, "facts.json")
    }

    func spent(_ model: String, input: Int, output: Int) {
        usage.add(model, input: input, output: output)
        write(usage, "usage.json")
    }
}
