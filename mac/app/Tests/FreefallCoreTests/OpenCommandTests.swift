import Foundation
import Testing
@testable import FreefallCore

/// `open "name"`: the line instant commands send for "open Safari" and
/// "open the Downloads folder" (src/freefall/instant.py).
@Suite struct OpenCommandTests {
    @Test func parses() throws {
        #expect(CommandParser.parse("open \"Safari\"")?.command == .open(target: "Safari"))
        #expect(CommandParser.parse("open \"~/Projects\"")?.command == .open(target: "~/Projects"))
        #expect(CommandParser.parse("open \"\"")?.command == nil)
        #expect(CommandParser.parse("Open the app and click Send") == nil)  // prose
        let c = Command.open(target: "Safari")
        #expect(c.verb == "open" && c.isMutating && c.point == nil)
        var held = HeldState()
        #expect(try EventPlanner.plan(c, mapping: nil, held: &held).isEmpty)  // no input events
    }

    let home = "/Homes/me"
    let folders: Set<String> = ["/Homes/me", "/Homes/me/Downloads", "/Homes/me/Desktop", "/Homes/me/Projects", "/Applications"]
    let apps: [String: [String]] = [
        "/Applications": ["Safari.app", "Visual Studio Code.app", "Notes.txt"],
        "/System/Applications": ["System Settings.app", "Notes.app"],
        "/System/Applications/Utilities": ["Terminal.app"],
    ]

    func resolve(_ name: String) -> OpenTarget? {
        OpenTarget.resolve(name, home: home, isFolder: { folders.contains($0) }, list: { apps[$0] ?? [] })
    }

    @Test func resolvesFoldersAndApps() {
        #expect(resolve("downloads") == .folder(path: "/Homes/me/Downloads"))
        #expect(resolve("Desktop") == .folder(path: "/Homes/me/Desktop"))
        #expect(resolve("home") == .folder(path: "/Homes/me"))
        #expect(resolve("applications") == .folder(path: "/Applications"))
        #expect(resolve("~/Projects") == .folder(path: "/Homes/me/Projects"))
        #expect(resolve("~") == .folder(path: "/Homes/me"))
        #expect(resolve("safari") == .app(path: "/Applications/Safari.app"))
        #expect(resolve("visual studio code") == .app(path: "/Applications/Visual Studio Code.app"))
        #expect(resolve("System Settings") == .app(path: "/System/Applications/System Settings.app"))
        #expect(resolve("terminal.app") == .app(path: "/System/Applications/Utilities/Terminal.app"))
        #expect(resolve("Notes") == .app(path: "/System/Applications/Notes.app"))  // never Notes.txt
    }

    /// 中文名字、桌面上的文件夹：不用去双击图标。
    @Test func findsFoldersByTheirChineseNamesAndByNameAlone() {
        let folders: Set<String> = ["/Homes/me", "/Homes/me/Desktop", "/Homes/me/Downloads", "/Homes/me/Desktop/发票", "/Homes/me/Downloads/2026",
                                    "/Homes/me/Desktop/Safari", "/Homes/me/.ssh", "/Homes/me/Desktop/..", "/etc"]
        func at(_ n: String) -> OpenTarget? { OpenTarget.resolve(n, home: home, isFolder: { folders.contains($0) }, list: { apps[$0] ?? [] }) }
        #expect(at("桌面") == .folder(path: "/Homes/me/Desktop"))
        #expect(at("下载") == .folder(path: "/Homes/me/Downloads"))
        #expect(at("发票") == .folder(path: "/Homes/me/Desktop/发票"))
        #expect(at("桌面/发票") == .folder(path: "/Homes/me/Desktop/发票"))
        #expect(at("Downloads/2026") == .folder(path: "/Homes/me/Downloads/2026"))
        #expect(at("Safari") == .app(path: "/Applications/Safari.app"))  // the app comes first
        for bad in [".ssh", "..", "桌面/../../../etc", "桌面/没有", "发票.txt"] { #expect(at(bad) == nil) }
    }

    @Test func refusesFilesMissingThingsAndTraversal() {
        #expect(resolve("Nonexistent") == nil)
        #expect(resolve("") == nil)
        #expect(resolve("~/Projects/../../../etc") == nil)  // standardized, not a known folder
        #expect(resolve("/etc/passwd") == nil)  // only plain folders, never files
        #expect(resolve("~/Downloads/../Desktop") == .folder(path: "/Homes/me/Desktop"))
        #expect(resolve("Utilities/Terminal") == nil)  // app names have no slash
        #expect(resolve("~someone") == nil)
    }
}
