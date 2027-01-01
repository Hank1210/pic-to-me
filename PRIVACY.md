# Privacy

Pic to me works entirely on your Mac. It has no account, no analytics, no advertising, no telemetry and no server
operated by the developers.

## No network connections

The app does not connect to the internet. It runs in the macOS sandbox without permission to use the network. It does
not check for updates and does not send crash reports.

The "to-me Family" menu looks for the other to-me apps only on your Mac. If one is missing, "Learn More" opens its page on
GitHub in your default browser, and only when you click it.

## Your images

- **Only what you open.** The app can read only the images and folders you open in it. To save next to the original or
  to rename files, it asks once for access to the folder and remembers it.
- **The original is not overwritten.** Edited images are saved as a new file. Only renaming changes your files, and it
  changes the name, not the contents.
- **No copies elsewhere.** The app keeps no copies of your images. Pasted images stay in memory until you save them.

## Metadata in photos

Photos can contain the place where they were taken, the date, the camera and other details.

- **Saved copies.** By default, the app removes these details from every copy it saves. If you turn off "Remove
  metadata", the place, date, camera and descriptions stay in the copy.
- **Renamed files.** Renaming does not change the contents. All metadata stays, also in renamed copies.

What is visible in the image itself is never removed automatically.

## Data stored on your Mac

The app stores its data in its own sandbox folder, `~/Library/Containers/io.github.pictome.app/`.

| What | Where | Contents |
| --- | --- | --- |
| Settings | managed by macOS, in the sandbox folder | Options for saving and renaming, your own size presets and rename templates, the folders you allowed or chose, and the language and design. |
| Last rename | `Data/Library/Application Support/Pic to me/last-rename.json` in the sandbox folder | The old and new paths of the files in the last rename, with their size and modification date, so that it can be undone. Replaced by the next rename and deleted when you undo it. |
| Recently opened images | managed by macOS | The images shown under "Recent" in the sidebar. "Clear List" empties it. |

The app writes no log. You can delete the sandbox folder while the app is not running; your settings are then lost.

## Reporting a problem

Never attach personal photos to a public issue. Even a harmless picture can contain the place where it was taken.
