import XCTest

@testable import Johnny

final class JohnnyTests: XCTestCase {
    func testSmoke() async throws {
        guard ProcessInfo.processInfo.environment["JOHNNY_SMOKE"] == "1" else {
            throw XCTSkip("Set JOHNNY_SMOKE=1 for a real Wine run.")
        }
        let wine = Component.wine
        for component in Component.allCases { try await component.install { print($0) } }
        var b = Bottle(name: "Smoke")
        let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Sample/Starfall.exe")
        for renderer in [Graphics.dxvk, .wine, .vulkan] {
            b.graphics = renderer
            let runner = Runner(wine: wine.location, bottle: b)
            print(runner.prefix.path)
            try await runner.run([file.path, "--smoke"], cwd: Paths.root) { print($0) }
        }
        try FileManager.default.removeItem(at: Paths.prefix(b.id))
        try FileManager.default.removeItem(at: Paths.log(b.id))
        try? FileManager.default.removeItem(at: Paths.log(b.id).appendingPathExtension("previous"))
    }

    func testLibrary() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let library = Library.initial()
        try library.save(file)
        XCTAssertEqual(try Library.load(file), library)
        try Data("{}".utf8).write(to: file)
        XCTAssertThrowsError(try Library.load(file))
    }

    func testArguments() {
        var p = Program(bottle: UUID(), name: "Test", path: "/tmp/Setup File.msi")
        p.arguments = "VALUE=hello world\n$(touch BAD)"
        XCTAssertEqual(
            p.command, ["msiexec", "/i", #"Z:\tmp\Setup File.msi"#, "VALUE=hello world", "$(touch BAD)"])
        p.path = "/tmp/Test Game.exe"
        XCTAssertEqual(p.command.count, 3)
    }

    func testEnvironment() throws {
        var b = Bottle(name: "Games")
        b.graphics = .dxvk
        b.hud = true
        b.fps = 60
        b.environment = "TEST=foo=bar"
        let r = Runner(wine: Component.wine.location, bottle: b)
        let env = try r.environment(forGame: true)
        XCTAssertEqual(env["TEST"], "foo=bar")
        XCTAssertEqual(env["WINEPREFIX"], Paths.prefix(b.id).path)
        XCTAssertEqual(env["DXVK_FRAME_RATE"], "60")
        XCTAssertNil(try r.environment(forGame: false)["TEST"])
        for setting in ["WINEPREFIX=/tmp", "PATH=.", "DYLD_INSERT_LIBRARIES=bad", "BAD"] {
            b.environment = setting
            XCTAssertThrowsError(try b.variables())
        }
    }

    func testBottleRuntime() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appending(path: UUID().uuidString + " local build")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        let executable = folder.appending(path: "wine64")
        let server = folder.appending(path: "wineserver")
        var b = Bottle(name: "Local", graphics: .runtime)
        XCTAssertEqual(try b.runtime(defaultPath: ""), Component.wine.location)
        b.runtimePath = executable.path
        try fm.createSymbolicLink(at: executable, withDestinationURL: URL(filePath: "/usr/bin/true"))
        XCTAssertThrowsError(try b.runtime(defaultPath: ""))
        try fm.createSymbolicLink(at: server, withDestinationURL: URL(filePath: "/usr/bin/true"))
        XCTAssertEqual(try b.runtime(defaultPath: "/missing/wine"), executable)
        b.environment = "WINEESYNC=1\nROSETTA_ADVERTISE_AVX=1\nGAME_ONLY=1"
        let runner = Runner(wine: try b.runtime(defaultPath: ""), bottle: b)
        XCTAssertEqual(runner.server, server)
        for game in [false, true] {
            let env = try runner.environment(forGame: game)
            XCTAssertEqual(env["WINEESYNC"], "1")
            XCTAssertEqual(env["ROSETTA_ADVERTISE_AVX"], "1")
            XCTAssertNil(env["WINE_D3D_CONFIG"])
            XCTAssertEqual(env["GAME_ONLY"], game ? "1" : nil)
        }
        let library = Library(bottles: [b], programs: [])
        let file = folder.appending(path: "Library.json")
        try library.save(file)
        XCTAssertEqual(try Library.load(file), library)
        let dxvk = GameProfile(path: .dxvk).applied(to: b)
        XCTAssertThrowsError(try dxvk.runtime(defaultPath: ""))
        try fm.removeItem(at: executable)
        XCTAssertThrowsError(try b.runtime(defaultPath: Component.wine.location.path))
    }

    func testChecksum() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("abc".utf8).write(to: file)
        XCTAssertThrowsError(try Component.verify(file, checksum: "wrong"))
        try Component.verify(
            file, checksum: "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }
}

extension JohnnyTests {
    func testCopyRemapsOnlyInternalFiles() {
        let id = UUID()
        let copy = UUID()
        let path = "/drive_c/Program Files/Example/test.exe"
        var p = Program(bottle: id, name: "A", path: Paths.prefix(id).path + path)
        p.workingDirectory = Paths.prefix(id).path
        p.artwork = "/tmp/cover.png"
        p.launches = 5
        let other = p.cloned(in: copy)
        XCTAssertEqual(other.path, Paths.prefix(copy).path + path)
        XCTAssertEqual(other.workingDirectory, Paths.prefix(copy).path)
        XCTAssertEqual(other.artwork, p.artwork)
        XCTAssertNotEqual(other.id, p.id)
        XCTAssertEqual(other.launches, 0)
    }

    func testScanSkipsLinksAndUninstallers() throws {
        let fm = FileManager.default
        let drive = fm.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: drive) }
        let folder = drive.appending(path: "Program Files/Test Game")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "Game.EXE")
        try Data().write(to: file)
        try Data().write(to: folder.appending(path: "unins000.exe"))
        try fm.createSymbolicLink(at: folder.appending(path: "other.exe"), withDestinationURL: file)
        XCTAssertEqual(Paths.apps(in: drive).map(\.lastPathComponent), ["Game.EXE"])
    }
}

extension JohnnyTests {
    func testGraphicsProbe() async throws {
        guard ProcessInfo.processInfo.environment["JOHNNY_LAB"] == "1" else {
            throw XCTSkip("Set JOHNNY_LAB=1 to test graphics drivers.")
        }
        for c in Component.allCases { try await c.install { print($0) } }
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let probe = GraphicsProbe(
            wine: Component.wine.location, executable: root.appending(path: "Diagnostics/GraphicsCheck.exe"))
        let report = try await probe.run { print($0) }
        print(report.summary)
        XCTAssertEqual(report.values["dxvk.ps5"], "1")
        XCTAssertNotNil(report.values["vk.vulkan"])
        if report.values["12.model"] == "60" { XCTAssertEqual(report.values["12.compute6"], "1") }
    }
}
