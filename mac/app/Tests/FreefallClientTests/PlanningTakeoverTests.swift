import Foundation
import Testing
@testable import FreefallClient
@testable import FreefallCore

@Suite struct PlanningTakeoverTests {
    @MainActor @Test func stopPendingPlanningBeforeTheFirstCommand() {
        var cfg = SessionConfig()
        cfg.mode = .drive
        cfg.driveConsent = true
        cfg.captureEnabled = false
        let session = ClientSession(config: cfg)
        session.handle(Envelope(type: EventType.labelUpdated, ts: 0, data: ["label": "Thinking"]))
        #expect(session.inFlight == nil && session.queue.isEmpty)
        session.userInput(.interrupt)
        #expect(session.connection.sentEvents == 1)
        session.userInput(.interrupt)
        #expect(session.connection.sentEvents == 1)
        session.handle(Envelope(type: EventType.labelUpdated, ts: 0, data: ["label": "Paused"]))
        session.handle(Envelope(type: EventType.labelUpdated, ts: 1, data: ["label": "Thinking"]))
        session.userInput(.interrupt)
        #expect(session.connection.sentEvents == 2)
    }

    @MainActor @Test func takeoverUsesTheExistingInputThresholdAndStopsLateCommands() {
        var config = SessionConfig()
        config.mode = .dryRun
        let s = ClientSession(config: config)
        let tap = UserInputTap(clock: s.clock)
        tap.agentBusy = { s.acceptsTakeover }
        tap.onDecision = { d, _ in s.userInput(d) }
        s.handle(Envelope(type: EventType.labelUpdated, ts: 0, data: ["label": "Thinking"]))
        #expect(s.acceptsTakeover)
        #expect(tap.handle(ObservedInput(kind: .keyDown, userData: Freefall.eventTag, time: 0)) == .ignore)
        for i in 0..<8 {
            tap.handle(ObservedInput(kind: .mouseMove, time: 0.01 * Double(i), x: 12 * Double(i), y: 0))
        }
        #expect(!s.acceptsTakeover && s.connection.sentEvents == 1)
        s.handle(Envelope(type: EventType.labelUpdated, ts: 1, data: ["label": "Working"]))
        s.handle(Envelope(type: EventType.commands, ts: 1,
                          data: ["cmds": [["cmd_id": "late", "line": "click 10 10", "mode": "dry-run"]]]))
        #expect(!s.acceptsTakeover && !s.busy && s.queue.isEmpty && s.connection.sentEvents == 1)
        s.handle(Envelope(type: EventType.labelUpdated, ts: 2, data: ["label": "Paused"]))
        #expect(!s.acceptsTakeover)
        s.handle(Envelope(type: EventType.labelUpdated, ts: 3, data: ["label": "Working"]))
        #expect(s.acceptsTakeover)
    }

    @MainActor @Test func onlyEscStopsATaskThatHasNotTouchedTheScreen() {
        var config = SessionConfig()
        config.mode = .dryRun
        let s = ClientSession(config: config)
        func may(_ k: ObservedInput.Kind, _ d: InputArbiter.Decision = .interrupt, key: UInt16? = nil) -> Bool {
            s.isTakeover(d, by: ObservedInput(kind: k, keyCode: key, time: 0))
        }
        s.handle(Envelope(type: EventType.labelUpdated, ts: 0, data: ["label": "Thinking"]))
        #expect(!may(.mouseMove) && !may(.scroll))
        #expect(!s.handsBusy(now: s.clock.now()))  // moving the pointer is not work
        #expect(may(.keyDown, key: Keys.escapeKeyCode) && may(.keyDown, .killAll))
        s.handle(Envelope(type: EventType.commands, ts: 1, data: ["cmds": [["cmd_id": "a", "line": "click 10 10", "mode": "dry-run"]]]))
        #expect(may(.mouseMove) && may(.scroll) && may(.keyDown, key: 0) && may(.mouseDown))  // it acts now: any input takes over
        s.handle(Envelope(type: EventType.labelUpdated, ts: 2, data: ["label": "Listening"]))
        s.handle(Envelope(type: EventType.labelUpdated, ts: 3, data: ["label": "Thinking"]))
        #expect(!may(.mouseMove) && !may(.keyDown, key: 0) && !may(.mouseDown) && !may(.mouseDrag))  // the next task starts afresh
    }

    @MainActor @Test func theFirstCommandWaitsForTheHandsToRest() async throws {
        var config = SessionConfig()
        config.mode = .dryRun
        let s = ClientSession(config: config)
        s.handle(Envelope(type: EventType.labelUpdated, ts: 0, data: ["label": "Thinking"]))
        #expect(!s.isTakeover(.interrupt, by: ObservedInput(kind: .keyDown, keyCode: 0, time: 0)))
        let typed = s.clock.now()
        #expect(s.handsBusy(now: typed) && !s.handsBusy(now: typed + ClientSession.handsRest + 0.1))
        s.handle(Envelope(type: EventType.commands, ts: 1, data: ["cmds": [["cmd_id": "a", "line": "click 10 10", "mode": "dry-run"]]]))
        #expect(s.queue.count == 1 && s.inFlight == nil)  // held, not dropped
        #expect(!s.isTakeover(.interrupt, by: ObservedInput(kind: .mouseDown, time: 0)))  // still theirs, still not a stop
        for _ in 0..<60 where !s.queue.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        #expect(s.queue.isEmpty)  // hands off: it ran
        #expect(s.isTakeover(.interrupt, by: ObservedInput(kind: .mouseDown, time: 0)))
    }

    @MainActor @Test func speakingIsNotTouchingTheScreen() {
        var config = SessionConfig()
        config.mode = .dryRun
        let s = ClientSession(config: config)
        s.handle(Envelope(type: EventType.labelUpdated, ts: 0, data: ["label": "Thinking"]))
        #expect(!s.isTakeover(.interrupt, by: ObservedInput(kind: .keyDown, keyCode: 0, time: 0)))
        s.handle(Envelope(type: EventType.commands, ts: 1, data: ["cmds": [["cmd_id": "a", "line": "say 好的", "mode": "dry-run"]]]))
        #expect(s.queue.isEmpty)  // said at once, also while the user types
        #expect(!s.isTakeover(.interrupt, by: ObservedInput(kind: .keyDown, keyCode: 0, time: 0)))
    }

    @MainActor @Test func typingDuringGuideBackgroundOrConfirmationDoesNotCancelTheTask() {
        for mode in InputMode.allCases {
            var config = SessionConfig()
            config.mode = mode
            let s = ClientSession(config: config)
            #expect(!s.acceptsTakeover)
            s.handle(Envelope(type: EventType.labelUpdated, ts: 0, data: ["label": "Thinking"]))
            #expect(s.acceptsTakeover == (mode == .dryRun || mode == .drive))
            s.handle(Envelope(type: EventType.labelUpdated, ts: 1, data: ["label": "Waiting for you"]))
            #expect(!s.acceptsTakeover)
            s.handle(Envelope(type: EventType.labelUpdated, ts: 2, data: ["label": "Listening"]))
            #expect(!s.acceptsTakeover)
        }
    }
}
