import CryptoKit
import Foundation

enum Component: String, CaseIterable, Identifiable {
    case wine = "Wine 11.0"
    case dxvk = "DXVK for macOS"
    var id: Self { self }
    var size: String { self == .wine ? "185 MB" : "2.8 MB" }
    var download: URL {
        URL(
            string: self == .wine
                ? "https://github.com/Gcenx/macOS_Wine_builds/releases/download/11.0_1/wine-stable-11.0_1-macos-x64.tar.xz"
                : "https://github.com/Gcenx/DXVK-macOS/releases/download/v1.10.3-20230507-repack/dxvk-macOS-async-v1.10.3-20230507-repack.tar.gz"
        )!
    }
    var checksum: String {
        self == .wine
            ? "b50dc50ec7f41d58b115a6b685d4d1315ba3c797bd3aa0f49213f2703cb82388"
            : "acd1520ad105d8ef124a09c8e11a259a5dc8bdc565ad18e0e52693f9807b2477"
    }
    var folder: URL {
        Paths.root.appending(path: self == .wine ? "Runtime/Wine-11.0_1" : "Runtime/DXVK-1.10.3")
    }
    var location: URL {
        folder.appending(
            path: self == .wine
                ? "Wine Stable.app/Contents/Resources/wine/bin/wine"
                : "dxvk-macOS-async-v1.10.3-20230507-repack")
    }
    var ready: Bool {
        if self == .wine { return FileManager.default.isExecutableFile(atPath: location.path) }
        return FileManager.default.fileExists(atPath: location.appending(path: "x64/d3d11.dll").path)
    }
    static func verify(_ url: URL, checksum: String) throws {
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        var hash = SHA256()
        while let chunk = try input.read(upToCount: 1_048_576), !chunk.isEmpty { hash.update(data: chunk) }
        guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == checksum else {
            throw Problem("Download verification failed. The archive was discarded.")
        }
    }

    func install(status: @Sendable (String) async -> Void) async throws {
        if ready { return }
        let fm = FileManager.default
        let stage = folder.deletingLastPathComponent().appending(path: UUID().uuidString)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }
        await status("Downloading \(rawValue) · \(size)")
        let (archive, response) = try await URLSession.shared.download(from: download)
        defer { try? fm.removeItem(at: archive) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw Problem("Couldn’t download \(rawValue) from GitHub. Try again later.")
        }
        await status("Verifying \(rawValue)")
        try Self.verify(archive, checksum: checksum)
        try Task.checkCancellation()
        await status("Unpacking \(rawValue)")
        let exit = try await Runner.spawn(
            URL(filePath: "/usr/bin/tar"), ["-xf", archive.path, "-C", stage.path])
        guard exit == 0 else { throw Problem("The archive could not be extracted. Check free disk space.") }
        try Task.checkCancellation()
        if self == .wine {
            let probe = stage.appending(path: "Wine Stable.app/Contents/Resources/wine/bin/wine")
            do {
                guard try await Runner.spawn(probe, ["--version"]) == 0 else {
                    throw Problem("Wine could not start.")
                }
            } catch {
                throw Problem(
                    "Wine could not start. On Apple silicon, check that Rosetta is installed. \(error.localizedDescription)"
                )
            }
        }
        try fm.moveItem(at: stage, to: folder)
    }
}

struct Runner: Sendable {
    let wine: URL
    let bottle: Bottle
    var profile: GameProfile? = nil
    var configFile: URL { Paths.root.appending(path: "Launch/\(bottle.id).conf") }
    var prefix: URL { Paths.prefix(bottle.id) }
    var log: URL { Paths.log(bottle.id) }
    var server: URL { wine.deletingLastPathComponent().appending(path: "wineserver") }

    static func spawn(
        _ tool: URL, _ args: [String], env: [String: String]? = nil, cwd: URL? = nil,
        output: FileHandle? = nil
    ) async throws -> Int32 {
        try await withCheckedThrowingContinuation { done in
            let child = Process()
            child.executableURL = tool
            child.arguments = args
            child.environment = env
            child.currentDirectoryURL = cwd
            child.standardOutput = output ?? FileHandle.nullDevice
            child.standardError = output ?? FileHandle.nullDevice
            child.standardInput = FileHandle.nullDevice
            child.terminationHandler = { done.resume(returning: $0.terminationStatus) }
            do { try child.run() } catch { done.resume(throwing: error) }
        }
    }

    func environment(forGame: Bool) throws -> [String: String] {
        var env = ProcessInfo.processInfo.environment.filter {
            ["HOME", "USER", "LOGNAME", "LANG", "TMPDIR", "__CF_USER_TEXT_ENCODING", "LC_ALL", "DISPLAY"]
                .contains($0.key)
        }
        env["PATH"] =
            wine.deletingLastPathComponent().path
            + ":/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin:/opt/homebrew/bin"
        env["WINEPREFIX"] = prefix.path
        env["WINEDEBUG"] = bottle.debug ? "+timestamp,+seh,+loaddll" : "fixme-all"
        env["MVK_CONFIG_LOG_LEVEL"] = "1"
        env["WINEDLLOVERRIDES"] = "winemenubuilder.exe="
        // Wine and its server must agree on synchronization during boot, play and stop.
        let variables = try bottle.variables()
        for key in ["WINEESYNC", "WINEFSYNC", "WINEMSYNC", "ROSETTA_ADVERTISE_AVX"] {
            env[key] = variables[key]
        }
        guard forGame else { return env }
        let useDXVK = bottle.graphics == .dxvk
        if useDXVK {
            env["DXVK_LOG_PATH"] = log.deletingLastPathComponent().path
            env["DXVK_STATE_CACHE_PATH"] = prefix.path
            if bottle.fps > 0 { env["DXVK_FRAME_RATE"] = String(bottle.fps) }
            if bottle.hud { env["DXVK_HUD"] = "fps,frametimes,devinfo,compiler,pipelines" }
            if let profile, !profile.dxvkConfig.isEmpty {
                env["DXVK_CONFIG_FILE"] = "Z:" + configFile.path.replacingOccurrences(of: "/", with: "\\")
            }
        } else if bottle.graphics == .runtime {
            if bottle.hud { env["MTL_HUD_ENABLED"] = "1" }
        } else {
            env["WINE_D3D_CONFIG"] = bottle.graphics == .wine ? "renderer=gl" : "renderer=vulkan"
            if bottle.graphics == .vulkan && bottle.hud { env["MTL_HUD_ENABLED"] = "1" }
        }
        // Prefer Wine's builtin modules after switching away from DXVK.
        var overrides = ["winemenubuilder.exe="]
        if useDXVK {
            overrides.append("d3d11,d3d10core=n,b")
        } else if FileManager.default.fileExists(atPath: prefix.appending(path: ".johnny-dxvk").path) {
            overrides.append("d3d11,d3d10core=b")
        }
        // Request the selected runtime's own API entry points, even when a
        // game ships its own loader. Runtime Default leaves this untouched.
        if profile?.path == .direct12 { overrides.append("d3d12,dxgi=b") }
        if profile?.path == .vulkan { overrides.append("vulkan-1=b") }
        if !bottle.overrides.clean.isEmpty { overrides.append(bottle.overrides.clean) }
        if !overrides.isEmpty { env["WINEDLLOVERRIDES"] = overrides.joined(separator: ";") }
        env.merge(variables) { _, custom in custom }
        return env
    }

    // Only replace unmodified Wine files in a Johnny-managed prefix.
    // A redirected system directory or third-party DLL must be left intact.
    func prepareDXVK() throws {
        guard wine == Component.wine.location else {
            throw Problem("Use managed Wine for Johnny’s DXVK integration.")
        }
        let fm = FileManager.default
        let lib = wine.deletingLastPathComponent().deletingLastPathComponent().appending(path: "lib/wine")
        var pending = [(URL, URL)]()
        for (arch, dir, source) in [("x86_64", "system32", "x64"), ("i386", "syswow64", "x32")] {
            for dll in ["d3d11.dll", "d3d10core.dll"] {
                let dest = prefix.appending(path: "drive_c/windows/\(dir)/\(dll)")
                let stock = lib.appending(path: "\(arch)-windows/\(dll)")
                let dxvk = Component.dxvk.location.appending(path: "\(source)/\(dll)")
                guard dest.resolvingSymlinksInPath() == dest.standardizedFileURL else {
                    throw Problem("Unexpected link in \(dir). No DLLs replaced.")
                }
                if fm.contentsEqual(atPath: dest.path, andPath: dxvk.path) { continue }
                guard fm.contentsEqual(atPath: dest.path, andPath: stock.path) else {
                    throw Problem(
                        "A custom or missing \(dir)/\(dll) prevented DXVK setup. Try a fresh bottle.")
                }
                pending.append((dxvk, dest))
            }
        }
        try Data().write(to: prefix.appending(path: ".johnny-dxvk"), options: .atomic)
        for (source, target) in pending { try Data(contentsOf: source).write(to: target, options: .atomic) }
    }

    func stop() async throws {
        guard try await Self.spawn(server, ["-k"], env: environment(forGame: false)) == 0 else {
            throw Problem("No Wine server responded for this bottle.")
        }
    }

    func run(_ args: [String], cwd: URL?, status: @Sendable (String) async -> Void) async throws {
        let fm = FileManager.default
        try fm.createDirectory(at: prefix.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: log.path) {
            let old = log.appendingPathExtension("previous")
            if fm.fileExists(atPath: old.path) { try fm.removeItem(at: old) }
            try fm.moveItem(at: log, to: old)
        }
        try Data().write(to: log, options: .atomic)
        let output = try FileHandle(forWritingTo: log)
        defer { try? output.close() }
        let setup = try environment(forGame: false)
        func check(_ command: [String]) async throws {
            let code = try await Self.spawn(wine, command, env: setup, cwd: Paths.root, output: output)
            guard code == 0 else {
                throw Problem("Wine setup returned \(code). Open the bottle log for details.")
            }
        }
        if !fm.fileExists(atPath: prefix.appending(path: "system.reg").path) {
            await status("Creating Windows drive")
            try await check(["wineboot", "-i"])
        }
        let settings = prefix.appending(path: ".johnny-display")
        let key = "\(bottle.retina)-\(bottle.dpi)"
        if (try? String(contentsOf: settings, encoding: .utf8)) != key {
            await status("Applying display settings")
            try await check([
                "reg", "add", #"HKCU\Software\Wine\Mac Driver"#, "/v", "RetinaMode", "/d",
                bottle.retina ? "Y" : "N", "/f",
            ])
            try await check([
                "reg", "add", #"HKCU\Control Panel\Desktop"#, "/v", "LogPixels", "/t", "REG_DWORD", "/d",
                String(bottle.dpi), "/f",
            ])
            _ = try await Self.spawn(server, ["-w"], env: setup)
            try key.write(to: settings, atomically: true, encoding: .utf8)
        }
        if bottle.graphics == .dxvk { try prepareDXVK() }
        guard !args.isEmpty else { return }
        if let profile, !profile.dxvkConfig.isEmpty && bottle.graphics == .dxvk {
            try fm.createDirectory(
                at: configFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try profile.dxvkConfig.write(to: configFile, atomically: true, encoding: .utf8)
        }
        defer { if profile?.dxvkConfig.isEmpty == false { try? fm.removeItem(at: configFile) } }
        await status("Running")
        let code = try await Self.spawn(
            wine, args, env: environment(forGame: true), cwd: cwd ?? Paths.root, output: output)
        await status("Waiting for Wine")
        _ = try await Self.spawn(server, ["-w"], env: setup)
        guard code == 0 else {
            throw Problem("The program exited with code \(code). Open the bottle log for details.")
        }
    }
}
