# SwiftUI Windows Programs launcher

## Scope

New folder [`app-swiftui/`](app-swiftui/). The GPUI app stays the full product. The SwiftUI app is a light launcher over the same C backend and the same data home.

The implementer copy of this plan lives at [`app-swiftui/PLAN.md`](app-swiftui/PLAN.md). Write that file first, then implement from it. Subagents read `app-swiftui/PLAN.md`, not a chat-only plan.

## Merge isolation

Touch only files under `app-swiftui/`, plus one prepend to the root [`README.md`](README.md) and this fork's GitHub workflows. Everything else is read-only so later GPUI, backend, and release merges stay clean.

Root [`README.md`](README.md) change, for easier upstream merges:

- Insert a short fork section at the top.
- Leave the original README text after that section byte-for-byte unchanged: same headings, badges, links, and order.
- Do not rewrite, reflow, or retitle the original sections.

The fork section names this repo as a fork of [metalsharp/MetalSharp](https://github.com/metalsharp/MetalSharp), `origin` `CherryPerry/MetalSharp-SwiftUI`, `upstream` `metalsharp/MetalSharp`, and points to [`app-swiftui/`](app-swiftui/) as the light SwiftUI launcher. Setup, Wine, and updates stay with the main app.

Do not edit:

- [`app-gpui/`](app-gpui/) sources, assets, packaging, or route inventory
- [`app/src-c/`](app/src-c/), [`app/updater/`](app/updater/), native helpers, or Wine shims
- [`docs/`](docs/), root [`AGENTS.md`](AGENTS.md), [`CHANGELOG.md`](CHANGELOG.md)
- [`.github/`](.github/) except this fork's GitHub workflows, [`tools/`](tools/), [`CMakeLists.txt`](CMakeLists.txt), [`tools/release/set-version.sh`](tools/release/set-version.sh)
- Root [`.gitignore`](.gitignore)

Allowed reuse, without modifying those files:

- Read version from `CMakeLists.txt`
- Run `make -C app/src-c` and `make -C app/src-c VARIANT=fex BUILD_DIR=...`
- Copy assets from `app-gpui/assets/` at pack or run time
- Compile packed-game launcher sources from `app-gpui/game-app/` if pack-as-`.app` is kept
- Copy the process-manager helper, rules, and licenses into the light bundle when those features need them
- Read GPUI behavior as a spec; reimplement the needed host logic in Swift

Build output stays in `app-swiftui/.build/` and `app-swiftui/target/`. Ignore those with `app-swiftui/.gitignore`. Do not commit copied assets; `scripts/repack-assets.sh` writes them into the build or `.app` on demand.

Build and run notes live in `app-swiftui/README.md`. Agent rules for this launcher live in [`app-swiftui/AGENTS.md`](app-swiftui/AGENTS.md). The root [`AGENTS.md`](AGENTS.md) stays unchanged so upstream merges stay clean. The root README keeps the original MetalSharp text under a new fork section. Shared docs, DMG, and `set-version.sh` stay unchanged. CI builds and tests only the SwiftUI launcher. A weekly workflow opens an issue when upstream `main` is ahead of this fork.

## Confirmed choices

- Visible library: **Windows Programs** only. Logs stays because launch failures and crash reports are part of running those programs.
- Keep the original page selector in code (`LibraryPage` with Steam, Ubisoft, Battle.net, Rockstar, GOG, Epic, Game Jolt, Windows Programs, Logs). The sidebar renders only enabled pages. Other store screens are not built in this pass.
- Bindings: HTTP over `~/.metalsharp/run/backend.sock`, same contract as [`app-gpui/src/backend_host.rs`](app-gpui/src/backend_host.rs) and [`app-gpui/src/unix_transport.rs`](app-gpui/src/unix_transport.rs). No FFI into the Rust UI.
- English only. System font, system colors, SF Symbols. No themes, Liquid Glass, language picker, intro video, or dock-fan artwork.
- No FEX | x86_64 control. Default build is the x86_64 backend. `METALSHARP_VARIANT=fex` still compiles a FEX backend so that launcher can be built and run separately. Neither build carries a Wine app. At start the launcher sets `METALSHARP_ACTIVE_RUNTIME` from the shared home (`config/active-runtime`, then `setup.json` `runtime_variant`, then the installed Wine app, then regular) so either backend follows the runtime the main app already installed. It does not write that choice into the home.
- Lane lists still follow `GET /status` (`variant`, `d3dmetal_available`, cache/reflex flags), matching [`app-gpui/src/variant.rs`](app-gpui/src/variant.rs).
- Shared install: production launch uses the same home as the Rust app (`~/.metalsharp`, or the drive folder in `~/Library/Application Support/MetalSharp/data-location.json`). Bottles, Windows programs, tuning, Wine runtime, and setup state are the same. Only one of the two apps runs at a time.
- Light launcher: the main MetalSharp app still does first-run setup, runtime install, Wine install, and updates. SwiftUI does not bundle Wine, does not run the setup wizard, and does not download or install updates.
- No Sparkle: the SwiftUI app does not link Sparkle.framework, does not ship `MSSparkleBridge`, and does not read a Sparkle appcast. Updates stay in the main MetalSharp app.
- SwiftUI can still add a Windows program (`.exe` / `.msi`) to a library the main app has already set up.
- Keep Windows Programs library tools: program settings, Launch Doctor, covers, bottle folder, Choose EXE, logs.

Out of this pass: Steam and other store pages, steamcmd, GOG login, Game Jolt browser, MetalVR, streaming, Discord, gamepad overlay, FEX welcome, runtime switch/download, setup wizard, runtime install, Wine bundling, Sparkle, DMG updates, post-update migration UI.

Dev identity: `MetalSharp-SwiftUI.app`, bundle id `dev.metalsharp.swiftui`. Production identity (`com.metalsharp.app`) stays on the GPUI packager.

## Architecture

```mermaid
flowchart LR
  MainApp[MetalSharp GPUI]
  SwiftUI[app-swiftui launcher]
  Home["~/.metalsharp"]
  Backend[C backend]
  Wine[Installed Wine runtime]
  MainApp -->|"setup, runtime, Wine, updates"| Home
  SwiftUI -->|"one app at a time"| Backend
  Backend --> Home
  Backend --> Wine
```

Inside the launcher:

```mermaid
flowchart TD
  AppDelegate --> AppModel
  RootView --> AppModel
  AppModel --> BackendSession
  SettingsWindows[Program Settings and Tools windows] --> ProgramSettings
  AppModel --> ProgramSettings
  BackendSession --> BackendHost
  BackendSession --> BackendClient
  AppModel --> BackendClient
  ProgramSettings --> BackendClient
  BackendClient -.->|BackendTransport| UnixSocketTransport
  BackendClient -.->|BackendTransport| FakeBackend
```

[GLOSSARY.md](GLOSSARY.md) defines the terms.

- `BackendClient`: one `async throws` method per backend operation, grouped by area. Routes, body keys, timeouts, and the `windows` provider live only here. Replies are `data ?? body`, decoded leniently into the types in `BackendModels.swift` and `SharpApp.swift`. Transport failures, non-2xx replies, `ok:false`, and undecodable bodies all throw `BackendError`. Timeouts follow GPUI (30s default, 600s for D3DMetal actions), plus 200s for `/setup/state`, which can wait 180s for a Wine refresh.
- `BackendTransport`: carries one request. `UnixSocketTransport` runs the blocking socket HTTP on a concurrent queue. `FakeBackend` in the test target records requests and returns canned replies.
- `BackendSession`: the one owner of the backend, with `start()`, `restart()`, `quit()`, and a published phase. When ready it hands out a `ReadyBackend` (client, home, resources, `Variant`). Production checks the drive and `setup.json` before starting the backend. Validation starts the backend on a fresh home first. A failed `/setup/state` and Setup required after startup both stop the backend.
- `AppDelegate` owns `AppModel`, starts the session at launch, and quits it when the app terminates. The app has a single main window, and closing it quits the app.
- `AppModel`: library, launch, and logs. It loads and polls while the session is ready. A failed background refresh keeps the current state, and a poll is skipped while the previous one runs.
- `ProgramSettings`: the settings of one program, shared by the Program Settings and Tools windows.
- `BackendHost`: start `app/src-c/build/metalsharp-backend` in development, or the backend copied into the SwiftUI bundle. Wait for `GET /status`, stop it on quit, never adopt a foreign listener. Production launch replaces a stale `metalsharp-backend` on the shared socket, same as the Rust app. `--connected-validation` uses an isolated home and `X-MetalSharp-Client-Token`.
- Wine is not inside the SwiftUI bundle. Launches use the runtime the main app already installed under the shared home.
- `Variant`: an immutable value built from the `/status` flags, which maps saved lane ids. `AppModel` copies it into `Variant.shared` for older readers. Windows-program lanes are D3DMetal, Mullion, VKD3D / DXVK, OpenGL. MetalVR stays off this list, as in [`app-gpui/src/sharp_live.rs`](app-gpui/src/sharp_live.rs).
- Host actions that are not HTTP: `NSOpenPanel`, Finder `open`, clipboard, Wine process shutdown on quit, process-manager helper.

Layout, all new files under `app-swiftui/`:

- `PLAN.md`: this plan, including the implementation references
- `AGENTS.md`: agent guide for work inside `app-swiftui/`. Keep it short. Point to `PLAN.md` for screens and backend contracts. State the light-launcher limits: shared `~/.metalsharp`, one app at a time, no setup, no Wine bundle, no Sparkle, no edits outside `app-swiftui/` except the root README fork section. Write it with the writing-for-agents rules: steps and completion criteria, one home per fact, pointers instead of copied GPUI source.
- `Package.swift` or an Xcode project targeting macOS 14
- `GLOSSARY.md`: the launcher's terms
- `Sources/MetalSharpKit/` app, models, backend, views, with a thin `Sources/MetalSharp/` entry point
- `Tests/MetalSharpTests/` tests that run without the C backend
- `README.md` with build, run, and package commands
- `.gitignore` for `.build/` and `target/`
- `scripts/repack-assets.sh` copies the SwiftUI icon from [`app-swiftui/assets/`](app-swiftui/assets/) and needed files from [`app-gpui/assets/`](app-gpui/assets/) on demand: `metalsharp-logo.png`, `icon-windows.svg` if a store glyph is wanted
- `scripts/package-app.sh` builds the C backend and the SwiftUI binary, compiles icons with `actool`, and copies only what the launcher needs: backend, process-manager helper, rules, licenses. It does not copy a Wine app, Sparkle, or the updater. Nested Wine apps are never part of this bundle. The script does not call or patch [`app-gpui/package-app.sh`](app-gpui/package-app.sh).

## Implementation references

Read these before writing a screen. Do not edit them. Reimplement the needed host logic in Swift.

### Backend transport and host

- Socket and home: [`app-gpui/src/backend_host.rs`](app-gpui/src/backend_host.rs) `HostConfig::from_environment` (lines 20-67), `backend_socket` (70-72), `check_socket_path` (75-80), `validate_home` (345-371).
- Start/stop: `BackendHost::start` (134-254), `terminate_stale_production_backend` (115-132), readiness requires `ok`, matching child `pid`, and matching `metalsharp_home`.
- Child env: `METALSHARP_HOME`, `METALSHARP_BUNDLE_DIR`, `PATH` starting with `resources/tools`, optional `METALSHARP_ZSTD_PATH` and the other tool paths (181-216).
- HTTP: [`app-gpui/src/unix_transport.rs`](app-gpui/src/unix_transport.rs) (`BASE_URL` is `http://localhost`, Unix connector only). Request rules and unwrap: [`app-gpui/src/live.rs`](app-gpui/src/live.rs) `Live::request` (116-175), `get_bytes` (178-201), `unwrap_data` (205-209), `is_ok` (212-214), `error_text` (216-222). POST body defaults to `{}`. Query strings are allowed (`/game-tuning?provider=&id=`, `/logs/stream?after=`, `/sharp-library/cover?id=`).
- Timeouts: `DEFAULT_TIMEOUT` 30s in [`app-gpui/src/live.rs`](app-gpui/src/live.rs). Use 600s only if a launch call needs it; Sharp launch currently uses the default.
- CLI: [`app-gpui/src/main.rs`](app-gpui/src/main.rs) 217-243. SwiftUI needs no args, `--connected-validation`, and ignore `-psn*` / `-NS*` / `-Apple*`. No `--preview`.
- Validation env: `METALSHARP_GPUI_HOME` (or reuse a SwiftUI-specific name only inside `app-swiftui/`), `METALSHARP_GPUI_BACKEND`.
- Quit: [`app-gpui/src/live.rs`](app-gpui/src/live.rs) `Live::quit` (77-80) then [`app-gpui/src/wine_shutdown.rs`](app-gpui/src/wine_shutdown.rs) `WineRoots` (16-38). Match Wine by executable path under the data home `runtime/`.
- Status flags: [`app-gpui/src/variant.rs`](app-gpui/src/variant.rs) `set_from_reply` (99-113). Backend writes them in [`app/src-c/runtime/wine_runtime.c`](app/src-c/runtime/wine_runtime.c) around 1999-2008 and 2474.

### Data home and setup gate

- Location enum and detection: [`app-gpui/src/data_location.rs`](app-gpui/src/data_location.rs) `Location` (40-49), `location()` (60-81), drive name (84-94). Record file: `~/Library/Application Support/MetalSharp/data-location.json` (181-186).
- SwiftUI reads the existing home. It does not call `use_drive` or create a first-launch data folder.
- First launch: [`app-gpui/src/ui_live.rs`](app-gpui/src/ui_live.rs) `is_first_launch` (5546-5552) reads `<home>/setup.json` `completed`.
- After backend start: `GET /setup/state` (775-805). Fields used: `deviceName`, `runtimeMigrationRequired`, and `completed` from setup.json / [`app/src-c/runtime/backend.c`](app/src-c/runtime/backend.c) 564-569.
- If first launch or `runtimeMigrationRequired`, show Setup required. Do not call `POST /setup/install-all` or `POST /setup/save`.
- Open main app: `/usr/bin/open -a /Applications/MetalSharp.app`, same pattern as [`app-gpui/src/host_actions.rs`](app-gpui/src/host_actions.rs) `open_folder` / `open_file` (181-198).

### Windows Programs library

- Page enum to copy: [`app-gpui/src/library_model.rs`](app-gpui/src/library_model.rs) `LibraryPage` (407-420), `LAUNCHERS` (424-433), labels (435-455), `storage_id` (469-479). Enable only `WindowsPrograms` and `Logs`.
- List: [`app-gpui/src/sharp_live.rs`](app-gpui/src/sharp_live.rs) `load_apps` (265-285), `GET /sharp-library` → `apps[]`.
- App JSON written by [`app/src-c/runtime/sharp.c`](app/src-c/runtime/sharp.c) `app_json_from` (206-257): `id`, `name`, `exe_path`, `install_dir`, `cover`, `cover_position_x`, `cover_position_y`, `engine`, `launch_args`, `user_launch_args`, `bottle_id`, `installed_at`, `size_bytes`, optional `adopted_from`. Preferences also appear as `window_mode`, `game_resolution`, `controller_input` ([`app-gpui/src/sharp_deck.rs`](app-gpui/src/sharp_deck.rs) 133-145).
- Cover bytes: `GET /sharp-library/cover?id=` with form-urlencoded id ([`app-gpui/src/sharp_live.rs`](app-gpui/src/sharp_live.rs) 319-325). Use `get_bytes`, not JSON.
- Running map: `GET /sharp-library/running` → `running[]` of `{id, pid}` (388-424). Poll while the library is visible.
- Installer filter: [`app-gpui/src/sharp_deck.rs`](app-gpui/src/sharp_deck.rs) `installer_like` (89-92). Deck hides non-adopted installers (106-109). The SwiftUI grid may show them labeled Installer.
- Play-list mapping: `deck_games` (100-147).
- Lane list: [`app-gpui/src/sharp_live.rs`](app-gpui/src/sharp_live.rs) `engine_options` (14-26), `app_engine_options` (46-51), `app_engine` (56-58), `engine_lane` (30-39). Saved `auto` displays as OpenGL (`wine_bare`).
- Lane id maps: [`app-gpui/src/variant.rs`](app-gpui/src/variant.rs) `X86_64_PIPELINE_OPTIONS` (136-144), `x86_64_pipeline` (149-158), `fex_pipeline_options` (177-183), `fex_pipeline` (202-214). Drop `metalvr` for Windows programs.

### Add, play, stop, remove

- Add: [`app-gpui/src/sharp_live.rs`](app-gpui/src/sharp_live.rs) `install_exe` (427-472). Picker extensions `exe`, `msi`. `POST /sharp-library/install` `{"srcPath":"..."}`. Success is `app`, or `installing: true` plus `message`. If the returned exe is `installer_like`, GPUI launches it immediately (447-450).
- Play: `launch_app` (475-541). First try `launch_app_d3dmetal` in [`app-gpui/src/sharp_tools.rs`](app-gpui/src/sharp_tools.rs) (287-311). Otherwise `POST /sharp-library/launch` `{"id","engine"}`. Success has `pid`. Optional `warnings[]` and `installing_webview2`.
- D3DMetal bottle path: `GET /bottles` → `bottles[]` with `id`, `health`, `runtime_profile`, `steam_app_id`, `game_install_path` ([`app-gpui/src/sharp_tools.rs`](app-gpui/src/sharp_tools.rs) 31-38, 136-154). Status `POST /d3dmetal/bottles/status` `{"appid","bottleId"}` (192-207). Actions: `play_d3dmetal`, `seed_prefix`, `repair_gptk_payload` map to `/d3dmetal/bottles/play`, `/seed-prefix`, `/repair-gptk-payload` (72-78). On FEX with native D3DMetal, skip this branch (289-292).
- Stop: `POST /sharp-library/stop` `{"id"}` (543-566).
- Remove: `POST /sharp-library/uninstall` `{"id"}` (613-631).
- Force quit: `POST /games/force-quit` ([`app-gpui/src/ui_live.rs`](app-gpui/src/ui_live.rs) 1285). Hotkey `Cmd+Option+Q` in [`app-gpui/src/hotkeys.rs`](app-gpui/src/hotkeys.rs).

### Program tools

- Rename: `POST /sharp-library/rename` `{"id","name"}` ([`app-gpui/src/sharp_tools.rs`](app-gpui/src/sharp_tools.rs) 869-871).
- Cover: `POST /sharp-library/set-cover` `{"id","coverPath"}` ([`app-gpui/src/sharp_live.rs`](app-gpui/src/sharp_live.rs) 584-589). Framing: `POST /sharp-library/set-cover-position` `{"id","x","y"}` ([`app-gpui/src/sharp_tools.rs`](app-gpui/src/sharp_tools.rs) 1015-1020). Default axis 50 ([`app-gpui/src/sharp_tools_view.rs`](app-gpui/src/sharp_tools_view.rs) `cover_axis`).
- Lane: `POST /sharp-library/set-engine` `{"id","engine"}` (672-673).
- Choose EXE: `POST /sharp-library/save-executable` `{"id","executablePath"}` ([`app-gpui/src/library_model.rs`](app-gpui/src/library_model.rs) 229-233).
- Launch args: read from `user_launch_args` and written only with `POST /sharp-library/set-launch-args` `{"id","args"}` ([`app-gpui/src/sharp_deck.rs`](app-gpui/src/sharp_deck.rs) 360-361). Quotes keep spaces in an argument ([`app-gpui/src/library_model.rs`](app-gpui/src/library_model.rs) `parse_launch_args`, `format_launch_args`).
- Preferences: `POST /sharp-library/set-preferences` `{"id", request_key: value}` ([`app-gpui/src/sharp_deck.rs`](app-gpui/src/sharp_deck.rs) 401-402). Keys: `windowMode` (`default`, `windowed`, `fullscreen`), `gameResolution`, `controllerInput` (`off`, `x`, `d`). `null` follows the shared choice.
- Doctor: `POST /sharp-library/doctor` `{"id","engine"}` → `report` ([`app-gpui/src/sharp_tools.rs`](app-gpui/src/sharp_tools.rs) 474-510). Action labels (41-56). `runtime_assets` / `dll_sources` mean Setup required in SwiftUI, not `POST /setup/install-all`.
- Per-app logs: same file `load_recent_diagnostics` (514-533) filters `GET /logs` and `GET /logs/crash-reports` by name, exe, install dir.
- Bottle folder: resolve `bottle_id` against `GET /bottles`, then open `<home>/bottles/<id>` with `/usr/bin/open`.

### Program settings

- `ProgramSettings` is created by `AppModel.openSettings(for:)` and stays on that program until Settings is opened for another. It goes away when the program is removed or the session leaves ready.
- Loading reads tuning, `/config`, MetalFX, frame rate, caches, and pack status together. Only a failed tuning load blocks the controls.
- Views call `apply(_:)` with a `SettingsChange`. Changes show at once, save one at a time in order, and roll back when rejected. Environment edits are computed from the latest saved value.
- Tuning key for Windows programs: provider `windows`, id = sharp app id ([`app-gpui/src/library_model.rs`](app-gpui/src/library_model.rs) `tuning_key` 256-271).
- Load: `GET /game-tuning?provider=windows&id=` ([`app-gpui/src/ui_live.rs`](app-gpui/src/ui_live.rs) 2523-2545). Model `GameTuning` (216-238) and `from_response` (243+).
- Save: `POST /game-tuning` body starts with `{"provider","id"}` plus changed fields (2567-2606). The reply is the whole saved tuning. Fields: `env`, `dllOverrides`, `windowsVersion`, `cpuCores`, `lowPriority`, `retina`, `aspectRatio`, `openglRenderer`, `vulkanRenderer`, `eac`.
- Global graphics: `GET/POST /config` keys `msync`, `metalHud`, `metalHudElements`, `rayTracing`, `windowMode`, `gameResolution`, `x87Acceleration`, `controllerInput` (2410-2455). `GET/POST /framerate` `{"pipeline":"dxmt","fps"}` with 0, 30, or 60, offered to Windows programs on Mullion only. `GET /metalfx/state`, `POST /metalfx/toggle` `{"enabled","factor"}` ([`app-gpui/src/process_manager.rs`](app-gpui/src/process_manager.rs) 239, 282).
- Mullion env switches: [`app-gpui/src/mullion_switches.rs`](app-gpui/src/mullion_switches.rs) `SWITCHES` (18-51) and `DISPLAY_LOG` (56+). Persist by rewriting `env` through `POST /game-tuning`.
- Wine tools: [`app-gpui/src/ui_game_settings.rs`](app-gpui/src/ui_game_settings.rs) `WINE_TOOLS` (28-36), `POST /game-tuning/tool` `{"provider","id","tool"}` or `tool:"run"` plus `path` (220-241).
- Tabs: `game_settings_tabs` (298-330). Windows programs use Graphics, Runtime, Advanced, Presentation, Storage, Uninstall. No Headset.
- Resolutions: `RESOLUTIONS` (19-24).
- Caches: `POST /cache/game-size` and `POST /cache/game-clear` with [`library_model.rs`](app-gpui/src/library_model.rs) `cache_request` (275-291): `appid: 0`, `gameDir`, `executable`.
- Pack app: `packed_app_ref` is `("windows", id)` (308). `POST /pack-app/status|create|remove` ([`app-gpui/src/ui_live.rs`](app-gpui/src/ui_live.rs) 3412-3485). Create body includes `kind`, `id`, `name`, `executablePath`.
- Mod loader scan: [`app-gpui/src/mod_loader.rs`](app-gpui/src/mod_loader.rs) `BY_MARKER` (19+). Save resulting DLL overrides through `/game-tuning`.
- Problem report: [`app-gpui/src/problem_report.rs`](app-gpui/src/problem_report.rs). Zip locally; upload nothing. Redact with the same idea as `diagnostics::redact_line`.

### Logs, Settings, process manager

- Logs page: [`app-gpui/src/logs_preview.rs`](app-gpui/src/logs_preview.rs) `GET /logs/stream?after=` → `lines`, `total` (127-153); `GET /logs/crash-reports` → `reports[]` with `name`, `pipeline`, `source`, `timestamp`, `size_bytes`, `file` (156-197); `GET /logs` → `logs[]` with `name`, `lines` (200-228). Poll every 2s while visible.
- Settings caches: `GET /cache/size` → `lanes`, `POST /cache/clear` ([`app-gpui/src/settings_preview.rs`](app-gpui/src/settings_preview.rs) 552, 1343). Force kill: `POST /processes/force-kill` (1081).
- Process manager: [`app-gpui/src/process_manager.rs`](app-gpui/src/process_manager.rs). Helper name `metalsharp-process-manager-helper` (16). Search paths (377-394): bundle `Resources/scripts/tools/native/`, then `app/native/`. Sample about every 1.5s. Window about 720×540. `Cmd+P`.
- Hidden programs: GPUI keeps hide keys in `gpui-ui-state.json` ([`app-gpui/src/ui_live.rs`](app-gpui/src/ui_live.rs) 510-511). SwiftUI writes its own file, for example `<home>/swiftui-ui-state.json`, and does not rewrite the GPUI file.

### Packaging inputs, read-only

- Version: [`CMakeLists.txt`](CMakeLists.txt) `project(metalsharp VERSION ...)`.
- Backend build: [`app/src-c/Makefile`](app/src-c/Makefile) `VARIANT=regular|fex`. FEX needs its own `BUILD_DIR`.
- Icon source: [`app-swiftui/assets/metalsharp-swiftui.icon/`](app-swiftui/assets/metalsharp-swiftui.icon/). The original [`app-gpui/assets/metalsharp-liquid-glass.icon/`](app-gpui/assets/metalsharp-liquid-glass.icon/) stays unchanged. Logo: [`app-gpui/assets/metalsharp-logo.png`](app-gpui/assets/metalsharp-logo.png).
- Helper build output already in tree or produced by [`scripts/tools/native/build-helper.sh`](scripts/tools/native/build-helper.sh): [`app/native/metalsharp-process-manager-helper`](app/native/metalsharp-process-manager-helper).
- Rules: [`configs/mtsp-rules.toml`](configs/mtsp-rules.toml), [`configs/mtsp-rules-fex.toml`](configs/mtsp-rules-fex.toml).
- GPUI bundle layout to copy only the launcher subset from: [`app-gpui/package-local-preview.sh`](app-gpui/package-local-preview.sh). Do not copy Wine apps, Sparkle, or `app/updater`.
- actool usage lives in that same packaging script; invoke `actool` from the SwiftUI script.

## UX flows and screens

Default window: `NavigationSplitView`, unified toolbar, system appearance. Minimum about 720×640.

### Flow: launch

Implement from: `data_location::location`, `ui_live::is_first_launch`, `GET /setup/state`, `BackendHost::start`.

1. Resolve the shared data home. If a remembered drive is missing, ask to connect it. Do not offer a first-time “where should data live” setup; that belongs to the main app.
2. If the home has no completed MetalSharp setup, show Setup required and stop.
3. Start backend. Show Starting, or Backend unavailable with Retry.
4. If `GET /setup/state` fails, stop the backend and show Backend unavailable with Retry. If it says setup is incomplete or `runtimeMigrationRequired`, stop the backend and show Setup required.
5. Otherwise open Windows Programs.

**Drive missing**

```
┌─────────────────────────────────────────┐
│              MetalSharp                 │
│                                         │
│   Connect {drive}                       │
│   MetalSharp data is on that drive.     │
│                                         │
│              [ Try Again ]              │
└─────────────────────────────────────────┘
```

**Setup required**

```
┌─────────────────────────────────────────┐
│              MetalSharp                 │
│                                         │
│   Finish setup in MetalSharp            │
│   This launcher uses the Wine runtime   │
│   and library the main app installs.    │
│                                         │
│   [ Open MetalSharp ]    [ Try Again ]  │
└─────────────────────────────────────────┘
```

Open MetalSharp launches `/Applications/MetalSharp.app` if it is present. The SwiftUI app does not install the runtime itself.

**Starting / backend error**

```
┌─────────────────────────────────────────┐
│                                         │
│         Starting MetalSharp…            │
│                                         │
└─────────────────────────────────────────┘

┌─────────────────────────────────────────┐
│   MetalSharp backend unavailable        │
│   {error}                               │
│              [ Retry ]                  │
└─────────────────────────────────────────┘
```

### Flow: Windows Programs library

Implement from: `LibraryPage`, `sharp_live::load_apps`, `refresh_sharp_running`, `sharp_deck::installer_like`, `app_engine_options`.

Sidebar is the original selector, filtered to enabled pages. Home is a searchable grid. Selecting a program fills the detail pane. Installers whose exe looks like `setup` / `.msi` stay in the grid and are labeled Installer, matching `installer_like` in [`app-gpui/src/sharp_deck.rs`](app-gpui/src/sharp_deck.rs).

Data: `GET /sharp-library`, covers `GET /sharp-library/cover?id=`, running `GET /sharp-library/running`.

**Empty library**

```
┌──────────────┬──────────────────────────────────────┐
│ MetalSharp   │  Windows Programs     [Add…]      ⚙  │
│              │  Search                               │
│ ▸ Programs   │                                      │
│   Logs       │     No Windows programs yet          │
│              │     Add a .exe or .msi to this       │
│              │     library.                         │
│              │                                      │
│              │     [ Add Windows Program ]          │
└──────────────┴──────────────────────────────────────┘
```

**Library with a selection**

```
┌──────────────┬────────────────────────────┬─────────┐
│ MetalSharp   │ Windows Programs [Add…]    │ Detail  │
│              │ Search                     │         │
│ ▸ Programs   │ ┌────┐ ┌────┐ ┌────┐      │ Cover   │
│   Logs       │ │Art │ │Art │ │Art │      │ Name    │
│              │ │App │ │App │ │Run │      │ Lane ▾  │
│              │ └────┘ └────┘ └────┘      │ [Play]  │
│              │                            │ [Stop]  │
│              │                            │ Settings│
│              │                            │ Tools   │
└──────────────┴────────────────────────────┴─────────┘
```

Toolbar: Add Windows Program, search, Settings (`Cmd+,`). No runtime toggle, no theme menu, no update chip.

Play: `POST /sharp-library/launch`. If the lane is D3DMetal, follow the current bottle path (`POST /d3dmetal/bottles/status`, then seed/repair/play as the status actions require). Stop: `POST /sharp-library/stop`. Success shows a short banner with the program name. `Cmd+Option+Q` calls `POST /games/force-quit`.

### Flow: add a program

Implement from: `sharp_live::install_exe`. This adds a program to an already set-up library. It is not first-run or Wine installation.

`NSOpenPanel` for `.exe` / `.msi`, then `POST /sharp-library/install` with `srcPath`. Refresh the library when it returns.

```
┌─────────────────────────────────────────┐
│  Add Windows Program                    │
│                                         │
│  Choose an installer or program.        │
│  It runs in the Wine runtime already    │
│  installed by MetalSharp.               │
│                                         │
│  [ Choose File… ]                       │
│                                         │
│  Adding Setup.exe…                      │
│  ████████░░░░                           │
│                                         │
│              [ Cancel ]                 │
└─────────────────────────────────────────┘
```

### Flow: program tools

Implement from: `sharp_tools.rs` rename/cover/doctor/bottles, `sharp_live::set_app_cover`, `library_model` save-executable.

Opened from the Program Settings window, on the same `ProgramSettings`, matching [`app-gpui/src/sharp_tools.rs`](app-gpui/src/sharp_tools.rs):

- Rename: `POST /sharp-library/rename`
- Cover: `POST /sharp-library/set-cover`, framing `POST /sharp-library/set-cover-position` when the drag ends
- Lane: `POST /sharp-library/set-engine`
- Launch Doctor: `POST /sharp-library/doctor`. If a check asks to install the runtime, show Setup required instead of calling `POST /setup/install-all`
- Logs and crash reports for that program
- Open bottle folder
- Choose EXE: `POST /sharp-library/save-executable`
- Bottle health from `GET /bottles`

```
┌─────────────────────────────────────────┐
│  Celeste                            ✕   │
│  [cover]  Rename                        │
│                                         │
│  Graphics backend   [ Mullion (DXMT) ▾] │
│  Bottle             Ready               │
│                                         │
│  [ Launch Doctor ]                      │
│  [ Logs and crash reports ]             │
│  [ Open Bottle Folder ]                 │
│  [ Choose EXE… ]                        │
│  [ Set Cover… ]                         │
│                                         │
│  [ Remove from Library… ]               │
└─────────────────────────────────────────┘
```

Remove asks for confirmation in the same window, then `POST /sharp-library/uninstall`. Both windows close once the program is gone.

### Flow: program settings

Implement from: `ui_game_settings.rs` tabs and `WINE_TOOLS`, `ui_live::load_game_settings` / `save_game_tuning`, `mullion_switches.rs`, `library_model::tuning_key`.

Window with a source list, same groups as [`app-gpui/src/ui_game_settings.rs`](app-gpui/src/ui_game_settings.rs), minus Headset and Steam-only rows. It stays on the program it was opened for while the library selection changes. Controls are disabled until tuning loads, and a failed load offers Retry. Typed text is kept until saved, even when another setting saves. Errors and confirmations show in the window. Saves go to `GET/POST /game-tuning`, `POST /sharp-library/set-preferences`, `POST /sharp-library/set-launch-args`, `/config`, `/metalfx/*`, `/framerate`, `/cache/game-*`, `/pack-app/*`.

FEX-only rows (CrossArchitecture, EAC/Linux engine, MoltenVK ray tracing) appear only when `/status` says that runtime has them.

```
┌────────────┬────────────────────────────────────┐
│ Graphics   │  Graphics                          │
│ Runtime    │  msync                      [on]   │
│ Advanced   │  MetalFX                    [off]  │
│ Display    │  Metal HUD                  [off]  │
│ Storage    │  Renderer            [ Mullion ▾]  │
│ Remove     │  Mullion memory saver       [off]  │
│            │                                    │
│            │                         [ Done ]   │
└────────────┴────────────────────────────────────┘
```

- Graphics: sync, MetalFX, HUD, lane, Mullion switches, OpenGL/Vulkan renderer, RTX Remix, D3DMetal cache when available
- Runtime: launch executable, controller input (Shared, Off, Xbox, DirectInput), Report a problem
- Advanced: launch args, Wine tools (`POST /game-tuning/tool`), DLL overrides, Windows version, CPU cores, low priority, environment, mod-loader scan of the install folder
- Display: name, window mode (Shared, Default, Windowed, Fullscreen), resolution with a Shared choice, FPS limit on Mullion (Off, 30, 60), Retina, aspect, hide, pack as `.app`
- Storage: per-lane cache size and Remove
- Remove: Remove from Library

### Flow: logs

Implement from: `logs_preview.rs` poll and parsers.

`GET /logs`, poll `GET /logs/stream`, `GET /logs/crash-reports`.

```
┌──────────────┬──────────────────────────────────────┐
│   Programs   │  Logs                                │
│ ▸ Logs       │  Live | Crash Reports | Log Files    │
│              │                                      │
│              │  12:01  launch  Celeste  dxmt        │
│              │  12:01  wine    …                    │
│              │                                      │
│              │  [ Open Logs Folder ] [ Copy ]       │
└──────────────┴──────────────────────────────────────┘
```

### Flow: Settings

Implement from: `settings_preview.rs` cache and force-kill calls only. Skip its Updates, Steam, and setup rows.

Standard macOS Settings window. No Updates pane.

```
┌────────────┬────────────────────────────────────┐
│ General    │  Show hidden programs       [off]  │
│ Storage    │  Open data folder                  │
│ Advanced   │  Backend connected                 │
└────────────┴────────────────────────────────────┘
```

- General: show hidden programs
- Storage: open data and logs folders, clear lane caches (`GET /cache/size`, `POST /cache/clear`)
- Advanced: backend status and restart, force kill

Dropped from Settings: setup, device-name first run, data-location move, updates, uninstall MetalSharp, language, library layout, Liquid Glass, Steam, Discord, FEX switch.

### Flow: process manager

Implement from: `process_manager.rs` helper lookup and `/metalfx/*`.

`Cmd+P` opens a small window: FPS, memory, process list, Force Quit. Same helper as today: `metalsharp-process-manager-helper`.

```
┌─────────────────────────────────────────┐
│  Process Manager                        │
│  FPS 60    GPU 1.2 GB    RAM 8.1 GB     │
│                                         │
│  Celeste.exe          12%               │
│  wineserver            1%               │
│                                         │
│              [ Force Quit Programs ]    │
└─────────────────────────────────────────┘
```

### Menu bar

About, Settings…, Hide, Quit. Quit, or closing the main window, stops Wine programs and the backend this app started.

## Implementation order

1. Write [`app-swiftui/PLAN.md`](app-swiftui/PLAN.md) and [`app-swiftui/AGENTS.md`](app-swiftui/AGENTS.md). Prepend the fork section to [`README.md`](README.md) and leave the original README body unchanged. Then add the app shell, backend host/client, `--connected-validation`, boot/error screens. Follow `backend_host.rs`, `unix_transport.rs`, `live.rs`.
2. Shared data-home lookup, drive-missing screen, Setup required gate.
3. Windows Programs library, add program, play/stop, detail, tools.
4. Program settings sheet and lane mapping, including FEX flags from `/status`.
5. Logs, reduced Settings, process manager, quit/force-quit.
6. Asset repack and light package script for regular and `METALSHARP_VARIANT=fex`, with no Wine bundle.
7. Validate against a home the main app has already set up: add a program, launch/stop, settings save, logs. Confirm a fresh home shows Setup required. Confirm `git status` shows changes only under `app-swiftui/`. Leave `/Applications/MetalSharp.app` closed after validation unless it must be opened to prove the Setup required button.

## Later, without redesign

Turn a store back on by adding it to the enabled-page list and adding its view. The page enum, icons, and backend routes are already named after the current selector. Setup, Wine bundling, and updates stay in the main app unless you later decide to make this a full replacement.
