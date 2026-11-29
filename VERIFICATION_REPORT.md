# Project status and verification

Defract Studio is a build-from-source preview for Apple Silicon. The native editor includes Adaptive Underwater Easy, retained Advanced deltas, photo brush and Vision subject masks, static photo/video gradients, crop and single-clip trim, explicit projects, and SDR exports. The source is licensed under Apache 2.0.

## DESIGN 01 · 2026-11-29

- Refined the existing toolbar, browser and two-row inspector using the approved shark mockup and written scope. Compare exposes its Original state, Export uses muted gold, and filenames retain full tooltips. The inspector has clipped scrolling, scoped Advanced disclosures, signed sand slider tracks and adjacent-color Hue gradients.
- Photo Easy has a Beta subject inset with detection, selected and reset states. Refine in Masks selects the existing mask. Grade reset stays above Crop & Rotate. Photo and video use a labeled footer Crop and the same inspector Crop/Done action. Geometry sliders were removed from this disclosure. Crop gestures anchor the opposite side or corner and follow photo zoom. The existing recipes, masks, rendering and export paths remain in use.
- Focused Release run passed **9/9**. Added tests for anchored free/fixed-aspect resizing, zoomed drag math, bounds, crop-mode entry/exit, one undo transaction and Save/Open. Existing focused checks exercised Original transitions, subject lifecycle, pointer routing, rotation and video framing/export.
- Final Release build and full suite passed **109/109** (53 Core, 56 Media, zero failures or skips, 119.4 test seconds) on Apple M1, macOS 26.5.2, Xcode 26.6. The temporary layout harness also passed its final run.
- Computer Use confirmed the Release editor launched and opened its import dialog. It timed out (`-10005`) after Open and on the isolated media-preloaded build. Media-loaded pointer interaction and screen capture through Computer Use remain unverified. The temporary offscreen harness renders the real workspace views for layout review and uses real photo renders. Its AVPlayer surface cannot establish visible video playback.
- Inspected seven offscreen workspace captures at 1440×900 and 900×600 pt, covering Easy with and without a Vision subject, compact Compare with a long filename and collapsed browser, Color Mixer, Masks, active Crop, and the video control layout. The finished captures show a clear native knob, all eight Fit crop handles, pinned navigation and the visible compact footer. In the harness, the native Light slider action set the real model value to −24. The harness also reproduced an idle canvas teardown crash from a no-op temporary Hand publication. The targeted guard eliminated the crash on rerun, and the regression test checks that an idle detach emits no model updates.
- Owner review still needs live mouse and keyboard input, scroll behavior, photo and video Crop drags and playback during edits. Layout captures and Xcode logs are local task artifacts under `/tmp/defract-design01/`.

## Release preparation · 2026-11-29

- Separated the public quick start, technical contracts, local fixture instructions, and current release priorities. Retired the early concept mockup and superseded milestone narratives from the working tree. Their original records are in the commits preceding release preparation.
- Uses the Defract Studio display name while retaining the Xcode scheme, app bundle ID, and existing storage. Removed unused pan state and nonfunctional Swift warnings. Rendering, media processing, and project formats are unchanged.
- Release build and **106/106 maintained tests passed**, with zero failures or skips (53 Core, 53 Media, 116.2 test seconds). The fixture-free Release selection passed **55/55**. Both ran on Apple M1 with macOS 26.5.2 and Xcode 26.6. A separate Release editor opened to an empty workspace under the new display name. No loaded-media GUI flows were exercised in this pass.
- Source audit checks for private project files, test media, output artifacts, common credential patterns, and broken local documentation links. The existing repository's release history was filtered with owner approval to exclude `test_media/`. Verification compared all 37 prior commits for matching parent structure, metadata, messages and non-fixture tree entries. All nine former fixture blobs were absent from reachable history in a clean clone. A local ignored backup preserves the pre-cleanup history.

## Verified behavior carried into this release

The maintained tests cover recipe versions, late-analysis freezing, overlapping/inverse masks, brush geometry and release, Vision failure and stale results, exact final photo previews, bounded video composition work, trim, Save/Open/missing sources, export cancellation, decoded color and 10-bit output, audio and source orientation.

| Area | Evidence from prior focused verification on M1 |
| --- | --- |
| Photo preview | Replaced edit starvation with bounded latest-state delivery. Representative continuous edit streams published ~14/39 intermediate images at nominal 10/40 ms input intervals with exact final 1800-pixel grades. |
| Video | A 40-edit startup burst reduced concurrent construction from 42 to 1. Same-source grading retains the playhead and matches fresh paused frames. The results are model and returned-buffer measurements. |
| Brush | A 120-event simulated stroke retained both endpoints and all 121 points. Intermediate model publications rose from 25 to 66, and release-to-final fell from 651 to 30 ms in the paired run. This measures model delivery. |
| Subject | Tested continuous, signed, local Depth/Lift, neutral zero and retained manual deltas with real photos. Hazy samples can require manual brush. A live GUI check distinguished an intentional Original preview from missing subject updates. Automated tests verified reset to Edited on source/workspace switches. |
| Full-source output | Decoded native 1536×2048 and masked 4000×3000 PNGs matched their full-source references pixel-for-pixel. The masked JPEG used quality 0.95. The native 2988×5312 HEVC sample was Rec.709 SDR with audio, all four low-bit classes present, and 363 sampled distinct luma codes. |

A Maximum Quality export with Original aspect keeps native cropped dimensions up to the output limit. Explicit aspect presets can resize. PNG preserves its 8-bit sRGB output pixels, while JPEG and the video codecs are lossy. Preview sizes and encoded file size are separate from native export resolution.

## Remaining checks and priorities

| Priority | Scope |
| --- | --- |
| **Before making the source public** | Review the Apache-licensed source and remaining historical assets for redistribution clearance. Use the existing repository URL on the résumé after making it public. |
| **Portfolio presentation** | Add a real editor screenshot and a small before/after pair from a cleared photo. Show the Easy inspector and use a representative adjustment amount. Keep the demo media separate from regression fixtures. |
| **Release QA** | Run the [interactive smoke checklist](MEDIA_AND_TESTS.md#review-a-release-candidate) on macOS 15 and the current development OS when available. Prior automation verified pointer state directly; sustained GUI slider/brush dragging, Space/cursor routing, and pointer-to-screen latency still need a hands-on check. Check wider input codec/device combinations and memory behavior in a longer session. |
| **Later, if distributing a binary** | Establish Developer ID signing, notarization and clean-Mac installation checks. If sandboxing is chosen, implement and test persistent source-file access. |
| **Deferred** | Broader video playing-edit transport work (ENGINE 04.1) remains owner-deferred. Track concrete reproduced defects first. HDR/Log/RAW, multi-clip editing, video subject tracking and batch export remain outside this preview. |

No new product phase follows automatically. Approve one focused task at a time in `.handoff/current/`. See [agent instructions](AGENTS.md).
