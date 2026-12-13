# System Finder Extensions Manager Specification

## 1. Overview & Goals

Add a dedicated **Finder Extensions** management module to the **Host App** so users can inspect and toggle macOS `FinderSync` extensions (`com.apple.FinderSync`) registered on their Mac in one place, without opening System Settings or installing another utility.

### Scope (v1)

- **In scope**:
  - Discover all `com.apple.FinderSync` extensions registered on the local Mac via `/usr/bin/pluginkit`.
  - Inspect each extension's host application (icon, name, version, source path) and detect duplicate/stale registrations.
  - Safely toggle third-party FinderSync extensions on (`use`) or off (`ignore`).
  - Reveal an extension's host `.app` in Finder and open macOS System Settings for Extensions / Services.
  - Provide an optional manual **Refresh Finder…** action (reusing the existing `FinderRefreshButton`).
- **Out of scope (v1)**:
  - Modifying or hiding Finder's built-in system menu items (not supported by public macOS APIs without disabling SIP).
  - Managing macOS Services (`NSServices` / `pbs.plist`) or Quick Actions (`~/Library/Services/*.workflow`) directly — deferred to a future iteration; v1 provides a System Settings shortcut instead.
  - Deleting `.app`, `.appex`, or `.workflow` files, or rebuilding the Launch Services database.
  - Persisting third-party extension states in `RightlyConfig` or JSON import/export.

### Design Principles

- **Zero-Overhead Architecture (ADR-0001)**: All discovery and toggling run on demand inside the non-sandboxed **Host App** only. No changes to the sandboxed **Finder Extension** or **Action Helper**, and **0 MB** idle memory when the Host App window is closed.
- **System as Single Source of Truth**: `pluginkit` owns extension enablement state; Rightly never caches or exports third-party extension states into `RightlyConfig`.
- **Non-Destructive & Self-Protecting**: Never delete files, never auto-restart Finder on toggle, and prevent users from accidentally disabling Rightly's own **Finder Extension** from this list.

---

## 2. Domain Model & Terminology

To stay consistent with `GLOSSARY.md`:

- **Finder Extension** continues to refer to Rightly's own embedded `RightlyFinderExtension.appex`.
- **System Finder Extension** (or **Third-Party Finder Extension** when excluding Rightly) refers to any `com.apple.FinderSync` plug-in registered on the host Mac.

### 2.1 Core Types

Place pure parsing and domain types in `RightlyCore` (or a dedicated testable module imported by the Host App) so they can be thoroughly unit-tested without running `pluginkit`:

```swift
public enum PluginElectionState: Equatable, Sendable {
    case enabled      // '+'
    case disabled     // '-'
    case defaultOff   // ' ' (undecided / not explicitly enabled)
    case superseded   // '=' or '!'
    case unknown(Character)

    public var isEnabled: Bool {
        self == .enabled
    }
}

public struct RawFinderSyncRecord: Equatable, Sendable {
    public let election: PluginElectionState
    public let bundleID: String
    public let version: String?
    public let uuid: String
    public let timestamp: String
    public let path: String
}

public struct SystemFinderExtension: Identifiable, Equatable, Sendable {
    public var id: String { bundleID }
    public let bundleID: String
    public let displayName: String
    public let hostAppName: String?
    public let version: String?
    public let election: PluginElectionState
    public let extensionURL: URL
    public let hostAppURL: URL?
    public let duplicateURLs: [URL]
    public let isRightlySelf: Bool
    public let isStalePath: Bool

    public var isEnabled: Bool { election.isEnabled }
    public var revealTargetURL: URL { hostAppURL ?? extensionURL }
    public var hasDuplicateConflict: Bool { duplicateURLs.count > 1 }
}
```

---

## 3. System Integration (`pluginkit`)

### 3.1 Discovery Command

Run asynchronously off the main actor:

```text
/usr/bin/pluginkit -m -v -A -D -p com.apple.FinderSync
```

Sample macOS output format:

```text
+    com.example.rightly.finder-extension(0.2.2)	11F5C259-8364-4E8E-9F07-9B74767BC622	2026-12-04 01:47:53 +0000	/Applications/Rightly.app/Contents/PlugIns/RightlyFinderExtension.appex
     com.google.GeminiMacOS.FinderSync(1.156.07.0)	79F00533-02A1-45CA-A88E-A166DBD15383	2026-12-11 07:51:42 +0000	/Applications/Gemini.app/Contents/PlugIns/FinderSyncExtension.appex
+    com.tencent.inputmethod.wetype.FinderSync(3.0.3)	651FD46F-B17B-420A-B854-7956DDE1211B	2026-12-11 13:16:33 +0000	/Library/Input Methods/WeType.app/Contents/PlugIns/WeTypeFinderSync.appex
-    com.kingsoft.wpsoffice.mac.WPSFinderMenu(12.1.29182)	077DA9C3-597F-4EAE-98C9-150C14B843CB	2026-12-11 05:58:51 +0000	/Applications/wpsoffice.app/Contents/PlugIns/WPSFinderMenu.appex
 (5 plug-ins)
```

### 3.2 Parsing Rules

1. Split stdout by newline. Ignore blank lines and the trailing summary line matching `^\s*\(\d+ plug-ins?\)\s*$`.
2. Split each record by `\t` with `maxSplits: 3` into `[flagAndIdentifier, uuid, timestamp, path]`:
   - `flagAndIdentifier`: first character is the election flag (`+`, `-`, ` `, `!`, `=`). Trim whitespace from the remainder to get `<bundleID>(<version>)` or `<bundleID>`.
   - `path`: preserve spaces (e.g. `/Library/Input Methods/...`) and normalize via `standardizedFileURL`.
3. Skip malformed lines defensively rather than failing the whole scan.

### 3.3 Deduplication & Host App Resolution

- **Group by `bundleID`**:
  - Multiple copies of the same `.appex` (e.g. `/Applications/Foo.app` and a leftover copy in `~/Downloads` or `.build/`) are collapsed into a single `SystemFinderExtension` item.
  - Primary record selection priority:
    1. Existing path on disk over stale/missing path.
    2. Election precedence: `.enabled` (`+`) > `.disabled` (`-`) > `.defaultOff` (` `) > `.superseded`.
    3. Path under `/Applications` over non-`/Applications` paths.
  - Collect all distinct standardized `.appex` URLs into `duplicateURLs`. When `duplicateURLs.count > 1`, surface a subtle warning indicator with the conflicting paths in a tooltip/popover.
- **Host `.app` Resolution**:
  - Walk parent directories from `extensionURL` until an ancestor with `.app` path extension is found (handles `/Applications/Foo.app/Contents/PlugIns/Bar.appex` as well as `/Library/Input Methods/WeType.app/Contents/PlugIns/...`).
  - Display name priority: extension bundle's localized `CFBundleDisplayName` / `CFBundleName`, paired with host app's localized name (if distinct). Fallback to `bundleID`.
  - Icon: `NSWorkspace.shared.icon(forFile: revealTargetURL.path)` (cached in memory per scan in the Host App).
  - Mark `isStalePath = !FileManager.default.fileExists(atPath: extensionURL.path)`.

### 3.4 Toggling & Verification

- **Binary Toggle Mapping**:
  - `+` → Toggle ON.
  - `-` or ` ` (default) → Toggle OFF.
- **Commands**:
  - Enable: `/usr/bin/pluginkit -e use -i <bundleID>`
  - Disable: `/usr/bin/pluginkit -e ignore -i <bundleID>`
- **Safety & Rollback**:
  - Reject toggle calls for `RightlyConstants.finderExtensionBundleID` at both UI and model layers.
  - Serialize toggle operations per `bundleID` (disable that row's toggle while in flight).
  - After `pluginkit` exits, re-run discovery to verify the actual system state.
  - If `pluginkit` exits non-zero, times out, or the verified state does not match the requested state, revert the UI state and show a non-blocking error banner/alert with an **Open System Settings** fallback button.
- **Finder Refresh**:
  - Do **not** automatically kill or restart Finder after toggling.
  - Provide the existing `FinderRefreshButton` (which asks confirmation before restarting Finder) in the page header/toolbar for cases where Finder does not immediately refresh an open window's context menu.

---

## 4. Host App UI & Information Architecture

### 4.1 Navigation Placement

Add a new top-level page to `WorkbenchView.Page`:

```swift
private enum Page: CaseIterable, Identifiable {
    case menu
    case templates
    case extensions   // NEW: "Finder Extensions" / "访达扩展", symbol: "puzzlepiece.extension"
    case general
}
```

Placement between `File Templates` and `General & Status` keeps editing workflows first, system extension management cleanly separated, and room to expand later if Services / Quick Actions are added in a future version.

### 4.2 Page Layout (`SystemFinderExtensionsView`)

1. **Header Bar**:
   - Title & short subtitle explaining that this page manages third-party FinderSync extensions registered on this Mac.
   - Actions: **Refresh** button (with loading indicator), **Refresh Finder…** (`FinderRefreshButton`), and **System Settings…** button.
2. **Error / Notice Banner** (conditional):
   - Shown if `pluginkit` fails to query or toggle, with retry and **Open System Settings** actions.
3. **Grouped Extension List**:
   - Two sections: **Enabled** (`已启用`) and **Disabled** (`未启用`), with item counts in section headers.
   - Within each section, sort alphabetically by display name (with Rightly pinned at the top of its section).
   - **Row anatomy**:
     - Left: 32×32 host app icon.
     - Middle:
       - Primary line: Extension / host app name + optional version badge + **"Current App"** badge (for Rightly) or **"Duplicate copies"** warning badge (with tooltip listing duplicate paths) or **"Missing file"** badge (if `isStalePath`).
       - Secondary line: Host app name (if different from extension name) + compact path (e.g. `/Applications/Keka.app`) with full `.appex` path in `.help(...)`.
     - Right:
       - **Reveal in Finder** icon button (`folder` / `arrow.up.forward.square`), calling `NSWorkspace.shared.activateFileViewerSelecting([item.revealTargetURL])` (disabled if `isStalePath` and host app does not exist).
       - For third-party extensions: native macOS `Toggle` bound to async toggle handler (disabled while in-flight).
       - For Rightly itself: locked/disabled `Toggle` (or status pill) + lightweight button **"Manage in General"** switching `page = .general`.
   - Empty state: clean placeholder when no FinderSync extensions are found.
4. **Bottom System Boundaries Strip**:
   - Subtle, compact footer card explaining that macOS built-in Finder menu items cannot be hidden by third-party apps, and offering quick buttons to open:
     - **Finder Extensions Settings** (`x-apple.systempreferences:com.apple.ExtensionsPreferences`)
     - **Keyboard Services Settings** (`x-apple.systempreferences:com.apple.Keyboard-Settings.extension` / fallback to System Settings)

### 4.3 Lifecycle & Auto-Refresh

- Load on `.task` when the page appears.
- Refresh automatically on `NSApplication.didBecomeActiveNotification` (so changes made in System Settings immediately reflect when switching back to Rightly).

---

## 5. Architecture & Testability

### 5.1 Abstraction Seam

Inject a small command-execution seam into the manager/service:

```swift
public protocol PluginKitRunning: Sendable {
    func run(arguments: [String]) async throws -> String
}
```

- Production implementation wraps `/usr/bin/pluginkit` with a bounded timeout (e.g. 5 seconds) and captures stdout/stderr off the main thread.
- Unit tests inject a stub `PluginKitRunning` to test discovery, toggling, failure rollback, and state re-verification without touching the live macOS extension registry.

### 5.2 Existing Code Reuse

- Reuse `FinderRefreshButton` from `Rightly/FinderRefreshButton.swift`.
- Share or align `pluginkit` process execution patterns with `Rightly/FinderExtensionRegistration.swift` where appropriate (without destabilizing post-upgrade diagnostics).

---

## 6. Localization

All user-facing strings use `LocalizedStringResource` with English defaults and matching `zh-Hans` translations in the Host App's string catalog, consistent with existing views (`WorkbenchView`, `GeneralStatusView`, `FinderRefreshButton`).

---

## 7. Verification & Acceptance Criteria

1. **Unit Tests**:
   - `PluginKitOutputParserTests`: covers `+`, `-`, ` `, `!`, `=` flags; paths containing spaces (`/Library/Input Methods/...`); missing versions; summary line `(N plug-ins)`; empty/malformed lines.
   - `SystemFinderExtensionCatalogTests`: covers Bundle ID deduplication priority (existing path > stale, `+` > `-` > ` `, `/Applications` preference), `duplicateURLs` conflict flagging, Rightly self-detection, and Enabled/Disabled grouping & sorting.
   - `SystemFinderExtensionsModelTests`: covers optimistic/in-flight toggle lock, `use` vs `ignore` argument selection, verification re-scan, error rollback when `pluginkit` fails or state does not change, and refusal to toggle Rightly itself.
2. **Manual Verification on macOS 14+**:
   - Open **Finder Extensions** tab; verify all local `FinderSync` extensions match `pluginkit -m -v -A -D -p com.apple.FinderSync`.
   - Toggle a third-party extension off and back on; verify `pluginkit` state and System Settings → Extensions → Finder stay in sync.
   - Verify Rightly itself is badged as Current App and cannot be disabled from this tab.
   - Click **Reveal in Finder** on an item in `/Applications` and one in `/Library/Input Methods/`; verify Finder selects the host `.app`.
   - Toggle an extension in System Settings, return to Rightly, and verify the list auto-refreshes.
   - Close the Host App window and verify Rightly exits cleanly (0 MB idle memory).
