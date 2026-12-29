# Installing Pic to me Community

[Deutsche Fassung](COMMUNITY_INSTALLATION.md)

Pic to me is free and only available as a community build. It is ad hoc signed and not notarized by Apple, so macOS
shows a security warning the first time you open it.

Requirements: a Mac with macOS 14 or later, with Apple silicon or Intel.

## Check the download

1. From the same [GitHub release](https://github.com/Hank1210/pic-to-me/releases), download the zip file
   `Pic-to-me-<version>-Community-macOS.zip` and the `.sha256` file with the same name.
2. Open Terminal, go to the download folder and check the archive, for example for 1.2.1:

   ```sh
   cd ~/Downloads
   shasum -a 256 -c Pic-to-me-1.2.1-Community-macOS.zip.sha256
   ```

3. Terminal must report `OK`. Do not install the app if the check fails.

## Install

1. Unpack the zip file.
2. Drag "Pic to me" into the Applications folder.
3. Double-click the app. macOS blocks it the first time; the next section shows what to do.

## If macOS does not open the app

The first time you open the app, macOS usually shows this message:

> Apple could not verify "Pic to me" is free of malware that may harm your Mac or compromise your privacy.

This does not mean that malware was found. Apple has not checked the app because it is not notarized. To open it anyway:

1. Click "Done" in the message, not "Move to Trash".
2. Open System Settings → Privacy & Security and scroll down to "Security".
3. Next to the note about "Pic to me", click "Open Anyway" and confirm with your password or Touch ID.
4. If the message appears again, click "Open Anyway" there.

On macOS 14 there is a shorter way: in Applications, Control-click "Pic to me", choose "Open" and confirm with "Open"
again.

Only allow the app if you downloaded it from the project's GitHub page and the checksum matches.

## First start

The app needs no setup and no account. Drop an image on the window, or press ⌘V to paste one.

macOS only lets the app write to folders that you allow. The first time you save next to an original or rename files,
the app may ask for access to that folder. Choose the suggested folder and click "Allow". It is remembered.

After the first start, right-click an image in the Finder to find "Resize with Pic to me" and "Rename with Pic to me"
under "Services". If they are missing, turn them on in System Settings → Keyboard → Keyboard Shortcuts → Services.

## Update

There is no automatic updater. New versions are published on GitHub Releases.

1. Quit Pic to me with ⌘Q.
2. Check and unpack the new version as described above.
3. Drag "Pic to me" into Applications and replace the old app.
4. macOS may ask you to allow the app again as described under "If macOS does not open the app", because every community build has a new
   signature. For the same reason, the app may ask for access to your folders again.

## Uninstall

1. If you want to empty the list of recent images, click "Clear List" in the sidebar of the app first. macOS keeps this
   list, not the app.
2. Quit Pic to me and move the app from Applications to the Trash.
3. To remove the app's data as well, delete this folder in the Finder:
   `~/Library/Containers/io.github.pictome.app` (the Finder may show it as "Pic to me").

Your images are not affected.

## Build it yourself

Instead of downloading the community build, you can build the app from source. See
[Building from source](README.md#building-from-source) in the README.
