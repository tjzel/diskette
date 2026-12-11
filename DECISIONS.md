# Architectural Decisions

## 1. Native AppKit (`NSStatusItem`) UI via Swift Package

- **Decision**: Build the UI layer with AppKit (`NSStatusItem`, `NSMenu`) inside a Swift Package (`Package.swift`) and package it as a `.app` bundle with `LSUIElement = true`, rather than using SwiftUI `MenuBarExtra` or an `.xcodeproj`.
- **Why**:
  - `NSStatusItem` provides direct pixel-level control over custom `NSImage` rendering for the 3.5" floppy diskette gauge, monospaced percentage layout, template/tint switching at warning thresholds, and `NSMenuDelegate.menuWillOpen` hooks.
  - A Swift Package avoids `.xcodeproj` merge noise, builds and tests cleanly from the CLI (`swift build`, `swift test`), and can be wrapped in a minimal `.app` bundle via a build script.
  - Setting `LSUIElement = true` keeps the app exclusively in the menu bar without a Dock icon or Cmd+Tab entry.

## 2. Rust Core (`staticlib`) + C FFI for Business Logic

- **Decision**: Implement disk state inspection, volume enumeration, fullness/pressure calculations, threshold alert evaluation, and CPU-load throttling in a Rust static library (`diskette-core`) exposed to Swift over a C ABI (`repr(C)` structs and functions).
- **Why**:
  - Separates platform/system-level data reads and pure state-machine logic from UI rendering, keeping the AppKit layer thin and focused on presentation and OS notification delivery.
  - Linking a static library (`.a`) embeds the Rust core directly into the app executable with no external `.dylib` distribution or runtime loader complexity.
  - Pure calculation and state-transition logic (percentage clamping, purgeable derivation, pressure thresholds, linear CPU throttling, notification cooldown/hysteresis) can be exhaustively unit-tested with `cargo test` using deterministic timestamps.

## 3. Dual APFS Metrics (`Finder` vs. `Strict`) with Menu Toggle

- **Decision**: Read both strict free space (`kCFURLVolumeAvailableCapacityKey` / `statfs`) and purgeable-inclusive available space (`kCFURLVolumeAvailableCapacityForImportantUsageKey`), compute purgeable space as `finder_available.saturating_sub(strict_available)`, display the user-selected metric in the menu bar, and show the full breakdown in the dropdown.
- **Why**:
  - On APFS, Finder and System Settings include purgeable space (local snapshots, caches, evicted cloud items) via `kCFURLVolumeAvailableCapacityForImportantUsageKey`, whereas `df` and write failures reflect strictly unallocated blocks (`kCFURLVolumeAvailableCapacityKey` / `statfs`).
  - Neither metric alone fits every situation: Finder mode matches macOS UI expectations, while Strict mode warns before builds, containers, or downloads hit out-of-space errors.
  - Supporting both with a persisted menu toggle and clamping inconsistencies (e.g. `available > total` or `strict_available > finder_available`) avoids misleading numbers without forcing a single interpretation. On non-APFS or read-only volumes where `kCFURLVolumeAvailableCapacityForImportantUsageKey` is unavailable, fall back to strict available bytes (`purgeable = 0`).

## 4. Single Coalesced 60-Second Poll with Linear CPU-Based Throttling

- **Decision**: Poll both strict and purgeable volume metrics together on a single timer starting at 60 seconds (for host CPU load <= 20%) and scaling linearly up to 600 seconds (at 100% CPU load), supplemented by immediate refreshes on menu open, manual Refresh, volume mount/unmount, and system wake. Pause polling while displays are asleep.
- **Why**:
  - Querying `kCFURLVolumeAvailableCapacityForImportantUsageKey` invokes macOS's `CacheDelete` (`deleted`) daemon over XPC. Polling it frequently causes CPU spikes and log noise, whereas a 60-second baseline keeps `CacheDelete` overhead minimal while avoiding cross-tier timestamp skew between two separate timers.
  - Reading host CPU tick counters via Mach `host_statistics(HOST_CPU_LOAD_INFO)` (`CPU_STATE_USER`, `CPU_STATE_SYSTEM`, `CPU_STATE_NICE`, `CPU_STATE_IDLE`) is an O(1) kernel call. Comparing consecutive snapshots measures average CPU utilization across the elapsed window without spawning extra wakeups or enumerating processes.
  - Holding a flat 60-second cadence up to 20% CPU load avoids slowing updates during normal light desktop activity, while scaling linearly above 20% (`t = clamp((cpu_load - 0.20) / 0.80, 0.0, 1.0)`, `interval_sec = 60 + 540 * t`) backs Diskette off smoothly down to 10 minutes during heavy workloads such as compilation. On-demand menu-open refreshes ensure the user still sees fresh figures whenever they check the dropdown.
  - Single-flight execution on a background queue guarantees slow `CacheDelete` responses never block the UI thread or queue overlapping requests.

## 5. Any Mounted Volume Selectable via `MNT_DONTBROWSE` Filtering

- **Decision**: Enumerate mounted volumes in Rust (filtering out hidden/system-internal mounts flagged with `MNT_DONTBROWSE` in `<sys/mount.h>`), expose them in the dropdown, persist the selected mount path, and automatically fall back to the boot volume (`/`) if the selected volume unmounts.
- **Why**:
  - Modern macOS mounts numerous internal APFS subvolumes (Preboot, VM, Update, Recovery) that are irrelevant to users; filtering by `MNT_DONTBROWSE` matches the set of user-facing volumes shown in Finder.
  - Observing `NSWorkspace.didMountNotification` and `didUnmountNotification` keeps the volume list current without extra polling and prevents stale/error states when external drives are ejected.

## 6. Floppy Diskette Gauge + Percentage in the Menu Bar (Variant B)

- **Decision**: Adopt Variant B from `designs/menubar-variants.svg`: a custom-drawn 3.5" floppy diskette outline (`~16x15 pt`) whose lower label window fills bottom-to-top proportionally to disk fullness, paired with a monospaced-digit percentage (`NSFont.monospacedDigitSystemFont`), totaling `~52 pt` width. Use template rendering in normal state, amber fill at the soft warning threshold (default 80%), and red icon + fill + text at the hard warning threshold (default 95%), redrawing only when displayed state changes.
- **Why**:
  - Visually distinct from the adjacent native macOS battery icon, immediately signaling disk storage while fitting the `Diskette` identity.
  - Compact enough for notched MacBook menu bars while keeping the percentage highly legible.
  - Monospaced digits prevent horizontal jitter as percentages change, and template rendering in normal state adapts automatically to light/dark menu bars.

## 7. Customizable Threshold Notifications with Cooldown and Hysteresis

- **Decision**: Evaluate threshold crossings in a Rust alert state machine with configurable soft (default 80%) and hard (default 95%) thresholds (enforcing `1 <= soft < hard <= 99`), a per-level cooldown window (default 30 minutes), and a small re-arm hysteresis band (2 percentage points). Deliver alerts in Swift via `UNUserNotificationCenter` when running inside a bundled `.app`.
- **Why**:
  - Keeping the same thresholds for both gauge tinting and notifications ensures visual state and alert state never contradict each other.
  - Tracking soft and hard alert states independently allows immediate escalation if fullness jumps from soft (80%) to hard (95%) without being blocked by a recent soft warning cooldown.
  - Combining a cooldown window with a 2% re-arm drop (e.g., must fall to <= 78% before re-triggering 80%) prevents notification spam when active builds or downloads oscillate around a boundary.
  - Guarding `UNUserNotificationCenter.current()` behind a valid `Bundle.main.bundleIdentifier` check avoids runtime crashes when running the bare executable during local CLI testing (`swift run`), while delivering native Notification Center banners from `Diskette.app`.

## 8. Launch at Login via `SMAppService.mainApp`

- **Decision**: Implement Launch at Login using `SMAppService.mainApp` (`ServiceManagement.framework`, macOS 13+), behind a `LoginItemControlling` protocol and guarded by `Bundle.main.bundleIdentifier != nil`. Surface `requiresApproval` status by directing the user to `SMAppService.openSystemSettingsLoginItems()`.
- **Why**:
  - `SMAppService.mainApp` is Apple's modern, zero-helper-bundle API for registering a bundled `.app` as a Login Item without installing legacy `~/Library/LaunchAgents` plists.
  - Abstracting `SMAppService` behind `LoginItemControlling` keeps toggle/approval/unbundled transitions unit-testable in `swift test`.
  - Guarding on `Bundle.main.bundleIdentifier != nil` disables the toggle gracefully during bare CLI runs (`swift run`) while enabling it inside the signed `Diskette.app` bundle.

## 9. Generated App Icon (`AppIcon.icns`) from Editable SVG

- **Decision**: Maintain the app icon source as `designs/app-icon.svg` (reusing the Variant B 3.5" floppy silhouette inside a macOS squircle) and generate `Contents/Resources/AppIcon.icns` at bundle time in `scripts/build-app.sh` using built-in `qlmanage`, `sips`, and `iconutil`.
- **Why**:
  - Keeps a single editable vector source in Git instead of committing binary `.icns` blobs that drift out of sync with design updates.
  - Relies exclusively on stock macOS command-line tools with zero third-party build dependencies.
