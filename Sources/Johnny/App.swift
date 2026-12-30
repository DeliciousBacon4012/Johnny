import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var store: Store?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let store,
            store.lab.running || !store.jobs.isEmpty || !store.copying.isEmpty || store.installTask != nil
        else {
            return .terminateNow
        }
        let alert = NSAlert()
        alert.messageText = "Quit while Johnny is working?"
        alert.informativeText =
            "Quitting can interrupt setup or copying. Windows programs may keep running without session controls."
        alert.addButton(withTitle: "Keep Johnny Open")
        alert.addButton(withTitle: "Quit Anyway")
        return alert.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }
}

@main struct JohnnyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var store = Store()
    var body: some Scene {
        Window("Johnny", id: "main") {
            Home().environment(store)
                .frame(minWidth: 810, minHeight: 560)
                .onAppear { delegate.store = store }
                .onOpenURL { store.importFile($0) }
        }
        .defaultSize(width: 1000, height: 640)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Bottle…") { store.sheet = .bottle(Bottle(name: "")) }.keyboardShortcut("n")
                Button("Add Program…") { store.choose(false) }.keyboardShortcut("o")
                Button("Run Installer…") { store.choose(true) }.keyboardShortcut("i")
            }
            CommandGroup(replacing: .help) {
                Button("Johnny Help") { store.sheet = .help }
                Link(
                    "Johnny on GitHub",
                    destination: URL(string: "https://github.com/DeliciousBacon4012/Johnny")!)
            }
        }
        Settings { Preferences().environment(store) }
    }
}

struct Home: View {
    @Environment(Store.self) var s
    @Environment(\.accessibilityReduceMotion) var reduce
    @AppStorage("rows") var rows = false
    @AppStorage("sort") var sort = "Name"
    @State private var trash: Bottle?
    @State private var removing: Program?
    @State private var stopping: UUID?
    @State private var hovering = false
    var bottle: Bottle? {
        if case .bottle = s.selection { return s.current }
        return nil
    }
    var title: String {
        switch s.selection {
        case .bottle: s.current.name
        case .lab: "Graphics Lab"
        case .recent: "Recently Played"
        case .favorites: "Favorites"
        default: "Library"
        }
    }
    var programs: [Program] {
        s.library.programs.filter { p in
            guard s.search.clean.isEmpty || p.name.localizedCaseInsensitiveContains(s.search.clean) else {
                return false
            }
            switch s.selection {
            case .bottle(let id): return p.bottle == id
            case .recent: return p.lastRun != nil
            case .favorites: return p.favorite
            default: return true
            }
        }.sorted { a, b in
            if sort == "Last Played" || s.selection == .recent, a.lastRun != b.lastRun {
                return (a.lastRun ?? .distantPast) > (b.lastRun ?? .distantPast)
            }
            if sort == "Most Played", s.selection != .recent, a.launches != b.launches {
                return a.launches > b.launches
            }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    var body: some View {
        @Bindable var store = s
        NavigationSplitView {
            List(selection: $store.selection) {
                Section {
                    Label("All Programs", systemImage: "square.grid.2x2.fill").tag(Page.library)
                    Label("Favorites", systemImage: "star.fill").tag(Page.favorites)
                    Label("Recently Played", systemImage: "clock.fill").tag(Page.recent)
                } header: {
                    Text("Library")
                }
                Section {
                    ForEach(s.library.bottles) { b in
                        Label(b.name, systemImage: b.symbol).badge(
                            s.library.programs.filter { $0.bottle == b.id }.count
                        ).tag(Page.bottle(b.id))
                            .contextMenu { tools(b) }
                    }
                    Button {
                        newBottle()
                    } label: {
                        Label("New Bottle", systemImage: "plus.circle")
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                } header: {
                    Text("Bottles")
                }
                Section("Tools") {
                    Label("Graphics Lab", systemImage: "cube.transparent.fill").tag(Page.lab)
                }
            }
            .navigationSplitViewColumnWidth(min: 175, ideal: 215, max: 300)
            .safeAreaInset(edge: .bottom) {
                HStack {
                    SettingsLink { Label("Settings", systemImage: "gearshape") }.buttonStyle(.plain)
                    Spacer()
                    Button {
                        s.sheet = .help
                    } label: {
                        Image(systemName: "questionmark.circle")
                    }.buttonStyle(.plain).help("Johnny Help")
                }.foregroundStyle(.secondary).padding(18)
            }
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(s.library.bottles) { b in
                        if s.copying.contains(b.id) {
                            HStack {
                                ProgressView().controlSize(.small)
                                Text("Copying \(b.name)…")
                            }
                        }
                        if let job = s.jobs[b.id] {
                            HStack(spacing: 12) {
                                ProgressView().controlSize(.small)
                                VStack(alignment: .leading) {
                                    Text(job.title).bold()
                                    Text("\(b.name) · \(job.stopping ? "Stopping" : job.detail)")
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Log") { s.sheet = .log(b.id) }
                                Button("Stop", systemImage: "stop.fill") { stopping = b.id }.disabled(
                                    job.stopping || !["Running", "Waiting for Wine"].contains(job.detail))
                            }.padding(12).background(.quaternary, in: .rect(cornerRadius: 14))
                        }
                    }
                    if s.selection == .lab {
                        LabView()
                    } else {
                        if let b = bottle { bottleBar(b) }
                        content
                    }
                }
                .padding(.horizontal, 28).padding(.vertical, 22)
                .frame(maxWidth: 1400, alignment: .leading).frame(maxWidth: .infinity)
                .animation(reduce ? nil : .spring(duration: 0.34, bounce: 0.12), value: rows)
                .animation(reduce ? nil : .snappy, value: programs.map(\.id))
            }
            .navigationTitle(title)
            .toolbar {
                if s.selection != .lab {
                    ToolbarItemGroup {
                        Menu {
                            Button("Run Installer…", systemImage: "shippingbox") { s.choose(true) }
                            Button("Add Program…", systemImage: "plus.app") { s.choose(false) }
                            Button("New Bottle…", systemImage: "cube") { newBottle() }
                        } label: {
                            Label("Add", systemImage: "plus")
                        }.menuIndicator(.hidden)
                        Menu {
                            Picker("View", selection: $rows) {
                                Label("Gallery", systemImage: "square.grid.2x2").tag(false)
                                Label("List", systemImage: "list.bullet").tag(true)
                            }
                            if s.selection != .recent {
                                Picker("Sort By", selection: $sort) {
                                    ForEach(["Name", "Last Played", "Most Played"], id: \.self) { Text($0) }
                                }
                            }
                        } label: {
                            Label("View", systemImage: rows ? "list.bullet" : "square.grid.2x2")
                        }
                    }
                }
            }
            .searchable(text: $store.search, placement: .toolbar, prompt: "Search programs")
            .overlay {
                if hovering {
                    RoundedRectangle(cornerRadius: 18).stroke(.tint, lineWidth: 3).padding(6)
                        .allowsHitTesting(false)
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                guard let first = urls.first else { return false }
                s.importFile(first)
                return true
            } isTargeted: {
                hovering = $0
            }
        }
        .onChange(of: s.selection) { old, _ in if old != .lab { s.search = "" } }
        .onChange(of: s.search) { if s.selection == .lab && !s.search.isEmpty { s.selection = .library } }
        .sheet(item: $store.sheet) { item in
            switch item {
            case .profile(let p): GraphicsEditor(program: p, profile: p.profile ?? GameProfile())
            case .bottle(let b): BottleEditor(b: b)
            case .program(let p, let install): ProgramEditor(p: p, installer: install)
            case .scan(let id, let files): ScanView(id: id, files: files)
            case .setup(let components): DownloadView(components: components)
            case .log(let id): LogView(id: id)
            case .help: HelpView()
            }
        }
        .alert("Johnny", isPresented: present($store.error)) {
            Button("OK") {}
        } message: {
            Text(s.error ?? "")
        }
        .alert("Move \(trash?.name ?? "bottle") to Trash?", isPresented: present($trash), presenting: trash) {
            b in
            Button("Move to Trash", role: .destructive) { s.trash(b) }
        } message: { _ in
            Text(
                "This removes its shortcuts and moves the entire C drive, including saved games, to the Trash."
            )
        }
        .alert("Remove shortcut?", isPresented: present($removing), presenting: removing) { p in
            Button("Remove", role: .destructive) {
                s.edit { lib in lib.programs.removeAll { $0.id == p.id } }
            }
        } message: { _ in
            Text("Your files stay where they are.")
        }
        .alert("Stop all programs in this bottle?", isPresented: present($stopping), presenting: stopping) {
            id in
            Button("Stop", role: .destructive) { s.stop(id) }
        } message: { _ in
            Text("You may lose unsaved progress.")
        }
    }
    func present<T>(_ binding: Binding<T?>) -> Binding<Bool> {
        Binding(get: { binding.wrappedValue != nil }, set: { if !$0 { binding.wrappedValue = nil } })
    }
    func newBottle() { s.sheet = .bottle(Bottle(name: "")) }

    @ViewBuilder var content: some View {
        let all = programs
        let showHero = !rows && s.search.clean.isEmpty && s.selection == .library
        let hero =
            showHero ? all.max(by: { ($0.lastRun ?? .distantPast) < ($1.lastRun ?? .distantPast) }) : nil
        if let hero { feature(hero) }
        let others = all.filter { $0.id != hero?.id }
        if !others.isEmpty {
            if hero != nil { Text("More Programs").font(.title2.bold()) }
            if rows {
                LazyVStack(spacing: 6) {
                    ForEach(others) { p in
                        row(p)
                        Divider()
                    }
                }
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 185, maximum: 300), spacing: 16)], spacing: 20
                ) {
                    ForEach(others) { p in card(p) }
                }
            }
        }
        if all.isEmpty {
            if !s.search.clean.isEmpty {
                ContentUnavailableView.search(text: s.search)
            } else if s.selection == .favorites {
                ContentUnavailableView(
                    "No Favorites", systemImage: "star",
                    description: Text("Use the star on a program to keep it here."))
            } else if s.selection == .recent {
                ContentUnavailableView(
                    "No Recent Sessions", systemImage: "clock",
                    description: Text("Programs appear here after you close them."))
            } else {
                ContentUnavailableView(
                    "No Programs", systemImage: "square.stack.3d.up",
                    description: Text("Drop an EXE or MSI here to get started."))
            }
        }
        if s.search.clean.isEmpty && (s.selection == .library || bottle != nil) {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("Quick Actions").font(.title2.bold())
                    Spacer()
                    if bottle == nil {
                        if s.custom.isEmpty && !s.installed {
                            Button("Set Up Wine…", systemImage: "arrow.down.circle") {
                                s.pending = nil
                                s.sheet = .setup([.wine])
                            }.buttonStyle(.link).disabled(s.installTask != nil)
                        } else {
                            SettingsLink {
                                HStack(spacing: 6) {
                                    Circle().fill(s.available ? Color.green : Color.orange).frame(
                                        width: 7, height: 7)
                                    Text(
                                        s.available
                                            ? (s.custom.isEmpty ? "Wine 11.0 ready" : "Custom Wine ready")
                                            : "Wine setup required")
                                }
                                .font(.callout).foregroundStyle(.secondary)
                            }.buttonStyle(.plain).help("Runtime settings")
                        }
                    }
                }
                HStack(spacing: 12) {
                    action("Run Installer", "EXE or MSI", "shippingbox.fill", .orange) { s.choose(true) }
                    action("Add Program", "Link an EXE", "plus.app.fill", .blue) { s.choose(false) }
                    if let bottle {
                        action("Find Apps", "Scan C drive", "magnifyingglass", .purple) { s.scan(bottle.id) }
                    } else {
                        action("New Bottle", "Separate C drive", "cube.fill", .purple) { newBottle() }
                    }
                }
            }
        }
    }
    func action(_ name: String, _ hint: String, _ icon: String, _ color: Color, perform: @escaping () -> Void)
        -> some View
    {
        Button(action: perform) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.title).foregroundStyle(color).frame(width: 32, height: 36)
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).font(.headline)
                    Text(hint).font(.callout).foregroundStyle(.secondary)
                }
                .lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }.padding(16).background(.background.secondary, in: .rect(cornerRadius: 16))
                .overlay { RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(0.09)) }
                .contentShape(.rect)
        }.buttonStyle(.plain)
    }

    func bottleBar(_ b: Bottle) -> some View {
        HStack {
            Label(b.graphics.rawValue, systemImage: "display").foregroundStyle(.secondary)
            Spacer()
            Button("C Drive", systemImage: "folder") { s.openDrive(b.id) }
            Button("Settings", systemImage: "slider.horizontal.3") { s.sheet = .bottle(b) }.disabled(
                s.jobs[b.id] != nil || s.copying.contains(b.id))
            Menu("Tools") { tools(b) }.fixedSize()
        }.controlSize(.large)
    }
    @ViewBuilder func tools(_ b: Bottle) -> some View {
        Button("Bottle Settings…", systemImage: "slider.horizontal.3") { s.sheet = .bottle(b) }.disabled(
            s.jobs[b.id] != nil)
        Button("Open C Drive", systemImage: "folder") { s.openDrive(b.id) }
        Button("Scan for Programs", systemImage: "magnifyingglass") { s.scan(b.id) }
        Button("Show Log", systemImage: "text.alignleft") { s.sheet = .log(b.id) }
        Divider()
        ForEach(
            [
                "Wine Configuration", "Registry Editor", "Task Manager", "Uninstall Programs",
                "Game Controllers", "Notepad",
            ], id: \.self
        ) { title in
            Button(title) {
                let commands = [
                    "Wine Configuration": ["winecfg"], "Registry Editor": ["regedit"],
                    "Task Manager": ["taskmgr"], "Uninstall Programs": ["uninstaller"],
                    "Game Controllers": ["control", "joy.cpl"], "Notepad": ["notepad"],
                ]
                s.start(b.id, title: title, args: commands[title] ?? [])
            }.disabled(s.jobs[b.id] != nil)
        }
        Divider()
        Button("Duplicate Bottle", systemImage: "plus.square.on.square") { s.duplicate(b) }.disabled(
            s.jobs[b.id] != nil || s.copying.contains(b.id))
        Button("Move Bottle to Trash…", role: .destructive) { trash = b }.disabled(
            s.library.bottles.count < 2 || s.copying.contains(b.id) || s.jobs[b.id] != nil)
    }

    func bottleName(_ p: Program) -> String {
        s.library.bottles.first(where: { $0.id == p.bottle })?.name ?? ""
    }
    func feature(_ p: Program) -> some View {
        ZStack(alignment: .bottomLeading) {
            Cover(program: p)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(
                        p.lastRun == nil ? (p.sample ? "Included Game" : "Featured") : "Last Played",
                        systemImage: "gamecontroller.fill"
                    ).font(.headline)
                    Spacer()
                    controls(p)
                }
                Spacer()
                if let profile = p.profile {
                    Text(profile.path.title).font(.headline).foregroundStyle(.white.opacity(0.85))
                }
                Text(p.name).font(.system(size: 46, weight: .bold, design: .rounded)).lineLimit(1)
                    .minimumScaleFactor(0.55)
                Text(p.sample ? "Catch the stars. Dodge the meteors." : bottleName(p)).font(.title3)
                    .foregroundStyle(.white.opacity(0.89))
                Button {
                    s.launch(p)
                } label: {
                    Label("Play", systemImage: "play.fill").font(.headline).padding(.horizontal, 15)
                }.buttonStyle(.glassProminent).tint(.white).foregroundStyle(.black).controlSize(.extraLarge)
                    .background(.white.opacity(0.94), in: Capsule())
                    .disabled(s.jobs[p.bottle] != nil).opacity(s.jobs[p.bottle] == nil ? 1 : 0.5)
                    .padding(.top, 12)
            }.padding(28).foregroundStyle(.white).environment(\.colorScheme, .dark)
        }.frame(height: 300).clipShape(.rect(cornerRadius: 24)).contextMenu { options(p) }
    }

    func row(_ p: Program) -> some View {
        HStack(spacing: 14) {
            Cover(program: p).frame(width: 78, height: 48).clipShape(.rect(cornerRadius: 9))
            VStack(alignment: .leading) {
                Text(p.name).font(.headline)
                Text(bottleName(p)).foregroundStyle(.secondary)
            }
            Spacer()
            controls(p)
            Button("Play", systemImage: "play.fill") { s.launch(p) }.disabled(s.jobs[p.bottle] != nil)
        }.padding(.vertical, 6).contextMenu { options(p) }
    }
    func card(_ p: Program) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                s.launch(p)
            } label: {
                Cover(program: p).frame(height: 116).clipShape(.rect(cornerRadius: 15))
                    .overlay {
                        Image(systemName: "play.circle.fill").font(.largeTitle).foregroundStyle(.white)
                            .shadow(radius: 4)
                    }
            }.buttonStyle(.plain).disabled(s.jobs[p.bottle] != nil).accessibilityLabel("Play \(p.name)")
            HStack {
                VStack(alignment: .leading) {
                    Text(p.name).font(.headline).lineLimit(1)
                    Text(bottleName(p)).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                controls(p)
            }
        }.contextMenu { options(p) }
    }
    func controls(_ p: Program) -> some View {
        HStack(spacing: 8) {
            Button {
                var copy = p
                copy.favorite.toggle()
                s.edit { $0.put(copy) }
            } label: {
                Image(systemName: p.favorite ? "star.fill" : "star").foregroundStyle(
                    p.favorite ? Color.yellow : Color.primary)
            }.help(p.favorite ? "Remove from Favorites" : "Favorite").buttonStyle(.plain)
            Menu {
                options(p)
            } label: {
                Image(systemName: "ellipsis.circle")
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Program options")
        }.font(.title3)
    }
    @ViewBuilder func options(_ p: Program) -> some View {
        if p.file.pathExtension.lowercased() == "exe" {
            Button("Game Graphics…", systemImage: "slider.horizontal.3") { s.sheet = .profile(p) }
                .disabled(s.jobs[p.bottle] != nil)
        }
        Button("Edit Program…", systemImage: "pencil") { s.sheet = .program(p, false) }
        Button("Show in Finder", systemImage: "folder") {
            NSWorkspace.shared.activateFileViewerSelecting([p.file])
        }
        Button("Show Bottle", systemImage: "cube") { s.selection = .bottle(p.bottle) }
        Button("Show Log", systemImage: "text.alignleft") { s.sheet = .log(p.bottle) }
        Divider()
        Button("Remove from Library…", role: .destructive) { removing = p }
    }
}
