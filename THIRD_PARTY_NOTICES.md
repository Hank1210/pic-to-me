# Third-Party Notices

Pic to me is available under the [MIT License](LICENSE). This file lists the separately licensed components it uses.

## Bundled components

### libwebp 1.6.0

- Source: <https://chromium.googlesource.com/webm/libwebp>, release `v1.6.0`
- Copyright (c) 2010, Google Inc. All rights reserved.
- License: BSD 3-Clause ([`libwebp-COPYING.txt`](THIRD_PARTY_LICENSES/libwebp-COPYING.txt)), with an additional patent
  grant ([`libwebp-PATENTS.txt`](THIRD_PARTY_LICENSES/libwebp-PATENTS.txt))
- Used for: writing WebP images, which macOS can read but not write
- Only the encoder is included, in `Sources/CWebP/libwebp/`. The files are not modified. They are copied by
  `Scripts/update-libwebp.sh` from the official release archive, whose SHA-256 checksum is verified.

The app contains the license texts in `Contents/Resources/Licenses/`.

## Apple frameworks

Pic to me uses system frameworks supplied with macOS, including AppKit, SwiftUI, Core Image, Core Graphics, ImageIO and
UniformTypeIdentifiers. They are not bundled with the app. Their use is governed by Apple's applicable software license
terms.
