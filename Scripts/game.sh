#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
"${ZIG:-zig}" cc Sample/Starfall.c -target x86_64-windows-gnu -Os -s -Wl,--subsystem,windows -ld3d11 -ldxguid -lgdi32 -o Sample/Starfall.exe
