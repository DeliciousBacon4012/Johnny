# Graphics Lab

The packaged app runs the checked-in Windows helper in a disposable prefix. Each API gets a separate process. The probe reads the loader and device responses rather than inferring compatibility from the presence of DLLs. Johnny keeps the latest local report in `~/Library/Application Support/Johnny/GraphicsReport.json`.

| Check | Passing means |
| --- | --- |
| Direct3D 11 | The runtime can create a device at the reported feature level. The separate pixel shader check requires compilation and device shader creation at SM 5.0. |
| Direct3D 12 | A D3D12 device and direct command queue were created. |
| SM 6.0 compute | The GPU executed the DXIL kernel in [Verify.hlsl](Verify.hlsl). All 64 words matched their expected values after a fence and readback. |
| Vulkan | A Windows Vulkan application could create a logical device with a graphics queue. The number is the physical device’s reported API version. |
| DirectX Raytracing | The device returned a DXR tier from [D3D12 options 5](https://learn.microsoft.com/en-us/windows/win32/api/d3d12/ns-d3d12-d3d12_feature_data_d3d12_options5). No DXR workload is submitted. |
| Metal | The Mac advertises [supportsRaytracing](https://developer.apple.com/documentation/metal/mtldevice/supportsraytracing). This flag alone says nothing about Windows DXR support or dedicated hardware. |

Ray Studio traces analytic sphere intersections in a native Metal fragment shader. The light direction and reflection count affect the rendered scene only. It draws on demand to avoid a continuous render loop. It can run independently of the Windows checks.

## Rebuilding the helper

The normal Johnny build needs neither Zig nor DXC. To change the compute workload, edit the HLSL and its matching CPU validation in GraphicsCheck.c. The checked-in Verify.h was produced with [Microsoft DXC 1.8.2505.1](https://github.com/microsoft/DirectXShaderCompiler/releases/tag/v1.8.2505.1). From the project root run the following in a shell with the compiler available, or invoke the Windows compiler through Wine.

```sh
mkdir -p .build
dxc -T cs_6_0 -E main -Qstrip_debug -Qstrip_reflect -Fo .build/Verify.dxil Diagnostics/Verify.hlsl
xxd -i -n verify_shader .build/Verify.dxil > Diagnostics/Verify.h
Scripts/probe.sh
```

The final script uses Zig 0.13.0 and downloads two checksum-pinned headers from [Khronos Vulkan-Headers](https://github.com/KhronosGroup/Vulkan-Headers/tree/v1.2.198). Set `ZIG` if the compiler isn't on PATH. The generated Windows executable is distributed alongside the source and the same MinGW and Zig notices as Starfall.

## Extending the app

1. Add a stable ID to `GraphicsPath` in GameProfile.swift. Map it to an existing or new renderer and specify its required loaders in Runner. Keep driver preferences separate from optional game-specific command-line arguments.
2. Add a standalone helper check and register it in GraphicsProbe. Allow only the expected output fields in GraphicsReport, then add the corresponding LabView row and test. Keep the absence of a query distinct from a negative result.
3. Add optional library fields for backwards-compatible changes. Bump the schema for incompatible changes and provide a migration. Release builds refuse to write a future library schema they cannot read.
4. Run `JOHNNY_LAB=1 JOHNNY_SMOKE=1 swift test -c release` on a logged-in Mac. Inspect the output for feature-level changes and failures. A passed feature test does not guarantee an entire game works.
