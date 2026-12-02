# MVP Specification: Rightly — macOS Lightweight Finder Context Menu Manager

Status: ready-for-agent

## Problem Statement

macOS Finder's native right-click context menu lacks high-frequency developer and power-user actions such as creating typed files from templates, copying POSIX paths or filenames, opening the current directory in a preferred terminal, opening items in specific editors, or running personal automation scripts. Existing Finder menu utilities are often bloated with heavy menu-bar resident processes, cluttered menus that cannot be organized cleanly, opaque script parameter substitution that breaks on special filenames, or intrusive permission prompts and paywalls. Users need a pure-native, ultra-lightweight macOS utility that extends and organizes its own Finder right-click actions with millisecond menu responsiveness and near-zero idle memory overhead.

## Solution

Rightly is a pure-native Swift macOS 14+ utility (Universal Binary, non-sandboxed Developer ID + Notarized DMG, free local MVP with no account or paywall) that lets users customize, organize, and extend Finder's right-click context menu without running a persistent main process.

It separates runtime responsibilities across three minimal components:
- A non-resident **Host App** (3-column native macOS workbench) opened only when configuring the **Menu Layout**, managing **File Templates**, running onboarding/diagnostics, or checking updates—consuming 0 MB when closed.
- A sandboxed **Finder Extension** (`FIFinderSync`) that constructs Finder's context menu purely from an in-memory configuration snapshot in under 1 ms (zero disk I/O, zero IPC) and executes clipboard actions directly in-process.
- An on-demand, non-sandboxed **Action Helper** (`SMAppService.agent` LaunchAgent without `RunAtLoad`) woken over XPC only when a user clicks an action requiring filesystem, app-launch, or script execution, automatically exiting back to 0 MB when idle.

## User Stories

### Core Built-in Actions & Context Behavior

1. As a macOS Finder user, I want to create a new file from a **File Template** via Finder's right-click menu, so that I can quickly create `.txt`, `.md`, or custom template files without leaving Finder.
2. As a macOS Finder user, I want the "New File" **Built-in Action** to appear both when right-clicking empty directory space and when right-clicking a single file (creating the new file in that file's parent directory), so that I can still create files in a full Finder list view where empty space is hard to click.
3. As a macOS Finder user, I want the "New File" **Built-in Action** to be hidden by default when right-clicking a folder or multiple selected items, so that there is never ambiguity about whether the file is created inside or beside a folder.
4. As a macOS Finder user, I want newly created files that collide with an existing filename to auto-increment using macOS naming conventions (`Name 2.ext`, `Name 3.ext`), so that existing files are never overwritten.
5. As a macOS Finder user, I want a newly created file to be automatically selected in Finder after creation, so that I can immediately press Return to rename it without needing Accessibility permissions.
6. As a macOS Finder user, I want to copy the full POSIX path of the current directory or selected items with zero noticeable delay, so that I can paste paths directly into terminals or tools.
7. As a macOS Finder user, I want an optional "Shell Escape" toggle on the "Copy Path" **Built-in Action** (off by default), so that I can choose whether copied paths are escaped for shell use.
8. As a macOS Finder user, I want multi-selected paths or filenames to be joined with newlines (`\n`) when copied, so that I can batch-paste lists of paths cleanly.
9. As a macOS Finder user, I want a "Copy Filename" **Built-in Action** that copies item names including extensions and automatically hides when right-clicking empty directory space, so that I don't see irrelevant copy actions on directory backgrounds.
10. As a macOS Finder user, I want an "Open in Terminal" **Built-in Action** that opens my configured terminal at the current directory (on empty space), the selected folder (on single folder), or the parent directory (on single file), so that I can jump into a shell in one click.
11. As a macOS Finder user, I want "Open in Terminal" to hide by default when multiple items are selected, so that I don't accidentally spawn dozens of terminal windows.
12. As a macOS Finder user, I want "Open in Terminal" to support Ghostty, cmux, Warp, and Terminal.app out of the box—plus choosing any custom `.app`—without triggering intrusive Automation permission prompts whenever possible, so that my preferred terminal works seamlessly.
13. As a macOS Finder user, I want to configure one or more "Open With App" **Built-in Actions** (such as OpenIDEA, VS Code, Sublime Text, Xcode, or JetBrains IDEs) that work on empty directory space, files, folders, and multi-selections, so that I can open projects or batches of files in my chosen editor in one click.
14. As a macOS Finder user, I want multi-selected items passed in a single batch launch to the target app for "Open With App", so that the editor opens them together cleanly.
15. As a macOS Finder user, I want macOS packages (such as `.app`, `.xcodeproj`, `.pages`) to be classified as files rather than folders in **Selection Context** matching, so that folder-targeted actions do not misfire on application bundles.
16. As a macOS Finder user, I want action failures (such as attempting to create a file in a read-only directory like `/System` or a mounted DMG, or clicking an uninstalled app) to show a lightweight non-blocking macOS system notification instead of a modal alert, so that errors inform me without interrupting my workflow.

### Menu Layout, Hierarchy & Dynamic Pruning

17. As a user, I want the root of my **Menu Layout** to render directly in Finder's top-level context menu in a hybrid style mixing standalone **Actions**, **Menu Groups**, and separators, so that high-frequency actions take one click while secondary ones stay organized in submenus.
18. As a user, I want to nest **Menu Groups** up to 2 submenu levels deep (3 visual levels total), so that I can optionally group everything under a top-level menu and still organize subgroups without creating unusable deep cascading menus.
19. As a user, I want to assign SF Symbols, auto-extracted target `.app` icons (for terminal/app actions), or no icon to **Menu Items** and **Menu Groups**, so that the menu matches native macOS aesthetics.
20. As a user, I want disabled **Menu Items** and items that do not match the current **Selection Context** to be completely hidden rather than greyed out, so that Finder's right-click menu stays compact.
21. As a user, I want **Menu Groups** whose children are all hidden or disabled for the current **Selection Context** to be hidden automatically, so that I never see empty submenus.
22. As a user, I want redundant consecutive separators and leading/trailing orphan separators to be collapsed automatically after context filtering, so that the menu never looks broken.
23. As a user, I want a user-created **Menu Group** with only 1 currently visible child to remain inside its group rather than auto-unwrapping to the parent level, so that my muscle memory stays stable across different selections.
24. As a user, I want the built-in "New File" entry to adapt dynamically to the number of enabled **File Templates** (submenu when ≥ 2, direct one-click item when 1, hidden when 0), so that single-template users don't have to hover through an unnecessary submenu.
25. As a first-time user, I want a clean out-of-the-box default **Menu Layout** of 3–5 visible root entries (New File, Open in Terminal, auto-detected editors up to 3—flat if 1, grouped if 2–3—Copy Path, Copy Filename), so that the tool is immediately useful without clutter.
26. As a user, I want a gentle soft warning in the editor when I enable more than 8 root-level items (without a hard cap), so that I am nudged to keep my context menu tidy while retaining full control.
27. As a user, I want **Selection Context** rules on any **Menu Item** to support target kinds (empty directory, file, folder), selection count (any, single, multiple), and case-insensitive file extension whitelists with strict all-match semantics on multi-selection, so that mixed selections never produce partial or surprising matches.

### Custom Actions & File Templates

28. As a power user, I want to author **Custom Actions** backed by either Shell scripts (default `/bin/zsh`, configurable interpreter) or AppleScript (`osascript`), so that I can automate arbitrary workflows directly from Finder.
29. As a power user, I want **Selection Context** passed to scripts safely via working directory (`cwd`), positional arguments (`"$@"` / AppleScript `on run argv`), and `RIGHTLY_*` environment variables (`RIGHTLY_DIR`, `RIGHTLY_FIRST_PATH`, `RIGHTLY_PATHS`, `RIGHTLY_COUNT`) rather than string interpolation, so that filenames with spaces, quotes, or `$()` can never cause command injection.
30. As a power user, I want Shell **Custom Actions** to inherit common tool paths (`/opt/homebrew/bin`, `/usr/local/bin`, `~/.local/bin`, plus system `PATH`) by default with an optional per-action login-shell (`-l`) toggle, so that Homebrew CLIs work out of the box without paying `.zshrc` startup latency unless needed.
31. As a power user, I want Shell and AppleScript **Custom Actions** to have a default 30-second timeout (configurable or disableable per action) that terminates the entire process group on expiry, so that hung scripts never leak zombie processes or block **Action Helper** from exiting.
32. As a power user, I want to choose per **Custom Action** whether output is Silent (notify stderr on non-zero exit only), Notify (show stdout summary in a system notification), or Copy to Clipboard (write stdout to pasteboard), so that small utility scripts like hash calculators or link formatters integrate effortlessly.
33. As a power user, I want to test-run any **Custom Action** directly inside the **Host App** editor against a chosen test file/folder using the exact same environment as **Action Helper** and inspect exit code, duration, stdout, and stderr inline, so that I can debug scripts without switching back and forth to Finder.
34. As a user, I want **File Templates** stored as real files copied verbatim by **Action Helper**, with `.txt` and `.md` pre-installed, so that I can create both plain-text and binary office templates (`.docx`, `.xlsx`, etc.) without format limitations.
35. As a user, I want to create blank/text templates by extension, import arbitrary existing files as templates, rename/reorder/toggle them, and open the templates folder in Finder, so that managing templates is effortless.

### Host App UX, Onboarding, Performance, Storage & Distribution

36. As a user, I want the **Host App** organized as a native 3-column macOS workbench (left sidebar: Menu Layout / File Templates / General & Status; middle: **Menu Layout** tree with hover/drag actions; right: persistent Inspector for **Selection Context** and **Custom Action** editing), so that editing feels fast, native, and calm.
37. As a user, I want full keyboard navigation and accessibility in the **Host App** (VoiceOver labels on icon controls, `⌥↑`/`⌥↓` reordering, `Space` toggling, `⌘⌫` deletion, system semantic colors, high contrast, and Reduce Motion support), so that I can configure menus comfortably without relying solely on drag-and-drop.
38. As a user, I want the **Host App** and **Finder Extension** localized in Simplified Chinese and English (following macOS system language), with default built-in item titles localizing automatically until I manually rename them, so that the app feels native in both languages without overwriting my custom labels.
39. As a performance-conscious user, I want **Host App** to exit cleanly to 0 MB when closed, **Action Helper** to exit to 0 MB when idle, **Finder Extension** dirty memory to stay ≤ 25 MB (target ≤ 15 MB), Finder right-click rendering P95 ≤ 5 ms (target < 1 ms), and cold-start action dispatch P95 ≤ 80 ms, so that Finder never feels sluggish.
40. As a user, I want **Finder Extension** to monitor the root volume, dynamically mounted external disks/DMGs, and local cloud storage (iCloud Drive / CloudStorage) by default—with network volumes (SMB/NFS/AFP) behind an off-by-default toggle—so that slow network shares don't degrade Finder responsiveness.
41. As a first-time user, I want a minimal 2-step onboarding card that checks **Action Helper** registration and **Finder Extension** enablement (with one-click System Settings launch and macOS 14/15 guidance), warns gently if launched from a DMG or Downloads folder, and confirms I can close the window once ready, so that setup takes seconds.
42. As a privacy-conscious user, I want Rightly never to request Full Disk Access upfront, requesting notification permissions only when appropriate and letting macOS TCC prompt on demand for protected folders or AppleScript automation, so that permissions remain minimal and transparent.
43. As a user, I want built-in diagnostics in General & Status showing live **Finder Extension** and **Action Helper** health, duplicate-copy conflict warnings, and a manual "Restart Finder" button, so that I can recover quickly from macOS FinderSync caching quirks.
44. As a user, I want my configuration stored as a single human-readable, atomically written JSON file with automatic pre-migration backups, forward-version protection, and corruption fallback (renaming broken files rather than crashing), so that my setup is safe and easy to inspect.
45. As a user, I want one-click JSON config export and replace-import (with automatic pre-import backup and a mandatory security review prompt that disables imported **Custom Actions** by default), so that I can back up or share setups safely.
46. As a user, I want to install Rightly via a Notarized Universal DMG (≤ 10 MB) from GitHub Releases or Homebrew Tap Cask, receive on-demand in-place updates via Sparkle 2 when opening **Host App**, and be prompted—never silently forced—if Finder needs a refresh after upgrading, so that installation and updates stay safe and hassle-free.

## Implementation Decisions

### 1. Three-Process Architecture & IPC (ADR 0001)
- **Targets**: Three targets sharing a pure-Swift core module (`RightlyCore`):
  1. **Host App** (non-sandboxed SwiftUI/AppKit GUI, closes completely to 0 MB, no menu-bar resident mode).
  2. **Finder Extension** (sandboxed `FIFinderSync` App Extension, pure AppKit, zero SwiftUI overhead, never implements `requestBadgeIdentifier(for:)`).
  3. **Action Helper** (non-sandboxed headless LaunchAgent registered via `SMAppService.agent(plistName:)` without `RunAtLoad`, managed by `launchd` on demand, exiting to 0 MB after ~30 seconds of idle inactivity using XPC transaction tracking / idle timer).
- **Signing & App Group**: All three targets share the same iOS-style App Group (`group.<reverse-dns>`), Hardened Runtime, Developer ID Application signature, and embedded Developer ID Provisioning Profiles.
- **Read Path (Menu Popup, < 1 ms)**: **Host App** writes configuration atomically (`.atomic`) to the App Group container and posts a `<AppGroupID>.configDidChange` Darwin Notification. **Finder Extension** loads the snapshot on startup and reloads asynchronously on notification. `menu(for:)` executes 100% in memory with zero disk I/O and zero IPC, routing clicks via integer `NSMenuItem.tag` (never relying on `representedObject`, `view`, `attributedTitle`, `keyEquivalent`, or `isAlternate`, which FinderSync drops across XPC).
- **Write/Execution Path (Action Dispatch)**:
  - Clipboard **Built-in Actions** (Copy Path, Copy Filename) write directly to `NSPasteboard.general` inside **Finder Extension** (0 IPC).
  - All other **Actions** (New File, Open in Terminal, Open With App, **Custom Actions**) dispatch via `NSXPCConnection` to the `<AppGroupID>.<suffix>` XPC Mach Service hosted by **Action Helper** (natively traverses App Sandbox without `temporary-exception` entitlements and supports arbitrary multi-selection payloads).
  - If dispatch fails at the transport level, **Finder Extension** requests alert authorization on demand and attempts a local notification through `UNUserNotificationCenter`. Permission or delivery failures are logged. The action itself may already have started when the connection drops, so dispatch is never retried automatically. Signed Finder notification delivery and the authorization prompt are part of the release smoke check.

### 2. FinderSync Scope, Context Resolution & Menu Pruning
- **Entry Kinds**: Mount only `.contextualMenuForItems` and `.contextualMenuForContainer` (exclude sidebar and toolbar item menus).
- **Directory Monitoring**: Populate `directoryURLs` with `/` plus mounted local external disks/DMGs (maintained dynamically via `FileManager.mountedVolumeURLs` and `NSWorkspace.didMountNotification` / `didUnmountNotification`) and local cloud storage roots (iCloud Drive / `~/Library/CloudStorage`). Gate network volumes (SMB/NFS/AFP) behind an off-by-default setting.
- **Selection Context Evaluation**: Pure in-memory 3-dimensional matcher shared across **Built-in Actions** and **Custom Actions**:
  - Target kinds (`background`, `file`, `folder`) where recognized macOS packages (`.app`, `.xcodeproj`, etc.) classify as `file`. FinderSync supplies URLs without authoritative package metadata. The extension uses the URL's directory marker and known suffixes, prewarms declared package types for up to 128 rule suffixes, and looks up unfamiliar directory suffixes on its refresh queue via `UTType`. The first popup for an unfamiliar suffix can show folder rules. Later popups use the result from a bounded cache of 128 recent lookups, including misses, until eviction or snapshot reload. Extensionless packages, URLs without a directory marker, and package conventions without a declared package type cannot be reliably distinguished using this approach.
  - Selection count (`any`, `single`, `multiple`, evaluated when items are selected).
  - Case-insensitive file extension whitelist.
  - Strict all-match semantics on multi-selection (including mixed file + folder selections).
- **Dynamic Pruning Pipeline**:
  1. Exclude disabled items and items failing **Selection Context**.
  2. Resolve "New File" dynamically against enabled **File Templates** (≥ 2 → submenu, 1 → single clickable item, 0 → hidden). Duplicate display names use the output filename to distinguish choices, including `Untitled.txt` and `Untitled.md` in seeded layouts.
  3. Recursively hide empty **Menu Groups**; keep user **Menu Groups** with 1 visible child wrapped (do not auto-unwrap).
  4. Collapse consecutive separators and strip leading/trailing orphan separators at every menu level.
- **Hierarchy & Icons**: Hybrid root **Menu Layout** allowing up to 2 nested submenu levels (3 visual tiers total). The editor always reserves one level for the New File template submenu, independent of the enabled template count. A legacy or imported New File item inside two groups still appears with one enabled template. With two or more, Finder hides it until the user moves it up at least one level in the editor. Icons are limited to SF Symbols, 16×16 template/rendered target `.app` icons, or none.

### 3. Built-in Actions, Discovery & Execution Contracts
- **MVP Built-in Actions (5)**:
  1. **New File**: Default context `background + single file` (creates in parent dir on single file; hidden on folders/multi-select). Copies template verbatim via `FileManager.copyItem`, auto-increments collisions (`Name 2.ext`), then selects the new file via `NSWorkspace.shared.activateFileViewerSelecting`.
  2. **Copy Path**: Default context `background + file + folder`, count `any`; optional `shellEscape` boolean (default `false`); joins multi-select with `\n`.
  3. **Copy Filename**: Default context `file + folder`, count `any` (hidden on background); includes extension; joins multi-select with `\n`.
  4. **Open in Terminal**: Default context `background + single folder + single file` (parent dir on single file; hidden on multi-select). Officially adapts 4 terminals via static LaunchServices bundle ID lookup (priority `Ghostty` `com.mitchellh.ghostty` > `cmux` `com.cmuxterm.app` > `Warp` `dev.warp.Warp-Stable` > `Terminal.app` `com.apple.Terminal`). All use `NSWorkspace.shared.open`. If it throws for cmux, Rightly runs the resolved app's `Contents/Resources/bin/cmux` with the directory as one argument. The CLI also uses LaunchServices in this mode and can still fail to open a directory. [cmux CLI implementation](https://github.com/manaflow-ai/cmux/blob/main/CLI/cmux.swift) · [Bundled CLI location](https://github.com/manaflow-ai/cmux/blob/main/Sources/App/CmuxCLIPathInstaller.swift)
  5. **Open With App**: Default context `background + file + folder`, count `any`; batch-opens all target URLs in one `NSWorkspace.open` call. First-run auto-discovery checks static Bundle IDs (excluding Cursor and Zed) in priority order—**OpenIDEA** (`ai.l0ng.openidea`), VS Code (`com.microsoft.VSCode`), Sublime Text (`com.sublimetext.4` / `.3`), Xcode (`com.apple.dt.Xcode`), and JetBrains IDEs (IntelliJ IDEA, WebStorm, PyCharm, GoLand)—generating at most 3 entries (1 flat at root; 2–3 inside an "Open in Editor" **Menu Group**).
- **Custom `.app` & Resolution Fallback**: Any terminal or "Open With App" entry stores `bundleIdentifier` (primary) and `lastKnownPath` (fallback), resolving dynamically via LaunchServices at execution time. Missing apps display a badge in **Host App** and emit a non-blocking system notification if invoked from Finder.

### 4. Custom Action Runner & File Template Storage
- **Custom Action Types (2)**: Shell script (default `/bin/zsh`, user-configurable interpreter) and AppleScript (`osascript`).
- **Safe Context Passing**: Never perform string placeholder interpolation. Set process `cwd` to container directory; pass selected POSIX paths as positional arguments (`"$@"` / `on run argv`); inject `RIGHTLY_DIR`, `RIGHTLY_FIRST_PATH`, `RIGHTLY_PATHS` (`\n`-joined), and `RIGHTLY_COUNT`. Always single batch invocation per click.
- **Execution Controls**: Both launch contexts start with the account's `HOME`, `USER`, `LOGNAME`, Darwin's per-user `TMPDIR` when available, `LANG=en_US.UTF-8`, and `PATH=/opt/homebrew/bin:/usr/local/bin:~/.local/bin:/usr/bin:/bin:/usr/sbin:/sbin` with `~` expanded. A bare interpreter name is resolved using that baseline before execution. User-managed tool paths beyond it need an absolute interpreter path or script setup. The optional `-l` flag lets a supported shell read login startup files, which can change `PATH` for commands in the script. It stays noninteractive, and shell profiles can still affect runs. The default 30-second timeout kills the full process group and can be changed or disabled per action. Output may be silent, sent as a notification, or written to the clipboard.
- **Inline Test Runner**: **Host App** invokes the same execution engine locally against a user-picked test file/folder and displays exit code, duration, stdout, and stderr inline. macOS can grant different protected-file or Apple Events permissions to the Host App and the Action Helper.
- **File Templates**: Stored as real files in the App Group container's `Templates/` directory (pre-seeded with `.txt` and `.md`), referenced by relative path in `config.json`. Static default filenames only (no dynamic template variables in MVP).

### 5. Configuration Schema, Migration & Import/Export
- **Single Atomic JSON**: One UTF-8 `config.json` in the App Group container containing:
  - `schemaVersion` (integer, MVP `1`)
  - `settings` (network-volume toggle, default terminal target, etc.)
  - `menuLayout` (ordered tree of inline `action` / `group` / `separator` nodes with stable IDs, localization key vs user `customTitle`, icon spec, enabled flag, **Selection Context**, and action parameters)
  - `fileTemplates` (ordered template metadata list)
- **Migration & Resilience**: Sequential `vN -> vN+1` migrations with pre-migration backup (`config.v<N>.backup.json`). Refuse to overwrite configs with a higher `schemaVersion`. On parse corruption, rename to `config.corrupted.<timestamp>.json`, fall back to safe defaults, and surface a non-blocking banner in **Host App**.
- **Concurrent edits**: Host App saves apply only changed fields under the ConfigStore write lock. A competing edit to the same field, including the Menu Layout as a whole, causes the workbench to reload and ask the user to review and retry.
- **Import/Export**: Pure `config.json` export and replace-import (auto-backing up current config before replacing). Missing referenced template files are flagged for re-binding. Importing any config containing **Custom Actions** requires an explicit confirmation modal listing script names and defaults to importing them disabled for user review.

### 6. Host App UI, Localization, Accessibility & Distribution
- **3-Column Native Workbench (Validated Variant A)**: Left sidebar (`Menu Layout`, `File Templates`, `General & Status`, plus bottom zero-resident note and titlebar extension-status pill); middle **Menu Layout** tree (compact rows showing icon, title, toggle; hover/drag affordances; > 8 root-item soft warning); right persistent Inspector (**Selection Context** 3D controls, script editor with clickable `RIGHTLY_*` variable pills, inline test runner). `File Templates` and `General & Status` span the combined detail area.
- **Onboarding & Diagnostics**: Non-blocking warning if launched from DMG/Downloads; 2-step readiness card (**Action Helper** auto-registration + **Finder Extension** status via `FIFinderSyncController.isExtensionEnabled` refreshed on `applicationDidBecomeActive` with `showExtensionManagementInterface()` + macOS 14/15 path guidance including 15.0/15.1 bug note); General & Status provides live health, duplicate-copy detection, and manual "Restart Finder".
- **Localization & Accessibility**: Simplified Chinese (`zh-Hans`) + English (`en`) via Xcode `String Catalog` (`.xcstrings`) following system language; default built-in titles localize until manually renamed (`customTitle`). Full VoiceOver `accessibilityLabel` coverage, keyboard tree manipulation (`⌥↑`/`⌥↓`, `Space`, `⌘⌫`), semantic colors, high contrast, and Reduce Motion compliance.
- **Distribution & Updates**: GitHub Releases (Universal Notarized DMG ≤ 10 MB via `notarytool` + `stapler`) + self-maintained Homebrew Tap Cask; **Sparkle 2** (`appcast.xml` + EdDSA) checking on demand when **Host App** opens (no background polling); post-upgrade version check validates Helper and shows an opt-in Finder refresh banner (never silently kills Finder).

## Testing Decisions

### What Makes a Good Test
- Tests verify **external observable behavior** (given config + context, what menu is produced; given an action + directory/files, what files/outputs/side-effects occur) rather than internal helper structures or SwiftUI view hierarchy details.
- Tests must be deterministic, fast, and free of fragile Finder GUI automation.
- Because this is a greenfield Swift codebase, there is no prior test art yet; tests will live in a standard Swift Testing / XCTest suite targeting the shared `RightlyCore` package.

### Testing Seams (2 High-Level Boundaries)
1. **Seam 1 — Configuration & Menu Resolution Core (`ConfigStore` + `MenuResolutionEngine`)**:
   - Feed raw JSON payloads and simulated **Selection Contexts** (empty background, single file, macOS package, folder, mixed multi-selection, extension filters) directly into the core engine and assert the resulting pruned menu tree and persisted config files in a temporary directory.
   - Covers: strict all-match multi-select, empty group hiding, separator collapsing, single-child group stability, New File template count adaptation (0 / 1 / ≥ 2), localization vs `customTitle` lock, schema migration backup, forward-version read-only guard, corruption fallback rename, import pre-backup + disabled-script safety default, and a P95 < 5 ms menu-construction performance benchmark.
2. **Seam 2 — Action Execution Engine (`ActionExecutor` + Real Temp FS / Subprocesses + Thin `SystemEnvironment` Port)**:
   - Run real filesystem operations in temporary directories (verbatim template copy, `Name 2.ext` collision incrementing, read-only directory failure) and real Shell/AppleScript subprocesses (verifying `cwd`, `"$@"`, `RIGHTLY_*` env vars, filenames containing spaces/quotes/`$()`, `PATH` injection, timeout process-group termination, and stdout/stderr/exit-code capture).
   - Stub only the minimal `SystemEnvironment` protocol wrapping `NSWorkspace` (app launch, reveal/select file, Bundle ID lookup), `NSPasteboard`, and `UNUserNotificationCenter` to assert outgoing target URLs, resolved app bundles, clipboard contents, and non-blocking error notifications.

### Manual Pre-Release Smoke Checklist (OS Boundaries)
- Verify on macOS 14 and macOS 15+: FinderSync cross-XPC menu rendering, `SMAppService.agent` cold start & idle exit to 0 MB, Notarized DMG size ≤ 10 MB, onboarding flow, Sparkle 2 in-place update, and real launches of Ghostty, cmux, Warp, Terminal.app, and OpenIDEA.

## Out of Scope

- Global context-menu interception/replacement in non-Finder apps (browsers, editors, etc.).
- Hiding, removing, or reordering macOS system-native or third-party Finder context-menu items.
- Mac App Store (sandboxed) distribution.
- User accounts, cloud sync, paywalls, licensing, or telemetry.
- Built-in "Delete Immediately (bypass Trash)", "Toggle Hidden Files", and "Favorite Folders Quick Jump/Move" actions (deferred to v1.1 or user **Custom Actions**).
- "Run Custom Action visibly inside a terminal window" mode (deferred to v1.1).
- Dynamic filename/content placeholders (e.g. `{{date}}`) in **File Templates** (deferred to v1.1).
- Finder sidebar context menus and Finder toolbar item menus (MVP mounts item + container context menus only).
- Custom uploaded PNG/SVG or Emoji menu icons.
- Disk-I/O-dependent **Selection Context** rules (file size, Git repo detection, deep content/UTI sniffing).

## Further Notes

- **Canonical Domain Glossary**: [GLOSSARY.md](../../GLOSSARY.md)
- **Architecture Decision Record**: [0001-lightweight-process-and-ipc-architecture.md](../../docs/adr/0001-lightweight-process-and-ipc-architecture.md)
- **Originating Wayfinder Map (11/11 tickets resolved)**: [map.md](map.md)
- **Primary-Source Technical Research**: [01-findersync-capabilities-and-limits.md](research/01-findersync-capabilities-and-limits.md), [02-macos-lightweight-ipc-and-process-model.md](research/02-macos-lightweight-ipc-and-process-model.md)
- **Validated UI Prototype (Variant A selected)**: [07-host-app-ui-prototype.html](prototypes/07-host-app-ui-prototype.html)
- **Quantitative Release Budgets (Apple Silicon / macOS 14+)**: Notarized DMG ≤ 10 MB; Host App closed = 0 MB; Action Helper idle = 0 MB; Finder Extension Dirty Memory ≤ 25 MB (target ≤ 15 MB); `menu(for:)` P95 ≤ 5 ms (target < 1 ms); clipboard dispatch ≤ 5 ms; XPC cold-start action dispatch P95 ≤ 80 ms.
