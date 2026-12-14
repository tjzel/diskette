# Diskette

<p align="center">
  <img src="designs/app-icon.png" alt="Diskette app icon" width="128" height="128" />
</p>

A lightweight macOS menu bar app that shows disk fullness as a 3.5" floppy diskette gauge + percentage, with a Rust core for fast, low-overhead volume and CPU reads and a native AppKit UI.

See [FEATURES.md](FEATURES.md) for the feature list and [DECISIONS.md](DECISIONS.md) for architectural rationale.

## Requirements

- macOS 13 or later
- Xcode / Swift toolchain (`swift`)
- Rust toolchain (`cargo`, `rustc`)

## Install from Source

1. Clone the repository:

```bash
git clone https://github.com/tjzel/diskette.git
cd diskette
```

2. Build the release `.app` bundle (compiles the Rust static library, links the Swift AppKit executable, generates `AppIcon.icns`, and ad-hoc signs the bundle):

```bash
./scripts/build-app.sh
```

3. Copy `Diskette.app` to `/Applications` and launch it:

```bash
rm -rf /Applications/Diskette.app
cp -R build/Diskette.app /Applications/Diskette.app
open /Applications/Diskette.app
```

4. Optional: click the Diskette icon in the menu bar and enable **Launch at Login** (so macOS registers `/Applications/Diskette.app` via `SMAppService`).

## Running Tests

```bash
cargo test --manifest-path rust/diskette-core/Cargo.toml
swift test
```

## Updating

Pull the latest changes, rebuild, quit the running instance from the menu bar (**Quit Diskette**), and copy the updated bundle into `/Applications`:

```bash
git pull
./scripts/build-app.sh
rm -rf /Applications/Diskette.app
cp -R build/Diskette.app /Applications/Diskette.app
open /Applications/Diskette.app
```

## License

This project is released into the public domain under [The Unlicense](LICENSE).
