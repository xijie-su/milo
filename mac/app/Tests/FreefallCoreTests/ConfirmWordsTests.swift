import Testing
@testable import FreefallCore

/// The confirmation card in plain words (the tests run in English).
@Suite struct ConfirmWordsTests {
    @Test(arguments: [
        (#"type "你好" (replaces all the text there)"#, "It wants to type “你好”. Everything written there now will be gone."),
        ("press cmd+delete", "It wants to press Delete: what is selected will be deleted."),
        (#"press #2 (button "OK" in dialog "Empty Trash?")"#, "It wants to click “OK”. In “Empty Trash?”."),
        (#"press return (button "Send")"#, "It wants to click “Send”. Return may send it."),
        (#"press return (field "Message")"#, "It wants to press ↩. Return may send it."),
        ("press cmd+q", "It wants to press ⌘ Q."),
        ("click 30 40", "It wants to click on the screen."),
        (#"open "Mail""#, "It wants to open “Mail”."),
        ("something else", "something else"),
    ]) func saysItPlainly(_ line: String, _ want: String) {
        #expect(ConfirmWords.plain(line) == want)
    }
}
