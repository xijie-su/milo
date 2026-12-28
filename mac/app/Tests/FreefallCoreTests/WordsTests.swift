import Foundation
import Testing
@testable import FreefallCore

/// The app in eight languages: the tables are complete, values land in the right place, and what the user says to be
/// remembered is kept in every language.
@Suite struct WordsTests {
    static let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/i18n").standardized
    static func table(_ code: String) throws -> [String: String] {
        Words.parse(try String(contentsOf: dir.appendingPathComponent("\(code).tsv"), encoding: .utf8))
    }

    @Test func languageIsTheChosenOneThenTheSystemsThenEnglish() {
        #expect(Words.pick(forced: nil, chosen: "de", system: ["ja-JP"]) == "de")
        #expect(Words.pick(forced: nil, chosen: nil, system: ["ja-JP", "zh-Hans"]) == "ja")
        #expect(Words.pick(forced: nil, chosen: nil, system: ["zh-Hant-TW"]) == "zh")
        #expect(Words.pick(forced: nil, chosen: "xx", system: ["it-IT"]) == "en")
        #expect(Words.pick(forced: nil, chosen: nil, system: []) == "en")
        #expect(Words.pick(forced: "fr", chosen: "de", system: ["ja"]) == "fr")
    }

    @Test func valuesMayMove() {
        let t = ["还剩 {0} 步，共 {1} 步": "{1} steps, {0} left"]
        #expect(Words.say("还剩 {0} 步，共 {1} 步", ["2", "9"], in: t) == "9 steps, 2 left")
        #expect(Words.say("还剩 {0} 步，共 {1} 步", ["2", "9"], in: [:]) == "还剩 2 步，共 9 步")
        #expect(Words.say("{0} 说 {5}", ["{1}"], in: [:]) == "{1} 说 {5}", "a value that looks like a hole is left alone")
        let p: Phrase = "一 \(1)，" + "二 \(2) \(3)"
        #expect(p.key == "一 {0}，二 {1} {2}" && p.values == ["1", "2", "3"])
    }

    @Test func everyLanguageHasTheSameWords() throws {
        let english = try Self.table("en")
        #expect(english.count > 800)
        func holes(_ s: String) -> Set<Substring> { Set(s.split(separator: "{", omittingEmptySubsequences: false).dropFirst().compactMap { $0.first?.isNumber == true && $0.dropFirst().first == "}" ? $0.prefix(1) : nil }) }
        for code in Words.codes where code != "zh" {
            let t = try Self.table(code)
            #expect(Set(t.keys) == Set(english.keys), "\(code)")
            for (k, v) in t { #expect(holes(k) == holes(v), "\(code): \(k)") }
        }
    }

    @Test func rememberInEveryLanguage() {
        let kept = [
            "Milo, 覚えておいて、私は左利きです": "私は左利きです", "猫の名前はタマだと覚えておいて": "猫の名前はタマだ", "これからは短く答えて": "これからは短く答えて",
            "기억해 줘, 나는 채식을 해": "나는 채식을 해", "앞으로 짧게 대답해 줘": "앞으로 짧게 대답해 줘",
            "Recuerda que uso Firefox": "uso Firefox", "Llámame Ana, por favor": "Llámame Ana, por favor", "Milo, a partir de ahora responde en español": "a partir de ahora responde en español",
            "Retiens que je travaille le samedi": "je travaille le samedi", "Souviens-toi que je suis allergique aux noix": "je suis allergique aux noix", "Appelle-moi Luc": "Appelle-moi Luc",
            "Merk dir, dass ich Vegetarier bin": "ich Vegetarier bin", "Hey Milo, antworte": nil, "Nenn mich Max": "Nenn mich Max",
            "Запомни, что я работаю по субботам": "я работаю по субботам", "Зови меня Аня": "Зови меня Аня",
        ] as [String: String?]
        for (said, want) in kept { #expect(MemoryStore.statedPreference(in: said) == want, "\(said)") }
        for said in ["Abre Safari", "Öffne den Kalender", "Ouvre la météo", "Открой календарь", "カレンダーを開いて", "사파리 열어 줘", "Recuerda", "Merk dir das"] {
            #expect(MemoryStore.statedPreference(in: said) == nil, "\(said)")
        }
    }
}

@Suite struct DailyCountTests {
    @Test func sendsThreeThingsAndNoMore() throws {
        let o = try #require(try JSONSerialization.jsonObject(with: DailyCount.body(platform: "mac", version: "1.2.0-beta (7)", language: "de")) as? [String: String])
        #expect(o == ["p": "mac", "v": "1.2.0", "l": "de"])
    }

    @Test func onceADayAgainAfterAFailureAndNeverWhenOff() async {
        var sent = 0
        func tell(_ told: String?, off: Bool = false, works: Bool = true) async -> String? { await DailyCount.tell(today: "2026-12-26", told: told, off: off) { sent += 1; return works } }
        #expect(await tell(nil) == "2026-12-26" && sent == 1)
        #expect(await tell("2026-12-26") == nil && sent == 1)
        #expect(await tell("2026-12-25", works: false) == nil && sent == 2)
        #expect(await tell("2026-12-25") == "2026-12-26" && sent == 3)
        #expect(await tell(nil, off: true) == nil && sent == 3)
        #expect(DailyCount.day(Date(timeIntervalSince1970: 0)) == "1970-1-1")
    }
}

@MainActor @Suite struct DeveloperNoteTests {
    static func fresh() -> UserDefaults { let d = UserDefaults(suiteName: "note.\(UUID())")!; return d }

    @Test func aNoteCarriesWhatWasWrittenAndThreeWords() throws {
        let o = try #require(try JSONSerialization.jsonObject(with: DeveloperNote.body(" 好用\n\"真的\" ", " 微信 abc ", platform: "ios", version: "1.2 (3)", language: "zh")) as? [String: String])
        #expect(o == ["p": "ios", "v": "1.2", "l": "zh", "t": "好用\n\"真的\"", "c": "微信 abc"])
    }

    @Test func fiveHundredLettersAndNoMore() {
        let n = DeveloperNote(Self.fresh()) { _ in 204 }
        n.text = String(repeating: "字", count: 501); n.contact = String(repeating: "a", count: 200)
        #expect(n.length == 500 && n.contact.count == 100)
        n.text = " \n "
        #expect(!n.ready)
    }

    @Test func oneADayAndAFailureMayBeTriedAgain() async {
        var answers: [Int?] = [nil, 500, 204, 429], sent = 0
        let n = DeveloperNote(Self.fresh()) { _ in sent += 1; return answers.removeFirst() }
        n.text = "你好"
        await n.send(now: Date(timeIntervalSince1970: 0)); #expect(n.state == .failed && n.text == "你好")
        await n.send(now: Date(timeIntervalSince1970: 0)); #expect(n.state == .failed)
        await n.send(now: Date(timeIntervalSince1970: 0)); #expect(n.state == .sent && n.text.isEmpty)
        n.text = "还有"
        await n.send(now: Date(timeIntervalSince1970: 60)); #expect(n.state == .tooMany && sent == 3 && n.text == "还有")
        await n.send(now: Date(timeIntervalSince1970: 200_000)); #expect(n.state == .tooMany && sent == 4)
    }

    @Test func chinaGoesToBeijing() {
        #expect(MiloServer.note("Asia/Shanghai").host == "81.70.243.47" && MiloServer.used("Asia/Urumqi").host == "81.70.243.47")
        #expect(MiloServer.used("Asia/Tokyo").host == "milo.43-165-166-145.sslip.io" && MiloServer.note("Europe/Berlin").host == "milo-note.43-165-166-145.sslip.io")
    }
}
