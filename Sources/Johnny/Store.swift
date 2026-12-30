import SwiftUI
import UniformTypeIdentifiers

enum Page: Hashable {
    case library, favorites, recent, lab
    case bottle(UUID)
}

enum Sheet: Identifiable {
    case profile(Program)
    case bottle(Bottle)
    case program(Program, Bool)
    case scan(UUID, [URL])
    case setup([Component])
    case log(UUID)
    case help
    var id: String {
        switch self {
        case .profile: "profile"
        case .bottle: "bottle"
        case .program: "program"
        case .scan: "scan"
        case .setup: "setup"
        case .log: "log"
        case .help: "help"
        }
    }
}

struct Job {
    var title: String
    var detail = "Preparing"
    var stopping = false
    var runner: Runner
}

@MainActor @Observable final class Store {
    let lab = LabState()
    var library: Library
    var selection: Page? = .library
    var search = ""
    var sheet: Sheet?
    var error: String?
    var readOnly = false
    var copying: Set<UUID> = []
    var jobs: [UUID: Job] = [:]
    var download = ""
    var pending: (() -> Void)?
    var installTask: Task<Void, Never>?
    var custom = UserDefaults.standard.string(forKey: "customWine") ?? "" {
        didSet { UserDefaults.standard.set(custom, forKey: "customWine") }
    }
    var installed = Component.wine.ready
    var current: Bottle {
        if case .bottle(let id) = selection, let b = library.bottles.first(where: { $0.id == id }) {
            return b
        }
        return library.bottles[0]
    }
    var wine: URL { custom.isEmpty ? Component.wine.location : URL(filePath: custom) }
    var available: Bool { custom.isEmpty ? installed : FileManager.default.isExecutableFile(atPath: custom) }

    init() {
        do {
            library = try Library.load(Paths.library)
            if !FileManager.default.fileExists(atPath: Paths.library.path) { try library.save(Paths.library) }
        } catch {
            library = Library.initial()
            readOnly = true
            self.error =
                "Johnny couldn’t read the library. Your files were left untouched. \(error.localizedDescription)"
        }
    }

    @discardableResult func edit(_ change: (inout Library) -> Void) -> Bool {
        guard !readOnly else {
            error = "Restore Library.json in Application Support/Johnny before making changes."
            return false
        }
        var copy = library
        change(&copy)
        do {
            try copy.save(Paths.library)
            library = copy
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }
    func save(_ b: Bottle) {
        let new = !library.bottles.contains(where: { $0.id == b.id })
        if edit({ lib in
            if let i = lib.bottles.firstIndex(where: { $0.id == b.id }) {
                lib.bottles[i] = b
            } else {
                lib.bottles.append(b)
            }
        }) && new {
            selection = .bottle(b.id)
        }
    }

    func duplicate(_ b: Bottle) {
        guard !readOnly, jobs[b.id] == nil, copying.insert(b.id).inserted else { return }
        var copy = b
        copy.id = UUID()
        let src = Paths.prefix(b.id)
        let dst = Paths.prefix(copy.id)
        let programs = library.programs.filter { $0.bottle == b.id }
        Task {
            defer { copying.remove(b.id) }
            do {
                try await Task.detached {
                    let fm = FileManager.default
                    if fm.fileExists(atPath: src.path) {
                        try fm.copyItem(at: src, to: dst)
                    }
                }.value
                var count = 1
                repeat {
                    copy.name = b.name + " Copy" + (count == 1 ? "" : " \(count)")
                    count += 1
                } while library.bottles.contains(where: { $0.name == copy.name })
                if edit({ lib in
                    lib.bottles.append(copy)
                    for p in programs { lib.put(p.cloned(in: copy.id)) }
                }) {
                    selection = .bottle(copy.id)
                } else {
                    try? FileManager.default.trashItem(at: dst, resultingItemURL: nil)
                }
            } catch {
                try? FileManager.default.trashItem(at: dst, resultingItemURL: nil)
                self.error = error.localizedDescription
            }
        }
    }

    func trash(_ b: Bottle) {
        guard !copying.contains(b.id), jobs[b.id] == nil, library.bottles.count > 1, !readOnly else { return }
        let prefix = Paths.prefix(b.id)
        var moved: NSURL?
        do {
            if FileManager.default.fileExists(atPath: prefix.path) {
                try FileManager.default.trashItem(at: prefix, resultingItemURL: &moved)
            }
            if edit({ lib in
                lib.programs.removeAll { $0.bottle == b.id }
                lib.bottles.removeAll { $0.id == b.id }
            }) {
                selection = .library
            } else if let moved {
                try FileManager.default.moveItem(at: moved as URL, to: prefix)
            }
        } catch { self.error = error.localizedDescription }
    }

    func choose(_ install: Bool, inBottle: UUID? = nil) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["exe", "msi"].compactMap { UTType(filenameExtension: $0) }
        panel.prompt = install ? "Select Installer" : "Choose Program"
        if panel.runModal() == .OK, let file = panel.url { importFile(file, install: install, id: inBottle) }
    }

    func importFile(_ file: URL, install: Bool? = nil, id: UUID? = nil) {
        guard ["exe", "msi"].contains(file.pathExtension.lowercased()) else {
            error = "Choose a Windows .exe or .msi file."
            return
        }
        let name = file.deletingPathExtension().lastPathComponent
        let suggested = file.pathExtension.lowercased() == "msi" || name.lowercased().contains("setup")
        sheet = .program(Program(bottle: id ?? current.id, name: name, path: file.path), install ?? suggested)
    }

    func install(_ components: [Component]) {
        guard installTask == nil else { return }
        download = "Preparing download"
        installTask = Task {
            defer {
                installTask = nil
                download = ""
                installed = Component.wine.ready
            }
            do {
                for c in components {
                    try await c.install { [weak self] message in await self?.updateDownload(message) }
                }
                try Task.checkCancellation()
                installed = Component.wine.ready
                let next = pending
                pending = nil
                sheet = nil
                next?()
            } catch {
                pending = nil
                sheet = nil
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }
    private func updateDownload(_ text: String) { download = text }
    private func updateJob(_ id: UUID, _ text: String) { jobs[id]?.detail = text }

    func launch(_ p: Program, installer: Bool = false) {
        guard FileManager.default.fileExists(atPath: p.file.path) else {
            error = "File missing at \(p.file.path). Edit the shortcut to locate the program."
            return
        }
        start(
            p.bottle, title: p.name, args: p.command, cwd: p.directory, program: installer ? nil : p.id,
            scanAfter: installer)
    }

    func start(
        _ id: UUID, title: String, args: [String], cwd: URL? = nil, program: UUID? = nil,
        scanAfter: Bool = false
    ) {
        guard !readOnly, let original = library.bottles.first(where: { $0.id == id }) else { return }
        let profile = library.programs.first(where: { $0.id == program })?.profile
        let b = profile?.applied(to: original) ?? original
        guard !copying.contains(id), jobs[id] == nil else {
            error = "\(b.name) is busy. Close its Windows programs or use another bottle."
            return
        }
        guard
            custom.isEmpty
                || (available
                    && FileManager.default.isExecutableFile(
                        atPath: wine.deletingLastPathComponent().appending(path: "wineserver").path))
        else {
            error = "In Settings, select Wine with a matching wineserver in the same directory."
            return
        }
        guard custom.isEmpty || b.graphics != .dxvk else {
            error = "Select managed Wine in Settings to use DXVK."
            return
        }
        var missing: [Component] = []
        if !available { missing.append(.wine) }
        if b.graphics == .dxvk && !Component.dxvk.ready { missing.append(.dxvk) }
        if !missing.isEmpty {
            guard installTask == nil else {
                error = "Wait for the previous download to finish."
                return
            }
            pending = { [weak self] in
                self?.start(id, title: title, args: args, cwd: cwd, program: program, scanAfter: scanAfter)
            }
            sheet = .setup(missing)
            return
        }
        let runner = Runner(wine: wine, bottle: b, profile: profile)
        jobs[id] = Job(title: title, runner: runner)
        Task {
            var succeeded = false
            do {
                try await runner.run(args, cwd: cwd) { [weak self] text in await self?.updateJob(id, text) }
                succeeded = true
            } catch { if jobs[id]?.stopping != true { self.error = error.localizedDescription } }
            let stopped = jobs[id]?.stopping == true
            jobs[id] = nil
            if succeeded && !stopped {
                if let program {
                    edit { lib in
                        if let i = lib.programs.firstIndex(where: { $0.id == program }) {
                            lib.programs[i].lastRun = .now
                            lib.programs[i].launches += 1
                        }
                    }
                }
                if scanAfter { scan(id) }
                if args.isEmpty { openDrive(id) }
            }
        }
    }

    func stop(_ id: UUID) {
        guard let job = jobs[id] else { return }
        jobs[id]?.stopping = true
        Task {
            do { try await job.runner.stop() } catch {
                if jobs[id] != nil {
                    jobs[id]?.stopping = false
                    self.error = error.localizedDescription
                }
            }
        }
    }

    func openDrive(_ id: UUID) {
        let drive = Paths.prefix(id).appending(path: "drive_c")
        if FileManager.default.fileExists(atPath: drive.path) {
            NSWorkspace.shared.open(drive)
        } else {
            start(id, title: "Open C Drive", args: [])
        }
    }

    func scan(_ id: UUID) {
        let drive = Paths.prefix(id).appending(path: "drive_c")
        Task {
            let files = await Task.detached { Paths.apps(in: drive) }.value
            if sheet == nil && library.bottles.contains(where: { $0.id == id }) {
                sheet = .scan(
                    id,
                    files.filter { file in
                        !library.programs.contains(where: { $0.bottle == id && $0.path == file.path })
                    })
            }
        }
    }
}
