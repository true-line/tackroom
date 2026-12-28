import XCTest
@testable import TackroomCore

final class StableTests: XCTestCase {
    private let fm = FileManager.default
    private var root: URL!
    private var home: URL { root.appendingPathComponent("user") }
    private var container: URL { root.appendingPathComponent("container") }
    private var original: URL { home.appendingPathComponent(".codex") }
    private var stored: URL { container.appendingPathComponent("home/.codex") }
    private let codex = Harness(id: "codex", name: "Codex", folders: [".codex"])

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("tackroom-\(UUID().uuidString)")
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        try fm.createDirectory(at: container, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: container.path)
        try fm.removeItem(at: root)
    }

    private func stable(_ harness: Harness? = nil, openBy: @escaping (URL) -> [String] = { _ in [] }) -> Stable {
        Stable(harness: harness ?? codex, home: home, container: container, openBy: openBy)
    }

    private func write(_ text: String, to url: URL) throws {
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    private func read(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

    func testProtectMovesDataAndLinksToIt() throws {
        let auth = original.appendingPathComponent("auth.json")
        try write("token", to: auth)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: auth.path)

        try stable().protect()

        XCTAssertEqual(stable().state(of: ".codex"), .protected)
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: original.path), stored.path)
        XCTAssertEqual(try read(auth), "token")
        let mode = try fm.attributesOfItem(atPath: stored.appendingPathComponent("auth.json").path)[.posixPermissions]
        XCTAssertEqual(mode as? Int, 0o600)
    }

    func testRestorePutsARealFolderBack() throws {
        try write("token", to: original.appendingPathComponent("auth.json"))
        try stable().protect()
        try stable().restore()

        XCTAssertEqual(stable().state(of: ".codex"), .exposed)
        XCTAssertEqual(try read(original.appendingPathComponent("auth.json")), "token")
        XCTAssertFalse(fm.fileExists(atPath: stored.path))
    }

    func testProtectTwiceIsHarmless() throws {
        try write("token", to: original.appendingPathComponent("auth.json"))
        try stable().protect()
        try stable().protect()
        XCTAssertEqual(stable().state(of: ".codex"), .protected)
    }

    func testProtectFinishesAnInterruptedRun() throws {
        try write("token", to: stored.appendingPathComponent("auth.json"))
        XCTAssertEqual(stable().state(of: ".codex"), .unlinked)
        try stable().protect()
        XCTAssertEqual(try read(original.appendingPathComponent("auth.json")), "token")
    }

    func testRecreatedFolderIsLeftAlone() throws {
        try write("old", to: stored.appendingPathComponent("auth.json"))
        try write("new", to: original.appendingPathComponent("auth.json"))

        XCTAssertThrowsError(try stable().protect())
        XCTAssertThrowsError(try stable().restore())
        XCTAssertEqual(stable().state(of: ".codex"), .conflict)
        XCTAssertEqual(try read(stored.appendingPathComponent("auth.json")), "old")
        XCTAssertEqual(try read(original.appendingPathComponent("auth.json")), "new")
    }

    func testForeignLinkIsLeftAlone() throws {
        let elsewhere = root.appendingPathComponent("elsewhere")
        try write("token", to: elsewhere.appendingPathComponent("auth.json"))
        try fm.createSymbolicLink(at: original, withDestinationURL: elsewhere)

        XCTAssertEqual(stable().state(of: ".codex"), .linkedElsewhere(elsewhere.path))
        XCTAssertThrowsError(try stable().protect())
        XCTAssertEqual(try read(original.appendingPathComponent("auth.json")), "token")
    }

    func testFolderInUseIsNotMoved() throws {
        try write("token", to: original.appendingPathComponent("auth.json"))
        XCTAssertThrowsError(try stable(openBy: { _ in ["42"] }).protect()) {
            XCTAssertEqual($0 as? StableError, .inUse(path: self.original.path, pids: ["42"]))
        }
        XCTAssertEqual(stable().state(of: ".codex"), .exposed)
    }

    func testRestoreRefusesAFolderInUse() throws {
        try write("token", to: original.appendingPathComponent("auth.json"))
        try stable().protect()
        let busy = stable(openBy: { _ in ["42"] })
        let expected = StableError.inUse(path: stored.path, pids: ["42"])
        XCTAssertThrowsError(try busy.checkRestore()) { XCTAssertEqual($0 as? StableError, expected) }
        XCTAssertThrowsError(try busy.restore()) { XCTAssertEqual($0 as? StableError, expected) }
        XCTAssertEqual(stable().state(of: ".codex"), .protected)
    }

    func testMissingFolderIsReported() {
        XCTAssertThrowsError(try stable().protect()) {
            XCTAssertEqual($0 as? StableError, .nothingToDo("Codex"))
        }
    }

    func testFailedMoveLeavesTheFolderInPlace() throws {
        try write("token", to: original.appendingPathComponent("auth.json"))
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: container.path)
        XCTAssertThrowsError(try stable().protect())
        XCTAssertEqual(stable().state(of: ".codex"), .exposed)
        XCTAssertEqual(try read(original.appendingPathComponent("auth.json")), "token")
    }

    func testRelativeLinksStillResolve() throws {
        let shared = home.appendingPathComponent(".agents/skills/review")
        try write("skill", to: shared.appendingPathComponent("SKILL.md"))
        try write("token", to: original.appendingPathComponent("auth.json"))
        let skills = original.appendingPathComponent("skills")
        try fm.createDirectory(at: skills, withIntermediateDirectories: true)
        try fm.createSymbolicLink(
            atPath: skills.appendingPathComponent("review").path,
            withDestinationPath: "../../.agents/skills/review")
        try fm.createSymbolicLink(
            atPath: skills.appendingPathComponent("inside").path, withDestinationPath: "../auth.json")

        try stable().protect()

        XCTAssertEqual(try read(skills.appendingPathComponent("review/SKILL.md")), "skill")
        XCTAssertEqual(try read(skills.appendingPathComponent("inside")), "token")
        XCTAssertEqual(
            try fm.destinationOfSymbolicLink(atPath: stored.appendingPathComponent("skills/inside").path),
            "../auth.json")

        try stable().restore()
        XCTAssertEqual(try read(skills.appendingPathComponent("review/SKILL.md")), "skill")
    }

    func testHarnessWithNestedFoldersMovesOnlyThoseThatExist() throws {
        let harness = Harness(id: "x", name: "X", folders: [".local/share/x", ".config/x"])
        try write("token", to: home.appendingPathComponent(".local/share/x/auth.json"))
        try write("other", to: home.appendingPathComponent(".local/share/y/auth.json"))

        try stable(harness).protect()

        XCTAssertEqual(stable(harness).state(of: ".local/share/x"), .protected)
        XCTAssertEqual(stable(harness).state(of: ".config/x"), .missing)
        XCTAssertEqual(try read(home.appendingPathComponent(".local/share/y/auth.json")), "other")
    }

    func testCatalogHasUniqueIDsAndFolders() {
        XCTAssertEqual(Set(Harness.all.map(\.id)).count, Harness.all.count)
        let folders = Harness.all.flatMap(\.folders)
        XCTAssertEqual(Set(folders).count, folders.count)
    }

    func testProgramsHaveATeamToCheck() {
        for program in Harness.all.compactMap(\.program) {
            XCTAssertNotNil(program.team.range(of: "^[A-Z0-9]{10}$", options: .regularExpression), program.command)
        }
    }
}
