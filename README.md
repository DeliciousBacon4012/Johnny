# Johnny

Johnny is a native macOS app for running Windows games and programs with Wine. It’s free and open source, with no account, subscription, telemetry or background service. SwiftUI provides the library, Liquid Glass controls, native scrolling, keyboard commands and system appearance. Wine runs as a separate process.

## Build and play

Use macOS 26 or later and Xcode 26 or later with Swift 6.2 or newer. The managed Wine build is x86-64 and needs Rosetta on Apple silicon. The tested machine was an Apple silicon Mac.

```sh
git clone https://github.com/DeliciousBacon4012/Johnny.git
cd Johnny
Scripts/build.sh
open dist/Johnny.app
```

The script builds for your Mac and applies a local ad hoc signature. The app is not notarized. Use the packaged app for file associations, the icon and the bundled game. You can move it to Applications.

Select **Play** on Starfall, a small Windows game included to check your setup. Press Space to play, use the arrow keys to steer, collect gold stars and dodge red rocks. Esc quits. The first run offers to download Wine and creates the Arcade bottle. Setup can take a minute. Once installed, Johnny works offline with local programs.

## Add a game

1. **New Bottle** (⌘N) creates a separate Windows environment. Use the default Arcade bottle or make one for each game that needs different settings.
2. **Run Installer** (⌘I) opens a trusted EXE or MSI in the chosen bottle. After the installer exits, select the installed program from the scan results. Some installers leave helpers running. Close them before scanning.
3. **Add Program** (⌘O) links an existing executable in place. You can also drop a file into the library. For manual discovery, open the bottle and choose **Find Apps** or browse its **C Drive**.
4. Use the program menu to set a cover image, working folder or launch arguments. Enter each argument on a separate line. Spaces in an argument are preserved. Johnny passes the arguments directly to Wine without a shell.
5. Use the star for favorites. The toolbar switches between gallery and list views. Recently Played counts successful sessions after exit.

**Only run programs you trust.** Bottles separate Windows configuration and installed files. Wine programs run with your Mac account’s access and can reach files outside their C drive, including through the Z drive. A bottle is not a security sandbox.

## New in 0.2.1

**Bottle Settings → Wine → Choose Executable** pins a local `wine` or `wine64` to one bottle. This is useful when one game needs a different runtime, such as an existing local Game Porting Toolkit installation. Other bottles and Graphics Lab continue to use the app's default. Johnny does not download or redistribute the toolkit.

1. Create a fresh bottle or duplicate an existing one before changing Wine builds.
2. Choose a trusted executable with a matching `wineserver` alongside it. Keep **Runtime Default** to use its built-in graphics libraries and **Bottle settings** in the game's graphics profile. Johnny's managed DXVK integration requires managed Wine.
3. Use **Advanced** for environment settings your build requires. Johnny passes `WINEESYNC`, `WINEFSYNC`, `WINEMSYNC` and `ROSETTA_ADVERTISE_AVX` to setup and server commands as well as games.
4. Keep the runtime in place. If it moves, select its new location. Johnny stops before opening that drive with a different build. **Use App Settings** removes the override.

## New in 0.2

**Graphics Lab** checks the graphics stack in a disposable Wine bottle. Compare runtime and DXVK feature levels, compile a Direct3D 11 pixel shader, run a Direct3D 12 compute shader and check Windows Vulkan and DXR. Copy Report includes device and driver results, with no game paths or launch arguments. **Ray Studio** is a separate interactive Metal scene with adjustable lighting and reflections. [How the tests work](Diagnostics/README.md).

Open a game’s **… → Game Graphics** to override the bottle for that shortcut. The default inherits the bottle unchanged.

| Profile | What Johnny changes |
| --- | --- |
| Direct3D 10 / 11 | Uses DXVK with optional FPS cap, performance overlay, anisotropic filtering, one queued frame and experimental async shader compilation |
| Direct3D 12 | Selects Wine’s D3D12 and DXGI loaders |
| Windows Vulkan | Selects Wine’s Vulkan loader for games with a Vulkan renderer |
| Wine · OpenGL | Uses the OpenGL renderer for WineD3D |
| Runtime default | Leaves API selection to the Wine build, including custom runtimes |

Choose the API inside the game as well. Compatible Unreal Engine games can optionally receive `-dx11`, `-dx12` or `-vulkan`. Existing explicit API arguments take precedence. A profile cannot add a missing renderer to a game. Async shaders may cause temporarily missing objects. Custom DXVK configuration replaces the game’s dxvk.conf only for that launch.

For an upgrade, close Johnny and replace the app bundle. Version 0.2.1 reads 0.1 and 0.2 libraries without rewriting them at launch. Saving uses library format 3 so older builds cannot accidentally ignore a bottle’s Wine selection. Back up the Johnny folder before upgrading if you may need to roll back.

## Compatibility and settings

| Renderer | When to try it |
| --- | --- |
| Wine · OpenGL | Default for older games and desktop applications |
| DXVK · Vulkan | Direct3D 10 and 11 games. Includes optional performance overlay and frame limit |
| Wine · Vulkan | Experimental alternative if OpenGL gives rendering issues |

In **Bottle Settings**, adjust Retina mode, Windows scaling, logging, DLL overrides or environment variables. Changes apply on the next launch. The **Tools** menu includes Wine Configuration for Windows version and audio settings, Game Controllers, Task Manager, Registry Editor, Notepad and the uninstaller. Use **Duplicate Bottle** with Windows programs closed before experimenting. Copies include the C drive and remap internal shortcuts. Files outside the bottle remain shared.

Johnny tracks one active launch per bottle and waits for background Wine processes. You can use different bottles at the same time. **Stop** ends the bottle’s Wine server and can lose unsaved work. The latest and previous launch logs are local. Review logs for personal paths or private data before sharing them.

Game compatibility depends on Wine, the renderer and the game. Direct3D 12 compute and Vulkan device creation have been tested on one M2 Max with managed Wine. DirectX Raytracing was unavailable there. Kernel anti-cheat, DRM, third-party launchers and commercial game performance remain unverified. Johnny does not ship a Windows license, proprietary graphics components, storefronts or third-party games.

## Storage and runtimes

Files live in `~/Library/Application Support/Johnny/`. **Settings → Show Johnny Files** opens this directory. Back up the whole directory with Wine closed. The JSON library stores paths, launch arguments and settings in plain text. Keep secrets out of them. Removing a shortcut leaves the file alone. Removing a bottle sends its drive to the Trash.

Johnny downloads [Wine Stable 11.0_1](https://github.com/Gcenx/macOS_Wine_builds/releases/tag/11.0_1) (185 MB) and, only when selected, [DXVK for macOS](https://github.com/Gcenx/DXVK-macOS/releases/tag/v1.10.3-20230507-repack) (2.8 MB). Download URLs and SHA-256 checksums are pinned in [Runtime.swift](Sources/Johnny/Runtime.swift). Expect roughly 690 MB for both unpacked components and about 330 MB per fresh bottle before games.

For DXVK, Johnny checks the bottle’s existing 32- and 64-bit D3D11 and D3D10Core DLLs against stock Wine before installing the replacement modules. Switching back selects the built-in Wine modules. DXVK integration requires managed Wine. You can instead select a custom Wine executable with its matching wineserver in Settings. Test alternate builds in a copy of your bottle first.

## Development

- `swift test` runs local tests without downloading a runtime.
- `JOHNNY_LAB=1 swift test` runs real driver tests. See [Diagnostics](Diagnostics/README.md) for probe source, rebuild steps and extension guidance.
- `JOHNNY_SMOKE=1 swift test` also downloads missing components and runs Starfall in a temporary bottle on a logged-in Mac. It checks simulated steering, Direct3D swap-chain presentation and a pixel readback with each renderer.
- [Starfall.c](Sample/Starfall.c) is the complete source for the included x86-64 Windows sample. To rebuild the checked-in executable, run `Scripts/game.sh` with Zig 0.13.0 on PATH or set `ZIG` to the compiler path.
- [Scripts/Icon.swift](Scripts/Icon.swift) draws the app icon. [Artwork.swift](Sources/Johnny/Artwork.swift) draws the default cover with SwiftUI Canvas.

## License

Johnny, GraphicsCheck and Starfall source are [MIT licensed](LICENSE). See the [MinGW](Sample/MinGW-LICENSE.txt) and [Zig](Sample/Zig-LICENSE.txt) notices for the sample build. Wine and DXVK are separate downloads governed by their respective upstream licenses. This independent project includes no CrossOver code, resources or binaries.
