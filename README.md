# Lutt Map Loader

Windows x64 runtime for offline v2 maps made with [Lutt Map Editor](https://github.com/BadSignal-Software/Lutt-Map-Editor). It adds meshes and native game Blueprints, edits placed actors in a loaded level, applies lighting parameters, and supports building an island above the current world.

## Install

1. Close LUTT. Back up your saves. First check that your UE4SS build already works with the game, with UEHelpers and Lua io.popen enabled. This project does not install a proxy DLL or re-enable disabled mods.
2. Run Build.ps1 from PowerShell with Rust installed, or use a matched prebuilt loader. Merge dist/Loader/Binaries/Win64 into LightUpTheTown/Binaries/Win64 next to the shipping executable. The editor's Injector can install that folder on a clean UE4SS installation.
3. Check for lutt_loader.dll, lutt-bridge.exe and ue4ss/Mods/LuttMaps/Scripts/main.lua. The mod has enabled.txt. If your mod manager requires a mods.txt entry, enable LuttMaps there.
4. Stage a .luttmap with the editor or place it at maps/active.luttmap under Win64. Restart LUTT and enter the intended neighborhood. The loader waits for that area's PersistentLevel and a valid player. Check UE4SS.log for [LuttMaps]. Remove active.luttmap or disable the mod and restart to stop applying a layout.

## How it works

The UE4SS script invokes a fixed sibling host, which loads the DLL by absolute path. The exported C function lutt_read_active reads the local map, validates framing, checksum, JSON, assets and transforms, and returns a bounded plan. The editor and DLL share [the v2 format](Format/SPEC.md). The caller supplies a writable buffer and its capacity. A positive return gives plan length, negative gives diagnostic length with the sign reversed, and zero signals a buffer problem.

Lua runs up to 16 operations per game-thread callback. It checks original class and mesh identity before mutation. Removal hides an actor and disables collision. Scripts attached to hidden actors may continue to run. Moving a static actor can change baked lighting. The game retains its own travel, AI, quests, navigation and save system. Lighting parameters depend on components and materials being present. A missing asset or runtime failure can leave partial edits. This is a runtime mod, with no repacking of the installed content.

## Tests

Run from the repository root.

```powershell
.\Build.ps1
cargo test --release --workspace --locked
node tests/loader.mjs
lua tests/bridge.lua
```

Pass a real editor export as the optional first argument to tests/loader.mjs. The Node test runs the actual DLL host in an isolated temporary Win64 and tests malformed and corrupted input. The Lua test uses mock engine objects. Live UE4SS behavior still needs confirmation with your game version. The checksum provides no publisher authentication. Install only trusted binaries and maps.

[UE4SS object API](https://docs.ue4ss.com/lua-api/classes/uobject.html) · [World spawning](https://docs.ue4ss.com/lua-api/classes/uworld.html) · [MIT license](LICENSE)
