# Context Menu Preview Specification

## 1. Overview & Goals

Add a live, inline **Context Menu Preview** inside the **Host App**’s `Menu Layout` workbench so users can immediately see what Rightly’s right-click menu will actually render under different Finder contexts—without switching back and forth to Finder.

### Goals

- **Single Source of Truth**: Resolve visible items through `RightlyCore`’s `MenuResolutionEngine.resolve(config:context:surface:)` so preview output matches **Finder Extension** behavior 1:1 (including separators, empty-group pruning, `New File` template submenu expansion, and submenu depth limits).
- **Live Edit Feedback**: Embed the preview as a collapsible third pane in the `Menu Layout` page so toggling, reordering, grouping, renaming, or editing a **Selection Context** rule updates the preview immediately.
- **Click-to-Inspect (Never Execute)**: Clicking a previewed **Menu Item** selects the corresponding node in **Menu Layout** and opens it in `MenuInspectorView`. Preview never invokes **Action Helper** or modifies files/clipboard.
- **Actionable Diagnostics**: Provide a default-collapsed “Hidden Items” disclosure section explaining *why* configured items do not appear in the current scenario.

### Non-Goals

- Browsing or mutating real directories on disk (scenarios are synthetic `SelectionContext` inputs).
- Executing Built-in Actions or Custom Actions from the preview.
- Adding path-based visibility rules to `SelectionContextRule` or changing the config schema.

---

## 2. Resolved Design Decisions

| Topic | Decision |
| --- | --- |
| Target input model | Synthetic Finder scenarios covering all `SelectionContextRule` dimensions (no disk browser) |
| Presentation style | Always-visible, macOS-styled menu card (live-updating, with expandable submenus) |
| Placement in Host App | Inline collapsible third pane in `Menu Layout`, toggled from the toolbar |
| Menu Surface behavior | Automatically follows the active `MenuSurface` (`Finder Window` vs `Sidebar`) selected in `MenuLayoutView` |
| Item click behavior | Selects the corresponding `MenuNode` in `MenuLayoutView` / `MenuInspectorView` (dry-run only) |
| Hidden-item diagnostics | Default-collapsed disclosure listing hidden items and their structured reasons |

---

## 3. Core Model & Resolution (`RightlyCore`)

### 3.1 Preview Scenarios

Define `MenuPreviewScenario` in `RightlyCore` for the `.finderWindow` **Menu Surface**:

| Case | Meaning | Synthesized `SelectionContext` |
| --- | --- | --- |
| `.background` | Empty folder background | `selectedItems: []` |
| `.singleFile` | Single file | 1 file (`isDirectory: false`, `isPackage: false`, normalized extension or `""`) |
| `.multipleFiles` | Multiple files | 2 files (`isDirectory: false`, `isPackage: false`, same normalized extension or `""`) |
| `.singleFolder` | Single folder | 1 folder (`isDirectory: true`, `isPackage: false`) |
| `.multipleFolders` | Multiple folders | 2 folders (`isDirectory: true`, `isPackage: false`) |
| `.mixedSelection` | Mixed file + folder | 1 file + 1 folder |

- **Optional File Extension**: Available when the scenario is `.singleFile` or `.multipleFiles` (e.g., user types `swift`, `.md`, or leaves it empty for a generic/extensionless file). Normalized via `SelectionContextRule.normalizeFileExtension(_:)`.
- **Sidebar Surface**: When `surface == .sidebar`, scenario selection is hidden and a synthetic sidebar folder `SelectionContext` is passed to `MenuResolutionEngine.resolve(config:context:surface:.sidebar)`.

### 3.2 Preview Diagnostics

Add a pure resolution helper (e.g., `MenuResolutionEngine.preview(config:context:surface:) -> MenuPreviewResult`) that returns:

1. `snapshot: ResolvedMenuSnapshot` — produced directly by `MenuResolutionEngine.resolve(config:context:surface:)`.
2. `menuItemIDByNode` / node provenance — note that `ResolvedMenuSnapshot.invocationsByTag` already maps every actionable leaf’s `tag` to `ResolvedActionInvocation.menuItemID`, so clicking any leaf (including a `New File` template subitem) resolves directly to the owning `MenuNode.id` without changing `ResolvedMenuNode`!
3. `hiddenItems: [HiddenMenuItem]` — ordered list of configured non-separator nodes omitted from `snapshot`, each with:
   - `menuItemID: String`
   - `title: ResolvedMenuTitle`
   - `groupPath: [ResolvedMenuTitle]` (for nested items)
   - `reason: HiddenMenuItemReason`:
     - `.sidebarMenuDisabled` (whole Sidebar layout off via `settings.enableSidebarMenu == false`)
     - `.disabled` (`properties.isEnabled == false`)
     - `.selectionContextMismatch(SelectionContextMismatch)` (distinguishing target kind mismatch, selection count mismatch, and file extension mismatch)
     - `.noEnabledFileTemplates` (`ActionDefinition.newFile` with 0 enabled **File Templates**)
     - `.submenuDepthExceeded` (`Menu Group` or multi-template `New File` at max depth)
     - `.emptyGroup` (`Menu Group` whose children were all filtered out or disabled)

---

## 4. Host App UI (`Rightly`)

### 4.1 Placement & Layout (`WorkbenchView`)

- Add a toolbar toggle button (`Preview`, SF Symbol e.g. `sidebar.right` or `eye`) visible when `page == .menu` (with keyboard shortcut such as `⌘⌥P`).
- Persist toggle state via `@AppStorage` (default `false` so first-time users see the uncluttered 2-column editor, or toggleable anytime).
- When enabled on `page == .menu`, render `MenuPreviewView` as the third column in `HSplitView`:
  - `MenuLayoutView` (`minWidth: 240`)
  - `MenuInspectorView` (`minWidth: 260`)
  - `MenuPreviewView` (`minWidth: 250`, `idealWidth: 280`)

### 4.2 Preview Pane Structure (`MenuPreviewView`)

1. **Header & Context Controls**
   - Shows active **Menu Surface** (`Finder Window` or `Sidebar`).
   - For `.finderWindow`: compact scenario picker (6 scenarios) + optional extension text field shown only for `.singleFile` / `.multipleFiles` (placeholder e.g. `swift, md`).
   - For `.sidebar`: if `!config.settings.enableSidebarMenu`, shows an inline notice explaining that the Sidebar menu is currently turned off.
2. **Context Menu Card**
   - macOS popover/menu-styled surface (`RoundedRectangle`, subtle border & shadow, compact row height matching native context menu density).
   - Renders `snapshot.nodes` using existing `MenuItemPresentation` localization and `IconSpec` rendering (SF Symbol / App Icon / none).
   - Separators render as hairline dividers.
   - `Menu Group` and multi-template `New File` rows render with a disclosure chevron and expand/collapse inline (expanded by default or toggleable).
   - Clicking any actionable row calls `onSelectMenuItem(menuItemID)` to highlight it in `MenuLayoutView` and focus its configuration in `MenuInspectorView`.
   - Empty state when `snapshot.nodes.isEmpty` (e.g., “No menu items appear in this context.”).
3. **Hidden Items Disclosure (Default Collapsed)**
   - `DisclosureGroup("Hidden Items (\(hiddenItems.count))")` shown when `!hiddenItems.isEmpty`.
   - Each row displays the item title (with parent group prefix if nested) and localized reason; clicking a row also selects that item in `MenuLayoutView` / `MenuInspectorView` so the user can fix its rule or re-enable it in one click.

---

## 5. Verification Plan

- **Unit tests (`RightlyCoreTests`)**:
  - Verify `MenuPreviewScenario` synthesizes expected `SelectionContext` for all 6 scenarios + extension normalization (`.SWIFT` → `swift`, empty/whitespace → `""`).
  - Verify `MenuResolutionEngine.preview(...)` produces the exact same `ResolvedMenuSnapshot` as `resolve(...)`.
  - Verify each `HiddenMenuItemReason` case: disabled item, background vs file/folder mismatch, single vs multiple count mismatch, extension mismatch, empty `Menu Group`, `New File` with 0 enabled templates, depth limit, and `enableSidebarMenu == false`.
- **Host App build & UI check**:
  - Build macOS app target via `xcodebuild` / `swift test`.
  - Verify toggling preview on/off, switching `Finder Window` ↔ `Sidebar`, editing an item’s `Selection Context` rule, and clicking a preview/hidden item to jump to its inspector.
