# COLOR_ENGINE.md — Parameters, Algorithms and Underwater Easy

## Core rule

New imports store schema/renderer version 6, current Easy mapping marker 3 and source-color evidence. TASK 05 explicitly adopts one evolving pre-release Easy mapping. Historical Easy lookup branches are removed. Existing serialized base/effective values can still load, but the next Easy edit uses current calibration and old appearance is not guaranteed. Recreate pre-release test projects for comparison. No migration or project deletion is performed. Renderer 1–6 dispatch remains, with the shared v5/v6 Clarity defect corrected in place. Renderers 2–6 use an extended-linear-sRGB RGBAh Core Image working context. Renderer 5 retains renderer 3's color math and renderer 4's source protection, adding spatial Visibility effects. Renderer 6 adds an output stage after framing and an explicit SDR delivery conversion. HDR/Log normalization remains unsupported.

Renderer 3 applies native `CITemperatureAndTint` in the linear working context, with the target-neutral direction inverted so positive Temperature warms and positive Tint moves magenta. The zero vector bypasses the filter. Exposure multiplies straight linear RGB by `2^EV` without intermediate clipping. A 4096-sample log-luminance tone curve uses an 18% gray pivot and Gaussian light-control lobes; pool-adjacent-violators projection enforces at least 0.05 log-space slope under opposing extreme settings. Its luminance gain is smoothly limited to 0.125...8.

The mixer selects eight overlapping hue bands from a bounded encoded-sRGB proxy, using wrapped Gaussian weights precomputed into a small recipe-keyed lookup table. Actual hue, chroma and lightness changes use signed-cube-root Oklab/Oklch in a Core Image Metal kernel. Hue shifts have a low-chroma gate; global Saturation and Vibrance scale perceptual chroma. The kernel handles straight color and repremultiplies alpha. An SDR shoulder activates continuously with positive highlight-driving edits; out-of-gamut RGB is mapped by fixed-hue Oklch chroma search, leaving valid RGB unchanged. These coefficients are initial behavior, not a calibrated match to another editor. Photo and video share this path, including local masks in saved blend order.

Renderer 4 samples an upright, ungraded source with a bounded 1024-pixel overview and up to twelve native-size 128×128 tiles per frame. Video uses three fixed positions within the selected trim. A 2×2 Haar/MAD proxy in signed encoded-sRGB opponent channels estimates chroma and luminance noise; too few usable tiles yields zero Auto confidence. The compact result is tied to file size, modification time, interpretation, trim, and analysis version. Auto demand uses this evidence and the final effective grade, including enabled local masks. At zero demand the protection stage returns the source image without launching its Metal kernel. Otherwise one 5×5 joint bilateral pass applies a combined source-aligned field, with separate Color Noise and Luminance Noise strengths. The provisional Auto evidence ramp is 0.002–0.015; manual Detail controls range 0–100, and Auto off leaves manual values authoritative. These are engineering estimates, not camera calibrations.

Renderer 5 extends the same source analysis snapshot with a bounded overview estimate of smooth blue/green water, rejecting clipped, dark, textured, and low-chroma candidates. The robust median water color and confidence are fixed across three sampled video frames and tied to source interpretation and trim through analysis identity version 3. Dehaze runs before creative color math: a small blurred transmission proxy applies a confidence-gated, scalar, bounded veiling-light correction (`t ≥ 0.60`), with weaker treatment in smooth water and bright/dark regions. Clarity runs after global creative math: a quarter-resolution log-luminance input and full-resolution bounded graded-color guide drive Core Image's guided filter; a Metal kernel applies bounded signed detail gain, with noise-floor and tonal gates. Both effects bypass spatial work at zero. Local Clarity is available in masks; Dehaze is Global only because its water estimate is scene-wide. All constants are provisional visual estimates, not calibrated restoration or recovered scene depth.

Renderer 6 leaves that creative pipeline unchanged. After final crop, rotation and resize, an optional 0–100 Sharpening control applies a 0.85-output-pixel Gaussian luminance unsharp response, with a 0.0015 + 2.5×measured-luma-noise threshold, highlight/edge gates and at most 0.018 linear-luminance overshoot. Alpha edges are bypassed. Preview uses its selected output size; fit-to-window can hide detail visible in an export. The default zero amount is an exact bypass. Existing v4/v5 Detail JSON decodes missing Sharpening as zero, and older renderers ignore it.

V6 photo output converts through the shared float CIContext to tagged 8-bit sRGB JPEG/PNG. V6 video composition requests Rec.709 primaries, transfer and matrix together; Apple's Core Image composition path converts the source frames into that space, and the output CIContext uses Rec.709. A deterministic Metal TPDF term is applied in encoded sRGB before 8-bit photo quantization, or as an encoded-luminance approximation before the framework's video-range YCbCr quantizer. Video uses the source's nominal frame index, stills use stable output-pixel coordinates. The video term is ±one target luma code (8-bit or 10-bit), and Main10 uses one-quarter of the 8-bit amplitude. The final YCbCr quantizer is owned by AVFoundation, so this is not an exact final-stage YCbCr dither. Output is reopened and checked for sRGB/Rec.709 tags, and 10-bit-source HEVC must actually report Main10 before the temporary export is committed. JPEG/PNG remain 8-bit; H.264 is the compatibility path. Dither cannot reconstruct bands already present in source media.

There is **one actual set of color adjustments**. Easy slider coordinates contribute a deterministic `base` vector; Advanced edits contribute a `manualDelta` vector. The renderer and Advanced UI use `effective = clamp(base + manualDelta, parameterAllowedRange)`. The stored, unclamped delta remains intact to allow reversal of an Easy change; numeric Advanced controls show the **clamped rendered value**. A new Advanced target sets `manualDelta = requestedEffective - currentBase`. Switching tabs never changes results. Store Easy controls + manual deltas + masks; don't overwrite manual values on Easy movement.

All Easy parameters start at neutral. Each Easy component derives from its absolute slider position, **not accumulated incremental floating-point changes**. Contribution vectors add together so overlapping edits remain predictable. Current edits use the mapping below. Evaluated contributions persist across gestures and reopen, with the pre-release compatibility policy described above.

## Current source-aware Easy calibration

TASK 05 uses one pure mapping into existing engine parameters. All four controls have zero contribution at zero. For a bounded magnitude `u = |coordinate|/100`, strength is `s = u(1.6 − 0.6u)`. Its nonzero initial slope makes small moves useful, and its upper slope softens the endpoint. Recovery and Visibility accept only the positive side. Non-finite coordinates contribute zero. These coefficients remain provisional visual choices.

Water uses normalized blue/aqua/green proportions `b/a/g` and compatible scene confidence `c` directly, avoiding the previous second smoothstep attenuation of weak evidence. Positive contributions are `s` times the following values.

| Parameter | Full-scale expression |
|---|---:|
| Green Hue | `70 c (g + 0.75 a)` |
| Aqua Hue | `24 + 42 c (a + 0.6 g) − 18 c b` |
| Green Saturation | `−10 c g` |
| Aqua Saturation | `−3 − 7 c a` |
| Blue Saturation | `7 c b` |
| Aqua Luminance | `3 + 6 c a` |
| Blue Luminance | `2` |

Negative Water has zero hue rotation, Aqua Saturation `−s(18+6ca)`, Blue Saturation `−s(24+4cb)`, Aqua Luminance `3s` and Blue Luminance `5s`. Unknown/unsupported water evidence sets `c=0`, retaining bounded aqua shaping without a Green Hue contribution. Water adds no white balance. HSL cannot semantically separate a subject sharing water hues.

Recovery support combines warm-channel confidence, usable red fraction, red deficiency and an already-warm foreground penalty. Missing evidence uses support 0.25. Absent red signal or already warm subjects reduce selective warm gain toward zero. Supported endpoints contribute up to Temperature 8, Tint 3, Red/Orange Saturation 28/32, Yellow Saturation 8, Red/Orange Luminance 3/4 and global Saturation 4, multiplied by support and `s`. Vibrance spans 6–26 before the warmth penalty. This is artistic amplification of available RGB signal.

Positive Light uses p95 and working-space highlight risk to restrain exposure and compress highlights, and p50/noise to moderate dark-scene shadows. Exposure endpoint is approximately 0.37–1.1 EV depending on evidence, Shadows at most 24, Highlights −18 to −50, Contrast 3, all scaled by `s`. Negative Light uses Exposure −1.4 EV, Shadows −12, Highlights −6 and Blacks −5 at full scale. It preserves continuous signed darkening.

Visibility emphasizes Contrast 10–14 and Clarity at most 28, with noise restraint, Blacks −3 to −5 and Highlights −4, scaled by `s`. Easy Dehaze is at most `20s × water confidence`, further reduced by tonal spread and noise. Missing water evidence gives no Easy Dehaze. The existing renderer additionally gates Dehaze with its separate robust water-color estimate. Ambiguous veiling-light color can therefore decline Dehaze even with useful hue observations. No extra spatial operator is introduced.

Each evaluated control contribution is persisted and updated only when that coordinate changes or its contribution is first initialized. Base is their sum, effective is clamped base plus independent Advanced delta. Gesture-start observations stay frozen. Analysis completion, playback and reopen preserve evaluated values. Reset Easy clears all four contributions and retains manual deltas. Source/trim evidence is used only on intentional calibration, outside frame callbacks.

The current editor also persists `EditRecipe.renderWithAnalysis`. An edit made before evidence is ready keeps that flag false, including source protection, Dehaze and sharpening's analysis-dependent threshold. Analysis can finish and be cached without changing that rendering choice. A later intentional Color/Detail/mask edit adopts compatible evidence from its gesture snapshot. Refresh, geometry and output settings preserve the choice, as do save/reopen and undo. An unspecified flag permits the normal direct-core analysis path. Source interpretation invalidation freezes the absence of its discarded profile. This integration contract changes no calibration coefficients or pixel operators.

Clarity's negative log guide produced non-finite guided bases on the reported full-resolution source. The repaired graph keeps log luminance as the filtered detail signal and uses bounded graded color as its guide. It reuses the creative kernel's SDR bounds, applying a pointwise clamp only when that kernel is bypassed. A finite-detail guard preserves the input pixel if an unexpected invalid base occurs. Radius, gain limits, processing order and Dehaze mathematics are unchanged.

## Canonical Advanced controls

- **Light:** `Exposure` −3...+3 EV (0), `Contrast`, `Highlights`, `Shadows`, `Whites`, `Blacks` each −100...+100 (0).
- **Color:** `Temperature` (−100 cool / +100 warm), `Tint` (−100 green / +100 magenta), `Saturation`, `Vibrance` each −100...+100 (0).
- **HSL Color Mixer:** 8 overlapping hue bands: Red (0°), Orange (30°), Yellow (60°), Green (120°), Aqua (180°), Blue (240°), Purple (275°), Magenta (320°). Each has `Hue` (−100...+100 mapped to ±45° maximum), `Saturation` and `Luminance` (−100...+100). HSL selective effect uses smooth hue-region weights with wraparound, not hard cutoffs or arbitrary discrete colors. Design the mixer so raising Green Hue shifts green **toward aqua/blue**, raising Aqua Hue shifts aqua toward blue, and neighboring channels blend smoothly. Preserve meaningful hue responses at very low saturation; do not create severe banding. Use color chips and readable labels; no color wheel required.
- **Detail:** Auto protection on by default, Color Noise 0–100 (0), Luminance Noise 0–100 (0); renderer 6 adds output Sharpening 0–100 (0).
- **Visibility (renderer 5):** Clarity −100...+100 (0), Dehaze 0...100 (0); local masks expose Clarity only.
- Numeric UI uses normalized integers for colors; Exposure may show two decimals. Actual algorithms need not match Adobe. Every active control must have a visible, monotone, reasonably standard effect and testable neutral=identity.
- Optional later: auto white balance and finer channels. **Don't render dead controls**; if a feature is not implemented, omit it rather than falsely exposing it.

## Standard processing model (implement once)

`Decode and orient original → honor profile/transfer → working-space conversion → source protection when demanded → renderer-5 Dehaze when requested → global white balance/exposure → global tone (contrast/highlights/shadows/whites/blacks) → global mixer + saturation/vibrance → renderer-5 Clarity when requested → each enabled mask's local edit and Clarity through its alpha mask in saved order → crop/rotate and resize → renderer-6 Sharpening when requested → target-aware dither and SDR conversion.`

White balance should be chromatically sensible, ideally using known Core Image temperature/tint support rather than naive RGB channel multiplication; use per-channel adjustment with safeguards only if needed. Exposure should act in linear light. Tonal edits should preserve continuity and avoid hard clipping; implement highlights/shadows/whites/blacks using a well-documented, smooth tone operator or common Core Image tools, with 0=identity, signed adjustments, bounded gains and stable end values. Contrast is a pivoted S-curve rather than uniformly multiplying brightness. HSL is best performed in a perceptually suitable encoded representation, with conversion to/from the working space handled explicitly. Vibrance preferentially increases low-saturation colors and protects highly saturated colors/skin as practical. Do not perform per-color hue shifts using unfeathered, discontinuous bins.

Precise photographic look is **provisional** and should be tested against supplied media. Use concise implementation notes to document exact constants, order and GPU/render performance. Preview/export use identical algorithm version and effective values (only render resolution and output conversion differ). Avoid double-applying Easy corrections as an invisible overlay.

## Underwater Easy — precisely defined initial input space

Initial sliders, saved as integers:

1. **Water Color**: `−100 ... +100`, neutral `0`. **Asymmetric**: negative = “Deepen Blue / reduce excess cyan” (never deliberately add green); positive = selective green→aqua and aqua→blue shaping, restrained green desaturation and blue emphasis. UI labels at endpoints and a centered neutral tick. This is *not* Blue↔Green symmetric white balance.
2. **Color Recovery**: `0 ... 100`, neutral `0`, mild red/orange/yellow + vibrance/saturation recovery; preserve sand/skin where possible; don't amplify clipped/noisy red data excessively.
3. **Light**: `−100 ... +100`, neutral `0`, negative for darker, more subject-focused background; positive to brighten dark exposure while lifting shadows and protecting highlights.
4. **Visibility**: `0 ... 100`, neutral `0`; contrast/black-level adjustment plus source-aware Clarity and restrained Dehaze. Its coefficients are defined above.

Each slider contributes to the existing Advanced parameter vector. Effective values retain full internal precision and are rounded only for display. Historical lookup knots remain available through Git history.

## Correctness and behavior tests

- All neutral Easy sliders + zero manual deltas yield identity within agreed working-space tolerances; no unexpected exposure shifts.
- Example: Easy Water Color base Temp +10; Advanced user sets +15 ⇒ delta +5. User changes Easy such that base +15 ⇒ Advanced and rendered Temp +20. The Easy UI remains at the chosen input position. Same behavior for HSL and masked values.
- Two different Easy sliders changing the same parameter produce sum of contributions. Avoid cumulative rounding drift; use internal Float/Double precision and round **only when displaying**.
- Save/reopen returns **byte-identical serialized values** for slider positions, deltas, masks and mapping version. Undo/redo restores joint state per user gesture.
- Every HSL hue band wraps correctly across 360°, feathered transitions are smooth, with no sharp color contouring. No NaNs, infinity or negative-alpha corruption.
- Basic parameter extremes are bounded and reversible; same input+recipe outputs same pixels within GPU/codec tolerances. Preserve notes of current known differences.

## Iteration workflow for user calibration

Later, use actual underwater images to record: image type, starting settings, target manual grade, Easy-slider vector, visual acceptability and Advanced deltas. Revise calibration only from repeatable source observations and owner-reviewed comparisons. **Do not build a trained prediction model, image classifier or auto-white-balance system for v1.**
