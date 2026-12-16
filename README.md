# Keyrow

English | [简体中文](README.zh-CN.md)

Drive your Mac with Vim-style keys. Press a shortcut, type the label next to any button or link to
click it, and scroll any pane with `hjkl`. Works everywhere, no mouse needed.

![Keyrow demo](docs/demo.gif)

## Features

- **Click** (⌃⌥⇧⌘J): every clickable element gets a label; type it to click. Hold ⇧ to right
  click, ⌘ to double click.
- **Search** (⌥K): type part of a button's name, then press 1–9 to click a numbered match (or ↩
  for the first).
- **Scroll** (⌥J): `hjkl` to scroll, `d`/`u` for half a page, `gg`/`G` for top and bottom.

Shortcuts can be changed in Settings. Keyrow runs entirely on your Mac and never connects to the
network.

## Install

Requires macOS 14 or later on Apple silicon.

1. Download `Keyrow.dmg` from the [latest release](https://github.com/justyura/Keyrow/releases/latest).
2. Open it and drag Keyrow into Applications.
   If macOS says it cannot verify Keyrow, open System Settings → Privacy & Security and click
   **Open Anyway** (once).
3. On first launch, allow Keyrow under System Settings → Privacy & Security → Accessibility.

To build from source: `make install` (needs Xcode and `brew install xcodegen`).

## License

[MIT](LICENSE)
