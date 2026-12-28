import FreefallClient
import FreefallCore
import Testing
@testable import FreefallApp

/// Local change: changing the mode closes the session. Turning hands-free voice
/// on right after used to be refused; now it connects first.
@MainActor
@Suite struct LiveWhileClosedTests {
    func closed(_ outcome: BrainProcess.Outcome?) -> (AppState, () -> Int) {
        let state = onboardingState()
        state.autoStartBrain = true
        state.brainURL = "ws://127.0.0.1:8765/v1/session"
        state.consent = Disclosure.Consent(accepted: Set(state.recipients(includeLive: false)))
        state.lastBrainKeptVoice = true
        var starts = 0
        state.ensureBrain = { _, done in starts += 1; if let outcome { done(outcome) } }
        return (state, { starts })
    }

    @Test func itConnectsFirstAndAsksForNoCloudConsent() {
        let (state, starts) = closed(nil)
        state.setLive(true)
        #expect(starts() == 1 && state.status == .connecting && state.liveWhenConnected)
        #expect(!state.live && !state.wantsLive && !state.needsDisclosure)
        #expect(state.overlay.model.state != .error)
    }

    @Test func aFailedConnectionNeverOpensTheMicrophoneLater() {
        let (state, starts) = closed(.failed("no brain"))
        state.setLive(true)
        #expect(starts() == 1 && !state.liveWhenConnected && !state.live)
    }
}
