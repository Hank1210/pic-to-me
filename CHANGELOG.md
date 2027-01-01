# Changelog

All notable user-facing changes to Pic to me are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and version numbers follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.3.0] - 2027-01-01

### Added

- New menu "to-me Family": opens the other to-me apps on your Mac, also the ones inside Utility to me. If an app is
  missing, "Learn More" opens its page on GitHub in your browser.

## [1.2.3] - 2027-01-01

### Changed

- The floating bar for cropping is opaque and stands out more clearly from the canvas.
- The window framework now comes from [ToMeKit](https://github.com/Hank1210/to-me-kit), the package shared by the to-me
  apps.

### Fixed

- The sidebar and the inspector are no longer cut off when you make the window of the new design smaller.

## [1.2.2] - 2026-12-31

### Changed

- The start view of the new design shows the app icon, the name and the tagline, like the other to-me apps.

### Added

- `PRIVACY.md` describes what the app stores on your Mac.

## [1.2.1] - 2026-12-29

### Fixed

- The settings window of the new design no longer keeps the height of the previous tab, which could cut off options.
- In the settings of the new design, a long name of the fixed folder is shortened instead of wrapping onto several lines.

## [1.2.0] - 2026-12-28

### Added

- New window design, turned on by default: recent images in a sidebar, the image in the middle, the settings of the
  current task in an inspector on the right, and a status bar with the image size. To go back to the previous design,
  turn off "New design" in the settings (⌘,).
- Zoom in the new design: with the trackpad, the controls in the status bar or ⌘+, ⌘− and ⌘9 (fit in window).
- Recent images in the sidebar. The list is kept by macOS; "Clear List" empties it. Only images opened one at a time are
  added.
- The toolbar of the new design can be customized with View → Customize Toolbar. The task switch and the main button
  always stay visible.

### Changed

- In the new design the settings are split into the tabs "General" and "Saving".
- The window of the new design is at least 1100 × 640 points in size.

### Fixed

- Images dragged from the Finder are opened as files again. Before, they could be treated like pasted images: the tasks
  "Resize", "Rename" and "Resize + Rename" stayed disabled, and only the first of several images was opened.
- Images without a file, for example pasted screenshots or images dragged from a browser, can now be resized with the
  "Resize" task right away. Choosing "Resize" before you paste an image is kept.
- After you save such an image, "Rename" and "Resize + Rename" work with the saved copy. Before, they stayed disabled.
- The window opens again after the app was ended unexpectedly, for example by a crash or "Force Quit" while it was in the
  background. Before, the app could start without showing its window.

### Known limits

- The new design has not been tested on macOS 14 yet. If something does not work there, turn off "New design" in the
  settings (⌘,).

## [1.1.0] - 2026-12-27

### Added

- Save images as WebP: single images, many at once, in your own presets and with the Finder services. Transparency is
  kept, and metadata such as the location is removed by default, as with the other formats.
- The app now contains the encoder of libwebp 1.6.0. Its license texts are included in the app and listed in
  [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- Choose the language of the app in the settings (⌘,): same as system, German or English.
- The start screen shows the app icon and the tagline "Crop. Scale. Rename."

### Changed

- The additions to file names when resizing and cropping, such as `-1200px`, can be turned off in the settings.
- The settings can also be opened from the bar at the top of the window.
- The tasks Crop, Resize, Rename and Resize + Rename are always visible at the top of the window and in the new "Task"
  menu. You can choose one before you open an image, also for a single image, and switch later.
- "Start Over" (⌘N) closes the image or list so that you can begin with a new one.
- "Reset" now also works after cropping: it brings back the whole image. ⌘Z restores the crop.

### Fixed

- On Macs set to a language other than German or English, menus and dialogs from macOS are now in English like the rest
  of the app, not in German.

### Known limits

- WebP allows at most 16383 pixels per side. The app shows a message if an image is larger.
- If you choose to keep metadata, WebP files contain EXIF and location data, but no IPTC data such as captions.

## [1.0.0] - 2026-12-26

### Added

- Open JPG, PNG, HEIC, WebP, TIFF and GIF images by drag and drop, from the clipboard or with "Open With".
- Crop freely or with fixed aspect ratios, and rotate.
- Resize by width, height, percent or preset, with your own presets.
- Save copies as JPG, PNG or HEIC with a size estimate. Metadata such as the location is removed by default.
- Resize many images or a whole folder at once.
- Rename many images with patterns, live preview, conflict check, templates and undo.
- Finder services to resize or rename selected images.
- German and English user interface.
