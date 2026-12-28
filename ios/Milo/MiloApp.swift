import AppIntents
import SwiftUI

@main struct MiloApp: App {
    @State private var milo = Milo.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(milo)
                .tint(P.canopy)
                .task { Rehearsal.start(milo); dress() }
                .onChange(of: milo.settings.look) { dress() }
        }
        .onChange(of: phase) { _, p in
            if p == .active { Task { await milo.look() } }
            if p == .background, milo.talking { milo.stopTalking() }
        }
    }
}

/// 浅色深色管到整个窗口，弹出来的页也一样。
@MainActor private func dress() {
    let look = Settings.shared.look
    for case let s as UIWindowScene in UIApplication.shared.connectedScenes {
        for w in s.windows { w.overrideUserInterfaceStyle = look == .system ? .unspecified : look == .dark ? .dark : .light }
    }
}

typealias P = Theme.Palette

/// 快捷指令、Siri、操作按钮都能叫它。
struct AskMilo: AppIntent {
    static let title: LocalizedStringResource = "交代米洛一件事"
    static let description = IntentDescription("打开米洛，把要做的事交给它。")
    static let openAppWhenRun = true
    @Parameter(title: "要做的事", requestValueDialog: "要我做什么？") var text: String

    @MainActor func perform() async throws -> some IntentResult {
        Milo.shared.fresh()
        Milo.shared.send(text)
        return .result()
    }
}

struct TalkToMilo: AppIntent {
    static let title: LocalizedStringResource = "和米洛说话"
    static let description = IntentDescription("打开米洛，直接开始说话。")
    static let openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        Milo.shared.startTalking()
        return .result()
    }
}

struct MiloShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: TalkToMilo(), phrases: ["和\(.applicationName)说话", "叫\(.applicationName)"], shortTitle: "说话", systemImageName: "waveform")
        AppShortcut(intent: AskMilo(), phrases: ["交代\(.applicationName)一件事", "让\(.applicationName)做件事"], shortTitle: "交代一件事", systemImageName: "text.bubble")
    }
}
