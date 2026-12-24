# Lutt Map Loader

Windows x64 Custom Levels browser for [Lutt Map Editor](https://github.com/BadSignal-Software/Lutt-Map-Editor). The current main-menu entry is library-only. Play is disabled pending a separate save system. No map is automatically applied to the campaign.

## Install

1. Close LUTT. Back up your saves. First check that your UE4SS build already works with the game, with UEHelpers and Lua io.popen enabled. This project does not install a proxy DLL or re-enable disabled mods.
2. Run Build.ps1 from PowerShell with Rust installed, or use a matched prebuilt loader. Merge dist/Loader/Binaries/Win64 into LightUpTheTown/Binaries/Win64 next to the shipping executable. The editor's Injector can install that folder on a clean UE4SS installation.
3. Check for lutt_loader.dll, lutt-bridge.exe and ue4ss/Mods/LuttMaps/Scripts/main.lua. The mod has enabled.txt. If your mod manager requires a mods.txt entry, enable LuttMaps there.
4. Add maps using the editor's Injector, or place v2 .luttmap files in Win64/maps. Open **Custom Levels** at the top right of the main menu. Refresh picks up new files. Show in folder selects the file in Explorer. Delete requires confirmation and moves only that file to maps/Trash. Move it back to maps to restore it. Close or Escape returns to the title menu.

## How it works

The main menu uses W_MainMenu_C and native UMG widgets. The bridge lists valid maps and accepts opaque content-bound identifiers for Explorer and Trash actions. The browser never loads runtime.lua or calls save or travel handlers. The previous world editing pipeline is retained separately for future isolated gameplay tests. See [format details](Format/SPEC.md).

## Tests

Run from the repository root.

```powershell
.\Build.ps1
cargo test --release --workspace --locked
node tests/loader.mjs
node tests/library.mjs
lua tests/menu.lua
lua tests/bridge.lua
```

Pass a real editor export as the optional first argument to tests/loader.mjs. The Node test runs the actual DLL host in an isolated temporary Win64 and tests malformed and corrupted input. The Lua test uses mock engine objects. Live UE4SS behavior still needs confirmation with your game version. The checksum provides no publisher authentication. Install only trusted binaries and maps.

[UE4SS object API](https://docs.ue4ss.com/lua-api/classes/uobject.html) · [World spawning](https://docs.ue4ss.com/lua-api/classes/uworld.html) · [MIT license](LICENSE)
