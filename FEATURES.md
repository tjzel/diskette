# Features

- **Menu bar disk fullness indicator**: Displays a 3.5" floppy diskette icon whose label area fills bottom-to-top alongside the fullness percentage in the macOS menu bar, without appearing in the Dock.
- **High-usage visual alerts**: Tints the diskette fill amber at the soft warning threshold (default 80%) and tints the icon and percentage red at the hard warning threshold (default 95%).
- **Threshold warning notifications**: Sends native macOS notifications when disk fullness crosses the soft warning (default 80%) or hard warning (default 95%) threshold, with customizable thresholds, independent escalation from soft to hard, and cooldown protection against repeated alerts when usage oscillates around a threshold.
- **Detailed space breakdown**: Dropdown menu showing total, used, purgeable, and available space for the selected volume.
- **Dual APFS usage metrics**: Toggle in the dropdown between Finder-style fullness (counts purgeable space as available) and strict fullness (excludes purgeable space), with both figures visible in the breakdown.
- **Selectable mounted volumes**: Lists mounted user-visible volumes in the dropdown and lets the user choose which volume drives the menu bar indicator, falling back to the boot volume if an external volume is ejected.
- **Low-impact adaptive polling**: Refreshes once per minute up to 20% host CPU usage, then throttles linearly down to once every 10 minutes as CPU usage reaches 100%.
- **On-demand and lifecycle refreshes**: Refreshes immediately when opening the menu, clicking Refresh, mounting/unmounting a volume, or waking from sleep.
- **Persistent preferences**: Remembers the selected metric mode, target volume, and custom warning thresholds across launches.
- **Launch at Login**: Optional toggle in the dropdown menu to start Diskette automatically when logging in to macOS.
