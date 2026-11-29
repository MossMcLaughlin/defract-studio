# Defract Studio

**A native macOS color editor for underwater photos and single video clips.** Make quick, scene-aware corrections, fine-tune the same grade with manual controls, and export at source resolution. Editing runs locally and leaves original files untouched.

## What you can do

| Workflow | Capabilities |
| --- | --- |
| Correct underwater color | Adjust Water Color, Color Recovery, Light, and Visibility. Source analysis adapts the controls to the photo or selected video trim. |
| Fine-tune a grade | Adjust tone, white balance, saturation, vibrance, an eight-band HSL mixer, Clarity, Dehaze, and Detail. Advanced refinements remain in place when you move an Easy slider. |
| Edit specific areas | Paint a photo mask or use Vision-powered **Select Subject (Beta)** and refine it with a brush. Both photos and videos support static linear and radial masks. |
| Save and deliver | Crop, rotate, compare before/after, undo changes, trim a single clip, and save a `.defractproject`. Export sRGB JPEG/PNG or SDR Rec.709 MP4 with audio when present. |

## Build and try it

Use an Apple Silicon Mac running macOS 15 or later, with Xcode, its macOS SDK, and the **Metal Toolchain** component installed. Open `EditorApp.xcodeproj`, select **EditorApp** and **My Mac**, then Run. The scheme and binary are named `EditorApp`. No third-party packages or service credentials are required. This is a build-from-source preview.

1. **Import** a JPEG, PNG, HEIC, MOV, or MP4 using a codec your Mac supports.
2. In **Global → Easy**, move Water Color and Color Recovery. Open **Advanced** to see and refine the effective values. For a photo, try **Select Subject (Beta)**, then move Enhance Subject toward Depth or Lift.
3. **File → Save Project** saves edits and source links. Keep the original files available to reopen the project. **Export…** writes a separate image or video. Choose **Maximum Quality + Original** to keep native cropped dimensions within the output limit.

Support is centered on SDR. Main10 output was verified for a supported 10-bit SDR HEVC source. H.264 is the compatibility option. The app edits one video clip at a time, and photo subject selection depends on the scene. See [scope and current verification](VERIFICATION_REPORT.md) for remaining checks.

## How it works

- [`EditorApp/`](EditorApp/) handles the SwiftUI editor, AppKit canvas input, Vision selection, and ImageIO/AVFoundation media I/O.
- [`EditorCore/`](EditorCore/) keeps a versioned, nondestructive edit recipe and a shared Core Image and Metal renderer. Easy controls compute a base grade. Manual adjustments are stored as deltas. Preview and export use the same grade, with separate preview resolution limits.
- [`EditorTests/`](EditorTests/) covers color math, masks, project persistence, and media I/O. A fixture-free subset runs from a fresh checkout.

Run the public Release tests without downloading sample media.

```sh
xcodebuild -project EditorApp.xcodeproj -scheme EditorApp -configuration Release \
  -destination 'platform=macOS,arch=arm64' -parallel-testing-enabled NO \
  -derivedDataPath /tmp/defract-derived CODE_SIGNING_ALLOWED=NO \
  -only-testing:EditorTests/CoreTests \
  -only-testing:EditorTests/MediaIntegrationTests/testTaggedAndUnknownSourceEvidence \
  -only-testing:EditorTests/MediaIntegrationTests/testV6PhotoSRGBConversionAndEncodedDither test
```

[Development notes](DEV_NOTES.md) · [Color engine](COLOR_ENGINE.md) · [Fixtures and testing](MEDIA_AND_TESTS.md) · [Project status](VERIFICATION_REPORT.md)

## Contributing

For bugs, include your macOS version, Mac model, reproduction steps, and the expected result. For media-specific bugs, include relevant format, codec, orientation, and export preset, with personal paths and metadata removed. See the [project priorities](VERIFICATION_REPORT.md#remaining-checks-and-priorities) and [agent instructions](AGENTS.md) for scope and verification.

## License

The source code is available under the [Apache License 2.0](LICENSE). Development media is separate from this source release.
