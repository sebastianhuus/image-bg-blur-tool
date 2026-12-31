status: ongoing
date: 2026-12-31
tagline: Native macOS drop-box app that blurs an image and adds film grain, with two sliders

# Blur & grain background app

## Intent
Social-media "background" images (see the CA.gov / UK Government reference posts) are a source photo blurred almost beyond recognition with a fine grain texture laid on top. This is a small native macOS app, built without Xcode, where you drop an image, tune blur and grain with two sliders, and save the result.

## Acceptance criteria
- [x] `./build.sh` builds `build/Blur Grain.app` using only the command-line Swift toolchain (no `.xcodeproj`), and the app launches
- [ ] The window has a drop area; dropping an image file (PNG, JPEG, HEIC, TIFF, ...) loads it and shows the processed preview
- [ ] Clicking the drop area opens a file picker as an alternative to dropping
- [ ] A "Blur" slider changes the blur amount, and the preview updates live while dragging
- [ ] A "Grain" slider changes the grain strength, and the preview updates live while dragging
- [x] Grain is applied on top of the blur, as fine monochrome noise; at 0 there is no visible grain, and at 0 blur the image is sharp
- [x] The preview matches the exported file: same blur and grain look at any source resolution
- [ ] "Save…" writes the full-resolution processed image as PNG or JPEG, with the same pixel dimensions as the source and orientation respected
- [ ] Pressing Command+C while the window is focused (Edit → Copy Image) copies the full-resolution processed image to the clipboard, so it pastes into other apps; it is disabled when no image is loaded
- [ ] After a copy, the whole drop area briefly shows a light green fill, a green outline and a centred checkmark.circle.fill "Copied" badge, then fades out; copying again restarts it
- [x] A headless render test (`tests/run.sh`) processes a sample image and checks that blur lowers high-frequency detail, grain adds noise variance, and output size equals input size

## Non-goals
- No Xcode project, no App Store signing or notarization (ad-hoc signed for local use)
- No cropping, rounded corners, white frame, or logo overlay (the reference posts add these elsewhere)
- No batch processing

## Open questions
- Should the app also remember the last slider values between launches? Recommend: yes, later; not needed for v1.
- Should there be an optional "square crop" for social posts? Recommend: add as a toggle if wanted; v1 keeps the source aspect ratio.

## Notes
- Stack: Swift + SwiftUI + Core Image, compiled with `swiftc`, packaged into an `.app` by `build.sh`.
- Blur radius is a fraction of the image's shorter side, so preview (downscaled) and export (full-res) look the same.
- Grain is generated with `CIRandomGenerator`, made monochrome, centred on mid-grey and blended with overlay, so strength 0 is neutral. Grain size is tied to a 1200px reference width so it scales with the export.
- Verified by the agent: build + launch (process stayed up), `tests/run.sh` (all checks pass), and a rendered sample compared by eye against the reference posts. Grain max strength was lowered (x0.55) after the first render looked much harsher than the references.
- Not verified by the agent (no screen or accessibility access in the session): the GUI itself — drag-and-drop, file picker, live slider updates, and the Save panel. Those criteria are left unchecked for the user to confirm.
