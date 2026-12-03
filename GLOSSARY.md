# Finder Context Menu Manager

A lightweight, native macOS utility that lets users customize, organize, and extend the Finder right-click context menu.

## Language

**Host App**:
The standalone macOS application that owns user configuration, the menu editor interface, onboarding, and diagnostics. It does not need to stay running in the background.
_Avoid_: Main window, client, container

**Finder Extension**:
The FinderSync system extension embedded inside the **Host App** that renders configured items inside Finder's right-click menu and handles zero-IPC clipboard actions.
_Avoid_: Plugin, Finder plugin, hook

**Action Helper**:
The on-demand, non-sandboxed background executable managed by `launchd` that receives action requests from the **Finder Extension** and executes file, app-launch, or script operations outside the App Sandbox, exiting when idle.
_Avoid_: Daemon, background service, worker, runner

**Action**:
A single executable operation exposed as a **Menu Item**, either built-in or user-defined.
_Avoid_: Command, tool, feature, shortcut

**Built-in Action**:
An **Action** shipped with the app out of the box (such as creating a file, copying a path, or opening a folder in a terminal).
_Avoid_: Default command, preset

**Custom Action**:
A user-authored **Action** backed by a shell script, AppleScript, or external application launch.
_Avoid_: User script, macro, plugin

**Menu Item**:
An entry placed in the **Menu Layout** that either invokes an **Action**, opens a nested **Menu Group**, or acts as a visual separator.
_Avoid_: Entry, button, option

**Menu Group**:
A named submenu container in the **Menu Layout** that groups related **Menu Items**.
_Avoid_: Folder, category, section

**Menu Surface**:
The Finder location where a context menu is invoked: either the **Finder Window** (folder background or selected items) or the **Sidebar** (left navigation pane items such as Favorites and Locations).
_Avoid_: Tab, pane, area, target zone

**Menu Layout**:
The ordered tree of **Menu Items** and **Menu Groups** that defines what appears in a **Menu Surface**'s context menu. Rightly maintains separate **Menu Layouts** for the Finder Window and the Sidebar.
_Avoid_: Menu config, menu tree, menu bar

**Selection Context**:
The Finder state at the moment of right-click (empty directory background, single file, multiple files, folder, or file extension match) used to decide which **Menu Items** are visible in the Finder Window **Menu Layout**.
_Avoid_: Trigger condition, filter, target state

**File Template**:
A reusable file blueprint used by the new-file **Built-in Action** to create a pre-populated or typed file in the target Finder directory.
_Avoid_: Boilerplate, stub, preset file
