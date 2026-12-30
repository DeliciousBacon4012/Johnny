import Metal
import XCTest

@testable import Johnny

final class GraphicsTests: XCTestCase {
    func testProfilesAreScopedAndFlagsNeverConflict() throws {
        let b = Bottle(name: "Shared", graphics: .wine)
        var p = Program(bottle: b.id, name: "Sample", path: "/sample.exe")
        let dx = GameProfile(
            path: .dxvk, requestAPI: true, overlay: true, frameLimit: 60, filtering: 8, asyncShaders: true,
            lowLatency: true)
        p.profile = dx
        let copy = dx.applied(to: b)
        XCTAssertEqual(copy.graphics, .dxvk)
        XCTAssertEqual(b.graphics, .wine)
        XCTAssertEqual(p.command, ["/sample.exe", "-dx11"])
        p.arguments = "-D3D12"
        XCTAssertEqual(p.command, ["/sample.exe", "-D3D12"])
        let env = try Runner(wine: Component.wine.location, bottle: copy, profile: dx).environment(
            forGame: true)
        XCTAssertTrue(env["DXVK_CONFIG_FILE"]?.hasPrefix("Z:\\") == true)
        XCTAssertEqual(env["DXVK_FRAME_RATE"], "60")
        XCTAssertTrue(dx.dxvkConfig.contains("d3d11.samplerAnisotropy = 8"))
        XCTAssertTrue(dx.dxvkConfig.contains("dxvk.enableAsync = True"))
        XCTAssertTrue(dx.dxvkConfig.contains("dxgi.maxFrameLatency = 1"))
        XCTAssertEqual(try JSONDecoder().decode(Program.self, from: JSONEncoder().encode(p)), p)
    }
    func testDistinctLoaders() throws {
        let shared = Bottle(name: "Arcade", graphics: .dxvk)
        for (api, loader) in [(GraphicsPath.direct12, "d3d12,dxgi=b"), (.vulkan, "vulkan-1=b")] {
            let profile = GameProfile(path: api)
            let job = Runner(
                wine: Component.wine.location, bottle: profile.applied(to: shared), profile: profile)
            let env = try job.environment(forGame: true)
            XCTAssertTrue(env["WINEDLLOVERRIDES"]?.contains(loader) == true)
            XCTAssertNil(env["WINE_D3D_CONFIG"])
            XCTAssertNil(env["DXVK_CONFIG_FILE"])
            XCTAssertFalse(try job.environment(forGame: false)["WINEDLLOVERRIDES"]!.contains(loader))
        }
    }
    func testOldAndFutureLibraries() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        var lib = Library.initial()
        lib.schema = nil
        try lib.save(file)
        let before = try Data(contentsOf: file)
        let updated = try Library.load(file)
        XCTAssertEqual(updated.schema, Library.currentSchema)
        XCTAssertNil(updated.programs.first?.profile)
        XCTAssertEqual(try Data(contentsOf: file), before)
        lib.schema = 500
        try lib.save(file)
        XCTAssertThrowsError(try Library.load(file))
    }
    func testMetalAndDXRAreIndependent() {
        var r = GraphicsReport(gpu: "Test", metalRays: true, runtime: "Test")
        r.read(
            "JOHNNY dxr=0\r\nJOHNNY model=60\r\nJOHNNY path=/private/example\nJOHNNY error=hidden text",
            group: "12")
        XCTAssertTrue(r.metalRays)
        XCTAssertEqual(r.dxr, "Unavailable")
        XCTAssertEqual(r.model, "6.0")
        XCTAssertEqual(r.values.count, 2)
        r.read("JOHNNY dxr=11", group: "12")
        XCTAssertEqual(r.dxr, "Tier 1.1")
        XCTAssertEqual(GraphicsReport.level("b000"), "11.0")
        XCTAssertEqual(GraphicsReport.level("9300"), "9.3")
    }
    func testMetalShaderBuild() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("No Metal device") }
        _ = try StudioShader.pipeline(device: device)
    }
}
