# 0001. Lightweight Three-Process & Read/Write-Split IPC Architecture

Status: accepted

We split runtime responsibilities across three minimal components—a non-resident **Host App** (configuration/UI only, 0 MB when closed), a sandboxed **Finder Extension** (pure in-memory menu construction and zero-IPC clipboard actions), and an on-demand non-sandboxed **Action Helper** (`SMAppService.agent` LaunchAgent without `RunAtLoad`, exiting to 0 MB when idle)—connected via an App Group config file + Darwin Notification for reads and `<AppGroupID>.<suffix>` XPC Mach Service for action execution.

## Considered Options

- **Menu-bar resident Host App**: Rejected because keeping an AppKit/SwiftUI GUI process alive consumes 25–50 MB of idle memory, requires menu-bar presence, and lacks clean sandbox-crossing IPC (`DistributedNotificationCenter` strips `userInfo` from sandboxed extensions; Unix Domain Sockets hit the 104-byte path limit).
- **Custom URL Scheme + Job File (cold-launching Host App)**: Rejected as the primary path due to ~150–400 ms GUI cold-start latency and URL-scheme external injection surface.

## Consequences

- Finder right-click menu rendering (`menu(for:)`) runs 100% in memory (< 1 ms, zero disk I/O and zero IPC), while non-sandboxed actions cold-start **Action Helper** in ~10–30 ms and support arbitrary multi-selection payloads natively over XPC.
- Registering **Action Helper** via `SMAppService.agent` triggers a one-time macOS "Background Items Added" notification on first setup, which we accept as a deliberate trade-off for 0 MB idle memory and sub-80 ms action dispatch.
- All three targets must share the same `group.<reverse-dns>` App Group entitlement and embedded Developer ID Provisioning Profile.
