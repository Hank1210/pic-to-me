# Pic to me

A native macOS app for quickly cropping and resizing images. Everything happens on your Mac: no account, no network
access, and the content of your original images is never changed. Batch renaming can
rename the files themselves, and undo that.

Sister app of [Scan to me](https://github.com/Hank1210/scan-to-me) and [PDF to me](https://github.com/Hank1210/pdf-to-me).

> **Status:** in early development. Single images can be opened, cropped, rotated, resized
> and saved as JPG, PNG or HEIC. Several images can be resized and renamed together.
> Finder quick actions are not built yet.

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
