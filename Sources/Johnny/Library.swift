import Foundation

struct Problem: LocalizedError {
    var errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

extension String {
    var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var lines: [String] { split(whereSeparator: \.isNewline).map(String.init) }
}

enum Graphics: String, CaseIterable, Codable {
    case runtime = "Runtime Default"
    case wine = "Wine · OpenGL"
    case dxvk = "DXVK · Vulkan"
    case vulkan = "Wine · Vulkan (Experimental)"
}

struct Bottle: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var symbol = "cube.fill"
    var graphics = Graphics.wine
    var retina = false
    var dpi = 96
    var hud = false
    var fps = 0
    var debug = false
    var overrides = ""
    var environment = ""
    var runtimePath: String?

    // Never silently open a pinned drive with a different Wine build.
    func runtime(defaultPath: String) throws -> URL {
        let path = runtimePath ?? defaultPath
        if runtimePath == nil && path.isEmpty { return Component.wine.location }
        let executable = URL(filePath: path)
        let server = executable.deletingLastPathComponent().appending(path: "wineserver")
        let fm = FileManager.default
        guard path.hasPrefix("/"),
            [executable, server].allSatisfy({
                fm.isExecutableFile(atPath: $0.path)
                    && (try? $0.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey])
                        .isRegularFile) == true
            })
        else {
            let location = runtimePath == nil ? "Settings" : "Bottle Settings"
            throw Problem("Choose a working Wine executable with a matching wineserver in \(location).")
        }
        guard graphics != .dxvk else {
            throw Problem(
                "Johnny’s DXVK integration requires managed Wine. Choose Runtime Default for a custom build.")
        }
        return executable
    }

    func variables() throws -> [String: String] {
        var values: [String: String] = [:]
        for line in environment.lines {
            let pair = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let key = String(pair[0]).clean
            guard pair.count == 2,
                key.range(of: "^[A-Za-z_][A-Za-z_0-9]*$", options: .regularExpression) != nil,
                ![
                    "WINEPREFIX", "WINELOADER", "WINESERVER", "PATH", "HOME", "WINEARCH", "WINEDLLOVERRIDES",
                    "WINEDLLPATH",
                ].contains(key.uppercased()),
                !key.uppercased().hasPrefix("DYLD_")
            else {
                throw Problem(
                    "Check the environment entry “\(key)”. Use NAME=value and leave Wine paths to Johnny.")
            }
            values[key] = String(pair[1])
        }
        return values
    }
}

struct Program: Identifiable, Codable, Equatable {
    var id = UUID()
    var bottle: UUID
    var name: String
    var path: String
    var sample = false
    var favorite = false
    var arguments = ""
    var workingDirectory = ""
    var artwork = ""
    var lastRun: Date?
    var launches = 0
    var profile: GameProfile?
    var file: URL {
        sample
            ? Bundle.main.bundleURL.appending(path: "Contents/Resources/Starfall.exe") : URL(filePath: path)
    }
    var command: [String] {
        let args = arguments.lines
        if file.pathExtension.lowercased() == "msi" {
            return ["msiexec", "/i", "Z:" + file.path.replacingOccurrences(of: "/", with: "\\")] + args
        }
        return [file.path] + args + (profile?.extraArguments(existing: args) ?? [])
    }
    func cloned(in newID: UUID) -> Program {
        var result = self
        result.id = UUID()
        result.bottle = newID
        result.launches = 0
        result.lastRun = nil
        let source = Paths.prefix(bottle).path
        func remap(_ path: String) -> String {
            guard path == source || path.hasPrefix(source + "/") else { return path }
            return Paths.prefix(newID).path + path.dropFirst(source.count)
        }
        result.path = remap(path)
        result.workingDirectory = remap(workingDirectory)
        result.artwork = remap(artwork)
        return result
    }
    var directory: URL {
        if !workingDirectory.clean.isEmpty { return URL(filePath: workingDirectory) }
        return sample ? Paths.root : file.deletingLastPathComponent()
    }
}

struct Library: Codable, Equatable {
    // Version 1 had no schema field. Optional additions keep old libraries readable.
    static let currentSchema = 3
    var schema: Int? = currentSchema
    var bottles: [Bottle]
    var programs: [Program]
    static func initial() -> Library {
        let first = Bottle(name: "Arcade", symbol: "gamecontroller.fill")
        return Library(
            bottles: [first],
            programs: [
                Program(bottle: first.id, name: "Starfall", path: "", sample: true)
            ])
    }
    static func load(_ file: URL) throws -> Library {
        guard FileManager.default.fileExists(atPath: file.path) else { return .initial() }
        var result = try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
        guard (result.schema ?? 1) <= currentSchema else {
            throw Problem("This library needs a newer version of Johnny. Update the app to open it.")
        }
        result.schema = currentSchema
        let ids = Set(result.bottles.map(\.id))
        guard !ids.isEmpty, ids.count == result.bottles.count,
            Set(result.programs.map(\.id)).count == result.programs.count,
            result.programs.allSatisfy({ ids.contains($0.bottle) })
        else {
            throw Problem("The library contains missing or duplicate records.")
        }
        return result
    }
    func save(_ file: URL) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: file, options: .atomic)
    }
    mutating func put(_ program: Program) {
        if let i = programs.firstIndex(where: { $0.id == program.id }) {
            programs[i] = program
        } else {
            programs.append(program)
        }
    }
}

enum Paths {
    static let root = URL.applicationSupportDirectory.appending(path: "Johnny")
    static let library = root.appending(path: "Library.json")
    static func prefix(_ id: UUID) -> URL { root.appending(path: "Bottles/\(id)") }
    static func log(_ id: UUID) -> URL { root.appending(path: "Logs/\(id).log") }
    static func apps(in drive: URL) -> [URL] {
        var files = [URL]()
        for dir in ["Program Files", "Program Files (x86)", "users"] {
            let folder = drive.appending(path: dir)
            let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
            guard
                let it = FileManager.default.enumerator(
                    at: folder, includingPropertiesForKeys: Array(keys),
                    options: [.skipsHiddenFiles, .skipsPackageDescendants])
            else { continue }
            for case let url as URL in it {
                let name = url.lastPathComponent.lowercased()
                if [
                    "windows nt", "windows media player", "internet explorer", "common files", "temp",
                    "cache", "microsoft.net",
                ].contains(name) {
                    it.skipDescendants()
                    continue
                }
                guard url.pathExtension.lowercased() == "exe", !name.hasPrefix("unins"),
                    let attrs = try? url.resourceValues(forKeys: keys), attrs.isSymbolicLink == false,
                    attrs.isRegularFile == true
                else { continue }
                files.append(url)
            }
        }
        return files.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
    }
}
