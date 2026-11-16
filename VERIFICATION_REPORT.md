# Project verification and status

Last updated 2026-11-15. Mask navigation/brush repair and photo Easy subject beta are implemented, with an independent native-export audit. **Release build + 106/106 tests pass (0 failed, 0 skipped)**. A focused live Original/Edited GUI check now succeeds; the original masking pass’s broader GUI owner checks below remain incomplete. ENGINE 04.1 remains deferred.

## Follow-up — subject preview after the first photo

The live editor was displaying **Show Edited**, meaning original-comparison mode was active. A Computer Use screenshot of P7260055.JPG showed Enhance Subject at −62.39 while displaying the original. Clicking Show Edited visibly restored the edited image with all adjustment values unchanged. This GUI check succeeded; the earlier mask-pan/cursor GUI checks below are still outstanding.

Reproduced in a maintained three-photo test: the first photo updates, but switching away with Original active leaves subsequent subject edits invisible. The final 1800-pixel image remains identical to neutral and differs from the expected graded render. Fix: reset only this transient comparison flag on different-media selection and workspace replacement. Same-item reselection still preserves explicit comparison; recipes, creative values, deltas, masks and the renderer/scheduler are untouched.

Focused Release verification: **3/3 tests pass**, including intermediate 900-pixel preview publication and final byte-identical 1800-pixel previews against fresh renders for P8110319, P8170533 and P9010603, signed subject effects, detection lifecycle and mask/undo behavior. The new case also checks the New Project reset. Full Release build and **106/106 tests pass (53 Core + 53 Media, 0 failed/skipped, 119.122 test seconds)**. New automatic comparison resets were verified in model tests; the running unsaved app was not restarted to test the rebuilt binary interactively. Evidence: `/tmp/defract-subject-preview-followup/` contains the failing-before, focused-after and full build/test logs; live screenshots are in the task’s Computer Use output. The running workspace was left in Edited mode without changing its grading values; restarting it was avoided because its project is unsaved.

## Mask interaction, export fidelity and Enhance Subject (Beta)

**Implemented:** photo Masks has Brush/Handles versus Hand plus temporary Space-to-pan; gradient handles follow image zoom/pan. A window-local native pointer adapter retains final/outside-release points, clips exits/re-entry without hidden chords, and draws immediate transient feedback independently of CI rendering. Tool/focus/source/geometry changes finish accepted input safely. A model-owned stroke identity rejects late events after source/mask switching, Save/Undo or replacement. One drag is one undo transaction. New continuous, rounded GPU path chunks replace separate dabs for new strokes; absent/false flags preserve existing saved dab appearance. Original media, renderer dispatch, global Easy calibration, Advanced deltas, ENGINE 02 scheduling and video architecture remain intact.

**Subject beta:** photo Easy Select Subject creates/reveals one ordinary persistent subject mask at neutral zero. Enhance Subject −100…+100 supplies distinct Depth/Lift bases plus persistent manual local deltas; local controls show effective values. Reset retains the mask/deltas; deletion, inverse copies, refinement and Save/Open/Undo use existing storage. Detection is generation/workspace/source guarded, never runs on slider movement, and waits for an active drag to finish before creating its separate undo step. Inverse copies clear the Easy role and start neutral. Optional fields default to ordinary legacy masks. Equations/endpoints are in `COLOR_ENGINE.md`; no new spatial enhancement pass or global calibration change.

### Reproduced defects and measured correction

At starting source `484c838`, focused tests reproduced sparse-path gaps and late events modifying a newly selected source. The old canvas also explicitly disabled pan in Masks. Maintained tests now cover continuous sparse/corner paths, single dabs, add/erase/feather/inverse, old stroke decode, source transforms/clipped re-entry/outside up, immediate native feedback data, Space ownership/focus release, pan isolation, resize, stroke ownership, one-drag undo/save boundaries, signed neutral/additive math, changed matte content, persistence, detection races/drag transactions and no-subject failure. Final suite: **53 Core + 52 Media**, **128.446 test seconds**, Release/macOS 26.5.2 (25F84), M1/16 GiB; deployment target remains macOS 15. This is not physical macOS 15/distribution certification.

A paired model simulation uses P817 (12 MP), Auto off, one locally exposed brush, overlay enabled, 120 changing events at nominal 16 ms, and materialized 900/1800 previews. Before → final: first image publication **100.6 → 84.1 ms**, intermediate publications **25 → 66**, post-release final publication **650.9 → 30.0 ms**; all **121 points** retained, peak active render **1**. Intake median/p95 **0.093/0.143 → 0.275/0.385 ms**: slightly more bookkeeping, substantially less render delay. Alpha-only 160-point materialization medians (three changing paths) **900: 69.95 → 6.16 ms; 1800: 230.90 → 16.12 ms**. These are materialization/model-delivery proxies, not measured pointer-to-screen latency/FPS. Native feedback exists synchronously in pointer tests; actual on-screen onset remains unmeasured.

Subject profiling exposed a separate avoidable cost: recreating a 12 MP matte PNG source took **142–156 ms**, versus **6–10 ms** for a stable source. A four-entry content-keyed CIImage cache (advisory estimated 96 MiB cost limit) preserves pixels (all seven macro sheets/native crops hash-identical before/after) and avoids repeated decoder construction. Uncontended paired changing-input P817 runs against the retained pre-cache framework/current framework (eight samples/condition, two warmups) before → after cache: +50 median **900: 158.56 → 3.52 ms; 1800: 154.78 → 11.05 ms**; zero after-cache **2.21/7.53 ms**. Identical macro diagnostic-process peak footprints **1604 → 476 MiB**; final brush probe **182 MiB**. Cache costs are not a hard GPU-memory cap; full native masked export still sampled **3026 MiB**. No long-session leak or universal latency claim.

### Independent export and real-media evidence

Normal EditorModel exports re-open original media and apply the current full-source recipe before framing. The strong cases include new add/erase paths, inverse masks and local Clarity; video uses radial/inverse masks. Fresh decoded comparisons use matched geometry and video source/output PTS **0.066733 s**. No proxy substitution or encoder-quality deficiency was found; export/codec/dither algorithms and presets were left unchanged.

| Case | Stored output | Bytes | Mean RGB difference vs fresh full-source reference |
|---|---|---:|---:|
| P811 ordinary Maximum PNG | native 1536×2048, 8-bit sRGB | 4,224,897 | **0, exact** |
| P817 masked Maximum JPEG | native 4000×3000, 8-bit sRGB, quality **0.95** | 4,847,306 | 0.005461 |
| P817 same masked PNG | native 4000×3000, 8-bit sRGB | 23,301,283 | **0, exact** |
| GX011123 Instagram H.264 | 1080×1920, Rec.709 SDR/audio | 621,542 | 0.014214 |
| GX011247 Maximum HEVC | native **2988×5312 Main10**, Rec.709 SDR/audio | 2,205,851 | 0.002449 |

PNG/JPEG original file sizes are P811 **347,311** and P817 **5,807,828 bytes**. Videos compare original full files (**26,079,537 / 37,060,553 bytes**) with only **0.267 s requested / 0.266667 s decoded** excerpts, so total sizes are not like-for-like compression metrics. Output estimated video rates **17.59 / 65.05 Mb/s**; Main10 decodes eight frames with **four low-bit classes / 363 sampled luma codes**, beyond metadata alone. Single ordinary/strong export observations: **0.58/0.74/1.18/2.89/2.31 s** in table order. No HDR claim. PNG is lossless relative to its **8-bit output**, not original source precision. Native source/decoded crops retain detail consistent with fresh references; source grain/compression softness and codec differences remain.

**Choose Maximum Quality + Original aspect for native cropped dimensions**, within the 16000-pixel output limit. Explicit aspect presets choose their listed sizes (Maximum widescreen/portrait can be 3840 long-edge); General Original caps at 3840, Instagram Original at 1920, and explicit Instagram portrait is 1080×1920. Smaller files alone do not show a preview-quality export.

Beta real-media evidence uses one Vision result per photo and the same matte/grade at **0/±25/±50/±100**: deep P811, shallow divers, macro/flash P817, colorful P726 and above-water P901. Detection took **0.27–0.80 s** in these single observations. Hazy P818 returned **“No suitable subject found. Use Brush…”**, without creating a mask. Inspected moderate/range sheets and unscaled native edge crops: signed separation is visible, with no new obvious hard seam/halo in the inspected successful samples; segmentation remains imperfect/beta and source noise/highlight limits remain. No owner artistic approval inferred. A persisted +50 P817 mask with manual Exposure delta and brush refinement exported **4000×3000 PNG, exact fresh full-source pixels**; zero with retained manual delta is byte-identical to the equivalent ordinary local grade. Native-size ImageIO preview adapter versus that export differs by **0.002382 mean RGB** (different decode/adapter paths), so adapter parity is not claimed byte-exact.

### Remaining owner checks and evidence

During the original masking implementation pass, editor-only Computer Use observed the empty editor and native import/path panel, then **`timeoutReached (-10005)`** on Open and subsequent observation. A fresh final Release copy/tool session reached Open Project, but keyboard path navigation also timed out. No successful affected-interface screenshot or genuine mouse drag was obtained; no specific missing permission/app freeze is established and no broader access was requested. **Live Space/cursor/tool routing, actual display latency, layout and GUI workflow acceptance remain unverified.** Deterministic native/model simulations are not a GUI signoff. Photo zoom still enlarges the bounded 900/1800 preview; source-space points/native crops are verified, but no new full-source zoom tier was justified without live evidence.

Owner pass: (1) select a mask, zoom/pan, use Hand and hold/release Space, resume Add/Erase, exit/re-enter/release outside, switch masks, and check one-drag Undo/Redo; (2) use Easy Select Subject on deep/shallow/macro/hazy photos, compare Depth/Lift, refine/invert/delete, change local manual values, reset/reopen; (3) inspect native exports and supplied boundary crops for natural detail/selection and compare against the capped preview. Inaccurate Vision boundaries require brush refinement; hazy selection may require a manual mask. ENGINE 04.1 stays deferred; no next feature phase started.

Evidence: `/tmp/defract-mask-subject-export/` holds `verified-regression.xcresult`, build/test logs, paired CSVs, decoder isolation, reproducible probes/notes, source checks, disposable projects, exports, signed contact sheets and unscaled `native_*.png` crops. `review/EditorApp.app` is the final built copy. All eight pre-existing source hashes match; the additional shallow fixture was read only. Original media and user projects remain untouched. `.handoff/current/` stays at TASK plus the existing engine reference; no probes, exports, new permanent reports or dependencies added there or to Git.

## ENGINE 06 — final integration and owner review

Verified HEAD `ac8c25f` on Apple M1/16 GiB (MacBookPro17,1), macOS 26.5.2/25F84, Xcode 26.6/17F113, Release. **No production, shader, calibration, project-format, test or Xcode configuration changes were needed.** Existing coverage was reused rather than duplicated. No material new integration defect or supported-path crash was reproduced; this is not aesthetic approval or distribution certification.

**Release build passed; 96 maintained tests passed, 0 failed/skipped, in 82.449 s** (49 core/47 media). Source/analysis freezing, delayed work, legacy/neutral color, tone/HSL continuity, masks/brush/inverse/alpha, Vision subject trials, undo, geometry, missing sources/project lifecycle, export cancellation and codec tests pass. Photo gestures retain **13/39 intermediate publications at 10/40 ms**, bounded work and exact final pixels; video held-build, trim-end, source/project isolation and clock tests pass. The fixed native P811 Clarity+Dehaze crop remains **0.003922** maximum blue drop at Sharpening 0/40; ENGINE 05's noisy-shadow/edge response is unchanged. These are automated results, not mouse-drag/display-FPS observations.

### Combined workflows and output

An isolated, disposable project exercised **three rounds over seven sources (21 visits)**: P8110319, P8180561, P8170533, P7260075, P9010603, GX011123 and GX011247. It used current frozen source evidence, twelve 15 ms Easy updates per visit (including negative Water), persistent Temperature deltas, linear masks, an independent inverse and macro brush, Before/After, Undo/Redo, and Save → New → Open after each round. Final photo pixels equal the intended 1800-pixel adapter output; final installed video compositions equal fresh current-recipe frames. Reopened colors/masks/render-evidence choices match. Native video construction peaks at **one**; unchanged refresh retains the player/item. Initial profiles are pre-analyzed, so this does not measure cold import analysis or GUI control usability.

Fresh exports through **`EditorModel.startExport`**, with current combined edits/masks, were reopened and compared with the saved shared-render recipe:

| Output | Dimensions / format | Elapsed | Decoded mean RGB difference |
|---|---|---:|---:|
| P811 native PNG / Maximum | 1536×2048, 8-bit sRGB | 0.475 s | **0**, exact pixels |
| P817 native JPEG / Maximum | 4000×3000, 8-bit sRGB | 0.734 s | 0.005267 |
| GX011123 / Instagram | 1080×1920 H.264, Rec.709/audio | 2.746 s | 0.013906 |
| GX011247 / Maximum | **2988×5312 Main10**, Rec.709/audio | 2.618 s | 0.002174 |

Both requested 0–0.267 s trims decode to **0.266667 s**. Video comparison source/output PTS both equal **0.066733 s**; the reference uses full-source spatial grading and the same output framing. Native Main10 decodes eight frames with **four low-bit classes / 344 sampled unique luma codes**. This verifies actual codes alongside the 10-bit metadata; CGImage storage depth alone is not evidence of source precision. The maintained Main10 check separately retains four classes/118 codes. The independent maintained H.264/Main10 preview-export checks remain **0.0116602 / 0.00315991**. These are different recipes/sizes, not before/after speed or quality claims. No HDR/Log claim.

The ENGINE 05 standalone SIGTRAP did **not** recur in these four normal model exports or the maintained suite. Its original cause is still unconfirmed; the original standalone probe is not certified fixed. All eight selected fixture hashes remain unchanged. Indexed video inputs are 8-/10-bit **HEVC**; H.264 output is covered, but no original H.264 input fixture was present in this subset.

### Quality, cost and GUI boundary

Inspected fresh native export/reference crops and reused the still-current ENGINE 05 deep-water, hazy, macro, yellow, above-water and strong-Clarity comparisons. No new rectangle, hard mask seam or pronounced halo was observed. The modest Clarity correction preserves strong edges; source grain, compression softness, strong blue/cyan gamut boundaries and limited recoverable warm signal remain. This checkpoint intentionally adds no image-quality change. Stills and short clips do not establish universal temporal stability or scientific color calibration.

P811 moderate adapter smoke: one thumbnail miss, three warmups/20 warm materialized samples per size. Warm median/p95 **900: 9.09/10.32 ms; 1800: 25.89/36.11 ms**. Initial thumbnail-miss observations **30.83/80.21 ms** include decode/resample/render with an already-warm CI context. Timing includes an sRGB bitmap draw/readback, not SwiftUI presentation. The editing sequence's sampled footprint reaches **1390 MiB**; end-of-round samples are **801/887/540 MiB**. The same process later reaches **3273 MiB** after native masked-photo export and **2592 MiB** after native Main10 export, including accumulated caches/diagnostics. Native spatial processing remains resource-intensive. No linear-growth finding, long-session leak guarantee, GPU/codec speedup, occupancy/energy or display-FPS claim; export times above are single observations.

Computer Use accessed only a disposable fresh Release editor whose embedded Metal library matches the tested framework. Empty workspace and native Open panel/path selection were observable. Pressing Open then returned **`timeoutReached (-10005)`**; subsequent AX/screenshot calls, canonical-path reconnect and a fresh tool session also timed out. No successful media/inspector screenshot or pointer drag was obtained. The process remained alive; a one-second thread sample found the main thread idle in the application event loop, not blocked rendering. This does not establish an app freeze or a specific missing permission. No broader access was requested. **GUI import completion, live slider appearance, zoom, masks, play/edit and GUI export/persistence flows remain unverified in this pass.**

Evidence: `/tmp/defract-engine06/` contains logs/xcresult, source/recipe manifest, one native integration probe, the disposable `Integrated.defractproject`, timing/decoded-quality CSVs, ten labeled comparison sheets/crops and four fresh exports. Six review images reuse ENGINE 05 evidence with identical current code/source hashes; fresh `comparison_*.png` pairs are **shared reference versus decoded export**, not a new creative A/B. `REPRODUCE.md` identifies commands, recipes and boundaries. Disk remained ~26 GiB free. No instrumentation, source media, generated export or new permanent report is committed; handoff stays minimal.

### Owner review checklist and next decision

1. **Photo interaction:** import deep/hazy/macro photos; drag each Easy slider continuously for 20–30 seconds, including negative Water. Confirm intermediate feedback and correct final settle; switch to Advanced, add a delta, return to Easy, change its base, and check Undo/Redo, Before/After and Reset. Inspect supplied native crops: editor zoom is Fit-relative and enlarges the capped preview, not a full-source 100% rerender.
2. **Selections/detail:** test a gradient and Subject or manual Brush, refine/invert and toggle overlay off; check independent local/global edits and crop alignment. Review strong Clarity grain versus faint texture, yellow/reef colors and the exact P811 artifact crop at Sharpening 0/40. Approve the look separately from these numerical checks.
3. **Ordinary GoPro workflow:** play/pause, grade, seek/trim, rotate/crop and use a static gradient; export/reopen H.264 and Maximum HEVC, listen for audio continuity and inspect motion/gradients. ENGINE 04.1's special transport investigation remains deferred.
4. **Project/UI:** Save → New → Open a disposable mixed project and verify selected source, masks and values; check dirty Close/Quit → Cancel/Save. Complete the GUI export-sheet/preset check. No need to move originals for a missing-source test; maintained lifecycle coverage already checks it.

**Decision:** color-engine work is technically integrated, with owner interaction/visual signoff outstanding. Before public release, verify the advertised macOS 15 runtime and chosen distribution/signing flow (security-scoped access if sandboxed), plus the supported input/device/fallback matrix. Native-export memory and longer editing sessions warrant ordinary release QA. Formal displayed FPS is unmeasured, not a new automatic gate; HDR/Log/RAW are explicit product exclusions. **Stop after ENGINE 06 for owner review; no further phase or algorithm work is authorized automatically.**

## ENGINE 05 — color quality, fidelity and output precision

Baseline `31e8671`. **Retained one small quality correction:** positive global/local Clarity now converts the existing encoded-luminance noise estimate approximately into its log2-detail domain. The previous fixed-domain floor under-protected dark noise. No extra spatial stage, analysis, cache or buffer; no changes to Easy calibration, source protection, tone/gamut, Dehaze, Sharpening, dither, UI, persistence, photo scheduling or video implementation. `COLOR_ENGINE.md` documents the formula and limits. This is an explicit in-place pre-release v5/v6 correction: saved positive-Clarity grades with compatible nonzero noise evidence can look slightly less gritty; stored edit values are unchanged. No migration/version branch added.

### Diagnosis and visual evidence

Reviewed neutral/moderate W40/R40/L30/V40, strong W70/R70/L40/V70 and isolated/detail examples on P8110319, P8180561, P8170533, P7260075, above-water P9010603 and three GoPro clips. Source interpretation, evaluated recipes/analysis, geometry, destination and frame requests are frozen. Native 640-pixel crops show existing grain, compression and soft texture; the macro/yellow examples support restraining **added** shadow-grain contrast rather than blanket smoothing. The improvement is modest in normal Easy grades and more relevant to strong Advanced Clarity. Fine structure/edges remain; inspected comparisons show no new halo, seam, rectangle or highlight flattening. This is not general denoising or recovery of absent color/detail.

Chroma noise proxies were only **0.00000019–0.00055** in these compressed sources, below the current Auto ramp, despite visible texture/grain; they are not proof of clean chroma or reliable block-artifact detection. More smoothing was rejected without better evidence. P811's strong native water crop still has **98.25% any-channel ceiling occupancy**, with retained blue gradients; that is not an all-white/luminance clip. No convincing new tone/gamut or dither defect justified changing those algorithms. Existing saturated water, source softness and baked-in noise remain.

The new deterministic noise/edge regression **fails the old framework and passes the new one**. Added dark-patch detail falls **0.00010856→0.00004039** mean absolute linear change (~63% less added response), while the strong-edge response stays **0.00363715**. This measures the Clarity contribution, not total image noise removal. Alpha, grayscale neutrality, finite output, frozen absence of analysis and zero bypass are checked. Eighteen of twenty float-output integrity cases match exactly: renderers 1–4, neutral, negative/no-evidence Clarity and 8-/10-bit dither controls; only analyzed positive Clarity in v5/v6 differs. Eleven real neutral photo comparisons and nine neutral video frames also match exactly. Strong real-media crop mean RGB deltas are small (**0–0.0000413**); flat-patch gradient proxies do not establish broad denoising gains.

### Output, regression and measured cost

**Release build passed; all 96 tests passed, 0 failures/skips, in 81.341 s** (49 core/47 media). ENGINE 02 still delivers **13/39** intermediate photo previews at 10/40 ms; exact final output and ENGINE 04 held-build/source/project/trim/clock tests pass. The native P811 artifact remains **0.003922** maximum blue drop at Sharpening 0/40, with the exact decoded **x0/y1800/480×248** crops inspected. H.264/Main10 preview-export sampled differences are **0.0116602 / 0.00315991** (previous H.264 0.0115241); no expectation was relaxed. Original-media, mask/alpha, audio, orientation, codec and save/undo tests pass.

Matched one-second 540×960 exports (trim 0.4–1.4 s) retain Rec.709/audio; JPEG/PNG retain 8-bit sRGB. Main10 reports actual decoded 10-bit, **four low-bit classes / 506 sampled unique luma codes across 31 frames** in both arms; three decoded before/after frame comparisons are identical. The maintained precision test independently retains 118 codes/four classes. H.264 decoded old/new RGB differences at three requested times are **0.00675–0.00904**, including re-encoding; they cannot isolate a noise improvement. Checked equal sample grids and the middle frame's actual timestamp; adjacent-frame matching is worse. Inspected decoded frames and retained short clips; no sustained flicker/display-FPS or universal temporal-quality guarantee is claimed. Output precision/dither were verified unchanged, not improved by metadata alone.

M1/16 GiB, macOS 26.5.2 (25F84), Xcode 26.6 (17F113), Release. Paired changing-input render control: separate normally cached contexts per arm, three warmups/20 samples, alternating arm order, manual 60/25 protection dominates Auto, Clarity60/Dehaze50/Sharp40, same evaluated grade. Explicit CGImage creation and data materialization to sRGB; video-source rows are a render proxy, not AVPlayer FPS. Median/p95 ms:

| Source / long edge | Before | After |
|---|---:|---:|
| P811 / 900 | 9.16 / 9.43 | 9.05 / 9.32 |
| P811 / 1800 | 26.29 / 27.59 | 26.20 / 27.41 |
| P811 / native 2048 | 33.18 / 34.23 | 33.02 / 33.40 |
| P817 / 900 | 8.15 / 8.44 | 7.97 / 8.32 |
| P817 / 1800 | 21.44 / 22.83 | 21.43 / 21.99 |
| P817 / native 4000 | 92.91 / 95.82 | 92.60 / 96.36 |
| GX011123 / 1920 | 28.39 / 34.39 | 28.42 / 35.18 |
| GX011247 / 1920 | 33.54 / 44.18 | 33.53 / 44.02 |

No meaningful render-cost increase or speedup established. An independent whole-adapter ABBA process sequence (two repeats, 20 changing photo samples/10 exact video requests per case) includes decoder/seek overhead: video medians **279–303→285–305 ms**, not evidence of shader slowdown or playback FPS. Photo native medians stay ~30/82 ms moderate and ~35/98 ms demanding. Process footprints peaked **1833/1833 MiB** in that comparative sequence and **2018 MiB total** with two render-control contexts; these are diagnostic/native-cache costs, not ordinary editor memory or per-arm VRAM. No added graph stage; hardware pass counts/energy were not reprofiled. Single export observations: H.264 **5.47→4.82 s**, Main10 **3.66→3.29 s**; not paired speedup claims.

### Evidence and remaining limits

Compact review entry points under `/tmp/defract-engine05/`: `comparison_isolated_P8170533.png`, `comparison_P8170533_strong_subject_crop.png`, `comparison_P7260075_strong_yellow_crop.png`, `comparison_artifact_40.png`, `comparison_decoded_GX011123.png`, and `exports-{before,after}_GX011{123,247}.mp4`. `REPRODUCE.md`, frozen recipes/hash manifest, quality/timing CSVs, two optional native probe/review files, logs and the xcresult provide reproduction details. All eight original hashes are unchanged. Obsolete prototype helpers and full-size diagnostic PNGs were removed; no media/build artifact is committed. Handoff remains only task/master files.

Disk was checked repeatedly (~2.6 GiB initially, ~0.44–0.52 GiB late); verbose failure diagnostics were disabled. One standalone export probe terminated in an uncaught-error SIGTRAP with empty stderr; its cause is **unconfirmed**. A later isolated rerun with explicit error handling exported both codecs successfully, and the maintained suite passed. The initial new test used an overly tight 35% bound (observed 35.12%); the retained meaningful gate requires at least 50% suppression and demonstrably fails the old renderer. No production algorithm was changed to fit that assertion. No new GUI pass or macOS 15 execution is claimed.

**Stop after ENGINE 05.** Owner review should assess faint texture versus grain under strong positive Clarity and decoded 8-bit clips. Larger noise/compression or gamut interventions require stronger evidence and separate approval; no subjective color calibration was attempted. ENGINE 06 may perform the approved final integration/owner checks after review; it was not begun. ENGINE 04.1 remains deferred.

## ENGINE 04 — video delivery and preview integration

Baseline `4d57a8e`. Retained two related changes in `EditorModel`: one video worker/latest-pending request with 16 ms active-gesture pacing and unchanged-state reuse; conditional trim-end assignment, avoiding the observed clock reset from reassigning an already-invalid end. Same-source edits retain the player/item. Context/generation guards reject stale source/project/trim/presentation work and hold the worker slot until uncancellable native work returns. No renderer, media adapter, grading, shader, UI, export or persistence-format change. Photo adapter investigation produced no justified production change.

**Release build and all 95 maintained tests passed, 0 failures/skips, in 114.643 s** (48 core, 47 media; Nov 14). Four new real-media tests cover bounded held startup, latest exact recipe, unchanged-state reuse, trim/mask/Undo/Redo, source/New/Open isolation, stale failures, paused buffer changes and playing-clock continuity. ENGINE 02 still delivers **13/39** intermediate photo previews at 10/40 ms, with exact final pixels. Native artifact blue drop remains **0.003922** at Sharpening 0/40; H.264/Main10 preview-export differences remain **0.0115241 / 0.00315991**. Actual Main10 decoded output retains four low-bit classes/118 unique luma codes. Audio, Rec.709, geometry, trim, alpha and project regressions pass. Six indexed original SHA-256 hashes rechecked unchanged. Xcode's subsequent OS-log archive failed with ENOSPC; both the complete test log and xcresult summary independently confirm 95 passes.

### Paired video measurements

Apple M1/16 GiB, macOS 26.5.2 (25F84), Xcode 26.6 (17F113), Release. Same-process old/new model, counterbalanced order, two repeats per source/grade, frozen compatible full-clip analysis. GX011123 (8-bit) and GX011247 (Main10 **SDR**) preview buffers are upright 1080×1920. Moderate is W40/R40/L30/V40; demanding adds Clarity60/Dehaze50/manual Noise60/25/Sharpening60. No per-frame analysis. BGRA polling every ~5 ms includes sampled fingerprints; diagnostic players disable automatic stalling waits. This is not the app's display path or a source-cold decoding test.

Select + 40 synchronous edits + release before publication, three counterbalanced repetitions/source: **42 constructions/peak concurrent 42 → 1/1**. Median first **player publication**, GX011123 **117.90→13.07 ms**, Main10 **110.23→13.49 ms**. This establishes startup resource bounding, not decoded first-frame latency.

Warm paused 40-edit streams, nominal 10 ms input; medians across four source/repeat observations:

| Grade | Constructed/installed, old→new | Distinct returned buffers during input | Process CPU ms, old→new | Last input→last install ms |
|---|---:|---:|---:|---:|
| Neutral | 41→29 | 33.5→27.5 | 414→338 | 14.55→9.18 |
| Moderate | 41→29 | 19→14 | 722→852 | 14.05→12.89 |
| Demanding | 41→29 | 10.5→11 | 1098→922 | 18.41→12.25 |

The cap trades some very-fast feedback for bounded work; **CPU and delivery do not improve consistently**, particularly moderate grades. At 40 ms, constructions are 41→40 (no duplicate release), returned-buffer medians 39→39, 39→39.5 and 36→37. Last-install latency falls ~47–49→4–6 ms primarily by removing that release rebuild. Every one of 24 final installed-composition comparisons matches a fresh exact-recipe frame at 0.5 s with **zero mean RGB difference**. CI callbacks count requested frames handed back, not GPU completion. `videoComposition` is copied; KVO install counts, rather than pointer matching, are authoritative.

First returned buffer including setup/readiness/seek was **161–464 ms old / 144–351 ms new**; no isolated decode speedup claimed. Separate 2.2 s steady windows returned **43–61 / 46–61** unique PTS; both arms totalled **35** gaps above 1.5 frame durations. Per-window arrival medians were **33–43 / 31–45 ms**, p95 **37–144 / 37–97 ms**, maxima up to **222/228 ms**. These are buffer observations, **not screen FPS or dropped displays**. Sampled same-process footprints reached **723/708 MiB**, including the output/readback probe and accumulated warm caches; no per-arm GPU allocation or long-session leak conclusion.

Repeated playing composition replacement still yielded only **0–4** output buffers during input despite an advancing clock, in both models. Host-time/item-time polling, output notifications and a fresh tap did not resolve it; extra taps also disturbed transport. An isolated unchanged-end-only arm reproducibly reset to time zero/rate zero; the retained fix and maintained test address that specific defect. They do **not** prove continuous playing frame/color delivery solved. Computer Use in a separate Release editor confirmed GX011123 display, playhead movement and visible stepped Light changes; screenshots are in the task conversation. Sustained dragging, audio continuity by listening, temporal shimmer and actual dropped display frames remain unverified.

### Controlled photo adapter result

P8110319 frozen ENGINE 03 profiles, normal production context, three warmups/20 samples per state/size, counterbalanced cache-state order. Each trial first materializes a warm result, then times actual adapter CGImage creation and a full sRGB RGBA8 CGContext draw separately. Creation median ms:

| Grade / pixels | Hot | CI caches cleared | Thumbnail miss |
|---|---:|---:|---:|
| Neutral / 900 | 2.03 | 3.20 | 19.88 |
| Neutral / 1800 | 6.91 | 9.66 | 51.60 |
| Moderate / 900 | 8.58 | 12.03 | 26.43 |
| Moderate / 1800 | 29.81 | 38.32 | 72.99 |
| Demanding / 900 | 9.63 | 14.78 | 27.67 |
| Demanding / 1800 | 31.85 | 41.04 | 76.58 |

Hot creation p95 is **2.19–10.50 ms at 900 / 7.21–37.15 at 1800**. Subsequent draw medians are **0.19–0.54 / 0.84–1.96 ms** across cache states. A miss includes decode/resample/upload/render, not pure decoder time. Footprint samples **92–518 MiB**; native demanding PNG spot export **0.286 s** (single observation). Cache state explains substantial adapter variability; no evidence supports a display-copy rewrite or an ENGINE 02 regression. Shared-renderer quality regressions include P811 and macro P817; matched adapter timing is P811 only, not a cross-scene calibration claim.

Evidence/reproduction notes: `/tmp/defract-engine04/` holds frozen recipes, hashes, final paired/event/playback CSVs, startup/end-time/photo controls, one optional probe/reference pair, logs and focused/full xcresults. Temporary instrumentation was removed before the final normal build/tests; no diagnostics/media are committed. Low disk interrupted diagnostic collection and one tool approval initialization; freeing task-owned prior ENGINE 03 result-bundle space resolved tool access (its console log remains). No original media, project or unrelated data was removed. Handoff remains only task/master files.

**Stop after ENGINE 04.** Recommend a separate focused transport/display validation task before broad ENGINE 05 calibration: reproduce playing-edit delivery in the actual player layer, distinguish output-tap behavior from presentation stalls, and measure sustained display/audio continuity. Spatial GPU work remains expensive; this checkpoint bounds lifecycle waste and fixes a clock defect, without claiming a general playback speedup. macOS 15 execution, energy/occupancy and long-session memory remain unverified.

## ENGINE 03 — shared spatial pipeline

Baseline `a774fa1`. **Retained one small optimization:** omit local protection fields when both demand components are globally dominated. Their masked maximum cannot change the global field. Local demands exceeding either global component remain; disjoint local masks cannot dominate each other. No shader, Clarity/Dehaze/Sharpening algorithm, coefficient, UI, renderer version, persistence, adapter, video architecture or photo-scheduler change. `DEV_NOTES.md` records the contract.

**Release build and all 91 maintained tests passed, 0 failures/skips, in 122.5 s** (48 core, 43 media). Two added tests cover globally dominated fields, one-channel excess, disjoint local protection and ordered global/local Clarity composition. Focused spatial/decoded-output checks also passed. ENGINE 02 streams still delivered **13 distinct previews during 10 ms input and 39 during 40 ms input**, with one render active and exact final pixels. Native Clarity+Dehaze blue drop remains **0.003922** at Sharpening 0/40; maintained H.264/Main10 preview-export differences remain **0.01152 / 0.00316**. Existing alpha, neutral/version, deltas/undo, analysis freeze, project/source switching, trim, audio, orientation and codec checks pass.

### Measured benefit and limits

Release, M1/16 GiB, macOS 26.5.2/Xcode 26.6. Reused frozen ENGINE 01 source/profile/analysis/effective recipes. A test-only old protection/visibility reference was first validated against unchanged production output. Full matrix: P811 at 900/1800/native 1536×2048; hazy P818 and macro P817; GX011123/GX011247 at 1920 long edge, three decoded frames requested at 0.3/0.6/0.9 s (actual 0.266933/0.567233/0.867533 s). Main10 is Rec.709 **SDR**; its generated CGImage storage was 16-bit, not new source precision.

Twenty counterbalanced A/B samples follow three warmups, with fixed and changing recipes/inputs, normal caching and diagnostic-only uncached RGBAh contexts. Changing input uses a recorded tiny source gain plus exposure change; video also changes decoded frame. Waited RGBA8/sRGB destinations report wall/CPU/kernel time, passes, pixels and sampled footprint. Initial shared-context A/B reused common intermediates; accepted targeted timings below instead use **separate warmed contexts per arm**. p95 is nearest rank. These are render/graph measurements, not onscreen FPS.

Direct protection graph construction, 20 warmups/200 counterbalanced samples, global manual Noise 60/25:

| Dominated masks | Before median / p95 µs | After median / p95 µs |
|---|---:|---:|
| 0, control | 66 / 83 | 66 / 82 |
| 1 | 248 / 274 | 74 / 90 |
| 3 | 591 / 650 | 76 / 92 |

Thus three-mask preparation saves about **0.52 ms (87%)**, without executing a GPU pass. Complete changing-input demanding rendering with three ordered local color/Clarity masks shows a smaller benefit (wall median / p95 ms):

| Long edge | Normal caching, before → after | Uncached diagnostic, before → after |
|---|---:|---:|
| 900 | 22.78 / 24.94 → 21.09 / 22.52 | 23.48 / 25.94 → 22.21 / 24.42 |
| 1800 | 72.14 / 79.15 → 70.43 / 76.69 | 73.15 / 81.70 → 72.00 / 80.94 |
| Native 2048 | 89.94 / 124.15 → 89.19 / 109.26 | 94.36 / 117.48 → 93.21 / 112.37 |

The 900-pixel median gain is roughly **5–7%**; native gains are small and tails variable. CI pass counts remain **86 normal / 88 uncached** for this combined three-mask case. This is principally a preparation simplification, **not a substantial spatial-GPU speedup**. Comparative multi-context diagnostics sampled about **2.0 GiB** peak process footprint, including full linear comparison buffers; this is neither ordinary editor memory nor a per-arm VRAM/leak measurement. No retained cache/pool/resource was added.

### Rejected candidates and remaining costs

Center-opponent reuse in the 5×5 shader was slower in the pilot and was removed. Eliding the first pure-local-Clarity guide clamp kept pixels equal but gave no consistent benefit (native normal three-mask median 44.23→45.22 ms; 1800 uncached 40.28→39.17 with worse p95); it was also removed. Guides remain specific to each already-blended input. Reusing one guide across ordered masks or moving nonlinear opponent conversion before fractional source sampling would change calculations. Dehaze and output Sharpening already bypass at zero; no justified related optimization was retained.

Uncached 1800-pixel Clarity still needs **23→62 CI passes** for one→three local color/Clarity masks, or **22→59** for pure local Clarity. Pass counts include conversions/tiling. GPU work, interpolation and guided-filter intermediates remain the main unresolved costs; instruction-level occupancy/energy were not measured. No-mask adapter controls varied across phases despite unchanged code: moderate 900 medians **8.36–8.56 ms**, 1800 **24.12–36.77 ms**; demanding **9.13–10.08 / 35.28–38.48 ms**. This confirms cache/process history matters; it does not establish an ENGINE 02 regression or an adapter speedup. Changing-frame CGImage video controls showed no consistent gain and are not AVFoundation playback timings.

### Quality, actual exports and evidence

All **82 full-matrix** old/new comparisons were byte-identical in linear RGBAf and encoded RGBA8, including native combined masks. Thirty focused pure-guide comparisons were also identical before that candidate was rejected. Inspected matched native P811 border/water, P818 hazy texture and P817 macro crops; baseline grain/softness persists, with no observed new seam, halo or waxiness. The exact decoded P811 **x=0/y=1800/480×248** crop was separately captured from strong three-mask PNG exports and visually inspected; the maintained Sharpening 0/40 artifact check also passed.

Actual native three-mask JPEG/PNG exports decoded **pixel-identically** to matched legacy-reference encodings (8-bit sRGB), taking **0.110 / 0.299 s** in one observation each. One-second 540×960 production H.264/Main10 exports took **7.35 / 4.08 s**, including decode/render/encode/validation. Decoded frame differences from the corresponding ENGINE 01 exports were **0 / 0.00000276**; inspected both frames. Rec.709, upright dimensions, audio and actual Main10 four low-bit classes were checked. These unpaired export times are not speedup claims. Six source SHA-256 hashes are unchanged. No sustained playback/display FPS, temporal-shimmer guarantee, long-session memory result or macOS 15 execution is claimed.

Evidence is under `/tmp/defract-engine03/`: frozen recipes/source hashes, 6,560 full-matrix and 2,400 isolated timing rows, quality CSVs, one optional probe/reference library, compact crops/decoded exports, logs and xcresults. An initial new-test single-pixel threshold failed and was replaced by a covered-region check; its first compound expression exceeded Swift's type checker and was simplified to loops. Final focused and full runs are green. Temporary methods were removed and `MediaIntegrationTests.swift` restored byte-for-byte. Disk was checked before diagnostics (~2.1 GiB free) and remained sufficient; most retained diagnostic size is Xcode's full result bundle. Handoff remains only task/master files; no media/build/export artifact is committed.

**ENGINE 03 stops here.** Recommend ENGINE 04 profile actual video composition lifetime/edit storms and frame delivery, plus photo-adapter materialization under controlled cache/load. Preserve this small gain and ENGINE 02 delivery; a larger spatial GPU rewrite needs separate quality justification and native changing-input evidence.

## ENGINE 02 — responsive photo preview scheduling

Baseline `c38a337`. Replaced the restarting photo debounce with one in-flight render and one latest-pending snapshot. Gestures start immediately and subsequent starts are paced at 33 ms or the render duration, whichever is longer. Ordered same-gesture completions can publish while input continues; incompatible generations are rejected. Release/Save/transition finishes request the exact final 1800-pixel recipe and invalidate old 900-pixel work. No grading, shaders, media adapters, video architecture, UI or project-format changes. See `DEV_NOTES.md` for the cancellation contract.

**Release build passed; all 89 maintained tests passed, 0 failures/skips, in 121.0 s** (46 core, 43 media). Three new tests cover distinct intermediate deliveries, final full-pixel equality, short Easy/single Advanced edits, masks/Undo/Redo, held-render source switching, coalescing and same-ID New/Open project replacement. Existing delayed-analysis/frozen-grade tests pass. The native Clarity+Dehaze blue-drop measure stays **0.003922** at Sharpening 0/40; H.264/Main10 preview-export differences stay **0.01152 / 0.00316**. Decoded Main10 retains all four low-bit classes; Rec.709, audio, orientation, alpha, PNG and original checks pass. Six ENGINE 01 source SHA-256 hashes were rechecked unchanged. Existing AppIntents/AVFoundation diagnostic messages remain; no new test failure.

### Delivery and bounded-work evidence

Same M1/16 GiB, macOS 26.5.2/Xcode 26.6, Release. Re-ran the already-built pre-change continuous test **before rebuilding**: zero during-motion deliveries in all four cases, final pixels equal. Revised measurement uses those exact frozen P8110319 source/analysis/grade recipes, 40 exposure changes of 0.002, three repeats per case. After values below are medians of the three per-stream results; before is the same-session single reproduction. Times are milliseconds. Observers record publication and fingerprint materialized pixels; these are **model proxies, not displayed frames/FPS**. Nominal sleep spacing includes observer/run-loop overhead.

| Grade / input period | During-motion distinct publications, before → after | First publication | Publication interval | Input stop → final 900, before → after | Release → 1800, before → after |
|---|---:|---:|---:|---:|---:|
| Moderate / 10 ms | 0 → 14 | 11.1 | 34.6 | 69.2 → 32.8 | 30.2 → 33.1 |
| Moderate / 40 ms | 0 → 39 | 10.6 | 45.1 | 50.7 → 14.4 | 33.7 → 41.7 |
| Demanding / 10 ms | 0 → 14 (range 13–14) | 13.1 | 34.1 | 57.1 → 32.2 | 34.5 → 36.4 |
| Demanding / 40 ms | 0 → 39 | 10.3 | 44.9 | 55.4 → 15.2 | 37.5 → 44.0 |

Each 10 ms stream started **15** drag renders and coalesced **25/40** inputs; 40 ms streams started **40**, coalescing zero. Every stream then delivered one final 1800-pixel image. Interval p95 across individual streams was **35.4–38.8 ms** at 10 ms input and **47.7–49.1 ms** at 40 ms. Final 900- and 1800-pixel materialized sRGB RGBA8 pixels match the current shared renderer exactly in maintained tests; frozen-recipe measurement also checks final 900 pixels. Concurrent photo render calls peaked at **one**, including cancelled held work across project/source changes. The pending slot stores only the newest request; replaced pending recipes never start.

Three additional demanding **300-event** streams delivered **103–105** distinct previews before the final input, started **105–107** drag renders and coalesced **193–195** inputs each. Their median intervals stayed **34.3 ms**; sampled process footprint settled at **492.05 → 492.17 → 492.21 MiB** after release. Across all measured phases footprint observations were roughly **356–591 MiB**. CPU time was **160–211 ms** per fast 40-event stream, **552–679 ms** per slow stream and **1.42–1.56 s** per sustained stream, including test fingerprint/materialization overhead. These short rounds establish bounded scheduling, not a long-session leak, energy or GPU-occupancy guarantee. Useful intermediate rendering necessarily does more work than the starving baseline.

### Adapter cost, practical UI and limits

Source-cache-hit adapter medians/p95, three warmups and 20 samples, using the same frozen recipes and timing boundary as ENGINE 01 (pool drainage excluded):

| Grade / size | ENGINE 01 median / p95 ms | ENGINE 02 median / p95 ms |
|---|---:|---:|
| Moderate / 900 | 7.52 / 9.77 | 8.82 / 10.85 |
| Moderate / 1800 | 27.05 / 46.84 | 41.69 / 57.23 |
| Demanding / 900 | 8.36 / 9.48 | 15.61 / 17.24 |
| Demanding / 1800 | 26.14 / 28.67 | 47.35 / 51.11 |

**No adapter/GPU speedup is claimed.** Adapter code is unchanged; source/profile/size/sample count match, but process/cache history and system load were uncontrolled. The first new probe also included pool drainage and was corrected in a separate focused run; both raw files are retained with that distinction. Higher adapter times remain a performance limitation. Whole-suite time also rose from 76.6 s: the unchanged full-clip orientation test took 40.9 vs 22.2 s and Main10 export 19.7 vs 11.6 s. These unpaired runs do not establish a cause or a video improvement. No render quality or algorithm was changed to compensate.

Computer Use accessed only the Release editor. Imported P8110319, stepped Advanced Exposure to +0.60, switched to Easy, moved Water Color to +40 and used Undo to +20; screenshots in the task conversation confirm visible image/setting updates. Import-time AX timeouts resolved with a fresh state query; pointer drags did not reliably change the controls. **Continuous pointer/display pacing, flicker and true dropped display frames remain unverified**; timed model tests establish the starvation fix. No macOS 15 execution or new GPU occupancy/thermal profiling was performed.

Evidence: `/tmp/defract-engine02/` contains the same-session baseline, frozen recipes, raw input/render-start/render-end/publication CSVs, three-repeat/sustained summaries, matched adapter samples, one reusable optional probe, build logs, focused/full xcresults and reproduction notes. Temporary extensions were removed; the final maintained test file is byte-identical to the full-suite input. Handoff remains only the task and active master plan. Initial disk exhaustion blocked writes/builds until the user freed space; no unrelated files/media were removed.

**Stop after ENGINE 02.** Recommend ENGINE 03 investigate the already-measured shared spatial protection/local Clarity graph and resource costs under changing inputs, retaining native artifact/detail/alpha and decoded-output checks. The adapter/export variability above warrants controlled cache/load measurements there; no such production optimization was begun here.

## ENGINE 01 — audit baseline

Baseline `134fe29`. **No production optimization, color math, Easy coefficients, UI, persistence or project changes.** The actual shared pipeline is mapped in `DEV_NOTES.md`. Release (`-O`), Apple M1/16 GiB, macOS 26.5.2 (25F84), Xcode 26.6 (17F113).

### Build, evidence and method

Release build succeeded. The full maintained suite passed **86 tests, 0 failures, 0 skips**, in **76.6 s**. Logs: `/tmp/defract-engine01/{build,regression}.log`. Xcode later pruned its rolling xcresult; all 86 passed case records remain in the complete log. The native artifact test retained its **0.003922** maximum sampled blue drop with Sharpening 0/40. H.264/Main10 preview-export sampled differences remain **0.01152 / 0.00316**; decoded Main10 retains all four low-bit classes, Rec.709, audio and upright geometry. Transient audit probes passed after a syntax fix, CSV naming correction and playback setup correction (graded variants must adopt ready analysis instead of inheriting the import fallback flag); one bounded trace intentionally killed its test process at the 15-second limit, not a regression failure. Maintained test source was restored byte-for-byte afterward.

Six indexed originals were present and SHA-256 unchanged: P8110319, P8180561, P8170533, P9010603, GX011123 and GX011247. Exact profiles/interpretation/effective recipes and ordered masks are in `*-recipes.json`; source hashes, extents, raw/summary CSVs, one reusable probe, three sheets, native crops, fixed artifact PNG and four one-second decoded-video references are under **`/tmp/defract-engine01/`**. See its `REPRODUCE.md`. Handoff remains only `TASK.md` and the active master plan.

Neutral truly has zero grade/masks/sharpening/manual noise, Auto off and no render analysis. Moderate is current W40/R40/L30/V40 with saved evaluations. Demanding adds Clarity 60, Dehaze 50, manual Color/Luminance Noise 60/25 and Sharpening 60. Singles isolate color, protection, Clarity 40, Dehaze 30 and Sharpening 40. Mask cases have one/three ordered radial/linear/inverse gradients, local Exposure 0.25/Aqua Hue 10, with separate local Clarity 20 cases. Diagnostic output is RGBA8/sRGB, working RGBAh; fixed video dither index 15 and 8/10-bit target amplitudes are recorded. Actual video delivery/export uses the production Rec.709 path. Source Main10 is **10-bit Rec.709 SDR**; its generated analysis CGImage storage was 16-bit, not proof of additional source precision.

### Costs that were measured

Standard batches use three warmups and 20 samples; p95 is nearest rank. Native completed-render smoke uses eight samples (median/range only), first-load/export observations one, analysis two. OS disk caches/background load were uncontrolled. Available disk briefly fell near 0.1 GiB, later >4 GiB; audit-generated large PNGs were compacted without touching user files. Treat tail/first-load results as this machine's observations, not guarantees.

| P811 photo path | 900 px median / p95 ms | 1800 px median / p95 ms |
|---|---:|---:|
| Neutral preview adapter, source-cache hit | 1.42 / 1.49 | 6.42 / 9.82 |
| Moderate adapter, source-cache hit | 7.52 / 9.77 | 27.05 / 46.84 |
| Demanding adapter, source-cache hit | 8.36 / 9.48 | 26.14 / 28.67 |

Moderate thumbnail-cache misses took **23.9/71.8 ms** at 900/1800 (one each). Hot graph construction was ~0.01–0.23 ms; changing tone/mixer tables measured **0.14/0.75 ms median** over 100 samples. These are CPU/adapter measurements, not onscreen latency.

A key correction: repeated fixed inputs reused CI spatial intermediates, hiding actual work. In counterbalanced waited-bitmap diagnostics at 1800 px, cached Clarity reported one pass/~1.17 ms kernel time; disabling only diagnostic intermediate caching exposed **20 passes/~6.96 ms**. This is not a proposed production setting.

| Waited diagnostic graph | Wall median / p95 ms | CI kernel median ms | CI passes |
|---|---:|---:|---:|
| P811 moderate, 1800, uncached | 21.17 / 23.29 | 16.38 | 26 |
| P811 three local Clarity masks, 1800, uncached | 33.77 / 34.59 | 27.41 | 62 |
| Main10 moderate, 1080×1920, uncached | 36.78 / 40.15 | 13.56 | 25 |
| Main10 demanding, 1080×1920, uncached | 44.12 / 46.79 | 19.81 | 30 |

Isolated P811 protection/dehaze/sharpening kernel medians were **7.34/5.01/4.59 ms**, including their diagnostic output conversion, versus neutral **1.74 ms**. CI counts include conversions/tiling/cache effects, not one hardware pass per Swift filter. The CGImage-backed video diagnostic includes upload/conversion/readback costs that do not describe AVFoundation's buffer-backed playback route.

Native 2988×5312 Main10 default CGImage creation misleadingly took ~0.2–0.5 ms. Explicit immediate creation instead measured **52/145/197 ms** for neutral/moderate/demanding; waited uncached bitmap kernel times were **8.9/83.1/138.6 ms**, with 4/96/116 CI passes. Native sample requested 0.5 s and decoded actual 0.467133 s. No FPS is inferred from these numbers.

Native PNG exports took **0.164/0.194/0.189 s** for P811 neutral/moderate/demanding; 12 MP hazy/macro observations were **0.71–1.01 s**. One-second 540×960 8-bit H.264 exports took **0.75/4.87 s** neutral/moderate, HEVC Main10 **0.47/8.70 s**. They grade native source before resize. These include decode/render/encode/validation; no encoder-only attribution or speedup claim.

### Responsiveness, playback and memory

**Confirmed photo preview starvation during continuous input.** Forty changes at 10/40 ms periods delivered **zero previews during motion** for both moderate and demanding grades. Final 900-pixel publication arrived **54–84 ms after the last event**; release-to-1800 took **28–38 ms**. Final pixels matched the intended latest recipe (sampled difference zero). The source restarts a 35 ms sleep on every event and rejects superseded renders. Faster GPU work alone cannot remove this scheduling behavior. These are model-publication proxies, not pointer/display measurements.

Final warm composition construction measured ~**1.3–1.5 ms median** (12 per grade); a 30-edit burst took **37–47 ms** to install the final composition. Earlier batches varied up to ~2.8 ms / 60 ms. Photo model delivery was ~83 ms in a process-first sample versus ~16 ms after warmup. First video-player publication varied from **51 ms to 2.35 s** across unmatched process/cache states; full-clip analysis was **1.24–3.54 s**. Trimmed three-frame analyses separately took ~0.69–0.77 s, photo ~48–105 ms. Do not call those per-frame render costs or a regression between matched runs.

Actual AVPlayerItemVideoOutput polling produced 1080×1920 BGRA buffers. Over ~2.5 s, neutral/moderate/demanding yielded **65/66/67 unique display times**, no >1.5-frame PTS gaps, first buffers **77/109/96 ms**. Arrival median/p95 was ~**35–36/37 ms**, with **204–311 ms maximum startup gaps**. Polling/clock stalls and startup are therefore distinct from PTS gaps. Access-log dropped-frame data was nil. No onscreen FPS, true dropped-display count or sustained-playback guarantee was measured.

Sampled process physical footprint reached **1.81 GiB** in the broad native-export batch and ~**555 MiB** in the final analysis-ready workflow run; bounded repeated edit batches settled without demonstrated linear growth. This is not a long-session leak test. The bounded Metal trace recorded ~**2.0 GiB peak allocated Metal resources** under a two-context stress workload, not resident VRAM or ordinary editor usage. CI kernel timings/pass counts and process CPU deltas are retained. Raw CPU stacks did not yield reliable function attribution; GPU occupancy, energy and thermal behavior were not established. Trace timings were excluded from the benchmark tables.

### Quality, priorities and ENGINE 02 recommendation

Inspected the baseline sheets, decoded H.264/Main10 frames, native noisy/detail/water crops, the exact fixed artifact region and a mask-boundary crop. No obvious rectangular recurrence or new hard mask seam appeared. Demanding protection softens macro texture; strong grades emphasize water grain. In P811, any-channel sRGB ceiling fraction was **30.7% neutral → ~49% graded**, with zero all-white pixels; this is a gamut-boundary diagnostic, not proof of lost luminance detail. Parrot highlights already clip in neutral and clip more after grading. Baselines preserve these existing risks for later quality work; no correction or aesthetic approval is claimed. Shimmer, GUI presentation and macOS 15 remain unverified.

1. **Photo scheduling — first recommendation.** Directly reproduced zero live deliveries during motion, despite sub-millisecond scheduling and single-digit-ms interactive adapter times. ENGINE 02 should replace trailing-edge starvation with bounded in-flight/latest-pending photo work, preserving 900/1800 quality, stale/source guards and Task 06 freezing. Validate several intermediate latest-recipe deliveries during a continuous gesture, final pixel equality, source switching/undo/masks and the full suite. No grading or shader changes in that focused scope.
2. **Spatial graph/protection/local Clarity.** Measured kernel cost and 20–62 uncached passes establish meaningful work. Investigate redundant input/constant-field preparation and the 5×5 protection kernel before changing math; repeated neighboring transfer conversions are a source-level hypothesis, not a traced instruction bottleneck. Guided-filter rewrites carry higher artifact/detail risk. Validate native fixed crops, alpha/ordering and decoded outputs under changing inputs, not only hot repeated frames.
3. **Video startup/transport/composition lifetime.** Decode, startup variance, memory and discarded composition construction warrant matched profiling. Coalescing may help edit bursts; current measurements do not justify a new renderer, direct-Metal display stack or texture pool. Separate cached source analysis from frame delivery and prove a user-facing benefit before altering this boundary.

**At ENGINE 01 completion**, no production optimization had started. ENGINE 02 results above supersede the photo-scheduling recommendation.

## Prior Adaptive Easy TASK 07

Baseline `0c2e16f`. Strengthened the single current Easy mapping, reusing Task 06 state reliability. Changed only calibration and focused tests; no new shader, source-analysis pass, UI, migration or renderer version. Exact equations are in `COLOR_ENGINE.md`.

### Verified results

Release build succeeded. The maintained full suite passed **86 tests, 0 failures, 0 skips**, in **94.3 s** (46 core, 40 media). Logs are `/tmp/defract-task07/build.log` and `/tmp/defract-task07/full.log`. Three new tests cover zero/low-confidence signed Water, near-zero continuity, absent/noisy-red protection and real shallow photo/video preview/export. Existing delta, masks, undo/reset, frozen pixels, selection/trim/project and native artifact tests pass. Decoded Main10 still contains all four low-bit classes; orientation, audio and Rec.709 checks pass. Mixed H.264/Main10 sampled preview/export RGB differences are **0.01152 / 0.00316**. The native Clarity+Dehaze drop remains **0.003922** with Sharpening 0/40.

The initial evidence reader missed CRLF rows; an explicit 17-source count fixed that probe. Four old coefficient-dependent tests required current-mapping assertions, including changing Temperature base with a retained Advanced delta. A temporary measurement probe needed a Swift exclusivity fix. One intermediate run compiled before an updated zero-Temperature assertion and failed that obsolete assertion; the final suite includes the corrected source. Temporary probes were removed from the test target. Native AVFoundation diagnostics remain in test logs without test failures; the existing unused-URL/AppIntents build notices are unchanged.

Water weakness came from diluted overlapping mixer bands, no global color contribution and small fallback values. Confidence was not literally zeroing negative Water. Recovery compounded usable-red/confidence penalties already present in the observations. Estimator scores remain unchanged, including shallow GoPro confidence **0.002**. Global cast response and selective chroma now remain useful independently of localization confidence.

Selected evaluated contributions below are prior → current. T/Ti/S/V mean Temperature/Tint/Saturation/Vibrance; HSL values are ordinary engine units.

| Source / coordinate | T / Ti / S / V | Selected HSL |
|---|---|---|
| Shallow GX011176, W−40 | `0/0/0/0 → 0/2.81/−6.32/−7.02` | Aqua/Blue Sat `−9.80/−13.06 → −26.49/−31.44` |
| Green GX011123, W+40 | `0/0/0/0 → −11.92/2.96/2.71/7.22` | Green/Aqua/Blue Hue `4.99/15.98/0 → 9.90/24.12/−6.23` |
| Deep P8110319, W+70 | `0/0/0/0 → −21.48/−3.95/4.96/13.22` | Aqua/Blue Hue `19.11/0 → 27.34/−19.66` |
| Hazy P8180561, R40 | `3.01/1.13/1.51/10.80 → 30.12/12.05/2.26/14.56` | Red/Orange Sat `10.55/12.06 → 26.36/30.12` |
| Yellow P7260075, R70 | `2.70/1.01/1.35/11.71 → 30.45/12.18/2.28/16.38` | Orange Sat `10.81 → 30.45`; Yellow Hue `0 → −4.57` |

Deep sources with zero usable red still receive zero Recovery warm WB/HSL. Flash macro and above-water controls remain restrained. P8110319 Light +50 exposure rises **0.55 → 0.68 EV**. Hazy Visibility 50 Contrast/Clarity rises **8.23/16.28 → 15.16/20.71**, with Dehaze unchanged at **4.43**.

### Visual evidence and limits

All **17 indexed originals** were present and SHA-256 unchanged. Their neutral before/after PNG files are byte-identical. Comparisons share captured linear-float source pixels, source profile, crop/scale and coordinates. Source/analysis snapshots, hashes, complete parameter CSVs, labeled contact sheets, native 512-pixel crops, short decoded exports and reproduction instructions are outside Git at **`/tmp/defract-task07/`**. Start with `comparisons/shallow-video-water.png`, `shallow-photo-water.png`, `green-water.png`, `recovery-reef.png`, `light-visibility.png` and the combined/native sheets. Prior calibration is the captured baseline, not a retained production mapping.

**Negative Water is now visually meaningful on shallow blue media.** It softens blue/cyan without deliberately turning water green. The reef-heavy shallow video is subtler than open-water divers. Additional fixed-profile comparisons at decoded 1.335/4.505/7.708 s preserve the response across the 9.076 s clip. A standalone decoder initially failed under sandbox restrictions, then rendered successfully with native decoder access. Maintained tests measure video RGB changes **0.00951 / 0.01697 / 0.02216** at −20/−40/−60, and photo changes **0.05651 / 0.08456 / 0.10269**. Negative-Water PNG/H.264 preview/export differences are **0.01198 / 0.00922**. These support non-inert behavior, not aesthetic approval.

Inspected contact sheets, native mola/hazy/yellow-subject crops and decoded shallow/Main10 export frames. Positive Water's blue counter-steering corrects the first candidate's violet bias. Recovery is broader/warmer on usable-red sources, while deep/macro controls stay restrained. The yellow scorpionfish remains greenish; no physical yellow reconstruction is claimed. Strong combinations can look intense, emphasize grain, and place saturated water on the SDR gamut boundary. Foreground sharing water hues can still change. No obvious new rectangular step or pronounced halo appeared in inspected images. Owner signoff, sustained playback/shimmer, actual GUI latency and macOS 15 execution remain open.

### Measured costs

Release, M1/16 GiB, macOS 26.5.2/Xcode 26.6. Mapping evaluation averaged **32.65–33.14 → 32.49–32.92 µs** across 10,000 changing four-control evaluations. Counterbalanced pairs use the same source/profile and current renderer, reconstructing baseline effective vectors from captured CSVs. Three warmups and 20 timed renders per phase include GPU readback, excluding decoding/UI. Mixed is W40/R40/L30/V40.

| Render-only workload | Prior → current median ms | Prior → current p95 ms |
|---|---:|---:|
| P8110319 mixed, 900 px | 8.20 → 8.54 | 8.40 → 8.61 |
| P8110319 mixed, 1800 px | 21.76 → 22.48 | 27.19 → 27.37 |
| P8110319 W−40, 1800 px | 6.93 → 6.98 | 7.14 → 7.17 |
| Main10 mixed, 1080×1920 | 6.45 → 6.60 | 7.18 → 7.14 |
| Main10 W+40, 1080×1920 | 7.12 → 8.38 | 7.64 → 8.48 |

A rejected warm negative-Water candidate activated existing spatial Auto protection, raising the 1800-pixel isolated workload **7.23 → 15.23 ms**. Removing its warm amplification restored the bypass, now covered by a regression assertion. Stronger positive WB retains a measured **~1.3 ms** isolated video cost. No new rendering operator or per-frame analysis was added. One-second 540×960 H.264 exports measured **1.07/0.87 s** for prior/current shallow W−40 and **2.94/2.64 s** for green W+40; current mixed Main10 took **3.87 s**. These short sequential observations establish no export speedup or displayed-FPS guarantee. Wider preview variance and decode cost remain for the separate performance phase.

### Handoff cleanup and next review

Reviewed all 26 old Swift probes/helpers and their dependencies. Their lasting diagnostics are in canonical notes, and required source-analysis, calibration, native artifact, workflow and export coverage is in the maintained suite. Removed those obsolete Task 01–06 files from ignored `.handoff/current/`; retained `TASK.md` and the Adaptive Easy master specification. No archive, production/test deletion, original-media change or project removal. Keep future handoffs minimal after verified consolidation. **Stop after Task 07 for owner color review**; no subject enhancement or broad engine optimization was begun.

## Prior Adaptive Easy TASK 06

Baseline `53fc752`. Completed current-workflow hardening with the existing analysis/recipe infrastructure. Calibration coefficients, shaders, UI, sampling policy, renderer/mapping versions and the project envelope version stay unchanged.

### Verification

Release build succeeded. Full regression suite passed **83 tests, 0 failures, 0 skips** in **75.6 s**, including eight new workflow tests and the existing native artifact, photo/mask, H.264 and decoded Main10 tests. Logs are `/tmp/defract-task06-build.log` and `/tmp/defract-task06-final-full.log`. The suite includes full decoded PNG byte equality. Existing unused-URL and AppIntents metadata warnings remain.

| Transition | Verified result |
|---|---|
| Photo → video → macro, delayed/cancelled results, same-project reopen | Stale results remain isolated. Five controlled requests included three cancelled completions. Existing revision guards were retained and returned identities are now checked explicitly. |
| Interrupted drag, selection, Save, Undo/Redo | Colour, mask and geometry edits commit once. Pending draft edits survive selection and current-project save/reopen. |
| Analysis during and after a fallback drag | Sampled preview difference is zero. Decoded native PNG output is byte-identical before/after completion. The current rendering choice survives reopen and undo, with ready evidence adopted by the next grading edit. |
| Rapid trims and cached Undo | Four controlled requests included three cancelled completions. Old-trim results cannot replace the restored full-trim profile. |
| Video metadata arriving during a trim drag | No analysis starts for the uncommitted trim. Exactly one starts after commit. |
| Reused AVPlayerItem | Clearing Out removes the previous end limit. Moving In beyond the current position seeks into the new trim. |
| Wrong identities, stale errors, missing reference | Invalid results/errors stay isolated. Missing-reference refresh invalidates queued previews and leaves the missing-source notice visible. |

The red baseline reproduced lost uncommitted edits and a **0.009159** sampled RGB change after controlled late analysis, despite unchanged colour values. The fix stores one optional `renderWithAnalysis` choice in the existing recipe. Ready evidence remains cached for future grading edits. New/Open/selection retire pending requests consistently, and completed cached profiles avoid duplicate analysis. No additional persistence subsystem or migration was added. An intermediate test compilation error used String instead of the existing SHA256 digest type and was corrected.

### Focused real media and costs

Imported deep P8110319, flash P8170533, above-water P9010603, green 8-bit GX011123 and 10-bit Rec.709 SDR GX011247 through the normal model. Moderate/strong combined grades, Advanced deltas, Before/After refresh, selection and fresh-project save/reopen retained their state. Exactly **five analyses** ran across those imports, edits and reopen. All started off the main thread. The 15 slider-update calls took **0.059 ms median / 0.099 ms maximum** to schedule. This excludes decode, composition construction, rendering and displayed latency.

Observed initial analysis times were **99 / 110 / 123 / 906 / 1,158 ms**, respectively. These are one-run integration observations. The separate focused run measured 109 / 133 / 142 / 916 / 1,213 ms. They establish reuse and request counts without a performance-improvement claim. No new per-frame analysis or full-image pass was introduced.

SHA-256 was checked before/after the five-source integration test, with originals unchanged. Full values are also in `/tmp/defract-task06-media-sha256.txt`.

| Source | SHA-256 |
|---|---|
| P8110319.JPG | `ae79f0c6e0397a239d32600d4dee956a2630b1aef374c3afb2bb9ef46845ab5f` |
| P8170533.JPG | `b6c3a4627657b41c7b0cb67af39dd0d32dd443aa7258a3c42c99030ef9f931a9` |
| P9010603.JPG | `7290590b4dcdc2e199511fe19cb0b7f9d4b90946cc2ee1b5d3f8a194d356a0d1` |
| GX011123.MP4 | `7ea49d30c659c43d95a96d8558272cc0c4b7bf65a7a36cbedde6f5b28b45c2a6` |
| GX011247.MP4 | `a866aa69ce361bf11e3880cada91396e1e955532b10adb01ccf3c247cc47c288` |

### Remaining review

Verification was automated through model, AVPlayerItem and media adapters. GUI pointer dragging, mode-tab interaction, sustained playback/shimmer, owner colour judgment and macOS 15 execution remain open. Task 05's variable 1800-pixel idle-preview timings and accurate video-decoding cost remain for the dedicated performance phase. Native cancellation latency and edit-storm composition cost were not profiled here.

Stop after TASK 06. The smallest useful TASK 07 is owner visual review of existing moderate/strong comparisons plus real GUI drag/switch/trim/undo checks, recording subjective and responsiveness failures before authorizing further calibration or broad optimization.

## Prior Adaptive Easy TASK 05

Baseline `7d1006e`. Completed artifact repair, confidence review and four-slider calibration. One current Easy mapping replaces historical tables under the approved pre-release policy. Evaluated contributions, Advanced deltas, gesture freezing, undo/reset, masks and reopen remain covered. Recreate pre-release test projects for review. No migration or deletion was performed.

### Build and regression results

Release build succeeded. The final suite passed **75 tests, 0 failures, 0 skips** in **99.1 s**. Logs are `/tmp/defract-task05-build.log` and `/tmp/defract-task05-final-full.log`. Tests cover calibration neutrality/continuity/fallback, warm/red safeguards, mixed bounds, rendered hue/alpha, photo/video semantics, frozen contributions, trim-aligned sampling, persistence/undo and decoded exports.

The P8110319 reproduction exposed **194,164 non-finite guided-base pixels** with the negative log guide, versus zero with bounded color guidance. Clarity retains log detail, radius and gain limits. Native decoded crops show the stair-step removed. Largest sampled blue-channel drop against the Dehaze-only export fell **0.08914 → 0.003922**. The coefficient-independent native export regression passes with Sharpening 0/40. Stronger Clarity 40 / Dehaze 25 crops were also inspected.

Default decoding returned source 0.0 s for a requested 0.35 s sample inside a 0.2–1.2 s trim. Analysis now requests frame-accurate samples at the same three fractions. An independent decoding regression matches the scene aggregate. Frame/readback counts stay fixed.

Decoded mixed-grade H.264 from 8-bit GX011123 and HEVC Main10 from GX011247 passed. Exact-time preview/export mean RGB differences were **0.00953 / 0.00307** respectively. Main10 decoded to 10-bit codes with multiple low-bit classes, retaining Rec.709, portrait geometry and audio. Repeated seeks remained below 0.001 difference. These are sampled codec/render comparisons.

Intermediate failures included corrected fixture/assertion errors and mismatched 8-bit frame times, initially 0.0875 difference. Exact requests resolved the comparison. Long evidence probes emitted IOSurface warnings, absent from the final suite. Temporary probes were removed from the test target.

### Water evidence and calibration

RGB-median consistency suppressed valid hue evidence under varying brightness. Scene version 2 uses spatial/boundary/chroma support and hue consistency, retaining green ambiguity and the 0.8 cap. Analysis identity 3 invalidates earlier snapshots. Scores are heuristic and independent of CSV labels.

| Reference | Old → current confidence | Current coverage / boundary / hue consistency | Interpretation |
|---|---:|---:|---|
| Ray F656B7D4 | .381 → .578 | .403 / .484 / .827 | Coherent partial blue/aqua background |
| Turtle 0FA3CBD4 | 0 → .167 | .187 / .221 / .817 | Partial water above textured reef |
| Divers B663700C | .061 → .608 | .854 / .869 / .965 | Brightness-varying open water |
| Reef 9198140C | 0 → .052 | .137 / .141 / .918 | Small, interrupted background remains cautious |
| Deep P8110319 | .263 → .680 | .573 / .590 / .950 | Coherent blue water |
| Hazy P8180561 | 0 → .493 | .801 / .783 / .950 | Broad coherent veil, retained texture |
| Flash P8170533 | .00017 → .003 | .057 / .057 / .532 | Foreground ambiguity remains low |
| Parrot P9010603 | 0 → .004 | .080 / .078 / .354 | Mixed foreground colors, low coherence |
| Octopus 90A70313 | .039 → .312 | .361 / .420 / .822 | Partial background, foreground still ambiguous |
| Dark flash P8150501 | 0 → 0 | .017 / 0 / .786 | No border-supported water |
| Green GX011123 | .154 → .179 | .427 / .510 / .600 | Mixed hue support, restrained correction |
| Shallow GX011176 | .00020 → .002 | .040 / .043 / .796 | Very little open water, fallback retained |
| Main10 GX011247 | .444 → .707 | .903 / .860 / .932 | Broad coherent blue/aqua water |

Water uses partial evidence and asymmetric negative softening. Recovery protects missing red and already-warm foreground. Light adds stronger highlight-aware lift. Visibility emphasizes contrast/Clarity. Dehaze retains a separate veiling-color gate. Provisional coefficients and contracts are in `COLOR_ENGINE.md` and `DEV_NOTES.md`.

### Visual evidence actually inspected

All 17 sources were analyzed/compared with SHA-256 unchanged across each run. Their neutral PNGs are byte-identical. P7310233 was used as present, without replacement or modification.

Evidence is `/tmp/defract-task05-comparisons/`, with a media manifest and labeled before-above/current-below sheets. Single sliders use +40/+70, combinations W40/R40/L30/V40 and W70/R70/L50/V70, negative W−60/L−40. Video pairs share a decoded source frame. Native PNGs, recipes and decoded videos are in `/tmp/defract-task05-before/` and `/tmp/defract-task05-after/`. Candidate overlays in `/tmp/defract-task05-confidence/` mark accepted samples red and texture rejections yellow. Obsolete reproduction probes were removed in TASK 07 after preserving findings and maintained regression coverage.

Inspected sheets across all 17 sources, native artifact pairs, five native subject crops, water gradients and decoded video frames. Light/Visibility are stronger, flash/deep Recovery stays restrained, and negative Water retains blue. The yellow fish remains greenish. Grain persists and strong combinations can emphasize it. No obvious new rectangle, hue seam or pronounced halo appeared. GUI interaction and sustained shimmer remain untested.

### Measured costs and remaining review

Release on M1/16 GiB, macOS 26.5.2/Xcode 26.6. Repeated same-source probes use three warmups and 15–30 timed renders. Scalar evaluation uses 10,000 changing four-slider updates.

| Workload | Initial baseline | Final observations |
|---|---:|---:|
| Scalar evaluation, mean µs | 69.36 | 37.35, earlier 32.83–34.99 |
| Matched 900-pixel photo, median ms | 8.74 | 8.29–8.70 |
| Matched 1800-pixel photo, median ms | 23.98 | 32.45–37.71 in later batches |
| Matched 1080×1920 video render-only, median ms | 6.84 | 6.25–7.14 |
| Mixed W40/R40/L30/V40 video render-only, median ms | 6.92 | 6.84–6.91 after exact sampling |

The larger idle-preview timings remain worse/variable in later batches. A counterbalanced same-process guide comparison isolated the repair itself at **3.53 → 3.54 ms** for 900 pixels and **7.67 → 7.59 ms** for 1800 pixels, with p95 **5.72 → 5.67 / 10.02 → 10.55 ms**. This excludes the normal ImageIO-thumbnail/output-adapter path. The full 1800 preview variance is unresolved and needs end-to-end profiling in the dedicated performance phase. These measurements provide no displayed-FPS guarantee.

A four-recipe alternating GoPro probe measured old calibrated grade/current grade/old grade with new Visibility/current grade with old Light at median **21.30 / 16.78 / 17.48 / 15.63 ms**, p95 **25.51 / 20.13 / 23.94 / 17.31 ms**, including readback. This uses a shared current source profile and isolates coefficient choices. Source/grade caching makes these costs differ from repeated single-frame probes. No general renderer speedup is claimed.

The bounded 6,144-sample scene CPU probe measured **0.547 ms median / 0.555 p95**, versus a historical 0.398/0.416 ms run under different conditions. Final direct photo analysis measured **72/67 ms** first/repeat. Main10 analysis measured **1,324/1,206 ms** after exact-frame correction, versus **766/529 ms** immediately before it. Accurate GOP decoding is a deliberate cached asynchronous analysis cost. Slider motion and playback add no analysis work. Final 1-second 540×960 mixed exports took **8.00 s H.264 / 4.88 s Main10**. Different grades and sampling prevent an export-speedup claim.

Owner aesthetic signoff remains required, particularly green-water intent, high endpoints and combined shadow/noise response. Sustained GUI dragging/playback, video shimmer, long-run memory and macOS 15 runtime checks remain open. TASK 06 should focus on current-project integration, per-control persistence/undo, source switching and trim/reanalysis races after owner review. Keep broad performance optimization separate, prioritizing exact-sample decode latency and full preview-path variance. TASK 05 stops here.

### Prior TASK 03 record

## Build and automated tests

**Adaptive Easy TASK 03 (2026-11-04), baseline `c370a62`:** added separately versioned, optional scene observations from the existing source overview: continuous blue/aqua/green proportions with candidate coverage/support; red deficiency versus above-floor usable red and warm-pixel fractions; linear-light tonal percentiles and shadow/highlight risk. Existing noise/water estimates, mappings, kernels, masks, preview/export and UI are unchanged. Old compatible snapshots remain valid with unavailable scene data; new fields never trigger legacy reanalysis or artistic migration. No new source frames/readbacks or per-playback-frame analysis. Contract, confidence definitions and TASK 04 scope are in `DEV_NOTES.md`.

Release before/after probes on the same M1/16 GiB / macOS 26.5.2 / Xcode 26.6 used P8110319 and GX011247, source/trim defaults, two direct analyses per source in separate fresh test processes. These recompute, not cache hits; OS caches/system load were uncontrolled.

| Cost (ms) | Before | After |
|---|---:|---:|
| Metadata photo / video | 4.83 / 15.69 | 4.06 / 12.10 |
| Photo analysis first / repeat | 114.78 / 65.42 | 102.56 / 68.85 |
| GoPro analysis first / repeat | 591.74 / 478.80 | 642.07 / 498.52 |
| Added scene CPU, median / p95 | — | 0.398 / 0.416 |

The single paired repeated analysis increased 3.43 ms (~5.2%) for photo and 19.72 ms (~4.1%) for video; this is not a statistically established regression or speedup. The isolated CPU probe used a 768×1024 all-water synthetic overview, three warmups/30 samples, and 6144 bounded sample positions; it excludes decode/readback and does not establish total UI or playback latency. No rendering optimization or preview quality reduction was made. Temporary methods were removed from the test target and, after consolidation, the handoff in TASK 07; logs `/tmp/defract-task03-{before,after,cpu}.log` retain exact results.

Actual source observations (blue/aqua/green are proportions of qualifying candidates, not whole-image semantic labels):

| Media | Blue / aqua / green | Candidate coverage | Water confidence | Usable red / warm confidence |
|---|---|---:|---:|---|
| P8110319.JPG | .721 / .279 / 0 | .573 | .263 | 0 / 0 |
| P7310233.JPG | .883 / .117 / 0 | .666 | .470 | .0018 / .039 |
| GX011247.MP4, three-frame aggregate | .625 / .375 / 0 | .910 | .444 | 0 / 0 |

All three are red-deficient in this domain; that does not assert physically recoverable red. A six-thumbnail contact sheet from the authorized `Pictures/defract_test_media/defract_test_1` pool was inspected; three reef/turtle/coral photos (`02CAB4B8…`, `0FA3CBD4…`, `1AFE2CE6…`) were analyzed with unchanged SHA-256. Their candidate coverage was .100/.187/.134 and **water confidence zero**, appropriately declining a confident water grade despite some blue/aqua pixels. Usable red fractions .616/.836/.833 and warm confidence .711/.840/.834 show that deficiency and above-floor signal are distinct proxies. This is bounded heuristic evidence, not aesthetic or semantic ground truth. Real green-water, dry-land, strobe, night, HDR/Log/RAW coverage remains unverified; synthetic tests cover green/blue/aqua, smooth hue transition, textured foreground, gray, dim red-poor, warm, clipped/extended and transparent cases. No new calibration coefficients are approved by this task.

Focused tests passed **5/5** after an initial aggregation assertion was corrected for ~6×10⁻¹⁴ normalization roundoff (1e-12 tolerance). Tests cover deterministic profiles, green ambiguity, negative working channels, tone domain, robust frame aggregation, optional/unknown scene payloads, serialization and pixel-identical existing grades. The final suite additionally checks contradictory HDR evidence declining scene output, cache/legacy project reuse, source/trim and stale work behavior, historical renders, exports/audio/orientation and source integrity. Final Release build **succeeded** and the full suite passed **65 tests, 0 failures, 0 skips** in **64.7 s**. The earlier Main10 temporary-file failure did not recur. Logs: `/tmp/defract-task03-build.log`, `/tmp/defract-task03-full.log`, `/tmp/defract-task03-focused-final.log`, `/tmp/defract-task03-additional.log`. No GUI testing was required/performed.

The known full-resolution joint Clarity+Dehaze stair-step defect was not altered; its TASK 01 crop gate remains required before TASK 05. TASK 04 should be restricted to a versioned, pure, confidence-weighted Water Color mapping and explicit fallback. Medium-confidence blue/aqua evidence is available; real green-water response and artistic coefficients still need review. Do not interpret low-confidence statistics as a preset or expand into the later performance phase.

```sh
xcodebuild build -project EditorApp.xcodeproj -scheme EditorApp -configuration Release -destination 'platform=macOS' -derivedDataPath /tmp/defract-adaptive-task03 CODE_SIGNING_ALLOWED=NO
xcodebuild test -project EditorApp.xcodeproj -scheme EditorApp -configuration Release -destination 'platform=macOS' -derivedDataPath /tmp/defract-adaptive-task03 CODE_SIGNING_ALLOWED=NO
```

### Prior TASK 02 record

**Adaptive Easy TASK 02 (2026-11-04), baseline `d67a5d7`:** extended the existing source descriptor with optional whitelisted capture tags and added the derived immutable `SourceObservations` boundary. Existing video analysis now records the precision of its already-decoded CGImages separately from tagged source depth. No new decodes, readbacks, estimators, grading operators, calibration coefficients or UI changes. Informational metadata is excluded from existing interpretation identity; metadata-only updates preserve analyses, while technical interpretation/source/trim changes retain invalidation. Old projects decode absent fields as nil and keep compatible snapshots. Contract and TASK 03 recommendation are in `DEV_NOTES.md`.

The initial six focused tests passed; final regression coverage includes: legacy/unknown descriptor decode and observation persistence, compatible identity despite capture enrichment, technical/source/trim rejection, unchanged graded pixels, tagged/absent photo camera/exposure evidence (including exclusion of GPS/serial fields), real 8-/10-bit SDR descriptors, real analysis bitmap precision, legacy project snapshot reuse over slider changes, and cancellation across selection/project switches. A synthetic filename advertising HERO12/10-bit/HDR did not create camera/HDR evidence. Video camera/exposure remain unknown; real untagged video and HDR/Log/RAW compatibility are not newly verified. No GUI automation was required/performed. The existing Clarity+Dehaze artifact remains open and its TASK 01 fixed crop gate is unchanged.

Matched temporary Release probe on the same M1/16 GiB, macOS 26.5.2/Xcode 26.6: first metadata photo/video **4.34/13.70 ms** versus TASK 01 **5.24/15.71**; photo analysis first/repeated **101.20/66.39 ms** versus **112.40/67.98**; GoPro **607.43/491.87 ms** versus **636.99/488.88**. Both runs used P8110319 and GX011247, existing source/trim defaults and identical sampling, two direct analyses each in a fresh test process. Repeats recompute, not snapshot-cache hits. OS caches/load were uncontrolled: no material slowdown appeared in this small sample and no speedup is claimed. Analyzed GoPro CGImages reported **16-bit component storage**, independently of **10-bit tagged source/SDR transfer**; photos leave analysis bitmap depth unknown. The temporary timing method was removed from the test target and cleared from the handoff in TASK 07 after preserving these findings.

Final Release build **succeeded**; the complete suite passed **62 tests, 0 failures, 0 skips** in **69.2 s**. The prior neutral Main10 temporary-MP4 removal failure did **not** recur. Historical render references, photo/GoPro exports, decoded Main10 color/precision, orientation/audio, project persistence and source-hash checks passed. No overall GUI/perceptual improvement is claimed for this internal contract task. Logs: `/tmp/defract-task02-build.log`, `/tmp/defract-task02-full.log`, `/tmp/defract-task02-focused.log`, `/tmp/defract-task02-cost.log`.

```sh
xcodebuild build -project EditorApp.xcodeproj -scheme EditorApp -configuration Release -destination 'platform=macOS' -derivedDataPath /tmp/defract-adaptive-task02 CODE_SIGNING_ALLOWED=NO
xcodebuild test -project EditorApp.xcodeproj -scheme EditorApp -configuration Release -destination 'platform=macOS' -derivedDataPath /tmp/defract-adaptive-task02 CODE_SIGNING_ALLOWED=NO
```

### Prior TASK 01 record

**Adaptive Easy TASK 01 (2026-11-04), baseline HEAD `7ddf989`, initially clean:** architecture reconciliation and measurement only; no app/core changes; the existing legacy-migration test now uses a fixed timestamp so exact JSON recipe equality is deterministic. Read the updated TASK 01 and master specification after the stale handoff was replaced. The reusable architecture and recommended TASK 02 boundary are in `DEV_NOTES.md`. Release build **succeeded**. The final full suite ran **58 tests: 57 passed, 1 failed, 0 skipped** in **66.0 s**. `testV6NeutralMain10DecodedColorAgainstSource` reported Cocoa error 4 / POSIX ENOENT while removing its temporary MP4. Its focused rerun plus the stabilized legacy test passed **2/2**; decoded neutral source/export difference was **0.003537**. The temporary-file failure did not repeat, and its cause remains unresolved. The full suite is not claimed green. An earlier full run failed only exact Date equality in the legacy fixture; a standalone millisecond-JSON round-trip probe reproduced sub-microsecond differences in 483/1000 samples (max 0.000000358 s), motivating the fixed timestamp while retaining full recipe equality. The restored local `image.png` alpha export test ran and passed with no skip.

Measurements used Apple M1 / MacBookPro17,1 / 16 GiB, macOS 26.5.2 (25F84), Xcode 26.6 (17F113), Release, shared existing CIContexts. The temporary baseline probe did not instantiate editor state or write user projects/settings. TASK 07 cleared it after consolidating these findings and maintaining the required regressions in the normal suite. Logs and image/video artifacts are under `/tmp/defract-task01-*` and `/tmp/defract-task01-results/`; no generated media is committed.

| Measurement | Actual result | Method / limit |
|---|---|---|
| Photo / video metadata | 5.24 / 15.71 ms | One first-call source descriptor read each; not total UI import latency |
| Photo analysis first / repeat | 112.40 / 67.98 ms | `P8110319.JPG`; full existing analysis recomputed, OS disk cache uncontrolled |
| GoPro analysis first / repeat | 636.99 / 488.88 ms | `GX011247.MP4`, three full-source frame samples; repeat is warm recomputation, not a snapshot-cache hit |
| Neutral photo 900 / 1800 px | median/p95 1.96/2.20 / 7.22/7.53 ms | 3 warmups + 30 synchronous preview renders per case |
| Graded photo 900 / 1800 px | median/p95 8.59/10.85 / 32.01/40.50 ms | Water 50, Recovery 35–44 changing per update, Light 20, Visibility 50; includes cached source and render/readback, no UI latency |
| GoPro polling neutral / typical / Visibility / demanding | 84/89/88/73 frames; 0/0/0/14 timestamp gaps | One 3.2 s run each, AVPlayer + BGRA VideoOutput, 16 ms polls, v6 1920-pixel cap; media advanced 2.81/2.96/2.94/2.96 s |
| Three-second video export, same four cases | 1.33 / 3.91 / 8.62 / 17.80 s | Full-source grading → 1080×1920; H.264 first three, HEVC demanding; no isolated encoder benchmark |
| Full 1536×2048 PNG photo export | 229 ms combined; 208–231 ms across five variants | One export each, includes file IO; not a stable speed ranking |

Typical video grade is Water 50/Recovery 40/Exposure +0.25; Visibility adds 50. Demanding uses that typical grade plus Clarity 60/Dehaze 50/manual Color Noise 60/Luminance Noise 25/Sharpening 60. Actual source-analysis snapshots were used in these probes. This confirms demanding playback remains limited; polled decoded frames and gaps are **not displayed FPS or actual dropped-presentation counts**. No GUI drag latency, Instruments GPU timeline, peak app/GPU memory or long-clip endurance measurement was obtained. First-call timings are not guaranteed disk-cold. The prior Checkpoint 7 end-to-end numbers are context, not interchangeable runs.

Existing render-only smoke re-run (1080×1920, two warmups/six samples, RGBA8 CGImage synchronization) measured v3 7.06/7.34 ms, v4 active Auto 25.08/25.35, v6 moderate grade with fixed positive Auto evidence 30.29/31.07, Visibility 41.05/51.86, demanding 61.93/145.45 median/max. Those six-sample maxima are weak p95 estimates with a large outlier; they do not establish a reliable tail distribution. Also, the existing labels `v6_neutral_output` and `v6_no_analysis_output` are misleading: the former retains a moderate color grade, and the latter retains Clarity 60 from preceding cases. Do not use either as a true zero-recipe benchmark. The separate photo probe above constructs a real neutral recipe; future render benchmarks should use independent recipes. No rendering change is justified merely by these noisy timings.

**Quality gate: still failing.** Export original `P8110319.JPG` (SHA-256 `ae79f0c6e0397a239d32600d4dee956a2630b1aef374c3afb2bb9ef46845ab5f`) at native 1536×2048 to PNG, renderer 6/mapping 2, source analysis snapshot, Easy Visibility 50/Recovery 40, other Easy zero, Sharpening 40. This produces Clarity 8/Dehaze 10. Compare a fixed top-left pixel crop **x=0, y=1800, width=480, height=248** in the decoded PNG against otherwise identical variants with Clarity zero, Dehaze zero, and both zero. Full images and crops were actually inspected: combined shows the dark rectangular steps, isolated operators do not; renderer 5 reproduces them. TASK 07 removed the obsolete extraction script; `testClarityDehazeFullResolutionExportHasNoRectangularDrop` maintains this native-region regression. This fixed-region side-by-side is the regression gate; no invented scalar threshold or root-cause claim is made. A version-compatible fix is required before stronger Visibility/TASK 05, preferably as a separate focused task. Do not bypass the defect by changing old recipes or merely hiding it at preview size.

The initial three focused Release tests passed (render timing, real Main10 grade/export, sRGB/dither); Main10 preview/export sampled mean RGB difference was **0.00502** with orientation/audio/source hash checks. The transient pipeline probe passed, including unchanged photo/video hashes. The final suite covers historical recipes, neutral/dither math, mask/state persistence and decoded SDR output. Automated correctness does not establish subjective color utility. No additional media were needed; `/Users/moss/Pictures/defract_test_media/defract_test_1` is an authorized future coverage pool, not inspected or validated in this task.

```sh
xcodebuild build -project EditorApp.xcodeproj -scheme EditorApp -configuration Release -destination 'platform=macOS' -derivedDataPath /tmp/defract-adaptive-task01 CODE_SIGNING_ALLOWED=NO
xcodebuild test -project EditorApp.xcodeproj -scheme EditorApp -configuration Release -destination 'platform=macOS' -derivedDataPath /tmp/defract-adaptive-task01 CODE_SIGNING_ALLOWED=NO
```

### Prior project lifecycle record

**Project lifecycle pass (2026-11-04):** File now offers New Project (⌘N), Open Project… (⌘O), Save Project (⌘S), Save Project As… (⇧⌘S), and Delete Project… for the active saved file. Explicit `.defractproject` JSON saves ordered current recipes, source interpretation/analysis, masks, geometry/trim, and selection without media copies; undo stacks restart on open. New clears the workspace and stale background work. Existing implicit per-file sessions appear as recoverable unsaved work; their legacy JSON is retired only after a successful project save or explicit discard. Saved project deletion uses system Trash and clears the editor only after success. Missing sources remain in the document but are hidden from the sidebar; one dismissible notice lists their filenames at open. Absolute paths are used in this unsandboxed build; moved media will be hidden until its original location returns, with no new relink manager. This pass did not touch color processing or the inspector.

The final `xcodebuild build` succeeded. The full `xcodebuild test` run passed **58 tests, 0 failures, 1 skip** in **67.2 s**. Focused lifecycle tests exercised save/new/open isolation, persisted edits/masks/crop/selection, missing-source retention, legacy migration, Trash success, and moved-project deletion failure. The original `P7310233.JPG` hash stayed unchanged. Automated tests cannot establish the appearance of native dialogs; no additional GUI automation was requested. The local optional `test_media/photos/image.png` fixture is absent, so its PNG alpha export test is explicitly skipped, with no substitute-media success claim. Other supplied photo and GoPro regressions ran.

```sh
xcodebuild build -project EditorApp.xcodeproj -scheme EditorApp -destination 'platform=macOS' -derivedDataPath /tmp/defract-projects CODE_SIGNING_ALLOWED=NO
xcodebuild test -project EditorApp.xcodeproj -scheme EditorApp -destination 'platform=macOS' -derivedDataPath /tmp/defract-projects CODE_SIGNING_ALLOWED=NO
```

### Prior color-engine Checkpoint 7 record

**Color-engine Checkpoint 7 (2026-11-03):** The committed v6 baseline was `3d744ff`; this pass leaves recipes, creative coefficients, source analysis, export resolution and codecs unchanged. A playback-only v6 video composition now bounds the source and optional output frame to a 1920-pixel long edge *before* spatial grading. Photo preview already used 900-pixel drag and 1800-pixel idle sources. Saved v1–v5 render paths and full-resolution v6 export remain unchanged. The focused GoPro test checks capped preview, crop/quarter-turn/mask parity against full composition (<0.06 sampled mean RGB difference), uncapped full-resolution composition, and uncapped v5 composition. Final `xcodebuild build` succeeded and the complete `xcodebuild test` suite passed **55 tests, 0 failures, 0 skips** in **76.3 s**.

**Render-only reference.** The existing fixture test decoded one upright 1080 × 1920 GoPro frame before timing, then ran a shared CIContext through two warmups and six synchronous render/CGImage samples per recipe in Release. With fixed positive source-analysis evidence, v6 neutral, neutral plus Sharpening 60, Easy Visibility 50, and the demanding manual-protection recipe measured median/p95 **24.74/27.62**, **27.40/30.57**, **35.39/37.84**, and **41.45/45.24 ms** respectively. Without source analysis the v6 output path measured **6.81/7.25 ms**. These tiny samples identify relative spatial cost; p95 is simply the largest of six and is not a robust latency percentile. They exclude decoding, playback presentation and encoding, and should not be compared directly with the end-to-end pipeline numbers below.

**Measured pipeline cost.** On an M1 MacBook Pro (16 GB), macOS 26.5.2/Xcode 26.6, using `GX011247.MP4` (2988 × 5312, HEVC Main10 Rec.709 SDR), a temporary XCTest drove an actual `AVPlayerItem` plus `AVPlayerItemVideoOutput` at 16 ms polls for 3.2 s, then exported a three-second 1080 × 1920 clip. Recipes were neutral; Easy Water 50/Recovery 40/Exposure 0.25; Easy Visibility 50 plus that grade; and Clarity 60/Dehaze 50/manual noise 60/25/Sharpening 60. Before the preview cap, the four Debug runs returned **88/89/25/12 frames**, with **0/2/24/11 timestamp gaps**, and H.264/H.264/H.264/HEVC export wall times **1.40/3.99/13.32/23.95 s**. After the cap, they returned **88/90/89/83 frames**, **0/0/0/6 gaps**, and **1.37/3.54/11.09/18.25 s**. The comparable Release run returned **89/89/89/84 frames**, **0/0/0/8 gaps**, and **1.32/3.60/12.24/18.73 s**. Export timings vary with load and do not establish an export speedup: the change applies only to playback. These are polled decoded frames and timestamp discontinuities, **not measured on-screen presented frames or a true dropped-frame counter**; local `AVPlayerItem` access-log dropped-frame count was unavailable. The severe spatial-preview bottleneck was thus demonstrated and substantially reduced, but the demanding preset still has gaps and cannot be guaranteed 30 fps. A native Time Profiler trace was captured while benchmarking, but its CLI sample export did not yield a reliable symbolized CPU breakdown; source inspection and before/after tests identified full-source spatial grading before downscaling as the actionable excess work.

The Release test runner reached about **170 MB RSS** at the demanding export (process-only sample, excludes GPU and the app). A six-cycle direct MediaIO loop switching between `P8110319.JPG`, `P7310233.JPG` and the GoPro, generating previews/seeks and short exports, ended at **104.55, 92.16, 92.34, 92.72, 94.08, 92.67 MB RSS**. This suggests no obvious short-run growth, not an endurance or full-GUI memory guarantee. On `P8110319.JPG`, 20 Release color-recovery preview updates after four warmups measured median/p95 **4.71/4.77 ms** at 900 px and **12.23/12.77 ms** at 1800 px; full JPEG and PNG exports took **0.054/0.222 s** in that run. These are render/serialization timings, not a measured pointer drag/release latency. All three source hashes were unchanged.

**Decoded quality and visual review.** The full tests reopen JPEG/PNG, H.264 and HEVC outputs to check size, color tags, orientation, audio, preview parity and decoded Main10 precision as recorded in Checkpoint 6 below. In this pass, a temporary v6 HEVC export of a graded 0.9-second GoPro segment was decoded and its upright blue-water frame visually inspected; no obvious banding appeared at displayed size. A full-resolution `P8110319.JPG` PNG with Visibility 50/Recovery 40/Sharpening 40 exposed a **dark rectangular, stair-step patch at the lower-left water area**. Isolating Clarity or Dehaze removed it; combining them reproduced it even with Sharpening zero, and renderer v5 reproduced it. This is an inherited v5 spatial-filter interaction, not caused by the preview cap. It remains unresolved because changing v5 processing here would alter saved-project appearance. Fine detail, video shimmer and subjective color calibration still need owner review.

**Interactive limitation.** The built app launched through Computer Use, but importing the GoPro caused subsequent accessibility and screenshot requests to return `-10005 timeoutReached`, including after reconnect. Interactive slider drag/release, mask, seek, UI export, on-screen dropped frames and GUI lifecycle/memory therefore remain **unverified** in this pass. No app screenshot is claimed. MacOS 15 runtime, unsupported-machine Main10 fallback, and HDR/Log/RAW inputs remain unverified. Temporary performance/visual artifacts stayed outside the repository; the probe tests were removed from the committed test source. `test_media/` remained untouched and excluded from Git.

```sh
xcodebuild build -project EditorApp.xcodeproj -scheme EditorApp -destination 'platform=macOS' -derivedDataPath /tmp/defract-cp7 CODE_SIGNING_ALLOWED=NO
xcodebuild test -project EditorApp.xcodeproj -scheme EditorApp -configuration Release -destination 'platform=macOS' -derivedDataPath /tmp/defract-cp7 -only-testing:EditorTests/MediaIntegrationTests/testRenderOnlyTimingSmoke CODE_SIGNING_ALLOWED=NO
xcodebuild test -project EditorApp.xcodeproj -scheme EditorApp -destination 'platform=macOS' -derivedDataPath /tmp/defract-cp7 CODE_SIGNING_ALLOWED=NO
```

### Prior Checkpoint 6 record

**Color-engine Checkpoint 6 (2026-11-03):** New imports use schema/renderer v6. Saved v1–v5 recipes retain their rendering and Easy mapping; historical saved color references and old Detail JSON decode passed. V6 adds an optional output-size luminance Sharpening control after geometry, zero by default, and target-aware deterministic encoded-domain dither before 8-bit photo or framework video quantization. New video compositions explicitly request Rec.709 primaries, transfer and matrix; temporary outputs are reopened and checked for photo 8-bit sRGB, video Rec.709, and actual Main10 from a 10-bit-source HEVC export. The v6 Maximum Quality video preset selects HEVC; H.264 remains selectable. The creative color, mask and export-file commit paths are otherwise unchanged.

Final `xcodebuild build` **succeeded**; the full `xcodebuild test` suite passed **54 tests, 0 failures, 0 skips** in **59.4 s**. Focused checks covered Sharpening versioning, JSON persistence and output scaling; dither determinism, bounds and near-zero mean; 16-bit Display P3 PNG to tagged 8-bit sRGB export (sampled mean RGB difference below **0.008**); and an encoded PNG half-code patch whose v5 output used code **120** while v6 output spanned **119–121**. A real `GX011247.MP4` HEVC export retained Rec.709 tags, portrait orientation and AAC; the reopened video reported 10 bits per component, and **both source and export decoded to 10-bit pixel buffers with all four low-bit classes present** in sampled luma codes. A graded HEVC preview/export comparison sampled **0.00843** mean RGB difference; graded H.264 sampled **0.00495**, and a neutral source/Main10 export sampled **0.00354**. The supplied fixture hash remained unchanged. These checks establish actual decoded 10-bit output on this Mac, but do not measure per-code precision against a synthetic 10-bit source or prove a subjective banding reduction in compressed video.

Render-only smoke timing on the M1 used one decoded upright **1080×1920** GoPro frame, shared CIContext, two warmups and six synchronous render/CGImage iterations per configuration. In the final suite, median/p95 ms were v5 no analysis **6.93/7.06**, v6 no analysis with output dither **5.86/6.20**, v6 no analysis plus Sharpening **6.12/6.14**; with positive Auto evidence and mild Visibility, v5 was **23.29/23.56**, v6 output dither **23.41/24.18**, and v6 plus Sharpening **23.65/24.18**. A separate repeated run had materially different v5/v6 times, so these are smoke measurements rather than a speedup claim. They exclude decode, encoder, playback and peak-memory cost.

The rebuilt app was opened through Computer Use with a new v6 import. An Advanced Detail screenshot showed Sharpening visible and unclipped; a track click changed it from **0 to 71**, and Undo restored **0**. No perceptual sharpening difference was established at Fit size. The screenshots were inspected in-session and not committed. The export sheet's v6 codec-preset choice and video dither shimmer/compression cost were **not** checked interactively. AVFoundation owns final video-range YCbCr quantization, so the RGB kernel is only an encoded-luminance approximation, not exact final-stage YCbCr dither. Main10 capability fallback on an unsupported Mac is untested; the current path rejects an unverified 8-bit HEVC result and asks the user to choose H.264. HDR/Log normalization, 16-bit PNG delivery, macOS 15 runtime, owner visual calibration, sustained playback FPS and peak memory remain open.

```sh
xcodebuild build -project EditorApp.xcodeproj -scheme EditorApp -destination 'platform=macOS' -derivedDataPath /tmp/defract-cp6 CODE_SIGNING_ALLOWED=NO
xcodebuild test -project EditorApp.xcodeproj -scheme EditorApp -destination 'platform=macOS' -derivedDataPath /tmp/defract-cp6 CODE_SIGNING_ALLOWED=NO
```

### Prior Checkpoint 5 record

**Color-engine Checkpoint 5 (2026-11-03):** New imports use schema/renderer v5 and Easy mapping v2; saved v1–v4 projects retain their historical paths and v1 mapping. V5 adds bounded log-luminance Clarity, confidence-gated underwater Dehaze, a persisted source/trim-aligned water estimate, and Advanced Global Clarity/Dehaze plus mask-local Clarity. Easy Visibility now maps to Contrast, Blacks, Highlights, Clarity and Dehaze at its version-2 knots. Local Dehaze is intentionally unavailable because the water estimate is scene-wide. Neutral Clarity/Dehaze bypass their spatial work; renderer v4 Auto protection may still run for a non-neutral grade. Constants are provisional, not camera calibrations.

The final Xcode build succeeded and the complete suite passed **50 tests, 0 failures, 0 skips**; the final run took **48.8 s**. Fixed saved v1–v4 RGBA8 color references passed. Focused v5 tests verified mapping/delta persistence, undo/reopen, neutral identity, water-candidate rejection and confidence, positive/negative Clarity, spatial Clarity versus global Contrast, bounded Dehaze output on a smooth blue-water gradient and alpha, and local-mask isolation. A first full run had **49 pass/1 failure** when Apple's Vision OS model loader reported `ANECF` unable to open an additional model blob; its focused rerun and subsequent complete suites passed. Active v5 `P8110319.JPG` photo preview/export and `GX011247.MP4` video preview/export passed; the video retained portrait orientation, Rec.709 tags, AAC stereo, repeated-seek consistency and source SHA-256. Its preview/export sampled mean RGB difference was **0.00496**. Both supplied photos and the 10-bit GoPro yielded fixed water estimates, with confidence about **0.37**, **0.71**, and **0.58**, respectively; the imported first photo and GoPro analysis snapshots persisted through storage. All photo/video source hashes remained unchanged.

Final render-only timing on this M1 Mac used the same decoded upright **1080×1920** GoPro frame, one shared CIContext, one grade and mask, two warmups and six synchronous renders per mode. Median/p95 ms: v4 no analysis **6.57/6.96**, v4 Auto **15.34/15.84**, v4 manual **12.82/13.34**, v5 neutral with the same positive Auto evidence **14.81/15.76**, v5 Easy Visibility 50 **23.63/23.90**, v5 Advanced Clarity 60 + Dehaze 50 **23.39/24.67**, and v5 strong plus manual noise protection **24.04/26.74**. Here p95 is the largest of six samples; repeated runs varied with system load. These numbers exclude decode, encode, display and analysis and do not establish playback FPS or peak memory. Mild Visibility adds about **8.8 ms** over v5's Auto-protected neutral frame in this run, largely from the spatial passes; further profiling is warranted on lower-power hardware before a real-time claim.

Temporary side-by-side algorithm renders of `P8110319.JPG` and `P7310233.JPG` at a 1024-pixel long edge were visually inspected: blue water remained blue, subject-edge separation increased subtly, and no obvious halo was visible at that scale. The current v5 app launched through Computer Use and accepted the import panel selection, but subsequent accessibility and screenshot requests for that instance repeatedly returned **`-10005 timeoutReached`**; an older editor instance remained accessible and was closed with **Keep Edits**. Thus v5 inspector controls, interactive preview and 100% detail quality were **not** GUI-verified, and no v5 app screenshot is claimed. The imported `P7310233.JPG` test session remains saved locally; originals and exports were not committed. Owner visual calibration, full-size video detail, actual playback FPS, peak memory, macOS 15 runtime, and HDR/Log/RAW fixtures remain open checks.

```sh
xcodebuild build -project EditorApp.xcodeproj -scheme EditorApp -destination 'platform=macOS' -derivedDataPath /tmp/defract-cp5 CODE_SIGNING_ALLOWED=NO
xcodebuild test -project EditorApp.xcodeproj -scheme EditorApp -destination 'platform=macOS' -derivedDataPath /tmp/defract-cp5 CODE_SIGNING_ALLOWED=NO
```

### Prior Checkpoint 4 record

**Color-engine Checkpoint 4 (2026-11-03):** New imports use schema/renderer v4. Saved v1/v2/v3 recipes remain on their historical paths; fixed saved swatch references passed for all three versions, including old JSON without v4 fields. V4 adds compact source-noise analysis, a zero-work neutral bypass, a single 5×5 Metal/CI source-protection pass with separate chroma/luma strength and source-aligned local Auto demand, and Advanced Detail controls (Auto protection, Color Noise, Luminance Noise). V3 creative color math, masks, output geometry and export codecs were not changed. Analysis is cancellable and keyed to source file size/mtime, interpretation, trim and estimator version; Detail settings persist and participate in undo/reset. The app has no Copy All command, so cross-source copy behavior remains a future integration check.

The Xcode build passed; the final complete suite passed **47 tests, 0 failures, 0 skips** in **52.7 s**. New focused checks covered historical render references, neutral/Auto-off bypass, manual and Auto strengths, mask locality, deterministic synthetic pixels, analysis identity/persistence/undo, background analysis persistence after import, and real source analysis. Synthetic flat-patch chroma variation fell **22.4%** at Color Noise 80/Luminance Noise 30 while clear color-edge contrast retained **99.8%**. Outside a mask-only Auto grade, the half-float kernel changed a sampled pixel by at most about **0.00022** from rounding, below the test's 0.001 tolerance. The active v4 `GX011247.MP4` test (Color Noise 60/Luminance Noise 25) passed repeated seek/frame comparison, portrait composition/export, Rec.709 tags, AAC stereo preservation and source SHA-256 invariance; preview/export sampled mean RGB difference was **0.00442**. All three GoPro fixtures and supplied photos passed the existing regressions.

Render-only timing used one decoded upright `GX011247.MP4` frame at **1080×1920** outside timing, one shared CIContext, a representative grade plus one mask, two warmups and six synchronous renders per mode. Before spatial work, v3 median/p95 was **6.65/6.96 ms**. In the final full-suite run on the same M1 Mac: v3 **7.20/7.41 ms**, v4 with no usable analysis **7.24/7.40 ms**, v4 Auto with controlled positive evidence **15.20/16.89 ms**, v4 manual 60/25 **15.44/17.31 ms**. These are render-only samples, with the reported p95 equal to the largest of six samples; they do not establish playback FPS or peak memory. The Checkpoint-3 whole-test video slowdown remains an open profiling item. Full-quality protected video preview advanced in the GUI, but dropped frames and peak resident memory were not measured.

The bounded real-media estimator returned 12 valid tiles, chroma/luma proxies **0.00000019/0.00285**, confidence **0.67** for `P8110319.JPG`; and 36 valid tiles across three frames, **0.000302/0.000589**, confidence **1.0** for the 10-bit GoPro. With the provisional 0.002–0.015 evidence ramp, this GoPro's Auto protection chooses no filtering even under a strong grade; manual Detail remains available. The analysis proxy may include an 8-bit AVAssetImageGenerator frame, so these numbers are not calibrated measurements of the source's 10-bit sensor noise. Thresholds, texture preservation and perceived benefit require owner review on noisier footage.

Computer Use screenshots of the current built app were inspected in this session: a newly imported `P7310233.JPG` at 2.8× Fit with Color Recovery +76, Light +45 and manual Color Noise 61; `GX011176.MP4` with manual protection while playback advanced; and a temporary v4 import of the verified 10-bit `GX011247.MP4` at Color Recovery +80, Light +49 and manual Color Noise 61. Detail controls changed their displayed values and preview updated. No obvious magenta speckles or color bleed appeared at the available app display size, but subtle grain/texture loss and banding could not be judged reliably there. The app has no 100% video zoom, so full-size 10-bit visual quality and frame-rate claims remain pending. Test-only grades were reset, the duplicate 10-bit media and temporary project sessions were removed, and original fixtures were unchanged. No screenshots or exports were committed.

```sh
xcodebuild build -project EditorApp.xcodeproj -scheme EditorApp -destination 'platform=macOS' -derivedDataPath /tmp/defract-cp4 CODE_SIGNING_ALLOWED=NO
xcodebuild test -project EditorApp.xcodeproj -scheme EditorApp -destination 'platform=macOS' -derivedDataPath /tmp/defract-cp4 CODE_SIGNING_ALLOWED=NO
```

### Prior Checkpoint 3 record

Color-engine Checkpoint 3 completed on 2026-11-03. New imports use schema/renderer v3; saved v1 and transitional v2 projects continue through the unchanged legacy math. Fixed RGBA8 pixel references from saved v1/v2 recipes passed after the upgrade. Renderer v3 adds linear `2^EV` exposure, direction-tested native temperature/tint, a monotone 4096-sample luminance tone curve, continuous eight-band Oklab mixer, perceptual saturation/vibrance, alpha-safe processing, and a fixed-hue SDR gamut boundary. A recipe-keyed 1025-sample mixer table avoids per-frame Gaussian band evaluation. Easy mapping, masks, geometry, and export processing were not changed.

The final Xcode build passed and the final full suite passed **41 tests, 0 failures, 0 skips**. Focused tests checked v1/v2 saved color pixels, neutral identity, +1 EV, positive warm/magenta directions, extreme monotone tone output, all 24 mixer Hue/Saturation/Luminance controls, green/aqua hue directions, hue wrap, saturation/vibrance direction, gray and transparent edges, finite extended values, and global plus local mask composition. Supplied `P8110319.JPG`, `P7310233.JPG`, `image.png`, and all three GoPro videos passed photo/video preview/export, orientation, audio, source-checksum and persistence regressions. The adjusted `GX011247.MP4` (10-bit HEVC Main 10 **Rec.709 SDR**) preview/export mean RGB difference was **0.00441** at the test's sampled size; original hashes remained unchanged. No GUI color-quality evaluation was performed, so artistic quality on diverse scenes remains for human review.

Performance smoke on this Mac showed `testMain10PortraitVideoGradeAndExport` increasing from **2.185 s** (pre-upgrade) to **4.114 s**, `testOpposingGoProRotationsExportUpright` from **16.025 s** to **27.003 s**, and `testVideoFitAndFillMatchPreviewAtExactSize` from **2.737 s** to **5.315 s**. These whole-test durations include decode, export and assertions, so they are not isolated kernel timings, but they show a roughly **1.7–1.9×** video-path regression. Live playback frame rate and peak memory were not measured; the dedicated performance checkpoint should profile them before any 30 fps claim. A baseline run first failed only when Vision could not open an OS model blob (`ANECF` I/O error); the focused Vision rerun and subsequent full suites passed. Xcode's Metal Toolchain component had to be installed to compile the new shader.

Checkpoint 2 had already persisted ImageIO/CoreMedia source-color evidence and established the shared extended-linear-sRGB RGBAh render plan. HDR/Log normalization, noise protection, dehazing, export precision changes and macOS 15 runtime testing remain outside this checkpoint. Video metadata is probed asynchronously; unsupported HDR is blocked once its transfer is identified.

Development machine: Apple M1 MacBook Pro, macOS 26.5.2, Xcode 26.6 (17F113), macOS SDK 26.5. The app targets macOS 15+, but an actual macOS 15 runtime has **not** been tested. Local Debug builds use `CODE_SIGNING_ALLOWED=NO`.

```sh
xcodebuild build -project EditorApp.xcodeproj -scheme EditorApp -destination 'platform=macOS' -derivedDataPath /tmp/defract-cp3-build CODE_SIGNING_ALLOWED=NO
xcodebuild test -project EditorApp.xcodeproj -scheme EditorApp -destination 'platform=macOS' -derivedDataPath /tmp/defract-cp3-build CODE_SIGNING_ALLOWED=NO
```

The Gate 3 refinement run on 2026-11-02 passed **28 tests, 0 failures, 0 skips** (`Test-EditorApp-2026.11.02_23-27-02--0500.xcresult`). Those tests use the local photos and all three GoPro clips. They check non-destructive JPEG/PNG export; color and Easy base/manual delta serialization; mask blend, inverse copy and radial angle; geometry, trim, orientation and Fit/Fill; output audio and Rec.709 tags; preview/export comparisons; cancellation/overwrite; corrupt project recovery; and original-file hashes. `GX011247.MP4` was verified as HEVC Main 10, 10-bit **Rec.709 SDR**, portrait by display transform, with AAC stereo. SDR export intentionally may use an 8-bit codec. The local `test_media/` files remain on disk and out of future Git commits.

The 2026-11-03 visual polish changed only `EditorApp/App.swift` and `EditorApp/MaskInspector.swift` in application code. The build command above passed. The first test invocation could not start the runner because the sandbox denied `testmanagerd`; rerunning the same command with test-runner access passed **28 tests, 0 failures, 0 skips** (`Test-EditorApp-2026.11.03_00-47-12--0500.xcresult`). `git diff --check` passed.

The final UI pass on 2026-11-03 passed the same build and test commands after the last slider correction: **28 passed, 0 failed, 0 skipped** (`Test-EditorApp-2026.11.03_03-47-10--0500.xcresult`). App code changes were limited to SwiftUI views and the preview-only mask tint in `EditorApp/MediaIO.swift`; no color grading or export path changed.

The remaining UI deltas pass on 2026-11-03 used `.handoff/current/DEFRACT_STUDIO_UI_REMAINING_DELTAS.md` because the requested `TASK.md` was absent. The build command above passed, followed by the test command with **28 passed, 0 failed, 0 skipped** (`Test-EditorApp-2026.11.03_04-16-23--0500.xcresult`). Only `EditorApp/App.swift` changed in application code; no edit model, rendering, or export logic changed.

Repository cleanup on 2026-11-03 changed documentation only. The exact build and test commands above were rerun: build **passed**, tests **28 passed, 0 failed, 0 skipped** (`Test-EditorApp-2026.11.03_00-20-31--0500.xcresult`). No application source, Xcode configuration, or test code changed in the cleanup.

Current tracked documentation is `README.md` (use/build/handoff index), `AGENTS.md` (standing workflow), `PRODUCT_MVP.md` and `UX_SPEC.md` (approved product/interaction), `COLOR_ENGINE.md` (color contract), `MEDIA_AND_TESTS.md` (fixtures/acceptance), `DEV_NOTES.md` (actual implementation), `VERIFICATION_REPORT.md` (status), and the style guide in `reference/`. The exact-copy master specification, completed gate plan, first-run/template files, outdated illustrative architecture/foundation, and separate Gate 3 report were retired after their lasting decisions and current results were incorporated here; Git history retains their full text. The already present `.handoff/current/` UI polish task was not modified or executed by this cleanup.

Historical checkpoints: Gate 0 passed 5 tests, Gate 1 passed 11, Gate 2 passed 21, and Gate 3 passed 26. Gate 3 refinement raised the suite to 28. Git history preserves the detailed reports and the original implementation plan.

## Interactive editor checks

Computer Use screenshots were captured and inspected in the implementation sessions, but were not saved as separate repository files. Gate 3 confirmed photo and GoPro import, upright display, changing video playback frames, Easy/Advanced delta persistence, cross-mode undo/redo, export presets, GUI photo/video exports, overwrite prompt, and close/quit prompt choices. The initial GUI pass found two failures: Close & Keep Edits did not complete the close/quit, and a completed video export appeared on a later photo's export sheet.

The 2026-11-02 refinement pass reproduced the old close failure, then confirmed the corrected **Close & Keep Edits** path terminated on `⌘Q`; reopening restored the selected photo and its non-destructive values. Closing the original window also completed. A fresh photo export sheet after video selection showed no stale completion/Finder action. Screenshots showed Photo/Global/Easy, Photo/Global/Advanced/Color Mixer, Photo/Masks, and upright GoPro video. The Masks tab with overlay hidden retained the visible global grade. The eight mixer swatches and Green's saved H/S/L values, Water Color endpoint labels, scoped reset icons, and loaded photo/video thumbnails were visible. Creating an inverse subject mask produced a separate selected mask with neutral local values; the verification-only copy was removed with Undo. The zoom control visibly enlarged the photo and reported `1.3× Fit`.

On 2026-11-03, Computer Use screenshots of the rebuilt app were captured and inspected in this session (not saved in the repository): photo Global/Easy, photo Global/Advanced, photo/Masks with a temporary linear mask, the GoPro video with play/trim controls, and actively scrolled Advanced/Masks at standard and near-minimum window sizes. Compared with the approved handoff image, the inspector now has the two-row tab hierarchy, muted blue selection, gold tracks/reset actions, helper copy, color-band swatches, and a compact icon toolbar with a legible gold Export button. Visible scroll indicators stayed to the right of values and reset icons; bottom reset actions remained reachable in the compact window. The photo footer showed `4,872 × 5,568`; the portrait video footer showed display-oriented `2,988 × 5,312`. GoPro playback advanced from `0.0` to `3.5` seconds and the frame changed. A pointer click on the styled Water Color track changed its value from `0` to `+57` and the preview; Undo restored `0`. Temporary photo and video masks were also removed with Undo. The `⌘Q` Close & Keep Edits prompt completed during app relaunch.

For the final UI pass, Computer Use screenshots of the rebuilt app showed the new Easy copy and info help, near-black toolbar/side panels, dark Export button, midpoint fills on negative and positive Easy/Advanced values, and a single adjacent-color Hue slider track. A final screenshot exposed a native left-origin tint under the custom fill; the native tint was made neutral, then the app was rebuilt and the corrected midpoint fill was visually confirmed. The photo's existing subject mask appeared clearly pink with Show Mask Overlay on and returned to the normal preview when off. A temporary radial mask exposed Feather and a ±90° rotation slider; accessibility actions reached both limits and stopped there, and Feather changed from 30 to 40. Delete Mask removed the temporary mask, Undo restored it, and it was removed again. Screenshots were inspected in the session and were not added to Git. Sustained pointer dragging and the exact visual change in radial edge falloff were not established by this GUI pass.

For the remaining UI deltas, Computer Use screenshots of the rebuilt app showed photo Easy and Advanced, the portrait GoPro video, a long photo filename, and the sidebar collapsed at a roughly 900 × 632 point window (near the 900 × 600 minimum). The Water Color endpoint labels were gone; the exact caption remained. The larger Easy title, two-sentence info help (AX tooltip and clickable popover), lighter toolbar, dark sidebars, centered/truncated filename, expanded preview, and compact footer were visible. The icon-only Crop & Rotate button opened the existing crop overlay and showed an active state on both photo and video; video playback/trim and photo Fit/zoom controls remained visible. The first collapsed-sidebar screenshot exposed a filename collision; making Show Files icon-only removed it in the final rebuilt screenshot. Screenshots were inspected in the session, not committed. A 1440 × 900 point window could not be shown on the available 900-point-wide display, so that larger size was not visually checked.

## Open checks and limits

- **Continuous pointer dragging of the newly styled sliders remains unconfirmed.** Computer Use track clicking changed a value and its preview, but two direct knob-drag attempts did not change the AX value; dragging the unstyled native Fit zoom slider likewise did not change its value, suggesting a Computer Use drag limitation. The existing automated state/render tests passed. Verify a sustained mouse drag on a photo and video before treating live-drag responsiveness as manually passed.
- Wheel zoom, pointer anchoring, drag-to-pan, and image updates before mouse-up remain unverified interactively. Manually check these on a photo, including rapid back-and-forth dragging and one undo step per drag.
- The radial angle control and independent inverse brush edits passed automated math/render/serialization checks, but their full GUI edit/reopen/export flows were not repeated.
- The final Gate 3 refinement was not exported again through the GUI. Automated photo/GoPro output checks passed. The 2026-11-03 GUI pass confirmed advancing GoPro playback frames, but did not repeat a GUI export.
- HDR mastering, RAW-specific processing, video subject masks, multi-clip timelines, App Store sandboxing/signing, and a macOS 15 runtime check remain outside the verified MVP. Automatic Vision subject quality is scene-dependent; the manual photo brush remains available.
- A long endurance/memory-growth test has not been run; the existing suite covers repeated short media operations and fixture-driven exports.
