import Foundation
import Testing
@testable import FreefallApp

@Suite @MainActor struct WorkBuddySignInTests {
    func run(_ script: String) async -> (WorkBuddySignIn.Step, Bool) {
        let s = WorkBuddySignIn()
        var signedIn = false
        s.tool = { ("/bin/sh", ["-c", script]) }
        s.start { signedIn = true }
        for _ in 0..<200 {
            if case .waiting = s.step { try? await Task.sleep(for: .milliseconds(20)) } else { break }
        }
        return (s.step, signedIn)
    }

    @Test func followsTheProgram() async {
        #expect(await run("echo page https://example.cn/login; echo ok") == (.done, true))
        #expect(await run("echo error 没装; exit 1") == (.failed("没装"), false))
        let (step, signedIn) = await run("exit 1")
        guard case .failed(let why) = step else { Issue.record("\(step)"); return }
        #expect(!why.isEmpty && !signedIn)
    }

    @Test func showsThePageAndCanBeCancelled() async {
        let s = WorkBuddySignIn()
        s.tool = { ("/bin/sh", ["-c", "echo page https://example.cn/login; exec sleep 20"]) }
        s.start { Issue.record("not signed in") }
        for _ in 0..<200 where s.step == .waiting(nil) { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(s.step == .waiting(URL(string: "https://example.cn/login")))
        s.cancel()
        #expect(s.step == .idle)
    }

    @Test func advisersAreModelsItOffers() {
        #expect(WorkBuddyRow.models.contains { $0.id == HelpersSections.advisers["workbuddy"] })
    }
}
