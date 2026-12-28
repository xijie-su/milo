import Foundation
import Testing
@testable import FreefallCore

@Suite struct GivenNameTests {
    @Test func whatTheUserTypedBecomesAName() {
        #expect(GivenName.tidy("  小 白\n") == "小 白")
        #expect(GivenName.tidy("“贾维斯”。") == "贾维斯")
        #expect(GivenName.tidy("José O'Neil") == "José O'Neil")
        #expect(GivenName.tidy("!!!") == "")
        #expect(GivenName.tidy(String(repeating: "长", count: 40)).count == GivenName.longest)
    }

    @Test func namesThatAreHardToCall() {
        let words = GivenName.everyday("# 注释\n[sounds]\nli 里李\n[words]\n老 师人\n[words3]\n计算器 办公室\n[heard]\n里昂 梁\n")
        #expect(words == ["老师", "老人", "计算器", "办公室"])
        #expect(GivenName.trouble("白", words: words) == .short)
        #expect(GivenName.trouble("Bo", words: words) == .short)
        #expect(GivenName.trouble("老师", words: words) == .everyday)
        #expect(GivenName.trouble("里昂", words: words) == nil)
        #expect(GivenName.trouble("Leon", words: words) == nil)
        #expect(GivenName.trouble("", words: words) == nil)
    }

    @Test func theBrainReadsTheNameFromAFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("milo-name-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = NameFile(directory: dir)
        try file.save("里昂")
        #expect(try JSONDecoder().decode([String: String].self, from: Data(contentsOf: file.url)) == ["name": "里昂"])
        try file.save("安娜")
        #expect(try JSONDecoder().decode([String: String].self, from: Data(contentsOf: file.url)) == ["name": "安娜"])
    }
}
