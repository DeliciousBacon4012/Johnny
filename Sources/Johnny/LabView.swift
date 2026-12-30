import Metal
import SwiftUI

struct LabView: View {
    @Environment(Store.self) var store
    @State private var copied = false
    var lab: LabState { store.lab }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            RayStudio()
            let gpu = MTLCreateSystemDefaultDevice()
            HStack(spacing: 12) {
                Image(systemName: "cpu.fill").font(.title).foregroundStyle(.indigo)
                VStack(alignment: .leading, spacing: 4) {
                    Text(gpu?.name ?? "No Metal device").font(.title3.bold())
                    Text(
                        gpu?.supportsRaytracing == true
                            ? "Metal ray tracing API available" : "Metal ray tracing API unavailable"
                    ).foregroundStyle(.secondary)
                }
                Spacer()
                if lab.running {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { lab.task?.cancel() }.disabled(lab.task?.isCancelled == true)
                } else {
                    Button(lab.report == nil ? "Run GPU Checks" : "Test Again", systemImage: "play.fill") {
                        lab.start(store)
                    }
                    .buttonStyle(.glassProminent).controlSize(.large)
                    .disabled(store.installTask != nil)
                }
            }
            if lab.running {
                Text(lab.task?.isCancelled == true ? "Finishing the current check…" : lab.progress)
                    .foregroundStyle(.secondary)
            }
            if let report = lab.report {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Windows graphics").font(.title2.bold())
                        Spacer()
                        Button(
                            copied ? "Copied" : "Copy Report",
                            systemImage: copied ? "checkmark" : "doc.on.doc"
                        ) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(report.summary, forType: .string)
                            copied = true
                            Task {
                                try? await Task.sleep(for: .seconds(2))
                                copied = false
                            }
                        }.buttonStyle(.borderless)
                    }
                    Text("\(report.runtime) · \(report.date.formatted(date:.abbreviated,time:.shortened))")
                        .foregroundStyle(.secondary)
                }
                results(report)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text("What can Windows games use?").font(.title2.bold())
                    Text(
                        "Check Direct3D 11, Direct3D 12, Shader Model 6, Vulkan and DirectX Raytracing in a temporary Wine bottle. This takes about a minute and leaves your games alone."
                    )
                    Text(
                        "Ray Studio renders reflections with a native Metal shader. Windows games require their own DXR support."
                    ).foregroundStyle(.secondary)
                }.fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    func results(_ r: GraphicsReport) -> some View {
        let v = r.values
        let dxvk = v["dxvk.exit"] != nil
        let level = GraphicsReport.level(v[dxvk ? "dxvk.d3d11" : "11.d3d11"])
        let sm5 = v[dxvk ? "dxvk.ps5" : "11.ps5"] == "1"
        let compute = v["12.compute6"] == "1"
        return VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 0) {
                row(
                    "Direct3D 11",
                    dxvk
                        ? "DXVK · Wine default \(GraphicsReport.level(v["11.d3d11"]) ?? "unknown")"
                        : "Runtime default", level.map { "Level \($0)" } ?? "No device", sm5)
                Divider()
                row(
                    "Pixel shader", "HLSL compile and device creation", sm5 ? "SM 5.0 passed" : "Unverified",
                    sm5)
                Divider()
                row(
                    "Direct3D 12",
                    r.model.map { "Reported Shader Model \($0)" } ?? "Device and command queue",
                    v["12.queue"] == "1" ? "Queue ready" : "Unavailable", v["12.queue"] == "1")
                Divider()
                row(
                    "Compute shader", "SM 6.0 · 64 GPU outputs", compute ? "64 verified" : "Unverified",
                    compute)
                Divider()
                row("Vulkan", "Windows graphics queue", v["vk.vulkan"] ?? "No device", v["vk.vulkan"] != nil)
                Divider()
                row(
                    "Ray tracing", "DirectX Raytracing (DXR)", r.dxr ?? "Unknown",
                    ["10", "11"].contains(v["12.dxr"] ?? ""))
            }.padding(.horizontal, 16).background(.background.secondary, in: .rect(cornerRadius: 16))
            Text(
                "These checks measure individual features. Games can require additional extensions or shader models. Ray Studio runs separately on Metal."
            ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
    func row(_ title: String, _ subtitle: String, _ value: String, _ pass: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: pass ? "checkmark.circle.fill" : "minus.circle").foregroundStyle(
                pass ? .green : .secondary)
            Text(title).font(.headline).frame(width: 128, alignment: .leading)
            Text(subtitle).foregroundStyle(.secondary).font(.callout)
            Spacer()
            Text(value).fontWeight(.medium).monospacedDigit()
        }.padding(.vertical, 12)
    }
}
