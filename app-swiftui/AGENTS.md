# AGENTS.md

Guide for agents working on the SwiftUI launcher in `app-swiftui/`.

## Scope

This folder is a light Windows Programs launcher over the existing C backend. It shares the data home with the GPUI app. Run only one of the two apps at a time.

The launcher does not run setup, install Wine, bundle a Wine app, or ship Sparkle. If setup is missing, it shows Setup required and points at the main MetalSharp app.

Architecture, runtime detection, screens, backend contracts, and GPUI source pointers live in [`PLAN.md`](PLAN.md). Read that file before changing a screen. Use the terms in [`GLOSSARY.md`](GLOSSARY.md).

## Isolation

Edit files under `app-swiftui/` only. Allowed changes outside this folder are the fork section at the top of the root [`README.md`](../README.md) and this fork's GitHub workflows. Leave the original README body unchanged.

Read GPUI, backend, and packaging files as a spec. Reimplement needed host logic in Swift. Copy assets, the process-manager helper, rules, bundled CLI tools, and licenses at pack time with `scripts/repack-assets.sh` and `scripts/package-app.sh`.

## Work

1. Read [`PLAN.md`](PLAN.md) for the screen or contract you are changing.
2. Keep bindings as HTTP over `<home>/run/backend.sock`. Do not add Rust FFI.
3. Keep the `LibraryPage` enum. Enable only Windows Programs, Process Manager, and Logs unless the task says otherwise.
4. Build, test, and package with the commands in [`README.md`](README.md).
5. Leave `/Applications/MetalSharp.app` closed after validation unless the Setup required button must be proven.

Done when the changed screen matches [`PLAN.md`](PLAN.md), `swift test` passes, and `git status` shows no edits outside `app-swiftui/` except the root README fork section and this fork's GitHub workflows.
