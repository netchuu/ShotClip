# ShotClip

I got tired of choosing between saving a screenshot and copying it. ⌘⇧3 saves a file, ⌃⌘⇧3 copies it,
and I always pressed the wrong one. ShotClip makes ⌘⇧3 and ⌘⇧4 do both: the file is saved as usual
and the image is on the clipboard right away, ready to paste.

It also keeps a history. Press ⌃⌥V (or click the menu bar icon) to see every screenshot, grouped by day.
Click one to copy it again, drag it into another app, or right-click to open it, show it in Finder or
trash it.

## How it works

ShotClip lives in the menu bar and watches the folder macOS saves screenshots to. It uses a kernel
file-system event, not a timer, so it does nothing until a new file shows up. When idle it uses
0% CPU and around 15 MB of memory.

- PNGs go on the clipboard as they are, with no re-encoding. TIFF is only made if an app asks for it.
- Thumbnails are downsampled with ImageIO and dropped when the history window closes.
- The ⌃⌥V hotkey uses the Carbon hotkey API, so no Accessibility permission is needed.
- It registers itself as a login item on first launch. You can turn that off in the `⋯` menu.

## Install

You need macOS 14 or later and the Xcode command line tools.

```sh
git clone https://github.com/netchuu/ShotClip.git
cd ShotClip
./install.sh
```

This builds a release binary, wraps it in `ShotClip.app`, signs it ad hoc and copies it to
`/Applications`.

Two optional macOS settings help a lot:

```sh
# Keep screenshots out of the Desktop
mkdir -p ~/Pictures/Screenshots
defaults write com.apple.screencapture location ~/Pictures/Screenshots

# Turn off the floating thumbnail. While it is on, macOS waits about 5 seconds before
# saving the file, so the copy is delayed by that much too.
defaults write com.apple.screencapture show-thumbnail -bool false

killall SystemUIServer
```

Restart ShotClip after you change the folder.

## Uninstall

Quit it from the `⋯` menu, then delete `/Applications/ShotClip.app`.

## Code

All the code is in `Sources/ShotClip`:

| File | What it does |
| --- | --- |
| `App.swift` | Menu bar item, history window, "Copied" toast |
| `ShotStore.swift` | Lists and watches the screenshot folder |
| `Clipboard.swift` | Writes images to the pasteboard |
| `Views.swift` | SwiftUI grid and toast views |
| `Support.swift` | Thumbnails, login item, global hotkey |
