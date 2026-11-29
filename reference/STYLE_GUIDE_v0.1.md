# Defract Studio visual style

A quiet, dark editing workspace keeps attention on the media. The owner's approved interaction and layout are in [UX specification](../UX_SPEC.md). The app's shared theme and inspector components live in `EditorApp/App.swift`.

| Token | Color | Role |
| --- | --- | --- |
| Black | `#0B0B0A` | Chrome and high-contrast surfaces |
| Warm White | `#F6F2E9` | Primary text and light editorial backgrounds |
| Gold | `#D0A037` | Restrained primary and selected accents |
| Pacific Blue | `#2D708F` | Selected and focused controls, with sufficient contrast |
| Sand | `#C7A66A` | Slider fills and reset actions |
| Focus blue | `#74B8D4` | Selected browser outline, focus and inspector accents |
| Raised charcoal | `#292C2B` | Rounded controls and the subject inset |
| Stone | `#71716C` | Secondary accents and dividers |

Keep the canvas neutral charcoal and the browser and inspector near black. The toolbar is subtly lighter. The primary inspector tabs have a sand label and underline. The secondary selected tab and active crop button use Pacific blue. Export uses a sand surface and dark ink. Active slider rails and reset controls use sand. Subject success pairs a green check with a text label. Use the palette only for the interface. Media color is determined by the renderer and destination color space.

Use system sans-serif for workspace controls, compact semibold headings, and monospaced digits for slider values and zoom. UI icons use the platform's symbol set where practical. Keep buttons and inspector groups compact, with clear labels, visible focus, and room for sliders, numeric values and reset controls beside the scroll indicator.

Maintain keyboard access to navigation, adjustment, masks and export. Prefer native focus and reduced-motion behavior. Provide a text or shape cue in addition to color for selection and warnings. Mask tints can be toggled and are preview-only. Target at least 4.5:1 contrast for normal text.

Public materials can use Warm White backgrounds and black editorial headings. Use actual editor screenshots with approved media and plain descriptions of the visible edits. Keep the Defract identity distinct; an app icon and wordmark are future design decisions.
