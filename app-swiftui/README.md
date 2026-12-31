# MetalSharp SwiftUI launcher

Light macOS launcher for Windows programs on an already set-up MetalSharp install. It talks to the C backend over `~/.metalsharp/run/backend.sock` and shares bottles, programs, and tuning with the GPUI app. Run only one of the two apps at a time.

Setup, Wine install, and updates stay in the main MetalSharp app. This launcher does not bundle Wine or Sparkle. At start it reads the runtime already in the shared home and passes that choice to the C backend.

## Requirements

- macOS 26+
- Swift 6.4 or later, from the Xcode command-line tools or full Xcode (`actool` for packaging)
- A MetalSharp home the main app has already set up (`~/.metalsharp/setup.json` with `"completed": true`)

## Build and run

From the repository root:

```bash
make -C app/src-c
cd app-swiftui
swift test
swift run MetalSharp
```

FEX backend, built separately:

```bash
make -C app/src-c VARIANT=fex BUILD_DIR="$PWD/app/src-c/build-fex"
METALSHARP_VARIANT=fex METALSHARP_SWIFTUI_BACKEND="$PWD/app/src-c/build-fex/metalsharp-backend" swift run MetalSharp
```

Isolated validation home:

```bash
METALSHARP_SWIFTUI_HOME=/tmp/metalsharp-swiftui-validation \
  swift run MetalSharp -- --connected-validation
```

## Package

```bash
./scripts/package-app.sh
open target/MetalSharp-SwiftUI.app
```

`METALSHARP_VARIANT=fex ./scripts/package-app.sh` packages the FEX backend. Either backend still follows the runtime in the shared home. The bundle is `MetalSharp-SwiftUI.app` (`dev.metalsharp.swiftui`). It carries the C backend, process-manager helper, rules, and licenses. It does not carry a Wine app, Sparkle, or the updater.

`scripts/repack-assets.sh` copies the SwiftUI icon from `app-swiftui/assets/` and the locale files from `app-gpui/assets/` into the build on demand. The original MetalSharp icon stays unchanged.

## CI

GitHub Actions runs `swift test` and `scripts/package-app.sh` on pull requests and pushes to `main`. That is the only CI for this fork.

A weekly workflow opens or updates an issue when [metalsharp/MetalSharp](https://github.com/metalsharp/MetalSharp) `main` is ahead of this fork.
