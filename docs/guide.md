# Escape editing guide

[Back to Escape](../README.md)

## Magic Fold

Choose **Create from photos** for 2–30 still photos or **Try Magic Fold** to open a 12-photo sample. The first photo starts as a locked cover. Tap a thumbnail to change selection. Drag the length slider to arrange one to three photos per slide. Only feasible counts up to 20 appear. The sample includes five- and eight-slide shortcuts.

- **Lock cover** gives the selected photo its own first slide. Unlock it to let other photos share that slide.
- **Keep together** pairs two unpinned photos on one slide. Tap the second photo to complete the pair. Unpair before pinning either as cover. Smart shuffle moves unlocked groups together.
- **Protect focus** accepts a tap or a drawn box. Crops follow that region. When it cannot fit, the full photo appears with margins. **Swipe check** shows slide boundaries and lists crops for review. It does not detect faces.
- **Freeform copy** duplicates the media for text, effects and video. The original keeps its length controls. Edits to either draft stay independent.
- **More** includes alternate cuts, swipe reveals, memory maps, personal styles, similar photos, grouping by moment and renaming. An alternate cut copies only checked photos. Audience selection happens in the destination app.
- **Swipe reveal** creates two aligned slides in a freeform copy. **Memory map** adds an editable schematic route cover from 2–6 stop names. It requires one spare slide and uses no GPS or map service.
- **Personal styles** stores named looks, text colors, fonts, background colors and spacing locally. Use the freeform Project menu to apply styles to text. Spacing affects Magic Fold only. The first six photo averages provide color suggestions.
- Interrupted Android picker selections stay in private app storage until you finish or discard them. Unfinished import staging folders are cleaned on launch. Editable share copies use a temporary cache and expire after 24 hours.
- **Similar photos** compares small pixel samples for review. No automatic deletion. **Group by moment** previews chronological groups separated by more than 90 minutes. It reads available JPEG capture timestamps locally, respects existing pairs and places undated groups last.

Magic Fold saves optional metadata alongside ordinary version-1 layers. Old drafts open in the freeform editor. Escape uses the same Dart package, app identifiers, SDK location and credentials.

### Paper Studio and collections

1. Select a photo in Magic Fold. Tap **Paper Studio**, choose a material and scroll down to choose an edge. Try Kraft, Torn and a soft shadow. Pick the sides to tear. Adjust roughness and backing separately from frame width. The **Slide** option changes background stock across the whole carousel.
2. **Frames** offers Instant, Film, Photo booth, Postage, Magazine and Gallery. **Apply paper and frame to all** keeps each photo’s stickers and cutout.
3. **Stickers** adds tape, clips, stamps, notes, labels, lettering, gems and badges. Drag a sticker on the preview. Tap it or its numbered chip to change size, rotation, opacity or color. **Pin to slide** keeps it on that slide when photos move. A pinned sticker can cross a swipe boundary. **Attach to photo** makes it travel with the selected photo again.
4. **Location** suggests rounded coordinates only when a JPEG contains usable GPS data. Review or replace the text before adding it. **Gems** tries the device face detector on the selected photo. Drag the gems yourself if it misses. These tools run locally.
5. **Cutout** uses the bundled segmentation model. Choose a paper collage, offset the subject in Split layers or soften the background with Motion blur. Keep the original image in the project and return to **Original** to remove separation.
6. **Apply** saves one undoable edit. Closing the studio discards pending changes. **Effects → Paper** also edits a single image from freeform.
7. **Collections** previews eight treatments with your own photos. Photo booth builds vertical strips. Year recap groups dated photos chronologically. Tap any thumbnail in that collection to assign a month manually. This changes its caption and order without editing original metadata.
8. **Brand kit** opens Personal styles. Save a named badge, font, colors, spacing, paper and effect combination. Local styles exclude personal stickers and subject images.

### Pass a draft to another editor

Use **More → Share editable copy** in Magic Fold. The .rollfold file contains the original photos, their embedded metadata, cutouts and layout. Share only with people you trust. On the receiving device, use **Import editable Magic Fold** in the Home toolbar. Each import creates an independent local draft. Send a new copy back to exchange further edits. There is no live synchronization or automatic merging. The transfer limit is 512 MB.

## Edit a carousel

1. Choose **New carousel**, **Panorama**, **Grid** or a template. Pick an aspect ratio and slide count. Template illustrations show example placement. Your media fills the slots.
2. Use **Media** for multiple files. Tap a slot to fill it or tap **Fill all**. Pinch and rotate a layer, drag its lower-right handle or double-tap a photo to crop. Pinch empty space to zoom the canvas. Tap the percentage to recenter.
3. Scroll the bottom toolbar for more tools. **Layers** selects, locks and groups objects. Long-press slide thumbnails to reorder. An object moves with the slide containing its center. Changing format preserves layer sizes and shifts the vertical center.
4. Use **Cutout** on a photo. Restore or erase sections of the mask, then apply. The original stays in the project. Use undo to return to it.
5. **Preview** and **Export** render real files. Swipe through the output, then save all or share. Select numbered files in order if a receiving app sorts them differently. JPEG and PNG support 1080 and 2160 pixel widths. Clips produce H.264 MP4 slides at 1080 px and 30 fps. Scrolling MP4 is silent and runs two seconds per slide. Vertical reel fits slides into silent 1080 × 1920 video with 1–5 seconds per slide and slide or dissolve transitions.
6. Edits are saved locally. Back saves a cover. Long-press a recent project to delete its draft and copied media. Uninstalling the app removes local projects. Exported photos saved to the system gallery remain there.

## Architecture

- The Flutter shell uses Riverpod for the project library. Immutable project snapshots include layers in paint order and undo history is session-local. Drift stores each current document and its previous version in SQLite. Asset references are relative to app-managed project folders.
- The shared painter uses a 1080-unit slide width, renders intersecting originals and crops padded tiles to exact dimensions. Preview thumbnails use smaller decodes. Full exports process slides sequentially.
- FFmpegKit handles video trims, overlapping compositions, audio and MP4 output. The native Flutter video player handles playback. Rectangular video slots do not have photo-only masks or filters.
- The catalog contains 100 editable variations in 10 themes, 50 grid arrangements, 30 font families, 200 shape/color sticker variants, 30 frame variants and 40 gradients. Source artwork is procedural. These counts include variants.
- [Optional self-hosting](../server/README.md) adds an account, curated layouts, server-side effects and Instagram scheduling. The app contacts a configured host only for online tools. Personal accounts and TikTok use the system share sheet.

## Photo effects

Select a photo and tap **Effects**. Choose a look such as Night Flash and adjust its strength. In **Overlays**, tap Film Grain, Dust, Light Leak, Lens Flare, Vignette or Bloom to combine them. Each has its own intensity. Tap an active overlay again to remove it, or tap None to clear the stack. **Adjust** controls exposure, contrast, highlights, shadows, saturation, warmth and tint. Use **Show before** to compare. **Apply to all photos** copies the settings to unlocked photos in one undoable edit. The same settings render in the editor, preview and export. Existing drafts retain their previous filters.

**Hair Color** uses a manual brush with six shades. Paint or erase the selection, adjust its strength and apply. The app saves a derivative in the project and keeps the original. Looks, overlays, color controls and the brush run offline. **Online AI** opens the existing self-hosted effects. [Optional ChatGPT composer proposal](chatgpt-composer.md).

## Studio layout

The library uses a centered 12-column grid capped at 1,200 logical pixels. Section headings, artwork, buttons and cards share the same outer edges.

Escape’s icon pairs two offset photo cards and a sunrise. The opening animation assembles the cards and reveals Home through the photo window. Regenerate launcher and iOS splash artwork from `tool/icon.svg` and `tool/launch_seed.svg` on macOS with `sh tool/icons.sh`.

| Viewport | Side margin before width cap | Gutter | Template card span |
| --- | ---: | ---: | ---: |
| Below 600 px | 16 px | 12 px | 6 columns |
| 600–1023 px | 24 px | 16 px | 4 columns |
| 1024 px and up | 40 px | 20 px | 3 columns |

On phones, the headline, photo strip and primary action stack. Wider layouts give five columns to copy and seven to artwork. Shortcuts span three columns each, or six when labels need more room. The gallery uses two, three or four cards per row. Each span of *n* columns measures `(content width + gutter) × n / 12 − gutter`.

Magic Fold, preview and export use the same grid. At 1,024 px and above, the canvas takes seven columns and controls take five. On smaller screens, controls scroll below the visible canvas. Use left and right arrow keys while the preview has focus to step through slides.

The interface uses Manrope for 13 px labels and 16 px body text, and Space Grotesk for 24 px headings and the 56 px display title. System text scaling applies. Sunrise gold marks primary actions and selections. The light theme uses a darker gold for text and fine lines. Photos, templates and exports keep their own colors.

Launch and the staggered title, supporting line and action finish together in 580 ms. Gallery cards rise into view in 380 ms. Scroll position changes the background. On desktop, Flutter draws the glass cards in perspective, eases them toward the pointer and flattens them into a strip as you scroll. Phones show a static deck. Reduced motion skips reveals, scroll effects and 3D movement. The hero and gallery use [locally bundled color photography](../assets/studio/PROMPTS.md).

## Testing and limits

Run `tool/check.sh` with Flutter and uv installed. Use `dart format lib test` and run the focused tests for each change. Submit tests with fixes. Keep fonts and artwork redistributable. Do not include private media, credentials or build caches in changes.

The automated suite covers tile seams, twenty portrait slides, template round trips, reordering, draft recovery, editing controls, moderation, private assets and duplicate worker claims. Before shipping, test the native picker, EXIF and HEIC orientation, limited-library permissions, saves, large 4K inputs, clip timing, cutout quality, actual account callbacks and device performance. A very large decoded source or several simultaneous video layers may exceed device memory. Draft autosave does not include uncommitted in-progress gestures. Real-device frame rate and platform-specific gallery ordering are unguaranteed.

### Device checks

In an Android 12 ARM64 emulator, a five-slide text draft survived reopening. Saving the carousel produced five 1080 × 1350 JPEGs. FFprobe measured 300 H.264 frames at 30 fps in the 10-second scrolling MP4. Android uses conservative FFmpeg and x264 CPU settings to avoid an illegal SVE instruction encountered during testing. Encoding may take longer. One input timeout occurred while opening Export during a concurrent build. It did not repeat on a fresh launch. Verify responsiveness on physical phones before distribution.

On the iPhone 17 simulator, the studio smoke test covered launch, the photo gallery, carousel setup, and opening a template through the iOS Photos picker. Signing, physical devices and live publishing need separate checks.
