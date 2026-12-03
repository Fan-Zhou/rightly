<div align="center">

# Rightly

A lightweight, native macOS utility to customize and extend the Finder context menu.

[Download](https://github.com/Fan-Zhou/rightly/releases) · [Architecture](#architecture) · [Build from Source](#development) · [简体中文](README.zh-CN.md)

</div>

<br />

<p align="center">
  <img src="docs/assets/finder-demo.svg" alt="Rightly context-aware Finder menu" width="100%" />
</p>

## Why Rightly

Most Finder menu utilities stay resident in your menu bar (holding 25–50 MB of memory) or cold-launch a GUI app on every action. Rightly is built around a strict zero-overhead budget:

| Metric | Rightly | Why |
| :--- | :--- | :--- |
| **Idle memory** | **0 MB** | Host App quits when closed; Action Helper exits after 30 s idle. No menu-bar icon. |
| **Menu render** | **< 1 ms** | `FinderSync` reads an in-memory snapshot (`FinderMenuSnapshot`) — zero disk I/O, zero IPC. |
| **Action cold start** | **~10–30 ms** | On-demand XPC Mach Service (`SMAppService.agent`), vs. 150–400 ms GUI URL-scheme launches. |
| **Clipboard actions** | **0 IPC** | Copy Path and Copy Filename run directly inside the Finder Extension. |
| **Universal DMG** | **< 10 MB** | Pure Swift / SwiftUI / AppKit (`arm64` + `x86_64`), single external dependency ([Sparkle](https://sparkle-project.org/)). |

## Architecture

Rightly splits runtime duties across three minimal components connected by a read/write-split IPC design ([ADR-0001](docs/adr/0001-lightweight-process-and-ipc-architecture.md)):

<p align="center">
  <img src="docs/assets/architecture.svg" alt="Rightly three-process architecture" width="100%" />
</p>

1. **Host App (`Rightly.app`)** — Non-resident SwiftUI workbench for editing your Menu Layout, File Templates, and diagnostics. Quits immediately when you close the window.
2. **Finder Extension (`FinderSync`)** — Sandboxed extension that reloads configuration via App Group + Darwin Notification, builds menus strictly in memory, and handles clipboard actions with zero IPC.
3. **Action Helper (`SMAppService.agent`)** — Non-sandboxed, on-demand helper (no `RunAtLoad`). Verifies caller code signing (`SecCode` Team ID + Bundle ID), executes file/app/script actions, and exits back to 0 MB after 30 seconds of inactivity.

## Features

- **Context-Aware Menus (`Selection Context`)** — Show or hide any Menu Item or Menu Group by target (`background`, `file`, `folder`), selection count (`any`, `single`, `multiple`), and file extension. Automatically classifies macOS packages (`.app`, `.xcodeproj`, etc.) as files rather than folders.
- **Built-in Actions**
  - **New File** — Create files from reusable File Templates using atomic `fcopyfile` + `renamex_np(RENAME_EXCL)` with automatic collision numbering, then reveal and select the created file in Finder.
  - **Open in Terminal** — Auto-discovers Ghostty, cmux, Warp, and Terminal.app (or any custom terminal).
  - **Open with App / Editor** — Auto-discovers OpenIDEA, VS Code, Sublime Text, Xcode, IntelliJ IDEA, WebStorm, PyCharm, and GoLand (or any `.app`).
  - **Copy Path / Copy Filename** — Plain or shell-escaped paths, multi-selection joined by newline, executed with zero IPC.
- **Custom Actions (Shell & AppleScript)** — Run any interpreter (`/bin/zsh`, `/bin/bash`, `python3`, `/usr/bin/osascript`) in an isolated process group with configurable timeout, built-in test runner, and three output modes (`silent`, `notify`, `clipboard`).
- **Full Volume Coverage** — Works across local drives, iCloud Drive, `CloudStorage` providers, dynamically mounted external drives, and optional network volumes.
- **Native Polish** — Nested Menu Groups, separators, SF Symbols & native app icons, JSON import/export with schema versioning and corruption recovery, Sparkle EdDSA signed updates, and English / Simplified Chinese localization.

<details>
<summary><strong>Custom Script Environment &amp; Example</strong></summary>

Every script runs with `cwd` set to the active Finder directory, selected paths passed as `"$@"`, and these environment variables:

| Variable | Value |
| :--- | :--- |
| `RIGHTLY_DIR` | Active Finder directory path |
| `RIGHTLY_FIRST_PATH` | First selected item path (empty on background click) |
| `RIGHTLY_PATHS` | Newline-separated list of all selected paths |
| `RIGHTLY_COUNT` | Number of selected items |

```zsh
# Example: archive selected items into the current directory
zip -rq "${RIGHTLY_DIR}/Archive.zip" "$@"
```

</details>

## Install

Requires **macOS 14.0 (Sonoma)** or later (Apple Silicon & Intel).

### Direct Download

1. Download `Rightly-<version>.dmg` from [GitHub Releases](https://github.com/Fan-Zhou/rightly/releases).
2. Drag **Rightly.app** to `/Applications` and launch it once.
3. Follow the in-app setup to enable the **Rightly** Finder Extension (System Settings → Privacy & Security → Extensions → Finder) and allow the on-demand Action Helper login item.
4. Close the window — your menu stays active with zero resident app overhead.

### Homebrew

A Cask template is included at [`Casks/rightly.rb`](Casks/rightly.rb):

```bash
brew install --cask <owner>/<tap>/rightly
brew uninstall --cask --zap rightly   # removes shared App Group config too
```

> **Permissions & Privacy:** Rightly stores all configuration locally in its App Group container, sends zero telemetry, and only requests Finder Extension + on-demand Login Item permissions.

## Development

Requires Xcode 16+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
make generate                 # Generate Rightly.xcodeproj
make test                     # Run RightlyCore unit tests
make smoke                    # Unsigned Universal Debug build
Scripts/release.sh --dry-run  # Unsigned Universal Release DMG (< 10 MB check)
```

## Docs

- [GLOSSARY.md](GLOSSARY.md) — Domain terminology
- [docs/adr/0001-lightweight-process-and-ipc-architecture.md](docs/adr/0001-lightweight-process-and-ipc-architecture.md) — Three-process & IPC architecture decision
- [docs/sparkle-updates.md](docs/sparkle-updates.md) — Signing, notarization, and Sparkle release guide
