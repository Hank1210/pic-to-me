# Pic to me

<p align="center">
  <img src="https://github.com/Hank1210/pic-to-me/releases/download/v1.0.0/Pic-to-me-icon.png" width="160" alt="Pic to me app icon">
</p>

<p align="center"><strong>Crop. Scale. Rename.</strong></p>

A native macOS app for the small jobs with images: crop one, resize a hundred, give them all sensible names.

The app needs no account and no subscription, and it does not connect to the internet. The content of your original
images is never changed.

Pic to me is the sister app of [Paper to me](https://github.com/Hank1210/paper-to-me) and
[PDF to me](https://github.com/Hank1210/pdf-to-me).

## Features

### Crop and resize

- **Open anything common.** JPG, PNG, HEIC, WebP, TIFF and GIF, by drag and drop, with ⌘V or with "Open With".

- **Crop** freely or in 1:1, 4:5, 3:2, 16:9 or 1.91:1, landscape or portrait. Rotate in steps of 90°.

- **Resize** by width, height or percent, or with one click to 2400, 1920, 1200, 1080, 800 or 400 pixels. You can save
  your own presets.

- **Save as JPG, PNG, HEIC or WebP.** The app shows the expected file size before you save.

- **Location removed.** By default, saved copies contain no metadata such as the place where a photo was taken.

- **Zoom in** to check details while you crop or resize an image.

### Many images at once

- **Resize a whole folder.** Drop several images or a folder. Images that are already smaller are not enlarged.

- **Rename with patterns** such as `{date}-{number}`, and with find and replace, letter case and more. The list shows
  every new name before anything happens, and conflicts are marked in red. Patterns can be saved as templates.

- **Undo.** ⌘Z restores all names after a rename. The last rename can be undone even after you restart the app, as
  long as the files have not changed.

- **Both in one step.** Save resized copies under new names and leave the originals as they are.

### In the Finder

Right-click images or folders and look under "Services":

- **Resize with Pic to me** saves copies in the last used size, without opening a window.

- **Rename with Pic to me** opens the rename list with the selected files.

If the entries are missing, turn them on in System Settings → Keyboard → Keyboard Shortcuts → Services.

### Your workspace

- **One window.** Recent images on the left, your image in the middle, all settings for the current task on the right.
  Both sides can be hidden.

- **Your toolbar.** Choose View → Customize Toolbar to move or remove buttons.

- **Previous design.** If you prefer the old window, turn off "New design" in the settings (⌘,).

### Safe by design

- **Images are saved as copies.** Only batch renaming touches the files themselves, and only their names.

- **Nothing is overwritten.** If a name is taken, a saved copy gets a number, and a rename does not start.

### Languages

German and English user interface. The app follows the language of your Mac; you can choose another one in the settings
(⌘,).

## Requirements

- A Mac with macOS 14 or later. The app runs natively on Apple silicon and Intel.

## Installation

Pic to me is only available as a free community build. It is not notarized by Apple and not available in the App
Store.

1. Download `Pic-to-me-<version>-Community-macOS.zip` and the matching `.sha256` file from
   [GitHub Releases](https://github.com/Hank1210/pic-to-me/releases).
2. Check the download in Terminal, in the folder that contains both files:

   ```sh
   shasum -a 256 -c Pic-to-me-<version>-Community-macOS.zip.sha256
   ```

   Terminal must report `OK`. Do not install the app if the check fails.
3. Unpack the zip and move "Pic to me" into Applications.
4. Open the app. macOS blocks it the first time; see [If macOS does not open the app](#if-macos-does-not-open-the-app).

### If macOS does not open the app

The first time you open the app, macOS usually shows this message:

> Apple could not verify "Pic to me" is free of malware that may harm your Mac or compromise your privacy.

This does not mean that malware was found. Apple has not checked the app because it is not notarized. To open it anyway:

1. Click "Done" in the message, not "Move to Trash".
2. Open System Settings → Privacy & Security and scroll down to "Security".
3. Next to the note about "Pic to me", click "Open Anyway" and confirm with your password or Touch ID.
4. If the message appears again, click "Open Anyway" there.

German instructions / Deutsche Anleitung: [COMMUNITY_INSTALLATION.md](COMMUNITY_INSTALLATION.md#wenn-macos-die-app-nicht-öffnet).

Step-by-step instructions, including updating and uninstalling, are in
[COMMUNITY_INSTALLATION_EN.md](COMMUNITY_INSTALLATION_EN.md) (German: [COMMUNITY_INSTALLATION.md](COMMUNITY_INSTALLATION.md)).

There is no automatic updater. New versions are published on GitHub Releases; changes are listed in
[CHANGELOG.md](CHANGELOG.md).

## Privacy and security

- **No network connections.** The app runs in the macOS sandbox without permission to use the network.

- **Only folders you allow.** The app can write only to folders that you open in it or allow when it asks.

- **What is stored.** The app keeps your settings, the folders you allowed, and the old and new file names of the last
  rename so that it can be undone. macOS keeps the list of recently opened images for the app; "Clear List" in the
  sidebar empties it. The app stores no images and writes no log.

## Building from source

The project is a Swift package without an Xcode project. It requires Xcode. The window framework comes from
[ToMeKit](https://github.com/Hank1210/to-me-kit), the package shared by the to-me apps. The only third-party component, the
encoder of libwebp, is included as source code; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

```sh
swift test
./build-app.sh
open "build/Pic to me.app"
```

`./Scripts/make-release.sh` runs the tests, builds the app and creates the release zip file with its `.sha256` file
in `build/`.

| Path | Contents |
| --- | --- |
| `Sources/ImageEngine/` | Image logic without user interface: loading, cropping, resizing, saving |
| `Sources/CWebP/` | Encoder of libwebp, unmodified source code |
| `Sources/RenameEngine/` | Rename logic without user interface: patterns, conflict check, renaming, undo |
| `Sources/PicToMeApp/` | User interface and Finder services |
| `Scripts/make-icon.swift` | Draws the app icon during the build |
| `Scripts/update-libwebp.sh` | Updates the libwebp source code; not needed for building |
| `Scripts/make-release.sh` | Creates the release zip file and its checksum |

## Contributing

Issues and pull requests are welcome. Please keep the logic in the two engine modules with tests, and never attach
private photos.

## License

[MIT](LICENSE)
