# MarkupMatic

**Capture a screenshot, make your point, drag it anywhere.**

Native, open-source macOS image annotation. This is a feature specification based on Skitch 2.9 (265153) on Apple silicon, reviewed December 22, 2026. No implementation is implied.

## The experience to preserve

Press the capture shortcut, drag a region, draw a tapered arrow toward the problem and start typing. The label appears by the tail. Drag the image from the bottom of the window into another app. No file dialog, tool change for the label, account, or mandatory save. Keep the window editable for a second pass.

**Scope** — Screenshots, local images, clipboard images and blank canvases. Exclude PDF workflows, legacy Skitch files and embedded Skitch data, Evernote, accounts, cloud storage, sync, hosted links, automatic uploads and analytics. Hand an image to another app only on an explicit user action. All editing must work offline.

**Evidence key** — **Tested** means exercised in the installed app using a separate blank window or a 512 × 512 transparent PNG. **Listed** means visible in a menu, preference, control, or bundled interface definition. **Proposed** describes a MarkupMatic decision or a behavior to test before claiming parity. These distinctions apply to the observations, not to implementation status.

## 1. Identity and layout

- **Proposed** — Use **MarkupMatic** in the app, About box, documentation and releases. Use `markupmatic` for the repository and `com.sakalsiz.markupmatic` for the bundle. The two sibling projects differ. WorkoutMatic uses an internal capital M. Contactmatic uses a lowercase m and the com.sakalsiz namespace.
- **Proposed** — Use WorkoutMatic’s orange-to-rose palette and Contactmatic’s layered white surfaces. The app icon shows a raised red arrow over a tilted screenshot card. Keep the silhouette legible at Dock and app switcher sizes. Use a monochrome menu bar glyph. Keep brand color separate from the user's annotation color.
- **Tested** — Preserve a compact single window with a central Screen Snap split button, the image on a dark surround, a vertically centered left tool rail, and a narrow bottom bar. The canvas is the largest element. Transparent image regions have a checkerboard. Blank canvases start white.
- **Proposed** — Keep Share and Discard at the upper right. Leave the former sign-in area free for the document title. Use native macOS controls, legible contrast, fine separators, visible keyboard focus and light/dark chrome. Keep the charcoal canvas surround and bright annotation colors. Avoid a permanent inspector, library, onboarding wizard or prominent gradient toolbar.
- **Tested** — Bottom left holds zoom, editable base name and format, in that order. The file drag handle stays centered independently of the title length. Pixel dimensions and the conditional Hi-Res indicator are on the right. Give the handle a visible file badge showing the selected extension.

## 2. Capture and input

| Action | MarkupMatic interaction | Evidence in Skitch |
| --- | --- | --- |
| Screen Snap | Click the main button for crosshairs. Drag a region. Esc cancels. Finish in the editor. | Split button and Crosshair Snapshot listed |
| Advanced selection | Offer a second step to refine width and height, link proportions, then Capture or Cancel. Allow the user to skip this step on future captures. | Preference and bundled selection controls listed |
| Previous Snapshot Area | Repeat the last successful region without redrawing it. Disable before the first capture. Invalidate if that display disappears. | Command disabled in the observed session. Display handling proposed |
| Timed Screen Snap | Select an area and allow time to reveal a tooltip or transient UI. Use an adjustable delay and cancellable countdown. | Timed command and five-second setting listed |
| Fullscreen | Capture one entire display. Use the pointer’s display on multi-monitor setups. | Command listed. Display choice proposed |
| Window Snapshot | Let the user prepare a window, choose it, then click the target. Exclude the selection overlay. | Menu and bundled chooser instructions listed |
| Menu Snapshot | Start a countdown so a menu or submenu can be opened before capture. | Menu and bundled countdown instructions listed |
| New window | Open an independent editor with a compact chooser for fullscreen, region, timed region, Open Image and Blank. Keep the previous window intact. | Tested |
| Blank | Start drawing immediately on white. Hide Pixelate until there are source pixels. | Tested tool difference between blank and PNG |
| Open Image | Open local images at a useful window size. Preserve names, transparency and pixel dimensions. Warn before replacing unsaved work. | Tested with PNG and a modified blank canvas |
| Paste and drop | Paste an image into an empty editor, or drop a file on the window, Dock icon or Finder Open With. Give pasted images a timestamped name. Protect any active unsaved edits. | Pasted-image name observed. Input paths proposed for verification |

**Proposed capture safeguards** — Request macOS capture access only on first use. Keep Open, Paste and Blank usable if denied. Hide our own editor and overlay during capture, restore focus on cancellation, and remember the previous region only after success. Check mixed-scale and rearranged displays. Offer a menu bar helper with independent options to launch at login and remain active after the editor quits. Both switches were off in the inspected preferences.

**Screen recording access** — If access is missing, keep the editor visible and open one persistent, dismissible guide for all six commands. Offer the guide from **Capture → Screen Recording Access…** without requesting access. Open the Screen & System Audio Recording pane directly. Explain that MarkupMatic captures still images only, with system audio and microphone capture disabled. Keep the guide below Settings where space permits. Let people drag the running app bundle into the top list, reveal it in Finder or use the system **+** button. Recheck silently while the guide is open. Never start a capture from a permission change. Offer the requested command when ready and advise saving work before any required restart.

## 3. Drawing and feedback

The rail order is **Arrow → Text → Shapes → Draw → Stamps → Pixelate → Crop/Resize**, then a divider, **Color** and **Size**. **Tested** — Choosing a group replaces the icons in the rail. The active tool is ready immediately. The pin keeps the choices available. **Proposed** — Provide a back arrow and collapse unpinned choices as the pointer returns to the canvas. Never put a tool picker over the image or consume the next drag. Draw original icons with a consistent weight, a small triangle for groups, and a live color and stroke preview.

- **Proposed** — Center a high-contrast **+** at the click point and show the active tool in its current color to the right. Show the chosen stamp symbol and color for Stamps. Show an open hand exactly where an existing mark can be picked up and a closed hand while moving it. Preserve the text caret during typing and the appropriate cursor over controls and resize handles.
- **Tested** — A click places an arrow tip at the pointer, with its tail toward the image center. At the exact center it points right. Rectangles start at the click, ellipses center on it and horizontal lines extend right. The default length or side is 200 screen points regardless of zoom.
- **Proposed** — Treat movement under two screen points as a click. Larger drags use the drawn dimensions. A single click with Marker or Highlighter leaves a round dot. Pixelate places a square clipped to the image. Keep each mark editable and undoable in one step.

| Tool | Interaction and rendering |
| --- | --- |
| Arrow | **Tested** — A narrow rounded tail widens into a solid, broad triangular head with recessed shoulders and a subtle shadow. Tip lands at the end of the drag. Selecting the shaft shows a cyan outline and two endpoint handles. **Listed** — Reverse arrowhead placement in Settings. **Proposed** — Keep the point anchored during size changes and prevent the head folding over on short drags. |
| Text | **Tested** — Click once and type directly on the canvas. The translucent editing area grows with the text and has two side handles. Return adds a line. Esc leaves the label on the canvas. After drawing an arrow, typing places the first character once at the tail. Single-click an existing label to select it. Double-click to edit in place at the pointer. The selected label has an outline toggle, side grips and a lower-right handle. **Proposed** — Let either side grip reflow text even during typing. Scale text with the corner. Click away or use ⌘Return to finish. Keep automatic typing switchable. |
| Rectangle | **Tested** — Drag an unfilled square-corner outline, keeping source content visible. |
| Rounded Rectangle | **Tested** — A distinct outline with rounded corners, accessible without a radius inspector. |
| Ellipse | **Tested** — Fit the oval to the drag bounds. **Proposed** — Shift constrains to a circle or square for the applicable shape. |
| Line | **Tested** — Straight, constant-width stroke with rounded ends. **Listed** — Endpoint editing and rotation. **Proposed** — Shift snaps line and arrow angles. |
| Marker | **Tested** — Opaque freehand ink with rounded ends. Keep a stroke as a single editable object and one undo step. |
| Highlighter | **Tested** — A broader translucent stroke lets the source show through. **Proposed** — Avoid dark spots caused by repeatedly compositing samples within one stroke. |
| Stamps | **Listed** — Rejected, Attention, Question, Approved and Perfect. **Tested** — Click to place a badge. Reselect it to show a cyan ring with a centered white **+** on the left and a dark **a** tab on the right. Click **+** to add a short, broad left-facing arrow immediately, or drag to aim. Drag the solid blue dot around the ring to rotate the arrow or into the badge to remove it. Click **a** to edit the preselected label. Clicking away commits it without placing another stamp. Keep the ring clear of the caption. The **×** on the far end removes only the caption. A rightward arrow moves the tab or caption and its control to the left. |
| Pixelate | **Tested** — Drag a rectangular mosaic over the source. **Proposed** — Let users move, resize and delete it while editing. Flatten it for ordinary image output. Describe pixelation as visual obscuring. Do not promise secure redaction. |

### Color, size and selection

- **Tested** — The palette runs red, orange, yellow, green, blue, pink, white and black, then a custom-color control. Preserve the quick choices, current-color indicator and pin. Keep the commonly used red and pink easy to reach.
- **Tested** — Smallest through Largest give lines, markers and shape outlines widths of 1, 3, 7, 15 and 31 pixels on a standard image. Highlighters use twice those widths. On a 144 dpi Retina image each stroke doubles in source pixels, regardless of zoom. Arrows have a tapered shaft and a separate size scale with a shorter head for short arrows.
- New labels, including text typed after an arrow, start in Helvetica Bold with a contrasting outline and a small downward shadow. The five presets are 12, 18, 24, 36 and 48 points. Preserve individual plain labels when editing, copying or reopening them.
- Arrows, stamp rims, captions and outlined text cast a compact downward shadow independent of stroke width. Shade the inner edge of the stamp ring against its white center. Keep the shadow offset at two pixels in flattened exports and clipboard images at either source density.
- **Tested** — A press on empty canvas after selecting or moving a mark clears the selection. It must never place a stamp, open a new text field or begin a stroke. The next gesture uses the active tool. Clicking another mark selects it directly. Apply this to single and multiple selections.
- **Proposed** — Remember the last stroke setting across images. Keep text, stamp and pixelation sizes independent. Apply size changes to a selection using each mark’s own tool. Show five distinct samples on the rail.
- **Tested** — Click an existing annotation directly even when another drawing tool is active. Show contextual handles, allow keyboard nudging and support Select All. Selection enables Cut and Delete. Named undo entries distinguish creation, nudge, stamp tail changes and canvas expansion.
- **Listed** — Cut, Copy, Copy Image, Paste, Delete, Select All and Clear All Annotations. **Proposed** — Preserve editable object copies inside MarkupMatic. Copy Image always sends a flattened composite, even with one item selected. Clear All keeps the source and is undoable. Use Esc to back out of the innermost operation first.
- **Proposed** — Move and restyle without flattening. Support Shift-click multi-selection, drag selection, larger Shift-arrow nudges and Option-drag duplication. Verify original modifier behavior before freezing these mappings. Do not intercept text-editing shortcuts while a caret is active.

## 4. Canvas and image operations

| Area | Expected behavior |
| --- | --- |
| Window | Open a 1200 × 800 blank at 100% when the screen allows. Resize on image paste, capture and open using point dimensions and the visible area of the current display. Preserve the window during edits, zoom, annotation paste, full screen and tabbed work. |
| Controls | Group Open and Paste together and Copy and Share together. Use a coral split button for capture, labeled zoom and format menus, and a matching format badge on Drag Me. Keep native keyboard and accessibility behavior. |
| Zoom | **Listed** — Zoom In, Zoom Out, 25%, 50%, 100%, 200%, 400% and Fit in Window. The lower-left picker duplicates the View menu. **Proposed** — Pan when zoomed, support trackpad magnification, and keep zoom independent of export dimensions. |
| Expand | **Tested** — Four edge controls. One vertical expansion changed 512 × 512 to 512 × 690. Undo restored 512 × 512 and redo restored 512 × 690. Treat the delta as an observation, not a universal constant. **Listed** — Auto-expand is switchable. **Proposed** — Add margin when annotations extend beyond an edge and preserve all relative positions. |
| Crop | **Tested** — Fit the full image on entry with a white perimeter, corner brackets, midpoint grips and a dark mask outside the crop. Keep editable width × height, Cancel and Apply above the image. A corner drag previewed 404 × 418 while the bottom bar still read 512 × 512. Switching to Resize reset the pending crop. **Proposed** — Keep drag-to-crop from the full frame, move a smaller crop from inside, and support Option-drag to redraw. Tab switches dimensions. Esc cancels and Return applies in a single undo step. |
| Resize | **Tested** — Same workspace, separate mode. Numeric dimensions, scale slider and minus/plus. One minus step previewed 90% and 460 × 460 from 512 × 512. Cancel kept the original pixel dimensions. **Proposed** — Preserve proportions and scale annotations along with the image. |
| Transform | **Listed** — Flip and rotate clockwise or counterclockwise. **Proposed** — Transform the image and annotation geometry together, with one undo step. Verify flip axis, rotation increments and text orientation against the reference. |
| Window management | **Listed** — Tabs, full screen, multiple windows, Close and Close All. **Tested** — Opening a replacement or closing a modified test document prompted for discard. **Proposed** — Offer Save Locally, Discard and Cancel for dirty documents. |

## 5. Getting the image out

1. **Drag Me** — Keep a large grab target in the bottom center. **Tested** — Click the name to edit it inline. The neighboring format menu matches Export. **Proposed** — Drag to Finder as a named file or to a compatible app as an image or file, without first saving. Generate the latest rendered version at drag time. A cancelled drop leaves the editor unchanged and no stray file.
2. **Copy Image** — **Listed** separately from Copy. **Proposed** — Copy all visible pixels without edit handles, checkerboard, source layers, hidden thumbnails or proprietary data. Include the full-resolution result regardless of zoom.
3. **Export** — **Tested** — Native save panel with filename, location, format and quality. PNG disables quality. JPG enables it and showed 85%. Both menus offered standard PNG, JPG, HEIC, TIFF, GIF and BMP. Keep these six still-image formats, starting with PNG and JPG. Preserve alpha where available and use a predictable background for opaque formats. Omit the proprietary variants and PDF.
4. **Share and print** — **Listed** — macOS system services, Page Setup and Print. **Proposed** — Use the system share picker for explicit handoff of a flattened image. No built-in service accounts, uploads or link creation. Print only the composed image.
5. **Save locally** — **Proposed** — An optional, documented, versioned `.markupmatic` document stores original pixels, editable annotations and canvas geometry. Clearly mark it as containing the source image. Keep it out of Drag Me and normal sharing. Do not maintain a permanent screenshot history by default.

### Clipboard behavior

- With the canvas focused and nothing selected, ⌘C copies the entire flattened image. ⇧⌘C always does this, regardless of selection. Preserve transparency and full resolution, with PNG and TIFF representations for other Mac apps.
- With marks selected, ⌘C copies editable objects. ⌘X removes them only after copying succeeds. ⌘V pastes independent objects into the current or another MarkupMatic window. A text caret keeps the usual macOS text-editing commands.
- Accept screenshots copied by macOS and image data copied from browsers. Paste into a blank canvas or open a new window to protect the existing work. Never fetch a URL when the clipboard contains only a link.
- Manual compatibility check — Copy Image at two zoom levels, paste into unsent Slack, Mail and Messages drafts, and verify transparency, dimensions, edits and absence of handles. Discard test drafts without sending.

## 6. Shortcuts to preserve

The mappings below come from the installed menu definitions, cross-checked against visible commands. They are candidates for MarkupMatic. Some capture shortcuts overlap macOS defaults. Check availability at runtime, allow remapping and never silently take over a system shortcut.

| Keys | Action |
| --- | --- |
| ⌘N · ⌘O · ⌘E · ⌘W | New window · Open · Export · Close |
| ⌘S · ⌘P · ⌘, | Save locally (proposed) · Print · Settings |
| ⇧⌘5 · ⌥⇧⌘5 · ⌃⇧⌘5 | Crosshair · Previous area · Timed crosshair |
| ⇧⌘6 · ⇧⌘W · ⇧⌘U | Fullscreen capture · Window capture · Menu capture |
| ⌥⌘A · ⌥⌘T | Arrow · Text |
| ⌥⌘R · ⌥⌘U · ⌥⌘O · ⌥⌘L | Rectangle · Rounded rectangle · Ellipse · Line |
| ⌥⌘M · ⌥⌘I · ⌥⌘P | Marker · Highlighter · Stamp |
| ⌥⌘X · ⌥⌘K · ⌥⌘1–5 | Pixelate · Crop/Resize · Five tool sizes |
| ⌘Z · ⇧⌘Z · ⌘A · Delete | Undo · Redo · Select All · Delete selection |
| ⌘X · ⌘C · ⌘V · ⇧⌘C | Cut · Copy · Paste · Copy Image |
| ⌘+ · ⌘− · ⌘1 · ⌘0 | Zoom in · Zoom out · Actual size · Fit in Window |
| ⇧⌘F · ⌘R · ⇧⌘R | Flip · Rotate clockwise · Rotate counterclockwise |

**Proposed** — When a modified document would close, start with Save as the default. Tab, Shift-Tab and the arrow keys cycle through Save, Discard and Cancel even with macOS Keyboard Navigation off. Return, keypad Enter or Space confirms the focused button. ⌘S saves, ⌘D discards and Esc cancels. Keep these shortcuts local to the prompt. A held key must never confirm another document during Quit.

**Settings baseline** — Arrowhead at end, type-to-create on, auto-expand on, advanced capture options on, timed delay five seconds, keep helper running off, launch helper at login off. These were the values visible during inspection. Offer customizable capture shortcuts separately.

## 7. Build order and acceptance checks

**Software updates** — Show the distribution channel in Settings. Offer manual checks, notifications and automatic installation on signed GitHub downloads. Require a valid signed feed for this bundle and a verified package. The Mac App Store build delegates updates to Apple. Local previews leave update checks disabled.

**First working version** — One complete workflow through region capture, open or paste, arrow, immediate typing, selection, undo, pixelation, PNG/JPG drag-out, Copy Image and Export. Prove the interactions before polishing secondary commands.

**Complete image workflow** — Add remaining tools and palettes, crop/resize, canvas expansion, transforms, capture variants, helper, remaining raster formats, local documents, native sharing and printing. Keep these as separate testable features.

| Check | Passing result |
| --- | --- |
| Arrow and label | Drag toward a target and type “Fix”. The tip stays on target, the first letter appears once at the tail, and the arrow and label can each be edited. Increasing text size keeps the tail clear. |
| Inline text | Click with Text, type, press Return and keep typing. Resize from either side without losing focus. Change color or size and click away. No second field appears. Click once to select and double-click in the middle to insert a character. Verify the outline in a flattened copy. |
| Tool choices | Click Shapes and drag on the canvas immediately. The rectangle appears on the first drag. Try the alternate tools and check that the rail displays the current choice. No extra window opens. |
| Cursor and click | Click once to place an arrow. Choose Text and change color. Check the colored icon over empty canvas, the hand over the shaft and the caret while typing. Drag the arrow, then click away to deselect. The next click starts a label. |
| Stamp | Place Rejected and select it. Click **+** without dragging and verify a left-facing arrow appears. Click the dark **a** tab and type “Fix”. Click away and confirm there is one stamp. Turn the arrow to the right. The caption and **×** move left. Move the badge and confirm the arrow and caption travel with it. Click **×** and verify the arrow remains and the **a** tab returns. Drag the dot into the badge to remove the arrow. Undo restores each edit. |
| Fast repetition | Make three arrows without reselecting the tool. Pin Shapes, draw two different outlines and unpin without losing the selection or image. |
| Geometry | On a 512 × 512 image, preview 404 × 418, switch to Resize and step down once. Verify 460 × 460 in the fields and 512 × 512 in the bottom bar. Cancel and check the original view, then apply a crop and undo and redo it. Check annotation alignment and mosaic coverage at each step. |
| Output consistency | At 25% and 200% zoom compare PNG from Drag Me, Copy Image and Export. Pixel dimensions, transparency and annotation placement match. No UI or editable source data appears. |
| Drop targets | Drop twice in Finder and once into an unsent local draft. Verify name, extension, current edits, collision handling and cancellation. Do not send anything. |
| Capture | Test all six modes with a disposable target. Repeat an area, cancel a countdown and remove a second display. No stale capture or overlay appears. |
| Permissions and privacy | With capture access denied and network unavailable, open, annotate and export an image. Confirm ordinary exports contain no source layers or original preview. |
| Permission guide | Deny Screen Snap, open Settings, and verify the guide stays visible. Retry Window Snapshot and confirm there is one guide. Check Again must never take a screenshot. Esc closes only the guide. Granting access makes the requested capture available for an explicit retry. |
| Local recovery | Save an editable project, reopen and move an arrow. Cancel closing a second modified window. Verify the original input file is unchanged. |
| Keyboard close | Close a modified document using ⌘W and reach Cancel by keyboard. Reopen the prompt with ⌘Q, select Save and cancel the save panel. Verify the document stays open. Use ⌘D to discard a disposable document. |

## Evidence and remaining reference work

Computer Use covered a separate blank window, a transparent PNG, the menus and preferences, the drawing tools, stamp label and tail, keyboard nudging, expansion and undo/redo, crop and resize previews, name editing and both format pickers. The export panel was cancelled. The test edits were discarded. The pre-existing document remained open.

Capture modes, helper behavior, actual drag delivery, clipboard negotiation, output file contents, multi-display scaling and exact modifier gestures still need hands-on comparison. No customer screenshots, private documents or Skitch artwork are needed in the repository. Use synthetic fixtures and independently drawn assets for regression tests.
