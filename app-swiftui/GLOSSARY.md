# SwiftUI launcher

The light launcher for Windows programs, running on the MetalSharp backend and the data home the main app set up.

## Language

**Backend session**:
The launcher's one connection to a backend it started, from the first setup check until the app quits.
_Avoid_: Boot, connection

**Program settings**:
Everything the user can change for one program, including its **Tuning** and **Launch preferences**, tied to that program until settings are opened for another.
_Avoid_: Game settings, selected settings

**Tuning**:
The runtime adjustments kept for one program, such as its environment, DLL overrides, Windows version, and CPU cores.
_Avoid_: Game tuning, config

**Launch preferences**:
A program's own window mode, resolution, and controller input, each of which can follow the choice shared by all Windows programs.
_Avoid_: Preferences, display settings
