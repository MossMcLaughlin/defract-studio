# COLOR_ENGINE.md — Parameters, Algorithms and Underwater Easy

## Core rule

New imports store schema/renderer version 6, current Easy mapping marker 3 and source-color evidence. TASK 05 explicitly adopts one evolving pre-release Easy mapping. Historical Easy lookup branches are removed. Existing serialized base/effective values can still load, but the next Easy edit uses current calibration and old appearance is not guaranteed. Recreate pre-release test projects for comparison. No migration or project deletion is performed. Renderer 1–6 dispatch remains, with the shared v5/v6 Clarity defect corrected in place. Renderers 2–6 use an extended-linear-sRGB RGBAh Core Image working context. Renderer 5 retains renderer 3's color math and renderer 4's source protection, adding spatial Visibility effects. Renderer 6 adds an output stage after framing and an explicit SDR delivery conversion. HDR/Log normalization remains unsupported.

Renderer 3 applies native `CITemperatureAndTint` in the linear working context, with the target-neutral direction inverted so positive Temperature warms and positive Tint moves magenta. The zero vector bypasses the filter. Exposure multiplies straight linear RGB by `2^EV` without intermediate clipping. A 4096-sample log-luminance tone curve uses an 18% gray pivot and Gaussian light-control lobes; pool-adjacent-violators projection enforces at least 0.05 log-space slope under opposing extreme settings. Its luminance gain is smoothly limited to 0.125...8.

The mixer selects eight overlapping hue bands from a bounded encoded-sRGB proxy, using wrapped Gaussian weights precomputed into a small recipe-keyed lookup table. Actual hue, chroma and lightness changes use signed-cube-root Oklab/Oklch in a Core Image Metal kernel. Hue shifts have a low-chroma gate; global Saturation and Vibrance scale perceptual chroma. The kernel handles straight color and repremultiplies alpha. An SDR shoulder activates continuously with positive highlight-driving edits; out-of-gamut RGB is mapped by fixed-hue Oklch chroma search, leaving valid RGB unchanged. These coefficients are initial behavior, not a calibrated match to another editor. Photo and video share this path, including local masks in saved blend order.

Renderer 4 samples an upright, ungraded source with a bounded 1024-pixel overview and up to twelve native-size 128×128 tiles per frame. Video uses three fixed positions within the selected trim. A 2×2 Haar/MAD proxy in signed encoded-sRGB opponent channels estimates chroma and luminance noise; too few usable tiles yields zero Auto confidence. The compact result is tied to file size, modification time, interpretation, trim, and analysis version. Auto demand uses this evidence and the final effective grade, including enabled local masks. At zero demand the protection stage returns the source image without launching its Metal kernel. Otherwise one 5×5 joint bilateral pass applies a combined source-aligned field, with separate Color Noise and Luminance Noise strengths. The provisional Auto evidence ramp is 0.002–0.015; manual Detail controls range 0–100, and Auto off leaves manual values authoritative. These are engineering estimates, not camera calibrations.

Renderer 5 extends the same source analysis snapshot with a bounded overview estimate of smooth blue/green water, rejecting clipped, dark, textured, and low-chroma candidates. The robust median water color and confidence are fixed across three sampled video frames and tied to source interpretation and trim through analysis identity version 3. Dehaze runs before creative color math: a small blurred transmission proxy applies a confidence-gated, scalar, bounded veiling-light correction (`t ≥ 0.60`), with weaker treatment in smooth water and bright/dark regions. Clarity runs after global creative math: a quarter-resolution log-luminance input and full-resolution bounded graded-color guide drive Core Image's guided filter; a Metal kernel applies bounded signed detail gain, with noise-floor and tonal gates. Both effects bypass spatial work at zero. Local Clarity is available in masks; Dehaze is Global only because its water estimate is scene-wide. All constants are provisional visual estimates, not calibrated restoration or recovered scene depth.

ENGINE 05 corrects positive Clarity's noise gate in the existing v5/v6 path. The source estimator reports encoded-sRGB luminance noise, whereas Clarity detail is in log2 luminance. With bounded source sigma `s = clamp(sigma, 0, 0.02)` and current linear luminance `Y`, approximate log-domain sigma as `(2.4 / ln(2)) s / (1.055 max(Y, 0.0031308)^(1/2.4))`. The positive gate floor becomes `max(0.02 + 4s, min(0.25, 1.5 logSigma))`; the existing 0.06 transition, tonal gates, guided base, radius and gain bounds remain. The low-luminance clamp is below the existing zero-response tonal region. This avoids treating equal encoded noise as harmless at every brightness. It suppresses some **added** shadow-grain contrast, without smoothing the source or reducing the requested Clarity amount. Strong structural detail remains eligible. Source noise precedes white balance/tone/color processing, so this is a conservative scalar approximation, not calibrated uncertainty propagation or a general denoiser.

This is an in-place pre-release quality correction, like the prior shared Clarity artifact repair: no new renderer version, schema, Easy mapping or migration. Previously saved v5/v6 grades with positive Clarity and nonzero compatible noise evidence can intentionally look slightly less gritty. Renderers 1–4, neutral/zero Clarity, absent/zero noise evidence and negative Clarity retain their prior calculations. Global and ordered local Clarity use the same correction. Analysis freezing, Advanced deltas, Dehaze, gamut/tone math, source protection, Sharpening and output dither are unchanged. See `VERIFICATION_REPORT.md` for native comparisons, precision checks and measured cost.

Renderer 6 leaves that creative pipeline unchanged. After final crop, rotation and resize, an optional 0–100 Sharpening control applies a 0.85-output-pixel Gaussian luminance unsharp response, with a 0.0015 + 2.5×measured-luma-noise threshold, highlight/edge gates and at most 0.018 linear-luminance overshoot. Alpha edges are bypassed. Preview uses its selected output size; fit-to-window can hide detail visible in an export. The default zero amount is an exact bypass. Existing v4/v5 Detail JSON decodes missing Sharpening as zero, and older renderers ignore it.

V6 photo output converts through the shared float CIContext to tagged 8-bit sRGB JPEG/PNG. V6 video composition requests Rec.709 primaries, transfer and matrix together; Apple's Core Image composition path converts the source frames into that space, and the output CIContext uses Rec.709. A deterministic Metal TPDF term is applied in encoded sRGB before 8-bit photo quantization, or as an encoded-luminance approximation before the framework's video-range YCbCr quantizer. Video uses the source's nominal frame index, stills use stable output-pixel coordinates. The video term is ±one target luma code (8-bit or 10-bit), and Main10 uses one-quarter of the 8-bit amplitude. The final YCbCr quantizer is owned by AVFoundation, so this is not an exact final-stage YCbCr dither. Output is reopened and checked for sRGB/Rec.709 tags, and 10-bit-source HEVC must actually report Main10 before the temporary export is committed. JPEG/PNG remain 8-bit; H.264 is the compatibility path. Dither cannot reconstruct bands already present in source media.

There is **one actual set of color adjustments**. Easy slider coordinates contribute a deterministic `base` vector; Advanced edits contribute a `manualDelta` vector. The renderer and Advanced UI use `effective = clamp(base + manualDelta, parameterAllowedRange)`. The stored, unclamped delta remains intact to allow reversal of an Easy change; numeric Advanced controls show the **clamped rendered value**. A new Advanced target sets `manualDelta = requestedEffective - currentBase`. Switching tabs never changes results. Store Easy controls + manual deltas + masks; don't overwrite manual values on Easy movement.

All Easy parameters start at neutral. Each Easy component derives from its absolute slider position, **not accumulated incremental floating-point changes**. Contribution vectors add together so overlapping edits remain predictable. Current edits use the mapping below. Evaluated contributions persist across gestures and reopen, with the pre-release compatibility policy described above.

## Photo Easy subject enhancement (Beta)

An ordinary `.subject` mask may have optional `subjectEnhancement` (nil for existing/ordinary masks). Its deterministic local base adds to `mask.adjustment`, which remains the persistent manual delta. Rendering, local noise demand and local sliders use `effectiveAdjustment`; manual slider writes subtract the base. No global Easy coefficient, renderer version, tone/HSL formula, processing stage or project format changes. Inverse copies clear the owned role and local grade. Reset to zero retains selection/refinements/manual deltas; initial creation at zero skips local processing exactly and does not adopt late analysis evidence.

For signed amount `a`, `u = min(1, abs(a)/100)` and `s = u(1.5 − 0.5u)`. Multiply these endpoints by `s`:

| Direction | Exposure | Contrast | Shadows | Blacks | Highlights | Whites |
|---|---:|---:|---:|---:|---:|---:|
| Depth (negative) | −0.65 stops | +14 | +7 | −4 | −8 | 0 |
| Lift (positive) | +0.60 stops | +6 | +16 | 0 | −18 | −4 |

Both sides approach zero continuously. These are beta creative choices, not camera calibration. Existing pointwise tone controls provide separation without an added Clarity pass, saturation/red reconstruction or segmentation during slider movement. Vision's soft matte and existing add/erase refinement define the boundary. Real-media review covers 0/±25/±50/±100; hazy coral-wall detection can fail and requires manual Brush. Native crop/owner review remains necessary for imperfect edges and source noise.

## Current source-aware Easy calibration

TASK 07 strengthens the single current pre-release mapping into existing parameters. Mapping marker 3 and renderer 6 remain unchanged; no historical calibration branch or migration is added. Stored evaluated contributions remain until edited; recreate experimental projects when comparing the entire new look. Original media is never rewritten. Coefficients are provisional creative choices, not camera calibration.

Every contribution is zero at zero. Bounded magnitude `u = |coordinate|/100` uses `s = u(1.6 − 0.6u)`, preserving the useful initial slope and softer endpoint. Recovery/Visibility accept only positive coordinates. Non-finite coordinates contribute zero. Scene adaptation declines known HLG/PQ evidence; this does not add HDR support.

Water separates whole-source cool-cast evidence from smooth-water localization. Let `w = clamp(warmPixelFraction/0.25)`, `k = clamp(redDeficiency/0.65)(1−0.8w)` and `q = 0.2+0.8k`. Missing scene evidence uses `k=0.35`. This bounded artistic cast response does not certify water or inflate its confidence. Normalized water proportions `b/a/g` and localization confidence `c` retain the existing estimator values; missing/invalid water evidence gives `c=0`.

The following endpoint contributions are multiplied by `s`.

| Parameter | Positive Water | Negative Water |
|---|---:|---:|
| Temperature | `−q(26+8cg)` | `0` |
| Tint | `q(6−22cb+20cg)` | `q(8+8cg)` |
| Saturation / Vibrance | `6q / 16q` | `−18q / −20q` |
| Green Hue | `12k+76c(g+0.6a)` | `0` |
| Aqua Hue | `40+36c(a+0.6g)−28cb` | `0` |
| Blue Hue | `−14k−20cb` | `0` |
| Green Saturation | `−8k−18cg` | `0` |
| Aqua Saturation | `−8−12ca` | `−42−12k−8ca` |
| Blue Saturation | `q(14−10cb)` | `−50−14k−4cb` |
| Aqua Luminance | `5+6ca` | `4+2k` |
| Blue Luminance | `4+3cb` | `7+2k` |

The mixer normalizes overlapping Gaussian band weights, diluting isolated coefficients. Positive Water's Blue Hue contribution counters the broad Aqua band's blue shoulder; its negative coefficient prevents violet drift. Low-confidence negative Water retains global/targeted chroma reduction and tint. It does not reverse hue or warm the source: positive Temperature alone activated the existing spatial Auto-protection pass despite net chroma reduction, a measured cost avoided by this choice. Above-water/warm sources receive smaller global contributions through `q`; HSL still affects matching foreground hues. No semantic subject separation is claimed.

Recovery support is `r = deficiency × sqrt(clamp(usableRedFraction/0.35)) × (0.25+0.75×warmConfidence) × (1−0.85w) × (1−0.35n)`, with the existing noise-risk scalar `n`. Missing scene evidence uses support 0.3 before noise restraint. Warm confidence already includes usable-red/noise penalties, so the former product was overly suppressive. Available-red zero still gives exactly zero warm WB/HSL amplification. Endpoint Temperature/Tint are `80r/32r`, Saturation `6r`, Vibrance `(6+30r)(1−0.75w)`, Red/Orange/Yellow Saturation `70r/80r/26r`, Yellow Hue `−12r`, Red/Orange Luminance `6r/8r`, Aqua/Blue Saturation `−8r/−12r`. These selective reductions keep recovery's global vibrance from chiefly enriching blue water. This amplifies existing RGB signal, without reconstructing absent red.

Positive Light keeps p95/highlight-risk/p50/noise guards. With existing normalized bright-tail `h`, darkness `d`, highlight-risk `f` and noise-risk `n`, endpoint Exposure is `(1.4−0.55h)(1−0.25d)(1−0.35f)` EV, Shadows `32(1−0.5d)(1−0.65n)`, Highlights `−22−24h−12f`, Contrast `5`, Whites `6(1−h)(1−f)`. Negative endpoints are Exposure −1.8 EV, Shadows −18, Highlights −8 and Blacks −7. The continuous signed curve is unchanged.

Visibility endpoint Contrast is `26−8c×lowContrast`, Blacks `−7+3n`, Highlights −7 and Clarity `36(1−0.6n)`. Dehaze stays exactly `20c(0.35+0.65×lowContrast)(1−0.65n)`. The renderer's separate veiling-color gate still applies. Stronger separation comes mainly from the existing pointwise tone curve and bounded Clarity, with no new spatial operator or increased Dehaze ceiling.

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

1. **Water Color**: `−100 ... +100`, neutral `0`. **Asymmetric**: negative = soften excess blue/cyan intensity while retaining blue (never deliberately add green); positive = selective green→aqua and aqua→blue shaping, restrained green desaturation and blue emphasis. UI labels at endpoints and a centered neutral tick. This is *not* Blue↔Green symmetric white balance.
2. **Color Recovery**: `0 ... 100`, neutral `0`, signal-aware red/orange/yellow + white balance/vibrance recovery; preserve sand/skin where possible; don't amplify clipped/noisy red data excessively.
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
