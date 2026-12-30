#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
headers=.build/headers
mkdir -p "$headers/vulkan"
for file in vk_platform.h vulkan_core.h; do
  curl -fsSL "https://raw.githubusercontent.com/KhronosGroup/Vulkan-Headers/v1.2.198/include/vulkan/$file" -o "$headers/vulkan/$file"
done
(cd "$headers" && shasum -a 256 -c - <<'SUMS'
dfca6a95c7b511fdcf731d09c30fc145ef1801bef53799f4bcfdbe00a936cd48  vulkan/vk_platform.h
b2e7e3be29a4ccb12ff169c8ebb4850ee9295cc1904f74d795cab5dd64ba1060  vulkan/vulkan_core.h
SUMS
)
"${ZIG:-zig}" cc Diagnostics/GraphicsCheck.c -I"$headers" -target x86_64-windows-gnu -Os -s -ld3dcompiler_47 -o Diagnostics/GraphicsCheck.exe
