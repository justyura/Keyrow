# Keyrow

English | [简体中文](README.zh-CN.md)

Drive your Mac with Vim-style keys. Press a shortcut, type the label that appears next to a button,
link or field, and Keyrow clicks it; scroll any pane with `hjkl`, `d`/`u` and `gg`/`G`. Free and
open source, no mouse required.

![Keyrow demo: clicking a button by its label, scrolling with d / u / gg, and search](docs/demo.gif)

<sub>Clicking mode (type `DW` to press Reply), scrolling mode (`d`, `u`, `gg`) and search mode (type
`sett`, ↩). Recorded on [docs/demo-page.html](docs/demo-page.html).</sub>

Keyrow deliberately does one job. It does not manage windows, run a hotkey daemon, remap keys or
provide an application launcher. Use [yabai](https://github.com/koekeishiya/yabai) for window
management and [skhd](https://github.com/koekeishiya/skhd) for global hotkeys, as independent tools.

## Features

- **Clicking mode** – labels clickable elements of the frontmost app, including windows, the menu
  bar and menu bar extras. Hold ⇧ for right click, ⌘ for double click, ⌥ for middle click, or ⌃ to
  only move the cursor.
- **Search mode** – type part of an element's name, ↑/↓ (or ⌃N/⌃P) to pick, ↩ to click.
- **Scrolling mode** – scroll areas get numbers; `hjkl` scrolls smoothly while held (⇧ = dash,
  with inertia on release), `d`/`u` scrolls half a page, `gg`/`G` jumps to top/bottom, and Space
  pages down. Digits, Tab and arrows switch areas.
  Apps that expose no scroll areas to accessibility (WeChat 4, for one) scroll as a whole window,
  and an app that hid its last window yields to the window you can see.
- Automatic click, chain clicks, three label themes, adjustable labels and label character set.
- Fast vs. exhaustive browser labels, per-app overrides and ignored apps.
- Launch at login, optional menu bar icon, sound effects, English and Chinese UI.

## Default shortcuts

| Mode      | Shortcut            |
|-----------|---------------------|
| Clicking  | ⌃⌥⇧⌘J (Hyper+J)     |
| Search    | ⌥K                  |
| Scrolling | ⌥J                  |

Shortcuts can be changed in Settings. Modifier-only shortcuts are supported, including
side-specific modifiers such as right ⌘. Keyrow does not create Hyper itself; use your existing
keyboard remapper if you keep the default Hyper+J binding.

### Triggering from skhd

A running Keyrow accepts three commands. Each toggles the corresponding mode:

```bash
~/Applications/Keyrow.app/Contents/MacOS/Keyrow --clicking
~/Applications/Keyrow.app/Contents/MacOS/Keyrow --search
~/Applications/Keyrow.app/Contents/MacOS/Keyrow --scrolling
```

For example, in `~/.config/skhd/skhdrc`:

```skhd
ctrl + alt - j : ~/Applications/Keyrow.app/Contents/MacOS/Keyrow --clicking
alt - k : ~/Applications/Keyrow.app/Contents/MacOS/Keyrow --search
alt - j : ~/Applications/Keyrow.app/Contents/MacOS/Keyrow --scrolling
```

## Install

Download `Keyrow.zip` from the [latest release](https://github.com/justyura/Keyrow/releases/latest),
unzip it and move `Keyrow.app` to `~/Applications` or `/Applications`. Releases are not notarized:
the first time, right-click the app and choose **Open**, or run
`xattr -dr com.apple.quarantine ~/Applications/Keyrow.app`.

Or let the script do it (it downloads the latest release, or builds from source with `--build`):

```bash
git clone https://github.com/justyura/Keyrow.git && Keyrow/install.sh
```

The script installs `~/Applications/Keyrow.app`, enables launch at login and starts Keyrow. It does
not install yabai, skhd or any other tool.

On first launch grant **Accessibility** access in System Settings → Privacy & Security. Screen
Recording permission is not needed.

## Build

Requires Xcode 16+ and [xcodegen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
make build     # Release build
make test      # non-invasive logic self-tests
make install   # build, copy to ~/Applications and launch
```

Builds are signed ad-hoc by default. macOS ties the Accessibility permission to the signature, so
an ad-hoc build needs the permission granted again after each rebuild. To keep it, sign with your
own Apple Development certificate: put your team ID in an untracked `Local.mk`:

```make
TEAM := ABCDE12345
```

Maintainers cut a release from a clean, committed tree with `make release VERSION=0.2.0`: it builds
the app stamped with that version (always signed ad-hoc, so no certificate details ship), tags HEAD
`v0.2.0`, pushes the tag and publishes the zip with gh.

## Layout

```
Keyrow/
  App/            application entry, CLI commands, AppDelegate, self-tests
  Core/           settings, shortcuts, event tap, mouse simulation, labels
  Accessibility/  AXElement wrapper and AX tree scanner
  Modes/          clicking / search / scrolling state machine
  Overlay/        transparent per-screen label windows
  Settings/       SwiftUI settings window
```

## Debugging

Keyrow appends diagnostics (activation, scan timings and element counts) to
`~/Library/Logs/Keyrow.log`.

For a read-only scroll-area scan of a running app:

```bash
~/Applications/Keyrow.app/Contents/MacOS/Keyrow --scan-scroll com.apple.Safari
```

## Not implemented

- Window management, global hotkey daemon, key remapping and application launching
- Mission Control window selection
- Keyboard input source override (labels are matched against the current layout)

## License

[MIT](LICENSE)
