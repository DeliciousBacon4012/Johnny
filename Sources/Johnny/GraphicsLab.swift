import Foundation
import Metal
import Observation

struct GraphicsReport: Codable, Equatable {
    var version = 1
    var date = Date()
    var gpu: String
    var metalRays: Bool
    var runtime: String
    var values = [String: String]()

    // Ignore Wine diagnostics, paths, and any keys outside the probe's protocol.
    mutating func read(_ log: String, group: String) {
        for line in log.lines where line.hasPrefix("JOHNNY ") {
            let fields = line.dropFirst(7).split(separator: "=", maxSplits: 1)
            guard fields.count == 2,
                [
                    "d3d11", "ps5", "hlsl", "vulkan", "d3d12", "queue", "pipeline", "compute6", "model",
                    "dxr", "error", "vkError",
                ].contains(String(fields[0])),
                fields[1].count < 25, fields[1].allSatisfy({ $0.isHexDigit || ".x-".contains($0) })
            else { continue }
            values["\(group).\(fields[0])"] = String(fields[1])
        }
    }

    static func level(_ raw: String?) -> String? {
        guard let raw, let number = Int(raw, radix: 16) else { return nil }
        return "\(number >> 12).\((number >> 8) & 15)"
    }
    var model: String? {
        guard let raw = values["12.model"], let number = Int(raw, radix: 16) else { return nil }
        return "\(number >> 4).\(number & 15)"
    }
    var dxr: String? {
        switch values["12.dxr"] {
        case "0": "Unavailable"
        case "10": "Tier 1.0"
        case "11": "Tier 1.1"
        case let value?: "Tier code \(value)"
        case nil: nil
        }
    }
    var summary: String {
        var result = [
            "Johnny Graphics Lab · \(date.formatted())", gpu, runtime,
            "Metal ray tracing API — \(metalRays ? "available" : "unavailable")",
        ]
        for key in values.keys.sorted() {
            if let value = values[key] { result.append("\(key) = \(value)") }
        }
        return result.joined(separator: "\n")
    }
    static let url = Paths.root.appending(path: "GraphicsReport.json")
    static func load() -> Self? {
        guard let data = try? Data(contentsOf: url),
            let report = try? JSONDecoder().decode(Self.self, from: data), report.version == 1
        else { return nil }
        return report
    }
}

// Use a separate, disposable prefix. Neither a game's DLLs nor its arguments,
// registry, shader caches, save files or environment participate in the tests.
struct GraphicsProbe: Sendable {
    var wine: URL
    var executable: URL
    var managed: Bool { wine == Component.wine.location }

    func run(status: @Sendable (String) async -> Void) async throws -> GraphicsReport {
        let fm = FileManager.default
        guard fm.fileExists(atPath: executable.path) else {
            throw Problem("GraphicsCheck.exe is missing. Run the packaged Johnny app.")
        }
        var b = Bottle(name: "Graphics Lab", graphics: .runtime)
        let runner = Runner(wine: wine, bottle: b)
        let scratch = Paths.root.appending(path: "Lab/\(b.id)")
        try fm.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: scratch) }
        try fm.createDirectory(
            at: runner.prefix.deletingLastPathComponent(), withIntermediateDirectories: true)
        let device = MTLCreateSystemDefaultDevice()
        var report = GraphicsReport(
            gpu: device?.name ?? "Unknown GPU", metalRays: device?.supportsRaytracing == true,
            runtime: managed ? "Wine 11.0 · DXVK 1.10.3" : "Custom Wine")
        let output = scratch.appending(path: "test.txt")
        let watchdog = Task {
            do {
                try await Task.sleep(for: .seconds(120))
                try await runner.stop()
            } catch {}
        }
        defer { watchdog.cancel() }
        do {
            await status("Preparing a temporary Windows drive")
            var setup = try runner.environment(forGame: false)
            setup["WINEDLLOVERRIDES"] = "winemenubuilder.exe,winedbg.exe="
            guard try await Runner.spawn(wine, ["wineboot", "-i"], env: setup, cwd: scratch) == 0 else {
                throw Problem("Wine couldn’t prepare the graphics test drive.")
            }
            var checks: [(String, String, String, Graphics)] = [
                ("vk", "Windows Vulkan", "vk", .runtime),
                ("12", "Direct3D 12 · Shader Model 6", "d3d12", .runtime),
                ("11", "Direct3D 11 · Runtime default", "d3d11", .runtime),
            ]
            if managed { checks.append(("dxvk", "Direct3D 11 · DXVK", "d3d11", .dxvk)) }
            for (key, title, api, renderer) in checks {
                try Task.checkCancellation()
                await status(title)
                b.graphics = renderer
                let path: GraphicsPath =
                    api == "d3d12" ? .direct12 : api == "vk" ? .vulkan : renderer == .dxvk ? .dxvk : .runtime
                let check = Runner(wine: wine, bottle: b, profile: GameProfile(path: path))
                if renderer == .dxvk { try check.prepareDXVK() }
                var env = try check.environment(forGame: true)
                env["WINEDLLOVERRIDES"] = (env["WINEDLLOVERRIDES"] ?? "") + ";winedbg.exe="
                env["DXVK_LOG_PATH"] = scratch.path
                try Data().write(to: output, options: .atomic)
                let handle = try FileHandle(forWritingTo: output)
                defer { try? handle.close() }
                let code = try await Runner.spawn(
                    wine, [executable.path, api], env: env, cwd: scratch, output: handle)
                let data = try Data(contentsOf: output)
                report.read(String(decoding: data, as: UTF8.self), group: key)
                report.values["\(key).exit"] = String(code)
            }
            await status("Finishing checks")
            _ = try await Runner.spawn(runner.server, ["-w"], env: setup)
            try Task.checkCancellation()
            try fm.removeItem(at: runner.prefix)
            return report
        } catch {
            try? await runner.stop()
            _ = try? await Runner.spawn(runner.server, ["-w"], env: runner.environment(forGame: false))
            try? fm.removeItem(at: runner.prefix)
            throw error
        }
    }
}

@MainActor @Observable final class LabState {
    var report = GraphicsReport.load()
    var progress = ""
    var running: Bool { !progress.isEmpty }
    var task: Task<Void, Never>?
    private func update(_ message: String) { progress = message }
    func start(_ store: Store) {
        guard !running else { return }
        if store.custom.isEmpty {
            let missing = Component.allCases.filter { !$0.ready }
            if !missing.isEmpty {
                store.pending = { [weak self, weak store] in if let store { self?.start(store) } }
                store.sheet = .setup(missing)
                return
            }
        }
        let probe = GraphicsProbe(
            wine: store.wine,
            executable: Bundle.main.bundleURL.appending(path: "Contents/Resources/GraphicsCheck.exe"))
        progress = "Starting graphics checks"
        task = Task {
            defer {
                progress = ""
                task = nil
            }
            do {
                let result = try await probe.run { [weak self] text in await self?.update(text) }
                try JSONEncoder().encode(result).write(to: GraphicsReport.url, options: .atomic)
                report = result
            } catch {
                if !Task.isCancelled { store.error = error.localizedDescription }
            }
        }
    }
}
