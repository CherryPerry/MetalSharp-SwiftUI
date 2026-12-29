# AGENTS.md

Guide for agents working on the SwiftUI launcher in `app-swiftui/`.

## Scope

This folder is a light Windows Programs launcher over the existing C backend. It shares `~/.metalsharp` with the GPUI app. Only one of the two apps runs at a time.

The launcher does not run setup, install Wine, bundle a Wine app, or ship Sparkle. If setup is missing, it shows Setup required and points at the main MetalSharp app. Before it starts the backend, it sets `METALSHARP_ACTIVE_RUNTIME` from the shared home: `config/active-runtime`, then `setup.json` `runtime_variant`, then the installed Wine app, then regular. It does not write that choice into the home.

Screens, backend contracts, and GPUI source pointers live in [`PLAN.md`](PLAN.md). Read that file before changing a screen.

## Isolation

Edit files under `app-swiftui/` only. Allowed changes outside this folder are the fork section at the top of the root [`README.md`](../README.md) and the GitHub workflow that builds and tests this launcher. Leave the original README body unchanged.

Read GPUI, backend, and packaging files as a spec. Reimplement the needed host logic in Swift. Copy assets, the process-manager helper, rules, and licenses at pack time with `scripts/repack-assets.sh` and `scripts/package-app.sh`.

## Work

1. Read [`PLAN.md`](PLAN.md) for the screen or contract you are changing.
2. Keep bindings as HTTP over `<home>/run/backend.sock`. Do not add Rust FFI.
3. Keep the `LibraryPage` enum. Enable only Windows Programs and Logs unless the task says otherwise.
4. After a user-visible change, build with the commands in [`README.md`](README.md).

Done when the changed screen matches `PLAN.md`, `swift test` passes, and `git status` shows no edits outside `app-swiftui/` except the root README fork section and the SwiftUI CI workflow.

## Build

```bash
make -C ../app/src-c
swift test
swift run MetalSharp
./scripts/package-app.sh
```

`--connected-validation` uses an isolated home (`METALSHARP_SWIFTUI_HOME` or `METALSHARP_GPUI_HOME`) and a client token. Leave `/Applications/MetalSharp.app` closed after validation unless the Setup required button must be proven.
