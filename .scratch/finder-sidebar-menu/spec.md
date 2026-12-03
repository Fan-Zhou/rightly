# Finder Sidebar Context Menu Specification

## 1. Overview & Goals

Extend Rightly so users can customize Finder's **left sidebar** right-click context menu (`FIMenuKind.contextualMenuForSidebar`) independently from the **Finder window** (folder/items) context menu.

### Design Principles

- **Separate Menu Layouts per Menu Surface**: Finder Window (`menuLayout`) and Sidebar (`sidebarMenuLayout`) maintain independent trees of **Menu Items**, **Menu Groups**, and separators, with independent ordering, grouping, enabled states, and action definitions.
- **Dedicated Sidebar Master Toggle**: Users can enable or disable the Sidebar menu as a whole (`settings.enableSidebarMenu`, default `true`) without losing their configured sidebar items.
- **Full Action Catalog, Curated Defaults**: Sidebar supports all Built-in Actions, Custom Actions, Menu Groups, and Separators, while shipping with a focused folder-oriented default preset.
- **Zero-Hack Execution Semantics**: Right-clicking a folder in the sidebar treats that folder as the target directory for every action—including `New File` creating files *inside* the right-clicked sidebar folder.

---

## 2. Domain Model & Configuration Schema (v2)

### 2.1 `MenuSurface`

Introduce `MenuSurface` in `RightlyCore`:

```swift
public enum MenuSurface: String, Codable, CaseIterable, Sendable {
    case finderWindow
    case sidebar
}
```

### 2.2 `RightlyConfig` & `RightlySettings`

Bump `RightlyConfig.currentSchemaVersion` from `1` to `2`:

```swift
public struct RightlyConfig: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 2

    public var schemaVersion: Int
    public var settings: RightlySettings
    public var menuLayout: [MenuNode]
    public var sidebarMenuLayout: [MenuNode]
    public var fileTemplates: [FileTemplate]
}

public struct RightlySettings: Codable, Equatable, Sendable {
    public var monitorNetworkVolumes: Bool
    public var defaultTerminal: AppReference
    public var enableSidebarMenu: Bool
}
```

Helper accessor on `RightlyConfig`:

```swift
public extension RightlyConfig {
    subscript(layout surface: MenuSurface) -> [MenuNode] {
        get { surface == .finderWindow ? menuLayout : sidebarMenuLayout }
        set {
            switch surface {
            case .finderWindow: menuLayout = newValue
            case .sidebar: sidebarMenuLayout = newValue
            }
        }
    }
}
```

### 2.3 Default Presets (`AppDiscoveryService`)

- `menuLayout` (Finder Window): unchanged from v1.
- `sidebarMenuLayout` (Sidebar):
  1. `Open in Terminal` (using discovered/default terminal)
  2. Discovered editors (if 1 installed, placed at top level; if >1 installed, grouped under `Open in Editor`, up to 3—matching existing discovery rules)
  3. `Copy Path`
  - Does **not** include `New File` or `Copy Filename` by default (users can add them manually).
- `settings.enableSidebarMenu`: `true`.

### 2.4 Schema Migration (v1 → v2)

In `ConfigMigration`:

- Add migration step `1 -> 2`:
  - Preserves existing `menuLayout`, `fileTemplates`, `settings.monitorNetworkVolumes`, and `settings.defaultTerminal` verbatim.
  - Sets `settings.enableSidebarMenu = true` (if absent).
  - Populates `sidebarMenuLayout` (if absent) using the user's `settings.defaultTerminal` and discovered installed editors (same curated preset as fresh install).
- Existing backup mechanism (`config.v1.backup.json`) runs automatically via `ConfigStore.migrate`.
- v0 → v2 chains `0 -> 1 -> 2` cleanly.
- Future schema versions (`> 2`) continue to load in read-only mode via `ConfigSnapshotReader`.

### 2.5 Persistence & Concurrency (`ConfigStore`)

- `ConfigStore.save(_ candidate:replacing original:)` merges both `\.sidebarMenuLayout` and `\.settings.enableSidebarMenu` alongside existing fields.

### 2.6 Export & Import (`ConfigImportReview`)

- Exporting JSON includes both `menuLayout`, `sidebarMenuLayout`, and `settings.enableSidebarMenu`.
- Importing a v1 JSON runs `ConfigMigration` to v2 automatically before review.
- `ConfigImportReview` scans **both** `menuLayout` and `sidebarMenuLayout` for Custom Actions (`shellScript` / `appleScript`), and when `disableCustomActions` is checked, disables Custom Actions across both layouts.

---

## 3. Menu Resolution & Finder Extension Behavior

### 3.1 `MenuResolutionEngine`

Extend `MenuResolutionEngine.resolve`:

```swift
public static func resolve(
    config: RightlyConfig,
    context: SelectionContext,
    surface: MenuSurface = .finderWindow
) -> ResolvedMenuSnapshot
```

- When `surface == .finderWindow`:
  - Resolves `config.menuLayout`.
  - Applies `properties.selectionContext.matches(context)` (unchanged).
- When `surface == .sidebar`:
  - If `!config.settings.enableSidebarMenu`, returns an empty `ResolvedMenuSnapshot(nodes: [], invocationsByTag: [:])`.
  - Resolves `config.sidebarMenuLayout`.
  - **Skips** `properties.selectionContext.matches(context)` filtering (sidebar items apply to all valid sidebar targets; `SelectionContext` is hidden in the Sidebar Inspector).
  - Retains all other resolution rules: `isEnabled`, `New File` template expansion & hiding when 0 templates or depth limit reached, submenu depth cap, empty-group pruning, and separator collapsing.

### 3.2 `FinderMenuSnapshot`

- `FinderMenuSnapshot.init(config:bundle:)` must pre-prepare localized titles and rasterized icons for **both** `config.menuLayout` and `config.sidebarMenuLayout` (when `config.settings.enableSidebarMenu` is true, or unconditionally so toggling/display is always ready).

### 3.3 `FinderSync` & `FinderMenu`

- `FinderMenu.supports(_ kind: FIMenuKind)` returns `true` for:
  - `.contextualMenuForItems`
  - `.contextualMenuForContainer`
  - `.contextualMenuForSidebar`
- In `FinderSync.menu(for:)`:
  - For `.contextualMenuForSidebar`:
    - If `!snapshot.config.settings.enableSidebarMenu`, return `nil` immediately.
    - Learn unclassified package extensions from `[targetedURL]` if applicable (for rare cases where a package is dragged into Favorites).
- In `FinderMenu.selectionContext(_:targetedURL:selectedURLs:snapshot:)` for `.contextualMenuForSidebar`:
  - **Only** inspect `targetedURL` (ignore `selectedURLs`, which may reflect unrelated selection in the main Finder pane).
  - Require `targetedURL` to be a non-nil `file://` URL; otherwise return `nil` (virtual sidebar items such as Recents, AirDrop, Tags, or unmonitored items produce no Rightly menu).
  - Determine `isDirectory = target.hasDirectoryPath` and `isPackage = isDirectory && snapshot.isPackage(fileExtension: target.pathExtension)`.
  - Construct `SelectionContext`:
    - **Directory (non-package)** (folders, favorites, volumes):
      - `containerURL = target`
      - `selectedItems = [SelectedItem(url: target, isDirectory: true, isPackage: false, fileExtension: target.pathExtension)]`
    - **Regular file or package** (e.g. a file dragged into Favorites):
      - `containerURL = parentURL(target)` (if nil, return `nil`)
      - `selectedItems = [SelectedItem(url: target, isDirectory: isDirectory, isPackage: isPackage, fileExtension: target.pathExtension)]`
  - Pass `surface: kind == .contextualMenuForSidebar ? .sidebar : .finderWindow` to `MenuResolutionEngine.resolve`.

### 3.4 Resulting Action Semantics on Sidebar Targets

With `containerURL = folder` and `selectedItems = [folder]` for a sidebar folder, `ActionExecutor` requires **no special-casing**:

| Action | Sidebar Folder (`~/Projects`) | Sidebar File (`~/Notes/todo.md`) |
| --- | --- | --- |
| `Open in Terminal` | Opens terminal at `~/Projects` | Opens terminal at `~/Notes` |
| `Open With App` | Opens `~/Projects` in target app | Opens `~/Notes/todo.md` in target app |
| `Copy Path` | Copies `/Users/.../Projects` | Copies `/Users/.../Notes/todo.md` |
| `Copy Filename` | Copies `Projects` | Copies `todo.md` |
| `New File` | Creates file inside `~/Projects` | Creates file inside `~/Notes` |
| `Custom Action` | `RIGHTLY_CONTAINER_DIR=~/Projects`, `$@=(~/Projects)` | `RIGHTLY_CONTAINER_DIR=~/Notes`, `$@=(~/Notes/todo.md)` |

### 3.5 Monitored Directories & Volumes

- Existing `FinderSync.monitoredDirectories(includeNetworkVolumes:)` already monitors `/`, iCloud Drive, `CloudStorage`, local mounted volumes, and optionally network volumes.
- Sidebar volumes automatically inherit the existing `Monitor network volumes` preference.

---

## 4. Host App UI (`Rightly`)

### 4.1 `WorkbenchView` & `MenuLayoutView`

- Keep the left navigation sidebar unchanged (`Menu Layout`, `File Templates`, `General & Status`).
- In `MenuLayoutView`:
  - Add a segmented switcher in the header area: **`Finder Window`** | **`Sidebar`** (localized, e.g., `文件夹内` | `边栏`).
  - Maintain independent selection state per surface (or reset selection cleanly on switch) so switching surfaces never highlights a stale item ID from the other layout.
  - When `Sidebar` is active:
    - Display an inline **`Enable Sidebar Menu`** toggle bound to `config.settings.enableSidebarMenu`.
    - When disabled, keep the sidebar layout visible and editable so users can adjust items before re-enabling, with a subtle status note indicating the Sidebar menu is currently off.
  - All existing tree interactions (add via `+`, drag-and-drop reordering/nesting, keyboard navigation, enable/disable toggle per item, delete, >8 top-level item advisory) work identically on the active surface's layout.
  - Scope drag-and-drop payloads (`MenuItemDrag`) by surface/scope so items cannot be dropped across layouts.
  - All built-in actions, Custom Actions, Menu Groups, and Separators are available in the `+` menu for both surfaces.

### 4.2 `MenuInspectorView`

- Accepts the active `MenuSurface` alongside `selection: String?`.
- Reads and writes nodes in `model.config?[layout: surface]`.
- When `surface == .sidebar`:
  - **Hides** the `Selection Context` section (Appearance and Action sections remain identical).
- When `surface == .finderWindow`:
  - Unchanged (shows Appearance, Selection Context, Action).

### 4.3 `HostWorkbenchModel`

- Update `editMenuLayout` to accept `surface: MenuSurface = .finderWindow` (or provide `editMenuLayout(for:_:)`).
- Add a helper (or use `saveConfiguration`) to toggle `settings.enableSidebarMenu`.

### 4.4 Localization

- Add English and Simplified Chinese strings in `Rightly/Localizable.xcstrings` for:
  - Surface switcher labels (`Finder Window` / `Sidebar` — `文件夹内` / `边栏`)
  - `Enable Sidebar Menu` (`启用边栏右键菜单`)
  - Sidebar disabled hint & empty-state prompt.

---

## 5. Verification Plan

1. **RightlyCore Unit Tests**:
   - `RightlyConfig` v2 encoding/decoding and `ConfigMigration` v0 → v2 & v1 → v2 (preserves `menuLayout`, seeds `sidebarMenuLayout`, sets `enableSidebarMenu = true`).
   - `ConfigStore.save(_:replacing:)` conflict-free merge of `sidebarMenuLayout` and `settings.enableSidebarMenu`.
   - `ConfigImportReview` detecting and disabling Custom Actions in both `menuLayout` and `sidebarMenuLayout`.
   - `MenuResolutionEngine.resolve` for `.sidebar`: respects `enableSidebarMenu`, ignores `selectionContext`, expands `New File` templates, prunes empty groups, collapses separators.
2. **Finder Extension Unit Tests (`FinderMenuTests`)**:
   - `FinderMenu.supports(.contextualMenuForSidebar)` is `true`.
   - Sidebar folder target produces `containerURL == target` and `selectedItems == [target]`, ignoring unrelated `selectedURLs`.
   - Sidebar regular file / package target produces `containerURL == parent(target)` and `selectedItems == [target]`.
   - Virtual / `nil` / non-file `targetedURL` returns `nil`.
   - Disabled `enableSidebarMenu` returns `nil`.
   - `FinderMenuSnapshot` prepares titles and icons for `sidebarMenuLayout` items.
3. **Manual Verification in Finder**:
   - Right-click Favorites folders, iCloud Drive, local volumes, and virtual items (Recents/AirDrop) in Finder's sidebar.
   - Verify toggling `Enable Sidebar Menu` and editing `Sidebar` vs `Finder Window` layouts apply independently and immediately.
