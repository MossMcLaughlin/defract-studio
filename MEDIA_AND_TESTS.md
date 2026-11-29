# Media and tests

The [README](README.md#how-it-works) explains how to run the fixture-free Release subset. `CoreTests` covers versioned recipes, effective adjustments, synthetic color and noise, geometry, masks, and project storage. The two selected `MediaIntegrationTests` generate their own input files and check source metadata, sRGB conversion and 8-bit photo dithering.

## Full regression suite

The full suite also needs the development fixtures under `test_media/`. These media files are kept locally. Tests read but never edit the originals. Use `/tmp` or the ignored `test_outputs/` directory for generated media, `.defractproject` files and comparison artifacts. A missing required fixture causes a test failure. The reef PNG test explicitly skips if its optional file is absent. Substituting arbitrary media can invalidate assertions about orientation, dimensions, color, masks or encoded precision.

Run the README command with the `-only-testing` options removed. The shared Xcode scheme tests the same targets. To run a single case, use `-only-testing:EditorTests/MediaIntegrationTests/<testName>`.

| Local fixture | Coverage |
| --- | --- |
| `photos/IMG_3635.jpeg`, `photos/P7310233.JPG` | Ordinary photo exports, white balance, deep-water cast, brush and project workflows |
| `photos/P8110319.JPG`, `photos/P8170533.JPG`, `photos/P9010603.JPG` | Mola, flash/macro and terrestrial cases for scene analysis, Vision, signed subject response, preview and export |
| `photos/B663700C-50E6-4C26-B95F-25C7E5F271E9.JPG`, `photos/image.png` | Diver/foreground and portrait RGBA export coverage |
| `videos/GX011123.MP4`, `videos/GX011176.MP4` | 5312×2988 HEVC Main 8-bit SDR Rec.709, 29.97 fps, opposite +90°/−90° display rotations, trim and audio |
| `videos/GX011247.MP4` | 5312×2988 HEVC Main10, **10-bit SDR Rec.709** full-range source, −90° display rotation, 29.97 fps, ~3.47 s, stereo AAC at 48 kHz |

`test_media/media_index.csv` provides local calibration and review categories where available. See the test source for exact paths. Uploaded/resized photos may have incomplete capture tags. Use ImageIO and AVFoundation for source evidence. `ffprobe` is optional for QA and helps verify display rotation, decoded bit depth, color tags and audio. HEVC alone does not establish a 10-bit signal. A 10-bit signal alone does not establish HDR.

## Review a release candidate

1. Edit an underwater photo in Easy, add a manual Advanced adjustment, change Easy again, and check the manual refinement. Toggle Before/After and switch sources. Save and reopen the project. Check the missing-source warning and behavior with an unavailable media link.
2. On a photo with a subject mask, zoom, switch between Hand and Brush, hold and release Space, draw Add/Erase across the canvas edge, and check one-step Undo. Seek an ordinary mask edge in a native photo export. Try Depth/Lift and manual selection on a photo where Vision fails.
3. Play and trim portrait GoPro media while changing the grade. Check upright playback and audio with both rotations. Inspect decoded Rec.709 H.264 and native HEVC output; confirm significant 10-bit sample precision for the Main10 fixture.
4. Review fit/fill, explicit output sizes, a canceled export, overwrite confirmation, and Save/Discard/Cancel when leaving a changed project.

Use only assets cleared for redistribution in a public demo. Avoid publishing source paths, photo capture metadata or people depicted in test fixtures without approval. Record automated versus interactive results separately in [project status](VERIFICATION_REPORT.md).
