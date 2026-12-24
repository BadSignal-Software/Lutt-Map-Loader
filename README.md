# Lutt Map Loader

Windows x64 custom levels for [Lutt Map Editor](https://github.com/BadSignal-Software/Lutt-Map-Editor). This is an experimental UE4SS mod for the Unreal 5.4 build of Light Up The Town. Verify the game build and keep your own backups. The format is offline and unsigned. Use trusted maps and mods.

## Install and play

1. Close LUTT. Use **Injector → Install / update UE4SS mod** in the full Studio build. It needs a working UE4SS build with UEHelpers, Lua io.popen and support for the [UE4SS path override](https://docs.ue4ss.com/installation-guide.html). To build manually, run **.\Build.ps1** with Rust on Windows, then merge dist/Loader/Binaries/Win64 into LightUpTheTown/Binaries/Win64. Keep all six files together.
2. Add maps with **Add to library** or put [v2 maps](Format/SPEC.md) in Win64/maps. Start LUTT and choose **Custom Levels** at the top right. Refresh picks up new files. Show in folder selects a file. Delete moves only the selected map to maps/Trash. Restore its original name to reconnect its profile.
3. Select a map and click **Play**. The original library stays open while a second window initializes. Both new and saved sessions ask the native level streaming manager for the selected playable area directly. For Tutorial_Home, the mod marks TutHome visited in the private profile and selects TutHome_Default. The base environment is still the tutorial home. At startup the custom loader asks LUTT to skip the Bean and Chuck barn conversation if it starts. Other sequences keep their usual behavior. The mod does not run the New Game cinematic or the Continue handler. Local gameplay scripts may still run. Current layouts with an Island anchor use Suburb02 as their host to avoid the home tutorial and its delayed camera reset. Other Current layouts use the home area. Levels with no supported non-cinematic route stop with a message.
4. Pause in the custom game and click **Return to Menu**. This requests the game's save after the edits finish and closes the custom window. Island maps request user-data saving to avoid storing a raised spawn. F10 exits without requesting an additional save. Built-in autosaves still apply. Closing a custom session returns to the original library.

## Landscape maps

Update the DLL, bridge and scripts together. For a map with custom ground, the DLL expands the validated height grid to 625 solid tiles. Ground is built before the regular actor edits, so allow a few seconds for placement. Island travel still requires a flat landing and a successful batch. The mod resolves the grass, dirt, road and snow resources from the local game. It leaves the cooked level terrain and packaged assets in place.

## Bean's starting point

The optional START in a plan places Bean after the edits finish. Island maps require a supporting tile centre or a solid horizontal cube beneath the chosen point. The loader resets movement when teleporting and returns Bean to the same point after a fall below the island. Without a marker, islands use the centre and other maps retain the game's start. Named maps rely on Unreal to accept the selected teleport. Keep the destination clear.

## Save boundaries

Each profile is under **Win64/maps/Profiles/<map-id>/Saved/SaveGames**. The ID covers the filename and map bytes. Renaming or replacing a map starts a different profile. Keep this folder if you move or reinstall the game. The bridge refuses an incomplete save set instead of requesting a new game over it. Back up a damaged profile separately before moving it aside. Never move its saves into your regular save folder.

For custom sessions, the bridge copies the local UE4SS DLL, settings, UEHelpers and LuttMaps scripts into a versioned Win64/LuttPlay-… folder. Only its UE4SS.log receives a low-integrity label. The normal UE4SS log and settings keep their permissions. The preflight checks that the child can write to the private log. The proxy receives --disable-ue4ss for bridge calls and --ue4ss-path for the custom game.

The mod in the original title process only manages the library. The original game itself still uses its usual save directory. Play validates the selected map again, creates a profile with an inherited low integrity label and starts a restricted Windows child. The preflight child must write inside the profile and must be denied creation in the normal parent. The launch redirects Unreal's UserDir, sets process-local profile and temp variables and requests NoSteam. Only the low-integrity bridge can return the selected DLL plan. The child checks Unreal's reported saved directory before starting gameplay, applying changes, travelling or requesting a save. No campaign save files are swapped, copied or patched.

This relies on normal Windows file integrity labels and a local filesystem with Windows access controls. Low integrity limits writes to normal files but is not a read barrier or a sandbox for untrusted code. Other low-integrity files, external programs, third-party mods, Steam relaunch and cloud behavior are outside this protection. Avoid save managers. Do not weaken permissions to work around launch errors. The launcher rejects unsupported paths and has no normal-privilege fallback. Two game windows need more memory. Some game, UE4SS or Steam builds may block the second window, require a writable log folder or ignore the redirect. If the second window stays on the normal title screen, close it. Do not manually choose Continue or New Game there.

[Windows integrity levels](https://learn.microsoft.com/en-us/windows/win32/secauthz/mandatory-integrity-control) · [Unreal UserDir](https://dev.epicgames.com/documentation/en-us/unreal-engine/API/Runtime/Core/FPaths/CustomUserDirArgument) · [UE4SS world API](https://docs.ue4ss.com/lua-api/classes/uworld.html)

## Tests

From the repository root with Windows, Rust, Node.js and Lua 5.4, run

```powershell
.\Build.ps1
cargo test --release --workspace --locked
node tests/loader.mjs
node tests/library.mjs
rustc tests/dummy.rs -o target/dummy.exe
node tests/isolation.mjs
lua tests/menu.lua
lua tests/session.lua
lua tests/session.lua legacy
lua tests/bridge.lua
```

Custom gameplay uses one recurring game-thread timer when available. Older UE4SS builds reuse a single queued callback. The session tests cover both paths, nested updates, cancellation and late callbacks after shutdown. Keep movement diagnostics out of the live timer. The Lua tests simulate gameplay and cannot reproduce native engine crashes.

The isolation test runs the real bridge and DLL with a dummy game and disposable files. It checks two map IDs, resume, private logging, incomplete saves and denial of file creation, overwrite and deletion in a mock campaign. The Lua tests use mock objects and check direct routing on fresh and resumed sessions, including missing worlds and unsupported levels. These checks do not establish live game compatibility. For a live smoke test use a disposable Windows account without campaign progress or cloud sync. Test Tutorial_Home, return, resume, then play a different map and compare profile directories. Confirm that a failed path check exits before gameplay.

[MIT license](LICENSE)
