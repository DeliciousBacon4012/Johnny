import SwiftUI

// Stable IDs are saved in Library.json. A launch profile overrides only the
// selected game's process. The bottle's display settings remain shared.
enum GraphicsPath: String, CaseIterable, Codable {
    case inherit, dxvk, direct12, vulkan, openGL, runtime
    var title: String {
        switch self {
        case .inherit: "Bottle settings"
        case .dxvk: "Direct3D 10 / 11 · DXVK"
        case .direct12: "Direct3D 12 · Wine"
        case .vulkan: "Windows Vulkan"
        case .openGL: "Wine · OpenGL"
        case .runtime: "Runtime default"
        }
    }
    var detail: String {
        switch self {
        case .inherit: "Uses the renderer, frame limit and overlay from the bottle."
        case .dxvk: "For games that need Direct3D 11 and Shader Model 5. Uses DXVK for macOS."
        case .direct12: "Selects Wine’s D3D12 and DXGI libraries. Select DirectX 12 in the game if needed."
        case .vulkan: "Selects Wine’s built-in Vulkan loader. Select Vulkan in the game if available."
        case .openGL: "For older games and desktop programs. Some Direct3D features may be unavailable."
        case .runtime: "Leaves renderer selection to your Wine build. Useful with a custom graphics stack."
        }
    }
    var unrealArgument: String? {
        switch self {
        case .dxvk: "-dx11"
        case .direct12: "-dx12"
        case .vulkan: "-vulkan"
        default: nil
        }
    }
    var renderer: Graphics? {
        switch self {
        case .inherit: nil
        case .dxvk: .dxvk
        case .openGL: .wine
        case .direct12, .vulkan, .runtime: .runtime
        }
    }
}

struct GameProfile: Codable, Equatable, Sendable {
    var path: GraphicsPath = .inherit
    var requestAPI = false
    var overlay = false
    var frameLimit = 0
    var filtering = 0
    var asyncShaders = false
    var lowLatency = false

    var dxvkConfig: String {
        guard path == .dxvk else { return "" }
        var lines = [String]()
        if [2, 4, 8, 16].contains(filtering) { lines.append("d3d11.samplerAnisotropy = \(filtering)") }
        if asyncShaders { lines.append("dxvk.enableAsync = True") }
        if lowLatency { lines.append("dxgi.maxFrameLatency = 1") }
        return lines.joined(separator: "\n")
    }

    func applied(to bottle: Bottle) -> Bottle {
        guard let renderer = path.renderer else { return bottle }
        var copy = bottle
        copy.graphics = renderer
        copy.hud = overlay && path != .openGL
        copy.fps = renderer == .dxvk ? frameLimit : 0
        return copy
    }

    func extraArguments(existing: [String]) -> [String] {
        guard requestAPI, let flag = path.unrealArgument,
            !existing.contains(where: {
                ["-dx11", "-dx12", "-d3d11", "-d3d12", "-vulkan"].contains($0.clean.lowercased())
            })
        else { return [] }
        return [flag]
    }
}

struct GraphicsEditor: View {
    @Environment(Store.self) var store
    let program: Program
    @State var profile: GameProfile
    var busy: Bool { store.jobs[program.bottle] != nil }
    var unavailable: Bool {
        let bottle = store.library.bottles.first { $0.id == program.bottle }
        return profile.path == .dxvk && (bottle?.runtimePath != nil || !store.custom.isEmpty)
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(program.name).font(.title2.bold()).lineLimit(1).padding(.top, 18)
            Text("Game Graphics").foregroundStyle(.secondary)
            Form {
                Section {
                    Picker("Graphics path", selection: $profile.path) {
                        ForEach(GraphicsPath.allCases, id: \.self) { Text($0.title) }
                    }
                    Text(profile.path.detail).foregroundStyle(.secondary).fixedSize(
                        horizontal: false, vertical: true)
                    if unavailable { Text("DXVK requires managed Wine.").foregroundStyle(.orange) }
                    if let flag = profile.path.unrealArgument {
                        Toggle("Request \(flag) at launch", isOn: $profile.requestAPI)
                        Text(
                            "For compatible Unreal Engine games only. Existing API arguments take precedence."
                        ).font(.callout).foregroundStyle(.secondary)
                    }
                    if profile.path != .inherit && profile.path != .openGL {
                        Toggle(
                            profile.path == .dxvk
                                ? "FPS and shader compiler overlay" : "Metal performance overlay",
                            isOn: $profile.overlay)
                    }
                } footer: {
                    Text("Only this shortcut changes. A game must support the selected API.")
                }
                if profile.path == .dxvk {
                    Section("DXVK Tuning") {
                        Picker("Frame limit", selection: $profile.frameLimit) {
                            Text("Unlimited").tag(0)
                            ForEach([30, 45, 60, 90, 120, 144], id: \.self) { Text("\($0) FPS").tag($0) }
                        }
                        Picker("Anisotropic filtering", selection: $profile.filtering) {
                            Text("Game default").tag(0)
                            ForEach([2, 4, 8, 16], id: \.self) { Text("\($0)×").tag($0) }
                        }
                        Toggle("Limit queued frames to one", isOn: $profile.lowLatency)
                        Toggle("Asynchronous shader compilation", isOn: $profile.asyncShaders)
                        if profile.asyncShaders {
                            Text(
                                "Experimental. Objects can appear late while shaders compile. Avoid this option in anti-cheat games."
                            ).foregroundStyle(.orange)
                        }
                        if !profile.dxvkConfig.isEmpty {
                            Text("Custom tuning replaces the game’s dxvk.conf for this launch.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Button("Reset to Bottle Settings") { profile = GameProfile() }
            }.formStyle(.grouped)
            Footer(title: "Save", enabled: !busy && !unavailable) {
                store.sheet = nil
                store.edit { library in
                    guard let i = library.programs.firstIndex(where: { $0.id == program.id }) else { return }
                    library.programs[i].profile = profile.path == .inherit ? nil : profile
                }
            }
        }.frame(width: 520, height: 580)
    }
}
