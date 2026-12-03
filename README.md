# FireflyTornado JavaFX UI Preset

English | [简体中文](README_CN.md)

Current version: **1.2.4**.

This is a V2 `java-helper` GUI preset loaded by the Minecraft auto-update agent.
The JavaFX window runs in a separate helper JVM, preventing the Minecraft JVM
from loading `javafx.*`.

This project is based on Zack88604's
[minecraft-server-updater-for656](https://github.com/Zack88604/minecraft-server-updater-for656)
and runs through the updater's V2 helper API.

## HMCL-BF656 integration

- The separately distributed `fireflytornado-javafx-preset-<version>-shared-runtime.jar` contains the UI and declares its JavaFX requirements. Its helper can use JavaFX 21.0.4 or a later 21-series release supplied by the launcher. [HMCL-BF656](https://github.com/FireflyTornado/HMCL-BF656)
- The updater core selects and loads the preset. A server can add the lightweight archive to the existing preset catalog as `shared_runtime` alongside complete archives under `variants`. If the lightweight helper fails to start or its JavaFX requirements are unmet, the core can try the matching complete archive with its own runtime.

## Features

- Runs JavaFX in a separate helper JVM without affecting the Minecraft process.
- With the updated core, shows network waiting, retry, and verification
  feedback above the progress bars; the speed indicator always shows a numeric speed.
  Without new bytes for two seconds it shows 0 KB/s, even if no new state arrives.
  Errors retain the failed file's actual progress and show zero speed.
  New bytes restore the ordinary file counter subtitle; resume/restart details stay in the log.
- Retains progress, speed, logs, status illustrations, animations, error guidance,
  and close-confirmation UI.
- Quit confirmation, recovery choices, maintenance details and error guidance
  share owner-centred placement, adjusted at screen edges to leave a 24px margin
  within the current monitor's usable area. Dialogs may extend beyond the main
  window and retain their individual content sizes.
- The top-right × dismisses only the current dialog without selecting exit,
  retry or trusted-version launch. Dismissing quit confirmation releases its
  temporary pause so the existing update can continue.
- Failed updates offer “Use trusted version”, “Retry update”, and “Exit”.
  Retry requires an updated core supporting `requestRetryUpdate()`; it fetches a
  fresh manifest while keeping installed changes and the original rollback backups.
- Complete platform archives embed OpenJFX modules verified with SHA-256 hashes.
- Retains hover and pressed feedback on the focused default
  trusted-version button in both maintenance and ordinary recovery dialogs.
- Since version 1.2.3, the preset pairs with the updated `minecraft-server-updater-for656` core for maintenance mode. When
  all update sources report maintenance, the main window shows a short instruction
  without opening a dialog automatically. The status area's top-right “View details”
  button shows the administrator's verbatim message and opens the two-choice dialog: “Launch trusted
  version” and “Exit”. Ordinary failures retain “Get help” in that position.
  Trusted launch delegates rollback and cache verification to the core; exit
  retains installed changes without starting Minecraft, as does closing the main
  maintenance window directly. Active rounds and their
  automatic retries continue; manual retries check maintenance again.
- Maintenance uses a fixed two-line main-window instruction. The notice dialog
  fits the owner's screen and scrolls long administrator messages in full while
  keeping its illustration and both decision buttons outside the scroll area.
- Falls back to the updater's Swing UI through its V2 adapter if
  the helper fails to start or exits unexpectedly.

## Building

JDK 17 or later is required. On Windows, run:

```bat
build.bat
```

The updater API contract required by the build is stored in this project's
`provided-api/` directory. It is used only for compilation and is not included
in the preset JAR.

OpenJFX dependencies are cached in `lib/javafx/` and downloaded from Maven Central
with a timeout when missing. All twelve platform modules are checked against fixed
SHA-256 values, established by verifying the upstream OpenPGP signatures. A missing
pin or mismatched dependency stops the build. Git ignores the dependency cache
(`lib/`), build workspace (`build/`), and release output (`dist/`).

Running `build.bat` or `./build.ps1` reads the version from
`metadata/META-INF/mc-update-gui.properties` and builds the following set.

```text
fireflytornado-javafx-preset-1.2.4-win.jar
fireflytornado-javafx-preset-1.2.4-linux.jar
fireflytornado-javafx-preset-1.2.4-mac.jar
fireflytornado-javafx-preset-1.2.4-mac-aarch64.jar
fireflytornado-javafx-preset-1.2.4-shared-runtime.jar
```

For distribution, open `dist/current.json`. Its `directory` points to the active
release relative to `dist/`, and `artifacts` lists the five filenames and SHA-256
values. The index switches after the whole set has passed verification. A build
that fails before that switch leaves the previous release available. Retired
build output is cleaned up after a successful switch.

## Installation

For manual installation, choose the complete archive matching the Minecraft
JVM and copy it to the following directory under the game directory:

```text
<game-dir>/.mc-update/gui-presets/
```

Delete `<game-dir>/.mc-update/gui-selection.properties` to make the updater
display the GUI selector again on the next launch. When an external
preset is selected for the first time, the updater displays a warning about
the risks of running external code.

## Platform and Runtime

| OS | JVM architecture | OpenJFX classifier / filename suffix |
|----|------------------|--------------------------------------|
| Windows | x64 (`amd64` / `x86_64`) | `win` |
| Linux | x64 (`amd64` / `x86_64`) | `linux` |
| macOS | x64 (`amd64` / `x86_64`) | `mac` |
| macOS | ARM64 (`aarch64` / `arm64`) | `mac-aarch64` |

- JavaFX is pinned to version 21.0.4, and the helper requires Java 17 or later.
- Each complete archive embeds its platform's `javafx-base`, `javafx-graphics`, and `javafx-controls`. The shared-runtime archive uses BF656's JavaFX 21 modules and requires version 21.0.4 or later in that series.
- The updater API is a provided dependency and is not duplicated in the preset.
- The project supplies complete archives for the platforms listed above. Linux ARM64,
  native Windows ARM64, and 32-bit runtimes are outside that set.
- One build machine can package all targets. Test the helper on each target OS and
  JVM architecture with the required JavaFX system dependencies.
- Each complete archive declares `target-os` and `target-arch` for validation by
  the updater core and server.

## Server distribution

An updater supporting `/api/v3/gui-preset` can select a server-published archive
for the client JVM. In `generation.gui_preset.variants`, configure the platforms
you intend to publish. A Windows-only release is valid. Set
`server-gui=recommended` or `server-gui=required` in the client's
`mc-update.properties` to enable server presets. When the updater attempts to
load a server preset and finds no compatible archive, it can fall back to Swing.
Keep the optional `file` field to offer a single archive to older clients.

## License and Attribution

This project's code and content derived from the upstream project are released
under the MIT License. See [LICENSE](LICENSE) and [NOTICE](NOTICE). Upstream
copyright notices are retained in both the source code and build artifacts.

Complete platform archives embed OpenJFX binaries. OpenJFX is licensed under GPLv2
with the Classpath Exception; the relevant license texts are packaged under
`META-INF/licenses/openjfx/`. See
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for dependency and source URLs
and trademark notices.
