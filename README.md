# Pic to me

A native macOS app for quickly cropping and resizing images. Everything happens on your Mac: no account, no network
access, and the content of your original images is never changed. Batch renaming can
rename the files themselves, and undo that.

Sister app of [Scan to me](https://github.com/Hank1210/scan-to-me) and [PDF to me](https://github.com/Hank1210/pdf-to-me).

> **Status:** in early development. Single images can be opened, cropped, rotated, resized
> and saved as JPG, PNG or HEIC. Several images can be resized and renamed together.

## Finder

Right-click images or folders in the Finder and look under "Services":

- **Resize with Pic to me** saves copies in the last used size, without opening a window.
- **Rename with Pic to me** opens the rename list with the selected files.

The entries appear once the app is in your Applications folder and has been opened. If they are missing, turn them on in
System Settings › Keyboard › Keyboard Shortcuts › Services.

## Building

Requires macOS 14 or later and Xcode.

```sh
swift test
./build-app.sh
open "build/Pic to me.app"
```

`ImageEngine` contains all image logic and has no user interface, so other apps can use it as a Swift package.

## License

[MIT](LICENSE)
