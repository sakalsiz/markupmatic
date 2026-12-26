# MarkupMatic

A native Mac app for capturing a screenshot, marking it up and dragging the result into another app. The editor works locally, without an account. This is an early development build. The [feature specification](spec.md) also covers planned work.

[![Build and release](https://github.com/sakalsiz/markupmatic/actions/workflows/ci.yml/badge.svg?branch=main&event=push)](https://github.com/sakalsiz/markupmatic/actions/workflows/ci.yml)

## Download

**[Download MarkupMatic for Mac](https://github.com/sakalsiz/markupmatic/releases/latest)** · Apple silicon · macOS 14 or later

Open the DMG and drag MarkupMatic into Applications, or unzip the ZIP and move the app there. Both downloads contain the same signed, Apple-notarized app.

[Latest release notes and downloads](https://github.com/sakalsiz/markupmatic/releases/latest) · [All releases](https://github.com/sakalsiz/markupmatic/releases)

To check a download, save `SHA256SUMS.txt` beside it. In that folder, run `shasum -a 256 -c --ignore-missing SHA256SUMS.txt` and confirm that your file is listed as `OK`.

### Updates

If you installed 0.1.0 from GitHub, [download the latest release](https://github.com/sakalsiz/markupmatic/releases/latest) and replace the old app in Applications once. Starting with 0.2.0, open **MarkupMatic → Settings** to see who handles updates.

- **GitHub Releases** — Choose **Check for Updates…** from the app menu, or opt into notifications or automatic installation in Settings. Both the DMG and ZIP use the same signed update feed.
- **Mac App Store** — Choose **App Store Updates…**. Apple manages automatic updates through App Store settings.
- **Local builds and previews** — Automatic updates are disabled.

## Screenshots

[Browse the interactive gallery](https://sakalsiz.com/markupmatic/) or open any screenshot below at full size.

<p align="center">
  <a href="docs/screenshots/01-Arrow.png"><img src="docs/screenshots/previews/01-Arrow.webp" alt="A red arrow points to a lighthouse marked “Meet here at 9” and a check stamp picks out the boat." width="49%"></a>
  <a href="docs/screenshots/02-Stamps.png"><img src="docs/screenshots/previews/02-Stamps.webp" alt="Check, question and correction stamps with notes on a gelato shop homepage." width="49%"></a>
</p>

<p align="center">
  <a href="docs/screenshots/03-Capture.png"><img src="docs/screenshots/previews/03-Capture.webp" alt="The screen selection isolates a workshop schedule from the rest of a web page." width="49%"></a>
  <a href="docs/screenshots/04-Highlight.png"><img src="docs/screenshots/previews/04-Highlight.webp" alt="A yellow highlight marks the sketch walk and a red circle shows its new meeting point at Pier 4." width="49%"></a>
</p>

<p align="center">
  <a href="docs/screenshots/05-Crop.png"><img src="docs/screenshots/previews/05-Crop.webp" alt="The crop handles frame a hot air balloon in an 800 by 800 pixel square." width="49%"></a>
  <a href="docs/screenshots/06-Share.png"><img src="docs/screenshots/previews/06-Share.webp" alt="A boarding pass with the new gate marked and the passenger name pixelated, ready to drag out as a PNG." width="49%"></a>
</p>

## Build and run

Use a Mac with macOS 14 or later, full Xcode and Swift 5.10 or later. From the project directory, run `make run`. This builds, signs locally and opens `.build/MarkupMatic.app`. You can also open Package.swift in Xcode for development. Only the direct distribution targets download [Sparkle](https://sparkle-project.org/) for updates.

| Command | Result |
| --- | --- |
| `make app` | Build a local app bundle, generate the icon and verify its ad hoc signature |
| `make test` | Run XCTest, including clipboard tests on isolated pasteboards |
| `make format` | Format the source, tests and icon script with swift-format |
| `make app CONFIG=release` | Build an optimized, locally signed app |
| `make package` | Build an Apple silicon preview DMG and ZIP with checksums in `.build/dist/` |
| `make notarize` | Sign and notarize a direct download using a [Developer ID and Keychain profile](RELEASING.md) |
| `make appstore` | Create a [sandboxed Mac App Store installer and symbols](RELEASING.md#local-mac-app-store-build) locally |

The app asks for Screen Recording access on the first capture. Opening files, drawing, pasting and exporting work without it. An ad hoc signature is for local development. Rebuilds may require macOS to authorize capture again. Each preview with its own app identifier has a separate permission.

GitHub Actions runs the optimized tests and verifies both Apple silicon packages on pull requests and pushes to `main`. Maintainers can [stage a signed release](RELEASING.md#github-actions) after approval.

## First markup

1. Click **Screen Snap**, open an image with ⌘O or paste a screenshot with ⌘V. You can draw directly on the white canvas too.
2. With **Arrow** active, click the target to place the tip or drag from the tail to the tip. Start typing to add a label at the tail. Press Esc to finish the label. Double-click to edit it again.
3. Click an annotation to select it. Drag to move, use the arrow keys to nudge, Shift-click to add to the selection, or Command-drag a selection rectangle. Option-drag duplicates. Hold Control to start a mark over another object.
4. Press ⇧⌘C to copy the full image, drag **Drag Me** into Finder, or use ⌘E to export in the format selected at the bottom of the window.

The window fits the image when you open, paste or capture it. Large images scale down to fit the display. A Retina image uses its natural size in points and keeps all its pixels for export. Drawing, pasting annotations and zooming leave your window size alone.

### Clipboard

| With the canvas focused | Result |
| --- | --- |
| ⌘C with selected annotations | Copy editable annotations for use in another MarkupMatic canvas |
| ⌘X with selected annotations | Cut after a successful copy |
| ⌘C without a selection or ⇧⌘C | Copy a full-size, flattened image for other apps |
| ⌘V | Paste annotations or an image. Image input opens another window when the current document is in use. |

While editing text, normal text shortcuts apply. The quick copy button always copies the full composite.

### Annotating

- The **+** marks where a click lands. The small icon beside it shows your tool and color. Hover over an annotation to see an open hand. Drag to move it. The inside of an unfilled shape stays available for drawing.
- Click once for a preset size or drag to choose your own. Rectangles start at the top left, circles are centered on the click, and lines extend to the right. Marker and Highlighter leave a dot. Pixelate starts a square on an image and stops at the image edge.
- Choose **Text** (⌥⌘T) and click where the words should appear. You can also type immediately after drawing an arrow. Return starts a new line. Click away, press Esc or press ⌘Return to finish.
- New text uses bold lettering with a contrasting outline and a short shadow. Click a label once to move it. The side grips change wrapping. The lower-right dot scales the type. The **a** above the selection toggles the outline and shadow for that label. Double-click a word to put the caret there.
- Tools with a small triangle show their alternatives in the left toolbar. You can draw immediately with the displayed tool. Choose the pin to keep alternatives visible while you work. Use the back arrow to return to the main tools.
- Color and size work on the selected mark or a label you are typing. ⌥⌘1 through ⌥⌘5 select a size.
- Click empty canvas once to clear a selection, including after moving an annotation. The next click or drag uses the active tool. Click another annotation to select it directly.
- Drawing starts at **Largest** and remembers your last choice. Lines, shape outlines and markers use 1, 3, 7, 15 or 31 pixels. On a Retina capture or a 144 dpi image marked **Hi-Res**, the same sizes use 2, 6, 14, 30 or 62 pixels. Zoom changes only the view.
- Arrows have a tapered shaft and a head that shrinks on short drags. Arrows and stamps cast a short shadow, including inside the stamp rim. Text, stamps and pixelation remember their sizes independently.
- Click a stamp to show its controls. Click **+** for a left-facing arrow, or drag it to aim. Drag the blue dot around the ring to turn the arrow or back into the badge to remove it.
- Click the dark **a** tab to add a caption. Type to replace the selected text, then click away or press Return. Select the stamp again and click **×** at the end of the caption to remove just the text.

### Crop and resize

Choose **Crop** (⌥⌘K) to start with the whole image. Drag any corner or edge, or drag across the full image to draw a smaller crop. Drag inside the smaller frame to move it. Option-drag draws a new one. Enter exact pixel dimensions above the image and use Tab to switch fields.

Switch to **Resize** or choose **Image → Resize** to scale the whole image and its annotations together. Set either dimension, use the slider or step with **−** and **+**. Click the percentage to reset to 100%. Switching modes clears the previous preview.

The bottom bar shows the original dimensions until you click **Apply** or press Return. **Cancel** or Esc restores the previous tool and view. ⌘Z undoes an applied change.

### Files and capture

- If a snapshot needs permission, choose **Open System Settings**. Enable the running copy of MarkupMatic in the top **Screen & System Audio Recording** list. macOS groups these permissions together. MarkupMatic takes still images only and never records audio.
- If the app is missing, drag its icon from the guide into the top list or use **+**. Click the icon to reveal the app in Finder. Choose **Check Again**, then start your snapshot. Reopen the guide anytime from **Capture → Screen Recording Access…**.
- In the unsaved changes prompt, use Tab, Shift-Tab or the arrow keys to choose **Save**, **Discard** or **Cancel**. Return or Space confirms the highlighted button. You can also press ⌘S to save, ⌘D to discard or Esc to cancel.
- ⌘S saves a local editable `.markupmatic` project. Version 1 is a binary property list with the canvas size, optional source PNG and ordered annotation records. **Projects contain the source image.** Export an image for sharing. Pixelation provides visual obscuring and can leave details recognizable.
- The **Capture** menu exposes all six capture commands. Menu capture is a delayed display snapshot, so check the entire image before sharing. Settings includes an optional menu bar shortcut while the app runs. The shortcuts are in-app and may conflict with system screenshot shortcuts.

## Current limits

Capture on different monitors, promised-file drops and clipboard compatibility across other apps still need hands-on verification. System-wide hotkeys, a login helper and advanced capture sizing are still planned. Use the Image menu for manual expansion. File input and output are still images only. The current image size limit is 64 megapixels and 16,384 pixels on either side.

## Help

[Support](SUPPORT.md) · [Privacy policy](PRIVACY.md)

## License

MarkupMatic is available under the [MIT License](LICENSE).
