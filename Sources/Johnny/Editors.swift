import SwiftUI
import UniformTypeIdentifiers

struct Footer: View {
    @Environment(Store.self) var s
    var title: String
    var enabled = true
    var action: () -> Void
    var body: some View {
        HStack {
            Spacer()
            Button("Cancel") { s.sheet = nil }.keyboardShortcut(.cancelAction)
            Button(title, action: action).keyboardShortcut(.defaultAction).disabled(!enabled)
        }.padding().controlSize(.large)
    }
}

struct BottleEditor: View {
    @Environment(Store.self) var s
    @State var b: Bottle
    @State var advanced = false
    var new: Bool { !s.library.bottles.contains(where: { $0.id == b.id }) }
    var problem: String? {
        if s.library.bottles.contains(where: {
            $0.id != b.id && $0.name.localizedCaseInsensitiveCompare(b.name.clean) == .orderedSame
        }) {
            return "Choose a unique name."
        }
        do { _ = try b.variables() } catch { return error.localizedDescription }
        do { _ = try b.runtime(defaultPath: s.custom) } catch { return error.localizedDescription }
        return nil
    }
    var body: some View {
        VStack(spacing: 0) {
            Text(new ? "New Bottle" : "Bottle Settings").font(.title2.bold()).padding(.top, 20)
            Form {
                Section {
                    TextField("Name", text: $b.name, prompt: Text("Games"))
                    Picker("Icon", selection: $b.symbol) {
                        ForEach(
                            [
                                "cube.fill", "gamecontroller.fill", "arcade.stick.console.fill",
                                "laptopcomputer", "briefcase.fill", "heart.fill",
                            ], id: \.self
                        ) { icon in Image(systemName: icon).tag(icon) }
                    }.pickerStyle(.segmented)
                } footer: {
                    Text("A bottle has its own Windows drive and registry. Johnny creates it on first use.")
                }
                Section {
                    LabeledContent("Wine") {
                        if let path = b.runtimePath {
                            Text(path).lineLimit(1).truncationMode(.middle).help(path)
                        } else {
                            Text("Use app settings")
                        }
                    }
                    HStack {
                        Button("Choose Executable…") {
                            if let path = pick([]) {
                                b.runtimePath = path
                                b.graphics = .runtime
                            }
                        }
                        if b.runtimePath != nil { Button("Use App Settings") { b.runtimePath = nil } }
                    }
                } footer: {
                    Text(
                        "Choose wine or wine64 for this bottle only. Duplicate an existing bottle before switching builds."
                    )
                }
                Section("Graphics") {
                    Picker("Renderer", selection: $b.graphics) {
                        ForEach(Graphics.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    if b.graphics == .dxvk {
                        Text("For Direct3D 10 and 11. Requires a one-time 2.8 MB download from GitHub.")
                            .foregroundStyle(.secondary)
                        Picker("Frame limit", selection: $b.fps) {
                            Text("Unlimited").tag(0)
                            ForEach([30, 45, 60, 90, 120, 144], id: \.self) { Text("\($0) FPS").tag($0) }
                        }
                    }
                    if b.graphics != .wine { Toggle("Performance overlay", isOn: $b.hud) }
                    Toggle("Retina resolution", isOn: $b.retina)
                    Picker("Windows scaling", selection: $b.dpi) {
                        ForEach([96, 120, 144, 168, 192, 240, 288], id: \.self) {
                            Text("\($0*100/96)%").tag($0)
                        }
                    }
                }
                Section {
                    DisclosureGroup("Advanced", isExpanded: $advanced) {
                        Toggle("Detailed Wine logs", isOn: $b.debug)
                        TextField("DLL overrides", text: $b.overrides, prompt: Text("dinput8=n,b"))
                        Text("Environment variables · one NAME=value per line").foregroundStyle(.secondary)
                        TextEditor(text: $b.environment).font(.body.monospaced()).frame(height: 80)
                    }
                }
                if let problem { Text(problem).foregroundStyle(.red) }
            }.formStyle(.grouped)
            Footer(title: new ? "Create Bottle" : "Save", enabled: !b.name.clean.isEmpty && problem == nil) {
                b.name = b.name.clean
                s.sheet = nil
                s.save(b)
            }
        }.frame(width: 510, height: 640)
    }
}

@MainActor func pick(_ types: [UTType], folder: Bool = false) -> String? {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = folder
    panel.canChooseFiles = !folder
    panel.allowedContentTypes = types
    return panel.runModal() == .OK ? panel.url?.path : nil
}

struct ProgramEditor: View {
    @Environment(Store.self) var s
    @State var p: Program
    @State var installer: Bool
    var existing: Bool { s.library.programs.contains(where: { $0.id == p.id }) }
    var body: some View {
        VStack(spacing: 0) {
            Text(existing ? "Edit Program" : "Add to Johnny").font(.title2.bold()).padding(.top, 20)
            Form {
                if !existing {
                    Picker("Action", selection: $installer) {
                        Text("Add Shortcut").tag(false)
                        Text("Run Installer").tag(true)
                    }.pickerStyle(.segmented)
                }
                Section {
                    TextField("Name", text: $p.name)
                    Picker("Bottle", selection: $p.bottle) {
                        ForEach(s.library.bottles) { Text($0.name).tag($0.id) }
                    }
                    HStack {
                        Text(p.file.lastPathComponent).lineLimit(1).truncationMode(.middle).help(p.file.path)
                        Spacer()
                        if !p.sample {
                            Button("Locate…") {
                                if let path = pick(
                                    ["exe", "msi"].compactMap { UTType(filenameExtension: $0) })
                                {
                                    p.path = path
                                }
                            }
                        }
                    }
                    if !installer { pathRow("Cover", path: $p.artwork, folder: false) }
                } footer: {
                    Text(
                        installer
                            ? "Only run trusted files. Windows programs can access your Mac files. Johnny will look for new programs after the installer closes."
                            : "Johnny keeps a shortcut to the original file. Keep the file in place.")
                }
                Section("Launch Options") {
                    pathRow("Working folder", path: $p.workingDirectory, folder: true)
                    Text("Arguments · one per line, no shell quoting").foregroundStyle(.secondary)
                    TextEditor(text: $p.arguments).font(.body.monospaced()).frame(height: 65)
                }
                if existing { Text("Completed launches: \(p.launches)").foregroundStyle(.secondary) }
            }.formStyle(.grouped)
            Footer(
                title: installer ? "Run Installer" : existing ? "Save" : "Add Program",
                enabled: !p.name.clean.isEmpty
            ) {
                p.name = p.name.clean
                s.sheet = nil
                if installer {
                    s.launch(p, installer: true)
                } else {
                    s.edit { $0.put(p) }
                    if !existing { s.selection = .bottle(p.bottle) }
                }
            }
        }.frame(width: 510, height: 540)
    }
    func pathRow(_ name: String, path: Binding<String>, folder: Bool) -> some View {
        HStack {
            Text(name)
            Spacer()
            if !path.wrappedValue.isEmpty {
                Text(URL(filePath: path.wrappedValue).lastPathComponent).foregroundStyle(.secondary)
                    .lineLimit(1)
                Button("Clear", systemImage: "xmark.circle") { path.wrappedValue = "" }.labelStyle(.iconOnly)
                    .buttonStyle(.plain)
            }
            Button("Choose…") {
                if let result = pick(folder ? [] : [.image], folder: folder) { path.wrappedValue = result }
            }
        }
    }
}

struct ScanView: View {
    @Environment(Store.self) var s
    let id: UUID
    let files: [URL]
    @State var selected = Set<URL>()
    @State var search = ""
    var body: some View {
        VStack {
            Text("Find Programs").font(.title2.bold()).padding(.top)
            if files.isEmpty {
                ContentUnavailableView(
                    "No new programs found", systemImage: "folder",
                    description: Text("Check the C drive or choose a program manually."))
                Button("Choose Program…") {
                    s.sheet = nil
                    s.choose(false, inBottle: id)
                }
            } else {
                TextField("Filter executables", text: $search).padding(.horizontal)
                List(
                    files.filter {
                        search.isEmpty || $0.lastPathComponent.localizedCaseInsensitiveContains(search)
                    }, id: \.self
                ) { file in
                    Toggle(
                        isOn: Binding(
                            get: { selected.contains(file) },
                            set: { if $0 { selected.insert(file) } else { selected.remove(file) } })
                    ) {
                        VStack(alignment: .leading) {
                            Text(file.lastPathComponent)
                            Text(
                                file.deletingLastPathComponent().path.components(separatedBy: "drive_c/").last
                                    ?? ""
                            ).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                    }
                }
            }
            Footer(title: "Add Selected", enabled: !selected.isEmpty) {
                s.sheet = nil
                s.edit { lib in
                    for file in selected {
                        lib.put(
                            Program(
                                bottle: id, name: file.deletingPathExtension().lastPathComponent,
                                path: file.path))
                    }
                }
                s.selection = .bottle(id)
            }
        }.frame(width: 500, height: 430)
    }
}

struct DownloadView: View {
    @Environment(Store.self) var s
    let components: [Component]
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Set Up Wine").font(.title.bold())
            Text(
                "Johnny downloads these open-source components from GitHub and checks each file before installing it in Application Support."
            )
            ForEach(components) { c in
                HStack {
                    Link(c.rawValue, destination: c.download)
                    Spacer()
                    Text(c.size)
                }
            }
            Text("On Apple silicon, Wine requires Rosetta. The first launch can take a minute.")
                .foregroundStyle(.secondary)
            if !s.download.isEmpty {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(s.download)
                }
            }
            HStack {
                Spacer()
                Button("Cancel") {
                    s.pending = nil
                    s.installTask?.cancel()
                    s.sheet = nil
                }.keyboardShortcut(.cancelAction)
                Button("Download & Continue") { s.install(components) }.disabled(s.installTask != nil)
                    .keyboardShortcut(.defaultAction)
            }.controlSize(.large)
        }.padding(28).frame(width: 460).fixedSize(horizontal: false, vertical: true)
            .interactiveDismissDisabled()
    }
}

struct Preferences: View {
    @Environment(Store.self) var s
    @AppStorage("rows") var rows = false
    var body: some View {
        Form {
            Section("Runtime") {
                LabeledContent(
                    "Wine",
                    value: s.custom.isEmpty
                        ? (s.installed ? "Managed · Wine 11.0" : "Download on first use") : "Custom")
                if !s.custom.isEmpty { Text(s.custom).font(.caption).textSelection(.enabled) }
                HStack {
                    Button("Choose Executable…") { if let path = pick([]) { s.custom = path } }
                    if !s.custom.isEmpty { Button("Use Managed Wine") { s.custom = "" } }
                }.disabled(!s.jobs.isEmpty)
                Text(
                    "Custom builds need a matching wineserver. Switching Wine versions can update existing bottles."
                ).foregroundStyle(.secondary)
            }
            Section("Library") {
                Toggle("Use list view", isOn: $rows)
                Button("Show Johnny Files") { NSWorkspace.shared.open(Paths.root) }
                Button("Restore Starfall") {
                    s.edit {
                        $0.put(Program(bottle: $0.bottles[0].id, name: "Starfall", path: "", sample: true))
                    }
                }.disabled(s.library.programs.contains(where: \.sample))
            }
        }.formStyle(.grouped).frame(width: 480, height: 390)
    }
}

struct LogView: View {
    @Environment(Store.self) var s
    let id: UUID
    @State var text = ""
    func refresh() {
        do {
            let file = try FileHandle(forReadingFrom: Paths.log(id))
            defer { try? file.close() }
            let size = try file.seekToEnd()
            try file.seek(toOffset: size > 100000 ? size - 100000 : 0)
            text = String(decoding: try file.read(upToCount: 100000) ?? Data(), as: UTF8.self)
            if text.isEmpty { text = "No messages in this session." }
        } catch { text = "No log is available yet." }
    }
    var body: some View {
        VStack {
            HStack {
                Text("Latest Session").font(.headline)
                Spacer()
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Paths.log(id)]) }
                Button("Refresh") { refresh() }
                Button("Done") { s.sheet = nil }.keyboardShortcut(.defaultAction)
            }
            ScrollView {
                Text(text).font(.caption.monospaced()).textSelection(.enabled).frame(
                    maxWidth: .infinity, alignment: .leading)
            }
        }.padding().frame(width: 650, height: 440).onAppear { refresh() }
    }
}

struct HelpView: View {
    @Environment(Store.self) var s
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Getting Started").font(.title.bold())
            Text(
                "Play Starfall to check your setup. Press Space to begin, steer with the arrow keys and press Esc to quit."
            )
            Text(
                "Use Run Installer for setup files. For a portable program, drop its EXE here and choose Add Shortcut. Only run files you trust. Wine can read and write your Mac files."
            )
            Text(
                "Create a bottle for games that need different settings. Open its Tools menu to configure Wine, manage controllers or inspect the latest log."
            )
            Text(
                "For Direct3D 10 or 11, try DXVK in Bottle Settings. Compatibility varies by game. Close Windows programs before changing renderers or quitting Johnny."
            )
            HStack {
                Link(
                    "Project on GitHub",
                    destination: URL(string: "https://github.com/DeliciousBacon4012/Johnny")!)
                Spacer()
                Button("Done") { s.sheet = nil }.keyboardShortcut(.defaultAction)
            }
        }.padding(28).frame(width: 460).fixedSize(horizontal: false, vertical: true)
    }
}
