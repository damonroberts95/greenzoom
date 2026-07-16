# greenzoom

Makes the green traffic-light button on macOS windows **toggle maximize** instead of entering fullscreen.

- **Click** the green button → the window fills the screen's visible frame (respects the menu bar and Dock)
- **Click again** → the window is restored to its previous size and position (or shrinks to 65% centered if the previous size is unknown)
- **Option-click** → native fullscreen (the original plain-click behavior)

No app to install, no menu bar icon — a single ~60 KB daemon built from one Swift file.

## How it works

A `CGEventTap` inspects left mouse clicks. When a click lands on an element whose Accessibility subrole is `AXFullScreenButton` (the green button), the event is swallowed and the window is resized directly through the Accessibility API. Whether a window counts as "already filled" is decided by coverage (>88% of the screen's visible frame) rather than exact frame equality, because many apps clamp the sizes they're given — terminals round to their cell grid, for example.

Windows that are in native fullscreen are left alone, so the green button still exits fullscreen normally.

## Requirements

- macOS 12 or later (tested on macOS 15 Sequoia)
- Xcode Command Line Tools (`xcode-select --install`) to build

## Install

```sh
git clone https://github.com/damonroberts95/greenzoom.git
cd greenzoom
./install.sh
```

The script builds the binary, installs a LaunchAgent (`io.greenzoom`) so the daemon starts at login, and starts it.

**Then grant Accessibility permission** — the daemon can't see or move windows without it:

1. Open System Settings → Privacy & Security → Accessibility
2. Click **+**, add the `greenzoom` binary from the repo directory, and enable it
3. The daemon relaunches automatically within ~10 seconds

Check it's running:

```sh
tail /tmp/greenzoom.log   # want: "greenzoom: active."
```

## Uninstall

```sh
./uninstall.sh
```

Removes the LaunchAgent and stops the daemon. Remove the repo directory and the Accessibility entry manually.

## Troubleshooting

- **Nothing happens on click** — check `/tmp/greenzoom.log`. If it says the daemon needs Accessibility permission, grant it (see above).
- **It stopped working after rebuilding** — an ad-hoc-signed binary gets a new signature on every build, which invalidates the Accessibility grant. Remove the `greenzoom` entry in System Settings → Privacy & Security → Accessibility (− button) and re-add it. Toggling the existing entry off and on is not enough.
- **Diagnosing toggle decisions** — run with `--verbose` (edit the plist's `ProgramArguments` or run the binary manually) to log every toggle's window frame, target frame, and coverage ratio.

## License

MIT
