# Changelog

## [0.2.0-beta.1](https://github.com/Srimi1/scqll/releases/tag/v0.2.0-beta.1) · 2026-12-29

- AI Mode turns up to 20 selected photos into editable Instagram carousels. Preview a design, revise it with ChatGPT, or edit and export it offline.
- Replace a background or brush a region via the optional private image server. Each OpenAI Images API request needs approval and uses separate API billing.
- Android pilot. iOS and macOS can be built from source. Live account and physical-device verification remain prerequisites for the joint stable mobile release.

## [0.1.2](https://github.com/Srimi1/scqll/releases/tag/v0.1.2) · 2026-12-29

- Rollfold is now Escape. The studio uses a monochrome interface, sunrise accents and a responsive gallery.
- Launch, template reveals and editor transitions respect reduced-motion settings. The desktop hero responds to scrolling and pointer movement.
- Carousel setup previews slide proportions as you change the format and count. Magic Fold and export give wide screens separate canvas and control areas.
- Draft management supports undo after deletion. Existing drafts carry over when you update in place.

## [0.1.1](https://github.com/Srimi1/scqll/releases/tag/v0.1.1) · 2026-12-29

- Swipe Reveal leaves decorations from omitted slides out of its preview and copy. Memory Map keeps stickers with their original slides, and Year Recap saves manual month assignments.
- Interrupted Android photo picks can resume, failed imports roll back, and grids skip locked items. Video slides inherit duration from the clips they contain.
- Paper Studio preserves the chosen texture when leaving collage mode. Blur responds across the full slider range, and Hair Color updates retained cutouts.
- Community sessions stay tied to their server. Schedule retries reuse the original request, and account and media cleanup can resume after interruption.
- Android, iOS and macOS build checks run in GitHub Actions. Source packages use a verified Git commit.

Self-hosted operators should read the [upgrade steps](server/README.md#upgrade-from-v010) before restarting the service. The updated app requires a server that supports safe schedule retries for Instagram scheduling.

## [0.1.0](https://github.com/Srimi1/scqll/releases/tag/v0.1.0) · 2026-12-29

First GitHub release of Rollfold.

- **Magic Fold** arranges 2–30 photos across up to 20 slides. Pin a cover, protect a crop and keep pairs together when changing length.
- **Paper Studio** brings nine stocks, directional tears, adjustable shadows, six frames and 14 sticker types into the photo workflow.
- Combine six overlays with separate strength controls. Use on-device subject cutouts, Night Flash, background motion blur and face-aware gems.
- Preview eight editable collections, including Trip journal, Photo booth and Year recap. Save personal styles with a brand badge.
- Exchange editable copies offline. Each import creates its own draft.
- Export still slides at 1080 or 2160 pixels wide and produce vertical reels or scrolling video.
- Build from source for Android, iOS or macOS. The optional self-hosted service lives in [server](server/README.md).
